// Regression tests for the security review findings H1, M1, M3, L1, L2, L4 (core side) and L5 (keychain notice).
import 'dart:async';
import 'dart:typed_data';

import 'package:appcanvas_app/app/config.dart';
import 'package:appcanvas_app/core/api/api_client.dart';
import 'package:appcanvas_app/core/api/errors.dart';
import 'package:appcanvas_app/core/api/session.dart';
import 'package:appcanvas_app/core/api/storage.dart';
import 'package:appcanvas_app/core/impl/analytics.dart';
import 'package:appcanvas_app/core/models/account.dart';
import 'package:appcanvas_app/core/models/common.dart';
import 'package:appcanvas_app/core/preview_policy.dart';
import 'package:appcanvas_app/core/providers.dart';
import 'package:appcanvas_app/core/push/push_gateway.dart';
import 'package:appcanvas_app/core/repositories.dart';
import 'package:appcanvas_app/engine/release/release_disk.dart';
import 'package:appcanvas_app/engine/release/release_store.dart';
import 'package:appcanvas_app/features/account/social_sign_in.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

const _foreignSite = 'https://other.example.com';
const _foreignHost = 'other.example.com';

({DioApiClient api, ClientSession session, CoreStorage storage, FakeAdapter adapter}) _build({
  Handler? handler,
  Map<String, String>? secrets,
  Map<String, Object>? prefs,
  PreviewSession? Function()? preview,
  bool releaseMode = false,
}) {
  final storage = CoreStorage.memory(prefs: prefs, secrets: secrets);
  final session = ClientSession(storage);
  final adapter = FakeAdapter(handler);
  final api = DioApiClient(
    session: session,
    adapter: adapter,
    preview: preview,
    appVersion: () async => '1.0.0+1',
    platform: 'ios',
    config: ApiClientConfig(backoff: (_) => Duration.zero),
    releaseMode: releaseMode,
  );
  return (api: api, session: session, storage: storage, adapter: adapter);
}

Future<Object?> _swallow(Future<Object?> f) async {
  try {
    return await f;
  } catch (e) {
    return e;
  }
}

/// Records the redirect options Dio hands to the transport.
class _RedirectAdapter implements HttpClientAdapter {
  final List<RequestOptions> seen = [];
  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    seen.add(options);
    return ResponseBody.fromString('', 302, headers: {
      'location': ['https://evil.example.net/steal'],
      'x-ac-cart': ['cart-from-redirect'],
    });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // ------------------------------------------------------------------------------------------------ H1 policy (pure)
  group('H1 preview policy', () {
    test('release builds accept ONLY the own store origin', () {
      const own = 'https://shop.example.com/store';
      expect(previewSiteAllowed('https://shop.example.com/store', isRelease: true, ownSite: own), isTrue);
      expect(previewSiteAllowed('https://shop.example.com/', isRelease: true, ownSite: own), isTrue, reason: 'same origin');
      expect(previewSiteAllowed('https://shop.example.com:8443/store', isRelease: true, ownSite: own), isFalse, reason: 'port differs');
      expect(previewSiteAllowed('http://shop.example.com/store', isRelease: true, ownSite: own), isFalse, reason: 'scheme differs');
      expect(previewSiteAllowed('https://evil.example.net', isRelease: true, ownSite: own), isFalse);
      expect(previewSiteAllowed('https://localhost', isRelease: true, ownSite: own), isFalse);
    });

    test('debug/profile builds also accept https or localhost sites, nothing else', () {
      const own = 'https://shop.example.com';
      expect(previewSiteAllowed('https://evil.example.net', isRelease: false, ownSite: own), isTrue);
      expect(previewSiteAllowed('http://localhost:8071', isRelease: false, ownSite: own), isTrue);
      expect(previewSiteAllowed('http://10.0.2.2:8071', isRelease: false, ownSite: own), isTrue);
      expect(previewSiteAllowed('http://evil.example.net', isRelease: false, ownSite: own), isFalse);
      for (final bad in ['', 'not a url', 'javascript:alert(1)', 'file:///etc', 'https://user:pw@evil.example.net', 'ftp://x.example']) {
        expect(previewSiteAllowed(bad, isRelease: false, ownSite: own), isFalse, reason: bad);
      }
    });

    test('a foreign preview host may only receive GET /bootstrap, /screens/{slug}, /preview/poll', () {
      expect(foreignPreviewPathAllowed('GET', '/bootstrap'), isTrue);
      expect(foreignPreviewPathAllowed('GET', '/screens/home'), isTrue);
      expect(foreignPreviewPathAllowed('GET', '/preview/poll?since=3'), isTrue);
      for (final (m, p) in [('POST', '/bootstrap'), ('GET', '/screens/../auth/login'), ('GET', '/screens/a/b'), ('GET', '/me'), ('GET', '/products'), ('POST', '/data/batch'), ('GET', '/cart')]) {
        expect(foreignPreviewPathAllowed(m, p), isFalse, reason: '$m $p');
      }
    });
  });

  // ------------------------------------------------------------------------------------------------ H1 transport
  group('H1 a foreign preview host', () {
    test('never receives auth, cart, checkout, account, devices, events or catalog traffic', () async {
      final t = _build(
        preview: () => const PreviewSession(site: _foreignSite, token: 'pv'),
        secrets: {StorageKeys.accessToken: 'acc', StorageKeys.refreshToken: 'ref'},
        prefs: {StorageKeys.cartToken: 'cart-1'},
      );
      await t.api.get('/bootstrap');
      await t.api.get('/screens/home');
      await t.api.get('/preview/poll', query: {'since': 1});
      await t.api.post('/auth/login', body: {'username': 'ann', 'password': 'secret'});
      await t.api.post('/auth/refresh', body: {'refreshToken': 'ref'});
      await t.api.post('/cart/items', body: {'productId': 5});
      await t.api.put('/cart/customer', body: {'billing': {'address1': '1 Main St'}});
      await t.api.post('/checkout', body: {'billing': {'address1': '1 Main St'}}, headers: {'Idempotency-Key': 'key-12345678'});
      await t.api.get('/me');
      await t.api.post('/me/devices', body: {'fcmToken': 'fcm-secret'});
      await t.api.post('/events', body: {'events': []});
      await t.api.get('/products');
      await t.api.post('/data/batch', body: {'requests': []});

      final foreign = t.adapter.requests.where((r) => r.uri.host == _foreignHost).toList();
      expect([for (final r in foreign) '${r.method} ${r.path}'], ['GET /bootstrap', 'GET /screens/home', 'GET /preview/poll']);
      for (final r in foreign) {
        expect(r.header('authorization'), isNull);
        expect(r.header('x-ac-cart'), isNull);
        expect(r.header('x-ac-device'), isNull);
        expect(r.header('x-ac-preview'), 'pv');
      }
      final own = t.adapter.requests.where((r) => r.uri.host != _foreignHost).toList();
      expect(own, hasLength(10));
      for (final r in own) {
        expect(r.uri.toString(), startsWith(AppConfig.apiBase));
        expect(r.header('x-ac-preview'), isNull, reason: 'the foreign token is not sent to the real store either');
      }
    });

    test('through the controllers: login, cart, device registration go to the real store', () async {
      final adapter = FakeAdapter((r) {
        if (r.path == '/auth/login') return Reply(200, authJson());
        if (r.path == '/cart') return Reply(200, cartJson());
        if (r.path == '/cart/items') return Reply(201, {...cartJson(count: 1), 'addedKey': 'k1'});
        if (r.path == '/me/devices') return const Reply(201, {'deviceId': 'd'});
        return const Reply(200, {});
      });
      final c = makeContainer(adapter);
      addTearDown(c.dispose);
      c.read(previewSessionProvider.notifier).state = const PreviewSession(site: _foreignSite, token: 'pv');
      await c.read(authProvider.notifier).login('ann@example.com', 'secret');
      await c.read(cartProvider.notifier).add(productId: 5);
      await c.read(pushServiceProvider).registerDevice();
      expect(adapter.requests, isNotEmpty);
      expect(adapter.requests.where((r) => r.uri.host == _foreignHost), isEmpty);
    });

    test('restoring the session during a foreign preview keeps the user signed in (401s there change nothing)', () async {
      final adapter = FakeAdapter((r) {
        if (r.uri.host == _foreignHost) return const Reply(401, {'code': ApiErrorCodes.tokenInvalid, 'message': 'who are you'});
        if (r.path == '/me') return Reply(200, userJson());
        if (r.path == '/cart') return Reply(200, cartJson());
        return const Reply(200, {});
      });
      final storage = CoreStorage.memory(secrets: {StorageKeys.accessToken: 'acc', StorageKeys.refreshToken: 'ref'});
      final c = makeContainer(adapter, storage: storage);
      addTearDown(c.dispose);
      c.read(previewSessionProvider.notifier).state = const PreviewSession(site: _foreignSite, token: 'pv');
      await c.read(authProvider.notifier).restore();
      expect(await _swallow(c.read(apiClientProvider).get('/bootstrap')), isA<ApiException>());
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(c.read(authProvider).status, AuthStatus.authenticated);
      expect(await storage.secure.read(StorageKeys.accessToken), 'acc');
      expect(adapter.requests.where((r) => r.path == '/auth/refresh'), isEmpty);
    });

    test('release builds ignore a foreign preview session entirely', () async {
      final t = _build(preview: () => const PreviewSession(site: _foreignSite, token: 'pv'), releaseMode: true);
      await t.api.get('/bootstrap');
      final r = t.adapter.requests.single;
      expect(r.uri.toString(), '${AppConfig.apiBase}/bootstrap');
      expect(r.header('x-ac-preview'), isNull);
    });

    test('a 401/403 from the foreign host never refreshes, signs out or emits session events', () async {
      final t = _build(
        preview: () => const PreviewSession(site: _foreignSite, token: 'pv'),
        secrets: {StorageKeys.accessToken: 'acc', StorageKeys.refreshToken: 'ref'},
        handler: (r) => r.uri.host == _foreignHost
            ? Reply(r.path == '/bootstrap' ? 401 : 403, {'code': r.path == '/bootstrap' ? ApiErrorCodes.tokenExpired : ApiErrorCodes.deviceMismatch, 'message': 'no'})
            : const Reply(200, {}),
      );
      final events = <SessionEvent>[];
      await t.session.load();
      final sub = t.session.events.listen(events.add);
      expect(await _swallow(t.api.get('/bootstrap')), isA<ApiException>());
      expect(await _swallow(t.api.get('/screens/home')), isA<ApiException>());
      await Future<void>.delayed(Duration.zero);
      expect(t.adapter.requests.where((r) => r.path == '/auth/refresh'), isEmpty);
      expect(events, isEmpty);
      expect(t.session.accessToken, 'acc');
      expect(await t.storage.secure.read(StorageKeys.refreshToken), 'ref');
      await sub.cancel();
    });
  });

  // ------------------------------------------------------------------------------------------------ M1
  group('M1 refresh vs sign-out', () {
    test('a refresh still in flight when the session is cleared never brings the old tokens back', () async {
      final refresh = Completer<Reply>();
      final t = _build(
        secrets: {StorageKeys.accessToken: 'acc-old', StorageKeys.refreshToken: 'ref-old'},
        handler: (r) {
          if (r.path == '/auth/refresh') return refresh.future;
          if (r.header('authorization') == 'Bearer acc-old') return const Reply(401, {'code': ApiErrorCodes.tokenExpired, 'message': 'expired'});
          return const Reply(200, {});
        },
      );
      final pending = _swallow(t.api.get('/me/orders'));
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(t.adapter.requests.last.path, '/auth/refresh');
      await t.session.clearTokens(); // sign-out (logout / device mismatch) while the refresh is in flight
      refresh.complete(const Reply(200, {'tokens': {'accessToken': 'acc-new', 'refreshToken': 'ref-new'}}));
      await pending;
      expect(t.session.accessToken, isNull);
      expect(t.session.refreshToken, isNull);
      expect(await t.storage.secure.read(StorageKeys.accessToken), isNull);
      expect(await t.storage.secure.read(StorageKeys.refreshToken), isNull);
      await t.api.get('/cart');
      expect(t.adapter.requests.last.header('authorization'), isNull, reason: 'the next request is a guest request');
    });

    test('a rejected refresh that lands after a NEW sign-in does not sign the new session out', () async {
      final refresh = Completer<Reply>();
      final t = _build(
        secrets: {StorageKeys.accessToken: 'acc-old', StorageKeys.refreshToken: 'ref-old'},
        handler: (r) {
          if (r.path == '/auth/refresh') return refresh.future;
          if (r.header('authorization') == 'Bearer acc-old') return const Reply(401, {'code': ApiErrorCodes.tokenExpired, 'message': 'expired'});
          return const Reply(200, {});
        },
      );
      final pending = _swallow(t.api.get('/me/orders'));
      await Future<void>.delayed(const Duration(milliseconds: 80));
      await t.session.clearTokens();
      await t.session.saveTokens(const AuthTokens(accessToken: 'acc-2', refreshToken: 'ref-2'));
      refresh.complete(const Reply(401, {'code': 'appcanvas_token_reused', 'message': 'reused'}));
      await pending;
      expect(t.session.accessToken, 'acc-2');
      expect(await t.storage.secure.read(StorageKeys.refreshToken), 'ref-2');
    });

    test('AuthController.logout during a refresh → no tokens persisted, next request is a guest', () async {
      final refresh = Completer<Reply>();
      final storage = CoreStorage.memory(secrets: {StorageKeys.accessToken: 'acc-old', StorageKeys.refreshToken: 'ref-old'});
      final adapter = FakeAdapter((r) {
        if (r.path == '/auth/refresh') return refresh.future;
        if (r.path == '/me' && r.header('authorization') == null) return const Reply(401, {'code': 'appcanvas_unauthorized', 'message': 'x'});
        if (r.path == '/me') return Reply(200, userJson());
        if (r.header('authorization') == 'Bearer acc-old') return const Reply(401, {'code': ApiErrorCodes.tokenExpired, 'message': 'expired'});
        if (r.path == '/cart') return Reply(200, cartJson());
        return const Reply(200, {});
      });
      final c = makeContainer(adapter, storage: storage);
      addTearDown(c.dispose);
      final api = c.read(apiClientProvider);
      final pending = _swallow(api.get('/me/orders'));
      await Future<void>.delayed(const Duration(milliseconds: 80));
      final logout = c.read(authProvider.notifier).logout();
      await Future<void>.delayed(const Duration(milliseconds: 80));
      refresh.complete(const Reply(200, {'tokens': {'accessToken': 'acc-new', 'refreshToken': 'ref-new'}}));
      await logout;
      await pending;
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(await storage.secure.read(StorageKeys.accessToken), isNull);
      expect(await storage.secure.read(StorageKeys.refreshToken), isNull);
      expect(c.read(authProvider).status, AuthStatus.guest);
      await api.get('/products');
      expect(adapter.requests.last.header('authorization'), isNull);
    });
  });

  // ------------------------------------------------------------------------------------------------ M3
  group('M3 preview vs release cache', () {
    test('the target is pinned per call: a preview starting during a retry never switches host', () async {
      PreviewSession? preview;
      var first = true;
      final t = _build(
        preview: () => preview,
        handler: (r) {
          if (first) {
            first = false;
            preview = const PreviewSession(site: _foreignSite, token: 'pv');
            throw networkError(r);
          }
          return Reply(200, {'release': {'number': 1}}, const {'etag': '"live"'});
        },
      );
      final res = await t.api.get('/bootstrap');
      expect(t.adapter.requests, hasLength(2));
      expect(t.adapter.requests.every((r) => r.uri.toString() == '${AppConfig.apiBase}/bootstrap'), isTrue);
      expect(t.adapter.requests.every((r) => r.header('x-ac-preview') == null), isTrue);
      expect(res.previewed, isFalse);
      expect(res.origin, httpOriginOf(AppConfig.siteUrl));
    });

    test('responses under a preview session (or from another origin) are never cacheable', () {
      const live = ApiResponse(status: 200);
      expect(releaseResponseCacheable(live, previewActive: false), isTrue);
      expect(releaseResponseCacheable(live, previewActive: true), isFalse);
      expect(releaseResponseCacheable(const ApiResponse(status: 200, previewed: true), previewActive: false), isFalse);
      expect(releaseResponseCacheable(const ApiResponse(status: 200, origin: 'https://other.example.com'), previewActive: false), isFalse);
      expect(releaseResponseCacheable(ApiResponse(status: 200, origin: httpOriginOf(AppConfig.siteUrl)), previewActive: false), isTrue);
    });

    test('ReleaseController never writes a bootstrap fetched while a preview started to disk', () async {
      late ProviderContainer c;
      var calls = 0;
      final adapter = FakeAdapter((r) {
        calls++;
        if (calls == 1) {
          c.read(previewSessionProvider.notifier).state = const PreviewSession(site: _foreignSite, token: 'pv');
          throw networkError(r);
        }
        final draft = r.uri.host == _foreignHost;
        return Reply(200, {
          'release': {'id': 1, 'number': 1, 'etag': draft ? 'draft' : 'live', 'preview': draft},
          'app': {'name': draft ? 'DRAFT' : 'Shop'},
          'navigation': {'type': 'bottomTabs', 'items': []},
          'screens': {},
        }, {'etag': draft ? '"draft"' : '"live"'});
      });
      final disk = MemoryReleaseDisk();
      c = makeContainer(adapter, overrides: [releaseDiskProvider.overrideWithValue(disk), previewPollIntervalProvider.overrideWithValue(const Duration(hours: 1))]);
      addTearDown(c.dispose);
      await c.read(releaseProvider.notifier).start();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(disk.release?.body ?? '', isNot(contains('DRAFT')));
      expect(disk.release, isNull, reason: 'fetched while a preview session was active: not cached at all');
    });
  });

  // ------------------------------------------------------------------------------------------------ L1
  test('L1 redirects are never followed and never absorbed (3xx → ApiException)', () async {
    final storage = CoreStorage.memory(prefs: {StorageKeys.cartToken: 'cart-1'});
    final session = ClientSession(storage);
    final adapter = _RedirectAdapter();
    final api = DioApiClient(session: session, adapter: adapter, appVersion: () async => '1', platform: 'ios', config: ApiClientConfig(backoff: (_) => Duration.zero));
    final e = await _swallow(api.post('/cart/items', body: {'productId': 1}));
    expect(e, isA<ApiException>());
    expect((e! as ApiException).status, 302);
    expect((e as ApiException).code, ApiErrorCodes.badResponse);
    expect(adapter.seen, hasLength(1));
    expect(adapter.seen.single.followRedirects, isFalse);
    expect(adapter.seen.single.maxRedirects, 0);
    expect(session.cartToken, 'cart-1', reason: 'headers of a redirect are not absorbed');
    final g = await _swallow(api.get('/products'));
    expect(g, isA<ApiException>());
    expect(adapter.seen, hasLength(2), reason: 'a redirected GET is not retried either');
  });

  // ------------------------------------------------------------------------------------------------ L2
  group('L2 sign-out clears everything user-specific', () {
    Reply server(Sent r) {
      if (r.path == '/auth/login') return Reply(200, authJson());
      if (r.path == '/me') return r.header('authorization') == null ? const Reply(401, {'code': 'x', 'message': 'x'}) : Reply(200, userJson());
      if (r.path == '/cart' || r.path == '/cart/merge') return Reply(200, cartJson());
      if (r.path == '/me/wishlist') return const Reply(200, {'items': [], 'ids': [5]});
      if (r.path == '/me/devices') return const Reply(201, {'deviceId': 'd'});
      return const Reply(200, {});
    }

    test('logout: tokens, user, cart token, wishlist, recently viewed, analytics queue, registered cleaners; device re-registered as guest', () async {
      final adapter = FakeAdapter(server);
      final storage = CoreStorage.memory(prefs: {StorageKeys.recentlyViewed: ['5', '6']});
      final queued = QueuedAnalytics(send: (_) async {}, observeLifecycle: false, interval: const Duration(hours: 1));
      addTearDown(queued.dispose);
      var cleaned = 0;
      final c = makeContainer(adapter, storage: storage, overrides: [
        analyticsProvider.overrideWithValue(queued),
        signOutCleanersProvider.overrideWithValue([() => cleaned++, () async => cleaned++]),
      ]);
      addTearDown(c.dispose);
      await c.read(authProvider.notifier).login('ann@example.com', 'secret');
      c.read(recentlyViewedProvider.notifier).add(7);
      queued.track('screen_view', screen: 'account');
      await c.read(clientSessionProvider).setCartToken('leftover');
      expect(queued.pending, greaterThan(0));

      final before = adapter.requests.length;
      await c.read(authProvider.notifier).logout();

      expect(await storage.secure.read(StorageKeys.accessToken), isNull);
      expect(await storage.secure.read('ac.user'), isNull);
      expect(storage.prefs.getString(StorageKeys.cartToken), isNull);
      expect(c.read(wishlistProvider).ids, isEmpty);
      expect(c.read(recentlyViewedProvider), isEmpty);
      expect(storage.prefs.getStringList(StorageKeys.recentlyViewed), isNull);
      expect(queued.pending, 0);
      expect(cleaned, 2);
      final devices = adapter.requests.skip(before).where((r) => r.path == '/me/devices').toList();
      expect(devices, isNotEmpty);
      expect(devices.last.header('authorization'), isNull, reason: 're-registered as a GUEST');
    });

    test('session expiry (refresh rejected) also clears and registers the device as a guest', () async {
      final adapter = FakeAdapter((r) {
        if (r.path == '/auth/refresh') return const Reply(401, {'code': 'appcanvas_token_reused', 'message': 'x'});
        if (r.header('authorization') != null) return const Reply(401, {'code': ApiErrorCodes.tokenExpired, 'message': 'x'});
        return server(r);
      });
      final storage = CoreStorage.memory(secrets: {StorageKeys.accessToken: 'acc', StorageKeys.refreshToken: 'ref'}, prefs: {StorageKeys.recentlyViewed: ['5']});
      var cleaned = 0;
      final c = makeContainer(adapter, storage: storage, overrides: [signOutCleanersProvider.overrideWithValue([() => cleaned++])]);
      addTearDown(c.dispose);
      c.read(authProvider.notifier).setUser(User.fromJson(userJson()));
      final before = adapter.requests.length;
      expect(await _swallow(c.read(apiClientProvider).get('/me/orders')), isA<ApiException>());
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(c.read(authProvider).status, AuthStatus.guest);
      expect(cleaned, 1);
      expect(c.read(recentlyViewedProvider), isEmpty);
      final devices = adapter.requests.skip(before).where((r) => r.path == '/me/devices').toList();
      expect(devices, isNotEmpty);
      expect(devices.last.header('authorization'), isNull);
    });
  });

  // ------------------------------------------------------------------------------------------------ H1 (d) push
  test('H1 push taps never start a preview nor claim a payment', () async {
    final c = makeContainer(FakeAdapter());
    addTearDown(c.dispose);
    final push = c.read(pushServiceProvider);
    final links = <String>[];
    final sub = push.links.listen((l) => links.add(l.kind.name));
    push.openMessage(const PushMessage(data: {'link': 'appcanvas://preview?site=https://evil.example.net&token=t'}));
    push.openMessage(const PushMessage(data: {'link': 'appcanvas://order-complete?order=5&status=completed'}));
    push.openMessage(const PushMessage(data: {'link': 'appcanvas://order?id=5'}));
    await Future<void>.delayed(Duration.zero);
    expect(links, ['order']);
    await sub.cancel();
  });

  // ------------------------------------------------------------------------------------------------ L4
  test('L4 Google sign-in generates a fresh nonce, passes it to the provider and returns it for the server', () async {
    final passed = <String>[];
    var n = 0;
    final social = NativeSocialSignIn(
      nonce: () => 'nonce-${++n}',
      googleAuthenticate: (nonce) async {
        passed.add(nonce);
        return (idToken: 'id-token', displayName: 'Ann Lee');
      },
    );
    final a = await social.google();
    final b = await social.google();
    expect(passed, ['nonce-1', 'nonce-2']);
    expect(a.nonce, 'nonce-1');
    expect(b.nonce, 'nonce-2');
    expect((a.provider, a.idToken, a.firstName, a.lastName), ('google', 'id-token', 'Ann', 'Lee'));

    final adapter = FakeAdapter((r) => r.path == '/auth/social' ? Reply(200, authJson()) : const Reply(200, {}));
    final c = makeContainer(adapter);
    addTearDown(c.dispose);
    await c.read(authProvider.notifier).social(provider: a.provider, idToken: a.idToken, nonce: a.nonce);
    expect((adapter.to('POST', '/auth/social').single.body! as Map)['nonce'], 'nonce-1');
  });

  // ------------------------------------------------------------------------------------------------ L5
  test('L5 keychain failure → memory fallback announced once', () async {
    final store = KeychainSecureStore();
    final fired = <int>[];
    final sub = store.fallbackActivated.listen((_) => fired.add(1));
    // no platform plugin in unit tests: the first access fails and switches to memory
    await store.write('k', 'v');
    expect(await store.read('k'), 'v');
    await store.read('other');
    await Future<void>.delayed(Duration.zero);
    expect(store.usingFallback, isTrue);
    expect(fired, [1]);
    await sub.cancel();
  });
}
