// Geometry guard against "double padding": the screen region / node style supplies the side inset, so a commerce block
// must not inset its whole content horizontally on its own. Each block is pumped in a 390-wide screen with no region
// padding: its content starts at x = 0 (LTR) and ends at x = 390 (RTL mirrors it).
import 'package:appcanvas_app/features/commerce/cart/cart_coupon.dart';
import 'package:appcanvas_app/features/commerce/cart/cart_items.dart';
import 'package:appcanvas_app/features/commerce/cart/cart_shipping.dart';
import 'package:appcanvas_app/features/commerce/cart/cart_totals.dart';
import 'package:appcanvas_app/features/commerce/checkout/checkout_summary.dart';
import 'package:appcanvas_app/features/commerce/common/ui.dart';
import 'package:appcanvas_app/features/commerce/orders/order_detail.dart' show buildOrderDetail;
import 'package:appcanvas_app/features/commerce/orders/order_list.dart';
import 'package:appcanvas_app/features/commerce/orders/order_success.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';
import 'support/harness.dart';

const screen = Size(390, 900);

/// Pumps [builder] LTR and RTL and checks that [target] spans the full block width (edge to edge, no own side inset).
Future<void> expectEdgeToEdge(WidgetTester tester, CommerceEnv Function() env, Widget Function(BuildContext) builder, Finder Function() target) async {
  for (final rtl in [false, true]) {
    await pumpCommerce(tester, env(), builder, rtl: rtl, size: screen);
    await tester.pumpAndSettle();
    final rect = tester.getRect(target().first);
    if (rtl) {
      expect(rect.right, moreOrLessEquals(screen.width, epsilon: 0.5), reason: 'RTL: content must end at the block edge');
    } else {
      expect(rect.left, moreOrLessEquals(0, epsilon: 0.5), reason: 'LTR: content must start at the block edge');
    }
  }
}

void main() {
  group('no own horizontal outer padding', () {
    testWidgets('cart.items has no own horizontal outer padding', (tester) async {
      await expectEdgeToEdge(tester, () => CommerceEnv(cart: AsyncData(cartFixture(items: [itemJson()]))), block(buildCartItems), () => find.byType(CartLine));
    });

    testWidgets('cart.coupon has no own horizontal outer padding (inline and sheet trigger)', (tester) async {
      await expectEdgeToEdge(tester, CommerceEnv.new, block(buildCartCoupon), () => find.byType(CouponBox));
      await expectEdgeToEdge(
        tester,
        CommerceEnv.new,
        block(buildCartCoupon, props: const {'variant': 'sheet'}),
        () => find.ancestor(of: find.byIcon(Icons.local_offer_outlined), matching: find.byType(Material)),
      );
    });

    testWidgets('cart.shipping has no own horizontal outer padding', (tester) async {
      await expectEdgeToEdge(tester, CommerceEnv.new, block(buildCartShipping), () => find.byType(SectionCard));
    });

    testWidgets('cart.totals has no own horizontal outer padding', (tester) async {
      await expectEdgeToEdge(tester, CommerceEnv.new, block(buildCartTotals), () => find.byType(CartTotalsView));
    });

    testWidgets('cart.checkoutButton has no own horizontal outer padding', (tester) async {
      await expectEdgeToEdge(tester, CommerceEnv.new, block(buildCheckoutButton, props: const {'label': 'Checkout'}), () => find.byType(PrimaryButton));
    });

    testWidgets('checkout.summary has no own horizontal outer padding', (tester) async {
      await expectEdgeToEdge(tester, CommerceEnv.new, block(buildCheckoutSummary), () => find.byType(OrderSummaryCard));
    });

    testWidgets('order.success has no own horizontal outer padding', (tester) async {
      await expectEdgeToEdge(
        tester,
        () => CommerceEnv(user: shopper, orders: [orderFixture()]),
        block(buildOrderSuccess, scope: const {'params.id': '77'}),
        () => find.byType(PrimaryButton),
      );
    });

    testWidgets('order.list has no own horizontal outer padding (column and own ListView)', (tester) async {
      final orders = [orderFixture(id: 1), orderFixture(id: 2, status: 'completed')];
      await expectEdgeToEdge(tester, () => CommerceEnv(user: shopper, orders: orders), block(buildOrderList), () => find.byType(OrderCard));
      // bounded body of a non-scrolling screen: the block's own ListView keeps vertical padding only
      await pumpCommerce(tester, CommerceEnv(user: shopper, orders: orders), block(buildOrderList), scroll: false, size: screen);
      await tester.pumpAndSettle();
      expect(find.byType(ListView), findsOneWidget);
      final first = tester.getRect(find.byType(OrderCard).first);
      expect(first.left, moreOrLessEquals(0, epsilon: 0.5));
      expect(first.right, moreOrLessEquals(screen.width, epsilon: 0.5));
      expect(first.top, greaterThanOrEqualTo(16));
    });

    testWidgets('order.detail has no own horizontal outer padding', (tester) async {
      await expectEdgeToEdge(
        tester,
        () => CommerceEnv(user: shopper, orders: [orderFixture()]),
        block(buildOrderDetail, scope: const {'params.id': 77}),
        () => find.byType(SectionCard),
      );
    });
  });
}
