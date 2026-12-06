// style.edge (docs/QUICKCOMMERCE.md §1): the pure geometry (point by point), parsing / clamping, the clipper and the style box.
import 'package:appcanvas_app/engine/render/edge_path.dart';
import 'package:appcanvas_app/engine/render/layout_parent.dart';
import 'package:appcanvas_app/engine/render/style_box.dart';
import 'package:appcanvas_app/engine/theme/theme_data.dart';
import 'package:appcanvas_app/engine/theme/tokens.dart';
import 'package:flutter/gestures.dart' show HitTestResult;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';

const _box = Size(100, 60);

Path _bottom(EdgeShapeKind k, {double size = 12, double? step, bool invert = false, TextDirection dir = TextDirection.ltr}) =>
    edgePath(_box, Edges(bottom: EdgeSpec(k, size: size, step: step, invert: invert)), dir);

void _in(Path p, double x, double y) => expect(p.contains(Offset(x, y)), isTrue, reason: 'expected ($x, $y) inside');
void _out(Path p, double x, double y) => expect(p.contains(Offset(x, y)), isFalse, reason: 'expected ($x, $y) outside');

void main() {
  group('scallop (bottom edge, size 12, step 24, box 100 x 60)', () {
    test('bumps bulge outward: tips at the box edge, valleys 12 px above it; first period starts at the start side', () {
      final p = _bottom(EdgeShapeKind.scallop, step: 24);
      // tips (period centres 12, 36, 60, 84): inside to the very edge
      for (final x in [12.0, 36.0, 60.0, 84.0]) {
        _in(p, x, 59.5);
      }
      // valleys (period boundaries 0, 24, 48, 72, 96): cut 12 px deep
      for (final x in [0.5, 24.0, 48.0, 72.0, 96.0]) {
        _out(p, x, 55);
        _in(p, x, 46);
      }
      // the arc is an ellipse: halfway up a bump, x = 6 (u = -0.5): boundary at 60 - 12 * (1 - sqrt(.75)) = 58.4
      _in(p, 6, 58);
      _out(p, 6, 59.2);
      // the rest of the box is untouched
      _in(p, 50, 1);
      _in(p, 0.1, 30);
      _in(p, 99.9, 30);
    });

    test('the last bump is cropped at the box edge', () {
      final p = _bottom(EdgeShapeKind.scallop, step: 24);
      // x = 100 is 4 px into a period (u = -0.667): boundary at 60 - 12 * (1 - 0.745) = 56.9
      _in(p, 99.5, 55);
      _out(p, 99.5, 58.5);
    });

    test('invert bites the arcs into the box (ticket / stamp edge)', () {
      final p = _bottom(EdgeShapeKind.scallop, step: 24, invert: true);
      for (final x in [12.0, 36.0, 60.0, 84.0]) {
        _out(p, x, 55); // bite centres, 12 px deep
        _in(p, x, 46);
      }
      for (final x in [24.0, 48.0, 72.0]) {
        _in(p, x, 59.5); // cusps reach the box edge
      }
      _out(p, 0.3, 59.5); // right next to a cusp the bite is already steep
    });

    test('default step is 2 x size', () {
      final p = _bottom(EdgeShapeKind.scallop); // size 12 -> step 24
      _in(p, 12, 59.5);
      _out(p, 24, 55);
    });

    test('top edge mirrors it vertically, start / end rotate it (the along-axis runs from the top)', () {
      final top = edgePath(_box, const Edges(top: EdgeSpec(EdgeShapeKind.scallop, step: 24)), TextDirection.ltr);
      _in(top, 12, 0.5);
      _out(top, 24, 5);
      _in(top, 24, 14);
      final start = edgePath(_box, const Edges(start: EdgeSpec(EdgeShapeKind.scallop, step: 24)), TextDirection.ltr);
      _in(start, 0.5, 12); // tip
      _out(start, 5, 24); // valley 12 px deep
      _in(start, 14, 24);
      final end = edgePath(_box, const Edges(end: EdgeSpec(EdgeShapeKind.scallop, step: 24)), TextDirection.ltr);
      _in(end, 99.5, 12);
      _out(end, 95, 24);
    });
  });

  group('wave', () {
    test('sine of amplitude size/2 and wavelength step, centred on h - size/2; default step 4 x size', () {
      final p = _bottom(EdgeShapeKind.wave); // step 48
      _in(p, 12, 59.5); // crest (sin = 1)
      _out(p, 36, 50); // trough: boundary at 48
      _in(p, 36, 47);
      _in(p, 0.2, 53); // centre line at x = 0 (54)
      _out(p, 0.2, 55);
      _in(p, 24, 53.5);
      _out(p, 24, 55);
    });

    test('invert flips the phase', () {
      final p = _bottom(EdgeShapeKind.wave, invert: true);
      _out(p, 12, 50);
      _in(p, 12, 47);
      _in(p, 36, 59.5);
    });
  });

  group('zigzag', () {
    test('triangle wave of amplitude size and period step', () {
      final p = _bottom(EdgeShapeKind.zigzag, step: 24);
      _in(p, 12, 59.5); // tip
      _out(p, 0.3, 50); // valley at x = 0
      _out(p, 6, 56); // the flank: boundary at 54
      _in(p, 6, 52);
      _out(p, 24, 50);
      _in(p, 18, 52);
      _out(p, 18, 56);
    });

    test('invert flips the phase', () {
      final p = _bottom(EdgeShapeKind.zigzag, step: 24, invert: true);
      _in(p, 0.3, 59);
      _out(p, 12, 50);
      _in(p, 24, 59);
    });
  });

  group('curve', () {
    test('one elliptical arc: sides at h - size, centre at h (convex)', () {
      final p = _bottom(EdgeShapeKind.curve);
      _in(p, 50, 59.5);
      _out(p, 2, 52); // boundary at x = 2 is 51.4
      _in(p, 2, 50);
      _out(p, 98, 52);
      _in(p, 25, 57); // u = -0.5: boundary at 60 - 12 * (1 - 0.866) = 58.4
      _out(p, 25, 59.2);
    });

    test('invert: a concave bowl (centre at h - size, sides at h)', () {
      final p = _bottom(EdgeShapeKind.curve, invert: true);
      _out(p, 50, 52);
      _in(p, 50, 46);
      _in(p, 1, 55);
      _out(p, 1, 59.5);
      _in(p, 99, 55);
    });
  });

  group('slant', () {
    test('straight diagonal from h - size at the start side to h at the end side', () {
      final p = _bottom(EdgeShapeKind.slant);
      _out(p, 1, 52);
      _in(p, 1, 47);
      _in(p, 99, 58);
      _in(p, 50, 53);
      _out(p, 50, 55);
    });

    test('invert flips the direction', () {
      final p = _bottom(EdgeShapeKind.slant, invert: true);
      _in(p, 1, 59);
      _out(p, 99, 52);
      _out(p, 50, 55);
    });
  });

  group('notch', () {
    test('one half-disc of radius size cut out of the middle of the side; step and invert are ignored', () {
      for (final p in [_bottom(EdgeShapeKind.notch), _bottom(EdgeShapeKind.notch, step: 20, invert: true)]) {
        _out(p, 50, 55);
        _out(p, 60, 58); // 10.2 from the centre
        _in(p, 65, 58); // 15.1
        _in(p, 50, 45); // 15 above
        _in(p, 30, 59);
      }
      final top = edgePath(_box, const Edges(top: EdgeSpec(EdgeShapeKind.notch)), TextDirection.ltr);
      _out(top, 50, 5);
      _in(top, 50, 15);
      final start = edgePath(_box, const Edges(start: EdgeSpec(EdgeShapeKind.notch)), TextDirection.ltr);
      _out(start, 3, 30);
      _in(start, 20, 30);
      final end = edgePath(_box, const Edges(end: EdgeSpec(EdgeShapeKind.notch, size: 20)), TextDirection.ltr);
      _out(end, 85, 30);
      _in(end, 70, 30);
    });
  });

  group('sides and direction', () {
    test('a ticket: notches at start and end, scalloped top and bottom; corners keep their place', () {
      final p = edgePath(
        const Size(200, 80),
        const Edges(
          start: EdgeSpec(EdgeShapeKind.notch, size: 10),
          end: EdgeSpec(EdgeShapeKind.notch, size: 10),
          top: EdgeSpec(EdgeShapeKind.scallop, size: 6, step: 12, invert: true),
        ),
        TextDirection.ltr,
      );
      _out(p, 2, 40);
      _out(p, 198, 40);
      _in(p, 20, 40);
      _out(p, 6, 1); // the first bite of the top edge is centred at x = 6
      _in(p, 12, 0.5); // cusp
      _in(p, 100, 79);
    });

    test('RTL mirrors the whole shape: the first period starts at the right edge', () {
      final ltr = _bottom(EdgeShapeKind.scallop, step: 24);
      final rtl = _bottom(EdgeShapeKind.scallop, step: 24, dir: TextDirection.rtl);
      for (final x in [3.0, 16.0, 28.0, 44.0, 70.0, 96.5]) {
        for (final y in [47.0, 52.0, 56.0, 59.0]) {
          expect(rtl.contains(Offset(100 - x, y)), ltr.contains(Offset(x, y)), reason: 'mirror of ($x, $y)');
        }
      }
      _out(rtl, 99.5, 55); // valley at the start side (right)
      _in(rtl, 88, 59.5); // first tip, 12 px from the right
      _in(rtl, 16, 59.5);
    });

    test('start / end are the logical sides: in RTL the start edge is the right one', () {
      final rtl = edgePath(_box, const Edges(start: EdgeSpec(EdgeShapeKind.notch)), TextDirection.rtl);
      _out(rtl, 97, 30);
      _in(rtl, 3, 30);
    });

    test('the path stays inside the box, whatever the shapes', () {
      for (final k in EdgeShapeKind.values) {
        for (final inv in [false, true]) {
          final e = EdgeSpec(k, size: 48, invert: inv);
          final p = edgePath(const Size(90, 40), Edges(top: e, bottom: e, start: e, end: e), TextDirection.ltr);
          final b = p.getBounds();
          expect(b.left, greaterThanOrEqualTo(-0.001), reason: '$k');
          expect(b.top, greaterThanOrEqualTo(-0.001), reason: '$k');
          expect(b.right, lessThanOrEqualTo(90.001), reason: '$k');
          expect(b.bottom, lessThanOrEqualTo(40.001), reason: '$k');
        }
      }
    });

    test('degenerate boxes give an empty path instead of throwing', () {
      const e = Edges(bottom: EdgeSpec(EdgeShapeKind.scallop));
      expect(edgePath(Size.zero, e, TextDirection.ltr).getBounds().isEmpty, isTrue);
      expect(edgePath(const Size(100, 0), e, TextDirection.ltr).getBounds().isEmpty, isTrue);
      expect(edgePath(const Size(3, 3), e, TextDirection.ltr).getBounds().width, lessThanOrEqualTo(3));
    });
  });

  group('parseEdges', () {
    test('clamps size to 4..48 and step to 4..160; defaults 12, 2 x size (wave 4 x size)', () {
      final e = parseEdges({
        'top': {'shape': 'scallop', 'size': 1, 'step': 1},
        'bottom': {'shape': 'wave', 'size': 1000, 'step': 1000},
        'start': {'shape': 'zigzag'},
        'end': {'shape': 'wave'},
      })!;
      expect(e.top, const EdgeSpec(EdgeShapeKind.scallop, size: 4, step: 4));
      expect(e.bottom, const EdgeSpec(EdgeShapeKind.wave, size: 48, step: 160));
      expect(e.start!.size, 12);
      expect(e.start!.step, 24);
      expect(e.end!.step, 48);
      expect(const EdgeSpec(EdgeShapeKind.wave, size: 48).step, 160);
    });

    test('bad input is ignored: not an object, unknown shapes, non-object sides, NaN / strings / unknown keys', () {
      expect(parseEdges(null), isNull);
      expect(parseEdges('scallop'), isNull);
      expect(parseEdges([1, 2]), isNull);
      expect(parseEdges(<String, Object?>{}), isNull);
      expect(parseEdges({'bottom': 'scallop'}), isNull);
      expect(parseEdges({'bottom': {'shape': 'sawtooth'}}), isNull);
      expect(parseEdges({'bottom': {'size': 12}}), isNull);
      final e = parseEdges({
        'bottom': {'shape': 'scallop', 'size': double.nan, 'step': 'wide', 'invert': 'yes', 'color': 'red'},
        'left': {'shape': 'scallop'},
        'top': {'shape': 'nope'},
      })!;
      expect(e.bottom, const EdgeSpec(EdgeShapeKind.scallop));
      expect(e.top, isNull);
      expect(e.start, isNull);
    });

    test('value equality (a rebuild with the same JSON does not re-clip)', () {
      Map<String, Object?> json() => {'bottom': {'shape': 'scallop', 'size': 10, 'invert': true}};
      expect(parseEdges(json()), parseEdges(json()));
      expect(parseEdges(json()).hashCode, parseEdges(json()).hashCode);
      expect(parseEdges(json()), isNot(parseEdges({'bottom': {'shape': 'scallop', 'size': 10}})));
    });
  });

  group('EdgeClipper', () {
    test('keeps the rounded corners of the node', () {
      final clip = EdgeClipper(edges: const Edges(bottom: EdgeSpec(EdgeShapeKind.scallop, step: 24)), textDirection: TextDirection.ltr, radius: BorderRadiusDirectional.circular(20));
      final p = clip.getClip(_box);
      _out(p, 1, 1); // rounded top-start corner
      _out(p, 99, 1);
      _in(p, 50, 1);
      _in(p, 36, 59.5);
      _out(p, 12, 59.5); // the bottom-start corner is rounded too
      // logical corners: in RTL the top-start corner is the right one
      final rtl = EdgeClipper(edges: const Edges(bottom: EdgeSpec(EdgeShapeKind.scallop)), textDirection: TextDirection.rtl, radius: const BorderRadiusDirectional.only(topStart: Radius.circular(30))).getClip(_box);
      _out(rtl, 99, 1);
      _in(rtl, 1, 1);
    });

    test('reclips only when edges, direction or radius change', () {
      const a = EdgeClipper(edges: Edges(bottom: EdgeSpec(EdgeShapeKind.scallop)), textDirection: TextDirection.ltr);
      expect(a.shouldReclip(const EdgeClipper(edges: Edges(bottom: EdgeSpec(EdgeShapeKind.scallop)), textDirection: TextDirection.ltr)), isFalse);
      expect(a.shouldReclip(const EdgeClipper(edges: Edges(bottom: EdgeSpec(EdgeShapeKind.wave)), textDirection: TextDirection.ltr)), isTrue);
      expect(a.shouldReclip(const EdgeClipper(edges: Edges(bottom: EdgeSpec(EdgeShapeKind.scallop)), textDirection: TextDirection.rtl)), isTrue);
    });
  });

  group('StyleBox', () {
    Future<void> pump(WidgetTester t, Map<String, dynamic> style, {TextDirection dir = TextDirection.ltr}) async {
      await t.pumpWidget(MaterialApp(
        theme: buildThemeData(AppTokens(kTheme, dark: false)),
        home: Directionality(
          textDirection: dir,
          child: Align(
            alignment: Alignment.topLeft,
            child: LayoutParent(axis: LayoutAxis.v, child: SizedBox(width: 100, child: StyleBox(style: style, child: const SizedBox(key: Key('inner'), width: 100, height: 60)))),
          ),
        ),
      ));
    }

    testWidgets('clips the painted box along the edge and never changes the layout size', (t) async {
      await pump(t, {'background': '#FF0000', 'edge': {'bottom': {'shape': 'scallop', 'step': 24}}});
      expect(t.getSize(find.byKey(const Key('inner'))), const Size(100, 60));
      final clip = t.widget<ClipPath>(find.byType(ClipPath).last);
      final p = clip.clipper!.getClip(const Size(100, 60));
      _in(p, 12, 59.5);
      _out(p, 24, 55);
      // hit testing follows the clip: a tap in a cut valley reaches nothing, a tap on a bump does
      // the decorated box (it has a fill, so it takes hits) sits under the clip
      final inner = t.renderObject(find.descendant(of: find.byType(ClipPath), matching: find.byType(DecoratedBox)).first);
      bool hits(Offset at) {
        final r = HitTestResult();
        t.binding.hitTestInView(r, at, t.view.viewId);
        return r.path.any((e) => e.target == inner);
      }

      expect(hits(const Offset(24, 57)), isFalse);
      expect(hits(const Offset(12, 57)), isTrue);
    });

    testWidgets('no edge / a malformed edge adds no clip', (t) async {
      await pump(t, {'background': '#FF0000'});
      expect(find.byType(ClipPath), findsNothing);
      await pump(t, {'background': '#FF0000', 'edge': 'scallop'});
      expect(find.byType(ClipPath), findsNothing);
      await pump(t, {'background': '#FF0000', 'edge': {'bottom': {'shape': 'sawtooth'}}});
      expect(find.byType(ClipPath), findsNothing);
      expect(t.takeException(), isNull);
    });

    testWidgets('RTL mirrors the clip', (t) async {
      await pump(t, {'edge': {'bottom': {'shape': 'scallop', 'step': 24}}}, dir: TextDirection.rtl);
      final p = t.widget<ClipPath>(find.byType(ClipPath).last).clipper!.getClip(const Size(100, 60));
      _in(p, 88, 59.5);
      _out(p, 99, 55);
    });
  });
}
