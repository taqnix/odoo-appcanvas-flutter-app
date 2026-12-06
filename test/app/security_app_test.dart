// App-level security fixes: L3 (https-only release startup), L2 (sign-out cleaners wired by engineOverrides) and the
// H1 preview confirmation dialog defaults.
import 'package:appcanvas_app/app/app.dart';
import 'package:appcanvas_app/app/security_ui.dart';
import 'package:appcanvas_app/core/models/order.dart';
import 'package:appcanvas_app/core/providers.dart';
import 'package:appcanvas_app/core/repositories.dart';
import 'package:appcanvas_app/engine/data/data_layer.dart';
import 'package:appcanvas_app/engine/screen/screen_host.dart';
import 'package:appcanvas_app/features/catalog/state/browser_query.dart';
import 'package:appcanvas_app/features/commerce/commerce_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('L3 https-only release builds', () {
    test('release + http SITE_URL is blocked unless ALLOW_INSECURE_HTTP', () {
      expect(insecureSiteBlocked(isRelease: true, siteUrl: 'http://shop.example.com', allowInsecure: false), isTrue);
      expect(insecureSiteBlocked(isRelease: true, siteUrl: 'not a url', allowInsecure: false), isTrue);
      expect(insecureSiteBlocked(isRelease: true, siteUrl: 'https://shop.example.com', allowInsecure: false), isFalse);
      expect(insecureSiteBlocked(isRelease: true, siteUrl: 'http://shop.example.com', allowInsecure: true), isFalse);
      expect(insecureSiteBlocked(isRelease: false, siteUrl: 'http://localhost:8071', allowInsecure: false), isFalse);
    });

    testWidgets('the error screen renders (no crash)', (t) async {
      await t.pumpWidget(const InsecureConfigApp());
      expect(find.text('Insecure configuration'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  });

  test('L2 engineOverrides wires sign-out cleaners: recent searches, data cache, last placed order', () async {
    SharedPreferences.setMockInitialValues({RecentSearches.prefsKey: ['shoes', 'bags']});
    final c = ProviderContainer(overrides: engineOverrides(const BootValues()));
    addTearDown(c.dispose);
    c.read(lastPlacedOrderProvider.notifier).state = Order.fromJson(const {'id': 77});
    final cache = c.read(dataCacheProvider)..['k'] = CachedResult(const DataResult(items: []), DateTime(2026));
    expect(await c.read(recentSearchesProvider).load(), isNotEmpty);
    for (final clean in c.read(signOutCleanersProvider)) {
      await clean();
    }
    expect(await c.read(recentSearchesProvider).load(), isEmpty);
    expect(cache.length, 0);
    expect(c.read(lastPlacedOrderProvider), isNull);
  });

  testWidgets('H1 preview dialog names the host and defaults to Cancel', (t) async {
    late BuildContext ctx;
    await t.pumpWidget(MaterialApp(home: Builder(builder: (c) {
      ctx = c;
      return const SizedBox();
    })));
    final result = confirmPreview(ctx, 'https://designer.example.com:8443/shop');
    await t.pumpAndSettle();
    expect(find.textContaining('designer.example.com:8443'), findsOneWidget);
    expect(t.widget<FilledButton>(find.byKey(const ValueKey('preview-cancel'))).autofocus, isTrue);
    // dismissing (back / barrier) is a "no"
    await t.tapAt(const Offset(5, 5));
    await t.pumpAndSettle();
    expect(await result, isFalse);
  });
}
