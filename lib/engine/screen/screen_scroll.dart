// The screen's vertical scroll offset, shared with the blocks that follow it (docs/PRODUCT_LAYOUTS.md §1 `parallax`, §6 app bar).
//
// `ScreenHost` already listens to its body's scroll notifications for the transparent app bar and the edge-to-edge status bar; the same
// `ValueNotifier` is handed to the app bar and published here, so every consumer reads ONE offset source. A consumer listens to the
// `ValueListenable` itself (a `ValueListenableBuilder` or a render object): nothing above it rebuilds on a scroll tick, and the
// provider never notifies its dependents (the listenable instance does not change during a screen's life).
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Inherited access to the screen's vertical scroll offset (`ScrollMetrics.pixels` of the body; 0 at the top, may be negative while
/// an iOS overscroll pulls the content down).
class ScreenScroll extends InheritedWidget {
  const ScreenScroll({super.key, required this.offset, required super.child});

  final ValueListenable<double> offset;

  /// The offset of the enclosing screen, or null outside a screen (previews, tests, a screen that does not scroll vertically).
  static ValueListenable<double>? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<ScreenScroll>()?.offset;

  @override
  bool updateShouldNotify(ScreenScroll old) => old.offset != offset;
}

/// Fraction of the scroll offset a parallax gallery moves down by (it travels at half the speed of the page).
const double kParallaxFactor = 0.5;

/// How far the content of a parallax box of [height] moves down for a page scrolled by [scroll]: `factor × clamp(scroll, 0, height)`.
/// Negative, NaN and infinite inputs are safe (0 / the clamp).
double parallaxShift(double scroll, double height, {double factor = kParallaxFactor}) {
  if (scroll.isNaN || height.isNaN || height <= 0 || scroll <= 0) return 0;
  return factor * math.min(scroll, height);
}

/// Paints its child translated down by [parallaxShift] of the screen's scroll offset. It does not clip (wrap it in a `ClipRect`) and
/// never changes the layout. The shift is 0 unless the box sits at the top of a vertically scrolling viewport (its leading edge at the
/// content start, give or take [topTolerance] + 1 px): below something else the shifted content would open a gap above itself.
class ParallaxBox extends SingleChildRenderObjectWidget {
  const ParallaxBox({super.key, required this.offset, this.topTolerance = 0, this.factor = kParallaxFactor, super.child});

  final ValueListenable<double> offset;
  final double topTolerance;
  final double factor;

  @override
  RenderParallaxBox createRenderObject(BuildContext context) => RenderParallaxBox(offset: offset, topTolerance: topTolerance, factor: factor);

  @override
  void updateRenderObject(BuildContext context, RenderParallaxBox renderObject) {
    renderObject
      ..offset = offset
      ..topTolerance = topTolerance
      ..factor = factor;
  }
}

class RenderParallaxBox extends RenderProxyBox {
  RenderParallaxBox({required ValueListenable<double> offset, double topTolerance = 0, double factor = kParallaxFactor})
      : _offset = offset,
        _topTolerance = topTolerance,
        _factor = factor;

  ValueListenable<double> _offset;
  double _topTolerance;
  double _factor;
  bool? _atTop;
  double _shift = 0;

  /// Translation applied by the last paint (what hit testing and `applyPaintTransform` use).
  @visibleForTesting
  double get shift => _shift;

  ValueListenable<double> get offset => _offset;
  set offset(ValueListenable<double> v) {
    if (identical(v, _offset)) return;
    if (attached) {
      _offset.removeListener(_tick);
      v.addListener(_tick);
    }
    _offset = v;
    markNeedsPaint();
  }

  set topTolerance(double v) {
    if (v == _topTolerance) return;
    _topTolerance = v;
    _atTop = null;
    markNeedsPaint();
  }

  set factor(double v) {
    if (v == _factor) return;
    _factor = v;
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _offset.addListener(_tick);
  }

  @override
  void detach() {
    _offset.removeListener(_tick);
    super.detach();
  }

  @override
  void performLayout() {
    _atTop = null;
    super.performLayout();
  }

  void _tick() {
    if (_computeShift() != _shift) markNeedsPaint();
  }

  bool _isAtTop() {
    final cached = _atTop;
    if (cached != null) return cached;
    final viewport = RenderAbstractViewport.maybeOf(this);
    if (viewport is! RenderViewportBase || viewport.axis != Axis.vertical || !attached || !hasSize) return false;
    try {
      // the scroll offset at which this box's leading edge meets the viewport's: its distance from the start of the content
      final contentTop = viewport.getOffsetToReveal(this, 0).offset;
      return _atTop = contentTop <= _topTolerance + 1;
    } catch (_) {
      return false;
    }
  }

  double _computeShift() {
    final o = _offset.value;
    if (!(o > 0)) {
      // back at the top: the position is measured afresh the next time the page scrolls
      _atTop = null;
      return 0;
    }
    if (!hasSize || !_isAtTop()) return 0;
    return parallaxShift(o, size.height, factor: _factor);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final c = child;
    if (c == null) return;
    _shift = _computeShift();
    context.paintChild(c, offset + Offset(0, _shift));
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final c = child;
    if (c == null) return false;
    return result.addWithPaintOffset(offset: Offset(0, _shift), position: position, hitTest: (r, p) => c.hitTest(r, position: p));
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    transform.translateByDouble(0, _shift, 0, 1);
  }
}
