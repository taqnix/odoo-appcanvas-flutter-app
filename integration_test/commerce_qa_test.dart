// Visual QA walk of cart, checkout, auth and account screens on a simulator:
//   tool/e2e/capture.sh <udid> build/polish_shots/commerce integration_test/commerce_qa_test.dart
// Creates guest orders and one new @example.com account on the throwaway Odoo dev site. Shots are named com-NN-<state>.
import 'package:appcanvas_app/core/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'support/e2e.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('commerce + account visual QA', (tester) async {
    final e = E2E(tester);
    final errorBuilder = ErrorWidget.builder;
    final stamp = DateTime.now().millisecondsSinceEpoch;
    await e.boot();

    // ------------------------------------------------------------------ cart
    final cart = e.c.read(cartProvider.notifier);
    try {
      await cart.clear();
    } catch (_) {}
    e.nav.openCart();
    await e.wait(3000);
    await e.shot('com-01-cart-empty');

    await cart.add(productId: 108, quantity: 1); // Wireless Earbuds $59 (free shipping threshold)
    await cart.add(productId: 128, quantity: 2); // Scented Candle
    e.nav.openCart();
    await e.wait(3500);
    await e.shot('com-02-cart-items');
    await e.scrollToEnd();
    await e.shot('com-03-cart-bottom');
    await e.scrollToTop();

    await e.enter('Coupon code', 'NOPE123');
    await e.tapText('Apply');
    await e.wait(2500);
    e.unfocus();
    await e.shot('com-04-coupon-invalid');
    await e.enter('Coupon code', 'SAVE10');
    await e.tapText('Apply');
    await e.wait(3000);
    e.unfocus();
    debugPrint('E2E-COUPONS:${e.c.read(cartProvider).valueOrNull?.coupons.map((c) => c.code).toList()}');
    if (e.c.read(cartProvider).valueOrNull?.coupons.isEmpty ?? true) {
      // the second enterText into the field (after the error state) does not reach it on the simulator: apply through
      // the cart controller so the discount row is still captured
      e.miss('coupon typed through the UI');
      await cart.applyCoupon('SAVE10');
      await e.wait(2000);
    }
    await e.shot('com-05-coupon-save10');
    await e.scroll(500);
    await e.shot('com-06-cart-discount-row');
    await e.scrollToTop();

    await e.tapSemantics('Increase quantity');
    await e.wait(2500);
    await e.shot('com-07-qty-changed');
    if (await e.tap(find.bySemanticsLabel(RegExp(r'^Remove Scented')), what: 'remove candle')) {
      await e.wait(1200);
      await e.shot('com-08-removed-undo');
      await e.tapText('Undo');
      await e.wait(2500);
      await e.shot('com-09-undo-restored');
    }

    // ------------------------------------------------------------------ checkout (guest)
    e.nav.open('checkout');
    await e.wait(5000);
    await e.shot('com-10-checkout');
    await e.tapText('Continue');
    await e.wait(1500);
    await e.shot('com-11-checkout-blank-errors');
    await e.scrollToEnd();
    await e.shot('com-12-checkout-blank-errors-bottom');
    await e.scrollToTop();
    await e.enter('First name', 'Polish');
    await e.enter('Last name', 'Tester');
    await e.enter('Street address', '1 Test Street');
    await e.enter('Town / City', 'San Jose');
    await e.enter('ZIP Code', '95112');
    await e.enter('Phone', '5550100');
    await e.enter('Email', 'polish.$stamp@example.com');
    e.unfocus();
    await e.tapText('Ship to a different address');
    await e.wait(1200);
    await e.shot('com-13-ship-different');
    await e.scroll(600);
    await e.shot('com-14-ship-different-form');
    await e.tapText('Ship to a different address'); // back to the billing address
    await e.wait(800);
    await e.tapText('Continue');
    await e.wait(3000);
    await e.shot('com-15-delivery');
    await e.tapText('Continue');
    await e.wait(3000);
    await e.tapText('Bank transfer');
    await e.shot('com-16-payment-bacs');
    await e.tapText('Cash on delivery');
    await e.shot('com-17-payment-cod');
    await e.tapText('Bank transfer');
    await e.tapText('Place order');
    await e.wait(8000);
    await e.shot('com-18-order-success-bacs');
    await e.scrollToEnd();
    await e.shot('com-19-order-success-bottom');

    // ------------------------------------------------------------------ auth
    e.nav.open('account');
    await e.wait(3000);
    await e.shot('com-20-account-guest');
    e.nav.open('login');
    await e.wait(2500);
    await e.shot('com-21-login');
    await e.tapText('Sign in', last: true);
    await e.wait(800);
    await e.shot('com-22-login-blank');
    await e.enter('Email or username', 'shopper@example.com');
    await e.enter('Password', 'wrong-password-1');
    e.unfocus();
    final signIn = find.widgetWithText(FilledButton, 'Sign in');
    await e.tap(signIn.evaluate().isNotEmpty ? signIn.last : find.text('Sign in').last, what: 'sign in');
    await e.wait(4000);
    await e.shot('com-23-login-wrong-password');
    if (await e.tapText('Forgot password?')) {
      await e.wait(1200);
      await e.shot('com-24-forgot');
      final email = find.descendant(of: find.byType(BottomSheet), matching: find.byType(TextField));
      if (email.evaluate().isNotEmpty) await tester.enterText(email.first, 'shopper@example.com');
      await e.tapText('Send link');
      await e.wait(3500);
      await e.shot('com-25-forgot-sent');
      await tester.tapAt(const Offset(20, 120));
      await e.wait(800);
    }
    e.nav.open('register');
    await e.wait(2500);
    await e.shot('com-26-register');
    await e.tapText('Create account', last: true);
    await e.wait(800);
    await e.shot('com-27-register-blank');
    await e.enter('Email', 'not-an-email');
    await e.enter('Password', '123');
    e.unfocus();
    await e.tapText('Create account', last: true);
    await e.wait(800);
    await e.shot('com-28-register-invalid');

    // ------------------------------------------------------------------ signed in
    await e.login('shopper@example.com', 'Shopper#123');
    debugPrint('E2E-LOGGED-IN:${e.c.read(authProvider).isLoggedIn}');
    e.nav.open('account');
    await e.wait(3000);
    await e.shot('com-29-account-menu');
    await e.scrollToEnd();
    await e.shot('com-30-account-settings');

    e.nav.open('profile');
    await e.wait(3000);
    await e.shot('com-31-profile');
    await e.scrollToEnd();
    await e.shot('com-32-profile-bottom');

    e.nav.open('addresses');
    await e.wait(3500);
    await e.shot('com-33-addresses');
    if (await e.tapText('Add address')) {
      await e.wait(1500);
      await e.shot('com-34-address-form');
      await e.enter('Label', 'QA $stamp');
      await e.enter('First name', 'Qa');
      await e.enter('Last name', 'Shopper');
      await e.enter('Street address', '9 Polish Road');
      await e.enter('City', 'Austin');
      await e.enter('Postcode', '73301');
      e.unfocus();
      await e.tapText('Save', last: true);
      await e.wait(3500);
      await e.shot('com-35-address-added');
    }
    final mine = find.text('QA $stamp');
    if (mine.evaluate().isNotEmpty) {
      await e.tapText('QA $stamp');
      await e.wait(1500);
      await e.shot('com-36-address-edit');
      await e.enter('City', 'Dallas');
      e.unfocus();
      await e.tapText('Save', last: true);
      await e.wait(3000);
      // delete: the card's delete control
      final del = find.byTooltip('Delete').evaluate().isNotEmpty ? find.byTooltip('Delete') : find.text('Delete');
      if (await e.tap(del, what: 'delete address')) {
        await e.wait(1000);
        await e.shot('com-37-address-delete-confirm');
        await e.tapText('Delete', last: true);
        await e.wait(3000);
        await e.shot('com-38-address-deleted');
      }
    }

    e.nav.open('notifications');
    await e.wait(3500);
    await e.shot('com-39-notifications');

    // wishlist signed in
    await e.c.read(wishlistProvider.notifier).toggle(108);
    e.nav.open('wishlist');
    await e.wait(4000);
    await e.shot('com-40-wishlist-signed-in');
    await e.c.read(wishlistProvider.notifier).toggle(108);

    // a pending order to cancel: bank transfer order as the shopper
    await cart.add(productId: 128, quantity: 1);
    e.nav.open('checkout');
    await e.wait(5000);
    await e.shot('com-41-checkout-signed-in');
    for (var i = 0; i < 2; i++) {
      await e.tapText('Continue');
      await e.wait(3000);
    }
    await e.tapText('Bank transfer');
    await e.tapText('Place order');
    await e.wait(8000);
    await e.shot('com-42-order-success-member');

    e.nav.open('orders');
    await e.wait(4500);
    await e.shot('com-43-orders');
    final firstOrder = find.textContaining('Order #');
    if (await e.tap(firstOrder, what: 'first order')) {
      await e.wait(3500);
      await e.shot('com-44-order-detail');
      await e.scrollToEnd();
      await e.shot('com-45-order-detail-bottom');
      if (await e.tapText('Cancel order', seconds: 2)) {
        await e.wait(1000);
        await e.shot('com-46-cancel-confirm');
        await e.tapText('Cancel order', last: true);
        await e.wait(3500);
        await e.shot('com-47-cancelled');
      }
      if (await e.tapText('Buy again', seconds: 2)) {
        await e.wait(3500);
        await e.shot('com-48-reordered');
      }
    }

    // review as the shopper
    e.nav.openProduct(108);
    await e.wait(4000);
    await e.scrollToEnd();
    if (await e.tapText('Write a review')) {
      await e.wait(1500);
      await e.shot('com-49-write-review-shopper');
      await tester.tapAt(const Offset(20, 100));
      await e.wait(800);
    }

    // settings: language → Arabic and back, then sign out
    e.nav.open('account');
    await e.wait(3000);
    await e.scrollToEnd();
    if (await e.tapText('Language')) {
      await e.wait(1200);
      await e.shot('com-50-language-picker');
      await e.tapText('العربية');
      await e.wait(3000);
      await e.shot('com-51-account-arabic');
      e.c.read(languageProvider.notifier).state = 'en';
      await e.wait(2500);
    }
    await e.scrollToEnd();
    if (await e.tapText('Sign out')) {
      await e.wait(1500);
      await e.shot('com-52-sign-out');
      final confirm = find.text('Sign out');
      if (confirm.evaluate().length > 1) await e.tap(confirm.last, what: 'confirm sign out');
      await e.wait(3000);
      await e.shot('com-53-signed-out');
    }
    debugPrint('E2E-LOGGED-IN-END:${e.c.read(authProvider).isLoggedIn}');
    e.report();
    ErrorWidget.builder = errorBuilder;
  });
}
