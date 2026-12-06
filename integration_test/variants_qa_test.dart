// Visual QA of the same screens in Arabic (RTL), dark mode, text scale 1.5 and tablet width, on a simulator:
//   tool/e2e/capture.sh <udid> build/polish_shots/variants integration_test/variants_qa_test.dart
// Dark mode switches the PHONE appearance (capture.sh handles E2E-APPEARANCE) because the starter release follows the
// system setting; the test always switches back to light. Tablet = an 820×1180 logical surface scaled into the phone.
import 'package:appcanvas_app/core/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'support/e2e.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('variants visual QA', (tester) async {
    final e = E2E(tester);
    final errorBuilder = ErrorWidget.builder;
    await e.boot();
    final cart = e.c.read(cartProvider.notifier);
    try {
      await cart.clear();
    } catch (_) {}
    await cart.add(productId: 108, quantity: 1);
    await cart.add(productId: 68, variationId: 73, quantity: 1, attributes: const {'a1': 'v25', 'a2': 'v28'});

    Future<void> tour(String p) async {
      e.nav.open('home');
      await e.wait(3500);
      await e.shot('$p-home');
      e.nav.openProduct(68);
      await e.wait(4000);
      await e.shot('$p-product');
      await e.scroll(700);
      await e.shot('$p-product-scrolled');
      e.nav.openCart();
      await e.wait(3500);
      await e.shot('$p-cart');
      e.nav.open('checkout');
      await e.wait(5000);
      await e.shot('$p-checkout');
      final cont = find.text(e.c.read(languageProvider) == 'ar' ? 'متابعة' : 'Continue');
      if (cont.evaluate().isNotEmpty) {
        await e.tap(cont.first, what: 'continue');
        await e.wait(1200);
        await e.shot('$p-checkout-errors');
      }
      e.nav.open('account');
      await e.wait(3000);
      await e.shot('$p-account');
    }

    // Arabic / RTL
    e.c.read(languageProvider.notifier).state = 'ar';
    await e.wait(2500);
    await tour('var-ar');
    e.nav.open('categories');
    await e.wait(3000);
    await e.shot('var-ar-categories');
    e.nav.openSearch('a');
    await e.wait(4000);
    await e.shot('var-ar-search');
    e.c.read(languageProvider.notifier).state = 'en';
    await e.wait(2500);

    // dark
    await e.appearance('dark');
    await tour('var-dark');
    e.nav.openSearch('a');
    await e.wait(4000);
    await e.shot('var-dark-search');
    await e.appearance('light');

    // text scale 1.5
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    await e.wait(1500);
    await tour('var-scale');
    tester.platformDispatcher.clearTextScaleFactorTestValue();
    await e.wait(1000);

    // tablet width
    await binding.setSurfaceSize(const Size(820, 1180));
    await e.wait(2000);
    e.nav.open('home');
    await e.wait(4000);
    await e.shot('var-tablet-home');
    e.nav.openProduct(68);
    await e.wait(4000);
    await e.shot('var-tablet-product');
    e.nav.openCategory(16);
    await e.wait(4000);
    await e.shot('var-tablet-category');
    e.nav.openCart();
    await e.wait(3500);
    await e.shot('var-tablet-cart');
    await binding.setSurfaceSize(null);
    await e.wait(1000);

    e.report();
    ErrorWidget.builder = errorBuilder;
  });
}
