import 'package:appcanvas_app/core/api/storage.dart';
import 'package:appcanvas_app/core/models/cart.dart';
import 'package:appcanvas_app/core/models/checkout.dart';
import 'package:appcanvas_app/core/models/common.dart';
import 'package:appcanvas_app/core/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

/// Minimal in-memory server for the controller flows.
class FakeServer {
  FakeServer();
  final adapter = FakeAdapter();
  int cartCount = 0;
  Set<int> wishlist = {};
  bool failWishlist = false;
  bool failCartAdd = false;
  final mergedWishlist = <List<Object?>>[];

  void install() {
    adapter.handler = (r) {
      final signedIn = r.header('authorization') != null;
      switch ((r.method, r.path)) {
        case ('POST', '/auth/login'):
          return Reply(200, authJson(access: 'acc-login', refresh: 'ref-login'));
        case ('POST', '/auth/register'):
          return Reply(201, {...authJson(id: 8, access: 'acc-reg', refresh: 'ref-reg'), 'passwordGenerated': false});
        case ('POST', '/auth/logout'):
          return const Reply(200, {'ok': true});
        case ('GET', '/me'):
          return signedIn ? Reply(200, userJson()) : const Reply(401, {'code': 'appcanvas_unauthorized', 'message': 'Sign in'});
        case ('GET', '/cart'):
          return Reply(200, cartJson(count: cartCount), signedIn ? const {} : const {'X-AC-Cart': 'guest-tok'});
        case ('POST', '/cart/items'):
          if (failCartAdd) return const Reply(409, {'code': 'appcanvas_out_of_stock', 'message': 'Sold out', 'data': {'status': 409}});
          cartCount += 1;
          return Reply(201, {...cartJson(count: cartCount), 'addedKey': 'k1'}, signedIn ? const {} : const {'X-AC-Cart': 'guest-tok-2'});
        case ('POST', '/cart/merge'):
          return Reply(200, {...cartJson(count: cartCount + 1), 'merged': {'added': 1}});
        case ('GET', '/me/wishlist'):
          return Reply(200, {'items': [], 'ids': wishlist.toList()});
        case ('POST', '/me/wishlist'):
          if (failWishlist) return const Reply(500, {'code': 'x', 'message': 'boom'});
          wishlist.add(r.body is Map ? (r.body as Map)['productId'] as int : 0);
          return Reply(201, {'ids': wishlist.toList(), 'count': wishlist.length});
        case ('POST', '/me/wishlist/merge'):
          mergedWishlist.add((r.body as Map)['ids'] as List<Object?>);
          wishlist.addAll(((r.body as Map)['ids'] as List).cast<int>());
          return Reply(200, {'ids': wishlist.toList(), 'count': wishlist.length});
        case ('POST', '/me/devices'):
          return const Reply(201, {'deviceId': 'd', 'userId': 0, 'push': false});
        case ('POST', '/checkout'):
          return Reply(201, {
            'order': fixtureMap('order'),
            'payment': {'type': 'none', 'statusUrl': 'http://localhost:8071/appcanvas/v1/pay/163/status?key=order_key_x'},
            'cart': cartJson(),
            'auth': authJson(id: 9, access: 'acc-co', refresh: 'ref-co'),
          }, {'Idempotent-Replayed': 'true'});
      }
      return const Reply(404, {'code': 'appcanvas_not_found', 'message': 'nope'});
    };
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeServer server;
  late CoreStorage storage;
  late RecordingAnalytics analytics;
  late ProviderContainer c;

  setUp(() {
    server = FakeServer()..install();
    storage = CoreStorage.memory();
    analytics = RecordingAnalytics();
    c = makeContainer(server.adapter, storage: storage, analytics: analytics);
  });
  tearDown(() => c.dispose());

  // fire-and-forget work of the controllers (they call the fake API) needs real time; 10 ms was too tight on a busy machine
  Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 80));

  group('auth', () {
    test('restore without tokens → guest', () async {
      await c.read(coreReadyProvider.future);
      expect(c.read(authProvider).status, AuthStatus.guest);
      expect(server.adapter.to('GET', '/me'), isEmpty);
    });

    test('restore with tokens → GET /me → authenticated', () async {
      await storage.secure.write(StorageKeys.accessToken, 'a');
      await storage.secure.write(StorageKeys.refreshToken, 'r');
      await c.read(authProvider.notifier).restore();
      expect(c.read(authProvider).isLoggedIn, isTrue);
      expect(c.read(authProvider).user!.email, 'ann@example.com');
    });

    test('login merges the guest cart (bearer + guest token), merges the wishlist, registers the device, tracks login', () async {
      await c.read(cartProvider.notifier).add(productId: 96);
      await settle();
      final guestToken = c.read(clientSessionProvider).cartToken;
      expect(guestToken, startsWith('guest-tok'));
      await c.read(wishlistProvider.notifier).toggle(48);
      await c.read(wishlistProvider.notifier).toggle(20);

      final user = await c.read(authProvider.notifier).login('ann@example.com', 'secret123');
      expect(user.id, 7);
      expect(c.read(authProvider).isLoggedIn, isTrue);
      expect(await storage.secure.read(StorageKeys.refreshToken), 'ref-login');

      final merge = server.adapter.to('POST', '/cart/merge').single;
      expect(merge.header('authorization'), 'Bearer acc-login');
      expect(merge.header('x-ac-cart'), guestToken);
      expect(c.read(clientSessionProvider).cartToken, isNull);
      expect(c.read(cartProvider).value!.count, 2);

      expect(server.mergedWishlist.single, unorderedEquals([48, 20]));
      expect(c.read(wishlistProvider).ids, {48, 20});
      expect(storage.prefs.getStringList(StorageKeys.guestWishlist), isNull);

      expect(server.adapter.to('POST', '/me/devices').last.header('authorization'), 'Bearer acc-login');
      expect(analytics.names, contains('login'));
      expect(server.adapter.to('POST', '/auth/login').single.body, {'login': 'ann@example.com', 'password': 'secret123'});
    });

    test('register tracks signup', () async {
      await c.read(authProvider.notifier).register(email: 'new@example.com', password: 'password1', firstName: 'N');
      expect(c.read(authProvider).user!.id, 8);
      expect(analytics.names, contains('signup'));
    });

    test('logout revokes the refresh token, clears session + cart token + wishlist, re-registers as guest', () async {
      await c.read(authProvider.notifier).login('ann@example.com', 'secret123');
      await c.read(wishlistProvider.notifier).toggle(5);
      await c.read(clientSessionProvider).setCartToken('stale');
      final devicesBefore = server.adapter.to('POST', '/me/devices').length;

      await c.read(authProvider.notifier).logout();
      final logout = server.adapter.to('POST', '/auth/logout').single;
      expect(logout.body, {'refreshToken': 'ref-login'});
      expect(c.read(authProvider).status, AuthStatus.guest);
      expect(c.read(clientSessionProvider).hasTokens, isFalse);
      expect(await storage.secure.read(StorageKeys.accessToken), isNull);
      expect(c.read(clientSessionProvider).cartToken, isNot('stale'));
      expect(c.read(wishlistProvider).ids, isEmpty);
      final devices = server.adapter.to('POST', '/me/devices').toList();
      expect(devices.length, greaterThan(devicesBefore));
      expect(devices.last.header('authorization'), isNull);
    });

    test('a rejected refresh signs the user out (no loop)', () async {
      await c.read(authProvider.notifier).login('ann@example.com', 'secret123');
      server.adapter.handler = (r) {
        if (r.path == '/auth/refresh') return const Reply(401, {'code': 'appcanvas_token_reused', 'message': 'x'});
        if (r.path == '/me') return const Reply(401, {'code': 'appcanvas_token_expired', 'message': 'x'});
        return const Reply(200, {});
      };
      await c.read(authProvider.notifier).refreshUser();
      await settle();
      expect(c.read(authProvider).status, AuthStatus.guest);
      expect(server.adapter.to('POST', '/auth/refresh'), hasLength(1));
    });

    test('checkout auth result signs in; Idempotent-Replayed is parsed; cart replaced', () async {
      final result = await c.read(checkoutRepositoryProvider).place(
            const CheckoutRequest(billing: {'firstName': 'A'}, paymentMethod: 'cod', createAccount: true, accountPassword: 'password1'),
            idempotencyKey: 'abcdef123456',
          );
      expect(result.replayed, isTrue);
      expect(result.order.id, 163);
      expect(server.adapter.to('POST', '/checkout').single.header('idempotency-key'), 'abcdef123456');
      expect(c.read(authProvider).user?.id, 9);
      expect(await storage.secure.read(StorageKeys.accessToken), 'acc-co');
      expect(c.read(cartProvider).value!.isEmpty, isTrue);
    });

    test('payStatus only follows this store\'s API urls', () async {
      server.adapter.handler = (r) => const Reply(200, {'id': 163, 'status': 'processing', 'paid': true});
      final s = await c.read(checkoutRepositoryProvider).payStatus('http://localhost:8071/appcanvas/v1/pay/163/status?key=order_key_x');
      expect(s.paid, isTrue);
      expect(server.adapter.requests.single.uri.queryParameters['key'], 'order_key_x');
      await expectLater(c.read(checkoutRepositoryProvider).payStatus('https://evil.example.com/appcanvas/v1/pay/1/status'), throwsA(isA<ApiException>()));
    });
  });

  group('cart', () {
    test('loads itself, an error keeps the last good cart and rethrows, no optimistic change', () async {
      server.cartCount = 1;
      final cart = c.read(cartProvider.notifier);
      await settle();
      expect(c.read(cartProvider).value!.count, 1);
      server.failCartAdd = true;
      await expectLater(cart.add(productId: 1), throwsA(isA<ApiException>().having((e) => e.code, 'code', 'appcanvas_out_of_stock')));
      expect(c.read(cartProvider).value!.count, 1);
      expect(c.read(cartProvider).hasError, isFalse);
    });

    test('errored cart state never throws: count 0, cart = last good cart or empty', () async {
      server.adapter.handler = (r) => throw networkError(r);
      final cart = c.read(cartProvider.notifier);
      await settle();
      expect(c.read(cartProvider).hasError, isTrue);
      expect(c.read(cartCountProvider), 0);
      expect(cart.cart.isEmpty, isTrue);
      server.install();
      server.cartCount = 2;
      await cart.refresh();
      expect(c.read(cartCountProvider), 2);
      cart.state = AsyncError<Cart>(Exception('x'), StackTrace.empty).copyWithPrevious(cart.state);
      expect(c.read(cartCountProvider), 2);
      expect(cart.cart.count, 2);
      cart.state = AsyncError<Cart>(Exception('x'), StackTrace.empty);
      expect(c.read(cartCountProvider), 0);
      expect(cart.cart, same(Cart.empty));
    });

    test('mutations are serialised (responses applied in order)', () async {
      c.read(cartProvider.notifier);
      await settle();
      final f = [for (var i = 0; i < 3; i++) c.read(cartProvider.notifier).add(productId: 96)];
      final keys = await Future.wait(f);
      expect(keys, ['k1', 'k1', 'k1']);
      expect(c.read(cartProvider).value!.count, 3);
      expect(c.read(cartCountProvider), 3);
      expect(analytics.names.where((n) => n == 'add_to_cart'), hasLength(3));
    });
  });

  group('wishlist', () {
    test('guest toggles persist on the device', () async {
      expect(await c.read(wishlistProvider.notifier).toggle(3), isTrue);
      expect(storage.prefs.getStringList(StorageKeys.guestWishlist), ['3']);
      expect(await c.read(wishlistProvider.notifier).toggle(3), isFalse);
      expect(c.read(wishlistProvider).has(3), isFalse);
      expect(server.adapter.to('POST', '/me/wishlist'), isEmpty);
    });

    test('signed-in toggle is optimistic and rolls back on failure', () async {
      await c.read(authProvider.notifier).login('ann@example.com', 'secret123');
      server.failWishlist = true;
      final future = c.read(wishlistProvider.notifier).toggle(77);
      expect(c.read(wishlistProvider).has(77), isTrue);
      await expectLater(future, throwsA(isA<ApiException>()));
      expect(c.read(wishlistProvider).has(77), isFalse);
      server.failWishlist = false;
      expect(await c.read(wishlistProvider.notifier).toggle(77), isTrue);
      expect(c.read(wishlistProvider).has(77), isTrue);
      expect(analytics.names, contains('wishlist_add'));
    });
  });

  test('recently viewed: newest first, unique, max 20, persisted', () async {
    final rv = c.read(recentlyViewedProvider.notifier);
    for (var i = 1; i <= 25; i++) {
      rv.add(i);
    }
    rv.add(10);
    await settle();
    final list = c.read(recentlyViewedProvider);
    expect(list.first, 10);
    expect(list, hasLength(20));
    expect(list.toSet(), hasLength(20));
    expect(storage.prefs.getStringList(StorageKeys.recentlyViewed)!.first, '10');
  });
}
