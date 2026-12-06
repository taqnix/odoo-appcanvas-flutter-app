// Shaped edges (docs/QUICKCOMMERCE.md §1): `style.edge` cuts the painted box (background, border, shadow, content) along
// a scalloped / wavy / zig-zag / curved / slanted edge or a ticket notch. Layout size never changes. This file holds the
// pure geometry ([edgePath], unit tested point by point) and the clipper the style box installs; the geometry follows the
// contract text literally because the designer canvas implements the same shapes independently.
//
// Frame of reference (bottom edge, box `h` tall, `x` along the edge, `s` = step, `d` = size): the boundary sits at
// `y = h - r(x)` where `r` is how far the shape retracts from the box edge (0 = on the edge, `d` = the deepest valley):
//   scallop  q = sqrt(1 - u²), u = 2·frac(x/s) - 1          r = d·(1 - q)             invert: r = d·q
//   wave     sine, amplitude d/2, wavelength s              r = d/2·(1 - sin(2πx/s))  invert: r = d/2·(1 + sin(2πx/s))
//   zigzag   triangle wave of amplitude d, period s         r = d·|1 - 2·frac(x/s)|   invert: r = d - that
//   curve    one elliptical arc over the full width         r = d·(1 - q), u = 2x/w - 1  invert: r = d·q
//   slant    straight diagonal                              r = d·(1 - x/w)           invert: r = d·x/w
//   notch    one half-disc of radius `size` cut out of the middle of the side (step / invert ignored)
// Top mirrors it vertically, `start` / `end` rotate it (the along-axis runs from the TOP of the box downwards). The first
// period starts at the start side (left in LTR; the whole path is mirrored in RTL) and the last one is cropped.
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

/// Shape names of the contract.
enum EdgeShapeKind { scallop, wave, zigzag, curve, slant, notch }

/// Hard limits of the contract (the validator rejects values outside, the engine clamps).
const double kEdgeSizeMin = 4, kEdgeSizeMax = 48, kEdgeSizeDefault = 12;
const double kEdgeStepMin = 4, kEdgeStepMax = 160;

/// One shaped side. Values are already clamped (see [parseEdges]).
@immutable
class EdgeSpec {
  const EdgeSpec(this.kind, {this.size = kEdgeSizeDefault, double? step, this.invert = false}) : _step = step;

  final EdgeShapeKind kind;

  /// depth of the shape in px (4..48); the radius of a [EdgeShapeKind.notch]
  final double size;
  final double? _step;
  final bool invert;

  /// width of one repeat in px (4..160); default `2·size` (`4·size` for a wave)
  double get step => _step ?? defaultStep(kind, size);

  static double defaultStep(EdgeShapeKind kind, double size) => (kind == EdgeShapeKind.wave ? 4 * size : 2 * size).clamp(kEdgeStepMin, kEdgeStepMax).toDouble();

  @override
  bool operator ==(Object other) => other is EdgeSpec && other.kind == kind && other.size == size && other.step == step && other.invert == invert;

  @override
  int get hashCode => Object.hash(kind, size, step, invert);

  @override
  String toString() => 'EdgeSpec(${kind.name}, size: $size, step: $step, invert: $invert)';
}

/// The four sides of `style.edge` (start / end are the logical left / right).
@immutable
class Edges {
  const Edges({this.top, this.bottom, this.start, this.end});

  final EdgeSpec? top, bottom, start, end;

  bool get isEmpty => top == null && bottom == null && start == null && end == null;

  @override
  bool operator ==(Object other) => other is Edges && other.top == top && other.bottom == bottom && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(top, bottom, start, end);

  @override
  String toString() => 'Edges(top: $top, bottom: $bottom, start: $start, end: $end)';
}

double _clampedNum(Object? v, double fallback, double lo, double hi) => v is num && v.isFinite ? v.toDouble().clamp(lo, hi).toDouble() : fallback;

EdgeSpec? _parseSide(Object? v) {
  if (v is! Map) return null;
  final kind = switch (v['shape']) {
    'scallop' => EdgeShapeKind.scallop,
    'wave' => EdgeShapeKind.wave,
    'zigzag' => EdgeShapeKind.zigzag,
    'curve' => EdgeShapeKind.curve,
    'slant' => EdgeShapeKind.slant,
    'notch' => EdgeShapeKind.notch,
    _ => null,
  };
  if (kind == null) return null;
  final size = _clampedNum(v['size'], kEdgeSizeDefault, kEdgeSizeMin, kEdgeSizeMax);
  final step = _clampedNum(v['step'], EdgeSpec.defaultStep(kind, size), kEdgeStepMin, kEdgeStepMax);
  return EdgeSpec(kind, size: size, step: step, invert: v['invert'] == true);
}

/// `style.edge` → [Edges]; null when the value is not an object or no side has a known shape. Never throws: unknown
/// shapes / non-object sides are ignored, numbers are clamped (size 4..48, step 4..160), unknown keys are ignored.
Edges? parseEdges(Object? v) {
  if (v is! Map) return null;
  final e = Edges(top: _parseSide(v['top']), bottom: _parseSide(v['bottom']), start: _parseSide(v['start']), end: _parseSide(v['end']));
  return e.isEmpty ? null : e;
}

enum _Side { top, bottom, start, end }

/// How far a shape retracts from the box edge at position [a] along an edge of length [along] (0..[EdgeSpec.size]).
double _retract(EdgeSpec e, double a, double along) {
  final d = e.size;
  switch (e.kind) {
    case EdgeShapeKind.scallop:
    case EdgeShapeKind.curve:
      final u = e.kind == EdgeShapeKind.curve ? 2 * a / along - 1 : 2 * _frac(a / e.step) - 1;
      final q = math.sqrt(math.max(0.0, 1 - u * u));
      return e.invert ? d * q : d * (1 - q);
    case EdgeShapeKind.wave:
      final s = math.sin(2 * math.pi * a / e.step);
      return d / 2 * (e.invert ? 1 + s : 1 - s);
    case EdgeShapeKind.zigzag:
      final tri = (1 - 2 * _frac(a / e.step)).abs();
      return e.invert ? d * (1 - tri) : d * tri;
    case EdgeShapeKind.slant:
      final t = (a / along).clamp(0.0, 1.0);
      return e.invert ? d * t : d * (1 - t);
    case EdgeShapeKind.notch:
      return 0;
  }
}

double _frac(double x) => x - x.floorToDouble();

/// Positions along the edge where the boundary is evaluated: enough points for the curve to look smooth, always ending
/// exactly at [along] (the last period is cropped there).
List<double> _samples(EdgeSpec e, double along) {
  final out = <double>[];
  switch (e.kind) {
    case EdgeShapeKind.scallop:
    case EdgeShapeKind.curve:
      final period = e.kind == EdgeShapeKind.curve ? along : e.step;
      final n = e.kind == EdgeShapeKind.curve ? 48 : 20;
      // equal angle steps of the ellipse: dense near the vertical tangents at the cusps
      for (var k = 0;; k++) {
        for (var j = k == 0 ? 0 : 1; j <= n; j++) {
          final a = k * period + period * (1 - math.cos(math.pi * j / n)) / 2;
          if (a >= along) {
            out.add(along);
            return out;
          }
          out.add(a);
        }
      }
    case EdgeShapeKind.wave:
      final da = math.min(e.step / 24, 2.0);
      for (var a = 0.0; a < along; a += da) {
        out.add(a);
      }
      out.add(along);
    case EdgeShapeKind.zigzag:
      final half = e.step / 2;
      for (var k = 0; k * half < along; k++) {
        out.add(k * half);
      }
      out.add(along);
    case EdgeShapeKind.slant:
    case EdgeShapeKind.notch:
      out
        ..add(0)
        ..add(along);
  }
  return out;
}

/// Region of the box that stays visible with one shaped side, in the LTR frame (start = left).
Path _sideRegion(EdgeSpec e, _Side side, double w, double h) {
  final horizontal = side == _Side.top || side == _Side.bottom;
  final along = horizontal ? w : h;
  final across = horizontal ? h : w;
  if (e.kind == EdgeShapeKind.notch) {
    final c = switch (side) {
      _Side.top => Offset(w / 2, 0),
      _Side.bottom => Offset(w / 2, h),
      _Side.start => Offset(0, h / 2),
      _Side.end => Offset(w, h / 2),
    };
    return Path.combine(ui.PathOperation.difference, Path()..addRect(Rect.fromLTWH(0, 0, w, h)), Path()..addOval(Rect.fromCircle(center: c, radius: e.size)));
  }
  Offset at(double a, double r) {
    final depth = math.max(0.0, math.min(r, across));
    return switch (side) {
      _Side.top => Offset(a, depth),
      _Side.bottom => Offset(a, h - depth),
      _Side.start => Offset(depth, a),
      _Side.end => Offset(w - depth, a),
    };
  }

  final samples = _samples(e, along);
  final boundary = [for (final a in samples) at(a, _retract(e, a, along))];
  // the two box corners on the far side of the cut, then back along the boundary
  final (c0, c1) = switch (side) {
    _Side.top => (Offset(0, h), Offset(w, h)),
    _Side.bottom => (const Offset(0, 0), Offset(w, 0)),
    _Side.start => (Offset(w, 0), Offset(w, h)),
    _Side.end => (const Offset(0, 0), Offset(0, h)),
  };
  final p = Path()..moveTo(c0.dx, c0.dy);
  p.lineTo(c1.dx, c1.dy);
  for (var i = boundary.length - 1; i >= 0; i--) {
    p.lineTo(boundary[i].dx, boundary[i].dy);
  }
  return p..close();
}

/// The visible region of a [size] box with [edges]: the intersection of the regions of every shaped side (sides without
/// an edge stay straight). In RTL the whole shape is mirrored (start = right). The result lies inside the box.
Path edgePath(Size size, Edges edges, TextDirection direction) {
  final w = size.width, h = size.height;
  if (!(w > 0) || !(h > 0) || !w.isFinite || !h.isFinite) return Path();
  Path? acc;
  void add(EdgeSpec? e, _Side side) {
    if (e == null) return;
    final r = _sideRegion(e, side, w, h);
    acc = acc == null ? r : Path.combine(ui.PathOperation.intersect, acc!, r);
  }

  add(edges.top, _Side.top);
  add(edges.bottom, _Side.bottom);
  add(edges.start, _Side.start);
  add(edges.end, _Side.end);
  var path = acc ?? (Path()..addRect(Rect.fromLTWH(0, 0, w, h)));
  if (direction == TextDirection.rtl) {
    // x' = w - x (column-major 4x4)
    path = path.transform(Float64List.fromList([-1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, w, 0, 0, 1]));
  }
  return path;
}

/// Clips to [edgePath] (and to the node's rounded corners: corners keep `style.radius`).
class EdgeClipper extends CustomClipper<Path> {
  const EdgeClipper({required this.edges, required this.textDirection, this.radius});

  final Edges edges;
  final TextDirection textDirection;
  final BorderRadiusDirectional? radius;

  @override
  Path getClip(Size size) {
    final shaped = edgePath(size, edges, textDirection);
    final r = radius?.resolve(textDirection);
    if (r == null || r == BorderRadius.zero) return shaped;
    return Path.combine(ui.PathOperation.intersect, shaped, Path()..addRRect(r.toRRect(Offset.zero & size)));
  }

  @override
  bool shouldReclip(EdgeClipper old) => old.edges != edges || old.textDirection != textDirection || old.radius != radius;
}
