// Regression tests for the rendering-engine review findings (content/actions): surrogate-safe filters, text scale 2.0
// for every engine block, richtext sanitising + escaping, action re-entrancy, sequence failure, video ratio, weights.
import 'dart:async';

import 'package:appcanvas_app/core/models/cart.dart';
import 'package:appcanvas_app/core/models/common.dart';
import 'package:appcanvas_app/core/providers.dart';
import 'package:appcanvas_app/engine/blocks/lists.dart' show weightOf;
import 'package:appcanvas_app/engine/blocks/register.dart';
import 'package:appcanvas_app/engine/contracts.dart';
import 'package:appcanvas_app/engine/expr/expr.dart';
import 'package:appcanvas_app/engine/render/diagnostics.dart';
import 'package:appcanvas_app/engine/render/html_sanitize.dart';
import 'package:appcanvas_app/engine/render/node_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';

import 'actions_test.dart' show FakeAnalytics, FakeNav;
import 'harness.dart';

Map<String, dynamic> txt(String id, String t, {Map<String, dynamic>? style}) => {'id': id, 'type': 'text', 'props': {'text': t}, 'style': ?style};

const _long = 'An unusually long marketing headline that keeps going';
final JsonMapList _products = [
  for (var i = 1; i <= 3; i++) {'id': i, 'name': '$_long $i', 'price': {'current': 1000, 'regular': 1200, 'formatted': {'current': r'$10.00', 'regular': r'$12.00'}}, 'onSale': true, 'rating': 4.5, 'reviewCount': 12},
];
typedef JsonMapList = List<Map<String, dynamic>>;

/// One representative node per engine component (long copy, the props that grow with text).
List<Map<String, dynamic>> representativeNodes() => [
      {'id': 'region', 'type': 'region', 'children': [txt('rt', _long)]},
      {'id': 'column', 'type': 'column', 'children': [txt('ct', _long)]},
      {'id': 'row', 'type': 'row', 'props': {'gap': 8}, 'children': [
        {'id': 'b1', 'type': 'button', 'props': {'label': 'Add to cart now'}},
        {'id': 'b2', 'type': 'button', 'props': {'label': 'Buy it now please', 'variant': 'outline'}},
      ]},
      {'id': 'stack', 'type': 'stack', 'children': [txt('st', _long), txt('st2', 'Pin', style: {'inset': {'top': 4, 'end': 4}})]},
      {'id': 'grid', 'type': 'grid', 'props': {'columns': 2}, 'children': [txt('g1', _long), txt('g2', _long)]},
      {'id': 'scroller', 'type': 'scroller', 'children': [txt('s1', _long), {'id': 's2', 'type': 'chip', 'props': {'label': 'Chip label'}}]},
      {'id': 'carousel', 'type': 'carousel', 'children': [txt('cs1', _long), txt('cs2', _long)]},
      {'id': 'tabs', 'type': 'tabs', 'children': [
        {'id': 'tp1', 'type': 'tab.panel', 'props': {'label': 'Description'}, 'children': [txt('tpt', _long)]},
        {'id': 'tp2', 'type': 'tab.panel', 'props': {'label': 'Reviews and ratings'}, 'children': []},
      ]},
      {'id': 'tabs2', 'type': 'tabs', 'props': {'iconPosition': 'top', 'indicatorThickness': 4}, 'children': [
        {'id': 'tq1', 'type': 'tab.panel', 'props': {'label': 'Fresh and frozen', 'icon': 'home', 'badge': 'New'}, 'children': [txt('tqt', _long)]},
        {'id': 'tq2', 'type': 'tab.panel', 'props': {'label': 'Reviews', 'icon': 'person', 'activeIcon': 'star'}, 'children': []},
      ]},
      {'id': 'tabs3', 'type': 'tabs', 'props': {'scrollable': true}, 'children': [
        for (var i = 1; i <= 6; i++) {'id': 'ts$i', 'type': 'tab.panel', 'props': {'label': 'Category $i', 'icon': 'home', 'badge': i == 2 ? 'New' : null}, 'children': []},
      ]},
      {'id': 'accordion', 'type': 'accordion', 'children': [
        {'id': 'ai', 'type': 'accordion.item', 'props': {'title': _long, 'initiallyOpen': true}, 'children': [txt('ait', _long)]},
      ]},
      {'id': 'section', 'type': 'section', 'props': {'title': _long, 'subtitle': _long, 'showViewAll': true}, 'children': [txt('sct', _long)]},
      {'id': 'spacer', 'type': 'spacer'},
      {'id': 'divider', 'type': 'divider'},
      {'id': 'data.scope', 'type': 'data.scope', 'props': {'source': {'kind': 'products', 'query': {}}, 'as': 'spot'}, 'children': [txt('dst', '{{spot.name}}')]},
      {'id': 'experiment', 'type': 'experiment', 'children': [
        {'id': 'ev', 'type': 'experiment.variant', 'props': {'label': 'A', 'weight': 100}, 'children': [txt('evt', _long)]},
      ]},
      txt('text', _long),
      {'id': 'richtext', 'type': 'richtext', 'props': {'html': '<h2>$_long</h2><p>$_long</p>'}},
      {'id': 'image', 'type': 'image', 'props': {'src': ''}},
      {'id': 'icon', 'type': 'icon', 'props': {'name': 'star'}},
      {'id': 'button', 'type': 'button', 'props': {'label': _long, 'icon': 'shopping_bag'}},
      {'id': 'chip', 'type': 'chip', 'props': {'label': _long}},
      {'id': 'badge', 'type': 'badge', 'props': {'text': 'SALE -50%'}},
      {'id': 'video', 'type': 'video', 'props': {'url': 'https://example.com/v.mp4'}},
      {'id': 'lottie', 'type': 'lottie'},
      {'id': 'webview', 'type': 'webview', 'props': {'url': 'https://example.com', 'height': 120}},
      {'id': 'countdown', 'type': 'countdown', 'props': {'endAt': DateTime.now().add(const Duration(days: 3)).toUtc().toIso8601String()}},
      {'id': 'countdown2', 'type': 'countdown', 'props': {'endAt': DateTime.now().add(const Duration(days: 3)).toUtc().toIso8601String(), 'variant': 'plain'}},
      {'id': 'countdown3', 'type': 'countdown', 'props': {'endAt': DateTime.now().add(const Duration(days: 3)).toUtc().toIso8601String(), 'format': 'compact'}},
      {'id': 'progress', 'type': 'progress', 'props': {'value': 40, 'label': _long}},
      {'id': 'rating.stars', 'type': 'rating.stars'},
      {'id': 'banner', 'type': 'banner', 'props': {'title': _long, 'subtitle': _long, 'ctaLabel': 'Shop the collection'}},
      {'id': 'banner.slider', 'type': 'banner.slider', 'props': {'slides': [{'title': _long, 'subtitle': _long, 'ctaLabel': 'Shop now'}, {'title': 'Two'}]}},
      {'id': 'promo.grid', 'type': 'promo.grid', 'props': {'cells': [{'id': 'p1', 'title': _long}, {'id': 'p2', 'title': _long}, {'id': 'p3', 'title': _long}]}},
      {'id': 'promo.grid2', 'type': 'promo.grid', 'props': {'layout': '1-4', 'cellRadius': 20, 'cells': [for (var i = 1; i <= 5; i++) {'id': 'q$i', 'title': _long, 'subtitle': _long, 'badge': 'Up to 80% OFF', 'background': '#FFE08A', 'titleAlign': 'center', 'images': [{'id': 'a', 'image': ''}, {'id': 'b', 'image': ''}, {'id': 'c', 'image': ''}]}]}},
      {'id': 'announcement', 'type': 'announcement', 'props': {'text': _long, 'dismissible': true}},
      {'id': 'announcement2', 'type': 'announcement', 'props': {'text': _long, 'subtitle': _long, 'align': 'start', 'dismissible': true}},
      {'id': 'location.bar', 'type': 'location.bar', 'props': {'eyebrow': _long, 'title': _long, 'address': _long, 'trailing': [{'id': 't1', 'icon': 'person', 'label': 'Account', 'badge': 'Rs 1,250'}, {'id': 't2', 'icon': 'shopping_bag'}]}},
      {'id': 'particles', 'type': 'particles', 'props': {'effect': 'confetti'}},
      {'id': 'info.rows', 'type': 'info.rows', 'props': {'iconStyle': 'circle', 'items': [{'id': 'i1', 'icon': 'local_shipping', 'title': _long, 'subtitle': _long, 'action': {'type': 'back'}}, {'id': 'i2', 'icon': 'autorenew', 'title': _long}]}},
      {'id': 'info.rows2', 'type': 'info.rows', 'props': {'layout': 'grid', 'columns': 3, 'iconStyle': 'rounded', 'items': [for (var i = 0; i < 4; i++) {'id': 'g$i', 'icon': 'verified_user', 'title': _long, 'subtitle': _long}]}},
      {'id': 'info.rows3', 'type': 'info.rows', 'props': {'layout': 'chips', 'items': [for (var i = 0; i < 4; i++) {'id': 'c$i', 'icon': 'autorenew', 'title': _long}]}},
      {'id': 'search.bar', 'type': 'search.bar', 'props': {'placeholder': _long}},
      {'id': 'search.bar2', 'type': 'search.bar', 'props': {'placeholders': [{'id': 'h1', 'text': _long}, {'id': 'h2', 'text': _long}]}},
      {'id': 'coupon.banner', 'type': 'coupon.banner', 'props': {'description': _long}},
      {'id': 'social.links', 'type': 'social.links', 'props': {'items': [{'id': 's', 'network': 'facebook', 'url': 'https://facebook.com/x'}]}},
      {'id': 'product.list', 'type': 'product.list', 'props': {'source': {'kind': 'products', 'query': {}}, 'layout': 'grid'}},
      {'id': 'product.list2', 'type': 'product.list', 'props': {'source': {'kind': 'products', 'query': {'featured': true}}, 'layout': 'carousel'}},
      {'id': 'category.list', 'type': 'category.list', 'props': {'source': {'kind': 'terms', 'query': {}}}},
      {'id': 'category.groups', 'type': 'category.groups', 'props': {'source': {'kind': 'terms', 'query': {}}, 'showViewAll': true, 'includeParentTile': true, 'columns': 3}},
      {'id': 'category.panes', 'type': 'category.panes', 'props': {'source': {'kind': 'terms', 'query': {}}, 'extraEntries': [{'id': 'd', 'label': _long, 'icon': 'bolt'}]}, 'slots': {'top': [txt('pt', _long)]}},
      {'id': 'review.list', 'type': 'review.list', 'props': {'source': {'kind': 'reviews', 'query': {}}}},
      {'id': 'post.list', 'type': 'post.list', 'props': {'source': {'kind': 'posts', 'query': {}}}},
      {'id': 'menu.list', 'type': 'menu.list', 'props': {'items': [{'id': 'm', 'icon': 'person', 'label': _long, 'subtitle': _long}]}},
    ];

void main() {
  setUp(() {
    ActionGuard.reset();
    resetEngineIssues();
  });

  group('#3 string filters never split a surrogate pair', () {
    test('truncate / capitalize / first / replace on emoji', () {
      expect(interpolate('{{s | truncate:1}}', {'s': '😀abc'}), '😀…');
      expect(interpolate('{{s | truncate:2}}', {'s': '👍🏽👍🏽👍🏽'}), '👍🏽👍🏽…');
      expect(interpolate('{{s | capitalize}}', {'s': '😀abc'}), '😀abc');
      expect(interpolate('{{s | capitalize}}', {'s': 'élan'}), 'Élan');
      expect(interpolate('{{s | first}}', {'s': '😀abc'}), '😀');
      expect(interpolate("{{s | replace:'':'-'}}", {'s': '😀a'}), '😀-a');
      for (final v in ['{{s | truncate:1}}', '{{s | first}}', '{{s | capitalize}}']) {
        final out = interpolate(v, {'s': '😀abc'});
        expect(out.runes.any((r) => r >= 0xD800 && r <= 0xDFFF), isFalse, reason: v);
      }
    });

    testWidgets('a truncated emoji renders (no "not well-formed UTF-16" at layout)', (t) async {
      await pumpNodes(t, [txt('a', '{{s | truncate:1}}')], vars: {'s': '😀abc'});
      expect(t.takeException(), isNull);
      expect(find.text('😀…'), findsOneWidget);
    });
  });

  group('#5 text scale 2.0: no overflow in any engine block', () {
    test('the representative list covers every engine component', () {
      final types = {for (final n in representativeNodes()) n['type'] as String};
      final nested = {'tab.panel', 'accordion.item', 'experiment.variant'};
      expect(kEngineComponents.difference(types).difference(nested), isEmpty);
    });

    for (final rtl in [false, true]) {
      for (final node in representativeNodes()) {
        testWidgets('${node['type']} (${node['id']}) at text scale 2.0 ${rtl ? 'RTL' : 'LTR'}', (t) async {
          final cat = FakeCatalog(items: {
            'products': _products,
            'terms': [
              for (var i = 1; i <= 4; i++)
                {
                  'id': i,
                  'name': 'Category with a long name $i',
                  'slug': 'c$i',
                  'count': 3,
                  'taxonomy': 'product_cat',
                  'children': [for (var j = 1; j <= 4; j++) {'id': i * 10 + j, 'name': 'Sub-category with a long name $i.$j', 'slug': 's$i$j', 'count': 1}],
                },
            ],
            'reviews': [{'id': 1, 'author': 'A reviewer with a long name', 'rating': 4, 'content': _long, 'date': '2026-01-01T00:00:00'}],
            'posts': [{'id': 1, 'title': _long, 'excerpt': _long, 'date': '2026-01-01T00:00:00', 'link': 'https://example.com/p'}],
          });
          await pumpNodes(t, [node], rtl: rtl, textScale: 2, catalog: cat, overrides: [analyticsProvider.overrideWithValue(FakeAnalytics())]);
          await t.pump();
          await t.pump(const Duration(milliseconds: 50));
          expect(t.takeException(), isNull);
          expect(debugReportedEngineIssues.where((i) => i.startsWith('engine_layout_error') || i.startsWith('engine_error')), isEmpty);
          // unmount (stops countdown/carousel timers)
          await t.pumpWidget(const SizedBox());
        });
      }
    }

    testWidgets('banner title/subtitle/cta in the hero tile scale down instead of overflowing (home row)', (t) async {
      await pumpNodes(t, [
        {'id': 'r', 'type': 'row', 'props': {'gap': 8}, 'children': [
          {'id': 'bn', 'type': 'banner', 'style': {'width': 'fill'}, 'props': {'title': _long, 'subtitle': _long, 'ctaLabel': 'Shop', 'aspectRatio': 3}},
          {'id': 'cd', 'type': 'countdown', 'props': {'endAt': DateTime.now().add(const Duration(days: 3)).toUtc().toIso8601String()}},
        ]},
      ], textScale: 2);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    });
  });

  group('#6 richtext', () {
    test('sanitizer keeps the allow-list only', () {
      expect(sanitizeHtml('<p style="font-size:300px">Hi <b>there</b></p>'), '<p>Hi <b>there</b></p>');
      expect(sanitizeHtml('<table><tr><td>cell</td></tr></table>'), 'cell');
      expect(sanitizeHtml('<script>alert(1)</script><img src=x onerror=y>ok'), 'ok');
      expect(sanitizeHtml('<a href="javascript:alert(1)" onclick="x">x</a>'), '<a rel="noopener noreferrer">x</a>');
      expect(sanitizeHtml('<a href="https://a.example/" target="_blank">x</a>'), '<a href="https://a.example/" target="_blank" rel="noopener noreferrer">x</a>');
      expect(sanitizeHtml('<a href="tel:123">t</a><a href="mailto:a@b.c">m</a>'), contains('href="tel:123"'));
      expect(sanitizeHtml('<span style="color:#ff0000;font-size:90px">r</span>'), '<span style="color: #ff0000">r</span>');
      expect(sanitizeHtml('<span style="background:url(x)">r</span>'), '<span>r</span>');
      expect(sanitizeHtml('<h1>a</h1><h5>b</h5><ul><li>c</li></ul><blockquote>d</blockquote>'), '<h1>a</h1>b<ul><li>c</li></ul><blockquote>d</blockquote>');
    });

    test('bound values are escaped before substitution (data, not markup)', () {
      final out = sanitizeHtml(interpolateHtml('<p>{{r.content}}</p>', {'r': {'content': '<a href="https://evil.example/">click here</a>'}}));
      expect(out, '<p>&lt;a href="https://evil.example/"&gt;click here&lt;/a&gt;</p>');
      expect(out.contains('<a'), isFalse);
    });

    testWidgets('a bound link renders as text, not as a live link; huge font-size styles are dropped', (t) async {
      await pumpNodes(t, [
        {'id': 'rt', 'type': 'richtext', 'props': {'html': '<p style="font-size:300px">Review: {{r.content}}</p>'}},
      ], vars: {'r': {'content': '<a href="https://evil.example/">click here</a>'}});
      await t.pumpAndSettle();
      final w = t.widget<HtmlWidget>(find.byType(HtmlWidget));
      expect(w.html, isNot(contains('<a ')));
      expect(w.html, isNot(contains('font-size')));
      expect(find.textContaining('<a href="https://evil.example/">click here</a>', findRichText: true), findsOneWidget);
      expect(t.getSize(find.byType(HtmlWidget)).height, lessThan(100));
    });
  });

  group('#7 action re-entrancy', () {
    testWidgets('a double tap on navigate opens the screen once', (t) async {
      final nav = FakeNav();
      await pumpNodes(t, [
        {'id': 'b', 'type': 'button', 'props': {'label': 'Go', 'action': {'type': 'navigate', 'screen': 'promo'}}},
      ], overrides: [screenNavigatorProvider.overrideWithValue(nav), analyticsProvider.overrideWithValue(FakeAnalytics())]);
      await t.tap(find.text('Go'));
      await t.tap(find.text('Go'));
      await t.pump();
      expect(nav.calls.where((c) => c.startsWith('open promo')).length, 1);
    });

    testWidgets('addToCart is not posted twice while the first request runs', (t) async {
      final cart = _SlowCart();
      await pumpNodes(t, [
        {'id': 'b', 'type': 'button', 'props': {'label': 'Add', 'action': {'type': 'addToCart', 'productId': 7}}},
      ], overrides: [cartProvider.overrideWith(() => cart), analyticsProvider.overrideWithValue(FakeAnalytics())]);
      await t.tap(find.text('Add'));
      await t.tap(find.text('Add'));
      await t.pump();
      expect(_SlowCart.adds, 1);
      _SlowCart.gate.complete();
      await t.pumpAndSettle();
      // the next tap after completion runs again
      _SlowCart.gate = Completer<void>()..complete();
      await t.tap(find.text('Add'));
      await t.pumpAndSettle();
      expect(_SlowCart.adds, 2);
    });
  });

  testWidgets('#13 a failing sequence step stops the following steps (error toast stays) unless continueOnError', (t) async {
    final nav = FakeNav();
    await pumpNodes(t, [
      {'id': 'b', 'type': 'button', 'props': {'label': 'Seq', 'action': {'type': 'sequence', 'steps': [
        {'type': 'applyCoupon', 'code': 'BAD'},
        {'type': 'navigate', 'screen': 'after'},
      ]}}},
      {'id': 'c', 'type': 'button', 'props': {'label': 'Cont', 'action': {'type': 'sequence', 'steps': [
        {'type': 'applyCoupon', 'code': 'BAD', 'continueOnError': true},
        {'type': 'navigate', 'screen': 'after2'},
      ]}}},
    ], overrides: [screenNavigatorProvider.overrideWithValue(nav), cartProvider.overrideWith(_FailingCart.new), analyticsProvider.overrideWithValue(FakeAnalytics())]);
    await t.tap(find.text('Seq'));
    await t.pump();
    await t.pump();
    expect(nav.calls.where((c) => c.contains('after')), isEmpty);
    expect(find.text('coupon rejected'), findsOneWidget);
    await t.tap(find.text('Cont'));
    await t.pump();
    await t.pump();
    expect(nav.calls.where((c) => c.startsWith('open after2')).length, 1);
    await t.pumpAndSettle(const Duration(seconds: 5));
  });

  group('#16 designer parity', () {
    test('experiment weight missing → 0 (designer Number(weight) || 0)', () {
      expect(weightOf(null), 0);
      expect(weightOf('30'), 30);
      expect(weightOf(20), 20);
      expect(weightOf('x'), 0);
    });

    testWidgets('video uses the aspectRatio prop until the media is known', (t) async {
      await pumpNodes(t, [
        {'id': 'c', 'type': 'column', 'children': [{'id': 'v', 'type': 'video', 'props': {'url': 'https://example.com/v.mp4', 'aspectRatio': 2}}]},
      ]);
      expect(t.getSize(find.byKey(const ValueKey('v'))), const Size(390, 195));
    });
  });
}

class _SlowCart extends CartController {
  static int adds = 0;
  static Completer<void> gate = Completer<void>();
  _SlowCart() {
    adds = 0;
    gate = Completer<void>();
  }
  @override
  AsyncValue<Cart> build() => const AsyncData(Cart());
  @override
  Future<String?> add({required int productId, int variationId = 0, int quantity = 1, Map<String, String> attributes = const {}}) async {
    adds++;
    await gate.future;
    return null;
  }
}

class _FailingCart extends CartController {
  @override
  AsyncValue<Cart> build() => const AsyncData(Cart());
  @override
  Future<void> applyCoupon(String code) async => throw ApiException(code: 'bad', message: 'coupon rejected', status: 422);
}
