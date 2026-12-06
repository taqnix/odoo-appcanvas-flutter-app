// info.rows (docs/PRODUCT_LAYOUTS.md §5): list / grid / chips of icon + text rows, icon styles and colour, dividers, tappable rows, RTL,
// large text and malformed input.
import 'package:appcanvas_app/core/json.dart';
import 'package:appcanvas_app/core/providers.dart';
import 'package:appcanvas_app/engine/contracts.dart';
import 'package:appcanvas_app/engine/icons.dart';
import 'package:appcanvas_app/engine/render/diagnostics.dart';
import 'package:appcanvas_app/engine/render/node_view.dart' show ActionGuard;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'actions_test.dart' show FakeAnalytics, FakeNav;
import 'harness.dart';

Future<FakeNav> pump(WidgetTester t, JsonMap props, {bool rtl = false, double textScale = 1, String iconSet = 'material', Size size = const Size(390, 844), bool dark = false, Map<String, Object?> vars = const {}, JsonMap style = const {}}) async {
  final nav = FakeNav();
  ActionGuard.reset();
  await t.pumpWidget(const SizedBox.shrink());
  await pumpNodes(
    t,
    [
      {'id': 'info', 'type': 'info.rows', 'props': props, if (style.isNotEmpty) 'style': style},
    ],
    rtl: rtl,
    textScale: textScale,
    iconSet: iconSet,
    size: size,
    dark: dark,
    vars: vars,
    overrides: [screenNavigatorProvider.overrideWithValue(nav), analyticsProvider.overrideWithValue(FakeAnalytics())],
  );
  return nav;
}

JsonMap row(String id, String icon, String title, {String? subtitle, JsonMap? action}) => {'id': id, 'icon': icon, 'title': title, 'subtitle': ?subtitle, 'action': ?action};

final items = [
  row('i1', 'local_shipping', 'Free delivery over \$50', subtitle: 'Arrives in 2-4 days'),
  row('i2', 'autorenew', 'Free 30-day returns', subtitle: 'No questions asked', action: {'type': 'navigate', 'screen': 'returns'}),
  row('i3', 'verified_user', 'Secure checkout', subtitle: 'Your payment details stay private'),
];

const _primary = Color(0xFF2F6BFF);

void main() {
  setUp(resetEngineIssues);

  group('list', () {
    testWidgets('icon + title + subtitle per row, a chevron only on rows with an action; the default look is plain icons', (t) async {
      await pump(t, {'items': items});
      for (final s in ['Free delivery over \$50', 'Arrives in 2-4 days', 'Free 30-day returns', 'No questions asked', 'Secure checkout']) {
        expect(find.text(s), findsOneWidget, reason: s);
      }
      // bare icons in the primary colour
      expect(t.widget<Icon>(find.byIcon(iconOf('local_shipping')!)).color, _primary);
      expect(find.byIcon(Icons.chevron_right), findsOneWidget);
      // the title is above its subtitle; rows are stacked
      expect(t.getTopLeft(find.text('Arrives in 2-4 days')).dy, greaterThan(t.getBottomLeft(find.text('Free delivery over \$50')).dy - 1));
      expect(t.getTopLeft(find.text('Free 30-day returns')).dy, greaterThan(t.getBottomLeft(find.text('Arrives in 2-4 days')).dy));
      // title weight 600, subtitle muted
      expect(t.widget<Text>(find.text('Free delivery over \$50')).style!.fontWeight, FontWeight.w600);
      expect(t.widget<Text>(find.text('Arrives in 2-4 days')).style!.color, const Color(0xFF6B7280));
    });

    testWidgets('dividers: a 1 px line above every row but the first; dividers false removes them', (t) async {
      await pump(t, {'items': items});
      Iterable<Container> lined() => t.widgetList<Container>(find.byType(Container)).where((c) => c.decoration is BoxDecoration && (c.decoration! as BoxDecoration).border != null);
      expect(lined().length, 2);
      final border = (lined().first.decoration! as BoxDecoration).border! as Border;
      expect(border.top.width, 1);
      expect(border.top.color, const Color(0xFFE3E6EB));
      await pump(t, {'items': items, 'dividers': false});
      expect(lined(), isEmpty);
    });

    testWidgets('icon styles: plain, circle and rounded square (the icon colour at 14 % behind it); iconColor recolours', (t) async {
      for (final style in ['circle', 'rounded']) {
        await pump(t, {'items': items, 'iconStyle': style, 'iconColor': '#E11D48'});
        final box = t.widgetList<Container>(find.byType(Container)).firstWhere((c) => c.constraints?.maxWidth == 40 && c.decoration is BoxDecoration);
        final deco = box.decoration! as BoxDecoration;
        expect(deco.shape, style == 'circle' ? BoxShape.circle : BoxShape.rectangle, reason: style);
        expect(deco.color!.a, closeTo(0.14, 0.004), reason: style);
        expect(deco.color!.withValues(alpha: 1), const Color(0xFFE11D48), reason: style);
        expect(t.widget<Icon>(find.byIcon(iconOf('local_shipping')!)).color, const Color(0xFFE11D48));
        expect(t.getSize(find.byWidget(box)), const Size(40, 40));
      }
      // an unknown icon style is plain
      await pump(t, {'items': items, 'iconStyle': 'hexagon'});
      expect(t.widgetList<Container>(find.byType(Container)).where((c) => c.constraints?.maxWidth == 40 && c.decoration is BoxDecoration), isEmpty);
    });

    testWidgets('a row with an action is tappable and runs it; the others do nothing', (t) async {
      final nav = await pump(t, {'items': items});
      await t.tap(find.text('Free 30-day returns'));
      await t.pump();
      expect(nav.calls.single, startsWith('open returns'));
      await t.tap(find.text('Secure checkout'));
      await t.pump();
      expect(nav.calls, hasLength(1));
      // semantics: a button with the title and subtitle
      final handle = t.ensureSemantics();
      expect(find.bySemanticsLabel('Free 30-day returns, No questions asked'), findsOneWidget);
      expect(t.getSemantics(find.bySemanticsLabel('Free 30-day returns, No questions asked')), matchesSemantics(label: 'Free 30-day returns, No questions asked', isButton: true, hasTapAction: true));
      handle.dispose();
    });

    testWidgets('titles and subtitles are translatable and bindable', (t) async {
      await pump(t, {
        'items': [
          {'id': 'a', 'icon': 'person', 'title': {'en': 'Hello {{user.name}}', 'ar': 'مرحبا {{user.name}}'}, 'subtitle': {'en': 'Welcome back', 'ar': 'أهلا'}},
        ],
      }, vars: {'user': {'name': 'Ann'}});
      expect(find.text('Hello Ann'), findsOneWidget);
      expect(find.text('Welcome back'), findsOneWidget);
    });

    testWidgets('RTL: icons and text start on the right, the chevron points left and sits at the left end', (t) async {
      await pump(t, {'items': items}, rtl: true);
      expect(t.getTopRight(find.text('Free delivery over \$50')).dx, lessThan(390 - 28 - 12 + 1));
      expect(t.getCenter(find.byIcon(iconOf('local_shipping')!)).dx, greaterThan(390 - 40));
      final chevron = t.widget<Icon>(find.byIcon(Icons.chevron_right));
      expect(chevron.icon!.matchTextDirection, isTrue);
      expect(t.getCenter(find.byIcon(Icons.chevron_right)).dx, lessThan(40));
    });

    testWidgets('text scale 1.5 wraps instead of overflowing', (t) async {
      for (final style in ['plain', 'circle']) {
        await pump(t, {'items': items, 'iconStyle': style}, textScale: 1.5, size: const Size(320, 700));
        expect(t.takeException(), isNull, reason: style);
      }
    });
  });

  group('grid', () {
    testWidgets('cards on surface-alt, radius md, padding 12: the icon on top, then the title and the subtitle; two columns by default', (t) async {
      await pump(t, {'items': items, 'layout': 'grid'});
      final cards = find.byWidgetPredicate((w) => w is Ink);
      expect(cards, findsNWidgets(3));
      final first = t.getRect(find.byType(Ink).first);
      final second = t.getRect(find.byType(Ink).at(1));
      final third = t.getRect(find.byType(Ink).at(2));
      expect(first.width, closeTo((390 - 8) / 2, 0.01));
      expect(second.left, closeTo(first.right + 8, 0.01));
      expect(third.top, closeTo(first.bottom + 8, 0.01));
      expect(first.height, second.height, reason: 'cards of a row are as tall as the tallest');
      final deco = t.widget<Ink>(find.byType(Ink).first).decoration! as BoxDecoration;
      expect(deco.color, const Color(0xFFECEEF2));
      expect(deco.borderRadius, BorderRadius.circular(12));
      final icon = t.getRect(find.byIcon(iconOf('local_shipping')!));
      final title = t.getRect(find.text('Free delivery over \$50'));
      final sub = t.getRect(find.text('Arrives in 2-4 days'));
      expect(icon.left, closeTo(first.left + 12, 1.5));
      expect(icon.top, closeTo(first.top + 12, 2));
      expect(title.top, greaterThan(icon.bottom));
      expect(sub.top, greaterThanOrEqualTo(title.bottom - 0.5));
      // no chevron in a grid
      expect(find.byIcon(Icons.chevron_right), findsNothing);
    });

    testWidgets('columns 2..4 (anything else is clamped / 2); a short last row keeps the cell width', (t) async {
      final many = [for (var i = 0; i < 5; i++) row('r$i', 'star', 'Row $i')];
      for (final (columns, expected) in [(2, 2), (3, 3), (4, 4), (9, 4), (1, 2), (0, 2), ('x', 2), (double.nan, 2)]) {
        await pump(t, {'items': many, 'layout': 'grid', 'columns': columns, 'iconStyle': 'plain'});
        final cells = t.widgetList(find.byType(Ink)).length;
        final width = t.getRect(find.byType(Ink).first).width;
        expect(cells, 5);
        expect(width, closeTo((390 - 8.0 * (expected - 1)) / expected, 0.01), reason: 'columns: $columns');
        expect(t.takeException(), isNull);
      }
    });

    testWidgets('a card with an action runs it; circle / rounded icon containers; RTL mirrors the columns', (t) async {
      final nav = await pump(t, {'items': items, 'layout': 'grid', 'iconStyle': 'rounded'}, rtl: true);
      expect(t.getRect(find.byType(Ink).first).right, closeTo(390, 0.01));
      await t.tap(find.text('Free 30-day returns'));
      await t.pump();
      expect(nav.calls.single, startsWith('open returns'));
      expect(t.widgetList<Container>(find.byType(Container)).where((c) => c.constraints?.maxWidth == 40).length, 3);
    });

    testWidgets('text scale 1.5 in four columns on a narrow screen does not overflow', (t) async {
      await pump(t, {'items': [for (var i = 0; i < 4; i++) row('r$i', 'verified_user', 'Secure checkout with a long title', subtitle: 'Your payment details stay private')], 'layout': 'grid', 'columns': 4}, textScale: 1.5, size: const Size(320, 800));
      expect(t.takeException(), isNull);
    });
  });

  group('chips', () {
    testWidgets('wrapping pills with the icon and the title only (no subtitle)', (t) async {
      await pump(t, {'items': items, 'layout': 'chips'});
      expect(find.text('Arrives in 2-4 days'), findsNothing);
      expect(find.text('Free 30-day returns'), findsOneWidget);
      final pills = find.byType(Ink);
      expect(pills, findsNWidgets(3));
      final deco = t.widget<Ink>(pills.first).decoration! as BoxDecoration;
      expect(deco.borderRadius, BorderRadius.circular(999));
      expect(deco.color, const Color(0xFFECEEF2));
      expect(t.getSize(find.byIcon(iconOf('local_shipping')!)).width, 18);
      // they wrap: three long pills do not fit one 390 px line
      await pump(t, {'items': [for (var i = 0; i < 4; i++) row('r$i', 'star', 'A fairly long chip title $i')], 'layout': 'chips'});
      final tops = {for (var i = 0; i < 4; i++) t.getTopLeft(find.byType(Ink).at(i)).dy.round()};
      expect(tops.length, greaterThan(1));
    });

    testWidgets('a chip with an action runs it; RTL starts at the right; large text wraps long titles', (t) async {
      final nav = await pump(t, {'items': items, 'layout': 'chips'}, rtl: true, textScale: 1.5, size: const Size(320, 700));
      expect(t.getRect(find.byType(Ink).first).right, closeTo(320, 0.01));
      await t.tap(find.text('Free 30-day returns'));
      await t.pump();
      expect(nav.calls.single, startsWith('open returns'));
      expect(t.takeException(), isNull);
    });
  });

  group('robustness', () {
    testWidgets('1..8 rows are used; non-maps, rows without a title and an icon, and extra rows are dropped', (t) async {
      await pump(t, {
        'items': [
          for (var i = 0; i < 10; i++) row('r$i', 'star', 'Row $i'),
        ],
      });
      expect(find.textContaining('Row '), findsNWidgets(8));
      await pump(t, {
        'items': [
          'junk',
          null,
          7,
          {'id': 'empty'},
          {'id': 'blank', 'title': '   '},
          {'id': 'iconOnly', 'icon': 'star'},
          {'id': 'ok', 'title': 'Kept'},
        ],
      });
      expect(find.text('Kept'), findsOneWidget);
      expect(find.byIcon(iconOf('star')!), findsOneWidget);
      expect(t.takeException(), isNull);
      // nothing to show = nothing drawn
      await pump(t, {'items': <Object?>[]});
      expect(find.byType(Icon), findsNothing);
      expect(find.byType(Text), findsNothing);
      expect(t.takeException(), isNull);
      await pump(t, {'items': 'not a list', 'layout': 42, 'columns': {}, 'iconStyle': [], 'iconColor': 7});
      expect(t.takeException(), isNull);
    });

    testWidgets('an unknown layout is the list; unknown icon names draw the help icon of the set', (t) async {
      await pump(t, {'items': [row('a', 'no_such_icon_name', 'Mystery')], 'layout': 'carousel'});
      expect(find.text('Mystery'), findsOneWidget);
      expect(find.byIcon(Icons.help_outline), findsOneWidget);
      await pump(t, {'items': [row('a', 'no_such_icon_name', 'Mystery')]}, iconSet: 'fluent');
      expect(find.byIcon(Icons.help_outline), findsNothing);
      expect(t.takeException(), isNull);
    });

    testWidgets('the Fluent icon set redraws the icons', (t) async {
      await pump(t, {'items': items}, iconSet: 'fluent');
      expect(find.byIcon(iconOf('local_shipping', iconSet: 'fluent')!), findsOneWidget);
      expect(find.byIcon(iconOf('local_shipping')!), findsNothing);
    });

    testWidgets('node style wraps it like every block; dark mode keeps the text readable', (t) async {
      await pump(t, {'items': items}, style: {'padding': 16, 'background': '#FFF1F2', 'radius': 12}, dark: true);
      expect(find.text('Secure checkout'), findsOneWidget);
      expect(t.takeException(), isNull);
      expect(t.getTopLeft(find.byIcon(iconOf('local_shipping')!)).dx, greaterThanOrEqualTo(16));
    });
  });
}
