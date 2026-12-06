// GET /me/summary: the model, the REST repository and the shared controller (docs/ACCOUNT_LAYOUTS.md §5, docs/ENGINE.md
// "Account layout blocks"): guests never ask, 15 s cache, sign-in / sign-out, events, failures and an old server.
import 'dart:async';

import 'package:appcanvas_app/core/models/account.dart';
import 'package:appcanvas_app/core/models/cart.dart';
import 'package:appcanvas_app/core/models/common.dart';
import 'package:appcanvas_app/core/models/summary.dart';
import 'package:appcanvas_app/core/providers.dart';
import 'package:appcanvas_app/features/account/account_summary.dart';
import 'package:appcanvas_app/features/commerce/commerce_providers.dart' show lastPlacedOrderProvider;
import 'package:appcanvas_app/core/models/order.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../core/support.dart';
import 'harness.dart' show FakeAccountRepo;

const _ann = User(id: 7, email: 'ann@example.com', firstName: 'Ann', lastName: 'Lee', displayName: 'Ann Lee');
const _bob = User(id: 8, email: 'bob@example.com', firstName: 'Bob', displayName: 'Bob');

const _fullJson = {
  'orders': {
    'total': 12,
    'byStatus': {'pending': 1, 'processing': 3, 'on-hold': 0, 'completed': 7, 'cancelled': 1, 'refunded': 0, 'failed': 0},
  },
  'wishlist': 5,
  'addresses': 2,
  'notifications': {'unread': 4},
  'memberSince': '2024-03-14',
};

class _Auth extends AuthController {
  _Auth(this.start);
  final User? start;
  @override
  AuthState build() => start == null ? const AuthState(status: AuthStatus.guest) : AuthState(status: AuthStatus.authenticated, user: start);
  void signIn(User u) => state = AuthState(status: AuthStatus.authenticated, user: u);
  void signOut() => state = const AuthState(status: AuthStatus.guest);
}

class _Cart extends CartController {
  @override
  AsyncValue<Cart> build() => const AsyncData(Cart(count: 2));
  void empty() => state = const AsyncData(Cart.empty);
  void fill() => state = const AsyncData(Cart(count: 1));
}

class _Wish extends WishlistController {
  @override
  WishlistState build() => const WishlistState(loaded: true, ids: {1, 2, 3, 4, 5});
  void set(Set<int> ids) => state = WishlistState(loaded: true, ids: ids);
}

class _Setup {
  _Setup({User? user = _ann, AccountSummary? summary}) : auth = _Auth(user) {
    repo.summaryResult = summary ?? AccountSummary.tryParse(_fullJson)!;
    container = ProviderContainer(overrides: [
      authProvider.overrideWith(() => auth),
      cartProvider.overrideWith(() => cart),
      wishlistProvider.overrideWith(() => wish),
      accountRepositoryProvider.overrideWithValue(repo),
      summaryClockProvider.overrideWithValue(() => now),
    ]);
    // a block is watching
    sub = container.listen(accountSummaryProvider, (_, _) {});
  }
  final _Auth auth;
  final cart = _Cart();
  final wish = _Wish();
  final repo = FakeAccountRepo();
  DateTime now = DateTime.utc(2026, 12, 4, 10);
  late final ProviderContainer container;
  late final ProviderSubscription<SummaryState> sub;
  SummaryState get state => container.read(accountSummaryProvider);
  AccountSummaryController get controller => container.read(accountSummaryProvider.notifier);
  void dispose() {
    sub.close();
    container.dispose();
  }
}

Future<void> settle(WidgetTester t, [int ms = 50]) async {
  await t.pump(Duration(milliseconds: ms));
  await t.pump();
}

void main() {
  group('AccountSummary.tryParse', () {
    test('reads the full shape', () {
      final s = AccountSummary.tryParse(_fullJson)!;
      expect(s.ordersTotal, 12);
      expect(s.ordersIn('processing'), 3);
      expect(s.ordersIn('wc-completed'), 7);
      expect(s.ordersIn('Completed'), 7);
      expect(s.wishlist, 5);
      expect(s.addresses, 2);
      expect(s.notificationsUnread, 4);
      expect(s.memberSince, DateTime(2024, 3, 14));
      expect(s.ordersByStatus.keys, kSummaryStatuses);
    });

    test('missing keys are 0, unknown statuses are ignored, negatives clamp to 0, byStatus always has the seven keys', () {
      final s = AccountSummary.tryParse({
        'orders': {
          'byStatus': {'processing': '2', 'checkout-draft': 9, 'wc-failed': 4, 'refunded': -3},
        },
        'wishlist': -1,
      })!;
      expect(s.ordersTotal, 0);
      expect(s.ordersByStatus, {'pending': 0, 'processing': 2, 'on-hold': 0, 'completed': 0, 'cancelled': 0, 'refunded': 0, 'failed': 4});
      expect(s.ordersIn('checkout-draft'), 0);
      expect(s.wishlist, 0);
      expect(s.addresses, 0);
      expect(s.notificationsUnread, 0);
      expect(s.memberSince, isNull);
    });

    test('a bare notifications number and a bad memberSince are tolerated', () {
      final s = AccountSummary.tryParse({'notifications': 3, 'memberSince': 'last spring'})!;
      expect(s.notificationsUnread, 3);
      expect(s.memberSince, isNull);
      expect(AccountSummary.tryParse({'memberSince': null, 'wishlist': 1})!.memberSince, isNull);
      expect(AccountSummary.tryParse({'memberSince': '1950-01-01', 'wishlist': 1})!.memberSince, isNull);
    });

    test('anything that is not a summary is null (an HTML page, an error object, a list, null)', () {
      expect(AccountSummary.tryParse('<html></html>'), isNull);
      expect(AccountSummary.tryParse(null), isNull);
      expect(AccountSummary.tryParse([1, 2]), isNull);
      expect(AccountSummary.tryParse({'code': 'rest_no_route', 'message': 'No route', 'data': {'status': 404}}), isNull);
      expect(AccountSummary.tryParse(const <String, Object?>{}), isNull);
    });
  });

  group('RestAccountRepository.summary', () {
    test('GET /me/summary, parsed', () async {
      final adapter = FakeAdapter((r) => const Reply(200, _fullJson));
      final c = makeContainer(adapter);
      addTearDown(c.dispose);
      final s = await c.read(accountRepositoryProvider).summary();
      expect(s.ordersTotal, 12);
      expect(adapter.requests.single.method, 'GET');
      expect(adapter.requests.single.path, '/me/summary');
    });

    test('an old server (404) throws an ApiException, a non-summary body a FormatException', () async {
      final adapter = FakeAdapter((r) => const Reply(404, {'code': 'rest_no_route', 'message': 'No route was found'}));
      final c = makeContainer(adapter);
      addTearDown(c.dispose);
      await expectLater(c.read(accountRepositoryProvider).summary(), throwsA(isA<ApiException>().having((e) => e.status, 'status', 404)));
      adapter.handler = (r) => const Reply(200, {'hello': 'world'});
      await expectLater(c.read(accountRepositoryProvider).summary(), throwsA(isA<FormatException>()));
    });
  });

  group('accountSummaryProvider', () {
    testWidgets('guests never cause a request, signing in loads once, signing out drops the numbers without a request', (t) async {
      final s = _Setup(user: null);
      addTearDown(s.dispose);
      await settle(t);
      expect(s.repo.summaryCalls, 0);
      expect(s.state.data, isNull);
      await s.controller.load();
      await s.controller.refresh();
      expect(s.repo.summaryCalls, 0, reason: 'not even an explicit load asks for a guest');

      s.auth.signIn(_ann);
      await settle(t);
      expect(s.repo.summaryCalls, 1);
      expect(s.state.data?.ordersTotal, 12);
      expect(s.state.failed, isFalse);
      expect(s.state.loading, isFalse);

      s.auth.signOut();
      await settle(t);
      expect(s.state.data, isNull);
      expect(s.repo.summaryCalls, 1);
    });

    testWidgets('a signed-in user is loaded once the first block watches it; the answer is cached for 15 s', (t) async {
      final s = _Setup();
      addTearDown(s.dispose);
      await settle(t);
      expect(s.repo.summaryCalls, 1);
      expect(s.state.data?.wishlist, 5);

      s.now = s.now.add(const Duration(seconds: 14));
      await s.controller.load();
      expect(s.repo.summaryCalls, 1, reason: 'younger than 15 s');
      s.now = s.now.add(const Duration(seconds: 2));
      await s.controller.load();
      expect(s.repo.summaryCalls, 2, reason: '16 s old');

      await s.controller.refresh();
      expect(s.repo.summaryCalls, 3, reason: 'pull-to-refresh ignores the cache');
    });

    testWidgets('concurrent loads share one request', (t) async {
      final s = _Setup();
      addTearDown(s.dispose);
      s.repo.summaryGate = Completer<void>();
      s.now = s.now.add(const Duration(minutes: 1));
      await settle(t);
      final a = s.controller.load();
      final b = s.controller.refresh();
      expect(s.repo.summaryCalls, 1);
      expect(s.state.loading, isTrue);
      s.repo.summaryGate!.complete();
      await Future.wait([a, b]);
      expect(s.repo.summaryCalls, 1);
      expect(s.state.loading, isFalse);
    });

    testWidgets('a failure is never an error: no data, failed flag; a later success recovers', (t) async {
      final s = _Setup();
      s.repo.summaryError = apiErr(500);
      addTearDown(s.dispose);
      await settle(t);
      expect(s.state.data, isNull);
      expect(s.state.failed, isTrue);
      expect(s.state.loading, isFalse);
      s.repo.summaryError = null;
      await s.controller.refresh();
      expect(s.state.data?.ordersTotal, 12);
      expect(s.state.failed, isFalse);
    });

    testWidgets('a failure after good numbers keeps them (a network blip must not blank the page)', (t) async {
      final s = _Setup();
      addTearDown(s.dispose);
      await settle(t);
      s.repo.summaryError = apiErr(0);
      await s.controller.refresh();
      expect(s.state.data?.ordersTotal, 12);
      expect(s.state.failed, isTrue);
    });

    testWidgets('an unexpected exception (not an ApiException) is swallowed too', (t) async {
      final s = _Setup();
      s.repo.summaryError = StateError('boom');
      addTearDown(s.dispose);
      await settle(t);
      expect(s.state.failed, isTrue);
      expect(t.takeException(), isNull);
    });

    testWidgets('an old server (404) is remembered: load() does not ask again, pull-to-refresh and a new user do', (t) async {
      final s = _Setup();
      s.repo.summaryError = apiErr(404);
      addTearDown(s.dispose);
      await settle(t);
      expect(s.repo.summaryCalls, 1);
      expect(s.state.data, isNull);
      expect(s.state.failed, isTrue);
      s.now = s.now.add(const Duration(minutes: 5));
      await s.controller.load();
      expect(s.repo.summaryCalls, 1);
      await s.controller.refresh();
      expect(s.repo.summaryCalls, 2);

      s.auth.signIn(_bob);
      await settle(t);
      expect(s.repo.summaryCalls, 3);
    });

    testWidgets('another user does not see the numbers of the previous one', (t) async {
      final s = _Setup();
      addTearDown(s.dispose);
      await settle(t);
      expect(s.state.data?.ordersTotal, 12);
      s.repo.summaryResult = const AccountSummary(ordersTotal: 1);
      s.repo.summaryGate = Completer<void>();
      s.auth.signIn(_bob);
      await t.pump();
      expect(s.state.data, isNull, reason: 'cleared at once');
      s.repo.summaryGate!.complete();
      await settle(t);
      expect(s.state.data?.ordersTotal, 1);
    });

    testWidgets('an answer that arrives after a sign-out is dropped', (t) async {
      final s = _Setup();
      addTearDown(s.dispose);
      await settle(t);
      s.repo.summaryGate = Completer<void>();
      final pending = s.controller.refresh();
      s.auth.signOut();
      await t.pump();
      s.repo.summaryGate!.complete();
      await pending;
      await settle(t);
      expect(s.state.data, isNull);
    });

    testWidgets('events reload (debounced into one request): wishlist count differs, cart emptied, order placed', (t) async {
      final s = _Setup();
      addTearDown(s.dispose);
      await settle(t);
      expect(s.repo.summaryCalls, 1);

      // same count as the numbers we show: not news
      s.wish.set({9, 8, 7, 6, 5});
      await settle(t, 800);
      expect(s.repo.summaryCalls, 1);

      s.wish.set({1, 2});
      await settle(t, 100);
      expect(s.repo.summaryCalls, 1, reason: 'debounced');
      await settle(t, 800);
      expect(s.repo.summaryCalls, 2);

      s.cart.empty();
      s.container.read(lastPlacedOrderProvider.notifier).state = Order.fromJson({'id': 77, 'status': 'processing'});
      await settle(t, 100);
      await settle(t, 800);
      expect(s.repo.summaryCalls, 3, reason: 'cart emptied + order placed = one reload');

      s.cart.fill();
      await settle(t, 800);
      expect(s.repo.summaryCalls, 3, reason: 'a filled cart changes nothing');
    });

    testWidgets('while nobody watches, events only mark the data stale: the next listener reloads', (t) async {
      final s = _Setup();
      addTearDown(s.dispose);
      await settle(t);
      expect(s.repo.summaryCalls, 1);
      s.sub.close();
      s.cart.empty();
      await settle(t, 900);
      expect(s.repo.summaryCalls, 1, reason: 'no screen shows the counts');
      final again = s.container.listen(accountSummaryProvider, (_, _) {});
      addTearDown(again.close);
      await settle(t);
      expect(s.repo.summaryCalls, 2);
    });

    testWidgets('a malformed answer (FormatException) is a failure, not an error', (t) async {
      final s = _Setup();
      addTearDown(s.dispose);
      s.repo.summaryError = const FormatException('x');
      await s.controller.refresh();
      expect(s.state.failed, isTrue);
      expect(t.takeException(), isNull);
    });
  });
}

ApiException apiErr(int status) => ApiException(code: 'x', message: 'x', status: status);
