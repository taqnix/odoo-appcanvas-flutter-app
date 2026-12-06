// Cart layouts (docs/CART_CHECKOUT_LAYOUTS.md §1-§5, §9): cart.items layout / quantity styles / savings / save for later / empty slot,
// cart.freeShipping, cart.totals variants + savings row, cart.checkoutButton bar, cart.coupon chip, and the model behind them.
import 'dart:async';

import 'package:appcanvas_app/core/json.dart';
import 'package:appcanvas_app/core/models/cart.dart';
import 'package:appcanvas_app/core/models/common.dart';
import 'package:appcanvas_app/features/commerce/cart/cart_coupon.dart';
import 'package:appcanvas_app/features/commerce/cart/cart_free_shipping.dart';
import 'package:appcanvas_app/features/commerce/cart/cart_items.dart';
import 'package:appcanvas_app/features/commerce/cart/cart_totals.dart';
import 'package:appcanvas_app/features/commerce/common/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';
import 'support/harness.dart';

const _success = Color(0xFF16A34A); // FakeTokens.success

/// A node context whose `empty` slot holds [slotWidgets].
class SlotNodeContext extends FakeNodeContext {
  SlotNodeContext(super.context, {super.props, this.slotWidgets = const []});
  final List<Widget> slotWidgets;
  @override
  List<Widget> slot(String name, {JsonMap scope = const {}}) => name == 'empty' ? slotWidgets : const [];
}

Cart cartWithFree(Object? freeShipping, {List<JsonMap>? items}) => cartFixture(items: items, extra: {'freeShipping': freeShipping});

JsonMap fs({int threshold = 5000, int remaining = 4000, bool qualified = false}) => {'threshold': threshold, 'remaining': remaining, 'qualified': qualified};

Color? textColor(WidgetTester t, String text) => t.widget<Text>(find.text(text)).style?.color;

void main() {
  group('model', () {
    test('freeShipping: parsed defensively (absent, null, malformed, no threshold = no block, never an error)', () {
      expect(cartFixture().freeShipping, isNull);
      expect(cartWithFree(null).freeShipping, isNull);
      for (final bad in <Object?>['x', 5, true, <Object?>[], {'threshold': null, 'remaining': 0, 'qualified': false}, {'threshold': 0}, {'threshold': -5}, {'threshold': 'abc'}, {'remaining': 5}]) {
        expect(cartWithFree(bad).freeShipping, isNull, reason: '$bad');
      }
      final ok = cartWithFree(fs()).freeShipping!;
      expect(ok.threshold, 5000);
      expect(ok.remaining, 4000);
      expect(ok.qualified, isFalse);
      expect(ok.progress, closeTo(0.2, 1e-9));
    });

    test('freeShipping: numeric strings and doubles are read, remaining is clamped, qualified wins', () {
      final a = FreeShipping.tryParse({'threshold': '5000', 'remaining': 1250.0, 'qualified': 'false'})!;
      expect((a.threshold, a.remaining, a.qualified), (5000, 1250, false));
      expect(FreeShipping.tryParse({'threshold': 5000.0, 'remaining': 9999, 'qualified': false})!.remaining, 5000, reason: 'never more than the threshold');
      expect(FreeShipping.tryParse({'threshold': 5000, 'remaining': -20, 'qualified': false})!.remaining, 0);
      final q = FreeShipping.tryParse({'threshold': 5000, 'remaining': 300, 'qualified': true})!;
      expect((q.remaining, q.qualified, q.progress), (0, true, 1.0));
      expect(FreeShipping.tryParse({'threshold': 5000, 'qualified': false})!.remaining, 0);
    });

    test('savings = coupon discounts + sum of (regular - price) x qty over the sale lines', () {
      final cart = cartFixture(
        items: [itemJson(onSale: true, qty: 2), itemJson(key: 'k2', name: 'Hat', unit: 2000), itemJson(key: 'k3', name: 'Cap', onSale: true, qty: 1)],
        coupons: const [{'code': 'save10', 'discount': 100, 'formatted': r'$1.00'}],
        discount: 100,
      );
      expect(cart.items[0].saving, 1000, reason: '(1500 - 1000) x 2');
      expect(cart.items[1].saving, 0);
      expect(cart.lineSavings, 1500);
      expect(cart.couponSavings, 100);
      expect(cart.savings, 1600);
      expect(cartFixture().savings, 0);
    });

    test('savings: the sum of the coupons stands in when the totals carry no discount; a regular price below the price saves nothing', () {
      final cart = cartFixture(coupons: const [{'code': 'a', 'discount': 70, 'formatted': ''}, {'code': 'b', 'discount': 30, 'formatted': ''}]);
      expect(cart.couponSavings, 100);
      final odd = Cart.fromJson({
        'items': [
          {...itemJson(onSale: true), 'unitPrice': {'current': 1000, 'regular': 900, 'onSale': true, 'formatted': {'current': r'$10.00'}}},
          {...itemJson(key: 'k2'), 'unitPrice': {'current': 1000, 'regular': 1500, 'onSale': false, 'formatted': {'current': r'$10.00'}}},
        ],
      });
      expect(odd.savings, 0);
    });
  });

  // ------------------------------------------------------------------------------------------------ cart.items
  group('cart.items layouts', () {
    testWidgets('default props: the list look of today (no cards, no "Save for later"); showSavings is on by default', (tester) async {
      final env = CommerceEnv(cart: AsyncData(cartFixture(items: [itemJson(onSale: true, qty: 2)])));
      await pumpCommerce(tester, env, block(buildCartItems));
      expect(find.byKey(const ValueKey('cart-card-k1')), findsNothing);
      expect(find.byType(QtyStepper), findsOneWidget);
      expect(find.text('Save for later'), findsNothing);
      expect(find.text('Size: M'), findsOneWidget);
      // the unit-price row of today, with the struck regular price, and the new caption (showSavings defaults to true)
      expect(find.text(r'$10.00 each'), findsOneWidget);
      expect(tester.widget<Text>(find.text(r'$15.00')).style?.decoration, TextDecoration.lineThrough);
      expect(find.text('You save \u2066\$10.00\u2069'), findsOneWidget);
    });

    testWidgets('layout cards: every line in a rounded surface card (radius lg, padding 12, 88 px image), no dividers', (tester) async {
      final env = CommerceEnv(cart: AsyncData(cartFixture(items: [itemJson(), itemJson(key: 'k2', name: 'Hat')])));
      await pumpCommerce(tester, env, block(buildCartItems, props: const {'layout': 'cards'}));
      expect(find.byKey(const ValueKey('cart-card-k1')), findsOneWidget);
      expect(find.byKey(const ValueKey('cart-card-k2')), findsOneWidget);
      expect(find.byType(Divider), findsNothing);
      final deco = tester.widget<DecoratedBox>(find.byKey(const ValueKey('cart-card-k1'))).decoration as BoxDecoration;
      expect(deco.color, const Color(0xFFF5F5F7)); // surface
      expect(deco.borderRadius, BorderRadius.circular(8)); // FakeTokens.radius('lg')
      final card = tester.getRect(find.byKey(const ValueKey('cart-card-k1')));
      final image = tester.getRect(find.byType(CommerceImage).first);
      expect(image.width, 88);
      expect(image.left - card.left, 12, reason: 'padding 12');
      // the two cards are separate boxes 12 px apart
      expect(tester.getRect(find.byKey(const ValueKey('cart-card-k2'))).top - card.bottom, 12);
    });

    testWidgets('layout cards keep compact and showImage', (tester) async {
      await pumpCommerce(tester, CommerceEnv(), block(buildCartItems, props: const {'layout': 'cards', 'compact': true}));
      expect(tester.getSize(find.byType(CommerceImage).first).width, 56);
      await pumpCommerce(tester, CommerceEnv(), block(buildCartItems, props: const {'layout': 'cards', 'showImage': false}));
      expect(find.byType(CommerceImage), findsNothing);
    });

    testWidgets('an unknown layout is the list', (tester) async {
      final env = CommerceEnv(cart: AsyncData(cartFixture()));
      await pumpCommerce(tester, env, block(buildCartItems, props: const {'layout': 'masonry', 'quantityStyle': 'dial'}));
      expect(find.byKey(const ValueKey('cart-card-k1')), findsNothing);
      expect(find.byType(QtyStepper), findsOneWidget);
    });

    for (final style in ['pill', 'compact']) {
      testWidgets('quantityStyle $style: no stepper box, +/- change the quantity through the server, limits hold', (tester) async {
        final env = CommerceEnv(cart: AsyncData(cartFixture(items: [itemJson(qty: 2, stockQty: 3)])));
        await pumpCommerce(tester, env, block(buildCartItems, props: {'quantityStyle': style}));
        expect(find.byType(QtyStepper), findsNothing);
        expect(find.byWidgetPredicate((w) => w is QtyControl && w.style == style), findsOneWidget);
        expect(find.text('2'), findsOneWidget);
        await tester.tap(find.bySemanticsLabel('Increase quantity'));
        await tester.pumpAndSettle();
        expect(env.cart.calls, ['setQuantity(k1,3)']);
        // at the stock limit (3) the + button is off; - still works
        env.cart.handler = (call, args) async => cartFixture(items: [itemJson(qty: 3, stockQty: 3)]);
        await tester.tap(find.bySemanticsLabel('Increase quantity'), warnIfMissed: false);
        await tester.pumpAndSettle();
        await tester.tap(find.bySemanticsLabel('Increase quantity'), warnIfMissed: false);
        await tester.pumpAndSettle();
        expect(env.cart.calls.where((c) => c == 'setQuantity(k1,4)'), isEmpty);
        await tester.tap(find.bySemanticsLabel('Decrease quantity'));
        await tester.pumpAndSettle();
        expect(env.cart.calls.last, 'setQuantity(k1,2)');
      });
    }

    testWidgets('quantityStyle pill is a filled pill; compact has no surface at all', (tester) async {
      await pumpCommerce(tester, CommerceEnv(), block(buildCartItems, props: const {'quantityStyle': 'pill'}));
      final pill = find.descendant(of: find.byType(QtyControl), matching: find.byWidgetPredicate((w) => w is DecoratedBox && (w.decoration as BoxDecoration).color == const Color(0xFFEAEAEE)));
      expect(pill, findsOneWidget);
      await pumpCommerce(tester, CommerceEnv(), block(buildCartItems, props: const {'quantityStyle': 'compact'}));
      expect(find.descendant(of: find.byType(QtyControl), matching: find.byWidgetPredicate((w) => w is DecoratedBox && (w.decoration as BoxDecoration).color == const Color(0xFFEAEAEE))), findsNothing);
    });

    testWidgets('showVariation false hides the attribute line', (tester) async {
      await pumpCommerce(tester, CommerceEnv(), block(buildCartItems, props: const {'showVariation': false}));
      expect(find.text('Size: M'), findsNothing);
      await pumpCommerce(tester, CommerceEnv(), block(buildCartItems, props: const {'showVariation': true}));
      expect(find.text('Size: M'), findsOneWidget);
    });

    testWidgets('showSavings true: crossed-out regular price and "You save" (regular - price) x qty on sale lines only', (tester) async {
      final env = CommerceEnv(cart: AsyncData(cartFixture(items: [itemJson(onSale: true, qty: 2), itemJson(key: 'k2', name: 'Hat')])));
      await pumpCommerce(tester, env, block(buildCartItems, props: const {'showSavings': true}));
      expect(find.text('You save \u2066\$10.00\u2069'), findsOneWidget, reason: '(15.00 - 10.00) x 2');
      expect(find.textContaining('You save'), findsOneWidget, reason: 'the full-price line has none');
      expect(tester.widget<Text>(find.text(r'$15.00')).style?.decoration, TextDecoration.lineThrough);
      expect(textColor(tester, 'You save \u2066\$10.00\u2069'), _success);
    });

    testWidgets('showSavings false hides the struck price and the caption, the unit-price row stays', (tester) async {
      CommerceEnv mk() => CommerceEnv(cart: AsyncData(cartFixture(items: [itemJson(onSale: true)])));
      await pumpCommerce(tester, mk(), block(buildCartItems, props: const {'showSavings': false}));
      expect(find.text(r'$15.00'), findsNothing);
      expect(find.textContaining('You save'), findsNothing);
      expect(find.text(r'$10.00 each'), findsOneWidget);
    });

    testWidgets('compact has no unit-price row: the crossed-out LINE price sits beside the price, then the caption', (tester) async {
      final env = CommerceEnv(cart: AsyncData(cartFixture(items: [itemJson(onSale: true, qty: 2)])));
      await pumpCommerce(tester, env, block(buildCartItems, props: const {'compact': true}));
      expect(find.textContaining('each'), findsNothing);
      expect(tester.widget<Text>(find.text(r'$30.00')).style?.decoration, TextDecoration.lineThrough, reason: 'regular 15.00 x 2');
      expect(find.text(r'$20.00'), findsOneWidget);
      expect(find.text('You save \u2066\$10.00\u2069'), findsOneWidget);
      await pumpCommerce(tester, CommerceEnv(cart: AsyncData(cartFixture(items: [itemJson(onSale: true, qty: 2)]))), block(buildCartItems, props: const {'compact': true, 'showSavings': false}));
      expect(find.text(r'$30.00'), findsNothing);
      expect(find.textContaining('You save'), findsNothing);
    });

    testWidgets('Arabic: the savings caption and the Save for later label are translated; the amount stays left-to-right', (tester) async {
      final env = CommerceEnv(cart: AsyncData(cartFixture(items: [itemJson(onSale: true)])));
      await pumpCommerce(tester, env, block(buildCartItems, props: const {'showSavings': true, 'moveToWishlist': true, 'layout': 'cards'}), rtl: true, locale: const Locale('ar'));
      expect(find.text('توفّر \u2066\$5.00\u2069'), findsOneWidget);
      expect(find.text('احفظ لوقت لاحق'), findsOneWidget);
    });
  });

  group('cart.items save for later', () {
    testWidgets('cards: a text button moves the line to the wishlist (product on the list, line removed, undo offered)', (tester) async {
      final env = CommerceEnv(cart: AsyncData(cartFixture(items: [itemJson()])));
      env.cart.handler = (call, args) async => call == 'remove' ? cartFixture(items: const []) : null;
      await pumpCommerce(tester, env, block(buildCartItems, props: const {'layout': 'cards', 'moveToWishlist': true}));
      expect(find.text('Save for later'), findsOneWidget);
      await tester.tap(find.text('Save for later'));
      await tester.pumpAndSettle();
      expect(env.wishlist.toggled, [10]);
      expect(env.wishlist.state.has(10), isTrue);
      expect(env.cart.calls, ['remove(k1)']);
      expect(find.text('Blue Shirt saved to your wishlist'), findsOneWidget);
      expect(env.nav.calls, isNot(contains('modal:login')), reason: 'guests keep the device wishlist, no sign-in step');
      // undo puts the line back in the cart
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(env.cart.calls.last, startsWith('add('));
    });

    testWidgets('list: the button is not drawn; a swipe to the end side saves for later, a swipe the other way still removes', (tester) async {
      final env = CommerceEnv(cart: AsyncData(cartFixture(items: [itemJson(), itemJson(key: 'k2', name: 'Hat', productId: 11)])), user: shopper);
      env.cart.handler = (call, args) async => call == 'remove' ? cartFixture(items: [itemJson(key: 'k2', name: 'Hat', productId: 11)]) : null;
      await pumpCommerce(tester, env, block(buildCartItems, props: const {'moveToWishlist': true}));
      expect(find.text('Save for later'), findsNothing);
      await tester.drag(find.text('Blue Shirt'), const Offset(500, 0)); // start -> end (LTR: to the right)
      await tester.pumpAndSettle();
      expect(env.wishlist.toggled, [10]);
      expect(env.cart.calls, ['remove(k1)']);
      expect(find.text('Blue Shirt'), findsNothing);
      await tester.drag(find.text('Hat'), const Offset(-500, 0)); // end -> start: remove, as before
      await tester.pumpAndSettle();
      expect(env.cart.calls, ['remove(k1)', 'remove(k2)']);
      expect(env.wishlist.toggled, [10], reason: 'removing does not touch the wishlist');
    });

    testWidgets('list without swipeToRemove still gets the save swipe, and only that one', (tester) async {
      final env = CommerceEnv(cart: AsyncData(cartFixture(items: [itemJson()])));
      env.cart.handler = (call, args) async => call == 'remove' ? cartFixture(items: const []) : null;
      await pumpCommerce(tester, env, block(buildCartItems, props: const {'moveToWishlist': true, 'swipeToRemove': false}));
      await tester.drag(find.text('Blue Shirt'), const Offset(-500, 0));
      await tester.pumpAndSettle();
      expect(env.cart.calls, isEmpty, reason: 'the removing direction is off');
      await tester.drag(find.text('Blue Shirt'), const Offset(500, 0));
      await tester.pumpAndSettle();
      expect(env.cart.calls, ['remove(k1)']);
    });

    testWidgets('a product already on the wishlist stays there (no toggle off) and the line still leaves the cart', (tester) async {
      final env = CommerceEnv(cart: AsyncData(cartFixture()), wishlistIds: {10});
      env.cart.handler = (call, args) async => call == 'remove' ? cartFixture(items: const []) : null;
      await pumpCommerce(tester, env, block(buildCartItems, props: const {'layout': 'cards', 'moveToWishlist': true}));
      await tester.tap(find.text('Save for later'));
      await tester.pumpAndSettle();
      expect(env.wishlist.toggled, isEmpty);
      expect(env.wishlist.state.has(10), isTrue);
      expect(env.cart.calls, ['remove(k1)']);
    });

    testWidgets('a failing wishlist keeps the line in the cart and shows the error', (tester) async {
      final env = CommerceEnv(cart: AsyncData(cartFixture()));
      env.wishlist.failWith = ApiException(code: 'x', message: 'Wishlist is down', status: 500);
      await pumpCommerce(tester, env, block(buildCartItems, props: const {'layout': 'cards', 'moveToWishlist': true}));
      await tester.tap(find.text('Save for later'));
      await tester.pumpAndSettle();
      expect(env.cart.calls, isEmpty);
      expect(find.text('Wishlist is down'), findsOneWidget);
      expect(find.text('Blue Shirt'), findsOneWidget);
    });

    testWidgets('without the prop nothing offers it', (tester) async {
      final env = CommerceEnv(cart: AsyncData(cartFixture()));
      await pumpCommerce(tester, env, block(buildCartItems, props: const {'layout': 'cards'}));
      expect(find.text('Save for later'), findsNothing);
      await tester.drag(find.text('Blue Shirt'), const Offset(500, 0));
      await tester.pumpAndSettle();
      expect(env.cart.calls, isEmpty, reason: 'a swipe to the start side has no action');
    });
  });

  group('cart.items empty slot', () {
    testWidgets('an empty cart shows the slot INSTEAD of the built-in empty state', (tester) async {
      final env = CommerceEnv(cart: AsyncData(cartFixture(items: const [])));
      await pumpCommerce(tester, env, (context) => buildCartItems(context, SlotNodeContext(context, slotWidgets: const [Text('Nothing yet - go and shop!')])));
      expect(find.text('Nothing yet - go and shop!'), findsOneWidget);
      expect(find.text('Your cart is empty'), findsNothing);
      expect(find.text('Continue shopping'), findsNothing);
    });

    testWidgets('no slot nodes (or none visible) = the built-in empty state', (tester) async {
      final env = CommerceEnv(cart: AsyncData(cartFixture(items: const [])));
      await pumpCommerce(tester, env, (context) => buildCartItems(context, SlotNodeContext(context)));
      expect(find.text('Your cart is empty'), findsOneWidget);
    });

    testWidgets('a cart with lines never shows the slot', (tester) async {
      final env = CommerceEnv(cart: AsyncData(cartFixture()));
      await pumpCommerce(tester, env, (context) => buildCartItems(context, SlotNodeContext(context, slotWidgets: const [Text('Nothing yet')])));
      expect(find.text('Nothing yet'), findsNothing);
      expect(find.text('Blue Shirt'), findsOneWidget);
    });

    testWidgets('the slot appears when the last line is removed', (tester) async {
      final env = CommerceEnv(cart: AsyncData(cartFixture()));
      env.cart.handler = (call, args) async => call == 'remove' ? cartFixture(items: const []) : null;
      await pumpCommerce(tester, env, (context) => buildCartItems(context, SlotNodeContext(context, slotWidgets: const [Text('Nothing yet')])));
      await tester.tap(find.bySemanticsLabel('Remove Blue Shirt'));
      await tester.pumpAndSettle();
      expect(find.text('Nothing yet'), findsOneWidget);
    });
  });

  // ------------------------------------------------------------------------------------------------ cart.freeShipping
  group('cart.freeShipping', () {
    Future<void> pumpFree(WidgetTester tester, CommerceEnv env, {Map<String, Object?> props = const {}, int wraps = 0, bool reduce = false}) =>
        pumpCommerce(tester, env, (context) {
          Widget child = block(buildCartFreeShipping, props: props)(context);
          if (reduce) child = MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: true), child: child);
          return child;
        });

    double fill(WidgetTester t) => t.widget<FractionallySizedBox>(find.byKey(const ValueKey('free-shipping-fill'))).widthFactor!;

    testWidgets('not reached: the message with {remaining} formatted like the shop money, and a bar at progress', (tester) async {
      final env = CommerceEnv(cart: AsyncData(cartWithFree(fs())));
      await pumpFree(tester, env);
      expect(find.text('Add \u2066\$40.00\u2069 more for free shipping'), findsOneWidget);
      expect(fill(tester), closeTo(0.2, 1e-9));
      expect(find.byKey(const ValueKey('free-shipping-card')), findsOneWidget, reason: 'card is the default variant');
      expect(find.byIcon(Icons.local_shipping_outlined), findsOneWidget);
    });

    testWidgets('{remaining} and {threshold} in a custom message', (tester) async {
      final env = CommerceEnv(cart: AsyncData(cartWithFree(fs(threshold: 12500, remaining: 2550))));
      await pumpFree(tester, env, props: const {'message': 'Spend {threshold}, only {remaining} to go'});
      expect(find.text('Spend \u2066\$125.00\u2069, only \u2066\$25.50\u2069 to go'), findsOneWidget);
    });

    testWidgets('reached: the success message with a check, a full bar; showWhenQualified false hides it', (tester) async {
      CommerceEnv env() => CommerceEnv(cart: AsyncData(cartWithFree(fs(remaining: 0, qualified: true))));
      await pumpFree(tester, env());
      expect(find.text('You’ve unlocked free shipping!'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
      expect(fill(tester), 1.0);
      await pumpFree(tester, env(), props: const {'showWhenQualified': false});
      expect(find.byKey(const ValueKey('free-shipping-card')), findsNothing);
      expect(find.text('You’ve unlocked free shipping!'), findsNothing);
      await pumpFree(tester, env(), props: const {'successMessage': 'Free delivery, yay', 'showWhenQualified': true});
      expect(find.text('Free delivery, yay'), findsOneWidget);
    });

    testWidgets('hidden without a rule (threshold null), without the field, with a malformed one and for an empty cart', (tester) async {
      for (final cart in [
        cartWithFree({'threshold': null, 'remaining': 0, 'qualified': false}),
        cartFixture(),
        cartWithFree('garbage'),
        cartWithFree(fs(), items: const []),
      ]) {
        await pumpFree(tester, CommerceEnv(cart: AsyncData(cart)));
        expect(find.byKey(const ValueKey('free-shipping-card')), findsNothing);
        expect(find.textContaining('free shipping'), findsNothing);
        expect(tester.takeException(), isNull);
      }
      await pumpFree(tester, CommerceEnv(cart: const AsyncLoading()));
      expect(find.byKey(const ValueKey('free-shipping-card')), findsNothing);
    });

    testWidgets('a hidden block takes no room (the node style box is not even built)', (tester) async {
      var wraps = 0;
      await pumpCommerce(tester, CommerceEnv(cart: AsyncData(cartFixture())), (context) => FreeShippingView(wrap: (c) {
            wraps++;
            return c;
          }, message: 'm', successMessage: 's'));
      expect(wraps, 0);
      await pumpCommerce(tester, CommerceEnv(cart: AsyncData(cartWithFree(fs()))), (context) => FreeShippingView(wrap: (c) {
            wraps++;
            return c;
          }, message: 'm', successMessage: 's'));
      expect(wraps, greaterThan(0));
    });

    testWidgets('progress comes from the server\'s remaining, never from the cart subtotal', (tester) async {
      // subtotal $10.00 of a $50.00 threshold would be 20 %, but the server says $10.00 remain (a coupon / the discount rule moved the base): 80 %
      final env = CommerceEnv(cart: AsyncData(cartWithFree(fs(remaining: 1000))));
      await pumpFree(tester, env);
      expect(find.text('Add \u2066\$10.00\u2069 more for free shipping'), findsOneWidget);
      expect(fill(tester), closeTo(0.8, 1e-9));
      expect(cartWithFree(fs(remaining: 1000)).totals.subtotal, 1000);
      expect(cartWithFree(fs(remaining: 1000)).freeShipping!.progress, closeTo(0.8, 1e-9));
    });

    testWidgets('qualified (e.g. a free-shipping coupon with `either`) is a full bar and the success text even when the subtotal is below the threshold; remaining is 0', (tester) async {
      final cart = cartWithFree({'threshold': 5000, 'remaining': 1234, 'qualified': true});
      expect(cart.totals.subtotal, lessThan(5000));
      expect(cart.freeShipping!.remaining, 0, reason: 'qualified means nothing remains');
      await pumpFree(tester, CommerceEnv(cart: AsyncData(cart)));
      expect(find.text('You’ve unlocked free shipping!'), findsOneWidget);
      expect(fill(tester), 1.0);
    });

    testWidgets('minimum met but not qualified (a rule that also needs a coupon: the coupon is missing): hidden, never "Add \$0.00 more"', (tester) async {
      await pumpFree(tester, CommerceEnv(cart: AsyncData(cartWithFree(fs(remaining: 0, qualified: false)))));
      expect(find.byKey(const ValueKey('free-shipping-card')), findsNothing);
      expect(find.byKey(const ValueKey('free-shipping-fill')), findsNothing);
      expect(find.textContaining('more for free shipping'), findsNothing);
      expect(find.textContaining('0.00'), findsNothing);
      await pumpFree(tester, CommerceEnv(cart: AsyncData(cartWithFree(fs(remaining: 0, qualified: false)))), props: const {'variant': 'bar'});
      expect(find.byKey(const ValueKey('free-shipping-fill')), findsNothing);
      // a negative remaining is the same as none
      await pumpFree(tester, CommerceEnv(cart: AsyncData(cartWithFree(fs(remaining: -50)))));
      expect(find.byKey(const ValueKey('free-shipping-card')), findsNothing);
      // one minor unit left is still shown
      await pumpFree(tester, CommerceEnv(cart: AsyncData(cartWithFree(fs(remaining: 1)))));
      expect(find.text('Add \u2066\$0.01\u2069 more for free shipping'), findsOneWidget);
    });

    testWidgets('variant bar: the text over a full-width bar, no card', (tester) async {
      final env = CommerceEnv(cart: AsyncData(cartWithFree(fs())));
      await pumpFree(tester, env, props: const {'variant': 'bar'});
      expect(find.byKey(const ValueKey('free-shipping-card')), findsNothing);
      expect(find.byKey(const ValueKey('free-shipping-fill')), findsOneWidget);
      expect(find.textContaining('more for free shipping'), findsOneWidget);
      // full width: no inset on either side
      expect(tester.getRect(find.byKey(const ValueKey('free-shipping-fill'))).left, 0);
    });

    testWidgets('the bar animates 250 ms when the cart changes', (tester) async {
      final env = CommerceEnv(cart: AsyncData(cartWithFree(fs())));
      env.cart.handler = (call, args) async => cartWithFree(fs(remaining: 2000));
      await pumpFree(tester, env);
      expect(fill(tester), closeTo(0.2, 1e-9));
      unawaited(env.cart.applyCoupon('x'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 125));
      final mid = fill(tester);
      expect(mid, greaterThan(0.2));
      expect(mid, lessThan(0.6));
      await tester.pump(const Duration(milliseconds: 130));
      expect(fill(tester), closeTo(0.6, 1e-9));
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('reduced motion: the bar jumps', (tester) async {
      final env = CommerceEnv(cart: AsyncData(cartWithFree(fs())));
      env.cart.handler = (call, args) async => cartWithFree(fs(remaining: 2000));
      await pumpFree(tester, env, reduce: true);
      unawaited(env.cart.applyCoupon('x'));
      await tester.pump();
      await tester.pump();
      expect(fill(tester), closeTo(0.6, 1e-9));
    });

    testWidgets('the bar colour and the icon are the designer\'s; the check is the success colour', (tester) async {
      final env = CommerceEnv(cart: AsyncData(cartWithFree(fs())));
      await pumpCommerce(tester, env, (context) => const FreeShippingView(message: 'Add {remaining}', successMessage: 'Done', barColor: Color(0xFFFF8800), icon: Icons.favorite));
      final fillBox = find.descendant(of: find.byKey(const ValueKey('free-shipping-fill')), matching: find.byType(ColoredBox));
      expect(tester.widget<ColoredBox>(fillBox).color, const Color(0xFFFF8800));
      expect(find.byIcon(Icons.favorite), findsOneWidget);
      await pumpCommerce(tester, CommerceEnv(cart: AsyncData(cartWithFree(fs(remaining: 0, qualified: true)))), (context) => const FreeShippingView(message: 'm', successMessage: 'Done', barColor: Color(0xFFFF8800), icon: Icons.favorite));
      expect(tester.widget<Icon>(find.byIcon(Icons.check_circle)).color, _success);
      expect(find.byIcon(Icons.favorite), findsNothing);
    });

    testWidgets('Arabic + RTL: translated defaults, the amount isolated, the bar fills from the right', (tester) async {
      final env = CommerceEnv(cart: AsyncData(cartWithFree(fs())));
      await pumpCommerce(tester, env, block(buildCartFreeShipping), rtl: true, locale: const Locale('ar'));
      expect(find.text('أضف \u2066\$40.00\u2069 للحصول على شحن مجاني'), findsOneWidget);
      final track = tester.getRect(find.byKey(const ValueKey('free-shipping-fill')));
      final card = tester.getRect(find.byKey(const ValueKey('free-shipping-card')));
      expect(track.right, closeTo(card.right - 12, 0.5), reason: 'fills from the start side = right');
    });

    testWidgets('semantics: one live region with the text and the percentage', (tester) async {
      final handle = tester.ensureSemantics();
      final env = CommerceEnv(cart: AsyncData(cartWithFree(fs())));
      await pumpFree(tester, env);
      expect(find.bySemanticsLabel(RegExp('more for free shipping')), findsOneWidget);
      expect(tester.getSemantics(find.bySemanticsLabel(RegExp('more for free shipping'))).value, '20%');
      handle.dispose();
    });
  });

  // ------------------------------------------------------------------------------------------------ cart.totals
  group('cart.totals', () {
    CommerceEnv savingsEnv() => CommerceEnv(
          cart: AsyncData(cartFixture(
            items: [itemJson(onSale: true, qty: 2)],
            coupons: const [{'code': 'save10', 'discount': 100, 'formatted': r'$1.00'}],
            discount: 100,
          )),
        );

    testWidgets('default: the card with the rows and no savings row (a node that never set showSavings keeps today\'s look)', (tester) async {
      await pumpCommerce(tester, savingsEnv(), block(buildCartTotals));
      expect(find.byType(SectionCard), findsOneWidget);
      expect(find.text('Subtotal'), findsOneWidget);
      expect(find.textContaining('You saved'), findsNothing);
    });

    testWidgets('showSavings: "You saved" = coupon + sale savings in the success colour; hidden at 0 and when off', (tester) async {
      await pumpCommerce(tester, savingsEnv(), block(buildCartTotals, props: const {'showSavings': true}));
      expect(find.text('You saved'), findsOneWidget);
      expect(find.text('\u2066\$11.00\u2069'), findsOneWidget, reason: '10.00 sale savings + 1.00 coupon');
      expect(textColor(tester, 'You saved'), _success);
      expect(tester.widget<Text>(find.text('\u2066\$11.00\u2069')).style?.color, _success);
      await pumpCommerce(tester, CommerceEnv(), block(buildCartTotals, props: const {'showSavings': true}));
      expect(find.textContaining('You saved'), findsNothing, reason: 'nothing saved');
      await pumpCommerce(tester, savingsEnv(), block(buildCartTotals, props: const {'showSavings': false}));
      expect(find.textContaining('You saved'), findsNothing);
    });

    testWidgets('the savings row does not depend on the breakdown', (tester) async {
      await pumpCommerce(tester, savingsEnv(), block(buildCartTotals, props: const {'showSavings': true, 'breakdown': false}));
      expect(find.text('Subtotal'), findsNothing);
      expect(find.text('You saved'), findsOneWidget);
      expect(find.text('Total'), findsOneWidget);
    });

    testWidgets('variant plain: the same rows without the surface', (tester) async {
      await pumpCommerce(tester, savingsEnv(), block(buildCartTotals, props: const {'variant': 'plain'}));
      expect(find.byType(SectionCard), findsNothing);
      expect(find.text('Subtotal'), findsOneWidget);
      expect(find.text(r'$14.00'), findsOneWidget);
    });

    testWidgets('variant receipt: dotted leaders, tabular figures, a dashed divider above the total, on a surface', (tester) async {
      await pumpCommerce(tester, savingsEnv(), block(buildCartTotals, props: const {'variant': 'receipt', 'showSavings': true}));
      expect(find.byType(SectionCard), findsOneWidget);
      expect(find.byType(ReceiptRow), findsNWidgets(5), reason: 'subtotal, discount, shipping, total, saved');
      final value = tester.widget<Text>(find.text(r'$10.00'));
      expect(value.style?.fontFeatures, contains(const FontFeature.tabularFigures()));
      // a dashed line sits above the total row, below the last breakdown row
      final dashed = tester.getRect(find.byType(DashedLine));
      expect(dashed.top, greaterThan(tester.getRect(find.text('Shipping')).bottom));
      expect(dashed.bottom, lessThan(tester.getRect(find.text('Total')).top));
      expect(find.byType(Divider), findsNothing);
      // the leader: one painted dotted line per row, between label and amount
      // every amount ends at the right edge of the card's padding (found on the simulator: a Flexible label next to the Expanded leader
      // used to split the free space and leave the amounts short of the edge)
      final card = tester.getRect(find.byType(SectionCard));
      for (final amount in [r'$10.00', r'$5.00', r'$14.00']) {
        expect(tester.getRect(find.text(amount)).right, closeTo(card.right - 14, 0.6), reason: amount);
      }
      final labelRight = tester.getRect(find.text('Subtotal')).right;
      final amountLeft = tester.getRect(find.text(r'$10.00')).left;
      expect(amountLeft - labelRight, greaterThan(20));
    });

    testWidgets('card rows: labels at the start, EVERY amount at the end of the row (found on the simulator: they started in the middle)', (tester) async {
      await pumpCommerce(tester, savingsEnv(), block(buildCartTotals));
      final card = tester.getRect(find.byType(SectionCard));
      for (final amount in [r'$10.00', r'$14.00']) {
        expect(tester.getRect(find.text(amount)).right, closeTo(card.right - 14, 0.6), reason: amount);
      }
      expect(tester.getRect(find.text('Subtotal')).left, closeTo(card.left + 14, 0.6));
      // and mirrored in RTL
      await pumpCommerce(tester, savingsEnv(), block(buildCartTotals), rtl: true);
      final rtlCard = tester.getRect(find.byType(SectionCard));
      expect(tester.getRect(find.text(r'$14.00')).left, closeTo(rtlCard.left + 14, 0.6));
      expect(tester.getRect(find.text('Subtotal')).right, closeTo(rtlCard.right - 14, 0.6));
    });

    testWidgets('the checkout summary keeps using the card totals (older CartTotalsView API)', (tester) async {
      await pumpCommerce(tester, CommerceEnv(), (context) => const CartTotalsView(card: false));
      expect(find.byType(SectionCard), findsNothing);
    });
  });

  // ------------------------------------------------------------------------------------------------ cart.checkoutButton
  group('cart.checkoutButton', () {
    testWidgets('button (default): the label with the total inside, as before', (tester) async {
      await pumpCommerce(tester, CommerceEnv(), block(buildCheckoutButton, props: const {'label': 'Checkout'}));
      expect(find.text('Checkout · \u2066\$15.00\u2069'), findsOneWidget);
      expect(find.text('Total'), findsNothing);
    });

    testWidgets('bar: caption Total over the bold amount at the start, the button at the end; tapping goes to the checkout', (tester) async {
      final env = CommerceEnv();
      await pumpCommerce(tester, env, block(buildCheckoutButton, props: const {'variant': 'bar', 'label': 'Pay now'}));
      expect(find.text('Total'), findsOneWidget);
      expect(find.text('\u2066\$15.00\u2069'), findsOneWidget);
      expect(find.text('Pay now'), findsOneWidget);
      final total = tester.getRect(find.text('Total'));
      final amount = tester.getRect(find.text('\u2066\$15.00\u2069'));
      final button = tester.getRect(find.byType(FilledButton));
      expect(amount.top, greaterThanOrEqualTo(total.bottom - 1), reason: 'the caption is over the amount');
      expect(button.left, greaterThan(amount.right), reason: 'total at the start, button at the end');
      expect(button.right, closeTo(400, 0.5), reason: 'no own outer inset');
      expect(tester.widget<Text>(find.text('\u2066\$15.00\u2069')).style?.fontWeight, FontWeight.w700);
      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();
      expect(env.nav.calls, contains('open:checkout'));
    });

    testWidgets('bar with showTotal false: no amount, the button fills the bar', (tester) async {
      await pumpCommerce(tester, CommerceEnv(), block(buildCheckoutButton, props: const {'variant': 'bar', 'showTotal': false}));
      expect(find.text('Total'), findsNothing);
      expect(find.textContaining(r'$15.00'), findsNothing);
      final button = tester.getRect(find.byType(FilledButton));
      expect(button.left, closeTo(0, 0.5));
      expect(button.right, closeTo(400, 0.5));
    });

    testWidgets('bar is disabled like the button when the cart cannot be checked out (out-of-stock line)', (tester) async {
      final env = CommerceEnv(cart: AsyncData(cartFixture(items: [itemJson(stock: 'outofstock')])));
      await pumpCommerce(tester, env, block(buildCheckoutButton, props: const {'variant': 'bar'}));
      expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
    });

    testWidgets('bar RTL: the total moves to the right, text scale 1.5 does not overflow', (tester) async {
      await pumpCommerce(tester, CommerceEnv(), block(buildCheckoutButton, props: const {'variant': 'bar'}), rtl: true, textScale: 1.5, locale: const Locale('ar'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(tester.getRect(find.text('\u2066\$15.00\u2069')).center.dx, greaterThan(tester.getRect(find.byType(FilledButton)).center.dx));
    });
  });

  // ------------------------------------------------------------------------------------------------ cart.coupon
  group('cart.coupon chip', () {
    testWidgets('a compact "Have a promo code?" row with an add icon; no field until it is tapped', (tester) async {
      final env = CommerceEnv();
      await pumpCommerce(tester, env, block(buildCartCoupon, props: const {'variant': 'chip'}));
      expect(find.text('Have a promo code?'), findsOneWidget);
      expect(find.byIcon(Icons.add), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(tester.getSize(find.byType(InkWell).first).height, lessThanOrEqualTo(52), reason: 'compact');
    });

    testWidgets('tapping opens the same sheet as variant sheet and applies the code', (tester) async {
      final env = CommerceEnv();
      await pumpCommerce(tester, env, block(buildCartCoupon, props: const {'variant': 'chip'}));
      await tester.tap(find.text('Have a promo code?'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
      expect(find.text('Have a coupon?'), findsOneWidget, reason: 'the sheet of the sheet variant');
      await tester.enterText(find.byType(TextField), 'save10');
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();
      expect(env.cart.calls, ['applyCoupon(save10)']);
      expect(find.byType(TextField), findsNothing, reason: 'the sheet closes after the coupon was applied');
    });

    testWidgets('applied coupons are removable chips under the row', (tester) async {
      final env = CommerceEnv(cart: AsyncData(cartFixture(coupons: const [{'code': 'save10', 'discount': 100, 'formatted': r'$1.00'}], discount: 100)));
      env.cart.handler = (call, args) async => cartFixture();
      await pumpCommerce(tester, env, block(buildCartCoupon, props: const {'variant': 'chip'}));
      expect(find.text(r'SAVE10 · -$1.00'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Remove coupon save10'));
      await tester.pumpAndSettle();
      expect(env.cart.calls, ['removeCoupon(save10)']);
      expect(find.text(r'SAVE10 · -$1.00'), findsNothing);
    });

    testWidgets('hidden for an empty cart; inline and sheet are unchanged', (tester) async {
      await pumpCommerce(tester, CommerceEnv(cart: AsyncData(cartFixture(items: const []))), block(buildCartCoupon, props: const {'variant': 'chip'}));
      expect(find.text('Have a promo code?'), findsNothing);
      await pumpCommerce(tester, CommerceEnv(), block(buildCartCoupon));
      expect(find.byType(TextField), findsOneWidget);
      await pumpCommerce(tester, CommerceEnv(), block(buildCartCoupon, props: const {'variant': 'sheet'}));
      expect(find.text('Have a coupon?'), findsOneWidget);
      expect(find.text('Have a promo code?'), findsNothing);
    });

    testWidgets('Arabic: translated label', (tester) async {
      await pumpCommerce(tester, CommerceEnv(), block(buildCartCoupon, props: const {'variant': 'chip'}), rtl: true, locale: const Locale('ar'));
      expect(find.text('هل لديك رمز ترويجي؟'), findsOneWidget);
    });
  });

  group('RTL / large text / tablet', () {
    testWidgets('every cart block renders without overflow in RTL at text scale 1.5, phone and tablet', (tester) async {
      for (final size in [const Size(390, 900), const Size(820, 1100)]) {
        final env = CommerceEnv(
          cart: AsyncData(cartFixture(
            items: [itemJson(onSale: true, qty: 2, name: 'A very long product name that has to wrap onto a second line for sure'), itemJson(key: 'k2', name: 'Hat')],
            coupons: const [{'code': 'save10', 'discount': 100, 'formatted': r'$1.00'}],
            discount: 100,
            extra: {'freeShipping': fs()},
          )),
        );
        await pumpCommerce(
          tester,
          env,
          (context) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              buildCartItems(context, FakeNodeContext(context, props: const {'layout': 'cards', 'quantityStyle': 'pill', 'showSavings': true, 'moveToWishlist': true})),
              buildCartFreeShipping(context, FakeNodeContext(context)),
              buildCartCoupon(context, FakeNodeContext(context, props: const {'variant': 'chip'})),
              buildCartTotals(context, FakeNodeContext(context, props: const {'variant': 'receipt', 'showSavings': true})),
              buildCheckoutButton(context, FakeNodeContext(context, props: const {'variant': 'bar'})),
            ],
          ),
          rtl: true,
          textScale: 1.5,
          size: size,
          locale: const Locale('ar'),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$size');
      }
    });
  });
}
