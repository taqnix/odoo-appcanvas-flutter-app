// Pinned (sticky) blocks (docs/QUICKCOMMERCE.md §12, docs/ENGINE.md "Pinned blocks"): `style.sticky` on any node and
// `tabs.stickyBar`. Everything is optional: a screen without those fields never creates a [StickyController] and renders as before.
//
// Moving parts (one set per screen, owned by ScreenHost):
//  * [StickyController]  the registry of the pinnable items of the screen + the scroll controller of the body. On every scroll tick it
//    runs the pure [computePinned] over the cached in-flow geometry (no widget work, no setState unless the pinned set or a pinned
//    position changed); after every frame it re-measures the in-flow boxes (RenderBox -> scroll viewport) so layout changes follow.
//  * [StickyAnchor]     wraps the in-flow widget of a `style.sticky` node and registers a GlobalKey with the scope (tabs register their
//    bar themselves, see blocks/layout.dart).
//  * [StickyViewport]   the scroll view + the overlay layer drawn above it (below the app bar / the status-bar strip) that shows the
//    pinned copies: a flat Material (stickyBackground -> own solid background -> page colour), a 1 px divider and the elevation-sm
//    shadow that fade in over 120 ms, ExcludeSemantics, no edge / radius / clip.
//  * markers            [PinnedCopyMarker] (inside a copy: nothing registers, no GlobalKeys), [StickyBlocker] (repeaters, horizontal
//    scrollers, carousels: pinning is not supported there) and an "inside a sticky node" marker (the outermost sticky node wins).
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show SliverMultiBoxAdaptorParentData;
import 'package:flutter/scheduler.dart';

import '../../core/json.dart';
import '../contracts.dart';
import '../render/layout_parent.dart';
import '../render/node_view.dart';
import '../render/style_box.dart' show fillOf;
import 'pin_math.dart';

/// Fade of the divider / shadow when an item pins and of the whole copy when it releases.
const Duration kPinFade = Duration(milliseconds: 120);

/// Size of one pinned stack (the validator warns beyond it, the app ignores the extras).
const int kMaxPinned = 3;

// ---------------------------------------------------------------------------------------------------------------------
// Static analysis of a screen definition
// ---------------------------------------------------------------------------------------------------------------------

bool _stickyFlag(JsonMap? style) => style != null && style['sticky'] == true;

bool _selfPinnable(Node n) {
  final tablet = asMap(n.responsive?['tablet']);
  if (_stickyFlag(n.style) || _stickyFlag(asMap(tablet['style']))) return true;
  if (n.type == 'tabs') {
    bool maybe(Object? v) => v == true || v is String; // a binding is decided at build time
    return maybe(n.props['stickyBar']) || maybe(asMap(tablet['props'])['stickyBar']);
  }
  return false;
}

final Expando<bool> _containsCache = Expando('containsSticky');

/// Whether [n] or anything below it can be pinned (`style.sticky`, or a `tabs` with `stickyBar`). Cached per node.
bool nodeContainsSticky(Node n) => _containsCache[n] ??= _selfPinnable(n) || n.children.any(nodeContainsSticky) || n.slots.values.any((l) => l.any(nodeContainsSticky));

final Expando<Map<String, int>> _orderCache = Expando('stickyOrder');

/// Document order of the node ids of a screen body (pre-order): decides how pinned items stack and which three win.
Map<String, int> stickyOrderOf(Node body) => _orderCache[body] ??= () {
      final out = <String, int>{};
      var i = 0;
      void walk(Node n) {
        out.putIfAbsent(n.id, () => i++);
        for (final c in n.children) {
          walk(c);
        }
        for (final l in n.slots.values) {
          for (final c in l) {
            walk(c);
          }
        }
      }

      walk(body);
      return out;
    }();

/// Nodes derived from another one for rendering (the edge-to-edge top inset): the copy of a pinned node is made from the original.
final Expando<Node> derivedFrom = Expando('derivedFrom');

const Set<String> _notInCopy = {'sticky', 'stickyBackground', 'background', 'edge', 'radius', 'clip', 'inset', 'shadow', 'flex'};

JsonMap _flatStyle(JsonMap s) => {for (final e in s.entries) if (!_notInCopy.contains(e.key)) e.key: e.value};

final Expando<Node> _copyCache = Expando('pinnedCopy');

/// The node drawn in the pinned copy: the same node without what makes no sense on a flat bar (docs/QUICKCOMMERCE.md §12: edge, radius and
/// clip are not applied; the fill is painted by the bar itself; inset / flex are layout in the parent that the copy does not have).
Node pinnedCopyNode(Node n) => _copyCache[n] ??= () {
      JsonMap? responsive = n.responsive;
      final tablet = asMap(responsive?['tablet']);
      final tabletStyle = asMap(tablet['style']);
      if (tabletStyle.isNotEmpty) {
        responsive = {...?responsive, 'tablet': {...tablet, 'style': _flatStyle(tabletStyle)}};
      }
      return Node(id: n.id, type: n.type, props: n.props, style: _flatStyle(n.style), children: n.children, slots: n.slots, visible: n.visible, action: n.action, responsive: responsive);
    }();

// ---------------------------------------------------------------------------------------------------------------------
// Markers
// ---------------------------------------------------------------------------------------------------------------------

abstract class _Marker extends InheritedWidget {
  const _Marker({super.key, required super.child});
  @override
  bool updateShouldNotify(covariant InheritedWidget old) => false;
}

/// The subtree is the pinned copy of a node: nothing in it registers with the scope and it takes no GlobalKey (the in-flow node owns them).
class PinnedCopyMarker extends _Marker {
  const PinnedCopyMarker({super.key, required super.child});
  static bool inside(BuildContext c) => c.getInheritedWidgetOfExactType<PinnedCopyMarker>() != null;
}

/// Pinning is not supported below this widget (repeater items, data scopes, horizontal scrollers, carousels).
class StickyBlocker extends _Marker {
  const StickyBlocker({super.key, required super.child});
}

class _StickyInside extends _Marker {
  const _StickyInside({required super.child});
}

/// Gives the blocks below it access to the screen's [StickyController].
class StickyScope extends InheritedWidget {
  const StickyScope({super.key, required this.controller, required super.child});
  final StickyController controller;

  /// The controller a node at [c] may register with; null where pinning does not apply (no scope: bottom / floating regions, screens that
  /// do not scroll; blocked: repeaters and nested scrollers).
  static StickyController? of(BuildContext c) {
    final s = c.getInheritedWidgetOfExactType<StickyScope>();
    if (s == null || c.getInheritedWidgetOfExactType<StickyBlocker>() != null) return null;
    return s.controller;
  }

  /// Below an in-flow sticky node: nested sticky nodes are ignored (the outermost one is pinned, with everything inside it).
  static bool insideSticky(BuildContext c) => c.getInheritedWidgetOfExactType<_StickyInside>() != null;

  @override
  bool updateShouldNotify(StickyScope old) => controller != old.controller;
}

// ---------------------------------------------------------------------------------------------------------------------
// Controller
// ---------------------------------------------------------------------------------------------------------------------

/// One pinnable item of the screen: its in-flow boxes (to measure) and what its pinned copy shows.
class StickyEntry {
  StickyEntry({required this.id, required this.flowKey, this.barKey, required this.content, this.stickyBackground, this.background});

  final String id;

  /// The in-flow box of the item (a `style.sticky` node; the content of a `tabs`: its top is the top of the bar, its bottom the end of the tabs).
  final GlobalKey flowKey;

  /// `tabs.stickyBar`: the in-flow tab bar (height and horizontal extent of the pinned bar).
  final GlobalKey? barKey;

  /// What the pinned copy shows inside its frame (a stable widget instance: the subtree is not rebuilt while it is pinned).
  Widget content;

  /// Raw `style.stickyBackground` / `style.background` of the node (Fills, resolved with the theme when the copy is built).
  Object? stickyBackground;
  Object? background;

  // measured by the controller
  int seq = 0;
  bool measured = false;
  double contentTop = 0;
  double height = 0;
  double left = 0;
  double width = 0;
  double? contentBottom;
}

class StickyController {
  StickyController() {
    scroll.addListener(recompute);
  }

  /// The body's scroll controller (ScreenHost also installs it as the primary one, so the iOS status-bar tap keeps working).
  final ScrollController scroll = ScrollController();

  /// Key of the box the in-flow positions are measured against (the scroll view's area).
  final GlobalKey viewportKey = GlobalKey(debugLabel: 'sticky.viewport');

  /// What is pinned right now (changes only when the set or a position changes).
  final ValueNotifier<List<Pinned>> pinned = ValueNotifier(const []);

  /// Bumped when a pinned copy has to be rebuilt (its node changed, its measured box changed).
  final ValueNotifier<int> revision = ValueNotifier(0);

  /// Pin line in viewport coordinates (the top padding of the body: status bar / app bar).
  double pinLine = 0;

  /// Document order of the node ids of the screen.
  Map<String, int> order = const {};

  final Map<String, StickyEntry> _entries = {};
  final Map<String, ValueNotifier<int>> _selections = {};
  bool _disposed = false;
  bool _armed = false;
  int _seq = 0;

  StickyEntry? entry(String id) => _entries[id];
  Iterable<StickyEntry> get entries => _entries.values;

  /// One selection per `tabs` node, shared by the in-flow bar, the pinned bar, the panel switcher and the copies of the node.
  ValueNotifier<int> selection(String id, int initial) => _selections.putIfAbsent(id, () => ValueNotifier(initial));

  void register(StickyEntry e) {
    if (_disposed) return;
    e.seq = _seq++;
    _entries[e.id] = e;
    _arm();
  }

  void unregister(StickyEntry e) {
    if (_disposed || !identical(_entries[e.id], e)) return;
    _entries.remove(e.id);
    _arm();
  }

  /// A pinned copy must be rebuilt (after the frame: never notifies while building).
  void invalidate() {
    if (_disposed) return;
    _arm();
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!_disposed) revision.value++;
    });
  }

  /// After every frame while something is registered (post-frame callbacks do not schedule frames: nothing runs while the screen is idle).
  void _arm() {
    if (_armed || _disposed) return;
    _armed = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _armed = false;
      if (_disposed) return;
      measure();
      if (_entries.isNotEmpty) _arm();
    });
  }

  double _pixels() {
    for (final p in scroll.positions) {
      if (p.hasPixels && p.axis == Axis.vertical) return p.pixels;
    }
    return 0;
  }

  static bool _near(double a, double b) => (a - b).abs() < 0.01;

  /// Re-reads the in-flow boxes of every entry (relative to the scroll viewport, converted to scroll-content coordinates so that a scroll
  /// tick only needs the scroll offset), then recomputes. Entries that are not laid out right now (their sliver item is kept alive but
  /// scrolled far away) keep their last position. Never throws.
  void measure() {
    if (_disposed) return;
    try {
      final vp = viewportKey.currentContext?.findRenderObject();
      if (vp is RenderBox && vp.attached && vp.hasSize) {
        final px = _pixels();
        var geometry = false;
        for (final e in _entries.values) {
          if (_measureEntry(e, vp, px)) geometry = true;
        }
        if (geometry) revision.value++;
      }
    } catch (_) {
      // measuring is best effort
    }
    recompute();
  }

  /// A sliver item that is kept alive while scrolled out of the cache is not laid out: its transform is meaningless (NaN), the entry keeps
  /// its last measured position.
  static bool _laidOut(RenderObject r) {
    for (RenderObject? o = r; o != null; o = o.parent) {
      final pd = o.parentData;
      if (pd is SliverMultiBoxAdaptorParentData) return !pd.keptAlive;
    }
    return true;
  }

  bool _measureEntry(StickyEntry e, RenderBox vp, double px) {
    try {
      final flow = e.flowKey.currentContext?.findRenderObject();
      if (flow is! RenderBox || !flow.attached || !flow.hasSize || !_laidOut(flow)) return false;
      final fo = flow.localToGlobal(Offset.zero, ancestor: vp);
      if (!fo.dx.isFinite || !fo.dy.isFinite) return false;
      var top = fo.dy, left = fo.dx, width = flow.size.width, height = flow.size.height;
      double? bottom;
      final barKey = e.barKey;
      if (barKey != null) {
        final bar = barKey.currentContext?.findRenderObject();
        if (bar is! RenderBox || !bar.attached || !bar.hasSize) return false;
        final bo = bar.localToGlobal(Offset.zero, ancestor: vp);
        if (!bo.dx.isFinite || !bo.dy.isFinite) return false;
        top = bo.dy;
        left = bo.dx;
        width = bar.size.width;
        height = bar.size.height;
        bottom = fo.dy + flow.size.height + px;
      }
      final contentTop = top + px;
      final same = e.measured && _near(e.contentTop, contentTop) && _near(e.height, height) && _near(e.left, left) && _near(e.width, width) && ((e.contentBottom == null && bottom == null) || (e.contentBottom != null && bottom != null && _near(e.contentBottom!, bottom)));
      if (same) return false;
      final shapeChanged = !e.measured || !_near(e.height, height) || !_near(e.left, left) || !_near(e.width, width);
      e
        ..measured = true
        ..contentTop = contentTop
        ..height = height
        ..left = left
        ..width = width
        ..contentBottom = bottom;
      return shapeChanged;
    } catch (_) {
      return false;
    }
  }

  List<StickyEntry> _sorted() {
    final list = _entries.values.toList();
    list.sort((a, b) {
      final oa = order[a.id] ?? 1 << 30, ob = order[b.id] ?? 1 << 30;
      return oa != ob ? oa.compareTo(ob) : a.seq.compareTo(b.seq);
    });
    return list;
  }

  /// Pure recomputation from the cached geometry and the current scroll offset (every scroll tick).
  void recompute() {
    if (_disposed) return;
    if (_entries.isEmpty) {
      if (pinned.value.isNotEmpty) pinned.value = const [];
      return;
    }
    final px = _pixels();
    final items = [
      for (final e in _sorted())
        PinItem(
          id: e.id,
          top: e.measured ? e.contentTop - px : double.infinity,
          height: e.measured ? e.height : 0,
          bottomLimit: e.measured && e.contentBottom != null ? e.contentBottom! - px : null,
        ),
    ];
    final next = computePinned(items, pinLine, max: kMaxPinned);
    final prev = pinned.value;
    var same = next.length == prev.length;
    for (var i = 0; same && i < next.length; i++) {
      final a = next[i], b = prev[i];
      same = a.id == b.id && _near(a.y, b.y) && _near(a.pushOffset, b.pushOffset);
    }
    if (!same) pinned.value = next;
  }

  void dispose() {
    _disposed = true;
    scroll.removeListener(recompute);
    scroll.dispose();
    pinned.dispose();
    revision.dispose();
    for (final s in _selections.values) {
      s.dispose();
    }
    _selections.clear();
    _entries.clear();
  }
}

// ---------------------------------------------------------------------------------------------------------------------
// In-flow side
// ---------------------------------------------------------------------------------------------------------------------

/// The in-flow widget of a node with `style.sticky`: registers it with the screen's [StickyController]. Outside a scope (or in a copy, a
/// repeater, a horizontal scroller, below another sticky node) it is transparent.
class StickyAnchor extends StatefulWidget {
  const StickyAnchor({super.key, required this.node, required this.style, required this.child});

  /// The node as rendered (an edge-to-edge screen renders its first child with extra top padding: the copy is made from the original).
  final Node node;

  /// style with the tablet override merged
  final JsonMap style;
  final Widget child;

  @override
  State<StickyAnchor> createState() => _StickyAnchorState();
}

class _StickyAnchorState extends State<StickyAnchor> {
  final GlobalKey _flow = GlobalKey(debugLabel: 'sticky.flow');
  StickyController? _ctl;
  StickyEntry? _entry;
  Node? _origin;

  Node get _originalNode => derivedFrom[widget.node] ?? widget.node;

  Widget _content(Node origin) => PinnedCopyMarker(child: LayoutParent(axis: LayoutAxis.list, child: NodeView(pinnedCopyNode(origin), key: ValueKey('pin:${origin.id}'))));

  @override
  void initState() {
    super.initState();
    final ctl = StickyScope.of(context);
    if (ctl == null || PinnedCopyMarker.inside(context) || StickyScope.insideSticky(context)) return;
    final origin = _origin = _originalNode;
    _ctl = ctl;
    _entry = StickyEntry(id: widget.node.id, flowKey: _flow, content: _content(origin), stickyBackground: widget.style['stickyBackground'], background: widget.style['background']);
    ctl.register(_entry!);
  }

  @override
  void didUpdateWidget(StickyAnchor old) {
    super.didUpdateWidget(old);
    final e = _entry;
    if (e == null) return;
    final origin = _originalNode;
    var changed = false;
    if (!identical(origin, _origin)) {
      _origin = origin;
      e.content = _content(origin);
      changed = true;
    }
    if (!identical(e.stickyBackground, widget.style['stickyBackground']) || !identical(e.background, widget.style['background'])) {
      e.stickyBackground = widget.style['stickyBackground'];
      e.background = widget.style['background'];
      changed = true;
    }
    if (changed) _ctl?.invalidate();
  }

  @override
  void dispose() {
    final e = _entry;
    if (e != null) _ctl?.unregister(e);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _entry == null ? widget.child : _StickyInside(child: KeyedSubtree(key: _flow, child: widget.child));
}

/// Drawn by `StyleBox` around the box of a pinned node: while the node is pinned the in-flow box is not painted (it keeps its layout space and
/// its semantics). Without it the part of the node that has scrolled above the pin line would stay visible in the status-bar area of an
/// edge-to-edge screen (a hero header runs under it), right above its own pinned copy.
class PinHide extends StatelessWidget {
  const PinHide({super.key, required this.id, required this.child});
  final String id;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = StickyScope.of(context);
    if (c == null || c.entry(id) == null) return child;
    return ValueListenableBuilder<List<Pinned>>(
      valueListenable: c.pinned,
      child: child,
      builder: (context, pinned, child) => Opacity(opacity: pinned.any((p) => p.id == id) ? 0 : 1, alwaysIncludeSemantics: true, child: child),
    );
  }
}

/// Keeps a body child that contains pinnable nodes alive while it is scrolled out of the sliver's cache: its in-flow widgets stay registered.
class StickyKeepAlive extends StatefulWidget {
  const StickyKeepAlive({super.key, required this.child});
  final Widget child;
  @override
  State<StickyKeepAlive> createState() => _StickyKeepAliveState();
}

class _StickyKeepAliveState extends State<StickyKeepAlive> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

// ---------------------------------------------------------------------------------------------------------------------
// The scroll view + the pinned layer
// ---------------------------------------------------------------------------------------------------------------------

/// The body's scroll view with the pinned copies drawn above it. Its parent decides what covers the top (status bar strip, app bar).
class StickyViewport extends StatelessWidget {
  const StickyViewport({super.key, required this.controller, required this.pageColor, required this.child});

  final StickyController controller;

  /// Colour behind the body (screen background, else the theme background): the fallback fill of a pinned copy.
  final Color pageColor;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    // whatever covers the top of the body (status bar of an edge-to-edge screen, a transparent app bar) is its top padding; an opaque
    // app bar or a SafeArea has already consumed it, so the body then starts at the pin line
    controller.pinLine = MediaQuery.paddingOf(context).top;
    // the scope also covers the layer: the copies of a node look their controller up too (shared tab selection); nothing inside a copy
    // registers (PinnedCopyMarker)
    return StickyScope(
      controller: controller,
      child: Stack(
        fit: StackFit.expand,
        children: [
          KeyedSubtree(key: controller.viewportKey, child: child),
          Positioned.fill(child: _StickyLayer(controller: controller, pageColor: pageColor)),
        ],
      ),
    );
  }
}

class _Slot {
  _Slot(this.id);
  final String id;
  double y = 0;
  bool released = false;
}

class _StickyLayer extends StatefulWidget {
  const _StickyLayer({required this.controller, required this.pageColor});
  final StickyController controller;
  final Color pageColor;

  @override
  State<_StickyLayer> createState() => _StickyLayerState();
}

class _StickyLayerState extends State<_StickyLayer> {
  final Map<String, _Slot> _slots = {};
  late final Listenable _listenable = Listenable.merge([widget.controller.pinned, widget.controller.revision]);
  bool _deferred = false;

  @override
  void initState() {
    super.initState();
    _sync();
    _listenable.addListener(_onChanged);
  }

  @override
  void dispose() {
    _listenable.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (!mounted) return;
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      if (_deferred) return;
      _deferred = true;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        _deferred = false;
        if (mounted) _onChanged();
      });
      return;
    }
    setState(_sync);
  }

  void _sync() {
    final next = widget.controller.pinned.value;
    final ids = {for (final p in next) p.id};
    for (final s in _slots.values) {
      if (!ids.contains(s.id)) s.released = true;
    }
    for (final p in next) {
      final s = _slots.putIfAbsent(p.id, () => _Slot(p.id));
      s.released = false;
      s.y = p.y;
    }
  }

  void _gone(String id) {
    final s = _slots[id];
    if (s == null || !s.released || !mounted) return;
    setState(() => _slots.remove(id));
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    _slots.removeWhere((id, _) => c.entry(id) == null);
    if (_slots.isEmpty) return const SizedBox.shrink();
    // painted last-in-document first: an earlier pinned item is above a later one, so a tab bar that is pushed up slides UNDER the item
    // pinned above it (iOS section-header behaviour) instead of over it
    final slots = _slots.values.toList()
      ..sort((a, b) {
        final oa = c.order[a.id] ?? 1 << 30, ob = c.order[b.id] ?? 1 << 30;
        return ob.compareTo(oa);
      });
    return ClipRect(
      clipper: _PinLineClip(c.pinLine),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (final s in slots)
            Positioned(
              key: ValueKey('sticky.pin.${s.id}'),
              top: s.y,
              left: 0,
              right: 0,
              child: _PinnedSlot(entry: c.entry(s.id)!, released: s.released, pageColor: widget.pageColor, onGone: _gone),
            ),
        ],
      ),
    );
  }
}

class _PinLineClip extends CustomClipper<Rect> {
  const _PinLineClip(this.top);
  final double top;
  @override
  Rect getClip(Size size) => Rect.fromLTRB(0, top, size.width, size.height < top ? top : size.height);
  @override
  bool shouldReclip(_PinLineClip old) => old.top != top;
}

/// One pinned copy: the flat frame (fill, divider, shadow) around the entry's content, aligned with the in-flow box.
class _PinnedSlot extends StatefulWidget {
  const _PinnedSlot({required this.entry, required this.released, required this.pageColor, required this.onGone});
  final StickyEntry entry;
  final bool released;
  final Color pageColor;
  final ValueChanged<String> onGone;

  @override
  State<_PinnedSlot> createState() => _PinnedSlotState();
}

class _PinnedSlotState extends State<_PinnedSlot> with TickerProviderStateMixin {
  /// 0 -> 1 when the copy pins: divider and shadow fade in
  late final AnimationController _decor = AnimationController(vsync: this, duration: kPinFade)..forward();

  /// 0 -> 1 when it releases: the whole copy fades out where it was
  late final AnimationController _gone = AnimationController(vsync: this, duration: kPinFade);

  @override
  void initState() {
    super.initState();
    _gone.addStatusListener((s) {
      if (s == AnimationStatus.completed) widget.onGone(widget.entry.id);
    });
    if (widget.released) _gone.forward();
  }

  @override
  void didUpdateWidget(_PinnedSlot old) {
    super.didUpdateWidget(old);
    if (widget.released != old.released) {
      if (widget.released) {
        _gone.forward();
      } else {
        _gone.reverse();
        if (_decor.status != AnimationStatus.completed) _decor.forward();
      }
    }
  }

  @override
  void dispose() {
    _decor.dispose();
    _gone.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final e = widget.entry;
    final sticky = fillOf(e.stickyBackground, t);
    final own = fillOf(e.background, t);
    Color? color = sticky.color;
    Gradient? gradient = sticky.gradient;
    DecorationImage? image = sticky.image;
    if (color == null && gradient == null && image == null && own.color != null && own.color!.a > 0) color = own.color;
    // the page colour is always underneath: a translucent fill never lets the content show through
    final base = color == null ? widget.pageColor : Color.alphaBlend(color, widget.pageColor);
    final hasPaint = gradient != null || image != null;

    Widget body = Stack(
      children: [
        Padding(
          padding: EdgeInsets.only(left: e.left),
          child: Align(alignment: Alignment.topLeft, child: SizedBox(width: e.width, height: e.height, child: e.content)),
        ),
        Positioned(left: 0, right: 0, bottom: 0, height: 1, child: IgnorePointer(child: FadeTransition(key: const ValueKey('sticky.divider'), opacity: _decor, child: ColoredBox(color: t.border)))),
      ],
    );
    if (hasPaint) body = DecoratedBox(decoration: BoxDecoration(gradient: gradient, image: image), child: body);
    final shadows = t.shadow('sm');
    return ExcludeSemantics(
      child: FadeTransition(
        opacity: ReverseAnimation(_gone),
        child: RepaintBoundary(
          child: AnimatedBuilder(
            animation: _decor,
            builder: (context, child) => CustomPaint(painter: _PinShadowPainter(shadows, _decor.value), child: child),
            child: Material(type: MaterialType.canvas, color: base, child: body),
          ),
        ),
      ),
    );
  }
}

/// The soft shadow under a pinned copy (only outside its box, so a translucent fill is not darkened).
class _PinShadowPainter extends CustomPainter {
  _PinShadowPainter(this.shadows, this.fade);
  final List<BoxShadow> shadows;
  final double fade;

  @override
  void paint(Canvas canvas, Size size) {
    if (fade <= 0 || shadows.isEmpty) return;
    final rect = Offset.zero & size;
    canvas.save();
    canvas.clipRect(rect, clipOp: ui.ClipOp.difference);
    for (final s in shadows) {
      final paint = Paint()
        ..color = s.color.withValues(alpha: s.color.a * fade)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, s.blurSigma);
      canvas.drawRect(rect.shift(s.offset).inflate(s.spreadRadius), paint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PinShadowPainter old) => old.fade != fade || old.shadows.length != shadows.length || (shadows.isNotEmpty && old.shadows.first != shadows.first);
}
