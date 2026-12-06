// End-to-end walk through the real app against the Odoo dev site, on a simulator:
//
//   flutter test integration_test/sim_e2e_test.dart -d <simulator id>
//
// Each `shot(name)` prints `E2E-SHOT:<name>` and holds the frame for a moment so tool/e2e/capture.sh can grab a
// simulator screenshot. Needs the Odoo dev site running (docs/FLUTTER_BUILD.md backend).
import 'package:appcanvas_app/app/navigation.dart';
import 'package:appcanvas_app/core/providers.dart';
import 'package:appcanvas_app/main.dart' as app;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('storefront walk', (tester) async {
    Future<void> wait(int ms) async {
      final end = DateTime.now().add(Duration(milliseconds: ms));
      while (DateTime.now().isBefore(end)) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> shot(String name) async {
      await wait(1500);
      debugPrint('E2E-SHOT:$name');
      await wait(2500);
    }

    Future<void> until(Finder f, {int seconds = 20}) async {
      for (var i = 0; i < seconds * 10; i++) {
        if (f.evaluate().isNotEmpty) return;
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> enter(String label, String value) async {
      final f = find.ancestor(of: find.textContaining(label), matching: find.byType(TextField));
      await until(f);
      if (f.evaluate().isEmpty) {
        debugPrint('E2E-MISSING-FIELD:$label');
        return;
      }
      await Scrollable.ensureVisible(tester.element(f.first), alignment: 0.5);
      await tester.enterText(f.first, value);
      await wait(300);
    }

    Future<void> tapText(String text) async {
      var f = find.text(text);
      await until(f, seconds: 8);
      if (f.evaluate().isEmpty) f = find.textContaining(text);
      if (f.evaluate().isEmpty) {
        debugPrint('E2E-MISSING:$text');
        return;
      }
      await Scrollable.ensureVisible(tester.element(f.first), alignment: 0.5);
      await wait(300);
      await tester.tap(f.first, warnIfMissed: false);
      await wait(800);
    }

    final errorBuilder = ErrorWidget.builder;
    app.main();
    await until(find.text('Home'), seconds: 40);
    ProviderContainer c() => ProviderScope.containerOf(tester.element(find.byType(MaterialApp).first));
    EngineNavigator nav() => c().read(engineNavigatorProvider);
    await shot('01-home');

    // variable product: pick options, add to cart
    nav().openProduct(68);
    await until(find.text('Cloud Runner Sneakers'));
    await shot('02-product');
    await tapText('M');
    await tapText('Black');
    await shot('03-options');
    await tapText('Add to cart');
    await wait(3000);
    await shot('04-added');
    debugPrint('E2E-CART:${c().read(cartCountProvider)}');

    nav().openCart();
    await wait(3000);
    await shot('05-cart');

    // guest checkout with cash on delivery
    nav().open('checkout');
    await wait(5000);
    await shot('06-checkout');
    final stamp = DateTime.now().millisecondsSinceEpoch;
    await enter('First name', 'Engine');
    await enter('Last name', 'Tester');
    await enter('Street address', '1 Test Street');
    await enter('Town / City', 'San Jose');
    await enter('ZIP Code', '95112');
    await enter('Phone', '5550100');
    await enter('Email', 'engine.e2e.$stamp@example.com');
    FocusManager.instance.primaryFocus?.unfocus();
    await shot('07-address');
    await tapText('Continue');
    await wait(3000);
    await shot('08-delivery');
    await tapText('Continue');
    await wait(3000);
    await tapText('Cash on delivery');
    await shot('09-payment');
    await tapText('Place order');
    await wait(8000);
    await shot('10-order-success');

    // sign in as the test shopper, then orders
    nav().open('account');
    await wait(3000);
    await shot('11-account');
    nav().open('login');
    await wait(3000);
    await enter('Email or username', 'shopper@example.com');
    await enter('Password', 'Shopper#123');
    FocusManager.instance.primaryFocus?.unfocus();
    await wait(500);
    final signIn = find.widgetWithText(FilledButton, 'Sign in');
    await tester.tap(signIn.evaluate().isNotEmpty ? signIn.last : find.text('Sign in').last, warnIfMissed: false);
    await wait(6000);
    debugPrint('E2E-LOGGED-IN:${c().read(authProvider).isLoggedIn}');
    await shot('12-after-login');
    nav().open('orders');
    await wait(5000);
    await shot('13-orders');

    // search with a filter, wishlist
    nav().openSearch('shirt');
    await wait(5000);
    await shot('14-search');
    await tapText('Filter');
    await wait(1500);
    await shot('15-filters');
    await tester.tapAt(const Offset(20, 80));
    await wait(1000);
    nav().open('wishlist');
    await wait(4000);
    await shot('16-wishlist');

    // Arabic / RTL, then dark mode
    c().read(languageProvider.notifier).state = 'ar';
    nav().open('home');
    await wait(5000);
    await shot('17-home-ar');
    nav().openProduct(48);
    await wait(4000);
    await shot('18-product-ar');
    c().read(languageProvider.notifier).state = 'en';
    c().read(themeModeProvider.notifier).state = 'dark';
    nav().open('home');
    await wait(4000);
    await shot('19-home-dark');
    c().read(themeModeProvider.notifier).state = 'system';
    ErrorWidget.builder = errorBuilder;
  });
}
