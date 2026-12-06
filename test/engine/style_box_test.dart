import 'package:appcanvas_app/engine/render/layout_parent.dart';
import 'package:appcanvas_app/engine/render/style_box.dart';
import 'package:appcanvas_app/engine/theme/theme_data.dart';
import 'package:appcanvas_app/engine/theme/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';

const _key = Key('box');

Future<void> pumpBox(WidgetTester tester, Map<String, dynamic> style, {LayoutAxis axis = LayoutAxis.v, TextDirection dir = TextDirection.ltr, Widget? sibling}) async {
  final tokens = AppTokens(kTheme, dark: false);
  final box = StyleBox(style: style, child: const SizedBox(key: _key, width: 20, height: 20));
  Widget parent;
  switch (axis) {
    case LayoutAxis.h:
      parent = LayoutParent(axis: axis, child: EngineFlex(direction: Axis.horizontal, children: [box, ?sibling]));
    case LayoutAxis.stack:
      parent = LayoutParent(axis: axis, child: SizedBox(width: 300, height: 300, child: Stack(children: [box])));
    default:
      parent = LayoutParent(axis: axis, child: EngineFlex(direction: Axis.vertical, mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [box]));
  }
  await tester.pumpWidget(MaterialApp(
    theme: buildThemeData(tokens),
    home: Directionality(textDirection: dir, child: Align(alignment: Alignment.topLeft, child: SizedBox(width: 300, child: parent))),
  ));
}

Rect rectOf(WidgetTester t) => t.getRect(find.byKey(_key));

void main() {
  testWidgets('padding and margin use logical sides and spacing tokens', (t) async {
    await pumpBox(t, {'margin': {'start': r'$md'}, 'padding': {'start': 4, 'top': r'$sm'}});
    expect(rectOf(t).left, 16 + 4);
    expect(rectOf(t).top, 8);
    await pumpBox(t, {'margin': {'start': r'$md'}, 'padding': {'start': 4}}, dir: TextDirection.rtl);
    expect(rectOf(t).right, 300 - 20);
  });

  testWidgets('width fill stretches in a column; percent is a fraction', (t) async {
    await pumpBox(t, {'width': 'fill'});
    expect(rectOf(t).width, 300);
    await pumpBox(t, {'width': '50%'});
    expect(rectOf(t).width, 150);
    await pumpBox(t, {'width': 120, 'height': 40});
    expect(rectOf(t).size, const Size(120, 40));
  });

  testWidgets('width fill / flex inside a row is Expanded', (t) async {
    await pumpBox(t, {'width': 'fill'}, axis: LayoutAxis.h, sibling: const SizedBox(width: 100, height: 10));
    expect(rectOf(t).width, 200);
    expect(find.byType(Expanded), findsOneWidget);
  });

  testWidgets('flex in an unbounded row degrades to the natural size', (t) async {
    final tokens = AppTokens(kTheme, dark: false);
    await t.pumpWidget(MaterialApp(
      theme: buildThemeData(tokens),
      home: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: LayoutParent(axis: LayoutAxis.h, child: EngineFlex(direction: Axis.horizontal, children: const [StyleBox(style: {'flex': 1}, child: SizedBox(key: _key, width: 30, height: 10))])),
      ),
    ));
    expect(t.takeException(), isNull);
    expect(rectOf(t).width, 30);
  });

  testWidgets('alignSelf center in a column', (t) async {
    await pumpBox(t, {'alignSelf': 'center'});
    expect(rectOf(t).center.dx, 150);
    await pumpBox(t, {'alignSelf': 'end'}, dir: TextDirection.rtl);
    expect(rectOf(t).left, 0);
  });

  testWidgets('inset positions inside a stack (logical)', (t) async {
    await pumpBox(t, {'inset': {'top': 10, 'start': 30}}, axis: LayoutAxis.stack);
    expect(rectOf(t).topLeft, const Offset(30, 10));
    expect(find.byType(PositionedDirectional), findsOneWidget);
    await pumpBox(t, {'inset': {'top': 10, 'start': 30}}, axis: LayoutAxis.stack, dir: TextDirection.rtl);
    expect(rectOf(t).right, 300 - 30);
  });

  testWidgets('decoration: colour token, radius, border sides, shadow, gradient', (t) async {
    await pumpBox(t, {'background': r'$primary', 'radius': r'$md', 'shadow': 'sm', 'border': {'width': 2, 'color': '#FF0000', 'sides': ['top', 'start']}});
    final deco = t.widget<DecoratedBox>(find.byType(DecoratedBox).first).decoration as BoxDecoration;
    expect(deco.color, const Color(0xFF2F6BFF));
    expect(deco.borderRadius, BorderRadiusDirectional.circular(12));
    expect(deco.boxShadow, isNotEmpty);
    final border = deco.border! as BorderDirectional;
    expect(border.top.width, 2);
    expect(border.start.color, const Color(0xFFFF0000));
    expect(border.bottom, BorderSide.none);
    await pumpBox(t, {'background': {'gradient': {'type': 'linear', 'angle': 90, 'stops': [{'color': '#000000', 'at': 0}, {'color': '#FFFFFF', 'at': 1}]}}});
    final g = (t.widget<DecoratedBox>(find.byType(DecoratedBox).first).decoration as BoxDecoration).gradient! as LinearGradient;
    expect(g.begin, const Alignment(-1, 0.0000000000000000612323399573676604));
    expect(g.colors.length, 2);
  });

  testWidgets('per-corner radius is logical; clip and opacity', (t) async {
    await pumpBox(t, {'radius': {'tl': 8, 'br': 4}, 'clip': true, 'opacity': 0.5});
    final clip = t.widget<ClipRRect>(find.byType(ClipRRect));
    expect(clip.borderRadius, const BorderRadiusDirectional.only(topStart: Radius.circular(8), bottomEnd: Radius.circular(4)));
    expect(t.widget<Opacity>(find.byType(Opacity)).opacity, 0.5);
  });

  testWidgets('opacity applies to the whole box: background, border and shadow included (CSS behaviour)', (t) async {
    await pumpBox(t, {'background': '#FF0000', 'border': {'width': 1, 'color': '#000000'}, 'shadow': 'sm', 'opacity': 0.4, 'padding': 4});
    final op = find.byType(Opacity);
    expect(t.widget<Opacity>(op).opacity, 0.4);
    // the decoration is INSIDE the opacity layer
    expect(find.descendant(of: op, matching: find.byType(DecoratedBox)), findsOneWidget);
    expect(find.ancestor(of: find.byType(DecoratedBox), matching: op), findsOneWidget);
  });

  testWidgets('aspect ratio and min/max', (t) async {
    await pumpBox(t, {'width': 'fill', 'aspectRatio': 2});
    expect(rectOf(t).size, const Size(300, 150));
    await pumpBox(t, {'minWidth': 80, 'maxHeight': 10});
    expect(rectOf(t).width, 80);
    expect(rectOf(t).height, 10);
  });

  test('hex colours with alpha are CSS order (#RRGGBBAA)', () {
    expect(parseHexColor('#00000055'), const Color(0x55000000));
    expect(parseHexColor('#fff'), const Color(0xFFFFFFFF));
    expect(parseHexColor('nope'), isNull);
  });
}
