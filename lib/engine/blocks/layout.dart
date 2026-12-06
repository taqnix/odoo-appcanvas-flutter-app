// Layout blocks (designer/src/canvas/renderer/layout.tsx semantics): region, column, row, stack, grid, scroller,
// carousel, tabs, tab.panel, accordion, accordion.item, section, spacer, divider.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/json.dart';
import '../../core/strings.dart';
import '../contracts.dart';
import '../render/layout_parent.dart';
import '../render/node_view.dart';
import '../render/style_box.dart';
import '../screen/sticky.dart';
import '../strings.dart';
import 'kit.dart';
import 'quick_commerce.dart' show particlesFillStack;
import '../app_icons.dart';

MainAxisAlignment mainAlignOf(String v) => switch (v) {
      'center' => MainAxisAlignment.center,
      'end' => MainAxisAlignment.end,
      'between' => MainAxisAlignment.spaceBetween,
      'around' => MainAxisAlignment.spaceAround,
      'evenly' => MainAxisAlignment.spaceEvenly,
      _ => MainAxisAlignment.start,
    };

CrossAxisAlignment crossAlignOf(String v) => switch (v) {
      'start' => CrossAxisAlignment.start,
      'center' => CrossAxisAlignment.center,
      'end' => CrossAxisAlignment.end,
      _ => CrossAxisAlignment.stretch,
    };

const Map<String, AlignmentDirectional> kAlign9 = {
  'topStart': AlignmentDirectional.topStart, 'topCenter': AlignmentDirectional.topCenter, 'topEnd': AlignmentDirectional.topEnd,
  'centerStart': AlignmentDirectional.centerStart, 'center': AlignmentDirectional.center, 'centerEnd': AlignmentDirectional.centerEnd,
  'bottomStart': AlignmentDirectional.bottomStart, 'bottomCenter': AlignmentDirectional.bottomCenter, 'bottomEnd': AlignmentDirectional.bottomEnd,
};

bool _hasDefiniteHeight(JsonMap style) {
  final h = style['height'];
  return h is num || h == 'fill' || (h is String && h.endsWith('%')) || dblOf(style['flex']) > 0 || style['aspectRatio'] is num;
}

bool _hasDefiniteWidth(JsonMap style) => style['width'] != null && style['width'] != 'auto';

/// A vertical flex of the node's children (column, region, panels, variants…).
Widget verticalFlex(NodeContextImpl n, {double gap = 0, String mainAlign = 'start', String crossAlign = 'stretch'}) {
  final parent = n.parent.axis;
  final cross = crossAlignOf(crossAlign);
  Widget col = LayoutParent(
    axis: LayoutAxis.v,
    columnCrossAlign: crossAlign,
    child: EngineFlex(
      direction: Axis.vertical,
      mainAxisSize: _hasDefiniteHeight(n.style) ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: mainAlignOf(mainAlign),
      crossAxisAlignment: cross,
      spacing: gap,
      children: n.children(),
    ),
  );
  // stretch needs a width: inside a row/scroller without an explicit width the column is as wide as its widest
  // child (CSS behaviour), which is what IntrinsicWidth computes
  if (cross == CrossAxisAlignment.stretch && (parent == LayoutAxis.h || parent == LayoutAxis.wrap) && !_hasDefiniteWidth(n.style)) {
    col = IntrinsicWidth(child: col);
  }
  return col;
}

Widget _region(BuildContext context, NodeContext n0) {
  final n = impl(n0);
  final rt = n.runtime;
  if (rt != null && rt.screen.floating?.id == n.node.id) {
    // floating overlay: children anchored bottom-end with 16 px padding, `inset` children positioned freely
    return n.styled(
      Padding(
        padding: const EdgeInsets.all(16),
        child: LayoutParent(axis: LayoutAxis.stack, child: Stack(alignment: AlignmentDirectional.bottomEnd, children: n.children())),
      ),
    );
  }
  return n.styled(verticalFlex(n));
}

Widget _column(BuildContext context, NodeContext n0) {
  final n = impl(n0);
  return n.styled(verticalFlex(n, gap: n.space('gap') ?? 0, mainAlign: n.option('mainAlign', fallback: 'start'), crossAlign: n.option('crossAlign', fallback: 'stretch')));
}

Widget _row(BuildContext context, NodeContext n0) {
  final n = impl(n0);
  final gap = n.space('gap') ?? 0;
  final main = n.option('mainAlign', fallback: 'start');
  final cross = n.option('crossAlign', fallback: 'center');
  if (n.flag('wrap')) {
    return n.styled(
      LayoutParent(
        axis: LayoutAxis.wrap,
        child: Wrap(
          spacing: gap,
          runSpacing: n.space('runGap') ?? 0,
          alignment: switch (main) {
            'center' => WrapAlignment.center,
            'end' => WrapAlignment.end,
            'between' => WrapAlignment.spaceBetween,
            'around' => WrapAlignment.spaceAround,
            'evenly' => WrapAlignment.spaceEvenly,
            _ => WrapAlignment.start,
          },
          crossAxisAlignment: switch (cross) { 'start' => WrapCrossAlignment.start, 'end' => WrapCrossAlignment.end, _ => WrapCrossAlignment.center },
          children: n.children(),
        ),
      ),
    );
  }
  final kids = n.visibleChildren();
  // per-child alignSelf / height:"fill" need a row as tall as its tallest child: stretch inside IntrinsicHeight
  final stretchAll = cross == 'stretch';
  final perChild = kids.any((k) {
    final s = k.style;
    final a = str(s['alignSelf']);
    return (a.isNotEmpty && a != 'auto') || s['height'] == 'fill';
  });
  final stretch = stretchAll || perChild;
  Widget row = LayoutParent(
    axis: LayoutAxis.h,
    crossStretch: perChild && !stretchAll,
    crossAlign: cross,
    child: EngineFlex(
      direction: Axis.horizontal,
      mainAxisSize: _hasDefiniteWidth(n.style) || main != 'start' ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: mainAlignOf(main),
      crossAxisAlignment: stretch ? CrossAxisAlignment.stretch : crossAlignOf(cross),
      spacing: gap,
      children: n.children(),
    ),
  );
  if (stretch && !_hasDefiniteHeight(n.style)) row = IntrinsicHeight(child: row);
  return n.styled(row);
}

Widget _stack(BuildContext context, NodeContext n0) {
  final n = impl(n0);
  final kids = n.visibleChildren();
  // a `particles` overlay without an explicit size fills the stack (positioned): it does not give the stack a size
  final anchored = kids.any((k) => !hasInset(k.style) && !(k.type == 'particles' && particlesFillStack(k.style)));
  Widget stack = LayoutParent(
    axis: LayoutAxis.stack,
    child: Stack(
      alignment: kAlign9[n.option('alignment')] ?? AlignmentDirectional.topStart,
      clipBehavior: n.flag('clip', fallback: true) ? Clip.hardEdge : Clip.none,
      children: n.children(),
    ),
  );
  // a stack of only positioned children has no intrinsic size: give it the designer's 160 px minimum height, and a
  // finite width where the parent gives none (a row, a scroller) — Stack asserts on unbounded constraints
  if (!anchored) {
    if (n.style['height'] == null && n.style['aspectRatio'] == null) stack = SizedBox(height: 160, child: stack);
    stack = CapUnboundedWidth(maxWidth: 160, child: stack);
  }
  return n.styled(stack);
}

Widget _grid(BuildContext context, NodeContext n0) {
  final n = impl(n0);
  final cols = n.number('columns', fallback: 2).toInt().clamp(1, 8);
  final gap = n.space('gap') ?? 0;
  final rowGap = n.space('rowGap') ?? 0;
  final ar = n.numberOrNull('cellAspectRatio');
  final kids = n.children();
  return n.styled(gridOf(kids, columns: cols, gap: gap, rowGap: rowGap, cellAspectRatio: ar));
}

/// Non-scrolling grid: rows of [columns] equal cells (CSS `repeat(n, minmax(0, 1fr))`).
Widget gridOf(List<Widget> kids, {required int columns, double gap = 0, double rowGap = 0, double? cellAspectRatio}) {
  final rows = <Widget>[];
  for (var i = 0; i < kids.length; i += columns) {
    final cells = <Widget>[];
    for (var j = 0; j < columns; j++) {
      final k = i + j < kids.length ? kids[i + j] : const SizedBox.shrink();
      final cell = cellAspectRatio != null && cellAspectRatio > 0 ? EngineAspectRatio(aspectRatio: cellAspectRatio, child: k) : k;
      cells.add(Expanded(child: cell));
    }
    rows.add(EngineFlex(direction: Axis.horizontal, crossAxisAlignment: CrossAxisAlignment.start, spacing: gap, children: cells));
  }
  return LayoutParent(axis: LayoutAxis.grid, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, spacing: rowGap, children: rows));
}

/// Snaps a horizontal scroll to multiples of [extent] (scroller `snap` with a fixed item width).
class SnapPhysics extends ScrollPhysics {
  const SnapPhysics({required this.extent, super.parent});
  final double extent;

  @override
  SnapPhysics applyTo(ScrollPhysics? ancestor) => SnapPhysics(extent: extent, parent: buildParent(ancestor));

  @override
  Simulation? createBallisticSimulation(ScrollMetrics position, double velocity) {
    if ((velocity <= 0 && position.pixels <= position.minScrollExtent) || (velocity >= 0 && position.pixels >= position.maxScrollExtent)) {
      return super.createBallisticSimulation(position, velocity);
    }
    final tol = toleranceFor(position);
    var page = position.pixels / extent;
    if (velocity < -tol.velocity) {
      page -= 0.5;
    } else if (velocity > tol.velocity) {
      page += 0.5;
    }
    final target = (page.roundToDouble() * extent).clamp(position.minScrollExtent, position.maxScrollExtent);
    if ((target - position.pixels).abs() < tol.distance) return null;
    return ScrollSpringSimulation(spring, position.pixels, target, velocity, tolerance: tol);
  }

  @override
  bool get allowImplicitScrolling => false;
}

/// Horizontal scrolling row whose height is its tallest item (no viewport height needed).
class HScroll extends StatefulWidget {
  const HScroll({super.key, required this.children, this.gap = 0, this.padding, this.snapExtent, this.scrollbar = false, this.cross = CrossAxisAlignment.start, this.itemMaxWidth});
  final List<Widget> children;
  /// engine scrollers: the widest an item without its own bound may get (null: children manage their width)
  final double? itemMaxWidth;
  final double gap;
  final EdgeInsetsGeometry? padding;
  final double? snapExtent;
  final bool scrollbar;
  final CrossAxisAlignment cross;

  @override
  State<HScroll> createState() => _HScrollState();
}

class _HScrollState extends State<HScroll> {
  final ScrollController _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final snap = widget.snapExtent;
    Widget view = SingleChildScrollView(
      controller: _controller,
      scrollDirection: Axis.horizontal,
      padding: widget.padding,
      physics: snap != null && snap > 0 ? SnapPhysics(extent: snap) : const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
      child: LayoutParent(
        axis: LayoutAxis.h,
        itemMaxWidth: widget.itemMaxWidth,
        child: EngineFlex(direction: Axis.horizontal, crossAxisAlignment: widget.cross, spacing: widget.gap, children: widget.children),
      ),
    );
    if (widget.scrollbar) view = Scrollbar(controller: _controller, child: view);
    // `style.sticky` inside a horizontal scroller is ignored (docs/QUICKCOMMERCE.md §12)
    return StickyBlocker(child: view);
  }
}

/// Splits `padding` out of a style so a scroll view can use it as content padding (content scrolls under it).
(JsonMap, EdgeInsetsDirectional?) splitPadding(NodeContextImpl n) {
  final pad = edgeInsetsOf(n.style['padding'], n.tokens);
  if (pad == null) return (n.style, null);
  return ({...n.style}..remove('padding'), pad);
}

Widget _scroller(BuildContext context, NodeContext n0) {
  final n = impl(n0);
  final gap = n.space('gap') ?? 0;
  final w = n.numberOrNull('itemWidth');
  final (style, pad) = splitPadding(n);
  final fixed = w != null && w > 0 && w.isFinite;
  final kids = [for (final c in n.children()) fixed ? SizedBox(width: w, child: c) : c];
  // items without `itemWidth` get their natural width, capped (like a CSS flex item in an overflow container, but
  // aspect-ratio boxes, carousels, videos and grids have no natural width: they take the cap)
  final cap = fixed ? w : scrollerItemCap(context);
  return StyleBox(
    style: style,
    parent: n.parent,
    shrinkInRow: true,
    label: 'scroller#${n.node.id}',
    child: HScroll(gap: gap, padding: pad, snapExtent: n.flag('snap') && fixed ? w + gap : null, scrollbar: n.flag('showScrollbar'), itemMaxWidth: cap, children: kids),
  );
}

/// Widest natural width of a scroller item without `itemWidth`: 80 % of the screen (a peek of the next item).
double scrollerItemCap(BuildContext context) => ((MediaQuery.maybeSizeOf(context)?.width ?? 390) * 0.8).clamp(120.0, 480.0);

Widget _carousel(BuildContext context, NodeContext n0) {
  final n = impl(n0);
  return n.styled(
    PagedCarousel(
      key: ValueKey('carousel-${n.node.id}'),
      pages: n.children(),
      aspectRatio: n.number('aspectRatio', fallback: 2).toDouble(),
      viewportFraction: n.number('viewportFraction', fallback: 1).toDouble().clamp(0.4, 1.0),
      gap: n.space('gap') ?? 0,
      autoplay: n.flag('autoplay'),
      interval: Duration(milliseconds: math.max(1000, n.number('intervalMs', fallback: 4000).toInt())),
      loop: n.flag('loop', fallback: true),
      indicator: n.option('indicator', fallback: 'dots'),
      indicatorColor: n.color('indicatorColor'),
      center: false,
    ),
  );
}

/// PageView with autoplay, loop, indicators; shared by carousel and banner.slider.
class PagedCarousel extends StatefulWidget {
  const PagedCarousel({
    super.key,
    required this.pages,
    this.aspectRatio = 2,
    this.viewportFraction = 1,
    this.gap = 0,
    this.autoplay = false,
    this.interval = const Duration(seconds: 4),
    this.loop = true,
    this.indicator = 'dots',
    this.indicatorColor,
    this.center = false,
  });
  final List<Widget> pages;
  final double aspectRatio;
  final double viewportFraction;
  final double gap;
  final bool autoplay;
  final Duration interval;
  final bool loop;
  final String indicator;
  final Color? indicatorColor;
  /// center the active page (banner slider) instead of aligning it to the start edge (carousel)
  final bool center;

  @override
  State<PagedCarousel> createState() => _PagedCarouselState();
}

class _PagedCarouselState extends State<PagedCarousel> {
  late PageController _ctrl = PageController(viewportFraction: widget.viewportFraction);
  Timer? _timer;
  int _index = 0;
  late final AppLifecycleListener _lifecycle;
  bool _appActive = true;
  bool _onStage = true;

  /// autoplay only while visible: tickers enabled (not an inactive tab / offstage route), the route on top, app resumed
  bool get _playing => _appActive && _onStage;

  @override
  void initState() {
    super.initState();
    final s = WidgetsBinding.instance.lifecycleState;
    _appActive = s == null || s == AppLifecycleState.resumed;
    _lifecycle = AppLifecycleListener(onStateChange: (s) {
      final active = s == AppLifecycleState.resumed;
      if (active == _appActive) return;
      _appActive = active;
      _restartTimer();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final onStage = TickerMode.valuesOf(context).enabled && (ModalRoute.of(context)?.isCurrent ?? true);
    if (onStage != _onStage || _timer == null) {
      _onStage = onStage;
      _restartTimer();
    }
  }

  @override
  void didUpdateWidget(PagedCarousel old) {
    super.didUpdateWidget(old);
    if (old.viewportFraction != widget.viewportFraction) {
      _ctrl.dispose();
      _ctrl = PageController(viewportFraction: widget.viewportFraction, initialPage: _index);
    }
    if (old.autoplay != widget.autoplay || old.interval != widget.interval || old.pages.length != widget.pages.length) _restartTimer();
  }

  void _restartTimer() {
    _timer?.cancel();
    _timer = null;
    if (!widget.autoplay || widget.pages.length < 2 || !_playing) return;
    _timer = Timer.periodic(widget.interval, (_) {
      if (!mounted || !_ctrl.hasClients || !_playing) return;
      final last = widget.pages.length - 1;
      if (_index >= last && !widget.loop) return;
      final next = _index >= last ? 0 : _index + 1;
      if (next == 0) {
        _ctrl.jumpToPage(0);
      } else {
        _ctrl.animateToPage(next, duration: const Duration(milliseconds: 450), curve: Curves.easeOutCubic);
      }
    });
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _timer?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pages = widget.pages;
    if (pages.isEmpty) return const SizedBox.shrink();
    final half = widget.gap / 2;
    final view = StickyBlocker(child: PageView.builder(
      controller: _ctrl,
      padEnds: widget.center,
      itemCount: pages.length,
      onPageChanged: (i) {
        setState(() => _index = i);
        _restartTimer();
      },
      itemBuilder: (context, i) => Padding(
        padding: EdgeInsetsDirectional.only(start: i == 0 && !widget.center ? 0 : half, end: i == pages.length - 1 && !widget.center ? 0 : half),
        child: SizedBox.expand(child: pages[i]),
      ),
    ));
    final label = tr(context, kEngineStrings, 'slide', args: {'n': _index + 1, 'count': pages.length});
    return EngineAspectRatio(
      aspectRatio: widget.aspectRatio > 0 ? widget.aspectRatio : 2,
      child: Semantics(
        label: label,
        child: Stack(
          children: [
            Positioned.fill(child: view),
            if (widget.indicator != 'none' && pages.length > 1)
              PositionedDirectional(
                start: widget.indicator == 'number' ? null : 0,
                end: widget.indicator == 'number' ? 10 : 0,
                bottom: widget.indicator == 'number' ? 10 : 4,
                child: Center(
                  widthFactor: widget.indicator == 'number' ? 1 : null,
                  child: PageIndicator(
                    kind: widget.indicator,
                    count: pages.length,
                    active: _index,
                    color: widget.indicatorColor,
                    onPick: (i) => _ctrl.animateToPage(i, duration: const Duration(milliseconds: 350), curve: Curves.easeOutCubic),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

Widget _tabs(BuildContext context, NodeContext n0) {
  final n = impl(n0);
  return n.styled(_TabsView(key: ValueKey('tabs-${n.node.id}'), n: n));
}

class _TabsView extends StatefulWidget {
  const _TabsView({super.key, required this.n});
  final NodeContextImpl n;
  @override
  State<_TabsView> createState() => _TabsViewState();
}

class _TabsViewState extends State<_TabsView> {
  /// The selection: one source of truth for the in-flow bar, the pinned bar (`stickyBar`) and the panel switcher. Own notifier, or — when the
  /// bar is pinned or the node sits inside a pinned node — the screen's shared one, so every render of this node agrees.
  late final ValueNotifier<int> _selected;
  bool _ownsSelection = true;

  /// Bumped (after the frame) when the node rebuilt: the pinned bar redraws with the new labels / props.
  final ValueNotifier<int> _version = ValueNotifier(0);
  final GlobalKey _flowKey = GlobalKey(debugLabel: 'tabs.flow');
  final GlobalKey _barKey = GlobalKey(debugLabel: 'tabs.bar');
  StickyController? _ctl;
  StickyEntry? _entry;

  @override
  void initState() {
    super.initState();
    final initial = widget.n.number('initialIndex').toInt();
    final ctl = StickyScope.of(context);
    if (ctl != null && (widget.n.flag('stickyBar') || StickyScope.insideSticky(context) || PinnedCopyMarker.inside(context))) {
      _selected = ctl.selection(widget.n.node.id, initial);
      _ownsSelection = false;
    } else {
      _selected = ValueNotifier(initial);
    }
    _syncSticky();
  }

  @override
  void didUpdateWidget(_TabsView old) {
    super.didUpdateWidget(old);
    _syncSticky();
    if (_entry != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _version.value++;
      });
    }
  }

  /// `tabs.stickyBar` (docs/QUICKCOMMERCE.md §12): register the bar with the screen's pinned layer while the prop is on.
  void _syncSticky() {
    final ctl = StickyScope.of(context);
    final want = ctl != null && widget.n.flag('stickyBar') && !PinnedCopyMarker.inside(context) && !StickyScope.insideSticky(context);
    if (want && _entry == null) {
      final e = _entry = StickyEntry(
        id: widget.n.node.id,
        flowKey: _flowKey,
        barKey: _barKey,
        content: _PinnedTabsBar(this),
        stickyBackground: widget.n.style['stickyBackground'],
        background: widget.n.style['background'],
      );
      _ctl = ctl;
      ctl.register(e);
    } else if (!want && _entry != null) {
      _ctl?.unregister(_entry!);
      _entry = null;
      _ctl = null;
    } else if (_entry != null) {
      final e = _entry!;
      if (!identical(e.stickyBackground, widget.n.style['stickyBackground']) || !identical(e.background, widget.n.style['background'])) {
        e.stickyBackground = widget.n.style['stickyBackground'];
        e.background = widget.n.style['background'];
        _ctl?.invalidate();
      }
    }
  }

  @override
  void dispose() {
    final e = _entry;
    if (e != null) _ctl?.unregister(e);
    if (_ownsSelection) _selected.dispose();
    _version.dispose();
    super.dispose();
  }

  /// The tab bar (in flow and pinned): reads the selection, so a tap on either changes the one shared tab.
  Widget _bar(BuildContext context) {
    final n = widget.n;
    final t = context.tokens;
    final panels = n.visibleChildren();
    if (panels.isEmpty) return const SizedBox.shrink();
    final active = _selected.value.clamp(0, panels.length - 1);
    final variant = n.option('variant', fallback: 'underline');
    final scrollable = n.flag('scrollable');
    final label = t.text('label');
    // quick-commerce additions (docs/QUICKCOMMERCE.md §4): icon above the label, indicator thickness, divider, badge pill
    final iconTop = n.option('iconPosition', fallback: 'start') == 'top';
    final rawThickness = n.number('indicatorThickness', fallback: 2).toDouble();
    final thickness = (rawThickness.isFinite ? rawThickness : 2.0).clamp(1.0, 6.0);
    final divider = n.flag('showDivider', fallback: true);
    Widget tab(int i) {
      final p = panels[i];
      final on = i == active;
      final fg = on ? (variant == 'pill' ? t.onPrimary : t.primary) : t.textMuted;
      final bg = on && variant == 'pill' ? t.primary : (on && variant == 'segmented' ? t.background : Colors.transparent);
      final icon = (on ? n.iconOf(p.props['activeIcon']) : null) ?? n.iconOf(p.props['icon']);
      final text = n.tr(p.props['label'] ?? 'Tab');
      final badge = n.tr(p.props['badge']).trim();
      final iconW = icon == null ? null : Icon(icon, size: iconTop ? 24 : 18, color: fg);
      final labelW = Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: label.copyWith(color: fg, fontWeight: on ? FontWeight.w700 : null));
      Widget pill() => DecoratedBox(
            decoration: BoxDecoration(color: n.colorOf(p.props['badgeBackground'] ?? r'$sale') ?? t.sale, borderRadius: BorderRadius.circular(999)),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              child: Text(badge, maxLines: 1, softWrap: false, overflow: TextOverflow.clip, style: t.text('caption').copyWith(color: n.colorOf(p.props['badgeColor'] ?? '#FFFFFF') ?? Colors.white, fontSize: 10, fontWeight: FontWeight.w700, height: 1.2)),
            ),
          );
      final Widget content;
      if (iconTop && iconW != null) {
        // icon above the label; the pill sits on the icon's top-end corner
        final head = badge.isEmpty ? iconW : Stack(clipBehavior: Clip.none, children: [iconW, PositionedDirectional(top: -6, start: 14, child: pill())]);
        content = Column(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, spacing: 2, children: [head, Flexible(child: labelW)]);
      } else {
        final row = Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: 6,
          children: [?iconW, Flexible(child: labelW)],
        );
        content = badge.isEmpty ? row : Stack(clipBehavior: Clip.none, children: [row, PositionedDirectional(top: -8, end: -12, child: pill())]);
      }
      final body = Container(
        constraints: const BoxConstraints(minHeight: 44),
        padding: EdgeInsets.symmetric(horizontal: 14, vertical: iconTop ? 8 : 0),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(variant == 'underline' ? 0 : 999),
          border: variant == 'underline' ? Border(bottom: BorderSide(color: on ? t.primary : Colors.transparent, width: thickness)) : null,
        ),
        child: Center(widthFactor: 1, child: content),
      );
      return Semantics(
        selected: on,
        button: true,
        child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => _selected.value = i, child: body),
      );
    }

    final tabs = [for (var i = 0; i < panels.length; i++) scrollable ? tab(i) : Expanded(child: tab(i))];
    Widget bar = scrollable
        ? SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: tabs))
        : Row(children: tabs);
    bar = DecoratedBox(
      decoration: BoxDecoration(
        color: variant == 'segmented' ? t.surfaceAlt : null,
        borderRadius: variant == 'segmented' ? BorderRadius.circular(999) : null,
        border: variant == 'underline' && divider ? Border(bottom: BorderSide(color: t.border)) : null,
      ),
      child: Padding(padding: EdgeInsets.all(variant == 'segmented' ? 4 : 0), child: bar),
    );
    return bar;
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.n;
    final panels = n.visibleChildren();
    if (panels.isEmpty) return const SizedBox.shrink();
    Widget bar = ValueListenableBuilder<int>(valueListenable: _selected, builder: (context, _, _) => _bar(context));
    Widget column = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _entry == null ? bar : KeyedSubtree(key: _barKey, child: bar),
        ValueListenableBuilder<int>(
          valueListenable: _selected,
          builder: (context, selected, _) {
            final panel = panels[selected.clamp(0, panels.length - 1)];
            return AnimatedSize(duration: const Duration(milliseconds: 200), alignment: AlignmentDirectional.topStart, child: NodeView(panel, key: ValueKey(panel.id), visibilityChecked: true));
          },
        ),
      ],
    );
    // the tabs of a pinned node: the in-flow tabs are "inside a sticky node" for everything nested in them
    if (_entry != null) column = KeyedSubtree(key: _flowKey, child: column);
    return column;
  }
}

/// The pinned tab bar: the same bar bound to the same selection, drawn by the screen's pinned layer.
class _PinnedTabsBar extends StatelessWidget {
  const _PinnedTabsBar(this.state);
  final _TabsViewState state;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(animation: Listenable.merge([state._selected, state._version]), builder: (context, _) => state._bar(context));
}

Widget _tabPanel(BuildContext context, NodeContext n0) {
  final n = impl(n0);
  return n.styled(ConstrainedBox(constraints: const BoxConstraints(minHeight: 24), child: verticalFlex(n, gap: 8)));
}

/// Accordion state shared with its items.
class AccordionScope extends InheritedWidget {
  const AccordionScope({super.key, required this.variant, required this.open, required this.toggle, required super.child});
  final String variant;
  final Set<String> open;
  final void Function(String id) toggle;
  static AccordionScope? of(BuildContext c) => c.dependOnInheritedWidgetOfExactType<AccordionScope>();
  @override
  bool updateShouldNotify(AccordionScope old) => old.open != open || old.variant != variant;
}

Widget _accordion(BuildContext context, NodeContext n0) {
  final n = impl(n0);
  return n.styled(_AccordionView(key: ValueKey('acc-${n.node.id}'), n: n));
}

class _AccordionView extends StatefulWidget {
  const _AccordionView({super.key, required this.n});
  final NodeContextImpl n;
  @override
  State<_AccordionView> createState() => _AccordionViewState();
}

class _AccordionViewState extends State<_AccordionView> {
  late Set<String> _open = {for (final c in widget.n.node.children) if (boolOf(c.props['initiallyOpen'])) c.id};

  void _toggle(String id) {
    final multi = widget.n.flag('allowMultiple');
    setState(() {
      final next = multi ? {..._open} : _open.where((x) => x == id).toSet();
      if (_open.contains(id)) {
        next.remove(id);
      } else {
        next.add(id);
      }
      _open = next;
    });
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.n;
    final variant = n.option('variant', fallback: 'divided');
    final kids = n.children();
    return AccordionScope(
      variant: variant,
      open: _open,
      toggle: _toggle,
      child: LayoutParent(
        axis: LayoutAxis.v,
        child: EngineFlex(
          direction: Axis.vertical,
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: variant == 'card' ? 8 : 0,
          children: [...kids, if (variant == 'divided' && kids.isNotEmpty) Divider(height: 1, thickness: 1, color: context.tokens.border)],
        ),
      ),
    );
  }
}

Widget _accordionItem(BuildContext context, NodeContext n0) {
  final n = impl(n0);
  final acc = AccordionScope.of(context);
  final t = context.tokens;
  final variant = acc?.variant ?? 'divided';
  final open = acc?.open.contains(n.node.id) ?? n.flag('initiallyOpen');
  final title = n.text('title');
  final head = Semantics(
    button: true,
    expanded: open,
    child: InkWell(
      onTap: acc == null ? null : () => acc.toggle(n.node.id),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(
            children: [
              Expanded(child: Text(title, style: t.text('subtitle').copyWith(color: t.textColor))),
              AnimatedRotation(turns: open ? 0.5 : 0, duration: const Duration(milliseconds: 200), child: AppIcon(AppIcons.expandMore, size: 22, color: t.textMuted)),
            ],
          ),
        ),
      ),
    ),
  );
  final body = AnimatedSize(
    duration: const Duration(milliseconds: 220),
    curve: Curves.easeOutCubic,
    alignment: AlignmentDirectional.topStart,
    child: open ? Padding(padding: const EdgeInsets.only(bottom: 14), child: verticalFlex(n, gap: 8)) : const SizedBox(width: double.infinity),
  );
  Widget box = Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [head, body]);
  if (variant == 'card') {
    box = DecoratedBox(
      decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(12)),
      child: Padding(padding: const EdgeInsets.symmetric(horizontal: 14), child: box),
    );
  } else if (variant == 'divided') {
    box = DecoratedBox(decoration: BoxDecoration(border: Border(top: BorderSide(color: t.border))), child: box);
  }
  return n.styled(box);
}

Widget _section(BuildContext context, NodeContext n0) {
  final n = impl(n0);
  final t = context.tokens;
  final title = n.text('title');
  final subtitle = n.text('subtitle');
  final viewAll = n.flag('showViewAll');
  final head = (title.isNotEmpty || subtitle.isNotEmpty || viewAll)
      ? Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          spacing: 8,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (title.isNotEmpty) Semantics(header: true, child: Text(title, style: t.text(n.option('titleVariant', fallback: 'title')).copyWith(color: t.textColor))),
                  if (subtitle.isNotEmpty) Text(subtitle, style: t.text('bodySmall').copyWith(color: t.textMuted)),
                ],
              ),
            ),
            if (viewAll)
              TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(44, 36), padding: const EdgeInsets.symmetric(horizontal: 6), foregroundColor: t.primary),
                onPressed: () => n.run(n.action('viewAllAction')),
                child: Text(n.text('viewAllLabel', fallback: tr(context, kEngineStrings, 'viewAll')), style: t.text('label').copyWith(color: t.primary)),
              ),
          ],
        )
      : null;
  final gap = n.space('gap') ?? 12;
  final body = verticalFlex(n, gap: gap);
  final listIds = [for (final c in n.node.children) if (kDataListTypes.contains(c.type)) c.id];
  final content = head == null ? body : Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, spacing: gap, children: [head, body]);
  // a section made only of data lists hides (heading included) once every list loaded empty — "You may also like" with
  // no related products must not leave a dangling title
  if (listIds.isEmpty || listIds.length != n.node.children.length) return n.styled(content);
  return _SectionView(listIds: listIds, styled: n.styled, flexes: wantsFlex(n.style, n.parent.axis), child: content);
}

/// Data list block types that report "loaded, nothing to show" to their section.
const Set<String> kDataListTypes = {'product.list', 'category.list', 'review.list', 'post.list'};

/// Lets data lists tell the enclosing section whether they ended up empty.
class SectionContent extends InheritedWidget {
  const SectionContent({super.key, required this.report, required super.child});
  final void Function(String id, bool? empty) report;
  static SectionContent? maybeOf(BuildContext context) => context.getInheritedWidgetOfExactType<SectionContent>();
  @override
  bool updateShouldNotify(SectionContent old) => false;
}

class _SectionView extends StatefulWidget {
  const _SectionView({required this.listIds, required this.styled, required this.flexes, required this.child});
  final List<String> listIds;
  /// the styled box is an Expanded (parent data): it cannot be wrapped, so the section is never hidden
  final bool flexes;
  final Widget Function(Widget) styled;
  final Widget child;
  @override
  State<_SectionView> createState() => _SectionViewState();
}

class _SectionViewState extends State<_SectionView> {
  final Map<String, bool> _empty = {};

  void _report(String id, bool? empty) {
    if (!mounted) return;
    final before = _empty[id];
    if (empty == null) {
      _empty.remove(id);
    } else {
      _empty[id] = empty;
    }
    if (before != _empty[id]) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final hidden = widget.listIds.every((id) => _empty[id] == true);
    final child = SectionContent(report: _report, child: widget.child);
    // hidden: still built (offstage) so the lists keep loading and can bring the section back after a refresh
    // flex/stack parents need the styled box (Expanded / Positioned) as their direct child: never hidden there
    final axis = LayoutParent.of(context).axis;
    if (axis == LayoutAxis.h || axis == LayoutAxis.wrap || axis == LayoutAxis.stack || widget.flexes) return widget.styled(child);
    // the same tree either way (switching parents would recreate the lists and their reports)
    return Offstage(offstage: hidden, child: widget.styled(child));
  }
}

/// Wraps what a data list renders and reports to the enclosing section whether it is empty (null = still loading).
class ListContentReporter extends StatefulWidget {
  const ListContentReporter({super.key, required this.id, required this.empty, required this.child});
  final String id;
  final bool? empty;
  final Widget child;
  @override
  State<ListContentReporter> createState() => _ListContentReporterState();
}

class _ListContentReporterState extends State<ListContentReporter> {
  SectionContent? _section;

  void _send() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _section?.report(widget.id, widget.empty);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _section = SectionContent.maybeOf(context);
    _send();
  }

  @override
  void didUpdateWidget(ListContentReporter old) {
    super.didUpdateWidget(old);
    if (old.empty != widget.empty) _send();
  }

  @override
  void dispose() {
    // the list now shows items (or an error row): the section must not stay hidden
    final s = _section, id = widget.id;
    WidgetsBinding.instance.addPostFrameCallback((_) => s?.report(id, null));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

Widget _spacer(BuildContext context, NodeContext n0) {
  final n = impl(n0);
  final size = n.space('size') ?? 16;
  final horizontal = n.parent.axis == LayoutAxis.h || n.parent.axis == LayoutAxis.wrap;
  return n.styled(SizedBox(width: horizontal ? size : null, height: horizontal ? null : size));
}

Widget _divider(BuildContext context, NodeContext n0) {
  final n = impl(n0);
  final t = context.tokens;
  final c = n.color('color') ?? t.border;
  final th = n.number('thickness', fallback: 1).toDouble();
  final dashed = n.flag('dashed');
  final vertical = n.parent.axis == LayoutAxis.h;
  if (vertical) {
    return n.styled(
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: SizedBox(width: th, height: 16, child: dashed ? CustomPaint(painter: _DashLine(c, th, vertical: true)) : ColoredBox(color: c)),
      ),
    );
  }
  return n.styled(
    Padding(
      padding: EdgeInsetsDirectional.only(top: 4, bottom: 4, start: n.number('indent').toDouble()),
      child: SizedBox(height: th, width: double.infinity, child: dashed ? CustomPaint(painter: _DashLine(c, th)) : ColoredBox(color: c)),
    ),
  );
}

class _DashLine extends CustomPainter {
  _DashLine(this.color, this.thickness, {this.vertical = false});
  final Color color;
  final double thickness;
  final bool vertical;
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = thickness;
    final len = vertical ? size.height : size.width;
    for (var d = 0.0; d < len; d += 9) {
      final e = math.min(d + 5, len);
      canvas.drawLine(vertical ? Offset(size.width / 2, d) : Offset(d, size.height / 2), vertical ? Offset(size.width / 2, e) : Offset(e, size.height / 2), p);
    }
  }

  @override
  bool shouldRepaint(_DashLine old) => old.color != color || old.thickness != thickness;
}

void registerLayoutBlocks(NodeRegistry r) {
  r
    ..register('region', _region)
    ..register('column', _column)
    ..register('row', _row)
    ..register('stack', _stack)
    ..register('grid', _grid)
    ..register('scroller', _scroller)
    ..register('carousel', _carousel)
    ..register('tabs', _tabs)
    ..register('tab.panel', _tabPanel)
    ..register('accordion', _accordion)
    ..register('accordion.item', _accordionItem)
    ..register('section', _section)
    ..register('spacer', _spacer)
    ..register('divider', _divider);
}
