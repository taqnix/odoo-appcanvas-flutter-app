// Visual QA of the category page layouts (docs/CATEGORY_LAYOUTS.md) on a simulator: the grouped grid (`category.groups`, under a themed
// header with a location bar and a search bar) and the two-pane browser (`category.panes`, banner in the `top` slot, extra rows Deals /
// Featured, on a screen that does not scroll), in English, Arabic (RTL) and dark mode, with the rail rows switched and the pane scrolled.
//
//   tool/e2e/capture.sh <udid> build/cat_shots integration_test/category_layouts_test.dart
//
// The release is the Odoo dev site's bootstrap document with three extra screens (rewritten in the HTTP adapter) and the `terms`
// responses of POST /data/batch are answered here with a fake catalogue (6 parent categories with 4-8 children each, some without an
// image, some with long names; product photos are the grocery demo pack the addon ships): nothing is changed on the site.
// Needs the Odoo dev site (docs/FLUTTER_BUILD.md). Places no orders.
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

const _img = 'http://localhost:8071/taqnix_appcanvas/static/demo/grocery/images/';

Map<String, Object?> _l(String en, String ar) => {'en': en, 'ar': ar};

/// name (en, ar) + photo file name (null = the category has no image)
typedef _C = (String, String, String?);

final List<(_C, List<_C>)> _catalog = [
  (
    ('Fruits & Vegetables', 'فواكه وخضروات', 'cat-fruit-vegetables'),
    [
      ('Fresh Fruits', 'فواكه طازجة', 'fresh-strawberries'),
      ('Fresh Vegetables', 'خضروات طازجة', 'organic-baby-spinach'),
      ('Exotic Fruits & Vegetables', 'فواكه وخضروات استوائية', 'ripe-hass-avocados'),
      ('Herbs & Seasonings', 'أعشاب وتوابل', null),
      ('Cuts & Sprouts', 'قطع وبراعم', 'fresh-strawberries-2'),
      ('Flowers & Leaves', 'زهور وأوراق', null),
    ],
  ),
  (
    ('Dairy, Bread & Eggs', 'ألبان وخبز وبيض', 'cat-dairy-eggs'),
    [
      ('Milk', 'حليب', 'natural-greek-yogurt'),
      ('Curd & Yogurt', 'لبن زبادي', 'natural-greek-yogurt'),
      ('Eggs', 'بيض', 'free-range-eggs'),
      ('Bread & Buns', 'خبز ومعجنات', 'country-sourdough-loaf'),
      ('Butter & Cheese', 'زبدة وجبن', null),
      ('Paneer & Tofu', 'جبن وتوفو', null),
      ('Cream & Whitener Products for Tea and Coffee', 'قشطة ومبيّض للشاي والقهوة', 'natural-greek-yogurt'),
      ('Plant Milk', 'حليب نباتي', 'does-not-exist'),
    ],
  ),
  (
    ('Bakery & Biscuits', 'مخبوزات وبسكويت', 'cat-bakery'),
    [
      ('Croissants', 'كرواسون', 'all-butter-croissants'),
      ('Sourdough', 'خبز العجين المخمر', 'country-sourdough-loaf'),
      ('Cookies', 'كوكيز', null),
      ('Cakes & Pastries', 'كعك وحلويات', 'all-butter-croissants'),
      ('Rusks & Toasts', 'بقسماط وتوست', null),
    ],
  ),
  (
    ('Pantry & Staples', 'مؤن ومواد أساسية', 'cat-pantry-drinks'),
    [
      ('Olive Oil', 'زيت الزيتون', 'extra-virgin-olive-oil'),
      ('Nuts & Dry Fruits', 'مكسرات وفواكه مجففة', 'roasted-mixed-nuts'),
      ('Atta, Rice & Dal', 'دقيق وأرز وعدس', null),
      ('Masala & Spices', 'توابل وبهارات', null),
      ('Sauces & Spreads', 'صلصات ومربى', 'extra-virgin-olive-oil'),
      ('Breakfast Cereals & Oats', 'حبوب الإفطار والشوفان', 'weekend-breakfast-set'),
      ('Dry Fruits', 'فواكه مجففة', 'roasted-mixed-nuts'),
    ],
  ),
  (
    ('Cold Drinks & Juices', 'مشروبات باردة وعصائر', null),
    [
      ('Fruit Juices', 'عصائر فواكه', 'cold-pressed-orange-juice'),
      ('Coffee', 'قهوة', 'medium-roast-coffee'),
      ('Tea', 'شاي', null),
      ('Energy & Soft Drinks', 'مشروبات الطاقة والغازية', null),
    ],
  ),
  (
    ('Cleaning & Household', 'تنظيف ومنزل', null),
    [
      ('Laundry', 'غسيل', null),
      ('Dishwash', 'غسل الأطباق', null),
      ('Floor & Surface Cleaners', 'منظفات الأرضيات والأسطح', null),
      ('Paper & Disposables', 'ورق ومستهلكات', null),
    ],
  ),
  // beyond the first six: only the two-pane screens ask for more than six parents (the groups screens use `limit: 6`); these make the rail
  // longer than the screen, and the first one has 24 children so its pane scrolls
  (
    ('Snacks & Munchies', 'وجبات خفيفة', null),
    [
      for (var i = 1; i <= 24; i++) ('Snack ${i.toString().padLeft(2, '0')} - ${['Chips', 'Namkeen', 'Popcorn', 'Chocolates', 'Bars', 'Mixes'][i % 6]}', 'وجبة $i', i.isEven ? 'roasted-mixed-nuts' : null),
    ],
  ),
  (('Frozen Food', 'أغذية مجمدة', null), [('Ice Cream', 'آيس كريم', null), ('Frozen Snacks', 'وجبات مجمدة', null), ('Frozen Vegetables', 'خضروات مجمدة', null), ('Frozen Desserts', 'حلويات مجمدة', null)]),
  (('Baby Care', 'العناية بالطفل', null), [('Diapers', 'حفاضات', null), ('Baby Food', 'أغذية الأطفال', null), ('Baby Bath', 'استحمام الطفل', null), ('Wipes', 'مناديل', null)]),
  (('Personal Care', 'العناية الشخصية', null), [('Skin Care', 'العناية بالبشرة', null), ('Hair Care', 'العناية بالشعر', null), ('Oral Care', 'العناية بالفم', null), ('Fragrances', 'عطور', null)]),
  (('Pet Care', 'العناية بالحيوانات', null), [('Dog Food', 'طعام الكلاب', null), ('Cat Food', 'طعام القطط', null), ('Pet Toys', 'ألعاب الحيوانات', null), ('Grooming', 'العناية', null)]),
];

/// A top-level term id / child term id of the fake catalogue.
int _pid(int i) => 100 + i * 100;
int _cid(int i, int j) => _pid(i) + 1 + j;

Map<String, Object?>? _photo(String? name) => name == null ? null : {'id': 1, 'url': '$_img$name.webp', 'w': 800, 'h': 800, 'alt': ''};

Map<String, Object?> _term(int id, String name, String? photo, {int parent = 0, List<Map<String, Object?>>? children}) => {
      'id': id,
      'name': name,
      'slug': name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-'),
      'taxonomy': 'product_cat',
      'parent': parent,
      'count': 12,
      'image': _photo(photo),
      'description': '',
      'children': ?children,
    };

/// `terms` result of one request the way the server answers it with `withChildren`.
Map<String, Object?> _termsResult(Map<String, dynamic> query, String lang, int? perPage, {bool oldServer = false}) {
  final limit = (query['childLimit'] is num) ? (query['childLimit'] as num).toInt() : 0;
  final withChildren = query['withChildren'] == true && !oldServer;
  final items = <Map<String, Object?>>[];
  for (var i = 0; i < _catalog.length && (perPage == null || i < perPage); i++) {
    final (p, kids) = _catalog[i];
    String name(_C c) => lang == 'ar' ? c.$2 : c.$1;
    final shown = limit > 0 && kids.length > limit ? kids.sublist(0, limit) : kids;
    items.add(_term(_pid(i), name(p), p.$3, children: withChildren ? [for (var j = 0; j < shown.length; j++) _term(_cid(i, j), name(shown[j]), shown[j].$3, parent: _pid(i))] : null));
  }
  return {'items': items, 'total': _catalog.length, 'totalPages': 1, 'kind': 'terms'};
}

Map<String, Object?> _header() => {
      'id': 'hdr',
      'type': 'column',
      'props': {'gap': 12},
      'style': {
        'padding': {'start': 16, 'end': 16, 'top': 8, 'bottom': 16},
        'background': {
          'gradient': {
            'type': 'linear',
            'angle': 160,
            'stops': [
              {'at': 0, 'color': '#4A148C'},
              {'at': 1, 'color': '#C2185B'},
            ],
          },
        },
      },
      'children': [
        {
          'id': 'loc',
          'type': 'location.bar',
          'props': {
            'eyebrow': _l('Delivery in', 'التوصيل خلال'),
            'title': _l('10 minutes', '10 دقائق'),
            'address': _l('Home - 12 Park Street', 'المنزل - شارع الحديقة 12'),
            'color': '#FFFFFF',
            'trailing': [
              {'id': 'u', 'icon': 'person', 'label': _l('Account', 'حسابي'), 'action': {'type': 'navigate', 'screen': 'account'}},
            ],
            'trailingBackground': '#FFFFFF',
            'trailingColor': '#2B2B2B',
          },
        },
        {
          'id': 'search',
          'type': 'search.bar',
          'props': {
            'placeholder': _l('Search products', 'ابحث عن المنتجات'),
            'placeholders': [
              {'id': 'h1', 'text': _l('Search "milk"', 'ابحث عن "حليب"')},
              {'id': 'h2', 'text': _l('Search "fresh bread"', 'ابحث عن "خبز طازج"')},
            ],
          },
        },
      ],
    };

Map<String, Object?> _source({int limit = 6}) => {
      'kind': 'terms',
      'query': {'taxonomy': 'product_cat', 'parent': 0, 'hideEmpty': true, 'limit': limit, 'withChildren': true, 'childLimit': 8},
    };

/// A plain screen with one `category.groups` over [limit] (5 = old server without children, 7 = the real store).
Map<String, Object?> _groupsPlain(String slug, int limit, {Map<String, Object?> props = const {}}) => {
      'slug': slug,
      'kind': 'custom',
      'etag': 'cat-walk-1',
      'title': _l('Categories', 'التصنيفات'),
      'engine': 1,
      'appBar': {'mode': 'default', 'title': _l('Categories', 'التصنيفات')},
      'scroll': 'vertical',
      'params': <Object?>[],
      'meta': <String, Object?>{},
      'regions': {
        'body': {
          'id': 'body',
          'type': 'region',
          'children': [
            {
              'id': 'groups3',
              'type': 'category.groups',
              'props': {'source': _source(limit: limit), 'columns': 3, 'showViewAll': true, ...props},
              'style': {'padding': {'start': 16, 'end': 16, 'top': 16, 'bottom': 32}},
            },
          ],
        },
      },
    };

/// Grouped grid: themed header + the groups (viewAll, parent tile on).
Map<String, Object?> _groupsScreen() => {
      'slug': 'home',
      'kind': 'home',
      'etag': 'cat-walk-1',
      'title': _l('Categories', 'التصنيفات'),
      'engine': 1,
      'edgeToEdge': true,
      'appBar': {'mode': 'hidden'},
      'scroll': 'vertical',
      'pullToRefresh': false,
      'params': <Object?>[],
      'meta': <String, Object?>{},
      'regions': {
        'body': {
          'id': 'body',
          'type': 'region',
          'children': [
            _header(),
            {
              'id': 'groups',
              'type': 'category.groups',
              'props': {'source': _source(), 'columns': 4, 'showViewAll': true, 'includeParentTile': true},
              'style': {'padding': {'start': 16, 'end': 16, 'top': 16, 'bottom': 32}},
            },
          ],
        },
      },
    };

/// Grouped grid, circles + icon placeholder + start-aligned labels + 3 columns + custom headings.
Map<String, Object?> _groupsCircleScreen() => {
      'slug': 'cat-groups-circle',
      'kind': 'custom',
      'etag': 'cat-walk-1',
      'title': _l('Circles', 'دوائر'),
      'engine': 1,
      'appBar': {'mode': 'default', 'title': _l('Circles', 'دوائر')},
      'scroll': 'vertical',
      'params': <Object?>[],
      'meta': <String, Object?>{},
      'regions': {
        'body': {
          'id': 'body',
          'type': 'region',
          'children': [
            {
              'id': 'groups2',
              'type': 'category.groups',
              'props': {
                'source': _source(),
                'columns': 3,
                'tileShape': 'circle',
                'imageFit': 'cover',
                'imagePadding': 0,
                'placeholder': 'icon',
                'labelAlign': 'start',
                'labelLines': 1,
                'sectionTitle': 'title',
                'childLimit': 5,
                'tileBackground': '#FFF1C9',
              },
              'style': {'padding': {'start': 16, 'end': 16, 'top': 16, 'bottom': 32}},
            },
          ],
        },
      },
    };

Map<String, Object?> _banner() => {
      'id': 'promo',
      'type': 'banner',
      'props': {
        'image': {'url': '${_img}cover.webp'},
        'title': _l('Free delivery', 'توصيل مجاني'),
        'subtitle': _l('on orders over Rs 199', 'للطلبات فوق 199'),
        'aspectRatio': 2.6,
        'overlay': '#00000055',
      },
      'style': {'margin': {'start': 12, 'end': 12, 'top': 12}, 'radius': 14},
    };

Map<String, Object?> _panesScreen(String slug, {String railStyle = 'bar', String tileShape = 'circle', String title = 'Categories', int limit = 20}) => {
      'slug': slug,
      'kind': 'custom',
      'etag': 'cat-walk-1',
      'title': _l(title, 'التصنيفات'),
      'engine': 1,
      'appBar': {'mode': 'default', 'title': _l(title, 'التصنيفات')},
      'scroll': 'none',
      'params': <Object?>[],
      'meta': <String, Object?>{},
      'regions': {
        'body': {
          'id': 'body',
          'type': 'region',
          'children': [
            {
              'id': 'panes',
              'type': 'category.panes',
              'props': {
                'source': {
                  'kind': 'terms',
                  'query': {'taxonomy': 'product_cat', 'parent': 0, 'hideEmpty': true, 'limit': limit, 'withChildren': true, 'childLimit': 24},
                },
                'railStyle': railStyle,
                'tileShape': tileShape,
                'columns': 3,
                'extraEntries': [
                  {'id': 'deals', 'label': _l('Deals', 'عروض'), 'icon': 'local_offer', 'action': {'type': 'toast', 'text': _l('Deals tapped', 'عروض'), 'tone': 'success'}},
                  {'id': 'featured', 'label': _l('Featured', 'مميزة'), 'icon': 'star', 'action': {'type': 'toast', 'text': _l('Featured tapped', 'مميزة')}},
                ],
              },
              'slots': {
                'top': [_banner()],
              },
            },
          ],
        },
      },
    };

/// Real HTTP, with the three screens added to the bootstrap document and the `terms` batch requests answered by the fake catalogue.
class _CategoryAdapter implements HttpClientAdapter {
  final HttpClientAdapter _inner = IOHttpClientAdapter();

  /// language of the fake names ('en' | 'ar'): the test switches it together with the app language
  String lang = 'en';

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    final path = options.uri.path;
    if (path.endsWith('/data/batch') && options.method == 'POST' && requestStream != null) {
      final bytes = <int>[];
      await for (final c in requestStream) {
        bytes.addAll(c);
      }
      final body = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
      final requests = (body['requests'] as List).cast<Map<String, dynamic>>();
      bool mine(Map<String, dynamic> r) {
        final s = r['source'] as Map<String, dynamic>;
        return s['kind'] == 'terms' && (s['query'] as Map)['withChildren'] == true;
      }

      int limitOf(Map<String, dynamic> r) => (((r['source'] as Map)['query'] as Map)['limit'] as num?)?.toInt() ?? 0;
      // limit 7 goes to the real dev site (it answers `withChildren` itself); limit 5 plays an OLD server that returns no `children`
      final live = requests.isNotEmpty && requests.every((r) => mine(r) && limitOf(r) == 7);
      if (!live && requests.isNotEmpty && requests.every(mine)) {
        final results = {
          for (final r in requests)
            r['key'] as String: _termsResult(((r['source'] as Map)['query'] as Map).cast<String, dynamic>(), lang, r['perPage'] as int?, oldServer: limitOf(r) == 5),
        };
        // a short pause like a real round trip: the skeleton shows first
        await Future<void>.delayed(const Duration(milliseconds: 250));
        return ResponseBody.fromString(jsonEncode({'results': results}), 200, headers: {
          Headers.contentTypeHeader: ['application/json; charset=utf-8'],
        });
      }
      return _inner.fetch(options, Stream.value(Uint8List.fromList(bytes)), cancelFuture);
    }
    final boot = path.endsWith('/bootstrap');
    if (boot) options.headers.remove('If-None-Match');
    final res = await _inner.fetch(options, requestStream, cancelFuture);
    if (!boot || res.statusCode != 200) return res;
    final bytes = <int>[];
    await for (final c in res.stream) {
      bytes.addAll(c);
    }
    final json = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    final screens = json['screens'] as Map<String, dynamic>;
    final inline = json['inline'] as Map<String, dynamic>;
    void put(String slug, Map<String, Object?> def) {
      screens[slug] = {'etag': 'cat-walk-1', 'kind': def['kind']};
      inline[slug] = def;
    }

    put('home', _groupsScreen());
    put('cat-groups-circle', _groupsCircleScreen());
    put('cat-panes', _panesScreen('cat-panes'));
    put('cat-panes-pill', _panesScreen('cat-panes-pill', railStyle: 'pill', tileShape: 'rounded', title: 'Pill'));
    put('cat-panes-fill', _panesScreen('cat-panes-fill', railStyle: 'fill', tileShape: 'square', title: 'Fill'));
    put('cat-old-groups', _groupsPlain('cat-old-groups', 5, props: {'hideEmptyGroups': false}));
    put('cat-old-panes', _panesScreen('cat-old-panes', title: 'Old server', limit: 5));
    put('cat-live-groups', _groupsPlain('cat-live-groups', 7, props: {'includeParentTile': true}));
    put('cat-live-panes', _panesScreen('cat-live-panes', title: 'Live store', limit: 7));
    final headers = {...res.headers}..remove('content-length')..remove('content-encoding');
    return ResponseBody.fromString(jsonEncode(json), 200, headers: headers);
  }

  @override
  void close({bool force = false}) => _inner.close(force: force);
}

/// The vertical scroll view of the rail (the narrowest one) or of the pane (the widest) of a `category.panes`.
ScrollPosition? _scrollOf(bool rail) {
  ScrollPosition? best;
  var bestWidth = rail ? double.infinity : 0.0;
  for (final e in find.byType(Scrollable).evaluate()) {
    final st = (e as StatefulElement).state as ScrollableState;
    final box = e.renderObject as RenderBox?;
    if (st.position.axis != Axis.vertical || box == null || !box.hasSize || box.size.height < 200) continue;
    if (rail ? box.size.width < bestWidth : box.size.width > bestWidth) {
      bestWidth = box.size.width;
      best = st.position;
    }
  }
  return best;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('category layouts walkthrough', (tester) async {
    final e = E2E(tester);
    final adapter = _CategoryAdapter();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        ...engineOverrides(const BootValues()),
        apiAdapterProvider.overrideWithValue(adapter),
        releaseDiskProvider.overrideWithValue(MemoryReleaseDisk()), // never reuse a release cached by an earlier walk
      ],
      child: const AppCanvasApp(),
    ));

    // ---- grouped grid, English ----------------------------------------------------------------------------------
    await e.until(find.text('Dairy, Bread & Eggs'), seconds: 40);
    await e.wait(1500);
    await e.shot('cl-01-groups-top');
    await e.scroll(520);
    await e.shot('cl-02-groups-scrolled');
    await e.scroll(560);
    await e.shot('cl-03-groups-scrolled-more');
    await e.scroll(2000);
    await e.shot('cl-04-groups-end');
    // a tile and "See all" open the category screen (a normal navigation)
    await e.scrollToTop();
    await e.tapText('See all');
    await e.wait(1500);
    await e.shot('cl-05-see-all-opens-category');
    await e.back();

    // ---- grouped grid variant: circles, icon placeholder, start labels, 3 columns -------------------------------
    e.nav.open('cat-groups-circle');
    await e.until(find.text('Dairy, Bread & Eggs'), seconds: 20);
    await e.wait(1200);
    await e.shot('cl-06-groups-circles');
    await e.scroll(500);
    await e.shot('cl-07-groups-circles-scrolled');
    await e.back();

    // ---- grouped grid, Arabic (RTL) and dark --------------------------------------------------------------------
    adapter.lang = 'ar';
    e.c.read(languageProvider.notifier).state = 'ar';
    await e.wait(2500);
    await e.scrollToTop();
    await e.shot('cl-08-groups-rtl-top');
    await e.scroll(520);
    await e.shot('cl-09-groups-rtl-scrolled');
    adapter.lang = 'en';
    e.c.read(languageProvider.notifier).state = 'en';
    await e.wait(2500);
    await e.appearance('dark');
    await e.scrollToTop();
    await e.shot('cl-10-groups-dark-top');
    await e.scroll(520);
    await e.shot('cl-11-groups-dark-scrolled');
    await e.appearance('light');
    await e.scrollToTop();

    // ---- two-pane browser, English ------------------------------------------------------------------------------
    e.nav.open('cat-panes');
    await e.until(find.text('Deals'), seconds: 20);
    await e.wait(1500);
    await e.shot('cl-20-panes-initial');
    await e.tapText('Cold Drinks & Juices');
    await e.wait(600);
    await e.shot('cl-21-panes-switched-pane-top');
    await e.tapText('Dairy, Bread & Eggs');
    await e.wait(600);
    await e.shot('cl-22-panes-dairy');
    // a category with 24 children: the pane scrolls on its own (the banner goes, the rail stays)
    await e.tapText('Snacks & Munchies');
    await e.wait(600);
    await e.shot('cl-23-panes-snacks-pane-top');
    _scrollOf(false)?.jumpTo(700);
    await e.wait(400);
    await e.shot('cl-24-panes-pane-scrolled');
    // the rail scrolls on its own (rows beyond the first screen); the selected row scrolls into view when it is out of sight
    _scrollOf(true)?.jumpTo(10000);
    await e.wait(400);
    await e.shot('cl-25-panes-rail-scrolled');
    await e.tapText('Pet Care');
    await e.wait(800);
    await e.shot('cl-26-panes-last-row-selected');
    await e.tapText('Deals');
    await e.wait(500);
    await e.shot('cl-27-panes-extra-row-toast');

    // ---- two-pane browser, Arabic (RTL) and dark ----------------------------------------------------------------
    adapter.lang = 'ar';
    e.c.read(languageProvider.notifier).state = 'ar';
    await e.wait(3000);
    await e.shot('cl-28-panes-rtl');
    adapter.lang = 'en';
    e.c.read(languageProvider.notifier).state = 'en';
    await e.wait(2500);
    await e.appearance('dark');
    await e.shot('cl-29-panes-dark');
    await e.appearance('light');
    await e.back();

    // ---- rail styles: pill (rounded tiles) and fill (square tiles) ---------------------------------------------------
    e.nav.open('cat-panes-pill');
    await e.until(find.text('Deals'), seconds: 20);
    await e.wait(1500);
    await e.shot('cl-30-panes-pill');
    await e.back();
    e.nav.open('cat-panes-fill');
    await e.until(find.text('Deals'), seconds: 20);
    await e.wait(1500);
    await e.shot('cl-31-panes-fill');
    await e.back();

    // ---- an old server (no `children` in the response): groups show the empty line, panes only the "All" tile ------
    e.nav.open('cat-old-groups');
    await e.until(find.text('Fruits & Vegetables'), seconds: 20);
    await e.wait(1200);
    await e.shot('cl-40-old-server-groups');
    await e.back();
    e.nav.open('cat-old-panes');
    await e.until(find.text('Deals'), seconds: 20);
    await e.wait(1500);
    await e.shot('cl-41-old-server-panes');
    await e.tapText('Bakery & Biscuits');
    await e.wait(600);
    await e.shot('cl-42-old-server-panes-bakery');
    await e.back();

    // ---- the real dev site (a category tree with children, for example Women > Dresses) through the real `withChildren` support ----
    e.nav.open('cat-live-groups');
    await e.until(find.text('Women'), seconds: 20);
    await e.wait(1200);
    await e.shot('cl-43-live-groups');
    await e.back();
    e.nav.open('cat-live-panes');
    await e.until(find.text('Women'), seconds: 20);
    await e.wait(1200);
    await e.shot('cl-44-live-panes-first');
    await e.tapText('Women');
    await e.wait(600);
    await e.shot('cl-45-live-panes-women');
    await e.back();
    e.report();
  });
}
