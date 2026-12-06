// Support for template_apps_smoke_test.dart: realistic fake store data, the provider overrides of a signed-in / guest shopper, the font
// (Roboto from the Flutter SDK instead of the Ahem test font), and `renderScreenCase` which renders ONE screen of ONE app template the
// way the app does — the real MaterialApp theme / locale / RTL set-up of app.dart, the real go_router (tab shell for tab screens, a
// screen pushed over the tabs for the others), the real ScreenHost — then scrolls it end to end and reports everything that went wrong.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:appcanvas_app/app/app.dart' show EngineOverlays;
import 'package:appcanvas_app/app/navigation.dart';
import 'package:appcanvas_app/core/json.dart';
import 'package:appcanvas_app/core/models/account.dart';
import 'package:appcanvas_app/core/models/cart.dart';
import 'package:appcanvas_app/core/models/catalog.dart';
import 'package:appcanvas_app/core/models/common.dart';
import 'package:appcanvas_app/core/models/order.dart';
import 'package:appcanvas_app/core/models/summary.dart';
import 'package:appcanvas_app/core/providers.dart';
import 'package:appcanvas_app/core/repositories.dart';
import 'package:appcanvas_app/engine/contracts.dart';
import 'package:appcanvas_app/engine/icons.dart' show fluentOfMaterial, kFluentPrefix, kIconSetFluent, normalizeIconSet;
import 'package:appcanvas_app/engine/icons.fluent.g.dart' show kFluentIconMap;
import 'package:appcanvas_app/engine/icons.g.dart' show kIconMap;
import 'package:appcanvas_app/engine/registry.g.dart' show kActionTypes, kComponentProps;
import 'package:appcanvas_app/engine/expr/l10n.dart' show isL10nMap, resolveL10n;
import 'package:appcanvas_app/engine/release/release.dart';
import 'package:appcanvas_app/engine/release/release_disk.dart';
import 'package:appcanvas_app/engine/release/release_store.dart';
import 'package:appcanvas_app/engine/render/diagnostics.dart';
import 'package:appcanvas_app/engine/render/layout_parent.dart';
import 'package:appcanvas_app/engine/render/node_view.dart';
import 'package:appcanvas_app/engine/screen/screen_host.dart';
import 'package:appcanvas_app/engine/theme/theme_data.dart';
import 'package:appcanvas_app/engine/theme/tokens.dart';
import 'package:appcanvas_app/features/commerce/commerce_providers.dart' show lastPlacedOrderProvider;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../app/navigation_test.dart' show FakeRecent;
import '../commerce/support/fakes.dart' show FakeAuthController, FakeCartController, FakeCheckoutRepository, FakeOrdersRepository, FakeWishlistController;
import '../commerce/support/harness.dart' show checkoutInfoFixture, orderFixture;
import 'template_apps_compile.dart';

JsonMap _fixture(String name) => asMap(jsonDecode(File('test/fixtures/$name').readAsStringSync()));

// ---------------------------------------------------------------------------------------------------------------------
// fonts: the flutter_test default is the Ahem font (every glyph is 1 em wide: text is ~2.1x wider than in a real font, which
// makes every row overflow). Roboto from the Flutter SDK is a close proxy for the Latin fonts the templates use.
// ---------------------------------------------------------------------------------------------------------------------
bool realFontLoaded = false;

Future<void> loadTestFonts() async {
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root == null) return;
  final dir = Directory('$root/bin/cache/artifacts/material_fonts');
  if (!dir.existsSync()) return;
  final loader = FontLoader('Roboto');
  var any = false;
  for (final name in const ['Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf', 'Roboto-Light.ttf', 'Roboto-Black.ttf', 'Roboto-Thin.ttf', 'Roboto-Italic.ttf']) {
    final f = File('${dir.path}/$name');
    if (f.existsSync()) {
      loader.addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
      any = true;
    }
  }
  if (!any) return;
  await loader.load();
  realFontLoaded = true;
}

/// Replaces google_fonts (no network in tests): every family of the theme is drawn with Roboto when it could be loaded.
TextStyle testFont(String family, TextStyle base) => base.copyWith(fontFamily: realFontLoaded ? 'Roboto' : family);

// ---------------------------------------------------------------------------------------------------------------------
// apps
// ---------------------------------------------------------------------------------------------------------------------
class ScreenInfo {
  ScreenInfo(this.slug, this.kind, this.scroll, this.params, this.isTab);
  final String slug;
  final String kind;
  final String scroll;
  final List<JsonMap> params;
  final bool isTab;
  @override
  String toString() => slug;
}

/// A blank screen to push the screen under test on (the tabs sit below it in the app; here a blank page keeps the back button).
const String kBaseSlug = '__base';

JsonMap _withBase(JsonMap release) {
  const blank = {
    'id': 'scr_base',
    'slug': kBaseSlug,
    'kind': 'custom',
    'title': '',
    'params': <Object?>[],
    'appBar': {'mode': 'hidden'},
    'scroll': 'vertical',
    'pullToRefresh': false,
    'regions': {
      'body': {'id': 'base_body', 'type': 'region', 'children': <Object?>[]},
      'bottom': null,
      'floating': null,
    },
    'engine': 1,
    'etag': 'base',
  };
  return {
    ...release,
    'screens': {...asMap(release['screens']), kBaseSlug: {'etag': 'base', 'kind': 'custom'}},
    'inline': {...asMap(release['inline']), kBaseSlug: blank},
  };
}

class TemplateApp {
  TemplateApp(this.id, this.template, this.release, this.defaultLang, this.langs) : rel = Release.fromJson(_withBase(release)) {
    final cfg = NavConfig.of(rel);
    for (final e in asMap(release['inline']).entries) {
      final s = asMap(e.value);
      screens.add(ScreenInfo(e.key, str(s['kind']), str(s['scroll'], 'vertical'), asMapList(s['params']), cfg.tabSlugs.contains(e.key)));
    }
  }
  final String id;
  final JsonMap template;
  /// the `/bootstrap` payload (every screen inline)
  final JsonMap release;
  final Release rel;
  final String defaultLang;
  final List<String> langs;
  final List<ScreenInfo> screens = [];
  bool get isNew => kNewApps.contains(id);
  NavConfig get nav => NavConfig.of(rel);
}

/// All app templates of the addon, compiled like the server does.
List<TemplateApp> loadTemplateApps() {
  final registry = readJsonFile(kRegistryFile);
  final compiler = AppCompiler(registry: registry);
  final out = <TemplateApp>[];
  for (final f in templateFiles()) {
    final tpl = readJsonFile(f.path);
    final id = str(tpl['id'], f.uri.pathSegments.last.replaceAll('.json', ''));
    final boot = compiler.bootstrap(tpl);
    final langs = asMap(boot['languages']);
    out.add(TemplateApp(id, tpl, boot, str(langs['default'], 'en'), [for (final l in asMapList(langs['supported'])) str(l['code'])]));
  }
  return out;
}

// ---------------------------------------------------------------------------------------------------------------------
// fake store data
// ---------------------------------------------------------------------------------------------------------------------
JsonMap _image(int id, String name, {int w = 900, int h = 900}) {
  final url = 'https://shop.example.test/web/image/$name.jpg';
  return {'id': id, 'url': url, 'w': w, 'h': h, 'alt': name, 'sizes': {'thumb': url, 'medium': url, 'large': url}};
}

String _fmt(int cents) {
  final s = (cents / 100).toStringAsFixed(2);
  final parts = s.split('.');
  final whole = parts[0].replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (m) => ',');
  return '\$$whole.${parts[1]}';
}

JsonMap _price(int current, {int? regular, int? maxRange}) {
  final sale = regular != null && regular > current;
  return {
    'current': current,
    'regular': sale ? regular : current,
    'sale': sale ? current : null,
    'onSale': sale,
    'discountPercent': sale ? (((regular - current) / regular) * 100).round() : 0,
    'range': maxRange == null ? null : {'min': current, 'max': maxRange},
    'formatted': {
      'current': _fmt(current),
      'regular': _fmt(sale ? regular : current),
      'sale': sale ? _fmt(current) : null,
      'range': maxRange == null ? null : '${_fmt(current)} – ${_fmt(maxRange)}',
    },
  };
}

JsonMap _product(int id, String name, JsonMap price, {String type = 'simple', double rating = 0, int ratings = 0, List<JsonMap> badges = const [], String stock = 'instock', bool lowStock = false, bool image = true, int w = 900, int h = 900, String? brand, String category = 'Gifts', String short = 'A customer favourite, made with care.'}) {
  final slug = name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-');
  final img = image ? _image(id * 10, slug, w: w, h: h) : null;
  return {
    'id': id,
    'type': type,
    'name': name,
    'slug': slug,
    'permalink': 'https://shop.example.test/product/$slug/',
    'sku': 'SKU-$id',
    'price': price,
    'image': img,
    'images': image ? [img, _image(id * 10 + 1, '$slug-2', w: w, h: h), _image(id * 10 + 2, '$slug-3', w: w, h: h)] : const [],
    'rating': {'average': rating, 'count': ratings},
    'badges': badges,
    'stock': {'status': stock, 'quantity': stock == 'outofstock' ? 0 : (lowStock ? 2 : 50), 'lowStock': lowStock},
    'categories': [
      {'id': 17, 'name': category, 'slug': category.toLowerCase()},
    ],
    'shortDescription': short,
    'purchasable': stock != 'outofstock',
    'requiresOptions': type == 'variable',
    'brand': brand,
    'isFavorite': null,
  };
}

/// A varied catalog: sale prices, ranges, long / Arabic / short names, no image, out of stock, badges, brand, ratings.
List<JsonMap> demoProducts() => [
      _product(101, 'Signature gift box', _price(4500), rating: 4.5, ratings: 128, badges: const [
        {'type': 'new', 'label': 'New'},
      ], brand: 'Maison'),
      _product(102, 'Scented candle', _price(1900, regular: 2500), rating: 4, ratings: 12, badges: const [
        {'type': 'sale', 'label': '-24%'},
        {'type': 'new', 'label': 'New'},
      ], w: 800, h: 1000),
      _product(103, 'Classic Oxford shirt', _price(4500, maxRange: 6500), type: 'variable', rating: 5, ratings: 3, badges: const [
        {'type': 'featured', 'label': 'Featured'},
      ], w: 1000, h: 700),
      _product(104, 'Throw blanket', _price(8900), stock: 'outofstock', badges: const [
        {'type': 'soldout', 'label': 'Sold out'},
      ]),
      _product(105, 'Premium hand-stitched full-grain Italian leather weekend travel bag with brass hardware, limited edition', _price(129900, regular: 159900), rating: 4.8, ratings: 1204, lowStock: true, badges: const [
        {'type': 'sale', 'label': '-19%'},
        {'type': 'low', 'label': 'Only 2 left'},
      ]),
      _product(106, 'حقيبة جلدية فاخرة مصنوعة يدوياً', _price(25000), rating: 4.2, ratings: 31, category: 'حقائب'),
      _product(107, 'Tea', _price(500), image: false),
      _product(108, 'Ceramic mug set of four with gift wrapping', _price(3200, regular: 3200), rating: 3.5, ratings: 7, brand: 'Atelier'),
      _product(109, 'Olive oil 500 ml', _price(1800), rating: 4.9, ratings: 540, badges: const [
        {'type': 'featured', 'label': 'Featured'},
      ]),
      _product(110, 'Walnut & date bar', _price(350, regular: 500), badges: const [
        {'type': 'sale', 'label': '-30%'},
      ], w: 700, h: 900),
      _product(111, 'Rose water', _price(1200), rating: 4.4, ratings: 66),
      _product(112, 'Gift card', _price(2500, maxRange: 20000), type: 'variable'),
    ];

JsonMap _category(int id, String name, {int parent = 0, int count = 8, bool image = true, List<JsonMap>? children}) => {
      'id': id,
      'name': name,
      'slug': name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-'),
      'taxonomy': 'product_cat',
      'parent': parent,
      'count': count,
      'image': image ? _image(id * 3, 'cat-$id', w: 600, h: 600) : null,
      'description': '',
      'children': ?children,
    };

List<JsonMap> demoCategories() => [
      _category(10, 'New arrivals', children: [_category(11, 'Gift boxes', parent: 10), _category(12, 'Seasonal', parent: 10, image: false), _category(13, 'Under \$50', parent: 10)]),
      _category(20, 'Women', count: 24, children: [_category(21, 'Dresses', parent: 20), _category(22, 'Abayas & scarves', parent: 20, image: false), _category(23, 'Accessories', parent: 20), _category(24, 'Shoes', parent: 20)]),
      _category(30, 'A rather long category name that wraps', count: 3, children: [_category(31, 'Tea', parent: 30, image: false), _category(32, 'Coffee', parent: 30)]),
      _category(40, 'العطور والبخور', count: 15, image: false, children: [_category(41, 'عود', parent: 40), _category(42, 'مسك', parent: 40, image: false)]),
      _category(50, 'Home', count: 9, children: const []),
      _category(60, 'Sale', count: 31, children: [_category(61, 'Last chance', parent: 60)]),
    ];

JsonMap demoProductDetail() {
  final d = {..._fixture('product_detail.json')};
  d['name'] = 'Classic Oxford shirt in soft washed cotton';
  d['rating'] = {'average': 4.5, 'count': 128};
  d['reviews'] = {
    'average': 4.5,
    'count': 128,
    'distribution': {'1': 2, '2': 4, '3': 10, '4': 32, '5': 80},
    'canReview': true,
  };
  d['price'] = _price(4500, regular: 5500);
  d['badges'] = [
    {'type': 'sale', 'label': '-18%'},
    {'type': 'new', 'label': 'New'},
  ];
  d['brand'] = 'Maison';
  d['shortDescription'] = 'Soft washed cotton, mother-of-pearl buttons, a relaxed fit.';
  d['shortDescriptionHtml'] = '<p>Soft washed cotton, <strong>mother-of-pearl</strong> buttons, a relaxed fit.</p>';
  d['description'] = '<p>Made with care from quality materials and designed to last.</p><ul><li>Premium quality</li><li>Easy care</li><li>Free returns within 30 days</li></ul><p>Wash cold, hang to dry.</p>';
  d['meta'] = {'weight': '0.4 kg', 'dimensions': '30 x 20 x 4 cm', 'sku': 'AC-004', 'tags': ['cotton', 'shirt']};
  d['upsells'] = [for (final p in demoProducts().take(3)) p];
  d['crossSells'] = [for (final p in demoProducts().skip(3).take(3)) p];
  d['related'] = [for (final p in demoProducts().skip(1).take(5)) p];
  return d;
}

Cart demoCart() {
  final base = _fixture('cart.json');
  JsonMap item(String key, int pid, String name, int qty, int unit, {int? regular, List<JsonMap> attrs = const [], String stock = 'instock', bool image = true}) {
    final p = _price(unit, regular: regular);
    return {
      'key': key,
      'productId': pid,
      'variationId': attrs.isEmpty ? 0 : pid + 1000,
      'name': name,
      'slug': name.toLowerCase().replaceAll(' ', '-'),
      'qty': qty,
      'minQty': 1,
      'maxQty': 50,
      'stepQty': 1,
      'image': image ? _image(pid * 10, 'cart-$pid', w: 900, h: 900) : null,
      'unitPrice': p,
      'lineTotal': {'current': unit * qty, 'formatted': _fmt(unit * qty)},
      'attributes': attrs,
      'stock': {'status': stock, 'quantity': 12},
      'soldIndividually': false,
      'backorder': false,
      'meta': const [],
    };
  }

  final items = [
    item('k1', 101, 'Signature gift box', 2, 4500, attrs: const [
      {'name': 'Size', 'value': 'Large'},
      {'name': 'Ribbon', 'value': 'Gold'},
    ]),
    item('k2', 105, 'Premium hand-stitched full-grain Italian leather weekend travel bag', 1, 129900, regular: 159900),
    item('k3', 107, 'Tea', 3, 500, image: false),
  ];
  final sub = items.fold<int>(0, (s, i) => s + (i['lineTotal'] as Map)['current'] as int);
  return Cart.fromJson({
    ...base,
    'items': items,
    'count': 6,
    // a free-shipping rule the cart has not reached yet (cart.freeShipping shows the progress)
    'freeShipping': {'threshold': 200000, 'remaining': 60080, 'qualified': false},
    'totals': {
      'subtotal': sub,
      'discount': 980,
      'shipping': 500,
      'tax': 0,
      'total': sub - 980 + 500,
      'fees': const [],
      'formatted': {'subtotal': _fmt(sub), 'discount': _fmt(980), 'shipping': _fmt(500), 'tax': _fmt(0), 'total': _fmt(sub - 980 + 500)},
    },
  });
}

User demoUser() => User.fromJson(asMap(_fixture('user.json')['user']));

List<Order> demoOrders() => [
      orderFixture(id: 77, status: 'processing', canCancel: true),
      orderFixture(id: 76, status: 'completed'),
      orderFixture(id: 75, status: 'pending', canPay: true, payUrl: 'https://shop.example.test/pay/75'),
      for (final o in asMapList(_fixture('orders.json')['items'])) Order.fromJson(o),
    ];

List<Address> demoAddresses() => [for (final a in asMapList(_fixture('addresses.json')['items'])) Address.fromJson(a)];

// ---------------------------------------------------------------------------------------------------------------------
// repositories
// ---------------------------------------------------------------------------------------------------------------------
class TemplateCatalog implements CatalogRepository {
  TemplateCatalog({this.empty = false});

  /// a store with nothing in it: every list is empty (empty states)
  final bool empty;
  final List<JsonMap> items = demoProducts();
  final List<JsonMap> categories = demoCategories();

  List<JsonMap> _productsFor(JsonMap query, int? perPage) {
    var list = items.toList();
    if (query['onSale'] == true) list = list.where((p) => asMap(p['price'])['onSale'] == true).toList();
    if (query['featured'] == true) list = list.where((p) => asMapList(p['badges']).any((b) => b['type'] == 'featured')).toList();
    final ids = query['ids'];
    if (ids is List && ids.isNotEmpty) list = [for (final p in items) if (ids.contains(p['id'])) p];
    if (list.isEmpty) list = items.take(3).toList();
    final n = (intOrNull(query['limit']) ?? perPage ?? 6).clamp(1, 48);
    return [for (var i = 0; i < n && i < list.length; i++) list[i]];
  }

  List<JsonMap> _terms(JsonMap query) {
    if (str(query['taxonomy'], 'product_cat') == 'product_brand') {
      return [
        for (var i = 0; i < 5; i++) {'id': 200 + i, 'name': ['Maison', 'Atelier', 'Nour', 'Le Petit', 'Casa'][i], 'slug': 'brand-$i', 'taxonomy': 'product_brand', 'parent': 0, 'count': 5 + i, 'image': i.isEven ? _image(900 + i, 'brand-$i', w: 400, h: 200) : null, 'description': ''},
      ];
    }
    final withChildren = query['withChildren'] == true;
    final childLimit = intOrNull(query['childLimit']);
    return [
      for (final c in categories)
        {
          ...c,
          if (!withChildren) 'children': null,
          if (withChildren && childLimit != null) 'children': asMapList(c['children']).take(childLimit).toList(),
        }..removeWhere((k, v) => v == null),
    ];
  }

  @override
  Future<Map<String, DataResult>> batch(List<DataRequest> requests, {JsonMap scope = const {}}) async {
    return {
      for (final r in requests)
        r.key: () {
          final kind = str(r.source['kind']);
          final query = asMap(r.source['query']);
          if (empty) return DataResult(kind: kind);
          switch (kind) {
            case 'terms':
              final t = _terms(query);
              return DataResult(items: t, total: t.length, totalPages: 1, kind: kind);
            case 'posts':
              final p = asMapList(_fixture('posts.json')['items']);
              return DataResult(items: p, total: p.length, totalPages: 1, kind: kind);
            case 'reviews':
              return DataResult(items: _reviews, total: _reviews.length, totalPages: 1, kind: kind);
            default:
              final p = _productsFor(query, r.perPage);
              return DataResult(items: p, total: p.length * 3, totalPages: 3, kind: kind);
          }
        }(),
    };
  }

  static final List<JsonMap> _reviews = [
    {'id': 1, 'productId': 48, 'author': 'Sara', 'rating': 5, 'content': 'Lovely quality, the gift box arrived beautifully wrapped and on time.', 'date': '2026-11-20T10:00:00Z', 'verified': true, 'photos': const []},
    {'id': 2, 'productId': 48, 'author': 'محمد', 'rating': 4, 'content': 'جودة ممتازة وتغليف رائع', 'date': '2026-11-18T10:00:00Z', 'verified': false, 'photos': const []},
    {'id': 3, 'productId': 48, 'author': 'Lee', 'rating': 3, 'content': 'OK.', 'date': '2026-11-01T10:00:00Z', 'verified': true, 'photos': const []},
  ];

  @override
  Future<PageResult<Product>> products(ProductQuery query) async => PageResult(items: empty ? const [] : [for (final p in items) Product.fromJson(p)], total: empty ? 0 : items.length * 2, totalPages: 2, page: 1, perPage: items.length);

  @override
  Future<ProductDetail> product(int id) async => ProductDetail.fromJson({...demoProductDetail(), 'id': id});

  @override
  Future<List<Variation>> variations(int productId) async => [for (final v in asMapList(_fixture('variations.json')['items'])) Variation.fromJson(v)];

  @override
  Future<PageResult<Term>> terms({String taxonomy = 'product_cat', int? parent, bool hideEmpty = true, int page = 1, int perPage = 50}) async =>
      PageResult(items: empty ? const [] : [for (final c in categories) Term.fromJson(c)], total: categories.length, totalPages: 1, page: 1, perPage: perPage);

  @override
  Future<Term> term(int id) async => Term.fromJson({...categories.first, 'id': id, 'name': 'New arrivals'});

  @override
  Future<SearchSuggestions> suggest(String query) async => const SearchSuggestions();

  @override
  Future<PageResult<Review>> reviews(int productId, {int page = 1, int perPage = 10}) async => PageResult(items: [for (final r in _reviews) Review.fromJson(r)], total: _reviews.length, totalPages: 1, page: 1, perPage: perPage);

  @override
  Future<ReviewSubmitResult> submitReview(int productId, {required int rating, required String content, List<String> photoPaths = const []}) => throw UnimplementedError();

  @override
  Future<PageContent> page(String slug) async => PageContent(slug: slug, title: 'About us', html: '<p>Our story.</p>');

  @override
  Future<PageResult<PostSummary>> posts({int page = 1, int perPage = 10, String? category, String? search}) async => const PageResult(items: [], total: 0);
}

class TemplateAccountRepository implements AccountRepository {
  @override
  Future<List<Address>> addresses() async => demoAddresses();
  @override
  Future<User> me() async => demoUser();
  @override
  Future<User> update({String? firstName, String? lastName, String? displayName, String? phone, String? email, String? newPassword, String? currentPassword}) async => demoUser();
  @override
  Future<List<Address>> saveAddress(Address address) async => demoAddresses();
  @override
  Future<List<Address>> deleteAddress(String id) async => demoAddresses();
  @override
  Future<PageResult<AppNotification>> notifications({int page = 1, int perPage = 20}) async =>
      PageResult(items: [for (final n in asMapList(_fixture('notifications.json')['items'])) AppNotification.fromJson(n)], total: 10, totalPages: 1, page: 1, perPage: perPage);
  @override
  Future<int> markNotificationsRead({List<int>? ids, bool all = false}) async => 0;
  @override
  Future<List<JsonMap>> downloads() async => const [];
  @override
  Future<AccountSummary> summary() async => AccountSummary.tryParse({
        'orders': {
          'total': 6,
          'byStatus': {'processing': 2, 'completed': 3, 'pending': 1},
        },
        'wishlist': 3,
        'addresses': 1,
        'notifications': {'unread': 2},
        'memberSince': '2024-03-01',
      })!;
}

/// Everything the engine reports as an `engine_*` event (unknown block, a builder that threw, a layout that failed).
class EngineIssueSink implements Analytics {
  final List<String> issues = [];
  @override
  void track(String name, {String? screen, String? node, JsonMap props = const {}, JsonMap? experiment}) {
    if (name != 'custom') return;
    final event = str(props['event']);
    if (!event.startsWith('engine_')) return;
    issues.add('$event ${str(props['detail'])}${props['error'] == null ? '' : ': ${str(props['error']).split('\n').first}'}');
  }
}

/// ReleaseController that starts with a ready release (what `start()` leaves behind after a /bootstrap); screens come from `inline`.
class PreloadedRelease extends ReleaseController {
  PreloadedRelease(this.rel);
  final Release rel;
  @override
  ReleaseState build() => super.build().copyWith(release: rel, booting: false);
  @override
  Future<void> start() async {}
}

// ---------------------------------------------------------------------------------------------------------------------
// one render
// ---------------------------------------------------------------------------------------------------------------------
class SmokeCase {
  const SmokeCase({required this.width, this.dark = false, this.lang = 'en', this.scale = 1, this.member = true});
  final double width;
  final bool dark;
  final String lang;
  final double scale;
  /// signed in, items in the cart and wishlist, a full store; false = guest, empty cart, empty store
  final bool member;
  static const double height = 800;
  String get label => '${width.round()}${dark ? ' dark' : ' light'} $lang${scale == 1 ? '' : ' x$scale'}${member ? '' : ' guest/empty'}';
}

/// Counters printed at the end of a run (SMOKE_STATS=1).
class SmokeStats {
  static int renders = 0;
  static int textChecks = 0;
  static String summary() => '$renders screen renders, $textChecks static texts checked for being drawn';
}

class Problem {
  Problem(this.kind, this.message);
  /// flutter | engine | sanity
  final String kind;
  final String message;
  @override
  String toString() => '$kind: $message';
}

/// The block (NodeView) an exception belongs to: the render object named in the error (overflowing flex, failed layout) or the element being
/// built, walked up to the nearest NodeViews. `type#id` of the innermost one plus its parent blocks.
String _blame(FlutterErrorDetails d, ScreenInfo screen, JsonMap screenJson) {
  Element? el;
  final ex = d.exception;
  if (ex is FlutterError) {
    for (final n in ex.diagnostics) {
      final v = n.value;
      if (v is RenderObject) {
        final creator = v.debugCreator;
        if (creator is DebugCreator) el = creator.element;
        if (el != null) break;
      } else if (v is Element) {
        el = v;
        break;
      }
    }
  }
  if (el == null) {
    for (final n in d.informationCollector?.call() ?? const <DiagnosticsNode>[]) {
      final v = n.value;
      if (v is Element) {
        el = v;
        break;
      }
      if (v is RenderObject && v.debugCreator is DebugCreator) {
        el = (v.debugCreator! as DebugCreator).element;
        break;
      }
    }
  }
  if (el == null) {
    // ownership chains in the message (`NodeView-[<'n_abc'>]`): ParentDataWidget and similar errors
    final m = RegExp(r"NodeView-\[<'([^']+)'>\]").firstMatch(d.toString());
    if (m == null) return '';
    final id = m.group(1)!;
    final path = nodePath(screenJson, id);
    final type = path == null ? '?' : (nodeById(screenJson, id)?['type'] ?? '?');
    return ' @ $type#$id${path == null ? '' : ' ($path)'}';
  }
  final chain = <String>[];
  String? firstId;
  void visit(Element e) {
    final w = e.widget;
    if (w is NodeView) {
      firstId ??= w.node.id;
      if (chain.length < 3) chain.add('${w.node.type}#${w.node.id}');
    }
  }

  visit(el);
  el.visitAncestorElements((e) {
    visit(e);
    return chain.length < 3;
  });
  if (chain.isEmpty) return '';
  final path = firstId == null ? null : nodePath(screenJson, firstId!);
  return ' @ ${chain.join(' < ')}${path == null ? '' : ' ($path)'}';
}

JsonMap? nodeById(JsonMap screen, String id) {
  final bare = id.split('@').first.split('~').first;
  JsonMap? found;
  void walk(JsonMap n) {
    if (found != null) return;
    if (str(n['id']) == id || str(n['id']) == bare) {
      found = n;
      return;
    }
    for (final c in asMapList(n['children'])) {
      walk(c);
    }
    for (final l in asMap(n['slots']).values) {
      for (final c in asMapList(l)) {
        walk(c);
      }
    }
  }

  for (final r in const ['body', 'bottom', 'floating']) {
    if (asMap(screen['regions'])[r] is Map) walk(asMap(asMap(screen['regions'])[r]));
  }
  return found;
}

/// JSON path of a node id inside a compiled screen: `body.children[2].children[0].slots.item[0]`. Slot repeater ids carry `@index`.
String? nodePath(JsonMap screen, String id) {
  final bare = id.split('@').first.split('~').first;
  String? found;
  void walk(JsonMap n, String path) {
    if (found != null) return;
    final nid = str(n['id']);
    if (nid == id || nid == bare) {
      found = path;
      return;
    }
    final kids = asMapList(n['children']);
    for (var i = 0; i < kids.length; i++) {
      walk(kids[i], '$path.children[$i]');
    }
    for (final e in asMap(n['slots']).entries) {
      final l = asMapList(e.value);
      for (var i = 0; i < l.length; i++) {
        walk(l[i], '$path.slots.${e.key}[$i]');
      }
    }
  }

  final regions = asMap(screen['regions']);
  for (final r in const ['body', 'bottom', 'floating']) {
    if (regions[r] is Map) walk(asMap(regions[r]), r);
  }
  return found;
}

/// One line per exception: the first line of the message (+ the offending widget / block).
String _summarize(FlutterErrorDetails d, ScreenInfo screen, JsonMap screenJson) {
  final text = d.exceptionAsString().split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
  var s = text.isEmpty ? '${d.exception}' : text.first;
  // ParentDataWidget / constraint errors keep their explanation in the following lines
  final pd = RegExp(r'The offending (\w+) is currently placed inside a\s+(\w+)', multiLine: true).firstMatch(d.exceptionAsString().replaceAll('\n', ' '));
  if (s.startsWith('Incorrect use of ParentDataWidget') && pd != null) {
    s = 'Incorrect use of ParentDataWidget: ${pd.group(1)} placed inside a ${pd.group(2)}';
  } else if (s.contains('RenderBox was not laid out')) {
    // a cascade of the first layout failure: keep the render object type only (the hash and flags change from run to run)
    final m = RegExp(r'RenderBox was not laid out: (\w+)#').firstMatch(s);
    s = 'RenderBox was not laid out (${m?.group(1) ?? '?'})';
  } else if (s.contains('unbounded')) {
    s = text.take(3).join(' ');
  }
  s = s.replaceAll(RegExp(r'#[0-9a-f]{5}\b'), '#');
  if (s.length > 220) s = '${s.substring(0, 220)}…';
  final blame = RegExp(r'The relevant error-causing widget was:\s*([^\n]+)').firstMatch(d.toString());
  return '$s${blame == null ? '' : ' [widget ${blame.group(1)!.trim().split(' ').first}]'}${_blame(d, screen, screenJson)}';
}

/// Renders [screen] of [app] and returns everything that went wrong. [render] controls how it is pumped; the tree is torn down at the end.
Future<List<Problem>> renderScreenCase(WidgetTester t, TemplateApp app, ScreenInfo screen, SmokeCase c, {bool checkText = true}) async {
  SmokeStats.renders++;
  final problems = <Problem>[];
  final seen = <String>{};
  void add(String kind, String message) {
    if (seen.add('$kind|$message')) problems.add(Problem(kind, message));
  }

  // ---- environment: window, safe areas, text scale
  const dpr = 3.0;
  final view = t.view;
  view.devicePixelRatio = dpr;
  view.physicalSize = Size(c.width * dpr, SmokeCase.height * dpr);
  view.padding = const FakeViewPadding(top: 47 * dpr, bottom: 34 * dpr);
  view.viewPadding = const FakeViewPadding(top: 47 * dpr, bottom: 34 * dpr);
  t.platformDispatcher.textScaleFactorTestValue = c.scale;

  // ---- error capture
  final screenJson = asMap(asMap(app.release['inline'])[screen.slug]);
  final previousOnError = FlutterError.onError;
  final previousForward = LayoutErrorBoundary.debugForwardErrors;
  FlutterError.onError = (d) {
    if (Platform.environment['SMOKE_VERBOSE'] != null) debugPrint('FULL ERROR: ${d.toString()}');
    add('flutter', _summarize(d, screen, screenJson));
  };
  LayoutErrorBoundary.debugForwardErrors = true;
  resetEngineIssues();
  final sink = EngineIssueSink();

  // ---- providers: the shopper
  final rel = app.rel;
  final catalog = TemplateCatalog(empty: !c.member);
  final user = c.member ? demoUser() : null;
  final wishlist = FakeWishlistController(c.member ? {101, 102, 105} : const {});
  final cart = FakeCartController(AsyncData(c.member ? demoCart() : Cart.empty));
  final container = ProviderContainer(overrides: [
    releaseProvider.overrideWith(() => PreloadedRelease(rel)),
    releaseDiskProvider.overrideWithValue(MemoryReleaseDisk()),
    dataDiskProvider.overrideWithValue(null),
    languageProvider.overrideWith((ref) => c.lang),
    analyticsProvider.overrideWithValue(sink),
    authProvider.overrideWith(() => FakeAuthController(user)),
    cartProvider.overrideWith(() => cart),
    wishlistProvider.overrideWith(() => wishlist),
    recentlyViewedProvider.overrideWith(FakeRecent.new),
    catalogRepositoryProvider.overrideWithValue(catalog),
    ordersRepositoryProvider.overrideWithValue(FakeOrdersRepository(orders: c.member ? demoOrders() : const [])..perPageServer = 10),
    accountRepositoryProvider.overrideWithValue(TemplateAccountRepository()),
    checkoutRepositoryProvider.overrideWithValue(FakeCheckoutRepository(infoValue: checkoutInfoFixture())),
    lastPlacedOrderProvider.overrideWith((ref) => orderFixture(id: 77)),
    screenNavigatorProvider.overrideWith((ref) => ref.watch(engineNavigatorProvider)),
  ]);

  GoRouter? router;
  var mounted = false;
  try {
    final nav = container.read(engineNavigatorProvider);
    final cfg = NavConfig.of(rel);
    final language = rel.language(c.lang);
    final tokens = {for (final dark in const [false, true]) dark: AppTokens(rel.theme, dark: dark, font: testFont)};

    // pushed screens get a (blank) screen below them, like in the app (the tabs): the back button then shows
    final params = <String, Object?>{};
    final uriParams = <String, String>{};
    // the entity screens get an id the fake store knows (product 48 = the product-detail fixture, category 20, order 77)
    final idParam = switch (screen.kind) { 'product' => 48, 'category' => 20, 'order' || 'order-success' => 77, _ => null };
    if (idParam != null) params['id'] = idParam;
    for (final p in screen.params) {
      final name = str(p['name']);
      if (name.isEmpty || params.containsKey(name)) continue;
      params[name] = name == 'q' ? 'tea' : (name == 'id' ? 48 : 'sample');
    }
    for (final e in params.entries) {
      uriParams[e.key] = '${e.value}';
    }
    if (screen.kind == 'search') uriParams['q'] = 'tea';
    final qs = uriParams.isEmpty ? '' : '?${Uri(queryParameters: uriParams).query}';

    router = buildRouter(nav, cfg, initialLocation: screen.isTab ? '/t/${screen.slug}' : '/s/__base');
    nav
      ..router = router
      ..config = cfg;

    Widget decorate(BuildContext context, Widget? child) => Directionality(
          textDirection: language.rtl ? TextDirection.rtl : TextDirection.ltr,
          child: EngineOverlays(child: child ?? const SizedBox.shrink()),
        );
    final locales = rel.languages.isEmpty ? [Locale(c.lang)] : [for (final l in rel.languages) Locale(l.code)];
    await t.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        debugShowCheckedModeBanner: false,
        title: rel.appName,
        theme: buildThemeData(tokens[false]!),
        darkTheme: buildThemeData(tokens[true]!),
        themeMode: c.dark ? ThemeMode.dark : ThemeMode.light,
        locale: Locale(c.lang),
        supportedLocales: locales,
        localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
        routerConfig: router,
        builder: decorate,
      ),
    ));
    mounted = true;
    await t.pump();
    if (!screen.isTab) {
      unawaited(router.push('/s/${screen.slug}$qs'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400)); // route transition
    }
    // data: the first frame shows skeletons, the answers arrive in microtasks
    for (final ms in const [16, 100, 400]) {
      await t.pump(Duration(milliseconds: ms));
    }

    final built = <String>{};
    void noteBuilt() {
      for (final e in find.byType(NodeView).evaluate()) {
        final node = (e.widget as NodeView).node;
        built.add(node.id.split('@').first);
        if (checkText) _checkNodeText(e, node, c.lang, rel.defaultLanguage, add);
      }
    }

    // blocks with state that the first frame does not show: the panels of tabs, accordion items, the option cards of a variable product
    final sweeps = _sweepTargets(screenJson, c.lang, rel.defaultLanguage);
    final swept = <String>{};
    Future<void> onFrame() async {
      noteBuilt();
      for (final target in sweeps) {
        if (swept.contains(target.id)) continue;
        final container = find.byKey(target.key);
        if (container.evaluate().isEmpty) continue;
        swept.add(target.id);
        for (final label in target.labels) {
          final hit = find.descendant(of: container, matching: find.text(label));
          if (hit.evaluate().isEmpty) continue;
          // mid-screen: at the top edge the target would sit under a transparent app bar / pinned strip and the tap would hit those
          Scrollable.ensureVisible(hit.evaluate().first, alignment: 0.5, duration: Duration.zero);
          await t.pump();
          await t.tap(hit.first, warnIfMissed: false);
          await t.pump(const Duration(milliseconds: 300));
          if (Platform.environment['SMOKE_DUMP'] != null) debugPrint('SWEEP ${target.id} tapped "$label" -> nodeViews=${find.byType(NodeView).evaluate().length} spinner=${find.byType(CircularProgressIndicator).evaluate().length} screenHost=${find.byType(ScreenHost).evaluate().length} texts=${find.byType(RichText).evaluate().map((e) => (e.widget as RichText).text.toPlainText()).where((x) => x.trim().isNotEmpty).take(6).toList()}');
          noteBuilt();
        }
      }
    }

    await onFrame();
    await _scrollThrough(t, onFrame);
    // time passes: autoplaying carousels, countdowns, particles
    for (var i = 0; i < 20; i++) {
      await t.pump(const Duration(milliseconds: 250));
    }
    noteBuilt();
    if (Platform.environment['SMOKE_DUMP'] != null) {
      final words = <String>[];
      for (final e in find.byType(RichText).evaluate()) {
        final txt = (e.widget as RichText).text.toPlainText().trim();
        if (txt.isNotEmpty) words.add(txt);
      }
      debugPrint('STATS ${app.id}/${screen.slug} ${c.label}: nodeViews=${find.byType(NodeView).evaluate().length} texts=${words.length} images=${find.byType(Image).evaluate().length} icons=${find.byType(Icon).evaluate().length} sweeps=${swept.length}/${sweeps.length} sample=${words.take(8).join(' | ')}');
    }

    // every visible top-level block of the screen was built at some point (the body is a lazy sliver list: a scroll that stopped early would hide failures)
    final body = asMap(asMap(screenJson['regions'])['body']);
    for (final k in asMapList(body['children'])) {
      // conditional blocks may legitimately be hidden; in the guest / empty-store case so may every block that lives off data
      if (k['visible'] != null || !c.member) continue;
      if (!built.contains(str(k['id']))) add('sanity', 'top-level block ${k['type']}#${k['id']} was never built (the scroll did not reach it)');
    }
    if (checkText) _checkContent(t, screen, c, rel, add);
  } catch (e, st) {
    add('flutter', 'THROWN while rendering: ${'$e'.split('\n').first}\n${st.toString().split('\n').take(4).join('\n')}');
  } finally {
    // flush the frames that still have to report, then unmount (timers, tickers) and restore the global hooks
    try {
      if (mounted) {
        await t.pumpWidget(const SizedBox.shrink());
        await t.pump(const Duration(milliseconds: 50));
      }
    } catch (e) {
      add('flutter', 'THROWN while disposing: ${'$e'.split('\n').first}');
    }
    router?.dispose();
    container.dispose();
    FlutterError.onError = previousOnError;
    LayoutErrorBoundary.debugForwardErrors = previousForward;
    t.platformDispatcher.clearTextScaleFactorTestValue();
  }
  for (final i in sink.issues) {
    add('engine', i);
  }
  for (final i in debugReportedEngineIssues) {
    // reported without a context (no analytics event): the sink above has the rest
    final key = i.replaceFirst(':', ' ');
    if (!sink.issues.any((s) => s.startsWith(key))) add('engine', key);
  }
  return problems;
}

class _Sweep {
  _Sweep(this.id, this.key, this.labels);
  final String id;
  final Key key;
  final List<String> labels;
}

/// The tabs / accordions / variation pickers of a screen with the texts to tap in each.
List<_Sweep> _sweepTargets(JsonMap screen, String lang, String defaultLang) {
  final out = <_Sweep>[];
  String label(Object? v) => (isL10nMap(v) ? resolveL10n(v, lang, defaultLang) : (v is String ? v : '')).trim();
  void walk(JsonMap n) {
    final id = str(n['id']);
    switch (str(n['type'])) {
      case 'tabs':
        final labels = [for (final p in asMapList(n['children'])) label(asMap(p['props'])['label'])].where((l) => l.isNotEmpty && !l.contains('{{')).toList();
        if (labels.length > 1) out.add(_Sweep(id, ValueKey('tabs-$id'), labels));
      case 'accordion':
        final labels = [for (final p in asMapList(n['children'])) label(asMap(p['props'])['title'])].where((l) => l.isNotEmpty && !l.contains('{{')).toList();
        if (labels.isNotEmpty) out.add(_Sweep(id, ValueKey('acc-$id'), labels));
      case 'product.variations':
        // the options of the fake variable product (attributes of product_detail.json)
        out.add(_Sweep(id, ValueKey(id), ['L', 'Black', 'S', 'Blue']));
    }
    for (final c in asMapList(n['children'])) {
      walk(c);
    }
    for (final l in asMap(n['slots']).values) {
      for (final c in asMapList(l)) {
        walk(c);
      }
    }
  }

  for (final r in const ['body', 'bottom', 'floating']) {
    final region = asMap(screen['regions'])[r];
    if (region is Map) walk(asMap(region));
  }
  return out;
}

/// Scrolls the screen body (the slivers are built lazily) to its end, a bit less than a viewport at a time.
Future<void> _scrollThrough(WidgetTester t, Future<void> Function() onFrame) async {
  final scrollables = find.byType(Scrollable).evaluate().where((e) {
    final s = e as StatefulElement;
    return (s.state as ScrollableState).axisDirection == AxisDirection.down;
  }).toList();
  if (scrollables.isEmpty) return;
  // the screen body is the largest vertical scrollable
  ScrollableState? body;
  var bestExtent = -1.0;
  for (final e in scrollables) {
    final st = (e as StatefulElement).state as ScrollableState;
    final size = st.context.size;
    if (size == null) continue;
    final area = size.width * size.height;
    if (area > bestExtent) {
      bestExtent = area;
      body = st;
    }
  }
  if (body == null) return;
  final pos = body.position;
  var guard = 0;
  while (guard++ < 120) {
    final target = (pos.pixels + 560).clamp(0.0, pos.maxScrollExtent);
    if (target <= pos.pixels + 0.5) break;
    pos.jumpTo(target);
    await t.pump(const Duration(milliseconds: 32));
    await onFrame();
  }
  // and back to the top: sticky headers, parallax and the app bar react to the way back too
  pos.jumpTo(0);
  await t.pump(const Duration(milliseconds: 32));
}

/// Blocks whose static text must show: type -> prop.
const Map<String, String> _kTextProps = {'text': 'text', 'button': 'label', 'chip': 'label', 'badge': 'text'};

bool _hasRenderedText(Element e) {
  var found = false;
  void visit(Element x) {
    if (found) return;
    final w = x.widget;
    if (w is RichText && w.text.toPlainText().trim().isNotEmpty) {
      found = true;
      return;
    }
    x.visitChildren(visit);
  }

  visit(e);
  return found;
}

/// A block whose JSON holds static text in the current language must draw some text (an empty `Text` where the JSON has words = a
/// language / binding / style bug).
void _checkNodeText(Element e, Node node, String lang, String defaultLang, void Function(String kind, String message) add) {
  final prop = _kTextProps[node.type];
  if (prop == null) return;
  final raw = node.props[prop];
  final expected = raw is String ? raw : (isL10nMap(raw) ? resolveL10n(raw, lang, defaultLang) : '');
  if (expected.trim().isEmpty || expected.contains('{{')) return;
  SmokeStats.textChecks++;
  if (!_hasRenderedText(e)) add('sanity', 'empty text: ${node.type}#${node.id} draws no text but its JSON text ($lang) is "${expected.length > 40 ? '${expected.substring(0, 40)}…' : expected}"');
}

/// Cheap visual sanity checks.
void _checkContent(WidgetTester t, ScreenInfo screen, SmokeCase c, Release rel, void Function(String kind, String message) add) {
  // the screen shows something
  final texts = find.byType(RichText).evaluate().where((e) => (e.renderObject as RenderBox?)?.size.height != 0).length;
  final images = find.byType(Image).evaluate().length + find.byType(Icon).evaluate().length;
  final nodeViews = find.byType(NodeView).evaluate().length;
  if (nodeViews == 0) add('sanity', 'no block was built at all');
  if (texts == 0 && images == 0) add('sanity', 'nothing visible: no text, icon or image');
}

/// A one-off app built from the `starter` template with [homeChildren] as the body of its home screen: used to prove the smoke test
/// really detects overflow / unknown blocks / empty text (positive controls).
TemplateApp controlApp(List<JsonMap> homeChildren) {
  final tpl = readJsonFile('$kTemplatesDir/starter.json');
  final doc = asMap(tpl['doc']);
  final screens = [
    for (final s in asMapList(doc['screens']))
      if (s['slug'] == 'home')
        {
          ...s,
          'regions': {
            'body': {'id': 'control_body', 'type': 'region', 'children': homeChildren},
          },
        }
      else
        s,
  ];
  final control = {...tpl, 'id': 'control', 'doc': {...doc, 'screens': screens}};
  final boot = AppCompiler(registry: readJsonFile(kRegistryFile)).bootstrap(control);
  final langs = asMap(boot['languages']);
  return TemplateApp('control', control, boot, str(langs['default'], 'en'), [for (final l in asMapList(langs['supported'])) str(l['code'])]);
}

// ---------------------------------------------------------------------------------------------------------------------
// static checks (no rendering): what the engine silently ignores
// ---------------------------------------------------------------------------------------------------------------------
bool _iconKnown(String name, String iconSet) {
  final n = name.trim();
  if (n.startsWith(kFluentPrefix)) return kFluentIconMap.containsKey(n);
  if (kIconMap.containsKey(n) || kIconMap.containsKey(n.replaceFirst(RegExp(r'_(outlined|rounded|sharp)$'), ''))) return true;
  return iconSet == kIconSetFluent && fluentOfMaterial(n) != null;
}

/// Things in the compiled release the engine does not know and would silently ignore or replace by a placeholder: unknown block types,
/// props, style keys, action types, data source kinds, icon names; navigation entries that point nowhere.
List<String> templateStaticIssues(TemplateApp app, JsonMap registry, NodeRegistry builders) {
  final out = <String>[];
  final styleKeys = asMap(registry['style']).keys.toSet();
  final sources = asMap(registry['dataSources']).keys.toSet();
  final iconSet = normalizeIconSet(asMap(app.rel.theme)['iconSet']);

  void action(Object? a, String where) {
    if (a is! Map) return;
    final type = str(a['type']);
    if (!kActionTypes.contains(type)) out.add('$where: unknown action type "$type"');
    if (a['then'] is Map) action(a['then'], where);
    for (final s in asMapList(a['steps'])) {
      action(s, where);
    }
  }

  void checkProps(String type, JsonMap props, String where) {
    final meta = kComponentProps[type];
    if (meta == null) return;
    for (final e in props.entries) {
      final m = meta[e.key];
      if (m == null) {
        out.add('$where: unknown prop "$type.${e.key}"');
        continue;
      }
      final v = e.value;
      if (m.type == 'action') action(v, '$where.${e.key}');
      if (m.type == 'datasource' && v is Map) {
        final kind = str(v['kind']);
        if (!sources.contains(kind)) out.add('$where: unknown data source kind "$kind"');
      }
      if (m.type == 'icon' && v is String && v.trim().isNotEmpty && !v.contains('{{') && !_iconKnown(v, iconSet)) out.add('$where: unknown icon "$v" (draws a help icon)');
      if (m.type == 'list' && v is List) {
        for (final (i, item) in v.indexed) {
          if (item is! Map) continue;
          for (final f in m.item.entries) {
            final fv = asMap(item)[f.key];
            if (f.value == 'icon' && fv is String && fv.trim().isNotEmpty && !fv.contains('{{') && !_iconKnown(fv, iconSet)) out.add('$where.${e.key}[$i]: unknown icon "$fv" (draws a help icon)');
            if (f.value == 'action') action(fv, '$where.${e.key}[$i].${f.key}');
          }
        }
      }
    }
  }

  void walk(JsonMap n, String slug, String path) {
    final type = str(n['type']);
    final where = '$slug $path $type#${n['id']}';
    if (!kComponentProps.containsKey(type)) {
      out.add('$where: unknown block type "$type"');
    } else {
      if (!builders.has(type)) out.add('$where: no builder registered for "$type"');
      checkProps(type, asMap(n['props']), where);
      final tablet = asMap(asMap(n['responsive'])['tablet']);
      checkProps(type, asMap(tablet['props']), '$where (tablet)');
    }
    for (final k in [...asMap(n['style']).keys, ...asMap(asMap(asMap(n['responsive'])['tablet'])['style']).keys]) {
      if (!styleKeys.contains(k)) out.add('$where: unknown style key "$k"');
    }
    action(n['action'], where);
    final kids = asMapList(n['children']);
    for (var i = 0; i < kids.length; i++) {
      walk(kids[i], slug, '$path.children[$i]');
    }
    for (final e in asMap(n['slots']).entries) {
      final l = asMapList(e.value);
      for (var i = 0; i < l.length; i++) {
        walk(l[i], slug, '$path.slots.${e.key}[$i]');
      }
    }
  }

  for (final s in app.screens) {
    final json = asMap(asMap(app.release['inline'])[s.slug]);
    for (final r in const ['body', 'bottom', 'floating']) {
      final region = asMap(json['regions'])[r];
      if (region is Map) walk(asMap(region), s.slug, r);
    }
    for (final a in asMapList(asMap(json['appBar'])['actions'])) {
      action(a['action'], '${s.slug} appBar action');
      final icon = a['icon'];
      if (icon is String && icon.isNotEmpty && !_iconKnown(icon, iconSet)) out.add('${s.slug} appBar action: unknown icon "$icon"');
    }
  }

  // navigation
  final nav = app.rel.navigation;
  final slugs = app.screens.map((s) => s.slug).toSet();
  for (final it in asMapList(nav['items'])) {
    final slug = str(it['screen']);
    if (!slugs.contains(slug)) out.add('navigation item "${it['id']}" points to a missing screen "$slug"');
    for (final k in const ['icon', 'activeIcon']) {
      final v = it[k];
      if (v is String && v.isNotEmpty && !_iconKnown(v, iconSet)) out.add('navigation item "${it['id']}": unknown $k "$v"');
    }
  }
  final initial = str(nav['initial']);
  if (initial.isNotEmpty && !asMapList(nav['items']).any((i) => str(i['id']) == initial)) out.add('navigation.initial "$initial" is not an item id');
  return out;
}
