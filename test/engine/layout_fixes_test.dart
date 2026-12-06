// Regression tests for the rendering-engine review findings (layout): scroller items, percent sizes, StyleBox
// normalisation, error containment, border insets, stack in a row, gradients, colours.
import 'package:appcanvas_app/engine/render/diagnostics.dart';
import 'package:appcanvas_app/engine/render/layout_parent.dart';
import 'package:appcanvas_app/engine/render/style_box.dart';
import 'package:appcanvas_app/engine/theme/theme_data.dart';
import 'package:appcanvas_app/engine/theme/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';

Map<String, dynamic> txt(String id, String t, {Map<String, dynamic>? style}) => {'id': id, 'type': 'text', 'props': {'text': t}, 'style': ?style};

void main() {
  setUp(() {
    resetEngineIssues();
  });

  Size sizeOfKey(WidgetTester t, String id) => t.getSize(find.byKey(ValueKey(id)));

  group('#1 horizontal scroller without itemWidth', () {
    final cases = <String, Map<String, dynamic>>{
      'column with aspectRatio': {'id': 'k', 'type': 'column', 'style': {'aspectRatio': 1.5, 'background': '#EEEEEE'}, 'children': [txt('kt', 'In a box')]},
      'carousel': {'id': 'k', 'type': 'carousel', 'props': {'aspectRatio': 2}, 'children': [txt('c1', 'Slide 1'), txt('c2', 'Slide 2')]},
      'video': {'id': 'k', 'type': 'video', 'props': {'url': 'https://example.com/v.mp4', 'aspectRatio': 1.6}},
      'image without size': {'id': 'k', 'type': 'image', 'props': {'src': ''}},
      'grid with cellAspectRatio': {'id': 'k', 'type': 'grid', 'props': {'columns': 2, 'cellAspectRatio': 1}, 'children': [txt('g1', 'A'), txt('g2', 'B')]},
      'stack of inset children': {'id': 'k', 'type': 'stack', 'children': [txt('s1', 'Pinned', style: {'inset': {'top': 4, 'start': 4}})]},
    };
    for (final e in cases.entries) {
      testWidgets('scroller item: ${e.key} gets a bounded natural width (no unbounded-constraint crash)', (t) async {
        await pumpNodes(t, [
          {'id': 'sc', 'type': 'scroller', 'props': {'gap': 8}, 'children': [e.value, txt('after', 'After')]},
        ]);
        await t.pump();
        expect(t.takeException(), isNull);
        expect(debugReportedEngineIssues.where((i) => i.startsWith('engine_layout_error')), isEmpty);
        final s = sizeOfKey(t, 'k');
        expect(s.width, greaterThan(0));
        expect(s.height, greaterThan(0));
        expect(s.width, lessThanOrEqualTo(390 * 0.8 + 0.01)); // the natural-width cap
        expect(find.text('After'), findsOneWidget);
      });
    }

    testWidgets('scroller items keep their natural width when it is smaller than the cap; itemWidth still fixes it', (t) async {
      await pumpNodes(t, [
        {'id': 'sc', 'type': 'scroller', 'children': [txt('a', 'Hi')]},
        {'id': 'sc2', 'type': 'scroller', 'props': {'itemWidth': 150}, 'children': [{'id': 'k2', 'type': 'carousel', 'children': [txt('c1', 'S')]}]},
      ]);
      expect(t.takeException(), isNull);
      expect(sizeOfKey(t, 'a').width, lessThan(60));
      expect(sizeOfKey(t, 'k2').width, 150);
      expect(sizeOfKey(t, 'k2').height, 75);
    });

    testWidgets('EngineAspectRatio with both axes unbounded uses the child intrinsic width, else the fallback', (t) async {
      await t.pumpWidget(const Directionality(
        textDirection: TextDirection.ltr,
        child: SingleChildScrollView(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              EngineAspectRatio(key: ValueKey('a'), aspectRatio: 2, child: SizedBox(width: 100)),
              EngineAspectRatio(key: ValueKey('b'), aspectRatio: 2, fallbackWidth: 80),
            ]),
          ),
        ),
      ));
      expect(t.takeException(), isNull);
      expect(sizeOfKey(t, 'a'), const Size(100, 50));
      expect(sizeOfKey(t, 'b'), const Size(80, 40));
    });
  });

  group('#2 percent sizes along a flex main axis', () {
    testWidgets('row{width:fill} > column{width:"50%"} is half the row', (t) async {
      await pumpNodes(t, [
        {'id': 'r', 'type': 'row', 'style': {'width': 'fill'}, 'children': [
          {'id': 'half', 'type': 'column', 'style': {'width': '50%', 'background': '#EEEEEE'}, 'children': [txt('h', 'Half')]},
        ]},
      ]);
      expect(t.takeException(), isNull);
      expect(sizeOfKey(t, 'half').width, closeTo(195, 0.01));
    });

    testWidgets('percentages that overflow with the gap shrink proportionally (CSS flex-shrink)', (t) async {
      await pumpNodes(t, [
        {'id': 'r', 'type': 'row', 'props': {'gap': 10}, 'style': {'width': 'fill'}, 'children': [
          {'id': 'p1', 'type': 'column', 'style': {'width': '50%'}, 'children': [txt('a', 'A')]},
          {'id': 'p2', 'type': 'column', 'style': {'width': '50%'}, 'children': [txt('b', 'B')]},
        ]},
      ]);
      expect(t.takeException(), isNull);
      expect(sizeOfKey(t, 'p1').width, closeTo(190, 0.01));
      expect(t.getRect(find.byKey(const ValueKey('p2'))).right, closeTo(390, 0.01));
    });

    testWidgets('percent height inside a column with a definite height', (t) async {
      await pumpNodes(t, [
        {'id': 'c', 'type': 'column', 'style': {'height': 200}, 'children': [
          {'id': 'q', 'type': 'column', 'style': {'height': '25%', 'background': '#EEEEEE'}, 'children': []},
        ]},
      ]);
      expect(t.takeException(), isNull);
      expect(sizeOfKey(t, 'q').height, closeTo(50, 0.01));
    });

    testWidgets('percent width in an unbounded row (scroller) is auto and does not crash', (t) async {
      await pumpNodes(t, [
        {'id': 'sc', 'type': 'scroller', 'children': [
          {'id': 'pc', 'type': 'column', 'style': {'width': '50%'}, 'children': [txt('a', 'Auto')]},
        ]},
      ]);
      expect(t.takeException(), isNull);
      expect(sizeOfKey(t, 'pc').width, greaterThan(0));
    });
  });

  group('#8 StyleBox normalisation and error containment', () {
    testWidgets('negative padding, min > max, negative width/blur do not throw', (t) async {
      await pumpNodes(t, [
        {'id': 'col', 'type': 'column', 'props': {'crossAlign': 'start'}, 'children': [txt('a', 'Odd', style: {
          'padding': -8,
          'minWidth': 200,
          'maxWidth': 100,
          'width': -5,
          'shadow': {'blur': -4, 'y': 2, 'color': '#000000'},
          'radius': -3,
        })]},
      ]);
      expect(t.takeException(), isNull);
      expect(find.text('Odd'), findsOneWidget);
      final w = sizeOfKey(t, 'a').width;
      expect(w, inInclusiveRange(100, 200));
    });

    testWidgets('negative margin pulls the box out like CSS (no assert)', (t) async {
      await pumpNodes(t, [
        {'id': 'c', 'type': 'column', 'props': {'gap': 0}, 'children': [
          txt('a', 'First'),
          txt('b', 'Second', style: {'margin': {'top': -10, 'start': -6}}),
        ]},
      ]);
      expect(t.takeException(), isNull);
      final first = t.getRect(find.text('First')), second = t.getRect(find.text('Second'));
      expect(second.top, closeTo(first.bottom - 10, 0.5));
      expect(second.left, closeTo(-6, 0.5));
    });

    testWidgets('a subtree whose layout throws renders nothing; siblings and the screen survive', (t) async {
      await t.pumpWidget(MaterialApp(
        theme: buildThemeData(AppTokens(kTheme, dark: false)),
        home: Column(children: [
          const StyleBox(style: {}, label: 'bad#1', child: _Throwing(key: ValueKey('bad'))),
          const Text('Sibling'),
        ]),
      ));
      expect(t.takeException(), isNull);
      expect(find.text('Sibling'), findsOneWidget);
      final boundary = t.renderObject<RenderLayoutErrorBoundary>(find.byType(LayoutErrorBoundary));
      expect(boundary.failed, isTrue);
      expect(boundary.size.height, 0);
    });
  });

  testWidgets('#9 borders inset the content per side (box-sizing: border-box)', (t) async {
    await pumpNodes(t, [
      {'id': 'outer', 'type': 'column', 'children': [
        {'id': 'c', 'type': 'column', 'style': {'border': {'width': 6, 'color': '#000000'}}, 'children': [txt('a', 'Inside')]},
        {'id': 'd', 'type': 'column', 'style': {'border': {'width': 4, 'color': '#000000', 'sides': ['start'], 'style': 'dashed'}, 'padding': 2}, 'children': [txt('b', 'Dashed')]},
      ]},
    ]);
    final box = t.getRect(find.byKey(const ValueKey('c')));
    expect(t.getRect(find.text('Inside')).left - box.left, 6);
    expect(t.getRect(find.text('Inside')).top - box.top, 6);
    final d = t.getRect(find.byKey(const ValueKey('d')));
    expect(t.getRect(find.text('Dashed')).left - d.left, 6);
    expect(t.getRect(find.text('Dashed')).top - d.top, 2);
  });

  testWidgets('#10 a stack with only inset children inside a row does not assert', (t) async {
    await pumpNodes(t, [
      {'id': 'r', 'type': 'row', 'children': [
        {'id': 'st', 'type': 'stack', 'children': [txt('p', 'Pin', style: {'inset': {'top': 0, 'start': 0}})]},
        txt('x', 'Next'),
      ]},
    ]);
    expect(t.takeException(), isNull);
    expect(sizeOfKey(t, 'st').height, 160);
    expect(find.text('Next'), findsOneWidget);
  });

  group('#16 designer parity: gradients and colours', () {
    test('linear-gradient angle follows CSS geometry on non-square boxes', () {
      // 90deg on a 200x100 box: the gradient line is horizontal and spans exactly the width
      final (b, e) = cssAngleFor(90, const Size(200, 100));
      expect(b.x, closeTo(-1, 1e-9));
      expect(e.x, closeTo(1, 1e-9));
      expect(e.y, closeTo(0, 1e-9));
      // 45deg on 200x100: line length = 200·sin45 + 100·cos45; corners get the end stops
      final (_, e45) = cssAngleFor(45, const Size(200, 100));
      final len = 200 * 0.7071067811865476 + 100 * 0.7071067811865476;
      expect(e45.x, closeTo(len * 0.7071067811865476 / 200, 1e-9));
      expect(e45.y, closeTo(-len * 0.7071067811865476 / 100, 1e-9));
    });

    test('radial gradient reaches the farthest corner (CSS circle)', () {
      expect(CssRadialGradient.radiusFor(const Size(100, 100)), closeTo(0.7071, 1e-3));
      expect(CssRadialGradient.radiusFor(const Size(200, 100)), closeTo(1.118, 1e-3));
    });

    test('colours: rgb()/rgba()/hsl()/hsla() and 3/4/6/8-digit hex', () {
      expect(parseHexColor('#F00'), const Color(0xFFFF0000));
      expect(parseHexColor('#F008'), const Color(0x88FF0000));
      expect(parseHexColor('#00FF00'), const Color(0xFF00FF00));
      expect(parseHexColor('#0000FF80'), const Color(0x800000FF));
      expect(parseHexColor('rgb(255, 0, 0)'), const Color(0xFFFF0000));
      expect(parseHexColor('rgba(0,0,255,0.5)')!.toARGB32(), 0x800000FF);
      expect(parseHexColor('rgb(0 128 0 / 50%)')!.toARGB32(), 0x80008000);
      expect(parseHexColor('hsl(0, 100%, 50%)')!.toARGB32(), 0xFFFF0000);
      expect(parseHexColor('hsla(240, 100%, 50%, 1)')!.toARGB32(), 0xFF0000FF);
      expect(parseHexColor('rgb(nope)'), isNull);
      final tokens = AppTokens(kTheme, dark: false);
      expect(tokens.tryColor('rgba(255,255,255,1)'), const Color(0xFFFFFFFF));
    });
  });
}

/// A render object whose layout always throws.
class _Throwing extends LeafRenderObjectWidget {
  const _Throwing({super.key});
  @override
  RenderObject createRenderObject(BuildContext context) => _RenderThrowing();
}

class _RenderThrowing extends RenderBox {
  @override
  void performLayout() => throw StateError('boom');
}
