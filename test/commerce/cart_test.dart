import 'dart:async';

import 'package:appcanvas_app/core/models/cart.dart';
import 'package:appcanvas_app/core/models/common.dart';
import 'package:appcanvas_app/features/commerce/cart/cart_coupon.dart';
import 'package:appcanvas_app/features/commerce/cart/cart_items.dart';
import 'package:appcanvas_app/features/commerce/cart/cart_shipping.dart';
import 'package:appcanvas_app/features/commerce/cart/cart_totals.dart';
import 'package:appcanvas_app/features/commerce/common/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';
import 'support/harness.dart';

void main() {
  group('cart.items', () {
    testWidgets('skeleton while the first load runs', (tester) async {
      final env = CommerceEnv(cart: const AsyncLoading());
      await pumpCommerce(tester, env, block(buildCartItems));
      expect(find.byType(SkeletonList), findsOneWidget);
    });

    testWidgets('error state retries with refresh', (tester) async {
      final env = CommerceEnv(cart: AsyncError(ApiException(code: 'x', message: 'down', status: 500), StackTrace.empty));
      await pumpCommerce(tester, env, block(buildCartItems));
      expect(find.text('We couldn’t load your cart.'), findsOneWidget);
      await tester.tap(find.text('Try again'));
      await tester.pump();
      expect(env.cart.calls, ['refresh()']);
    });

    testWidgets('empty state → continue shopping opens home', (tester) async {
      final env = CommerceEnv(cart: AsyncData(cartFixture(items: const [])));
      await pumpCommerce(tester, env, block(buildCartItems));
      expect(find.text('Your cart is empty'), findsOneWidget);
      await tester.tap(find.text('Continue shopping'));
      expect(env.nav.calls, ['open:home']);
    });

    testWidgets('line shows name, attributes, unit price with struck regular, line total; tap opens product', (tester) async {
      final env = CommerceEnv(cart: AsyncData(cartFixture(items: [itemJson(onSale: true, qty: 2)])));
      await pumpCommerce(tester, env, block(buildCartItems));
      expect(find.text('Blue Shirt'), findsOneWidget);
      expect(find.text('Size: M'), findsOneWidget);
      expect(find.text(r'$10.00 each'), findsOneWidget);
      final regular = tester.widget<Text>(find.text(r'$15.00'));
      expect(regular.style?.decoration, TextDecoration.lineThrough);
      expect(find.text(r'$20.00'), findsOneWidget);
      await tester.tap(find.text('Blue Shirt'));
      expect(env.nav.calls, ['product:10']);
    });

    testWidgets('stepper respects step/max, disables the line while the server call runs (no double change)', (tester) async {
      final env = CommerceEnv(cart: AsyncData(cartFixture(items: [itemJson(qty: 2, stepQty: 2, stockQty: 4)])));
      final gate = Completer<Cart?>();
      env.cart.handler = (call, args) => gate.future;
      await pumpCommerce(tester, env, block(buildCartItems));
      await tester.tap(find.bySemanticsLabel('Increase quantity'));
      await tester.pump();
      await tester.tap(find.bySemanticsLabel('Increase quantity'), warnIfMissed: false);
      await tester.pump();
      expect(env.cart.calls, ['setQuantity(k1,4)']);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      gate.complete(cartFixture(items: [itemJson(qty: 4, stepQty: 2, stockQty: 4)]));
      await tester.pumpAndSettle();
      expect(find.byType(LinearProgressIndicator), findsNothing);
      // at max (stock 4) the + button is disabled
      await tester.tap(find.bySemanticsLabel('Increase quantity'), warnIfMissed: false);
      await tester.pump();
      expect(env.cart.calls, ['setQuantity(k1,4)']);
    });

    testWidgets('409 shows the server message with the available quantity and a one-tap fix', (tester) async {
      final env = CommerceEnv(cart: AsyncData(cartFixture(items: [itemJson(qty: 1)])));
      var first = true;
      env.cart.handler = (call, args) async {
        if (first) {
          first = false;
          throw ApiException(code: 'appcanvas_insufficient_stock', message: 'Not enough stock.', status: 409, data: const {'available': 1});
        }
        return null;
      };
      await pumpCommerce(tester, env, block(buildCartItems));
      await tester.tap(find.bySemanticsLabel('Increase quantity'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Not enough stock.'), findsOneWidget);
      expect(find.textContaining('Only 1 available'), findsOneWidget);
      expect(find.text('Set to 1'), findsNothing); // already 1

      env.cart.handler = (call, args) async => throw ApiException(code: 'appcanvas_invalid_quantity', message: 'Invalid quantity.', status: 400, data: const {'minQty': 1, 'stepQty': 3, 'suggested': 3});
      await tester.tap(find.bySemanticsLabel('Increase quantity'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Invalid quantity.'), findsOneWidget);
      env.cart.handler = null;
      await tester.tap(find.text('Set to 3'));
      await tester.pumpAndSettle();
      expect(env.cart.calls.last, 'setQuantity(k1,3)');
      expect(find.textContaining('Invalid quantity.'), findsNothing);
    });

    testWidgets('out-of-stock and backorder notes, cart notices', (tester) async {
      final env = CommerceEnv(cart: AsyncData(cartFixture(items: [itemJson(stock: 'outofstock'), itemJson(key: 'k2', name: 'Hat', backorder: true)], notices: const [{'type': 'error', 'text': 'Some items changed price.'}])));
      await pumpCommerce(tester, env, block(buildCartItems));
      expect(find.text('Out of stock — remove it to continue'), findsOneWidget);
      expect(find.text('Available on backorder'), findsOneWidget);
      expect(find.text('Some items changed price.'), findsOneWidget);
    });

    testWidgets('remove button removes after the server answered and offers undo (re-add)', (tester) async {
      final env = CommerceEnv(cart: AsyncData(cartFixture(items: [itemJson(qty: 2)])));
      env.cart.handler = (call, args) async => call == 'remove' ? cartFixture(items: const []) : cartFixture(items: [itemJson(qty: 2)]);
      await pumpCommerce(tester, env, block(buildCartItems));
      await tester.tap(find.bySemanticsLabel('Remove Blue Shirt'));
      await tester.pumpAndSettle();
      expect(env.cart.calls, ['remove(k1)']);
      expect(find.text('Blue Shirt removed'), findsOneWidget);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(env.cart.calls.last, 'add(10,0,2)');
      expect(find.text('Blue Shirt'), findsOneWidget);
    });

    testWidgets('swipe to remove; a failed remove keeps the line and shows the error', (tester) async {
      final env = CommerceEnv(cart: AsyncData(cartFixture()));
      env.cart.handler = (call, args) async => throw ApiException(code: 'x', message: 'Could not remove.', status: 500);
      await pumpCommerce(tester, env, block(buildCartItems));
      await tester.drag(find.text('Blue Shirt'), const Offset(-500, 0));
      await tester.pumpAndSettle();
      expect(env.cart.calls, ['remove(k1)']);
      expect(find.text('Blue Shirt'), findsOneWidget);
      expect(find.text('Could not remove.'), findsOneWidget);
    });

    testWidgets('swipeToRemove off → no Dismissible; compact hides unit price', (tester) async {
      final env = CommerceEnv();
      await pumpCommerce(tester, env, block(buildCartItems, props: const {'swipeToRemove': false, 'compact': true, 'showImage': false}));
      expect(find.byType(Dismissible), findsNothing);
      expect(find.text(r'$10.00 each'), findsNothing);
    });

    testWidgets('RTL + text scale 1.3 render without overflow', (tester) async {
      final env = CommerceEnv(cart: AsyncData(cartFixture(items: [itemJson(name: 'A very long product name that keeps going and going', onSale: true, qty: 3)])));
      await pumpCommerce(tester, env, block(buildCartItems), rtl: true, textScale: 1.3, size: const Size(320, 800));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      // swipe follows the reading direction (endToStart = towards the right in RTL)
      expect(tester.widget<Dismissible>(find.byType(Dismissible)).direction, DismissDirection.endToStart);
    });

    testWidgets('Arabic strings come from the commerce table', (tester) async {
      final env = CommerceEnv(cart: AsyncData(cartFixture(items: const [])));
      await pumpCommerce(tester, env, block(buildCartItems), locale: const Locale('ar'), rtl: true);
      expect(find.text('سلتك فارغة'), findsOneWidget);
    });
  });

  group('cart.coupon', () {
    testWidgets('applies a code; coupon errors show inline', (tester) async {
      final env = CommerceEnv();
      env.cart.handler = (call, args) async => throw ApiException(code: 'appcanvas_coupon_invalid', message: 'Coupon "NOPE" does not exist!', status: 400);
      await pumpCommerce(tester, env, block(buildCartCoupon));
      await tester.enterText(find.byType(TextField), 'NOPE');
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();
      expect(env.cart.calls, ['applyCoupon(NOPE)']);
      expect(find.text('Coupon "NOPE" does not exist!'), findsOneWidget);

      env.cart.handler = (call, args) async => cartFixture(discount: 100, coupons: const [{'code': 'save10', 'discount': 100, 'formatted': r'$1.00'}]);
      await tester.enterText(find.byType(TextField), 'SAVE10');
      await tester.pump();
      expect(find.text('Coupon "NOPE" does not exist!'), findsNothing);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(env.cart.calls.last, 'applyCoupon(SAVE10)');
      expect(find.text(r'SAVE10 · -$1.00'), findsOneWidget);

      env.cart.handler = (call, args) async => cartFixture();
      await tester.tap(find.bySemanticsLabel('Remove coupon save10'));
      await tester.pumpAndSettle();
      expect(env.cart.calls.last, 'removeCoupon(save10)');
      expect(find.text(r'SAVE10 · -$1.00'), findsNothing);
    });

    testWidgets('empty code is rejected locally', (tester) async {
      final env = CommerceEnv();
      await pumpCommerce(tester, env, block(buildCartCoupon));
      await tester.tap(find.text('Apply'));
      await tester.pump();
      expect(find.text('Enter a coupon code'), findsOneWidget);
      expect(env.cart.calls, isEmpty);
    });

    testWidgets('sheet variant opens a bottom sheet with the field', (tester) async {
      final env = CommerceEnv();
      await pumpCommerce(tester, env, block(buildCartCoupon, props: const {'variant': 'sheet'}));
      expect(find.byType(TextField), findsNothing);
      await tester.tap(find.text('Have a coupon?'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
    });
  });

  group('cart.shipping', () {
    testWidgets('lists rates and selects one through the server', (tester) async {
      final env = CommerceEnv();
      await pumpCommerce(tester, env, block(buildCartShipping));
      expect(find.text('Flat rate'), findsOneWidget);
      await tester.tap(find.text('Free shipping'));
      await tester.pumpAndSettle();
      expect(env.cart.calls, ['selectShipping(0,free_shipping:2)']);
    });

    testWidgets('no rates → address hint; estimator re-prices via setCustomer', (tester) async {
      final env = CommerceEnv(cart: AsyncData(cartFixture(rates: const [])));
      await pumpCommerce(tester, env, block(buildCartShipping));
      expect(find.text('Enter your address to see shipping options.'), findsOneWidget);
      await tester.tap(find.textContaining('Ship to'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Postcode / ZIP'), '10001');
      await tester.tap(find.text('Update'));
      await tester.pumpAndSettle();
      expect(env.cart.calls, ['setCustomer(null,US,false)']);
      expect(env.cart.lastShipping?.postcode, '10001');
      expect(env.cart.lastShipping?.state, 'CA');
    });

    testWidgets('hidden for carts without shipping', (tester) async {
      final env = CommerceEnv(cart: AsyncData(cartFixture(needsShipping: false)));
      await pumpCommerce(tester, env, block(buildCartShipping));
      expect(find.text('Shipping'), findsNothing);
    });
  });

  group('cart.totals + cart.checkoutButton', () {
    testWidgets('breakdown rows from formatted strings; breakdown off shows only the total', (tester) async {
      final env = CommerceEnv(cart: AsyncData(cartFixture(discount: 100)));
      await pumpCommerce(tester, env, block(buildCartTotals));
      expect(find.text('Subtotal'), findsOneWidget);
      expect(find.text(r'-$1.00'), findsOneWidget);
      expect(find.text(r'$14.00'), findsOneWidget);
      expect(find.text('Tax'), findsNothing);
      await pumpCommerce(tester, CommerceEnv(), block(buildCartTotals, props: const {'breakdown': false}));
      expect(find.text('Subtotal'), findsNothing);
      expect(find.text('Total'), findsOneWidget);
    });

    testWidgets('checkout button: label + total, tracks begin_checkout and opens checkout', (tester) async {
      final env = CommerceEnv(user: shopper);
      late FakeNodeContext n;
      await pumpCommerce(tester, env, block(buildCheckoutButton, props: const {'label': 'Checkout'}, capture: (c) => n = c));
      // the total is a left-to-right isolate so "$15.00" keeps its order inside Arabic text
      expect(find.text('Checkout · \u2066\$15.00\u2069'), findsOneWidget);
      await tester.tap(find.text('Checkout · \u2066\$15.00\u2069'));
      await tester.pumpAndSettle();
      expect(n.tracked, ['begin_checkout']);
      expect(env.nav.calls, ['open:checkout']);
    });

    testWidgets('disabled for empty carts and out-of-stock lines', (tester) async {
      final env = CommerceEnv(cart: AsyncData(cartFixture(items: [itemJson(stock: 'outofstock')])));
      await pumpCommerce(tester, env, block(buildCheckoutButton));
      await tester.tap(find.byType(FilledButton), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(env.nav.calls, isEmpty);
      expect(cartBlocksCheckout(Cart.empty), isTrue);
    });

    testWidgets('guest + guest checkout off → login modal first, then continue', (tester) async {
      final env = CommerceEnv(info: checkoutInfoFixture(guestCheckout: false, registration: false));
      env.nav.onModal = (_) => env.auth.signIn(shopper);
      await pumpCommerce(tester, env, block(buildCheckoutButton));
      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();
      expect(env.nav.calls, ['modal:login', 'open:checkout']);
    });

    testWidgets('guest who closes the login modal stays on the cart', (tester) async {
      final env = CommerceEnv(info: checkoutInfoFixture(guestCheckout: false, registration: false));
      await pumpCommerce(tester, env, block(buildCheckoutButton));
      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();
      expect(env.nav.calls, ['modal:login']);
    });
  });
}
