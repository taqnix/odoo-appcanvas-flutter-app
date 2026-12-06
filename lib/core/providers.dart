// Riverpod wiring. NAMES and TYPES of the original contract are stable — every other workstream imports from here.
// Real implementations live in lib/core/api (HTTP/session), lib/core/impl (repositories, analytics, REST wrappers)
// and lib/core/push (FCM). Tests swap the transport with `apiAdapterProvider` and the storage with `coreStorageProvider`.
import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart' show HttpClientAdapter;
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'api/api_client.dart';
import 'api/session.dart';
import 'api/storage.dart';
import 'deep_link.dart';
import 'features.dart';
import 'impl/analytics.dart';
import 'impl/repositories_impl.dart';
import 'impl/session_api.dart';
import 'json.dart';
import 'models/account.dart';
import 'models/cart.dart';
import 'models/common.dart';
import 'push/push_service.dart';
import 'repositories.dart';

// ---------------------------------------------------------------------------------------------------- infrastructure
/// Device storage (prefs + keychain). Tests override with `CoreStorage.memory()`.
final coreStorageProvider = Provider<CoreStorage>((ref) => CoreStorage());

/// Device id, token pair and guest cart token.
final clientSessionProvider = Provider<ClientSession>((ref) {
  final session = ClientSession(ref.watch(coreStorageProvider));
  ref.onDispose(session.dispose);
  return session;
});

/// Transport override for tests (a fake Dio adapter); `null` = real network.
final apiAdapterProvider = Provider<HttpClientAdapter?>((ref) => null);

/// Timeouts / retry policy (tests shorten the backoff).
final apiClientConfigProvider = Provider<ApiClientConfig>((ref) => const ApiClientConfig());

Future<String> _packageVersion() async {
  final info = await PackageInfo.fromPlatform();
  return '${info.version}+${info.buildNumber}';
}

final apiClientProvider = Provider<ApiClient>((ref) {
  final client = DioApiClient(
    session: ref.watch(clientSessionProvider),
    language: () => ref.read(languageProvider),
    preview: () => ref.read(previewSessionProvider),
    appVersion: _packageVersion,
    adapter: ref.watch(apiAdapterProvider),
    config: ref.watch(apiClientConfigProvider),
  );
  ref.onDispose(client.dispose);
  return client;
});

final catalogRepositoryProvider = Provider<CatalogRepository>((ref) => RestCatalogRepository(ref.watch(apiClientProvider)));
final checkoutRepositoryProvider = Provider<CheckoutRepository>((ref) => RestCheckoutRepository(
      ref.watch(apiClientProvider),
      onAuth: (auth) async => ref.read(authProvider.notifier).signInWithAuthResult(auth, method: 'checkout'),
      onCart: (cart) => ref.read(cartProvider.notifier).setCart(cart),
    ));
final ordersRepositoryProvider = Provider<OrdersRepository>((ref) => RestOrdersRepository(
      ref.watch(apiClientProvider),
      onCart: (cart) => ref.read(cartProvider.notifier).setCart(cart),
    ));
final accountRepositoryProvider = Provider<AccountRepository>((ref) => RestAccountRepository(ref.watch(apiClientProvider), ref.watch(clientSessionProvider)));

/// Batched analytics (POST /events). `track` never throws.
final analyticsProvider = Provider<Analytics>((ref) {
  final api = ref.watch(apiClientProvider);
  final analytics = QueuedAnalytics(send: (events) async {
    await api.post('/events', body: {'events': events});
  });
  ref.onDispose(analytics.dispose);
  return analytics;
});

/// The live release (bootstrap JSON). The ENGINE overrides it (`releaseConfigProvider.overrideWith(...)`) so core blocks
/// and services can read `features`, `languages`, `auth`, `update`, `store` without depending on engine internals.
final releaseConfigProvider = Provider<JsonMap>((ref) => emptyJson());

/// Push notifications (FCM). Firebase is optional: without its config files every call is a no-op.
final pushServiceProvider = Provider<PushService>((ref) {
  final service = PushService(
    api: ref.watch(apiClientProvider),
    storage: ref.watch(coreStorageProvider),
    release: () => ref.read(releaseConfigProvider),
    locale: () => ref.read(languageProvider),
    analytics: () => ref.read(analyticsProvider),
  );
  ref.onDispose(service.dispose);
  return service;
});

/// Deep links from notification taps (cold start, background and the in-app banner). The ENGINE routes them.
final pushLinkStreamProvider = Provider<Stream<DeepLink>>((ref) => ref.watch(pushServiceProvider).links);

/// Per-user data owned outside core (catalog recent searches, the engine's data cache, commerce's last placed order …).
/// The app overrides it (lib/app/app.dart `engineOverrides`); every sign-out runs each cleaner, best effort.
final signOutCleanersProvider = Provider<List<FutureOr<void> Function()>>((ref) => const []);

/// Await once at boot (the engine's splash): loads the device session and restores the signed-in user.
final coreReadyProvider = FutureProvider<void>((ref) async {
  await ref.read(clientSessionProvider).load();
  await ref.read(authProvider.notifier).restore();
  unawaited(ref.read(pushServiceProvider).init());
});

Future<void> _quietly(Future<void> Function() f) async {
  try {
    await f();
  } catch (_) {
    // best-effort side effect (merge, device registration …); the main flow already succeeded
  }
}

// ---------------------------------------------------------------------------------------------------- auth
enum AuthStatus { unknown, guest, authenticated }

class AuthState {
  const AuthState({this.status = AuthStatus.unknown, this.user});
  final AuthStatus status;
  final User? user;
  bool get isLoggedIn => status == AuthStatus.authenticated && user != null;
}

/// Session + tokens. Tokens live in secure storage; the access token is refreshed transparently (single in-flight
/// refresh). After login/register it merges the guest cart and wishlist and registers the push device.
class AuthController extends Notifier<AuthState> {
  static const _userKey = 'ac.user';

  ClientSession get _session => ref.read(clientSessionProvider);
  AuthApi get _api => AuthApi(ref.read(apiClientProvider));

  @override
  AuthState build() {
    final sub = ref.read(clientSessionProvider).events.listen((_) {
      if (state.status != AuthStatus.guest) unawaited(_becomeGuest());
    });
    ref.onDispose(sub.cancel);
    return const AuthState();
  }

  Future<void> restore() async {
    await _session.load();
    if (!_session.hasTokens) {
      state = const AuthState(status: AuthStatus.guest);
      return;
    }
    final cached = await _cachedUser();
    if (cached != null) state = AuthState(status: AuthStatus.authenticated, user: cached);
    try {
      setUser(await ref.read(accountRepositoryProvider).me());
    } on ApiException catch (e) {
      if (!e.isNetwork && (e.status == 401 || e.status == 403)) {
        await _becomeGuest();
      } else if (state.status == AuthStatus.unknown) {
        state = const AuthState(status: AuthStatus.guest);
      }
    }
  }

  Future<User> login(String emailOrUsername, String password) async => _signedIn(await _api.login(emailOrUsername, password), 'password');

  Future<User> register({required String email, required String password, String firstName = '', String lastName = '', String phone = ''}) async =>
      _signedIn(await _api.register(email: email, password: password, firstName: firstName, lastName: lastName, phone: phone), 'register');

  /// provider: google | apple | facebook
  Future<User> social({required String provider, required String idToken, String? firstName, String? lastName, String? nonce}) async =>
      _signedIn(await _api.social(provider: provider, idToken: idToken, firstName: firstName, lastName: lastName, nonce: nonce), provider);

  /// Signs in with an auth result produced elsewhere (`POST /checkout` with account creation returns `auth`).
  Future<User?> signInWithAuthResult(JsonMap auth, {String method = 'checkout'}) async {
    final result = AuthResult.fromJson(auth);
    if (result.tokens.accessToken.isEmpty || result.user.id <= 0) return null;
    return _signedIn(result, method);
  }

  Future<User> _signedIn(AuthResult r, String method) async {
    await _session.saveTokens(r.tokens);
    await _cacheUser(r.user);
    state = AuthState(status: AuthStatus.authenticated, user: r.user);
    await _quietly(() => ref.read(cartProvider.notifier).mergeGuestCart());
    await _quietly(() => ref.read(wishlistProvider.notifier).mergeOnLogin());
    await _quietly(() => ref.read(pushServiceProvider).registerDevice());
    final signup = method == 'register' || r.created;
    ref.read(analyticsProvider).track(signup ? 'signup' : 'login', props: {'method': method});
    return r.user;
  }

  Future<void> logout() async {
    // a refresh still in flight must land (or fail) BEFORE the tokens are revoked and cleared; its late answer is
    // also dropped by the session generation check (ClientSession.saveTokensIf)
    final api = ref.read(apiClientProvider);
    if (api is DioApiClient) await api.settleRefresh().timeout(const Duration(seconds: 5), onTimeout: () {});
    final refresh = _session.refreshToken;
    if (_session.hasTokens) await _quietly(() => _api.logout(refresh));
    await _becomeGuest();
  }

  Future<void> forgotPassword(String email) async {
    await _api.forgot(email);
  }

  Future<void> deleteAccount({String? password}) async {
    await _api.deleteAccount(password);
    await _becomeGuest();
  }

  Future<void> refreshUser() async {
    if (!_session.hasTokens) return;
    try {
      setUser(await ref.read(accountRepositoryProvider).me());
    } on ApiException catch (e) {
      if (!e.isNetwork && (e.status == 401 || e.status == 403)) {
        await _becomeGuest();
      } else {
        rethrow;
      }
    }
  }

  /// used after profile edits
  void setUser(User user) {
    state = AuthState(status: AuthStatus.authenticated, user: user);
    unawaited(_cacheUser(user));
  }

  /// Local sign-out: tokens, cached user, guest cart token, wishlist (server copy AND device list), recently viewed,
  /// queued analytics and every registered [signOutCleanersProvider] cleaner (recent searches, data cache, last order);
  /// then the device is registered again as a GUEST (POST /me/devices without a bearer, best effort).
  Future<void> _becomeGuest() async {
    await _session.clearTokens();
    await _session.setCartToken(null);
    await _session.storage.secure.write(_userKey, null);
    state = const AuthState(status: AuthStatus.guest);
    await _quietly(() => _session.storage.prefs.setStringList(StorageKeys.guestWishlist, null));
    ref.read(wishlistProvider.notifier).resetToGuest();
    await _quietly(() => ref.read(recentlyViewedProvider.notifier).clear());
    final analytics = ref.read(analyticsProvider);
    if (analytics is QueuedAnalytics) analytics.clear();
    for (final clean in ref.read(signOutCleanersProvider)) {
      await _quietly(() async => clean());
    }
    ref.read(cartProvider.notifier).setCart(Cart.empty);
    await _quietly(() => ref.read(cartProvider.notifier).refresh());
    await _quietly(() => ref.read(pushServiceProvider).registerDevice());
  }

  Future<void> _cacheUser(User u) => _session.storage.secure.write(_userKey, jsonEncode(u.toJson()));

  Future<User?> _cachedUser() async {
    final raw = await _session.storage.secure.read(_userKey);
    if (raw == null) return null;
    try {
      final user = User.fromJson(asMap(jsonDecode(raw)));
      return user.id > 0 ? user : null;
    } catch (_) {
      return null;
    }
  }
}

final authProvider = NotifierProvider<AuthController, AuthState>(AuthController.new);

// ---------------------------------------------------------------------------------------------------- cart
/// Server-side cart (guest = signed cart token, signed-in = account). Every mutation returns after the server
/// answered and updates `state`; errors are thrown as [ApiException] (state keeps the last good cart).
class CartController extends Notifier<AsyncValue<Cart>> {
  Future<void> _queue = Future<void>.value();

  CartApi get _api => CartApi(ref.read(apiClientProvider));

  @override
  AsyncValue<Cart> build() {
    try {
      final listener = AppLifecycleListener(onResume: () => unawaited(_quietly(refresh)));
      ref.onDispose(listener.dispose);
    } catch (_) {
      // no widgets binding (pure unit tests): no resume hook
    }
    Future<void>.microtask(() => _quietly(refresh));
    return const AsyncLoading<Cart>();
  }

  Cart get cart => state.valueOrNull ?? Cart.empty;

  /// Serialises mutations so responses can never be applied out of order. No optimistic updates.
  Future<CartMutation> _run(Future<CartMutation> Function() op) {
    final completer = Completer<CartMutation>();
    _queue = _queue.then((_) async {
      final previous = state;
      if (previous.hasValue) state = const AsyncLoading<Cart>().copyWithPrevious(previous);
      try {
        final m = await op();
        state = AsyncData(m.cart);
        completer.complete(m);
      } catch (e, st) {
        state = previous.hasValue ? previous : AsyncError<Cart>(e, st);
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  /// Replaces the cart with a server response obtained elsewhere (checkout, reorder).
  void setCart(Cart cart) => state = AsyncData(cart);

  Future<void> refresh() async {
    final session = ref.read(clientSessionProvider);
    await session.load();
    if (ref.read(authProvider).isLoggedIn && (session.cartToken ?? '').isNotEmpty) {
      await mergeGuestCart();
      return;
    }
    await _run(_api.get);
  }

  /// returns the cart item key of the added line
  Future<String?> add({required int productId, int variationId = 0, int quantity = 1, Map<String, String> attributes = const {}}) async {
    final m = await _run(() => _api.add(productId: productId, variationId: variationId, quantity: quantity, attributes: attributes));
    ref.read(analyticsProvider).track('add_to_cart', props: {'productId': productId, if (variationId > 0) 'variationId': variationId, 'qty': quantity});
    return strOrNull(m.json['addedKey']);
  }

  Future<void> setQuantity(String itemKey, int quantity) async {
    if (quantity <= 0) return remove(itemKey);
    await _run(() => _api.update(itemKey, quantity));
  }

  Future<void> remove(String itemKey) async {
    final line = cart.items.where((i) => i.key == itemKey).firstOrNull;
    await _run(() => _api.remove(itemKey));
    if (line != null) ref.read(analyticsProvider).track('remove_from_cart', props: {'productId': line.productId, 'qty': line.qty});
  }

  Future<void> clear() async => _run(_api.clear);
  Future<void> applyCoupon(String code) async => _run(() => _api.applyCoupon(code));
  Future<void> removeCoupon(String code) async => _run(() => _api.removeCoupon(code));

  /// country/state/postcode/city are enough to price shipping; pass full addresses at checkout
  Future<void> setCustomer({Address? billing, Address? shipping, bool shipToDifferent = false}) async {
    JsonMap? clean(Address? a) => a == null ? null : (a.toJson()..remove('id')..remove('label')..remove('isDefaultBilling')..remove('isDefaultShipping'));
    await _run(() => _api.customer(billing: clean(billing), shipping: clean(shipping), shipToDifferent: shipToDifferent));
  }

  Future<void> selectShipping({required String packageId, required String rateId}) async => _run(() => _api.shipping(packageId, rateId));

  Future<void>? _merging;

  /// call after login: moves the guest cart into the account cart (concurrent calls share one merge)
  Future<void> mergeGuestCart() => _merging ??= _mergeGuestCart().whenComplete(() => _merging = null);

  Future<void> _mergeGuestCart() async {
    final session = ref.read(clientSessionProvider);
    await session.load();
    if ((session.cartToken ?? '').isEmpty) {
      await _run(_api.get);
      return;
    }
    try {
      await _run(_api.merge);
      await session.setCartToken(null);
    } on ApiException catch (e) {
      // keep the guest token only when the server was not reached (merge is retried by the next refresh)
      if (!e.isNetwork) await session.setCartToken(null);
      rethrow;
    }
  }
}

final cartProvider = NotifierProvider<CartController, AsyncValue<Cart>>(CartController.new);

/// Unit count for badges.
final cartCountProvider = Provider<int>((ref) => ref.watch(cartProvider).valueOrNull?.count ?? 0);

// ---------------------------------------------------------------------------------------------------- wishlist
class WishlistState {
  const WishlistState({this.ids = const {}, this.loaded = false});
  final Set<int> ids;
  final bool loaded;
  bool has(int productId) => ids.contains(productId);
}

/// Guests keep ids on the device; signed-in users sync with the server; ids merge on login. `toggle` is optimistic
/// (rolls back + rethrows on failure) and returns the NEW state (true = now in wishlist).
class WishlistController extends Notifier<WishlistState> {
  CoreStorage get _storage => ref.read(coreStorageProvider);
  WishlistApi get _api => WishlistApi(ref.read(apiClientProvider));
  bool get _signedIn => ref.read(authProvider).isLoggedIn;

  @override
  WishlistState build() {
    final storage = ref.read(coreStorageProvider);
    if (!storage.isReady) {
      Future<void>.microtask(() async {
        await storage.init();
        if (!_signedIn) state = WishlistState(ids: _guestIds(), loaded: true);
      });
    }
    if (ref.read(authProvider).isLoggedIn) Future<void>.microtask(() => _quietly(refresh));
    return WishlistState(ids: storage.isReady ? _guestIdsOf(storage) : const {}, loaded: storage.isReady && !ref.read(authProvider).isLoggedIn);
  }

  static Set<int> _guestIdsOf(CoreStorage s) => {for (final e in s.prefs.getStringList(StorageKeys.guestWishlist) ?? const <String>[]) ?int.tryParse(e)};
  Set<int> _guestIds() => _guestIdsOf(_storage);
  Future<void> _saveGuest(Set<int> ids) => _storage.prefs.setStringList(StorageKeys.guestWishlist, ids.isEmpty ? null : [for (final i in ids) '$i']);

  Future<bool> toggle(int productId) async {
    final previous = state;
    final adding = !previous.has(productId);
    final next = {...previous.ids};
    adding ? next.add(productId) : next.remove(productId);
    state = WishlistState(ids: next, loaded: previous.loaded);
    try {
      if (_signedIn) {
        final ids = adding ? await _api.add(productId) : await _api.remove(productId);
        state = WishlistState(ids: ids, loaded: true);
      } else {
        await _saveGuest(next);
      }
    } catch (_) {
      state = previous;
      rethrow;
    }
    if (adding) ref.read(analyticsProvider).track('wishlist_add', props: {'productId': productId});
    return adding;
  }

  Future<void> refresh() async {
    if (_signedIn) {
      state = WishlistState(ids: await _api.ids(), loaded: true);
    } else {
      await _storage.init();
      state = WishlistState(ids: _guestIds(), loaded: true);
    }
  }

  /// After sign-in: pushes the device-local ids to the account, then clears them locally.
  Future<void> mergeOnLogin() async {
    await _storage.init();
    final guest = _guestIds();
    if (guest.isEmpty) {
      await refresh();
      return;
    }
    state = WishlistState(ids: await _api.merge(guest), loaded: true);
    await _saveGuest(const {});
  }

  /// After sign-out: back to the (empty) device list.
  void resetToGuest() => state = WishlistState(ids: _storage.isReady ? _guestIds() : const {}, loaded: true);
}

final wishlistProvider = NotifierProvider<WishlistController, WishlistState>(WishlistController.new);

// ---------------------------------------------------------------------------------------------------- misc
/// Recently viewed product ids (newest first, max 20, persisted).
class RecentlyViewedController extends Notifier<List<int>> {
  static const max = 20;

  @override
  List<int> build() {
    final storage = ref.read(coreStorageProvider);
    // release `features.recentlyViewed` off: nothing is shown or recorded, and what an earlier release stored is erased
    if (!ref.watch(appFeaturesProvider.select((f) => f.recentlyViewed))) {
      Future<void>.microtask(() => _quietly(() async {
            await storage.init();
            await storage.prefs.setStringList(StorageKeys.recentlyViewed, null);
          }));
      return const [];
    }
    if (!storage.isReady) {
      Future<void>.microtask(() async {
        await storage.init();
        state = _merge(state, _read(storage));
      });
      return const [];
    }
    return _read(storage);
  }

  static List<int> _read(CoreStorage s) => [for (final e in s.prefs.getStringList(StorageKeys.recentlyViewed) ?? const <String>[]) ?int.tryParse(e)].take(max).toList();
  static List<int> _merge(List<int> first, List<int> then) => {...first, ...then}.take(max).toList();

  /// Sign-out: forget the list (memory and disk).
  Future<void> clear() async {
    state = const [];
    await ref.read(coreStorageProvider).prefs.setStringList(StorageKeys.recentlyViewed, null);
  }

  void add(int productId) {
    if (productId <= 0 || !ref.read(appFeaturesProvider).recentlyViewed) return;
    state = _merge([productId], state);
    final storage = ref.read(coreStorageProvider);
    unawaited(_quietly(() => storage.prefs.setStringList(StorageKeys.recentlyViewed, [for (final i in state) '$i'])));
  }
}

final recentlyViewedProvider = NotifierProvider<RecentlyViewedController, List<int>>(RecentlyViewedController.new);

/// Unread notifications badge.
final unreadNotificationsProvider = Provider<int>((ref) => ref.watch(authProvider).user?.notificationsUnread ?? 0);

/// Site / API configuration (see lib/app/config.dart).
JsonMap emptyJson() => <String, dynamic>{};

// ---------------------------------------------------------------------------------------------------- shared UI state
/// Active language code (en, ar …). The engine sets it from the release + user choice; the API client sends it as X-AC-Lang.
final languageProvider = StateProvider<String>((ref) => 'en');

/// 'system' | 'light' | 'dark' (user choice from settings.list; persisted by the engine)
final themeModeProvider = StateProvider<String>((ref) => 'system');

/// Set while the app shows an unpublished draft (QR / appcanvas://preview link). `token` is sent as X-AC-Preview.
class PreviewSession {
  const PreviewSession({required this.site, required this.token});
  final String site;
  final String token;
}

final previewSessionProvider = StateProvider<PreviewSession?>((ref) => null);
