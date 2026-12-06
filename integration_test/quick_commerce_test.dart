// Visual QA of the quick-commerce page designs (docs/QUICKCOMMERCE.md) on a simulator: a home screen that uses every new block
// together — festive header with a scalloped edge + falling snow + location bar + search bar with rotating hints, icon-over-label
// tabs with a badge, a sale banner, a 1-4 promo mosaic with pills and product shelves, ticket / stamp promo strips, an edge-shape and
// a particle gallery, an offer bar in the bottom region and a floating pill bar with a round action — edge-to-edge under the status bar.
//
//   tool/e2e/capture.sh <udid> build/qc_shots integration_test/quick_commerce_test.dart
//
// The release is the Odoo dev site's bootstrap document rewritten in the HTTP adapter (nothing is changed on the site): the home screen,
// `theme.components.bottomNav` and `navigation.trailingAction` are replaced; product photos are the grocery demo pack the addon ships
// (served by the same site). Shots are named qc-NN-<state>; the language is switched to Arabic (RTL) and the phone to dark mode on the way.
// The search bar is pinned (style.sticky + stickyBackground) and the tab bar too (tabs.stickyBar): qc-15..qc-23 show them not pinned, pinned
// alone, stacked, with the shared tab selection, pushed off by the end of the tabs, back at the top, in Arabic and in dark mode.
// Needs the Odoo dev site (docs/FLUTTER_BUILD.md). Places no orders.
import 'dart:convert';
import 'dart:typed_data';

import 'package:appcanvas_app/app/app.dart';
import 'package:appcanvas_app/core/providers.dart';
import 'package:appcanvas_app/engine/release/release_disk.dart';
import 'package:appcanvas_app/engine/release/release_store.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter/widgets.dart' show ValueKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'support/e2e.dart';

const _img = 'http://localhost:8071/taqnix_appcanvas/static/demo/grocery/images/';

Map<String, Object?> _l(String en, String ar) => {'en': en, 'ar': ar};
Map<String, Object?> _photo(String name) => {'url': '$_img$name.webp'};

Map<String, Object?> _text(String id, Object text, {String variant = 'body', String? color, String? weight, String? align, Map<String, Object?> style = const {}}) => {
      'id': id,
      'type': 'text',
      'props': {'text': text, 'variant': variant, 'color': ?color, 'weight': ?weight, 'align': ?align},
      if (style.isNotEmpty) 'style': style,
    };

Map<String, Object?> _tile(String id, Object title, Object subtitle, String pill, String bg, String fg, String align, List<String> shelf) => {
      'id': id,
      'title': title,
      'subtitle': subtitle,
      'badge': pill,
      'background': bg,
      'textColor': fg,
      'titleAlign': align,
      'images': [for (var i = 0; i < shelf.length; i++) {'id': '$id-$i', 'image': _photo(shelf[i])}],
      'action': {'type': 'navigate', 'screen': 'categories'},
    };

Map<String, Object?> _edgeCell(String id, String label, String bg, Map<String, Object?> edge) => {
      'id': id,
      'type': 'column',
      'props': {'mainAlign': 'center', 'crossAlign': 'center', 'gap': 0},
      'style': {'height': 84, 'background': bg, 'edge': edge},
      'children': [_text('$id-t', label, variant: 'label', color: '#FFFFFF')],
    };

Map<String, Object?> _particleCell(String id, String effect, String bg, {String color = '#FFFFFF'}) => {
      'id': id,
      'type': 'stack',
      'props': {'alignment': 'center'},
      'style': {'height': 92, 'background': bg, 'radius': 12},
      'children': [
        _text('$id-t', effect, variant: 'label', color: '#FFFFFF'),
        {'id': '$id-p', 'type': 'particles', 'props': {'effect': effect, 'density': 26, 'size': 8, 'speed': 1, 'color': color}},
      ],
    };

Map<String, Object?> _header() => {
      'id': 'hdr',
      'type': 'stack',
      'style': {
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
        'edge': {
          'bottom': {'shape': 'scallop', 'size': 14, 'step': 28},
        },
      },
      'children': [
        {
          'id': 'hdr-col',
          'type': 'column',
          'props': {'gap': 12},
          'style': {
            'padding': {'start': 16, 'end': 16, 'top': 8, 'bottom': 30},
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
                'onAddress': {'type': 'navigate', 'screen': 'addresses'},
                'trailing': [
                  {'id': 'w', 'icon': 'account_balance_wallet', 'label': _l('Wallet', 'المحفظة'), 'badge': 'Rs 120', 'action': {'type': 'navigate', 'screen': 'account'}},
                  {'id': 'u', 'icon': 'person', 'label': _l('Account', 'حسابي'), 'action': {'type': 'navigate', 'screen': 'account'}},
                ],
                'trailingBackground': '#FFFFFF',
                'trailingColor': '#2B2B2B',
              },
            },
            {
              'id': 'search',
              'type': 'search.bar',
              // pinned (docs/QUICKCOMMERCE.md §12): once it scrolls under the status bar it stays there on a page-coloured bar
              'style': {
                'sticky': true,
                'stickyBackground': r'$background',
                'padding': {'top': 6, 'bottom': 6},
              },
              'props': {
                'placeholder': _l('Search products', 'ابحث عن المنتجات'),
                'placeholders': [
                  {'id': 'h1', 'text': _l('Search "milk"', 'ابحث عن "حليب"')},
                  {'id': 'h2', 'text': _l('Search "fresh bread"', 'ابحث عن "خبز طازج"')},
                  {'id': 'h3', 'text': _l('Search "strawberries"', 'ابحث عن "فراولة"')},
                ],
                'rotateSeconds': 3,
                'rotateAnimation': 'slide',
              },
            },
          ],
        },
        {
          'id': 'snow',
          'type': 'particles',
          'props': {'effect': 'snow', 'density': 36, 'size': 7, 'speed': 1, 'color': '#FFFFFF'},
        },
      ],
    };

Map<String, Object?> _tabs() => {
      'id': 'tabs',
      'type': 'tabs',
      'props': {'iconPosition': 'top', 'scrollable': true, 'indicatorThickness': 3, 'showDivider': true, 'stickyBar': true},
      'style': {'margin': {'top': 4, 'bottom': 12}},
      'children': [
        {
          'id': 'tab-all',
          'type': 'tab.panel',
          'props': {'label': _l('All', 'الكل'), 'icon': 'home', 'activeIcon': 'home'},
          'children': [
            {
              'id': 'sale',
              'type': 'banner',
              'props': {
                'image': _photo('cover'),
                'title': _l('Mega Sale', 'تخفيضات كبرى'),
                'subtitle': _l('Up to 70% off on pantry staples', 'خصم يصل إلى 70% على المؤن'),
                'ctaLabel': _l('Shop now', 'تسوق الآن'),
                'aspectRatio': 2.1,
                'overlay': '#00000066',
                'action': {'type': 'navigate', 'screen': 'categories'},
              },
              'style': {'margin': {'start': 16, 'end': 16, 'top': 12}, 'radius': 16},
            },
            {
              'id': 'mosaic',
              'type': 'promo.grid',
              'props': {
                'layout': '1-4',
                'gap': 8,
                'cellRadius': 20,
                'cells': [
                  _tile('m1', _l('Fresh fruits', 'فواكه طازجة'), _l('Farm to door', 'من المزرعة'), 'Up to 80% OFF', '#FFE9B8', '#3B2A00', 'center', ['fresh-strawberries', 'ripe-hass-avocados', 'organic-baby-spinach']),
                  _tile('m2', _l('Dairy', 'ألبان'), _l('Daily fresh', 'يومياً'), 'Flat 20%', '#DCEBFF', '#0F2A55', 'start', ['natural-greek-yogurt', 'free-range-eggs']),
                  _tile('m3', _l('Bakery', 'مخبوزات'), _l('Fresh baked', 'طازجة'), '15% OFF', '#FFE0D6', '#5A1E0E', 'start', ['country-sourdough-loaf', 'all-butter-croissants']),
                  _tile('m4', _l('Pantry', 'المؤن'), _l('Stock up', 'خزّن'), 'Buy 2 get 1', '#E4F3D6', '#1E4A0B', 'end', ['extra-virgin-olive-oil', 'roasted-mixed-nuts']),
                  _tile('m5', _l('Drinks', 'مشروبات'), _l('Hot or cold', 'ساخن وبارد'), 'New', '#EAE0FF', '#2D1659', 'center', ['medium-roast-coffee']),
                ],
                'textColor': '#FFFFFF',
              },
              'style': {'margin': {'start': 16, 'end': 16}},
            },
            {
              'id': 'strip1',
              'type': 'row',
              'props': {'gap': 12, 'crossAlign': 'center'},
              'style': {
                'background': '#FFF1C9',
                'padding': {'top': 14, 'bottom': 14, 'start': 24, 'end': 24},
                'margin': {'start': 16, 'end': 16},
                'radius': 12,
                'edge': {
                  'start': {'shape': 'notch', 'size': 10},
                  'end': {'shape': 'notch', 'size': 10},
                },
              },
              'children': [
                {'id': 's1i', 'type': 'icon', 'props': {'name': 'local_offer', 'size': 24, 'color': '#B26A00'}},
                {
                  'id': 's1c',
                  'type': 'column',
                  'props': {'gap': 0},
                  'style': {'flex': 1},
                  'children': [
                    _text('s1a', _l('Flat Rs 50 off', 'خصم 50 ثابت'), variant: 'subtitle', color: '#5C3B00'),
                    _text('s1b', _l('First order - code FRESH50', 'أول طلب - الكود FRESH50'), variant: 'caption', color: '#7A5200'),
                  ],
                },
                {
                  'id': 's1b2',
                  'type': 'button',
                  'props': {'label': _l('Copy', 'نسخ'), 'size': 'sm', 'variant': 'filled', 'shape': 'pill', 'action': {'type': 'copy', 'text': 'FRESH50'}},
                },
              ],
            },
            {
              'id': 'strip2',
              'type': 'column',
              'props': {'gap': 2, 'crossAlign': 'center'},
              'style': {
                'background': '#DDF1E4',
                'padding': {'top': 20, 'bottom': 20, 'start': 20, 'end': 20},
                'margin': {'start': 16, 'end': 16},
                'edge': {
                  'top': {'shape': 'scallop', 'size': 6, 'step': 14, 'invert': true},
                  'bottom': {'shape': 'scallop', 'size': 6, 'step': 14, 'invert': true},
                },
              },
              'children': [
                _text('s2a', _l('Free delivery over Rs 199', 'توصيل مجاني فوق 199'), variant: 'subtitle', color: '#14532D'),
                _text('s2b', _l('Valid until Sunday', 'ساري حتى الأحد'), variant: 'caption', color: '#166534'),
              ],
            },
            {
              'id': 'strip3',
              'type': 'row',
              'props': {'gap': 10, 'crossAlign': 'center', 'mainAlign': 'center'},
              'style': {
                'background': '#FDE2E4',
                'padding': {'top': 14, 'bottom': 22, 'start': 20, 'end': 20},
                'margin': {'start': 16, 'end': 16},
                'edge': {
                  'bottom': {'shape': 'zigzag', 'size': 8, 'step': 16},
                },
              },
              'children': [
                {'id': 's3i', 'type': 'icon', 'props': {'name': 'local_fire_department', 'size': 22, 'color': '#B42318'}},
                _text('s3a', _l('Hot deals end tonight', 'العروض تنتهي الليلة'), variant: 'subtitle', color: '#7A1A12'),
              ],
            },
            _text('gal1', _l('Edge shapes', 'أشكال الحواف'), variant: 'title', style: {'margin': {'start': 16, 'end': 16, 'top': 8}}),
            {
              'id': 'edges',
              'type': 'grid',
              'props': {'columns': 3, 'gap': 10, 'rowGap': 10},
              'style': {'margin': {'start': 16, 'end': 16}},
              'children': [
                _edgeCell('e1', 'scallop', '#D81B60', {'bottom': {'shape': 'scallop', 'size': 10, 'step': 20}}),
                _edgeCell('e2', 'wave', '#6A1B9A', {'bottom': {'shape': 'wave', 'size': 12}}),
                _edgeCell('e3', 'zigzag', '#00897B', {'bottom': {'shape': 'zigzag', 'size': 10, 'step': 20}}),
                _edgeCell('e4', 'curve', '#F57C00', {'bottom': {'shape': 'curve', 'size': 16}}),
                _edgeCell('e5', 'slant', '#1E88E5', {'bottom': {'shape': 'slant', 'size': 20}}),
                _edgeCell('e6', 'notch', '#43A047', {'start': {'shape': 'notch', 'size': 10}, 'end': {'shape': 'notch', 'size': 10}}),
              ],
            },
            _text('gal2', _l('Particles', 'الجسيمات'), variant: 'title', style: {'margin': {'start': 16, 'end': 16, 'top': 8}}),
            {
              'id': 'fx',
              'type': 'grid',
              'props': {'columns': 3, 'gap': 10, 'rowGap': 10},
              'style': {'margin': {'start': 16, 'end': 16, 'bottom': 24}},
              'children': [
                _particleCell('f1', 'snow', '#1B2A4A'),
                _particleCell('f2', 'confetti', '#2B1B4A'),
                _particleCell('f3', 'sparkle', '#1B3A4A', color: '#FFD54F'),
                _particleCell('f4', 'hearts', '#4A1B2E', color: '#FF6F91'),
                _particleCell('f5', 'bubbles', '#0F3A47', color: '#80DEEA'),
              ],
            },
          ],
        },
        {
          'id': 'tab-fresh',
          'type': 'tab.panel',
          'props': {'label': _l('Fresh', 'طازج'), 'icon': 'eco', 'badge': _l('New', 'جديد')},
          'children': [_text('fresh-t', _l('Fresh arrivals this morning.', 'وصل هذا الصباح.'), style: {'padding': 24})],
        },
        {
          'id': 'tab-cafe',
          'type': 'tab.panel',
          'props': {'label': _l('Cafe', 'مقهى'), 'icon': 'local_cafe'},
          'children': [
            _text('cafe-t', _l('Coffee and tea.', 'قهوة وشاي.'), style: {'padding': 24}),
            // enough content that the page keeps its scroll position when this tab is picked from the pinned bar
            for (var i = 0; i < 16; i++)
              _text('cafe-$i', _l('Cafe item ${i + 1}', 'صنف ${i + 1}'), variant: 'subtitle', style: {
                'padding': 20,
                'background': '#F6F1EA',
                'radius': 12,
                'margin': {'start': 16, 'end': 16, 'bottom': 8},
              }),
          ],
        },
        {
          'id': 'tab-snacks',
          'type': 'tab.panel',
          'props': {'label': _l('Snacks', 'وجبات'), 'icon': 'local_pizza'},
          'children': [_text('snacks-t', _l('Quick bites.', 'وجبات سريعة.'), style: {'padding': 24})],
        },
        {
          'id': 'tab-gifts',
          'type': 'tab.panel',
          'props': {'label': _l('Gifts', 'هدايا'), 'icon': 'redeem'},
          'children': [_text('gifts-t', _l('Gift ideas.', 'أفكار هدايا.'), style: {'padding': 24})],
        },
      ],
    };

Map<String, Object?> _homeScreen() => {
      'slug': 'home',
      'kind': 'home',
      'etag': 'qc-walk-1',
      'title': _l('Home', 'الرئيسية'),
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
            _tabs(),
            // content after the tabs: the pinned tab bar is pushed up with the end of the tabs
            _text('footer', _l('Footer', 'التذييل'), variant: 'title', style: {'padding': {'start': 16, 'end': 16, 'top': 24, 'bottom': 1400}}),
          ],
        },
        'bottom': {
          'id': 'bottom',
          'type': 'region',
          'children': [
            {
              'id': 'offer',
              'type': 'announcement',
              'props': {
                'text': _l('Free delivery on orders over Rs 199', 'توصيل مجاني للطلبات فوق 199'),
                'subtitle': _l('Use code FRESH50 at checkout', 'استخدم الكود FRESH50 عند الدفع'),
                'icon': 'local_shipping',
                'align': 'start',
                'background': '#FFB000',
                'color': '#1A1300',
                'action': {'type': 'navigate', 'screen': 'search'},
              },
            },
          ],
        },
      },
    };

/// Real HTTP, but the home screen, the floating bar and the round action of the bootstrap document are replaced in memory.
class _QuickCommerceAdapter implements HttpClientAdapter {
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
    final theme = json['theme'] as Map<String, dynamic>;
    final components = (theme['components'] as Map<String, dynamic>?) ?? <String, dynamic>{};
    components['bottomNav'] = {...?(components['bottomNav'] as Map<String, dynamic>?), 'floating': true, 'radius': 48, 'height': 64};
    theme['components'] = components;
    final nav = json['navigation'] as Map<String, dynamic>;
    nav['trailingAction'] = {
      'icon': 'bolt',
      'label': _l('Quick order', 'طلب سريع'),
      'size': 56,
      'action': {'type': 'navigate', 'screen': 'search'},
    };
    (json['screens'] as Map<String, dynamic>)['home'] = {'etag': 'qc-walk-1', 'kind': 'home'};
    (json['inline'] as Map<String, dynamic>)['home'] = _homeScreen();
    final headers = {...res.headers}..remove('content-length')..remove('content-encoding');
    return ResponseBody.fromString(jsonEncode(json), 200, headers: headers);
  }

  @override
  void close({bool force = false}) => _inner.close(force: force);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('quick-commerce home walkthrough', (tester) async {
    final e = E2E(tester);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        ...engineOverrides(const BootValues()),
        apiAdapterProvider.overrideWithValue(_QuickCommerceAdapter()),
        releaseDiskProvider.overrideWithValue(MemoryReleaseDisk()), // never reuse a release cached by an earlier walk
      ],
      child: const AppCanvasApp(),
    ));
    await e.until(find.text('10 minutes'), seconds: 40);
    await e.wait(3000);
    await e.shot('qc-01-top');
    await e.wait(3000);
    await e.shot('qc-02-top-next-hint');
    await e.scroll(380);
    await e.shot('qc-03-banner-mosaic');
    await e.scroll(330);
    await e.shot('qc-04-strips');
    await e.scroll(330);
    await e.shot('qc-05-edges');
    await e.scroll(380);
    await e.shot('qc-06-particles');
    await e.scrollToTop();
    await e.tapText('Fresh');
    await e.wait(600);
    await e.shot('qc-07-tab-fresh');
    await e.tapText('All');
    await e.wait(600);

    // pinned blocks: the search bar (style.sticky + stickyBackground) and the tab bar (tabs.stickyBar) stay under the status bar
    await e.scrollToTop();
    await e.shot('qc-15-pin-top-not-pinned');
    await e.scroll(150);
    await e.shot('qc-16-pin-search-alone');
    await e.scroll(150);
    await e.shot('qc-17-pin-search-and-tabs');
    // the Cafe tab of the PINNED bar (the in-flow bar is scrolled away; tapText would scroll to it)
    await e.tap(find.descendant(of: find.byKey(const ValueKey('sticky.pin.tabs')), matching: find.text('Cafe')), what: 'pinned Cafe tab');
    await e.wait(600);
    await e.shot('qc-18-pin-tab-cafe-from-pinned-bar');
    await e.scroll(500);
    await e.shot('qc-19-pin-cafe-scrolled');
    // push-off: put the footer (right after the tabs) just under the pinned bars
    final footer = find.text('Footer');
    for (var i = 0; i < 8 && footer.evaluate().isEmpty; i++) {
      await e.scroll(300);
    }
    if (footer.evaluate().isEmpty) {
      e.miss('footer');
    } else {
      await e.scroll(tester.getTopLeft(footer.first).dy - 175);
    }
    await e.shot('qc-20-pin-push-off');
    await e.scrollToTop();
    await e.shot('qc-21-pin-back-at-top-cafe-selected');
    await e.tapText('All');
    await e.wait(600);

    // right-to-left
    e.c.read(languageProvider.notifier).state = 'ar';
    await e.wait(2500);
    await e.scrollToTop();
    await e.shot('qc-08-rtl-top');
    await e.scroll(380);
    await e.shot('qc-09-rtl-banner-mosaic');
    await e.scroll(330);
    await e.shot('qc-10-rtl-strips');
    await e.scroll(330);
    await e.shot('qc-11-rtl-edges');
    await e.scrollToTop();
    await e.scroll(560);
    await e.shot('qc-22-pin-rtl');

    // dark mode (the app follows the phone), English again
    e.c.read(languageProvider.notifier).state = 'en';
    await e.wait(1500);
    await e.appearance('dark');
    await e.scrollToTop();
    await e.shot('qc-12-dark-top');
    await e.scroll(380);
    await e.shot('qc-13-dark-banner-mosaic');
    await e.scroll(660);
    await e.shot('qc-14-dark-edges');
    await e.scrollToTop();
    await e.scroll(560);
    await e.shot('qc-23-pin-dark');
    await e.appearance('light');
    e.report();
  });
}
