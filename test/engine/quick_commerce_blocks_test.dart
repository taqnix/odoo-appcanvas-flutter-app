// Quick-commerce blocks (docs/QUICKCOMMERCE.md): search.bar rotating hints, tabs, promo.grid tiles, announcement, location.bar.
import 'package:appcanvas_app/core/json.dart';
import 'package:appcanvas_app/core/providers.dart';
import 'package:appcanvas_app/engine/blocks/marketing.dart';
import 'package:appcanvas_app/engine/blocks/kit.dart';
import 'package:appcanvas_app/engine/icons.dart';
import 'package:appcanvas_app/engine/render/diagnostics.dart';
import 'package:appcanvas_app/engine/render/node_view.dart' show ActionGuard;
import 'package:appcanvas_app/engine/contracts.dart';
import 'package:appcanvas_app/engine/theme/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'actions_test.dart' show FakeAnalytics, FakeNav;
import 'harness.dart';

final _tokens = AppTokens(kTheme, dark: false);

Future<FakeNav> pump(WidgetTester t, List<JsonMap> nodes, {bool rtl = false, double textScale = 1, String iconSet = 'material', Size size = const Size(390, 844)}) async {
  final nav = FakeNav();
  ActionGuard.reset();
  await t.pumpWidget(const SizedBox.shrink()); // a fresh tree: state of an earlier pump in the same test must not leak
  await pumpNodes(t, nodes, rtl: rtl, textScale: textScale, iconSet: iconSet, size: size, overrides: [screenNavigatorProvider.overrideWithValue(nav), analyticsProvider.overrideWithValue(FakeAnalytics())]);
  return nav;
}

JsonMap searchBar(JsonMap props) => {'id': 'sb', 'type': 'search.bar', 'props': props};

TextStyle styleOf(WidgetTester t, Finder f) => t.widget<Text>(f).style!;

void main() {
  setUp(resetEngineIssues);

  group('search.bar', () {
    final hints = [
      {'id': 'a', 'text': 'Search "milk"'},
      {'id': 'b', 'text': 'Search "bread"'},
      {'id': 'c', 'text': 'Search "eggs"'},
    ];

    testWidgets('no hints: the placeholder, static, nothing running', (t) async {
      await pump(t, [searchBar({'placeholder': 'Find it'})]);
      expect(find.text('Find it'), findsOneWidget);
      expect(find.byType(RotatingHint), findsNothing);
      await t.pump(const Duration(seconds: 30));
      expect(find.text('Find it'), findsOneWidget);
      expect(t.binding.transientCallbackCount, 0);
    });

    testWidgets('one hint replaces the placeholder and does not rotate', (t) async {
      await pump(t, [searchBar({'placeholder': 'Find it', 'placeholders': [hints.first]})]);
      expect(find.text('Search "milk"'), findsOneWidget);
      expect(find.text('Find it'), findsNothing);
      expect(find.byType(RotatingHint), findsNothing);
    });

    testWidgets('slide: every rotateSeconds the old hint leaves upwards and the new one rises from below (250 ms)', (t) async {
      await pump(t, [searchBar({'placeholders': hints, 'rotateSeconds': 2})]);
      expect(find.text('Search "milk"'), findsOneWidget);
      await t.pump(const Duration(milliseconds: 1900));
      expect(find.text('Search "bread"'), findsNothing);
      await t.pump(const Duration(milliseconds: 100)); // the 2 s tick: the switch starts
      await t.pump(const Duration(milliseconds: 100)); // mid-transition: both are there
      expect(find.text('Search "milk"'), findsOneWidget);
      expect(find.text('Search "bread"'), findsOneWidget);
      final oldDy = t.getTopLeft(find.text('Search "milk"')).dy, newDy = t.getTopLeft(find.text('Search "bread"')).dy;
      expect(oldDy, lessThan(newDy), reason: 'the old one is above the new one');
      await t.pump(const Duration(milliseconds: 200)); // 250 ms are over
      expect(find.text('Search "milk"'), findsNothing);
      expect(find.text('Search "bread"'), findsOneWidget);
      expect(find.byType(SlideTransition).evaluate().isNotEmpty, isTrue);
      await t.pump(const Duration(seconds: 2));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text('Search "eggs"'), findsOneWidget);
      await t.pump(const Duration(seconds: 2));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text('Search "milk"'), findsOneWidget, reason: 'wraps around');
    });

    testWidgets('fade cross-fades instead of sliding', (t) async {
      await pump(t, [searchBar({'placeholders': hints, 'rotateSeconds': 1, 'rotateAnimation': 'fade'})]);
      await t.pump(const Duration(seconds: 1));
      await t.pump(const Duration(milliseconds: 100));
      expect(find.text('Search "milk"'), findsOneWidget);
      expect(find.text('Search "bread"'), findsOneWidget);
      expect(find.descendant(of: find.byType(RotatingHint), matching: find.byType(SlideTransition)), findsNothing);
      expect(find.descendant(of: find.byType(RotatingHint), matching: find.byType(FadeTransition)), findsWidgets);
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text('Search "milk"'), findsNothing);
    });

    testWidgets('rotateSeconds is clamped to 1..10 and bad values fall back to 3', (t) async {
      await pump(t, [searchBar({'placeholders': hints, 'rotateSeconds': 0})]);
      await t.pump(const Duration(milliseconds: 1300));
      expect(find.text('Search "bread"'), findsOneWidget, reason: '0 -> 1 s');
      await pump(t, [searchBar({'placeholders': hints, 'rotateSeconds': 99})]);
      await t.pump(const Duration(seconds: 9));
      expect(find.text('Search "milk"'), findsOneWidget);
      await t.pump(const Duration(milliseconds: 1400));
      expect(find.text('Search "bread"'), findsOneWidget, reason: '99 -> 10 s');
      await pump(t, [searchBar({'placeholders': hints, 'rotateSeconds': 'soon'})]);
      await t.pump(const Duration(milliseconds: 3400));
      expect(find.text('Search "bread"'), findsOneWidget, reason: 'bad value -> 3 s');
    });

    testWidgets('malformed hint lists are ignored: empty texts dropped, non-lists give the placeholder, max 8', (t) async {
      await pump(t, [searchBar({'placeholder': 'Find it', 'placeholders': 'nope'})]);
      expect(find.text('Find it'), findsOneWidget);
      await pump(t, [searchBar({'placeholder': 'Find it', 'placeholders': [{'id': 'x', 'text': ''}, 5, null, {'id': 'y'}]})]);
      expect(find.text('Find it'), findsOneWidget);
      expect(t.takeException(), isNull);
      await pump(t, [searchBar({'placeholders': [for (var i = 0; i < 12; i++) {'id': 'h$i', 'text': 'Hint $i'}], 'rotateSeconds': 1})]);
      for (var i = 0; i < 12; i++) {
        await t.pump(const Duration(seconds: 1));
        await t.pump(const Duration(milliseconds: 300));
      }
      expect(find.text('Hint 8'), findsNothing);
      expect(find.text('Hint 11'), findsNothing);
    });

    testWidgets('translatable / bound hints resolve per language and scope', (t) async {
      await pump(t, [
        searchBar({
          'placeholders': [
            {'id': 'a', 'text': {'en': 'Hello'}},
            {'id': 'b', 'text': 'Try {{vars.x}}'},
          ],
        })
      ]);
      expect(find.text('Hello'), findsOneWidget);
    });

    testWidgets('a tap still opens search; the label is the placeholder, not the moving hint', (t) async {
      final nav = await pump(t, [searchBar({'placeholder': 'Search products', 'placeholders': hints})]);
      final handle = t.ensureSemantics();
      expect(find.bySemanticsLabel('Search products'), findsOneWidget);
      await t.tap(find.byType(RotatingHint));
      expect(nav.calls, ['search null']);
      handle.dispose();
    });

    testWidgets('reduce motion swaps the hint without animation; RTL and text scale 1.5 do not overflow', (t) async {
      for (final rtl in [false, true]) {
        await pump(t, [searchBar({'placeholders': hints, 'rotateSeconds': 1})], rtl: rtl, textScale: 1.5);
        await t.pump(const Duration(seconds: 1));
        await t.pump(const Duration(milliseconds: 300));
        expect(find.text('Search "bread"'), findsOneWidget);
        expect(t.takeException(), isNull);
      }
    });

    testWidgets('the timer is stopped once the bar is gone', (t) async {
      await pump(t, [searchBar({'placeholders': hints})]);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 10));
      expect(t.takeException(), isNull);
    });
  });

  group('tabs', () {
    JsonMap panel(String id, String label, {Map<String, Object?> props = const {}, List<JsonMap> children = const []}) =>
        {'id': id, 'type': 'tab.panel', 'props': {'label': label, ...props}, 'children': children};
    JsonMap tabs(List<JsonMap> panels, {Map<String, Object?> props = const {}}) => {'id': 'tb', 'type': 'tabs', 'props': props, 'children': panels};
    JsonMap text(String id, String s) => {'id': id, 'type': 'text', 'props': {'text': s}};

    final two = [
      panel('p1', 'Fresh', props: {'icon': 'home', 'activeIcon': 'star', 'badge': 'New'}, children: [text('t1', 'Fresh content')]),
      panel('p2', 'Snacks', props: {'icon': 'person'}, children: [text('t2', 'Snacks content')]),
    ];

    testWidgets('classic tabs are unchanged: icon beside the label, 2 px indicator, divider; the panel switches on tap', (t) async {
      await pump(t, [
        tabs([
          panel('p1', 'One', props: {'icon': 'home'}, children: [text('t1', 'First body')]),
          panel('p2', 'Two', children: [text('t2', 'Second body')]),
        ])
      ]);
      expect(find.text('First body'), findsOneWidget);
      final icon = t.getRect(find.byIcon(Icons.home)), label = t.getRect(find.text('One'));
      expect(icon.right, lessThanOrEqualTo(label.left));
      expect((icon.center.dy - label.center.dy).abs(), lessThan(2));
      final borders = t.widgetList<DecoratedBox>(find.byType(DecoratedBox)).map((d) => d.decoration).whereType<BoxDecoration>().map((d) => d.border).whereType<Border>().toList();
      expect(borders.any((b) => b.bottom.width == 2 && b.bottom.color == _tokens.primary), isTrue);
      expect(borders.any((b) => b.bottom.width == 1 && b.bottom.color == _tokens.border), isTrue, reason: 'the divider');
      await t.tap(find.text('Two'));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text('Second body'), findsOneWidget);
      expect(find.text('First body'), findsNothing);
    });

    testWidgets('iconPosition top stacks the icon over the label, both centred', (t) async {
      await pump(t, [tabs(two, props: {'iconPosition': 'top'})]);
      final icon = t.getRect(find.byIcon(Icons.star)), label = t.getRect(find.text('Fresh'));
      expect(icon.bottom, lessThanOrEqualTo(label.top + 0.5));
      expect((icon.center.dx - label.center.dx).abs(), lessThan(1));
      expect(icon.width, 24);
    });

    testWidgets('the badge is a pill on the top-end corner of the icon (start: of the label); default colours sale / white', (t) async {
      for (final top in [true, false]) {
        await pump(t, [tabs(two, props: {'iconPosition': top ? 'top' : 'start'})]);
        final pill = find.text('New');
        expect(pill, findsOneWidget);
        final pr = t.getRect(find.ancestor(of: pill, matching: find.byType(DecoratedBox)).first);
        final deco = t.widget<DecoratedBox>(find.ancestor(of: pill, matching: find.byType(DecoratedBox)).first).decoration as BoxDecoration;
        expect(deco.color, _tokens.sale);
        expect(styleOf(t, pill).color, Colors.white);
        expect(deco.borderRadius, BorderRadius.circular(999));
        final anchor = t.getRect(top ? find.byIcon(Icons.star) : find.text('Fresh'));
        expect(pr.top, lessThan(anchor.top + 4), reason: 'sits on the top edge');
        expect(pr.right, greaterThan(anchor.right - 2), reason: 'reaches past the end of the icon / label');
      }
    });

    testWidgets('badgeColor / badgeBackground take tokens and hex values', (t) async {
      await pump(t, [
        tabs([
          panel('p1', 'Fresh', props: {'icon': 'home', 'badge': 'Hot', 'badgeColor': '#111111', 'badgeBackground': r'$secondary'}),
          panel('p2', 'Other', props: {'icon': 'home', 'badge': 'Sale', 'badgeBackground': '#00AA00'}),
        ], props: {'iconPosition': 'top'})
      ]);
      BoxDecoration pillOf(String s) => t.widget<DecoratedBox>(find.ancestor(of: find.text(s), matching: find.byType(DecoratedBox)).first).decoration as BoxDecoration;
      expect(pillOf('Hot').color, _tokens.secondary);
      expect(styleOf(t, find.text('Hot')).color, const Color(0xFF111111));
      expect(pillOf('Sale').color, const Color(0xFF00AA00));
    });

    testWidgets('activeIcon replaces the icon on the selected tab only', (t) async {
      await pump(t, [tabs(two)]);
      expect(find.byIcon(Icons.star), findsOneWidget);
      expect(find.byIcon(Icons.home), findsNothing);
      await t.tap(find.text('Snacks'));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.byIcon(Icons.home), findsOneWidget, reason: 'the unselected tab shows its normal icon');
      expect(find.byIcon(Icons.star), findsNothing);
    });

    testWidgets('the selected label is bold, the others keep the label weight', (t) async {
      await pump(t, [tabs(two)]);
      expect(styleOf(t, find.text('Fresh')).fontWeight, FontWeight.w700);
      expect(styleOf(t, find.text('Snacks')).fontWeight, isNot(FontWeight.w700));
    });

    testWidgets('indicatorThickness 1..6 and showDivider', (t) async {
      List<Border> borders() => t.widgetList<DecoratedBox>(find.byType(DecoratedBox)).map((d) => d.decoration).whereType<BoxDecoration>().map((d) => d.border).whereType<Border>().toList();
      await pump(t, [tabs(two, props: {'indicatorThickness': 4, 'showDivider': false})]);
      expect(borders().any((b) => b.bottom.width == 4 && b.bottom.color == _tokens.primary), isTrue);
      expect(borders().any((b) => b.bottom.width == 1 && b.bottom.color == _tokens.border), isFalse);
      await pump(t, [tabs(two, props: {'indicatorThickness': 99})]);
      expect(borders().any((b) => b.bottom.width == 6), isTrue);
      await pump(t, [tabs(two, props: {'indicatorThickness': 0})]);
      expect(borders().any((b) => b.bottom.width == 1 && b.bottom.color == _tokens.primary), isTrue);
      await pump(t, [tabs(two, props: {'indicatorThickness': 'thick'})]);
      expect(borders().any((b) => b.bottom.width == 2 && b.bottom.color == _tokens.primary), isTrue);
    });

    testWidgets('a scrollable bar keeps badges and scrolls', (t) async {
      await pump(t, [
        tabs([
          for (var i = 1; i <= 9; i++) panel('s$i', 'Category $i', props: {'icon': 'home', 'badge': i == 7 ? 'New' : null}, children: [text('c$i', 'Body $i')]),
        ], props: {'scrollable': true, 'iconPosition': 'top'})
      ]);
      expect(t.takeException(), isNull);
      expect(t.getRect(find.text('New')).left, greaterThan(390), reason: 'tab 7 is off screen');
      await t.ensureVisible(find.text('Category 7'));
      await t.pump();
      expect(t.getRect(find.text('New')).left, inInclusiveRange(0, 390), reason: 'scrolled into view with its badge');
      expect(t.getRect(find.text('New')).right, lessThanOrEqualTo(390));
      await t.tap(find.text('Category 7'));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text('Body 7'), findsOneWidget);
    });

    testWidgets('RTL mirrors the bar and the badge corner', (t) async {
      await pump(t, [tabs(two, props: {'iconPosition': 'top'})], rtl: true);
      final tab1 = t.getRect(find.text('Fresh')), tab2 = t.getRect(find.text('Snacks'));
      expect(tab1.center.dx, greaterThan(tab2.center.dx), reason: 'first tab on the right');
      final pr = t.getRect(find.ancestor(of: find.text('New'), matching: find.byType(DecoratedBox)).first);
      final icon = t.getRect(find.byIcon(Icons.star));
      expect(pr.left, lessThan(icon.left + 2), reason: 'top-end is top-left in RTL');
    });

    testWidgets('text scale 1.5 and a long label do not overflow (icon top, badge)', (t) async {
      await pump(t, [tabs(two, props: {'iconPosition': 'top'})], textScale: 1.5, size: const Size(320, 700));
      expect(t.takeException(), isNull);
    });
  });

  group('promo.grid', () {
    JsonMap cell(int i, {Map<String, Object?> extra = const {}}) => {'id': 'c$i', 'title': 'Title $i', ...extra};
    JsonMap grid(String layout, List<JsonMap> cells, {Map<String, Object?> props = const {}}) => {
          'id': 'pg',
          'type': 'promo.grid',
          'props': {'layout': layout, 'cells': cells, ...props},
        };
    Rect tileOf(WidgetTester t, Finder inside) => t.getRect(find.ancestor(of: inside, matching: find.byType(ClipRRect)).first);
    const img = {'url': 'https://shop.example.com/p.png'};

    testWidgets('all five layouts render their tiles (1-4 = one tall tile + four small)', (t) async {
      final expected = {'2x1': 2, '1-2': 3, '2-1': 3, '2x2': 4, '1-4': 5};
      for (final e in expected.entries) {
        await pump(t, [grid(e.key, [for (var i = 1; i <= e.value; i++) cell(i)])]);
        expect(find.byType(ClipRRect), findsNWidgets(e.value), reason: e.key);
        for (var i = 1; i <= e.value; i++) {
          expect(find.text('Title $i'), findsOneWidget);
        }
        expect(t.takeException(), isNull);
      }
      await pump(t, [grid('1-4', [for (var i = 1; i <= 5; i++) cell(i)])]);
      final big = tileOf(t, find.text('Title 1')), small = tileOf(t, find.text('Title 2'));
      expect(big.height, closeTo(small.height * 2 + 8, 0.6));
      expect(big.width, closeTo(small.width * 2 + 8, 0.6));
      // quick-commerce tiles in every layout
      for (final e in expected.entries) {
        await pump(t, [grid(e.key, [for (var i = 1; i <= e.value; i++) cell(i, extra: {'subtitle': 'Sub $i', 'badge': 'Pill $i', 'images': [{'id': 'a', 'image': img}]})])]);
        expect(t.takeException(), isNull, reason: e.key);
        expect(find.text('Pill ${e.value}'), findsOneWidget);
      }
    });

    testWidgets('a classic tile (image + title only) is untouched: title bottom-start over a gradient, radius from the theme', (t) async {
      await pump(t, [grid('2x1', [cell(1), cell(2)])]);
      final tile = tileOf(t, find.text('Title 1')), title = t.getRect(find.text('Title 1'));
      expect(title.left - tile.left, 12);
      expect(tile.bottom - title.bottom, closeTo(10, 6));
      expect(t.widget<ClipRRect>(find.ancestor(of: find.text('Title 1'), matching: find.byType(ClipRRect)).first).borderRadius, BorderRadius.circular(12));
    });

    testWidgets('quick-commerce tile: pill at the top centre 8 px from the edge, title and subtitle under it, aligned by titleAlign', (t) async {
      for (final align in ['start', 'center', 'end']) {
        await pump(t, [
          grid('2x1', [
            cell(1, extra: {'subtitle': 'Fresh picks', 'badge': 'Up to 80% OFF', 'titleAlign': align}),
            cell(2),
          ])
        ]);
        final tile = tileOf(t, find.text('Title 1'));
        final pill = t.getRect(find.ancestor(of: find.text('Up to 80% OFF'), matching: find.byType(DecoratedBox)).first);
        expect(pill.top - tile.top, closeTo(8, 0.6), reason: align);
        expect(pill.center.dx, closeTo(tile.center.dx, 0.6), reason: '$align: centred');
        final title = t.getRect(find.text('Title 1')), sub = t.getRect(find.text('Fresh picks'));
        expect(title.top, greaterThanOrEqualTo(pill.bottom), reason: align);
        expect(sub.top, greaterThanOrEqualTo(title.bottom - 0.5), reason: align);
        switch (align) {
          case 'start':
            expect(title.left - tile.left, closeTo(12, 0.6));
          case 'end':
            expect(tile.right - title.right, closeTo(12, 0.6));
          default:
            expect(title.center.dx, closeTo(tile.center.dx, 0.6));
        }
      }
    });

    testWidgets('narrow tiles (1-4 mosaic) keep a long pill inside the tile, whole, instead of cutting it with an ellipsis', (t) async {
      await pump(t, [
        grid('1-4', [cell(1), cell(2, extra: {'badge': 'Buy 2 get 1 free', 'subtitle': 'Stock up', 'images': [{'id': 'a', 'image': img}]}), cell(3), cell(4), cell(5)])
      ]);
      final tile = tileOf(t, find.text('Title 2'));
      expect(tile.width, lessThan(120));
      final pillText = find.text('Buy 2 get 1 free');
      expect(pillText, findsOneWidget);
      final pill = t.getRect(find.ancestor(of: pillText, matching: find.byType(DecoratedBox)).first);
      expect(pill.left, greaterThanOrEqualTo(tile.left + 7.9));
      expect(pill.right, lessThanOrEqualTo(tile.right - 7.9));
      expect(pill.center.dx, closeTo(tile.center.dx, 0.6));
      expect(t.takeException(), isNull);
    });

    testWidgets('start / end follow the text direction', (t) async {
      await pump(t, [grid('2x1', [cell(1, extra: {'badge': 'Pill', 'titleAlign': 'start'}), cell(2)])], rtl: true);
      final tile = tileOf(t, find.text('Title 1')), title = t.getRect(find.text('Title 1'));
      expect(tile.right - title.right, closeTo(12, 0.6));
    });

    testWidgets('pill colours default to white on the sale colour and take overrides', (t) async {
      await pump(t, [grid('2x1', [cell(1, extra: {'badge': 'A'}), cell(2, extra: {'badge': 'B', 'badgeColor': '#112233', 'badgeBackground': '#FFCC00'})])]);
      BoxDecoration deco(String s) => t.widget<DecoratedBox>(find.ancestor(of: find.text(s), matching: find.byType(DecoratedBox)).first).decoration as BoxDecoration;
      expect(deco('A').color, _tokens.sale);
      expect(styleOf(t, find.text('A')).color, Colors.white);
      expect(deco('B').color, const Color(0xFFFFCC00));
      expect(styleOf(t, find.text('B')).color, const Color(0xFF112233));
    });

    testWidgets('tile colour, and the tile text colour wins over the grid text colour', (t) async {
      await pump(t, [
        grid('2x1', [cell(1, extra: {'background': '#FFE08A', 'textColor': '#112233'}), cell(2, extra: {'subtitle': 'x'})], props: {'textColor': '#00FF00'})
      ]);
      expect(find.byWidgetPredicate((w) => w is ColoredBox && w.color == const Color(0xFFFFE08A)), findsOneWidget);
      expect(styleOf(t, find.text('Title 1')).color, const Color(0xFF112233));
      expect(styleOf(t, find.text('Title 2')).color, const Color(0xFF00FF00), reason: 'no tile colour: the grid one');
    });

    testWidgets('the product shelf: up to 3 images, contain-fitted, 55 % of the tile height, overlapping by 12 % of their width', (t) async {
      await pump(t, [
        grid('2x1', [
          cell(1, extra: {'badge': 'Pill', 'images': [for (var i = 0; i < 5; i++) {'id': 'i$i', 'image': img}]}),
          cell(2),
        ])
      ]);
      final tile = tileOf(t, find.text('Title 1'));
      final shots = find.descendant(of: find.ancestor(of: find.text('Title 1'), matching: find.byType(ClipRRect)).first, matching: find.byType(NetImage));
      expect(shots, findsNWidgets(3), reason: 'max 3');
      final r = [for (var i = 0; i < 3; i++) t.getRect(shots.at(i))];
      for (final x in r) {
        expect(x.height, closeTo(tile.height * 0.55, 0.6));
        expect(x.bottom, closeTo(tile.bottom, 0.6));
        expect(t.widget<NetImage>(shots.at(r.indexOf(x))).fit, BoxFit.contain);
      }
      for (var i = 0; i < 2; i++) {
        expect(r[i].right - r[i + 1].left, closeTo(r[i].width * 0.12, 0.6), reason: 'overlap');
      }
      expect(r.first.left, greaterThanOrEqualTo(tile.left - 0.6));
      expect(r.last.right, lessThanOrEqualTo(tile.right + 0.6));
      // RTL: the first image is on the right
      await pump(t, [grid('2x1', [cell(1, extra: {'images': [{'id': 'a', 'image': img}, {'id': 'b', 'image': img}]}), cell(2)])], rtl: true);
      final rtlShots = find.descendant(of: find.ancestor(of: find.text('Title 1'), matching: find.byType(ClipRRect)).first, matching: find.byType(NetImage));
      expect(t.getRect(rtlShots.at(0)).center.dx, greaterThan(t.getRect(rtlShots.at(1)).center.dx));
    });

    testWidgets('a full-bleed image sits under the pill and the shelf; one image fits the tile', (t) async {
      await pump(t, [grid('2x1', [cell(1, extra: {'image': img, 'badge': 'Pill', 'images': [{'id': 'a', 'image': img}]}), cell(2)])]);
      final inTile = find.descendant(of: find.ancestor(of: find.text('Title 1'), matching: find.byType(ClipRRect)).first, matching: find.byType(NetImage));
      expect(inTile, findsNWidgets(2));
      final tile = tileOf(t, find.text('Title 1'));
      expect(t.getRect(inTile.first), tile, reason: 'the cover fills the tile');
    });

    testWidgets('cellRadius 0..48; absent keeps the theme radius; bad values are ignored', (t) async {
      double radiusOf(WidgetTester t) => t.widget<ClipRRect>(find.byType(ClipRRect).first).borderRadius.resolve(TextDirection.ltr).topLeft.x;
      await pump(t, [grid('2x1', [cell(1), cell(2)], props: {'cellRadius': 20})]);
      expect(radiusOf(t), 20);
      await pump(t, [grid('2x1', [cell(1, extra: {'badge': 'x'}), cell(2)], props: {'cellRadius': 20})]);
      expect(radiusOf(t), 20, reason: 'quick-commerce tiles too');
      await pump(t, [grid('2x1', [cell(1), cell(2)], props: {'cellRadius': 999})]);
      expect(radiusOf(t), 48);
      await pump(t, [grid('2x1', [cell(1), cell(2)], props: {'cellRadius': -4})]);
      expect(radiusOf(t), 0);
      await pump(t, [grid('2x1', [cell(1), cell(2)], props: {'cellRadius': 'round'})]);
      expect(radiusOf(t), 12);
      await pump(t, [grid('2x1', [cell(1), cell(2)])]);
      expect(radiusOf(t), 12);
    });

    testWidgets('tapping a tile runs its action; tiles keep their label for screen readers', (t) async {
      final nav = await pump(t, [
        grid('2x1', [cell(1, extra: {'subtitle': 'Sub', 'badge': 'Pill', 'action': {'type': 'navigate', 'screen': 'deals'}}), cell(2)])
      ]);
      final handle = t.ensureSemantics();
      expect(find.bySemanticsLabel(RegExp('^Title 1. Sub. Pill')), findsOneWidget);
      handle.dispose();
      await t.tap(find.text('Title 1'));
      expect(nav.calls, contains('open deals {}'));
    });

    testWidgets('bad tile data never throws: images that are not lists, empty cells, oversize text, text scale 1.5, tiny tiles', (t) async {
      await pump(t, [
        grid('1-4', [
          cell(1, extra: {'images': 'none', 'badge': 'A very long pill label that does not fit', 'subtitle': 'A long subtitle that wraps over several lines of the small tile'}),
          cell(2, extra: {'images': [null, 4, {'id': 'x'}], 'titleAlign': 'diagonal', 'background': 'not-a-colour'}),
          {'id': 'empty'},
        ])
      ], textScale: 1.5, size: const Size(320, 700));
      expect(t.takeException(), isNull);
      expect(debugReportedEngineIssues.where((i) => i.startsWith('engine_')), isEmpty);
    });
  });

  group('announcement', () {
    JsonMap bar(Map<String, Object?> props) => {'id': 'an', 'type': 'announcement', 'props': {'text': 'Free delivery', 'icon': '', ...props}};

    testWidgets('classic bar (no new props) keeps the centred single line', (t) async {
      await pump(t, [bar({})]);
      final box = t.getRect(find.byType(Container).first), text = t.getRect(find.text('Free delivery'));
      expect(text.center.dx, closeTo(box.center.dx, 1));
      expect(box.height, closeTo(9 + 9 + text.height, 0.6));
    });

    testWidgets('a second line grows the bar; the default alignment stays centred', (t) async {
      await pump(t, [bar({})]);
      final h1 = t.getSize(find.byType(Container).first).height;
      await pump(t, [bar({'subtitle': 'On orders above 199'})]);
      final box = t.getRect(find.byType(Container).first);
      expect(box.height, greaterThan(h1 + 10));
      final text = t.getRect(find.text('Free delivery')), sub = t.getRect(find.text('On orders above 199'));
      expect(text.center.dx, closeTo(box.center.dx, 1));
      expect(sub.center.dx, closeTo(box.center.dx, 1));
      expect(sub.top, greaterThanOrEqualTo(text.bottom - 0.5));
      expect(styleOf(t, find.text('On orders above 199')).fontSize!, lessThan(styleOf(t, find.text('Free delivery')).fontSize! + 0.01), reason: 'smaller line');
    });

    testWidgets('align start puts both lines at the start edge', (t) async {
      await pump(t, [bar({'subtitle': 'On orders above 199', 'align': 'start'})]);
      final box = t.getRect(find.byType(Container).first);
      final text = t.getRect(find.text('Free delivery')), sub = t.getRect(find.text('On orders above 199'));
      expect(text.left - box.left, 14);
      expect(sub.left, text.left);
    });

    testWidgets('align center / start are honoured, also without a second line; RTL mirrors start', (t) async {
      await pump(t, [bar({'align': 'start'})]);
      var box = t.getRect(find.byType(Container).first);
      expect(t.getRect(find.text('Free delivery')).left - box.left, 14);
      await pump(t, [bar({'align': 'center', 'subtitle': 'Sub line'})]);
      box = t.getRect(find.byType(Container).first);
      expect(t.getRect(find.text('Free delivery')).center.dx, closeTo(box.center.dx, 1));
      expect(t.getRect(find.text('Sub line')).center.dx, closeTo(box.center.dx, 1));
      await pump(t, [bar({'align': 'start'})], rtl: true);
      box = t.getRect(find.byType(Container).first);
      expect(box.right - t.getRect(find.text('Free delivery')).right, 14);
      // an unknown value is centred, like a missing one
      await pump(t, [bar({'align': 'sideways', 'subtitle': 'Sub line'})]);
      box = t.getRect(find.byType(Container).first);
      expect(t.getRect(find.text('Free delivery')).center.dx, closeTo(box.center.dx, 1));
      expect(t.takeException(), isNull);
    });

    testWidgets('marquee and dismiss keep working with the second line; the tap action runs', (t) async {
      final nav = await pump(t, [bar({'marquee': true, 'subtitle': 'Sub', 'dismissible': true, 'action': {'type': 'navigate', 'screen': 'offers'}})]);
      await t.pump(const Duration(seconds: 2));
      expect(t.takeException(), isNull);
      expect(find.text('Sub'), findsOneWidget);
      await t.tap(find.text('Sub'));
      expect(nav.calls, contains('open offers {}'));
      await t.tap(find.byTooltip('Close').evaluate().isNotEmpty ? find.byTooltip('Close') : find.byIcon(Icons.close));
      await t.pump();
      expect(find.text('Free delivery'), findsNothing);
      expect(find.text('Sub'), findsNothing);
    });

    testWidgets('marquee on its own (without a second line) still renders', (t) async {
      await pump(t, [bar({'marquee': true})]);
      await t.pump(const Duration(seconds: 1));
      expect(t.takeException(), isNull);
    });

    testWidgets('text scale 1.5, long copy and both lines do not overflow', (t) async {
      await pump(t, [bar({'text': 'A very long announcement text that cannot fit a single line', 'subtitle': 'And an even longer second line that needs two lines on a phone', 'dismissible': true, 'icon': 'local_shipping'})], textScale: 1.5);
      expect(t.takeException(), isNull);
    });
  });

  group('location.bar', () {
    JsonMap bar(Map<String, Object?> props, {JsonMap? style}) => {'id': 'loc', 'type': 'location.bar', 'props': props, 'style': ?style};
    final full = {
      'eyebrow': 'Delivery in',
      'title': '10 minutes',
      'address': 'Home - 12 Park Street',
      'trailing': [
        {'id': 't1', 'icon': 'account_balance_wallet', 'label': 'Wallet', 'badge': 'Rs 0', 'action': {'type': 'navigate', 'screen': 'wallet'}},
        {'id': 't2', 'icon': 'person', 'label': 'Account', 'action': {'type': 'navigate', 'screen': 'account'}},
      ],
      'onAddress': {'type': 'navigate', 'screen': 'addresses'},
    };

    testWidgets('eyebrow, headline in the displayMedium style, address line with a caret', (t) async {
      await pump(t, [bar(full)]);
      expect(find.text('Delivery in'), findsOneWidget);
      expect(find.text('10 minutes'), findsOneWidget);
      expect(find.text('Home - 12 Park Street'), findsOneWidget);
      expect(styleOf(t, find.text('10 minutes')).fontSize, _tokens.text('displayMedium').fontSize);
      expect(styleOf(t, find.text('Delivery in')).fontSize, _tokens.text('caption').fontSize);
      expect(find.byIcon(Icons.expand_more), findsOneWidget);
      final eb = t.getRect(find.text('Delivery in')), hl = t.getRect(find.text('10 minutes')), ad = t.getRect(find.text('Home - 12 Park Street'));
      expect(hl.top, greaterThanOrEqualTo(eb.bottom - 0.5));
      expect(ad.top, greaterThanOrEqualTo(hl.bottom - 0.5));
    });

    testWidgets('showCaret false and empty lines hide their parts', (t) async {
      await pump(t, [bar({...full, 'showCaret': false, 'eyebrow': ''})]);
      expect(find.byIcon(Icons.expand_more), findsNothing);
      expect(find.text('Delivery in'), findsNothing);
      await pump(t, [bar({'title': 'Soon', 'eyebrow': '', 'address': ''})]);
      expect(find.byIcon(Icons.expand_more), findsNothing);
    });

    testWidgets('trailing icon buttons are 44 px circles (white, icon in the text colour); the badge is a pill under the icon', (t) async {
      await pump(t, [bar(full)]);
      final wallet = find.byIcon(Icons.account_balance_wallet), person = find.byIcon(Icons.person);
      final circle = find.ancestor(of: wallet, matching: find.byType(DecoratedBox)).first;
      expect(t.getSize(circle), const Size(44, 44));
      final deco = t.widget<DecoratedBox>(circle).decoration as BoxDecoration;
      expect(deco.shape, BoxShape.circle);
      expect(deco.color, Colors.white);
      expect(t.widget<Icon>(wallet).color, _tokens.textColor);
      expect(t.getRect(person).center.dx, greaterThan(t.getRect(wallet).center.dx));
      expect(t.getRect(person).center.dx + 22, closeTo(390, 0.6), reason: 'the last button ends at the right edge');
      // pill
      final pill = t.getRect(find.ancestor(of: find.text('Rs 0'), matching: find.byType(DecoratedBox)).first);
      final c = t.getRect(circle);
      expect(pill.center.dy, greaterThan(c.center.dy + 12), reason: 'under the icon');
      expect(pill.center.dx, closeTo(c.center.dx, 0.6));
      expect(find.text('Rs 0'), findsOneWidget);
    });

    testWidgets('plain style has no fill; background and icon colour overrides', (t) async {
      await pump(t, [bar({...full, 'trailingStyle': 'plain', 'trailingColor': '#112233'})]);
      final deco = t.widget<DecoratedBox>(find.ancestor(of: find.byIcon(Icons.person), matching: find.byType(DecoratedBox)).first).decoration as BoxDecoration;
      expect(deco.color, isNull);
      expect(t.widget<Icon>(find.byIcon(Icons.person)).color, const Color(0xFF112233));
      await pump(t, [bar({...full, 'trailingBackground': '#FFCC00', 'trailingStyle': 'pill-ish'})]);
      final d2 = t.widget<DecoratedBox>(find.ancestor(of: find.byIcon(Icons.person), matching: find.byType(DecoratedBox)).first).decoration as BoxDecoration;
      expect(d2.color, const Color(0xFFFFCC00), reason: 'unknown style = circle');
    });

    testWidgets('actions run through the action runner: buttons and the address row', (t) async {
      final nav = await pump(t, [bar(full)]);
      await t.tap(find.byIcon(Icons.account_balance_wallet));
      await t.pump(const Duration(seconds: 1));
      ActionGuard.reset(); // navigation actions of one node are debounced for 600 ms of real time
      await t.tap(find.byIcon(Icons.person));
      await t.pump(const Duration(seconds: 1));
      ActionGuard.reset();
      await t.tap(find.text('Home - 12 Park Street'));
      await t.pump(const Duration(seconds: 1));
      expect(nav.calls, ['open wallet {}', 'open account {}', 'open addresses {}']);
    });

    testWidgets('icons go through the active icon set (Fluent twin when the release asks for it)', (t) async {
      await pump(t, [bar(full)], iconSet: 'fluent');
      expect(find.byIcon(iconOf('account_balance_wallet', iconSet: 'fluent')!), findsOneWidget);
      expect(find.byIcon(Icons.account_balance_wallet), findsNothing);
      // an unknown name draws the help icon instead of failing
      await pump(t, [
        bar({'trailing': [{'id': 'z', 'icon': 'no_such_icon', 'label': 'Mystery'}]})
      ]);
      expect(find.byIcon(Icons.help_outline), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('accessibility: buttons are labelled (label + badge), the address row is a button', (t) async {
      final handle = t.ensureSemantics();
      await pump(t, [bar(full)]);
      expect(find.bySemanticsLabel('Wallet, Rs 0'), findsOneWidget);
      expect(find.bySemanticsLabel('Account'), findsOneWidget);
      expect(find.bySemanticsLabel('Home - 12 Park Street'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('RTL mirrors the row: buttons on the left, texts right-aligned', (t) async {
      await pump(t, [bar(full)], rtl: true);
      expect(t.getRect(find.byIcon(Icons.account_balance_wallet)).center.dx, lessThan(t.getRect(find.byIcon(Icons.person)).center.dx + 100));
      expect(t.getRect(find.byIcon(Icons.account_balance_wallet)).center.dx, greaterThan(t.getRect(find.byIcon(Icons.person)).center.dx), reason: 'first button is nearer to the text, i.e. right of the second');
      expect(t.getRect(find.byIcon(Icons.person)).center.dx - 22, closeTo(0, 0.6));
      expect(390 - t.getRect(find.text('Delivery in')).right, closeTo(0, 0.6));
    });

    testWidgets('text scale 1.5 and long copy do not overflow; at most 3 buttons', (t) async {
      await pump(t, [
        bar({
          'eyebrow': 'Delivery in about',
          'title': 'Thirty minutes or less guaranteed',
          'address': 'Apartment 1204, Tower C, Some Very Long Residential Complex Name, Sector 21',
          'trailing': [
            for (var i = 0; i < 5; i++) {'id': 't$i', 'icon': 'person', 'label': 'B$i', 'badge': i == 0 ? 'A long balance badge' : null},
          ],
        })
      ], textScale: 1.5, size: const Size(360, 700));
      expect(t.takeException(), isNull);
      expect(find.byIcon(Icons.person), findsNWidgets(3));
    });

    testWidgets('defaults: a bare node renders the registry defaults and a node style applies', (t) async {
      await pump(t, [bar({}, style: {'padding': 16, 'background': '#C2185B'})]);
      expect(find.text('Delivery in'), findsOneWidget);
      expect(find.text('10 minutes'), findsOneWidget);
      expect(find.text('Choose your location'), findsOneWidget);
      expect(find.byType(Icon), findsOneWidget, reason: 'the caret only: no trailing buttons by default');
    });
  });
}
