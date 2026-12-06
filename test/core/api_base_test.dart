// The REST base of the Odoo edition (docs/ODOO_CONTRACT.md §2): `<SITE_URL>/appcanvas/v1/...`, default site http://localhost:8071.
// Literal values on purpose: the other tests build their expectations from AppConfig and would not notice a changed default.
// (A run with `--dart-define=SITE_URL=…` / `REST_BASE=…` changes the defaults, so these tests belong to the plain `flutter test`.)
import 'package:appcanvas_app/app/config.dart';
import 'package:appcanvas_app/core/deep_link.dart';
import 'package:appcanvas_app/core/preview_policy.dart';
import 'package:appcanvas_app/core/providers.dart' show PreviewSession;
import 'package:flutter_test/flutter_test.dart';

import 'api_client_test.dart' show build;

void main() {
  test('defaults: Odoo dev site, REST base /appcanvas/v1, scheme appcanvas', () {
    expect(AppConfig.siteUrl, 'http://localhost:8071');
    expect(AppConfig.restBase, '/appcanvas/v1');
    expect(AppConfig.apiBase, 'http://localhost:8071/appcanvas/v1');
    expect(AppConfig.scheme, 'appcanvas');
    expect(AppConfig.apiBase, isNot(contains('wp-json')));
  });

  test('requests go to <SITE_URL>/appcanvas/v1/<path>', () async {
    final t = build();
    await t.api.get('/bootstrap');
    await t.api.get('/products', query: {'page': 2});
    await t.api.post('/cart/items', body: {'productId': 1});
    expect([for (final r in t.adapter.requests) r.uri.toString().split('?').first], [
      'http://localhost:8071/appcanvas/v1/bootstrap',
      'http://localhost:8071/appcanvas/v1/products',
      'http://localhost:8071/appcanvas/v1/cart/items',
    ]);
  });

  test('preview link: the shape is unchanged; the app derives the REST base of a foreign site from its `site`', () async {
    final link = DeepLink.parse('appcanvas://preview?site=https%3A%2F%2Fshop.example.com&api=https%3A%2F%2Fshop.example.com%2Fappcanvas%2Fv1&token=abc');
    expect(link!.kind, DeepLinkKind.preview);
    expect(link.params['site'], 'https://shop.example.com');
    expect(link.params['api'], 'https://shop.example.com/appcanvas/v1');
    expect(link.params['token'], 'abc');
    expect(previewSiteAllowed('http://localhost:8071', isRelease: true), isTrue);
    expect(isOwnSite('http://localhost:8071/'), isTrue);
    expect(isOwnSite('https://shop.example.com'), isFalse);
    // a preview of another site (a debug build may open an https one) reads its design endpoints at `<site>/appcanvas/v1`
    final t = build(preview: () => const PreviewSession(site: 'https://shop.example.com/', token: 'pv'));
    await t.api.get('/bootstrap');
    await t.api.get('/screens/home');
    expect([for (final r in t.adapter.requests) r.uri.toString()], ['https://shop.example.com/appcanvas/v1/bootstrap', 'https://shop.example.com/appcanvas/v1/screens/home']);
  });
}
