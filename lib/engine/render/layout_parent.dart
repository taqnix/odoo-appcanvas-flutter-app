// What a node's parent lays it out with (docs/ENGINE.md §3): the axis decides what `width:"fill"`, `flex`, `alignSelf`
// and `inset` mean for the child. Container blocks install a [LayoutParent] around their children; every node view
// resets it to [LayoutAxis.none] for its own subtree so axes never leak into foreign blocks.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

enum LayoutAxis {
  /// Column-like parent (main axis vertical)
  v,
  /// vertical list without flex (screen body slivers): fill/flex heights are `auto`
  list,
  /// Row-like parent (main axis horizontal)
  h,
  /// Wrap (row that wraps): no flex
  wrap,
  /// Stack: `inset` → Positioned
  stack,
  /// Grid cell
  grid,
  /// anything else (block internals, slots of foreign blocks)
  none,
}

class LayoutParent extends InheritedWidget {
  const LayoutParent({super.key, required this.axis, this.crossStretch = false, this.crossAlign = 'center', this.columnCrossAlign, this.itemMaxWidth, required super.child});

  final LayoutAxis axis;
  /// the row stretches its children to its height (per-child alignSelf is then honoured through Align)
  final bool crossStretch;
  /// the row's own cross alignment (start | center | end), used for children without alignSelf when stretching
  final String crossAlign;
  /// a column's `crossAlign` (start | center | end | stretch); null when the parent is not a designer column
  final String? columnCrossAlign;
  /// set by horizontal scrollers: children get no main-axis bound from the scroll view, so each child is capped to this
  /// width when nothing else bounds it (the designer gives each item its natural width; aspect-ratio boxes, carousels,
  /// videos and grids have none and would otherwise fail with unbounded constraints)
  final double? itemMaxWidth;

  static const LayoutParent _none = LayoutParent(axis: LayoutAxis.none, child: SizedBox.shrink());

  static LayoutParent of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<LayoutParent>() ?? _none;

  @override
  bool updateShouldNotify(LayoutParent old) => axis != old.axis || crossStretch != old.crossStretch || crossAlign != old.crossAlign || columnCrossAlign != old.columnCrossAlign || itemMaxWidth != old.itemMaxWidth;
}

/// Sizes its child to a fraction of the incoming max extent on each axis that is bounded; unbounded axes (scroll
/// views) are treated as `auto` — the CSS behaviour of percentages inside auto-sized parents.
class FractionBox extends SingleChildRenderObjectWidget {
  const FractionBox({super.key, this.widthFactor, this.heightFactor, super.child});
  final double? widthFactor;
  final double? heightFactor;

  @override
  RenderFractionBox createRenderObject(BuildContext context) => RenderFractionBox(widthFactor, heightFactor);

  @override
  void updateRenderObject(BuildContext context, RenderFractionBox renderObject) {
    renderObject
      ..widthFactor = widthFactor
      ..heightFactor = heightFactor;
  }
}

class RenderFractionBox extends RenderProxyBox {
  RenderFractionBox(this._wf, this._hf);
  double? _wf;
  double? _hf;
  set widthFactor(double? v) {
    if (v == _wf) return;
    _wf = v;
    markNeedsLayout();
  }

  set heightFactor(double? v) {
    if (v == _hf) return;
    _hf = v;
    markNeedsLayout();
  }

  BoxConstraints _inner(BoxConstraints c) {
    var r = c;
    if (_wf != null && c.hasBoundedWidth) {
      final w = c.constrainWidth(c.maxWidth * _wf!);
      r = r.copyWith(minWidth: w, maxWidth: w);
    }
    if (_hf != null && c.hasBoundedHeight) {
      final h = c.constrainHeight(c.maxHeight * _hf!);
      r = r.copyWith(minHeight: h, maxHeight: h);
    }
    return r;
  }

  @override
  void performLayout() {
    if (child == null) {
      size = constraints.smallest;
      return;
    }
    child!.layout(_inner(constraints), parentUsesSize: true);
    size = constraints.constrain(child!.size);
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) => child == null ? constraints.smallest : constraints.constrain(child!.getDryLayout(_inner(constraints)));
}

/// A [Flex] whose flexible children degrade to their natural size when the main axis is unbounded (a Row inside a
/// horizontal scroller, a Column inside a vertical scroll view) instead of failing — CSS flex semantics, which is what
/// the designer canvas shows. Expanded/Flexible children are therefore always safe in engine rows and columns.
class EngineFlex extends Flex {
  const EngineFlex({
    super.key,
    required super.direction,
    super.mainAxisAlignment,
    super.mainAxisSize,
    super.crossAxisAlignment,
    super.spacing,
    super.children,
  });

  @override
  RenderFlex createRenderObject(BuildContext context) => _EngineRenderFlex(
        direction: direction,
        mainAxisAlignment: mainAxisAlignment,
        mainAxisSize: mainAxisSize,
        crossAxisAlignment: crossAxisAlignment,
        textDirection: getEffectiveTextDirection(context),
        verticalDirection: verticalDirection,
        textBaseline: textBaseline,
        clipBehavior: clipBehavior,
        spacing: spacing,
      );
}

class _EngineRenderFlex extends RenderFlex {
  _EngineRenderFlex({
    super.direction,
    super.mainAxisAlignment,
    super.mainAxisSize,
    super.crossAxisAlignment,
    super.textDirection,
    super.verticalDirection,
    super.textBaseline,
    super.clipBehavior,
    super.spacing,
  });

  bool _unbounded(BoxConstraints c) => direction == Axis.horizontal ? !c.hasBoundedWidth : !c.hasBoundedHeight;

  /// main-axis reference size of percentage children (null: unbounded → percentages are `auto`)
  double? _percentBasis;
  /// CSS flex-shrink of percentage children whose sum (plus gaps) exceeds the row/column
  double _percentScale = 1;

  /// Percentage boxes of the direct children (looked up through the single-child wrappers of the style box).
  List<RenderMainPercent> _percentKids() {
    final out = <RenderMainPercent>[];
    var child = firstChild;
    while (child != null) {
      RenderObject? r = child;
      for (var depth = 0; r != null && depth < 12; depth++) {
        if (r is RenderMainPercent) {
          if (r.axis == direction) out.add(r);
          break;
        }
        if (r is RenderFlex) break;
        r = r is RenderObjectWithChildMixin ? r.child : null;
      }
      child = (child.parentData! as FlexParentData).nextSibling;
    }
    return out;
  }

  void _resolvePercent() {
    final kids = _percentKids();
    double? basis;
    var scale = 1.0;
    if (kids.isNotEmpty && !_unbounded(constraints)) {
      basis = direction == Axis.horizontal ? constraints.maxWidth : constraints.maxHeight;
      final sum = kids.fold<double>(0, (a, k) => a + k.factor);
      final gaps = spacing * math.max(0, childCount - 1);
      if (sum > 0 && sum * basis + gaps > basis) scale = math.max(0.0, basis - gaps) / (sum * basis);
    }
    if (basis == _percentBasis && scale == _percentScale) return;
    _percentBasis = basis;
    _percentScale = scale;
    if (kids.isEmpty) return;
    invokeLayoutCallback<BoxConstraints>((_) {
      for (final k in kids) {
        k.markNeedsLayout();
      }
    });
  }

  T _withoutFlex<T>(T Function() body) {
    final saved = <FlexParentData, int?>{};
    var child = firstChild;
    while (child != null) {
      final pd = child.parentData! as FlexParentData;
      saved[pd] = pd.flex;
      pd.flex = 0;
      child = pd.nextSibling;
    }
    try {
      return body();
    } finally {
      saved.forEach((pd, f) => pd.flex = f);
    }
  }

  @override
  void performLayout() {
    _resolvePercent();
    if (_unbounded(constraints)) {
      _withoutFlex(super.performLayout);
    } else {
      super.performLayout();
    }
  }

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) =>
      _unbounded(constraints) ? _withoutFlex(() => super.computeDryLayout(constraints)) : super.computeDryLayout(constraints);
}

/// A size given as a percentage along the main axis of an engine row (width) or column (height): CSS resolves it
/// against the parent's content box, shrinking proportionally when the percentages and gaps overflow (flex-shrink).
/// When the parent's main axis is unbounded (scrollers, auto-height columns) it is `auto`: the natural width
/// (max intrinsic, so a stretching column still gets a finite width) / the natural height.
class MainPercent extends SingleChildRenderObjectWidget {
  const MainPercent({super.key, required this.factor, required this.axis, super.child});
  final double factor;
  final Axis axis;

  @override
  RenderMainPercent createRenderObject(BuildContext context) => RenderMainPercent(factor, axis);

  @override
  void updateRenderObject(BuildContext context, RenderMainPercent renderObject) {
    renderObject
      ..factor = factor
      ..axis = axis;
  }
}

class RenderMainPercent extends RenderProxyBox {
  RenderMainPercent(this._factor, this._axis);
  double _factor;
  Axis _axis;
  double get factor => _factor;
  Axis get axis => _axis;
  set factor(double v) {
    if (v == _factor) return;
    _factor = v;
    markNeedsLayout();
  }

  set axis(Axis v) {
    if (v == _axis) return;
    _axis = v;
    markNeedsLayout();
  }

  _EngineRenderFlex? get _flex {
    RenderObject? p = parent;
    for (var depth = 0; p != null && depth < 12; depth++) {
      if (p is _EngineRenderFlex) return p.direction == _axis ? p : null;
      if (p is RenderFlex) return null;
      p = p.parent;
    }
    return null;
  }

  double? get _extent {
    final f = _flex;
    final b = f?._percentBasis;
    if (f == null || b == null) return null;
    return math.max(0.0, b * _factor * f._percentScale);
  }

  BoxConstraints _inner(BoxConstraints c) {
    final e = _extent;
    if (_axis == Axis.horizontal) {
      if (e != null) return c.copyWith(minWidth: c.constrainWidth(e), maxWidth: c.constrainWidth(e));
      if (c.hasBoundedWidth || child == null) return c;
      final w = c.constrainWidth(child!.getMaxIntrinsicWidth(c.maxHeight));
      return c.copyWith(minWidth: w, maxWidth: w);
    }
    if (e != null) return c.copyWith(minHeight: c.constrainHeight(e), maxHeight: c.constrainHeight(e));
    return c;
  }

  @override
  void performLayout() {
    if (child == null) {
      size = constraints.smallest;
      return;
    }
    child!.layout(_inner(constraints), parentUsesSize: true);
    size = constraints.constrain(child!.size);
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) => child == null ? constraints.smallest : constraints.constrain(child!.getDryLayout(_inner(constraints)));

  @override
  double computeMinIntrinsicWidth(double height) => _axis == Axis.horizontal && _extent != null ? _extent! : super.computeMinIntrinsicWidth(height);

  @override
  double computeMaxIntrinsicWidth(double height) => _axis == Axis.horizontal && _extent != null ? _extent! : super.computeMaxIntrinsicWidth(height);

  @override
  double computeMinIntrinsicHeight(double width) => _axis == Axis.vertical && _extent != null ? _extent! : super.computeMinIntrinsicHeight(_axis == Axis.horizontal && _extent != null ? _extent! : width);

  @override
  double computeMaxIntrinsicHeight(double width) => _axis == Axis.vertical && _extent != null ? _extent! : super.computeMaxIntrinsicHeight(_axis == Axis.horizontal && _extent != null ? _extent! : width);
}

/// [AspectRatio] that never fails: with an unbounded width it derives the width from a bounded height, and when both
/// axes are unbounded (a row or horizontal scroller inside a vertical scroll view) it falls back to the child's
/// intrinsic width, else [fallbackWidth] — Flutter's AspectRatio asserts "unbounded constraints" there.
class EngineAspectRatio extends SingleChildRenderObjectWidget {
  const EngineAspectRatio({super.key, required this.aspectRatio, this.fallbackWidth = 240, super.child});
  final double aspectRatio;
  final double fallbackWidth;

  @override
  RenderEngineAspectRatio createRenderObject(BuildContext context) => RenderEngineAspectRatio(aspectRatio, fallbackWidth);

  @override
  void updateRenderObject(BuildContext context, RenderEngineAspectRatio renderObject) {
    renderObject
      ..aspectRatio = aspectRatio
      ..fallbackWidth = fallbackWidth;
  }
}

class RenderEngineAspectRatio extends RenderProxyBox {
  RenderEngineAspectRatio(double ar, this._fallback) : _ar = ar > 0 && ar.isFinite ? ar : 1;
  double _ar;
  double _fallback;
  set aspectRatio(double v) {
    final n = v > 0 && v.isFinite ? v : 1.0;
    if (n == _ar) return;
    _ar = n;
    markNeedsLayout();
  }

  set fallbackWidth(double v) {
    if (v == _fallback) return;
    _fallback = v;
    markNeedsLayout();
  }

  double _intrinsicWidth() {
    final c = child;
    if (c == null) return 0;
    try {
      final w = c.getMaxIntrinsicWidth(double.infinity);
      return w.isFinite ? w : 0;
    } catch (_) {
      return 0; // viewports (PageView, lists) do not support intrinsics
    }
  }

  Size _sizeFor(BoxConstraints c) {
    if (c.isTight) return c.smallest;
    double w, h;
    if (c.hasBoundedWidth) {
      w = c.maxWidth;
      h = w / _ar;
    } else if (c.hasBoundedHeight) {
      h = c.maxHeight;
      w = h * _ar;
    } else {
      final iw = _intrinsicWidth();
      w = iw > 0 ? iw : _fallback;
      h = w / _ar;
    }
    if (w > c.maxWidth) {
      w = c.maxWidth;
      h = w / _ar;
    }
    if (h > c.maxHeight) {
      h = c.maxHeight;
      w = h * _ar;
    }
    if (w < c.minWidth) {
      w = c.minWidth;
      h = w / _ar;
    }
    if (h < c.minHeight) {
      h = c.minHeight;
      w = h * _ar;
    }
    return c.constrain(Size(w, h));
  }

  @override
  double computeMinIntrinsicWidth(double height) => height.isFinite ? height * _ar : (child?.getMinIntrinsicWidth(height) ?? 0);

  @override
  double computeMaxIntrinsicWidth(double height) => height.isFinite ? height * _ar : (child?.getMaxIntrinsicWidth(height) ?? 0);

  @override
  double computeMinIntrinsicHeight(double width) => width.isFinite ? width / _ar : (child?.getMinIntrinsicHeight(width) ?? 0);

  @override
  double computeMaxIntrinsicHeight(double width) => width.isFinite ? width / _ar : (child?.getMaxIntrinsicHeight(width) ?? 0);

  @override
  Size computeDryLayout(BoxConstraints constraints) => _sizeFor(constraints);

  @override
  void performLayout() {
    size = _sizeFor(constraints);
    child?.layout(BoxConstraints.tight(size));
  }
}

/// Caps the width of a child that would otherwise get an unbounded width (items of a horizontal scroller): a loose
/// maximum, so content narrower than [maxWidth] keeps its natural width.
class CapUnboundedWidth extends SingleChildRenderObjectWidget {
  const CapUnboundedWidth({super.key, required this.maxWidth, super.child});
  final double maxWidth;

  @override
  RenderCapUnboundedWidth createRenderObject(BuildContext context) => RenderCapUnboundedWidth(maxWidth);

  @override
  void updateRenderObject(BuildContext context, RenderCapUnboundedWidth renderObject) => renderObject.maxWidth = maxWidth;
}

class RenderCapUnboundedWidth extends RenderProxyBox {
  RenderCapUnboundedWidth(this._max);
  double _max;
  set maxWidth(double v) {
    if (v == _max) return;
    _max = v;
    markNeedsLayout();
  }

  BoxConstraints _inner(BoxConstraints c) => c.hasBoundedWidth ? c : c.copyWith(maxWidth: math.max(c.minWidth, _max));

  @override
  double computeMaxIntrinsicWidth(double height) => math.min(_max, super.computeMaxIntrinsicWidth(height));

  @override
  double computeMinIntrinsicWidth(double height) => math.min(_max, super.computeMinIntrinsicWidth(height));

  @override
  Size computeDryLayout(BoxConstraints constraints) => child == null ? constraints.smallest : constraints.constrain(child!.getDryLayout(_inner(constraints)));

  @override
  void performLayout() {
    if (child == null) {
      size = constraints.smallest;
      return;
    }
    child!.layout(_inner(constraints), parentUsesSize: true);
    size = constraints.constrain(child!.size);
  }
}

/// CSS margin, negative sides included: a negative margin pulls the box out of its slot (and shrinks the space it
/// takes) instead of asserting like [Padding] does.
class EngineMargin extends SingleChildRenderObjectWidget {
  const EngineMargin({super.key, required this.margin, super.child});
  final EdgeInsetsDirectional margin;

  @override
  RenderEngineMargin createRenderObject(BuildContext context) => RenderEngineMargin(margin, Directionality.maybeOf(context) ?? TextDirection.ltr);

  @override
  void updateRenderObject(BuildContext context, RenderEngineMargin renderObject) {
    renderObject
      ..margin = margin
      ..textDirection = Directionality.maybeOf(context) ?? TextDirection.ltr;
  }
}

class RenderEngineMargin extends RenderShiftedBox {
  RenderEngineMargin(this._margin, this._dir) : super(null);
  EdgeInsetsDirectional _margin;
  TextDirection _dir;
  set margin(EdgeInsetsDirectional v) {
    if (v == _margin) return;
    _margin = v;
    markNeedsLayout();
  }

  set textDirection(TextDirection v) {
    if (v == _dir) return;
    _dir = v;
    markNeedsLayout();
  }

  EdgeInsets get _m => _margin.resolve(_dir);

  BoxConstraints _inner(BoxConstraints c) {
    final m = _m;
    double sub(double v, double d) => v.isFinite ? math.max(0.0, v - d) : v;
    final minW = sub(c.minWidth, m.horizontal), minH = sub(c.minHeight, m.vertical);
    return BoxConstraints(minWidth: minW, maxWidth: math.max(minW, sub(c.maxWidth, m.horizontal)), minHeight: minH, maxHeight: math.max(minH, sub(c.maxHeight, m.vertical)));
  }

  Size _outer(BoxConstraints c, Size child) {
    final m = _m;
    return c.constrain(Size(math.max(0.0, child.width + m.horizontal), math.max(0.0, child.height + m.vertical)));
  }

  @override
  double computeMinIntrinsicWidth(double height) => math.max(0.0, (child?.getMinIntrinsicWidth(height) ?? 0) + _m.horizontal);
  @override
  double computeMaxIntrinsicWidth(double height) => math.max(0.0, (child?.getMaxIntrinsicWidth(height) ?? 0) + _m.horizontal);
  @override
  double computeMinIntrinsicHeight(double width) => math.max(0.0, (child?.getMinIntrinsicHeight(width.isFinite ? math.max(0.0, width - _m.horizontal) : width) ?? 0) + _m.vertical);
  @override
  double computeMaxIntrinsicHeight(double width) => math.max(0.0, (child?.getMaxIntrinsicHeight(width.isFinite ? math.max(0.0, width - _m.horizontal) : width) ?? 0) + _m.vertical);

  @override
  Size computeDryLayout(BoxConstraints constraints) => child == null ? _outer(constraints, Size.zero) : _outer(constraints, child!.getDryLayout(_inner(constraints)));

  @override
  void performLayout() {
    final c = child;
    if (c == null) {
      size = _outer(constraints, Size.zero);
      return;
    }
    c.layout(_inner(constraints), parentUsesSize: true);
    size = _outer(constraints, c.size);
    final m = _m;
    (c.parentData! as BoxParentData).offset = Offset(m.left, m.top);
  }
}

/// Contains layout failures of a node's subtree: an exception thrown while laying out a descendant (bad sizes, a
/// block that asserts) makes this node render nothing — reported once through [onError] — instead of cascading
/// "RenderBox was not laid out" up to the screen.
class LayoutErrorBoundary extends SingleChildRenderObjectWidget {
  const LayoutErrorBoundary({super.key, this.onError, super.child});
  final void Function(Object error)? onError;

  /// tests that want to see the original exceptions
  static bool debugForwardErrors = false;

  @override
  RenderLayoutErrorBoundary createRenderObject(BuildContext context) => RenderLayoutErrorBoundary(onError);

  @override
  void updateRenderObject(BuildContext context, RenderLayoutErrorBoundary renderObject) => renderObject.onError = onError;
}

class RenderLayoutErrorBoundary extends RenderProxyBox {
  RenderLayoutErrorBoundary(this.onError);
  void Function(Object error)? onError;
  bool _failed = false;
  bool get failed => _failed;

  @override
  void performLayout() {
    final c = child;
    if (c == null) {
      size = constraints.smallest;
      return;
    }
    Object? error;
    final prev = FlutterError.onError;
    FlutterError.onError = (d) {
      error ??= d.exception;
      if (LayoutErrorBoundary.debugForwardErrors) prev?.call(d);
    };
    try {
      c.layout(constraints, parentUsesSize: true);
    } catch (e) {
      error ??= e;
    } finally {
      FlutterError.onError = prev;
    }
    final ok = error == null && c.hasSize && c.size.isFinite;
    _failed = !ok;
    if (ok) {
      size = constraints.constrain(c.size);
      return;
    }
    size = constraints.smallest;
    final cb = onError, e = error ?? StateError('layout failed');
    if (cb != null) scheduleMicrotask(() => cb(e));
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (!_failed) super.paint(context, offset);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) => !_failed && super.hitTestChildren(result, position: position);

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    if (!_failed) super.visitChildrenForSemantics(visitor);
  }
}
