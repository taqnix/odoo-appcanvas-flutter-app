// The universal style wrapper (docs/ENGINE.md §3). Order, outermost first:
//   inset (PositionedDirectional, stack parents) / flex (Expanded) → margin → alignSelf (Align / fill) →
//   size (SizedBox / FractionBox / ConstrainedBox / AspectRatio) → Opacity (whole box, like CSS) → ClipPath (`edge`, optional) →
//   DecoratedBox (fill, border, radius, shadow) → ClipRRect (clip, or radius + image fill) → padding → child.
// Parent-data widgets (Expanded/Positioned) must be the direct child of their Flex/Stack, so they wrap the margin;
// the result is the same box model as the doc's "margin → flex" order. Sides and corners are logical (RTL-safe).
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../core/json.dart';
import '../contracts.dart';
import '../theme/tokens.dart';
import 'diagnostics.dart';
import 'edge_path.dart';
import '../screen/sticky.dart' show PinHide;
import 'layout_parent.dart';
import 'safe_url.dart';

AppTokens? _app(TokenSet t) => t is AppTokens ? t : null;

double? _space(Object? v, TokenSet t) {
  final a = _app(t);
  if (a != null) return a.trySpace(v);
  if (v == null || v == '') return null;
  return t.space(v);
}

double? _radiusPx(Object? v, TokenSet t) {
  final a = _app(t);
  if (a != null) return a.tryRadius(v);
  if (v == null || v == '') return null;
  return t.radius(v);
}

Color? _color(Object? v, TokenSet t) {
  final a = _app(t);
  if (a != null) return a.tryColor(v);
  if (v is! String || v.isEmpty) return null;
  return t.color(v);
}

/// `padding` / `margin` / `inset` value → logical insets (null when unset). Negative sides are clamped to 0 unless
/// [allowNegative] (CSS margins may be negative; paddings may not).
EdgeInsetsDirectional? edgeInsetsOf(Object? v, TokenSet t, {bool allowNegative = false}) {
  if (v == null || v == '') return null;
  double fix(double x) => !x.isFinite ? 0 : (allowNegative ? x : math.max(0, x));
  if (v is Map) {
    double s(String k) => fix(_space(v[k], t) ?? 0);
    final e = EdgeInsetsDirectional.fromSTEB(s('start'), s('top'), s('end'), s('bottom'));
    return e == EdgeInsetsDirectional.zero ? null : e;
  }
  final n = _space(v, t);
  if (n == null) return null;
  final f = fix(n);
  return f == 0 ? null : EdgeInsetsDirectional.all(f);
}

/// `radius` value (number, token, or logical corners {tl,tr,br,bl}) → BorderRadiusDirectional.
BorderRadiusDirectional? borderRadiusOf(Object? v, TokenSet t) {
  if (v == null || v == '') return null;
  if (v is Map) {
    Radius r(String k) => Radius.circular(math.max(0, _radiusPx(v[k], t) ?? 0));
    return BorderRadiusDirectional.only(topStart: r('tl'), topEnd: r('tr'), bottomEnd: r('br'), bottomStart: r('bl'));
  }
  final n = _radiusPx(v, t);
  return n == null || !n.isFinite ? null : BorderRadiusDirectional.circular(n.clamp(0, 9999).toDouble());
}

/// CSS `linear-gradient(<angle>deg, …)` direction for a square box (0deg = to top, 90deg = to right).
(Alignment, Alignment) cssAngle(double deg) {
  final rad = deg * math.pi / 180;
  final x = math.sin(rad), y = -math.cos(rad);
  return (Alignment(-x, -y), Alignment(x, y));
}

/// CSS gradient line of [deg] for a [size] box: through the centre, long enough that the corners get the first/last
/// stop (`|w·sinθ| + |h·cosθ|`), expressed as alignments of that box.
(Alignment, Alignment) cssAngleFor(double deg, Size size) {
  if (size.width <= 0 || size.height <= 0) return cssAngle(deg);
  final rad = deg * math.pi / 180;
  final sx = math.sin(rad), cy = math.cos(rad);
  final len = (size.width * sx).abs() + (size.height * cy).abs();
  final x = len * sx / size.width, y = -len * cy / size.height;
  return (Alignment(-x, -y), Alignment(x, y));
}

/// `linear-gradient(<angle>deg, …)` with CSS geometry on any box (Flutter's alignments are relative to the box, so a
/// fixed pair of alignments only matches CSS on squares).
class CssLinearGradient extends LinearGradient {
  CssLinearGradient({required this.angle, required super.colors, super.stops}) : super(begin: cssAngle(angle).$1, end: cssAngle(angle).$2);
  final double angle;

  @override
  Shader createShader(Rect rect, {TextDirection? textDirection}) {
    final (b, e) = cssAngleFor(angle, rect.size);
    return LinearGradient(begin: b, end: e, colors: colors, stops: stops).createShader(rect, textDirection: textDirection);
  }
}

/// `radial-gradient(circle, …)`: a circle reaching the farthest corner (CSS default size), whatever the box shape.
class CssRadialGradient extends RadialGradient {
  const CssRadialGradient({required super.colors, super.stops}) : super(radius: 0.71);

  /// Flutter's radius is a fraction of the shortest side
  static double radiusFor(Size s) => s.shortestSide <= 0 ? 0.71 : math.sqrt(s.width * s.width + s.height * s.height) / 2 / s.shortestSide;

  @override
  Shader createShader(Rect rect, {TextDirection? textDirection}) =>
      RadialGradient(colors: colors, stops: stops, radius: radiusFor(rect.size)).createShader(rect, textDirection: textDirection);
}

/// Background fill: colour, {gradient}, {image, fit, overlay}.
({Color? color, Gradient? gradient, DecorationImage? image}) fillOf(Object? v, TokenSet t) {
  if (v == null || v == '') return (color: null, gradient: null, image: null);
  if (v is String) return (color: _color(v, t), gradient: null, image: null);
  if (v is Map && v['gradient'] is Map) {
    final g = asMap(v['gradient']);
    final stops = asMapList(g['stops']);
    if (stops.length < 2) return (color: stops.isEmpty ? null : _color(stops.first['color'], t), gradient: null, image: null);
    final colors = [for (final s in stops) _color(s['color'], t) ?? const Color(0x00000000)];
    final at = [for (final s in stops) dblOf(s['at']).clamp(0.0, 1.0)];
    if (str(g['type']) == 'radial') return (color: null, gradient: CssRadialGradient(colors: colors, stops: at), image: null);
    return (color: null, gradient: CssLinearGradient(angle: dblOf(g['angle'], 180), colors: colors, stops: at), image: null);
  }
  if (v is Map && v['image'] is Map) {
    final img = asMap(v['image']);
    final url = safeMediaUrl(str(img['url']));
    if (url == null) return (color: null, gradient: null, image: null);
    final overlay = _color(v['overlay'], t);
    final fit = switch (str(v['fit'])) { 'contain' => BoxFit.contain, 'fill' => BoxFit.fill, _ => BoxFit.cover };
    return (
      color: null,
      gradient: null,
      image: DecorationImage(
        image: CachedNetworkImageProvider(url),
        fit: fit,
        colorFilter: overlay == null ? null : ColorFilter.mode(overlay, BlendMode.srcATop),
        onError: (_, _) {},
      ),
    );
  }
  return (color: null, gradient: null, image: null);
}

List<BoxShadow>? shadowsOf(Object? v, TokenSet t) {
  if (v == null || v == 'none' || v == '') return null;
  if (v is String) {
    final s = t.shadow(v);
    return s.isEmpty ? null : s;
  }
  if (v is Map) {
    return [
      BoxShadow(
        offset: Offset(dblOf(v['x']), dblOf(v['y'])),
        blurRadius: math.max(0, dblOf(v['blur'])),
        spreadRadius: dblOf(v['spread']),
        color: _color(v['color'], t) ?? const Color(0x33000000),
      ),
    ];
  }
  return null;
}

class _BorderSpec {
  const _BorderSpec(this.width, this.color, this.dashed, this.sides);
  final double width;
  final Color color;
  final bool dashed;
  final Set<String> sides;
}

_BorderSpec? _borderOf(Object? v, TokenSet t) {
  if (v is! Map) return null;
  final w = dblOf(v['width']);
  if (w <= 0 || !w.isFinite) return null;
  final sides = asList<String>(v['sides']).toSet();
  return _BorderSpec(w, _color(v['color'], t) ?? t.textColor, str(v['style']) == 'dashed', sides.isEmpty ? const {'top', 'end', 'bottom', 'start'} : sides);
}

bool _isPercent(Object? v) {
  if (v is! String || !v.endsWith('%')) return false;
  final d = double.tryParse(v.substring(0, v.length - 1));
  return d != null && d.isFinite && d >= 0;
}

double _percent(Object? v) => double.parse((v as String).substring(0, v.length - 1)) / 100;
/// A px size; negative or non-finite sizes are invalid (null, like a CSS parser dropping the declaration).
double? _px(Object? v) {
  final d = v is num ? v.toDouble() : (v is String && v != 'fill' && v != 'auto' && !_isPercent(v) ? double.tryParse(v) : null);
  return d == null || !d.isFinite || d < 0 ? null : d;
}

/// Whether a style asks for main-axis flex in a flex parent of [axis] (`flex > 0` or a `fill` size on the main axis).
bool wantsFlex(JsonMap style, LayoutAxis axis) {
  if (dblOf(style['flex']) > 0) return axis == LayoutAxis.v || axis == LayoutAxis.h;
  if (axis == LayoutAxis.h) return style['width'] == 'fill';
  if (axis == LayoutAxis.v) return style['height'] == 'fill';
  return false;
}

/// Components that shrink (and wrap) inside a row like CSS flex items with `min-width: 0` instead of overflowing.
const Set<String> kShrinkInRow = {
  'text', 'richtext', 'column', 'row', 'section', 'progress', 'search.bar', 'product.list', 'category.list', 'category.groups', 'category.panes', 'post.list', 'review.list',
  'data.scope', 'tabs', 'accordion', 'grid', 'scroller', 'carousel', 'banner', 'banner.slider', 'promo.grid', 'announcement', 'coupon.banner', 'menu.list',
  'experiment', 'video', 'webview', 'divider', 'button', 'countdown', 'location.bar', 'info.rows',
};

bool hasInset(JsonMap style) {
  final i = style['inset'];
  if (i is! Map) return false;
  return ['top', 'end', 'bottom', 'start'].any((k) => i[k] != null && i[k] != '');
}

class StyleBox extends StatelessWidget {
  const StyleBox({super.key, required this.style, required this.child, this.parent, this.shrinkInRow = false, this.label, this.stickyId});

  final JsonMap style;
  final Widget child;
  /// defaults to the nearest [LayoutParent]
  final LayoutParent? parent;
  /// inside a row without an explicit width the box may shrink below its natural width (Flexible loose)
  final bool shrinkInRow;
  /// `type#id` of the node (error reports); null = no layout error boundary
  final String? label;
  /// id of a node with `style.sticky`: its in-flow box is not painted while it is pinned (docs/ENGINE.md §16)
  final String? stickyId;

  @override
  Widget build(BuildContext context) {
    final p = parent ?? LayoutParent.of(context);
    final axis = p.axis;
    final cap = axis == LayoutAxis.h ? p.itemMaxWidth : null;
    if (style.isEmpty && cap == null && !(axis == LayoutAxis.h && (shrinkInRow || p.crossStretch))) return _guard(context, child);
    final t = context.tokens;
    final s = style;
    var w = child;

    // padding (+ border widths: CSS `box-sizing: border-box` puts the content inside the border)
    final border = _borderOf(s['border'], t);
    var pad = edgeInsetsOf(s['padding'], t);
    if (border != null) {
      double b(String k) => border.sides.contains(k) ? border.width : 0;
      pad = (pad ?? EdgeInsetsDirectional.zero) + EdgeInsetsDirectional.fromSTEB(b('start'), b('top'), b('end'), b('bottom'));
    }
    if (pad != null && pad != EdgeInsetsDirectional.zero) w = Padding(padding: pad, child: w);

    // clip
    final radius = borderRadiusOf(s['radius'], t);
    final fill = fillOf(s['background'], t);
    if (boolOf(s['clip']) || (radius != null && fill.image != null)) {
      w = ClipRRect(borderRadius: radius ?? BorderRadius.zero, child: w);
    }

    // decoration
    final shadows = shadowsOf(s['shadow'], t);
    if (fill.color != null || fill.gradient != null || fill.image != null || shadows != null || (border != null && !border.dashed)) {
      BoxBorder? bb;
      if (border != null && !border.dashed) {
        final side = BorderSide(color: border.color, width: border.width);
        BorderSide sd(String k) => border.sides.contains(k) ? side : BorderSide.none;
        bb = BorderDirectional(top: sd('top'), start: sd('start'), end: sd('end'), bottom: sd('bottom'));
      }
      w = DecoratedBox(
        decoration: BoxDecoration(color: fill.color, gradient: fill.gradient, image: fill.image, border: bb, borderRadius: radius, boxShadow: shadows),
        child: w,
      );
    }
    if (border != null && border.dashed) {
      w = CustomPaint(foregroundPainter: DashedBorderPainter(color: border.color, width: border.width, radius: radius, sides: border.sides, textDirection: Directionality.of(context)), child: w);
    }

    // shaped edges (docs/QUICKCOMMERCE.md §1): the painted box (fill, border, shadow, content) is clipped along the edge band;
    // layout size is untouched and the rounded corners are kept
    final edges = parseEdges(s['edge']);
    if (edges != null) w = ClipPath(clipper: EdgeClipper(edges: edges, textDirection: Directionality.of(context), radius: radius), child: w);

    // opacity: the whole styled box (background, border and shadow included), like CSS `opacity`
    final op = s['opacity'];
    if (op is num && op < 1) w = Opacity(opacity: op.isFinite ? math.max(0, op.toDouble()) : 1, child: w);

    // size
    final ar = s['aspectRatio'];
    if (ar is num && ar > 0 && ar.isFinite) w = EngineAspectRatio(aspectRatio: ar.toDouble(), child: w);
    var minW = _px(s['minWidth']), maxW = _px(s['maxWidth']), minH = _px(s['minHeight']), maxH = _px(s['maxHeight']);
    // CSS: min wins over max; swapping keeps the author's two bounds instead of failing
    if (minW != null && maxW != null && minW > maxW) (minW, maxW) = (maxW, minW);
    if (minH != null && maxH != null && minH > maxH) (minH, maxH) = (maxH, minH);
    if (minW != null || maxW != null || minH != null || maxH != null) {
      w = ConstrainedBox(
        constraints: BoxConstraints(minWidth: minW ?? 0, maxWidth: maxW ?? double.infinity, minHeight: minH ?? 0, maxHeight: maxH ?? double.infinity),
        child: w,
      );
    }
    final flex = cap == null && wantsFlex(s, axis);
    final width = s['width'], height = s['height'];
    final wPx = _px(width), hPx = _px(height);
    if (wPx != null || hPx != null) w = SizedBox(width: wPx, height: hPx, child: w);
    double? wf, hf;
    if (_isPercent(width)) {
      // along a row's main axis: a share of the row's width (MainPercent asks the row); elsewhere of the incoming max
      if (axis == LayoutAxis.h) {
        w = MainPercent(factor: _percent(width), axis: Axis.horizontal, child: w);
      } else {
        wf = _percent(width);
      }
    } else if (width == 'fill' && axis != LayoutAxis.h) {
      wf = 1;
    }
    if (_isPercent(height)) {
      if (axis == LayoutAxis.v) {
        w = MainPercent(factor: _percent(height), axis: Axis.vertical, child: w);
      } else {
        hf = _percent(height);
      }
    } else if (height == 'fill' && axis != LayoutAxis.v && axis != LayoutAxis.h && axis != LayoutAxis.list) {
      hf = 1;
    }
    if (wf != null || hf != null) w = FractionBox(widthFactor: wf, heightFactor: hf, child: w);

    // alignSelf
    final self = str(s['alignSelf']);
    final vertical = axis == LayoutAxis.v || axis == LayoutAxis.list;
    if (self == 'stretch' && vertical && wf == null) w = FractionBox(widthFactor: 1, child: w);
    double? pos(String a) => switch (a) { 'start' => -1.0, 'center' => 0.0, 'end' => 1.0, _ => null };
    final selfAlign = pos(self);
    if (vertical && selfAlign != null) {
      w = Align(alignment: AlignmentDirectional(selfAlign, 0), child: w);
    } else if (axis == LayoutAxis.h && p.crossStretch && self != 'stretch' && height != 'fill') {
      // the row stretches every child to its height; children that are not stretched are re-aligned here
      w = Align(alignment: AlignmentDirectional(0, selfAlign ?? pos(p.crossAlign) ?? 0), child: w);
    }

    // margin (negative sides pull the box out like CSS)
    final margin = edgeInsetsOf(s['margin'], t, allowNegative: true);
    if (margin != null) {
      final negative = margin.start < 0 || margin.end < 0 || margin.top < 0 || margin.bottom < 0;
      w = negative ? EngineMargin(margin: margin, child: w) : Padding(padding: margin, child: w);
    }

    // horizontal scroller items: bounded to a natural maximum when nothing else bounds them
    if (cap != null) w = CapUnboundedWidth(maxWidth: cap, child: w);
    final pin = stickyId;
    if (pin != null) w = PinHide(id: pin, child: w);
    w = _guard(context, w);

    // flex / inset (parent data: must be outermost)
    if (flex) {
      final f = dblOf(s['flex']);
      w = Expanded(flex: f > 0 && f.isFinite ? f.round().clamp(1, 1000) : 1, child: w);
    } else if (cap == null && axis == LayoutAxis.h && shrinkInRow && width == null) {
      w = Flexible(child: w);
    } else if (axis == LayoutAxis.stack && hasInset(s)) {
      final i = asMap(s['inset']);
      double? v(String k) {
        final x = _space(i[k], t);
        return x == null || !x.isFinite ? null : x;
      }

      w = PositionedDirectional(top: v('top'), start: v('start'), end: v('end'), bottom: v('bottom'), child: w);
    }
    return w;
  }

  /// Layout failures below this node render nothing (logged once) instead of breaking the screen.
  Widget _guard(BuildContext context, Widget w) {
    final l = label;
    if (l == null) return w;
    return LayoutErrorBoundary(
      onError: (e) => reportEngineIssue('engine_layout_error', l, context: context.mounted ? context : null, props: {'node': l, 'error': '$e'}),
      child: w,
    );
  }
}

/// Dashed (or partial) border drawn over the box; Flutter's BorderSide has no dashed style.
class DashedBorderPainter extends CustomPainter {
  DashedBorderPainter({required this.color, required this.width, this.radius, this.sides = const {'top', 'end', 'bottom', 'start'}, this.textDirection = TextDirection.ltr, this.dash = 6, this.gap = 4});
  final Color color;
  final double width;
  final BorderRadiusDirectional? radius;
  final Set<String> sides;
  final TextDirection textDirection;
  final double dash;
  final double gap;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = width
      ..style = PaintingStyle.stroke;
    final rect = (Offset.zero & size).deflate(width / 2);
    final path = Path();
    if (sides.length == 4) {
      path.addRRect((radius ?? BorderRadiusDirectional.zero).resolve(textDirection).toRRect(rect));
    } else {
      final rtl = textDirection == TextDirection.rtl;
      if (sides.contains('top')) path..moveTo(rect.left, rect.top)..lineTo(rect.right, rect.top);
      if (sides.contains('bottom')) path..moveTo(rect.left, rect.bottom)..lineTo(rect.right, rect.bottom);
      final leftSide = rtl ? 'end' : 'start', rightSide = rtl ? 'start' : 'end';
      if (sides.contains(leftSide)) path..moveTo(rect.left, rect.top)..lineTo(rect.left, rect.bottom);
      if (sides.contains(rightSide)) path..moveTo(rect.right, rect.top)..lineTo(rect.right, rect.bottom);
    }
    for (final ui.PathMetric m in path.computeMetrics()) {
      var d = 0.0;
      while (d < m.length) {
        canvas.drawPath(m.extractPath(d, math.min(d + dash, m.length)), paint);
        d += dash + gap;
      }
    }
  }

  @override
  bool shouldRepaint(DashedBorderPainter old) => old.color != color || old.width != width || old.radius != radius || old.sides != sides || old.textDirection != textDirection;
}
