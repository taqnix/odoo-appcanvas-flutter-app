// Scroll-driven app bar (docs/PRODUCT_LAYOUTS.md §6): the pure mapping from the screen's vertical scroll offset to the
// four numbers an `appBar.scrollEffect: solidify` bar is drawn with. The designer's Preview implements the same formula
// independently; both follow the contract text literally: linear over 0..80 px.
//
//   offset 0      -> bar fully transparent, no title, round backings (circle style) at full strength, icons in the over-image colour
//   offset 0..80  -> the bar fades to its solid colour, the divider and the title fade in, the backings fade out, the icons
//                    turn from the over-image colour (appBar.foreground, else white) into the on-surface colour
//   offset >= 80  -> solid bar, divider, title, no backings, on-surface icons
import 'dart:math' as math;

import '../../core/json.dart';

/// Scroll distance (logical px) over which the bar solidifies.
const double kSolidifyExtent = 80;

/// What the app bar draws at one scroll offset. All values are 0..1.
class AppBarScroll {
  const AppBarScroll({required this.barOpacity, required this.titleOpacity, required this.backingOpacity, required this.iconT});

  /// Opacity of the solid bar colour; the 1 px divider under it fades in with the same value.
  final double barOpacity;

  /// Opacity of the title.
  final double titleOpacity;

  /// Opacity of the round button backings of the `circle` button style while the bar is see-through (they fade out).
  final double backingOpacity;

  /// 0 = icons in the over-image colour, 1 = icons in the on-surface colour (a linear colour blend in between).
  final double iconT;

  /// True once the bar is fully solid.
  bool get solid => barOpacity >= 1;

  @override
  bool operator ==(Object other) => other is AppBarScroll && other.barOpacity == barOpacity && other.titleOpacity == titleOpacity && other.backingOpacity == backingOpacity && other.iconT == iconT;

  @override
  int get hashCode => Object.hash(barOpacity, titleOpacity, backingOpacity, iconT);

  @override
  String toString() => 'AppBarScroll(bar: $barOpacity, title: $titleOpacity, backing: $backingOpacity, iconT: $iconT)';
}

/// Scroll offset -> (barOpacity, titleOpacity, backingOpacity, iconColourT). `t = clamp(offset / 80, 0, 1)`; the bar, the title and
/// the icon blend follow `t`, the backing follows `1 - t`. A negative offset (iOS overscroll), NaN and -infinity are 0, +infinity is 80.
AppBarScroll appBarScrollAt(double offset) {
  final o = offset.isNaN ? 0.0 : offset;
  final t = math.min(1.0, math.max(0.0, o / kSolidifyExtent));
  return AppBarScroll(barOpacity: t, titleOpacity: t, backingOpacity: 1 - t, iconT: t);
}

/// `appBar.scrollEffect`: `solidify` or (anything else, including a wrong type) `none`.
String appBarScrollEffectOf(JsonMap bar) => str(bar['scrollEffect']) == 'solidify' ? 'solidify' : 'none';

/// `appBar.buttonStyle`: `circle` or (anything else) `plain`.
String appBarButtonStyleOf(JsonMap bar) => str(bar['buttonStyle']) == 'circle' ? 'circle' : 'plain';

/// Whether the bar solidifies on scroll: only a `transparent` bar does (the other modes ignore the effect).
bool appBarSolidifies(JsonMap bar) => str(bar['mode'], 'default') == 'transparent' && appBarScrollEffectOf(bar) == 'solidify';
