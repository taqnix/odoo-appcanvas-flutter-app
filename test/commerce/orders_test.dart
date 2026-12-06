import 'package:appcanvas_app/core/models/common.dart';
import 'package:appcanvas_app/core/models/order.dart';
import 'package:appcanvas_app/engine/contracts.dart';
import 'package:appcanvas_app/features/commerce/checkout/checkout_summary.dart';
import 'package:appcanvas_app/features/commerce/commerce_providers.dart';
import 'package:appcanvas_app/features/commerce/common/status.dart';
import 'package:appcanvas_app/features/commerce/common/ui.dart';
import 'package:appcanvas_app/features/commerce/orders/order_detail.dart';
import 'package:appcanvas_app/features/commerce/orders/order_list.dart';
import 'package:appcanvas_app/features/commerce/orders/order_success.dart';
import 'package:appcanvas_app/features/commerce/register.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';
import 'support/harness.dart';

Finder selectedChip(String label) => find.descendant(of: find.byWidgetPredicate((w) => w is Semantics && w.properties.selected == true), matching: find.text(label));

void main() {
  test('registers all eleven commerce components (cart.freeShipping joined the ten)', () {
    final r = NodeRegistry();
    registerCommerceBlocks(r);
    expect(r.types.toSet(), commerceBlockTypes.toSet());
    expect(commerceBlockTypes, hasLength(11));
  });

  group('order.success', () {
    testWidgets('guest: title/message props + summary of the order the checkout just created', (tester) async {
      final env = CommerceEnv();
      await pumpCommerce(tester, env, (context) => ProviderScope(
            overrides: [lastPlacedOrderProvider.overrideWith((ref) => orderFixture())],
            child: Builder(builder: block(buildOrderSuccess, props: const {'title': 'Merci!', 'message': 'All done.'}, scope: const {'params.id': 77})),
          ));
      await tester.pumpAndSettle();
      expect(find.text('Merci!'), findsOneWidget);
      expect(find.text('All done.'), findsOneWidget);
      expect(find.text('#77'), findsOneWidget);
      expect(find.text(r'$15.00'), findsOneWidget);
      expect(find.text('View order'), findsNothing);
      expect(env.orders.calls, isEmpty);
      await tester.tap(find.text('Continue shopping'));
      expect(env.nav.calls, ['open:home']);
    });

    testWidgets('signed-in: loads the order and offers View order', (tester) async {
      final env = CommerceEnv(user: shopper, orders: [orderFixture()]);
      await pumpCommerce(tester, env, block(buildOrderSuccess, scope: const {'params.id': '77'}));
      await tester.pumpAndSettle();
      expect(find.text('Thank you!'), findsOneWidget);
      expect(env.orders.calls, ['get:77']);
      expect(find.text('Cash on delivery'), findsOneWidget);
      await tester.tap(find.text('View order'));
      expect(env.nav.calls, ['open:order']);
      expect(env.nav.params.single, {'id': 77});
    });

    testWidgets('signed-in load error → retry; showDetails off hides the card', (tester) async {
      final env = CommerceEnv(user: shopper, orders: [orderFixture()]);
      env.orders.error = ApiException(code: 'x', message: 'Oops.', status: 500);
      await pumpCommerce(tester, env, block(buildOrderSuccess, scope: const {'params.id': 77}));
      await tester.pumpAndSettle();
      expect(find.text('Oops.'), findsOneWidget);
      env.orders.error = null;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('#77'), findsOneWidget);
      await pumpCommerce(tester, CommerceEnv(user: shopper), block(buildOrderSuccess, props: const {'showDetails': false}, scope: const {'params.id': 77}));
      await tester.pumpAndSettle();
      expect(find.byType(SectionCard), findsNothing);
    });
  });

  group('order.list', () {
    final orders = [
      orderFixture(id: 1),
      orderFixture(id: 2, status: 'completed'),
      orderFixture(id: 3, status: 'cancelled'),
      orderFixture(id: 4),
      orderFixture(id: 5, status: 'on-hold'),
    ];

    testWidgets('guests see a sign-in prompt', (tester) async {
      final env = CommerceEnv(orders: orders);
      env.nav.onModal = (_) => env.auth.signIn(shopper);
      await pumpCommerce(tester, env, block(buildOrderList));
      expect(find.text('Sign in to see your orders'), findsOneWidget);
      await tester.tap(find.text('Sign in'));
      await tester.pumpAndSettle();
      expect(env.orders.calls.first, 'list:1:');
      expect(find.text('Order #1'), findsOneWidget);
    });

    testWidgets('cards with status pills, tap opens the order, filter chips reload', (tester) async {
      final env = CommerceEnv(user: shopper, orders: orders);
      await pumpCommerce(tester, env, block(buildOrderList), size: const Size(400, 2000));
      await tester.pumpAndSettle();
      expect(find.text('Order #1'), findsOneWidget);
      expect(find.widgetWithText(StatusPill, 'Cancelled'), findsOneWidget);
      await tester.tap(find.text('Order #2'));
      expect(env.nav.calls, ['open:order']);
      expect(env.nav.params.single, {'id': 2});
      await tester.ensureVisible(find.text('Completed').first);
      await tester.tap(find.text('Completed').first);
      await tester.pumpAndSettle();
      expect(env.orders.calls.last, 'list:1:completed');
      expect(find.text('Order #1'), findsNothing);
      expect(find.text('Order #2'), findsOneWidget);
    });

    testWidgets('the orders screen `status` param preselects that filter (and its request), even with showStatusFilter off', (tester) async {
      final env = CommerceEnv(user: shopper, orders: orders);
      await pumpCommerce(tester, env, block(buildOrderList, props: const {'showStatusFilter': false}, scope: const {'params.status': 'completed'}), size: const Size(400, 2000));
      await tester.pumpAndSettle();
      expect(env.orders.calls, ['list:1:completed']);
      expect(find.text('Order #2'), findsOneWidget);
      expect(find.text('Order #1'), findsNothing);
      // the filter bar is there and "Completed" is the selected chip
      expect(selectedChip('Completed'), findsOneWidget);
      expect(selectedChip('All'), findsNothing);
      // switching to All shows everything again
      await tester.tap(find.text('All'));
      await tester.pumpAndSettle();
      expect(env.orders.calls.where((c) => c == 'list:1:'), hasLength(1));
      expect(find.text('Order #1'), findsOneWidget);
    });

    testWidgets('status param: wc- prefix and case are ignored, unknown or empty values mean all orders (filter bar only when asked for)', (tester) async {
      final env = CommerceEnv(user: shopper, orders: orders);
      await pumpCommerce(tester, env, block(buildOrderList, scope: const {'params.status': 'WC-Cancelled'}), size: const Size(400, 2000));
      await tester.pumpAndSettle();
      expect(env.orders.calls, ['list:1:cancelled']);
      for (final v in ['teleported', '', null, 42]) {
        final e = CommerceEnv(user: shopper, orders: orders);
        await pumpCommerce(tester, e, block(buildOrderList, props: const {'showStatusFilter': false}, scope: {'params.status': v}), size: const Size(400, 2000));
        await tester.pumpAndSettle();
        expect(e.orders.calls.every((c) => c.endsWith(':')), isTrue, reason: '$v: ${e.orders.calls}');
        expect(find.text('All'), findsNothing, reason: '$v: no filter bar');
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('status param refunded / failed (no standing chip): an extra chip appears and is selected', (tester) async {
      final env = CommerceEnv(user: shopper, orders: [orderFixture(id: 8, status: 'refunded'), ...orders]);
      await pumpCommerce(tester, env, block(buildOrderList, scope: const {'params.status': 'refunded'}), size: const Size(400, 2000));
      await tester.pumpAndSettle();
      expect(env.orders.calls, ['list:1:refunded']);
      expect(selectedChip('Refunded'), findsOneWidget);
      expect(find.text('Order #8'), findsOneWidget);
    });

    testWidgets('pages through the screen scroll view until the last page (no extra requests)', (tester) async {
      final env = CommerceEnv(user: shopper, orders: orders);
      await pumpCommerce(tester, env, block(buildOrderList), size: const Size(400, 500));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(SingleChildScrollView).first, const Offset(0, -2000));
      await tester.pumpAndSettle();
      expect(env.orders.calls, ['list:1:', 'list:2:', 'list:3:']);
      expect(find.text('Order #5', skipOffstage: false), findsOneWidget);
      expect(find.text('Load more', skipOffstage: false), findsNothing);
    });

    testWidgets('a failed next page shows an inline retry', (tester) async {
      final env = CommerceEnv(user: shopper, orders: orders);
      await pumpCommerce(tester, env, block(buildOrderList), size: const Size(400, 2000));
      env.orders.error = ApiException(code: 'x', message: 'Page failed.', status: 500);
      await tester.pumpAndSettle();
      expect(find.text('Page failed.'), findsOneWidget);
      env.orders.error = null;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('Order #5'), findsOneWidget);
    });

    testWidgets('own list with pull-to-refresh when it is the bounded body of a screen', (tester) async {
      final env = CommerceEnv(user: shopper, orders: orders);
      await pumpCommerce(tester, env, block(buildOrderList), scroll: false);
      await tester.pumpAndSettle();
      expect(find.byType(RefreshIndicator), findsOneWidget);
      await tester.fling(find.text('Order #1'), const Offset(0, 400), 1000);
      await tester.pumpAndSettle();
      expect(env.orders.calls.where((c) => c == 'list:1:'), hasLength(2));
    });

    testWidgets('empty and error states', (tester) async {
      final env = CommerceEnv(user: shopper);
      await pumpCommerce(tester, env, block(buildOrderList));
      await tester.pumpAndSettle();
      expect(find.text('No orders yet'), findsOneWidget);
      final failing = CommerceEnv(user: shopper, orders: orders)..orders.error = ApiException(code: 'x', message: 'nope', status: 500);
      await pumpCommerce(tester, failing, block(buildOrderList, props: const {'showStatusFilter': false}));
      await tester.pumpAndSettle();
      expect(find.text('We couldn’t load your orders.'), findsOneWidget);
      expect(find.text('Completed'), findsNothing);
      failing.orders.error = null;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('Order #1'), findsOneWidget);
    });

    testWidgets('RTL + text scale 1.3', (tester) async {
      final env = CommerceEnv(user: shopper, orders: orders);
      await pumpCommerce(tester, env, block(buildOrderList), rtl: true, textScale: 1.3, size: const Size(320, 900));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('order.detail', () {
    testWidgets('status, timeline, items, addresses, methods, totals, tracking and note', (tester) async {
      final env = CommerceEnv(user: shopper, orders: [orderFixture()]);
      await pumpCommerce(tester, env, block(buildOrderDetail, scope: const {'params.id': 77}));
      await tester.pumpAndSettle();
      expect(find.text('Order #77'), findsOneWidget);
      expect(find.widgetWithText(StatusPill, 'Processing'), findsOneWidget);
      expect(find.text('Order placed'), findsOneWidget);
      expect(find.text('Blue Shirt'), findsOneWidget);
      expect(find.text('Shipping address'), findsOneWidget);
      expect(find.text('1 Market St'), findsNWidgets(2));
      expect(find.text('Flat rate'), findsOneWidget);
      expect(find.text(r'$15.00'), findsOneWidget);
      expect(find.text('Discount'), findsNothing);
      expect(find.text('Tax'), findsNothing);
      expect(find.text('Leave at the door'), findsOneWidget);
      await tester.ensureVisible(find.text('UPS · 1Z999'));
      await tester.tap(find.text('UPS · 1Z999'));
      expect(env.nav.calls.last, 'url:https://ups.example.com/1Z999');
      expect(find.text('Cancel order'), findsNothing);
      expect(find.text('Pay now'), findsNothing);
    });

    testWidgets('showTimeline off hides the timeline', (tester) async {
      final env = CommerceEnv(user: shopper, orders: [orderFixture()]);
      await pumpCommerce(tester, env, block(buildOrderDetail, props: const {'showTimeline': false}, scope: const {'params.id': 77}));
      await tester.pumpAndSettle();
      expect(find.byType(OrderTimeline), findsNothing);
    });

    testWidgets('reorder → toast with skipped reasons → opens the cart', (tester) async {
      final env = CommerceEnv(user: shopper, orders: [orderFixture()]);
      env.orders.skipped = ['Hat: out of stock'];
      await pumpCommerce(tester, env, block(buildOrderDetail, scope: const {'params.id': 77}));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Buy again'));
      await tester.tap(find.text('Buy again'));
      await tester.pumpAndSettle();
      expect(env.orders.calls, ['get:77', 'reorder:77']);
      expect(env.cart.calls, ['refresh()']);
      expect(env.nav.calls.last, 'cart');
      expect(find.text('Some items could not be added: Hat: out of stock'), findsOneWidget);
    });

    testWidgets('cancel asks for confirmation, then cancels and refreshes', (tester) async {
      final env = CommerceEnv(user: shopper, orders: [orderFixture(canCancel: true, status: 'pending')]);
      await pumpCommerce(tester, env, block(buildOrderDetail, props: const {'allowReorder': false}, scope: const {'params.id': 77}));
      await tester.pumpAndSettle();
      expect(find.text('Buy again'), findsNothing);
      await tester.ensureVisible(find.text('Cancel order'));
      await tester.tap(find.text('Cancel order'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Keep order'));
      await tester.pumpAndSettle();
      expect(env.orders.calls, ['get:77']);
      await tester.tap(find.text('Cancel order'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel order').last);
      await tester.pumpAndSettle();
      expect(env.orders.calls, ['get:77', 'cancel:77', 'get:77', 'get:77']);
      expect(find.text('Order cancelled'), findsOneWidget);
    });

    testWidgets('Pay now only when payable', (tester) async {
      final env = CommerceEnv(user: shopper, orders: [orderFixture(status: 'pending', canPay: true, payUrl: 'https://shop.example.com/pay/77?t=x')]);
      await pumpCommerce(tester, env, block(buildOrderDetail, scope: const {'params.id': 77}));
      await tester.pumpAndSettle();
      expect(find.text('Pay now'), findsOneWidget);
    });

    testWidgets('error → retry; missing id; guests are asked to sign in', (tester) async {
      final env = CommerceEnv(user: shopper, orders: [orderFixture()]);
      env.orders.error = ApiException(code: 'appcanvas_not_found', message: 'Not found.', status: 404);
      await pumpCommerce(tester, env, block(buildOrderDetail, scope: const {'params.id': 77}));
      await tester.pumpAndSettle();
      expect(find.text('Not found.'), findsOneWidget);
      env.orders.error = null;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('Order #77'), findsOneWidget);

      await pumpCommerce(tester, CommerceEnv(user: shopper), block(buildOrderDetail));
      await tester.pumpAndSettle();
      expect(find.text('We couldn’t load this order.'), findsOneWidget);

      await pumpCommerce(tester, CommerceEnv(), block(buildOrderDetail, scope: const {'params.id': 77}));
      await tester.pumpAndSettle();
      expect(find.text('Sign in to see your orders'), findsOneWidget);
    });

    testWidgets('RTL + text scale 1.3', (tester) async {
      final env = CommerceEnv(user: shopper, orders: [orderFixture(canCancel: true, canPay: true, payUrl: 'https://x.example.com/p')]);
      await pumpCommerce(tester, env, block(buildOrderDetail, scope: const {'params.id': 77}), rtl: true, textScale: 1.3, size: const Size(320, 900));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('checkout.summary', () {
    testWidgets('collapsed at start, toggles open to list the lines', (tester) async {
      final env = CommerceEnv();
      await pumpCommerce(tester, env, block(buildCheckoutSummary, props: const {'collapsed': true}));
      expect(find.text('Order summary (1)'), findsOneWidget);
      expect(find.text('1 × Blue Shirt'), findsNothing);
      await tester.tap(find.text('Order summary (1)'));
      await tester.pump();
      expect(find.text('1 × Blue Shirt'), findsOneWidget);
      expect(find.byType(CommerceImage), findsOneWidget);
    });

    testWidgets('showImages off; loading skeleton', (tester) async {
      await pumpCommerce(tester, CommerceEnv(), block(buildCheckoutSummary, props: const {'showImages': false}));
      expect(find.text('1 × Blue Shirt'), findsOneWidget);
      expect(find.byType(CommerceImage), findsNothing);
      await pumpCommerce(tester, CommerceEnv(cart: const AsyncLoading()), block(buildCheckoutSummary));
      expect(find.byType(SkeletonBox), findsOneWidget);
    });
  });

  test('status labels fall back to the status slug', () {
    expect(orderStatusFilters.first, '');
    expect(normalizeStatus('WC-On-Hold'), 'on-hold');
    expect(Order.fromJson(const {'id': 1, 'status': 'refunded'}).status, 'refunded');
  });
}
