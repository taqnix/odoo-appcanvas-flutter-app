// Visual QA of the Fluent icon set on a simulator. The Odoo dev site's release has no `theme.iconSet`; this walk rewrites
// the `/bootstrap` response in the HTTP adapter (nothing is changed on the site) so the app runs with the given set:
//   tool/e2e/capture.sh <udid> build/icon_shots/fluent integration_test/icons_fluent_test.dart                       # fluent
//   tool/e2e/capture.sh <udid> build/icon_shots/material integration_test/icons_fluent_test.dart --dart-define=ICON_SET=material
// Shots are named ico-NN-<state>. Needs the Odoo dev site (docs/FLUTTER_BUILD.md). Places no orders.
import 'dart:convert';
import 'dart:typed_data';

import 'package:appcanvas_app/app/app.dart';
import 'package:appcanvas_app/core/providers.dart';
import 'package:appcanvas_app/engine/release/release_disk.dart';
import 'package:appcanvas_app/engine/release/release_store.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'support/e2e.dart';

const _iconSet = String.fromEnvironment('ICON_SET', defaultValue: 'fluent');

/// Real HTTP, but `theme.iconSet` of the bootstrap document is forced to [_iconSet].
class _IconSetAdapter implements HttpClientAdapter {
  final HttpClientAdapter _inner = IOHttpClientAdapter();

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    final boot = options.uri.path.endsWith('/bootstrap');
    if (boot) options.headers.remove('If-None-Match');
    final res = await _inner.fetch(options, requestStream, cancelFuture);
    if (!boot || res.statusCode != 200) return res;
    final bytes = <int>[];
    await for (final c in res.stream) {
      bytes.addAll(c);
    }
    final json = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    (json['theme'] as Map<String, dynamic>)['iconSet'] = _iconSet;
    final headers = {...res.headers}..remove('content-length')..remove('content-encoding');
    return ResponseBody.fromString(jsonEncode(json), 200, headers: headers);
  }

  @override
  void close({bool force = false}) => _inner.close(force: force);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('icon set visual QA ($_iconSet)', (tester) async {
    final e = E2E(tester);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        ...engineOverrides(const BootValues()),
        apiAdapterProvider.overrideWithValue(_IconSetAdapter()),
        releaseDiskProvider.overrideWithValue(MemoryReleaseDisk()), // never reuse a release cached by an earlier walk
      ],
      child: const AppCanvasApp(),
    ));
    await e.until(find.text('Home'), seconds: 40);
    await e.wait(2500);
    await e.shot('ico-01-home');
    await e.scroll(700);
    await e.shot('ico-02-home-mid');
    await e.scrollToTop();

    e.nav.open('categories');
    await e.wait(3000);
    await e.shot('ico-03-categories');

    e.nav.openProduct(68);
    await e.until(find.text('Cloud Runner Sneakers'));
    await e.wait(2500);
    await e.shot('ico-04-product');
    await e.tapText('M');
    await e.tapText('Black');
    await e.scroll(380);
    await e.shot('ico-05-product-options');
    await e.scrollToEnd();
    await e.shot('ico-06-product-bottom');

    e.nav.open('search');
    await e.wait(2500);
    await e.shot('ico-07-search');
    await e.tapText('Filter');
    await e.wait(1500);
    await e.shot('ico-08-filters');
    await tester.tapAt(const Offset(20, 120)); // scrim: closes the sheet
    await e.wait(800);
    await e.tapText('Sort');
    await e.wait(1200);
    await e.shot('ico-08b-sort');
    await tester.tapAt(const Offset(20, 120));
    await e.wait(800);

    final cart = e.c.read(cartProvider.notifier);
    try {
      await cart.clear();
    } catch (_) {}
    e.nav.openCart();
    await e.wait(3000);
    await e.shot('ico-09-cart-empty');
    await cart.add(productId: 108, quantity: 1);
    await cart.add(productId: 128, quantity: 2);
    e.nav.openCart();
    await e.wait(3500);
    await e.shot('ico-10-cart-items');
    await e.scrollToEnd();
    await e.shot('ico-11-cart-bottom');
    await e.scrollToTop();

    e.nav.open('checkout');
    await e.wait(5000);
    await e.shot('ico-12-checkout');

    e.nav.open('account');
    await e.wait(3000);
    await e.shot('ico-13-account-guest');
    await e.login('shopper@example.com', 'Shopper#123');
    e.nav.open('account');
    await e.wait(3000);
    await e.shot('ico-14-account-menu');
    await e.scrollToEnd();
    await e.shot('ico-15-account-settings');
    e.nav.open('addresses');
    await e.wait(3500);
    await e.shot('ico-16-addresses');
    e.nav.open('orders');
    await e.wait(3500);
    await e.shot('ico-17-orders');
    // right-to-left: back arrows and chevrons must point the other way (Fluent glyphs are swapped, Material ones mirror themselves)
    e.c.read(languageProvider.notifier).state = 'ar';
    await e.wait(2500);
    e.nav.open('home');
    await e.wait(3000);
    await e.shot('ico-18-rtl-home');
    e.nav.openProduct(68);
    await e.until(find.byType(Scrollable), seconds: 10);
    await e.wait(3000);
    await e.shot('ico-19-rtl-product');
    e.nav.open('account');
    await e.wait(3000);
    await e.shot('ico-20-rtl-account');
    e.report();
  });
}
