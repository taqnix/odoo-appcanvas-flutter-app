// Release `features` switches in the cart and checkout (App settings > Features): Coupons, Guest checkout and the wishlist's
// "Save for later". A release that does not carry a key keeps today's behaviour.
import 'package:appcanvas_app/core/models/account.dart';
import 'package:appcanvas_app/core/models/checkout.dart';
import 'package:appcanvas_app/core/providers.dart';
import 'package:appcanvas_app/features/commerce/cart/cart_coupon.dart';
import 'package:appcanvas_app/features/commerce/cart/cart_items.dart';
import 'package:appcanvas_app/features/commerce/cart/cart_totals.dart';
import 'package:appcanvas_app/features/commerce/checkout/checkout_flow.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';
import 'support/harness.dart';

Override features(Map<String, Object?> f) => releaseConfigProvider.overrideWithValue({'features': f});

CommerceEnv readyEnv({User? user, CheckoutInfo? info, Map<String, Object?>? features_}) {
  final env = CommerceEnv(cart: AsyncData(cartFixture(billing: billingUs)), user: user, info: info);
  if (features_ != null) env.extra.add(features(features_));
  return env;
}

void main() {
  group('Coupons switch', () {
    testWidgets('cart.coupon is drawn by default and when the switch is on', (tester) async {
      for (final f in <Map<String, Object?>>[{}, {'coupons': true}]) {
        final env = CommerceEnv()..extra.add(features(f));
        await pumpCommerce(tester, env, block(buildCartCoupon));
        expect(find.byType(CouponBox), findsOneWidget, reason: '$f');
      }
    });

    testWidgets('checkout: no coupon field while the switch is off, the field is there by default', (tester) async {
      final on = readyEnv(user: shopper);
      await pumpCommerce(tester, on, block(buildCheckoutFlow, props: const {'variant': 'single'}));
      await tester.pumpAndSettle();
      expect(find.byType(CouponBox), findsOneWidget);

      final off = readyEnv(user: shopper, features_: const {'coupons': false});
      await pumpCommerce(tester, off, block(buildCheckoutFlow, props: const {'variant': 'single'}));
      await tester.pumpAndSettle();
      expect(find.text('Billing details'), findsOneWidget, reason: 'the checkout itself still works');
      expect(find.byType(CouponBox), findsNothing);
    });
  });

  group('Guest checkout switch', () {
    testWidgets('off: a guest must sign in first even when the store allows guest orders; the form comes after sign-in', (tester) async {
      final env = readyEnv(features_: const {'guestCheckout': false}); // the store's own answer: guestCheckout true
      env.nav.onModal = (_) => env.auth.signIn(shopper);
      await pumpCommerce(tester, env, block(buildCheckoutFlow));
      await tester.pumpAndSettle();
      expect(find.text('Sign in to check out'), findsOneWidget);
      expect(find.text('Billing details'), findsNothing);
      await tester.tap(find.text('Sign in'));
      await tester.pumpAndSettle();
      expect(find.text('Sign in to check out'), findsNothing);
      expect(find.text('Billing details'), findsOneWidget);
    });

    testWidgets('off: a signed-in shopper sees the form at once', (tester) async {
      final env = readyEnv(user: shopper, features_: const {'guestCheckout': false});
      await pumpCommerce(tester, env, block(buildCheckoutFlow));
      await tester.pumpAndSettle();
      expect(find.text('Sign in to check out'), findsNothing);
      expect(find.text('Billing details'), findsOneWidget);
    });

    testWidgets('on, or not in the release: a guest checks out as a guest', (tester) async {
      for (final f in <Map<String, Object?>>[{}, {'guestCheckout': true}]) {
        final env = readyEnv(features_: f);
        await pumpCommerce(tester, env, block(buildCheckoutFlow));
        await tester.pumpAndSettle();
        expect(find.text('Sign in to check out'), findsNothing, reason: '$f');
        expect(find.text('Billing details'), findsOneWidget, reason: '$f');
      }
    });

    testWidgets('the cart\'s checkout button sends a guest to sign in first when the switch is off', (tester) async {
      final env = CommerceEnv(); // checkout info says guests are welcome
      env.extra.add(features(const {'guestCheckout': false}));
      env.nav.onModal = (_) => env.auth.signIn(shopper);
      await pumpCommerce(tester, env, block(buildCheckoutButton));
      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();
      expect(env.nav.calls, ['modal:login', 'open:checkout']);
    });

    testWidgets('the checkout button lets a guest straight through when the switch is on', (tester) async {
      final env = CommerceEnv();
      env.extra.add(features(const {'guestCheckout': true}));
      await pumpCommerce(tester, env, block(buildCheckoutButton));
      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();
      expect(env.nav.calls, ['open:checkout']);
    });

    testWidgets('a guest who closes the sign-in modal stays on the cart', (tester) async {
      final env = CommerceEnv();
      env.extra.add(features(const {'guestCheckout': false}));
      await pumpCommerce(tester, env, block(buildCheckoutButton));
      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();
      expect(env.nav.calls, ['modal:login']);
    });
  });

  group('Wishlist switch: Save for later', () {
    testWidgets('on: the cards layout offers "Save for later"', (tester) async {
      final env = CommerceEnv(cart: AsyncData(cartFixture(items: [itemJson()])));
      env.extra.add(features(const {'wishlist': true}));
      await pumpCommerce(tester, env, block(buildCartItems, props: const {'layout': 'cards', 'moveToWishlist': true}));
      expect(find.text('Save for later'), findsOneWidget);
    });

    testWidgets('off: no "Save for later" button in the cards layout', (tester) async {
      final env = CommerceEnv(cart: AsyncData(cartFixture(items: [itemJson()])));
      env.extra.add(features(const {'wishlist': false}));
      await pumpCommerce(tester, env, block(buildCartItems, props: const {'layout': 'cards', 'moveToWishlist': true}));
      expect(find.text('Blue Shirt'), findsOneWidget);
      expect(find.text('Save for later'), findsNothing);
    });

    testWidgets('off: the swipe no longer saves for later (nothing reaches the wishlist); the other swipe still removes', (tester) async {
      final env = CommerceEnv(cart: AsyncData(cartFixture(items: [itemJson(), itemJson(key: 'k2', name: 'Hat', productId: 11)])), user: shopper);
      env.extra.add(features(const {'wishlist': false}));
      env.cart.handler = (call, args) async => call == 'remove' ? cartFixture(items: [itemJson(key: 'k2', name: 'Hat', productId: 11)]) : null;
      await pumpCommerce(tester, env, block(buildCartItems, props: const {'moveToWishlist': true}));
      await tester.drag(find.text('Blue Shirt'), const Offset(-500, 0)); // end side: remove
      await tester.pumpAndSettle();
      expect(env.wishlist.toggled, isEmpty);
      expect(env.cart.calls, ['remove(k1)']);
    });
  });
}
