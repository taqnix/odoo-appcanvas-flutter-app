// Pure pin computation of the pinned (sticky) blocks (docs/QUICKCOMMERCE.md §12, docs/ENGINE.md "Pinned blocks"): given the
// in-flow geometry of the sticky items of one screen it returns which of them are pinned, where, and how far each is pushed up.
// No widgets, no state: the designer's Preview mode has the same function (same inputs, same outputs).

/// One pinnable item in its in-flow position. All numbers are logical px in the coordinate system of the scroll viewport
/// (y = 0 is the top edge of the viewport, growing downwards), the same one [computePinned]'s `pinLine` is expressed in.
class PinItem {
  const PinItem({required this.id, required this.top, required this.height, this.bottomLimit});

  final String id;

  /// Where the in-flow item starts right now (negative: scrolled above the viewport).
  final double top;

  /// Height of the item (the pinned copy occupies the same height).
  final double height;

  /// `tabs.stickyBar`: the bottom of the region the bar belongs to (the end of the tabs). The pinned bar is pushed up with it as
  /// it approaches (iOS section-header behaviour) and released once the region is above the pin line. `null` = the item stays
  /// pinned for good (a `style.sticky` node).
  final double? bottomLimit;
}

/// A pinned item: its pinned position `y` (viewport coordinates, the top edge of the pinned copy) and how far the push-off moved
/// it up from its stacked position (`pushOffset >= 0`, `0` for an item that is not being pushed).
class Pinned {
  const Pinned(this.id, this.y, [this.pushOffset = 0]);

  final String id;
  final double y;
  final double pushOffset;

  @override
  bool operator ==(Object other) => other is Pinned && other.id == id && other.y == y && other.pushOffset == pushOffset;

  @override
  int get hashCode => Object.hash(id, y, pushOffset);

  @override
  String toString() => 'Pinned($id, y: $y, push: $pushOffset)';
}

/// Which of [items] (in DOCUMENT ORDER) are pinned for a pin line at [pinLine], and where.
///
/// * Only the first [max] items (document order; the extras of a screen with more are ignored) take part.
/// * An item is pinned while its in-flow `top` is above the pin line (`top < pinLine`) and stays pinned until it is back at or
///   below it. An item with a `bottomLimit` is also released once that limit has reached the pin line (the region it belongs to
///   is entirely above).
/// * Pinned items stack downwards in document order: the first sits at the pin line, each next one right below the previous
///   one (the bottom edge of the previous pinned item, after its own push-off).
/// * Push-off: an item with a `bottomLimit` never extends below it: when the stacked position would put its bottom edge below
///   the limit it is moved up (`y = bottomLimit - height`) and `pushOffset` is the distance it was moved. The items after it
///   follow the pushed item upwards.
/// * Items with a non-finite number, a height of 0 or less, or that are pushed out of sight completely are not pinned.
List<Pinned> computePinned(List<PinItem> items, double pinLine, {int max = 3}) {
  if (items.isEmpty || max <= 0 || !pinLine.isFinite) return const [];
  final out = <Pinned>[];
  var stack = 0.0; // bottom edge of what is pinned so far, relative to the pin line
  final count = items.length < max ? items.length : max;
  for (var i = 0; i < count; i++) {
    final it = items[i];
    if (!it.top.isFinite || !it.height.isFinite || it.height <= 0) continue;
    if (it.top >= pinLine) continue;
    var y = pinLine + stack;
    var push = 0.0;
    final limit = it.bottomLimit;
    if (limit != null && limit.isFinite) {
      final maxY = limit - it.height;
      if (y > maxY) {
        push = y - maxY;
        y = maxY;
      }
      if (push >= it.height) continue; // completely pushed out (behind what is stacked above it)
    }
    out.add(Pinned(it.id, y, push));
    stack += it.height - push;
  }
  return out;
}
