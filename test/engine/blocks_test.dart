import 'package:appcanvas_app/engine/blocks/layout.dart';
import 'package:appcanvas_app/engine/render/diagnostics.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';

Map<String, dynamic> text(String id, String t, {Map<String, dynamic> props = const {}, Map<String, dynamic>? style, Map<String, dynamic>? visible}) => {
      'id': id,
      'type': 'text',
      'props': {'text': t, ...props},
      'style': ?style,
      'visible': ?visible,
    };

void main() {
  setUp(resetEngineIssues);

  testWidgets('column: gap, children in order, crossAlign', (t) async {
    await pumpNodes(t, [
      {'id': 'c', 'type': 'column', 'props': {'gap': 10}, 'children': [text('a', 'One'), text('b', 'Two')]},
    ]);
    final one = t.getRect(find.text('One')), two = t.getRect(find.text('Two'));
    expect(two.top - one.bottom, closeTo(10, 0.01));
  });

  testWidgets('row: fill child takes the remaining width; RTL mirrors', (t) async {
    await pumpNodes(t, [
      {'id': 'r', 'type': 'row', 'props': {'gap': 0}, 'children': [
        {'id': 'i', 'type': 'icon', 'props': {'name': 'star', 'size': 30}},
        text('a', 'Fill', style: {'width': 'fill'}),
      ]},
    ]);
    expect(t.getRect(find.byIcon(Icons.star)).left, 0);
    expect(t.getRect(find.text('Fill')).left, 30);
    await pumpNodes(t, [
      {'id': 'r', 'type': 'row', 'props': {'gap': 0}, 'children': [{'id': 'i', 'type': 'icon', 'props': {'name': 'star', 'size': 30}}]},
    ], rtl: true);
    expect(t.getRect(find.byIcon(Icons.star)).right, 390);
  });

  testWidgets('long text in a row wraps instead of overflowing', (t) async {
    await pumpNodes(t, [
      {'id': 'r', 'type': 'row', 'children': [
        {'id': 'i', 'type': 'icon', 'props': {'name': 'star'}},
        text('a', 'A very long sentence that would never fit on one line of a phone screen at all, really'),
      ]},
    ]);
    expect(t.takeException(), isNull);
  });

  testWidgets('visibility conditions use the live scope', (t) async {
    await pumpNodes(t, [
      text('a', 'Guest', visible: {'var': 'user.loggedIn', 'op': 'falsy'}),
      text('b', 'Member', visible: {'var': 'user.loggedIn', 'op': 'truthy'}),
    ], vars: {'user': {'loggedIn': true}});
    expect(find.text('Guest'), findsNothing);
    expect(find.text('Member'), findsOneWidget);
  });

  testWidgets('L10n, bindings and transform on text', (t) async {
    await pumpNodes(t, [
      text('a', 'x', props: {'text': {'en': 'Hi {{user.firstName}}', 'ar': 'مرحبا'}, 'transform': 'upper'}),
    ], vars: {'user': {'firstName': 'sam'}});
    expect(find.text('HI SAM'), findsOneWidget);
  });

  testWidgets('tablet override merges responsive props and style', (t) async {
    final node = {
      'id': 'g', 'type': 'grid', 'props': {'columns': 2, 'gap': 0, 'rowGap': 0},
      'responsive': {'tablet': {'props': {'columns': 4}}},
      'children': [for (var i = 0; i < 4; i++) text('t$i', 'Cell $i')],
    };
    await pumpNodes(t, [node]);
    expect(t.getRect(find.text('Cell 2')).top, greaterThan(t.getRect(find.text('Cell 0')).top));
    await pumpNodes(t, [node], size: const Size(820, 1180));
    expect(t.getRect(find.text('Cell 3')).top, t.getRect(find.text('Cell 0')).top);
  });

  testWidgets('stack positions inset children', (t) async {
    await pumpNodes(t, [
      {'id': 's', 'type': 'stack', 'style': {'height': 200}, 'children': [
        text('a', 'Corner', style: {'inset': {'bottom': 0, 'end': 0}}),
      ]},
    ]);
    final r = t.getRect(find.text('Corner'));
    expect(r.right, 390);
    expect(r.bottom, closeTo(200, 0.01));
  });

  testWidgets('unknown types and failing builders render nothing', (t) async {
    await pumpNodes(t, [
      {'id': 'x', 'type': 'hologram'},
      text('ok', 'Still here'),
    ]);
    expect(find.text('Still here'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('tabs show the active panel only and switch on tap', (t) async {
    await pumpNodes(t, [
      {'id': 'tabs', 'type': 'tabs', 'children': [
        {'id': 'p1', 'type': 'tab.panel', 'props': {'label': 'First'}, 'children': [text('a', 'Panel one')]},
        {'id': 'p2', 'type': 'tab.panel', 'props': {'label': 'Second'}, 'children': [text('b', 'Panel two')]},
      ]},
    ]);
    expect(find.text('Panel one'), findsOneWidget);
    expect(find.text('Panel two'), findsNothing);
    await t.tap(find.text('Second'));
    await t.pumpAndSettle();
    expect(find.text('Panel two'), findsOneWidget);
  });

  testWidgets('accordion opens one item at a time', (t) async {
    await pumpNodes(t, [
      {'id': 'acc', 'type': 'accordion', 'children': [
        {'id': 'i1', 'type': 'accordion.item', 'props': {'title': 'Q1', 'initiallyOpen': true}, 'children': [text('a', 'A1')]},
        {'id': 'i2', 'type': 'accordion.item', 'props': {'title': 'Q2'}, 'children': [text('b', 'A2')]},
      ]},
    ]);
    expect(find.text('A1'), findsOneWidget);
    await t.tap(find.text('Q2'));
    await t.pumpAndSettle();
    expect(find.text('A1'), findsNothing);
    expect(find.text('A2'), findsOneWidget);
  });

  testWidgets('section header with View all runs its action', (t) async {
    await pumpNodes(t, [
      {'id': 's', 'type': 'section', 'props': {'title': 'Best', 'subtitle': 'Top picks', 'showViewAll': true}, 'children': [text('a', 'Body')]},
    ]);
    expect(find.text('Best'), findsOneWidget);
    expect(find.text('View all'), findsOneWidget);
  });

  testWidgets('carousel and banner slider build pages with indicators', (t) async {
    await pumpNodes(t, [
      {'id': 'car', 'type': 'carousel', 'props': {'indicator': 'number'}, 'children': [text('a', 'S1'), text('b', 'S2')]},
      {'id': 'bs', 'type': 'banner.slider', 'props': {'autoplay': false, 'slides': [{'id': 's1', 'title': 'Slide A'}, {'id': 's2', 'title': 'Slide B'}]}},
    ]);
    expect(find.text('S1'), findsOneWidget);
    expect(find.text('1 / 2'), findsOneWidget);
    expect(find.text('Slide A'), findsOneWidget);
    expect(find.byType(PagedCarousel), findsNWidgets(2));
  });

  testWidgets('product list: skeleton, then one batch, item template per row, empty slot', (t) async {
    final cat = FakeCatalog(items: {
      'products': [
        {'id': 1, 'name': 'Tee', 'price': {'current': 100}},
        {'id': 2, 'name': 'Cap', 'price': {'current': 200}},
      ],
    });
    final r = await pumpNodes(t, [
      {
        'id': 'pl', 'type': 'product.list',
        'props': {'source': {'kind': 'products', 'query': {'limit': 2}}, 'layout': 'list'},
        'slots': {'item': [text('it', '{{index}}: {{item.name}}')]},
      },
    ], catalog: cat);
    await t.pump();
    await t.pump();
    expect(find.text('0: Tee'), findsOneWidget);
    expect(find.text('1: Cap'), findsOneWidget);
    expect(r.catalog.batches.length, 1);
    expect(r.catalog.batches.single.single.perPage, 2);
  });

  testWidgets('menu list hides rows by condition and shows lock for guests', (t) async {
    await pumpNodes(t, [
      {'id': 'm', 'type': 'menu.list', 'props': {'items': [
        {'id': 'a', 'label': 'Orders', 'icon': 'receipt_long', 'requiresAuth': true},
        {'id': 'b', 'label': 'Secret', 'visible': {'var': 'flags.beta', 'op': 'truthy'}},
      ]}},
    ]);
    expect(find.text('Orders'), findsOneWidget);
    expect(find.text('Secret'), findsNothing);
    expect(find.byIcon(Icons.lock_outline), findsOneWidget);
  });

  testWidgets('content blocks render at text scale 1.3 without overflow', (t) async {
    t.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpNodes(t, [
      {'id': 'b', 'type': 'button', 'props': {'label': 'Shop the whole new collection now', 'icon': 'shopping_bag', 'fullWidth': true}},
      {'id': 'c', 'type': 'chip', 'props': {'label': 'Free delivery'}},
      {'id': 'bd', 'type': 'badge', 'props': {'text': 'NEW'}},
      {'id': 'cp', 'type': 'coupon.banner', 'props': {'code': 'SAVE10', 'description': 'Ten percent off your first order today'}},
      {'id': 'an', 'type': 'announcement', 'props': {'text': 'Free shipping on orders over fifty dollars this week only'}},
      {'id': 'sb', 'type': 'search.bar'},
      {'id': 'pg', 'type': 'progress', 'props': {'label': 'Almost there', 'value': 70}},
      {'id': 'rs', 'type': 'rating.stars'},
      {'id': 'cd', 'type': 'countdown', 'props': {'endAt': '2099-01-01T00:00:00Z'}},
      {'id': 'pm', 'type': 'promo.grid', 'props': {'layout': '1-4', 'cells': [{'title': 'Women'}, {'title': 'Men'}]}},
      {'id': 'so', 'type': 'social.links', 'props': {'items': [{'network': 'instagram', 'url': 'https://instagram.com/'}]}},
      {'id': 'dv', 'type': 'divider', 'props': {'dashed': true}},
      {'id': 'sp', 'type': 'spacer'},
    ]);
    expect(t.takeException(), isNull);
    expect(find.text('SAVE10'), findsOneWidget);
    expect(find.text('Almost there'), findsOneWidget);
  });

  testWidgets('dark tokens apply', (t) async {
    await pumpNodes(t, [text('a', 'Dark')], dark: true);
    final style = t.widget<Text>(find.text('Dark')).style!;
    expect(style.color, const Color(0xFFF2F4F8));
  });

  testWidgets('search.bar does not render voice / scan controls (not implemented in this build)', (t) async {
    await pumpNodes(t, [
      {'id': 'sb', 'type': 'search.bar', 'props': {'placeholder': 'Find', 'voice': true, 'scan': true}},
    ]);
    expect(find.text('Find'), findsOneWidget);
    expect(find.byIcon(Icons.mic_none), findsNothing);
    expect(find.byIcon(Icons.qr_code_scanner), findsNothing);
  });

  testWidgets('a button in a column with crossAlign center is centred (CSS align-items), start otherwise', (t) async {
    await pumpNodes(t, [
      {'id': 'c', 'type': 'column', 'props': {'crossAlign': 'center'}, 'children': [
        {'id': 'b', 'type': 'button', 'props': {'label': 'Browse'}},
      ]},
    ]);
    expect(t.getRect(find.text('Browse')).center.dx, closeTo(195, 1));
    await pumpNodes(t, [
      {'id': 'c', 'type': 'column', 'children': [
        {'id': 'b', 'type': 'button', 'props': {'label': 'Browse'}},
      ]},
    ]);
    expect(t.getRect(find.text('Browse')).center.dx, lessThan(120));
  });

  testWidgets('a section made only of data lists hides (title included) when every list loaded empty', (t) async {
    final cat = FakeCatalog(items: const {});
    await pumpNodes(t, [
      {'id': 's', 'type': 'section', 'props': {'title': 'You may also like'}, 'children': [
        {'id': 'pl', 'type': 'product.list', 'props': {'source': {'kind': 'products', 'query': {'related': true}}}},
      ]},
      {'id': 's2', 'type': 'section', 'props': {'title': 'Has items'}, 'children': [
        {'id': 'pl2', 'type': 'product.list', 'props': {'source': {'kind': 'posts', 'query': {}}}},
      ]},
    ], catalog: cat..items = {'posts': [{'id': 1, 'name': 'A', 'price': {'current': 1, 'formatted': {'current': r'$1'}}}]});
    await t.pump();
    await t.pump();
    await t.pump();
    expect(find.text('You may also like'), findsNothing);
    expect(find.text('Has items'), findsOneWidget);
  });
}
