// Screen host (docs/ENGINE.md §3, §6, §8, §9): loads the screen definition, the screen-kind entity
// (product/category/order), builds the scope chain, prefetches every data source in ONE batch, and renders the app bar,
// background, scrolling body (pull-to-refresh), sticky bottom region and floating overlay.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/rendering.dart' show RenderProxyBox;
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/features.dart';
import '../../core/json.dart';
import '../../core/providers.dart';
import '../../core/strings.dart';
import '../contracts.dart';
import '../data/data_disk.dart';
import '../data/data_layer.dart';
import '../expr/expr.dart';
import '../registry.g.dart';
import '../release/release.dart';
import '../release/release_store.dart';
import '../render/engine_scope.dart';
import '../render/layout_parent.dart';
import '../render/node_view.dart';
import '../render/style_box.dart';
import '../runtime/feature_gate.dart';
import '../runtime/global_scope.dart';
import '../strings.dart';
import 'app_bar.dart';
import 'dock.dart';
import 'screen_scroll.dart';
import 'sticky.dart';
import '../app_icons.dart';

/// Where the last good data results are persisted (offline cold start). Tests override it (null = memory only).
final dataDiskProvider = Provider<DataDisk?>((ref) => FileDataDisk());

/// App-wide data result cache (memory + the last good results on disk).
final dataCacheProvider = Provider<DataCache>((ref) => DataCache(disk: ref.watch(dataDiskProvider)));

/// Wall clock (tests freeze it).
final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

class ScreenHost extends ConsumerStatefulWidget {
  const ScreenHost({super.key, required this.slug, this.params = const {}, this.modal = false, this.isRoot = false, this.drawer});

  final String slug;
  final Map<String, Object?> params;
  /// shown as a bottom sheet (close button, `closeModal`)
  final bool modal;
  /// first screen of a tab / the app (no back button)
  final bool isRoot;
  /// navigation drawer (drawer navigation type)
  final Widget? drawer;

  @override
  ConsumerState<ScreenHost> createState() => _ScreenHostState();
}

class _ScreenHostState extends ConsumerState<ScreenHost> {
  ScreenDef? _def;
  Object? _defError;
  JsonMap? _entity;
  Object? _entityError;
  bool _entityLoading = false;
  ScreenRuntime? _runtime;
  String _runtimeKey = '';
  Timer? _ticker;
  bool _tracked = false;
  /// transparent app bar: 0 over the hero → 1 once the content scrolled past it
  final ValueNotifier<double> _barProgress = ValueNotifier(0);
  /// edge-to-edge screens: vertical scroll offset and height of the first body child (status bar icon contrast)
  final ValueNotifier<double> _scrollY = ValueNotifier(0);
  final ValueNotifier<double> _firstExtent = ValueNotifier(double.infinity);
  /// pinned (sticky) blocks (docs/QUICKCOMMERCE.md §12): created only for a screen whose definition has any (null otherwise: such a
  /// screen is built exactly as before)
  StickyController? _sticky;

  /// the bar dock (checkout `stickyPlaceOrder`): created only for a screen with a block that docks a bar (null otherwise: built exactly as before)
  ScreenDock? _dock;

  /// Scroll offset → bar progress: the bar turns solid while the hero (a square gallery, ~screen width) scrolls under it.
  bool _onScroll(ScrollNotification n) {
    if (n.depth != 0 || n.metrics.axis != Axis.vertical) return false;
    _scrollY.value = n.metrics.pixels;
    final heroBottom = MediaQuery.sizeOf(context).width - MediaQuery.paddingOf(context).top - kToolbarHeight; // offset at which the hero's bottom meets the bar
    const fade = 56.0;
    _barProgress.value = ((n.metrics.pixels - (heroBottom - fade)) / fade).clamp(0.0, 1.0);
    return false;
  }

  ReleaseController get _store => ref.read(releaseProvider.notifier);

  @override
  void initState() {
    super.initState();
    _loadDef();
  }

  @override
  void didUpdateWidget(ScreenHost old) {
    super.didUpdateWidget(old);
    if (old.slug != widget.slug || !_sameParams(old.params, widget.params)) {
      _def = null;
      _entity = null;
      _disposeRuntime();
      _loadDef();
    }
  }

  bool _sameParams(Map<String, Object?> a, Map<String, Object?> b) => a.length == b.length && a.entries.every((e) => '${b[e.key]}' == '${e.value}');

  void _loadDef() {
    _defError = null;
    final now = _store.screenNow(widget.slug);
    if (now != null) {
      _setDef(now);
      return;
    }
    _store.screen(widget.slug).then((d) {
      if (mounted) setState(() => _setDef(d));
    }, onError: (Object e) {
      if (mounted) setState(() => _defError = e);
    });
  }

  void _setDef(ScreenDef d) {
    final changed = _def?.etag != d.etag || _def?.kind != d.kind;
    _def = d;
    if (changed) {
      _disposeRuntime();
      _loadEntity();
    }
    _ticker?.cancel();
    _ticker = d.usesTime ? Timer.periodic(const Duration(seconds: 30), (_) => mounted ? setState(() {}) : null) : null;
  }

  int? get _id => intOrNull(widget.params['id'] is String ? (widget.params['id'] as String).trim() : widget.params['id']);

  Future<void> _loadEntity() async {
    final provides = _def?.provides;
    final id = _id;
    if (provides == null || id == null) return;
    setState(() {
      _entityLoading = true;
      _entityError = null;
    });
    try {
      final JsonMap raw = switch (provides) {
        'product' => (await ref.read(catalogRepositoryProvider).product(id)).raw,
        'category' => (await ref.read(catalogRepositoryProvider).term(id)).raw,
        _ => (await ref.read(ordersRepositoryProvider).get(id)).raw,
      };
      if (!mounted) return;
      setState(() {
        _entity = raw;
        _entityLoading = false;
      });
      if (provides == 'product') {
        try {
          ref.read(recentlyViewedProvider.notifier).add(id);
        } catch (_) {
          // recently viewed is optional
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _entityError = e;
          _entityLoading = false;
        });
      }
    }
  }

  void _disposeRuntime() {
    _runtime?.dispose();
    _runtime = null;
    _runtimeKey = '';
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _disposeRuntime();
    _barProgress.dispose();
    _scrollY.dispose();
    _firstExtent.dispose();
    _sticky?.dispose();
    _dock?.dispose();
    super.dispose();
  }

  ScreenRuntime _ensureRuntime(ScreenDef def, String lang, String currency) {
    final key = '${def.etag}|$lang|$currency';
    if (_runtime != null && _runtimeKey == key) return _runtime!;
    _disposeRuntime();
    final rt = ScreenRuntime(
      screen: def,
      params: widget.params,
      modal: widget.modal,
      scrollTargets: scrollTargetsOf(def.raw),
      data: DataController(repository: () => ref.read(catalogRepositoryProvider), cache: ref.read(dataCacheProvider), lang: lang, currency: currency, clock: ref.read(clockProvider)),
    );
    rt.refresh = _refresh;
    rt.vars.addListener(_onVars);
    _runtime = rt;
    _runtimeKey = key;
    return rt;
  }

  void _onVars() {
    if (mounted) setState(() {});
  }

  Future<void> _refresh() async {
    final rt = _runtime;
    await Future.wait([
      if (rt != null) rt.data.refresh(),
      _store.refreshNow(),
      if (_def?.provides != null) _loadEntity(),
      // blocks with remote state of their own (the account counts); a hook never throws, but a pull must never fail either
      if (rt != null) for (final hook in rt.refreshHooks.toList()) hook().catchError((Object _) {}),
    ]);
    // the user asked for fresh content: pick up this screen's definition from a release applied by the refresh
    if (mounted) setState(_loadDef);
  }

  Map<String, Object?>? _lastVars;

  /// Scope chain: globals → device/time → screen params → screen-kind entity → screen vars. Only the screen SIZE of the
  /// MediaQuery is read (keyboard insets must not rebuild the screen), and the map is kept identical — per root value
  /// too — while its content is equal, so [EngineScope] dependents only rebuild for values that really changed.
  Map<String, Object?> _vars(JsonMap global, ScreenRuntime rt) {
    final now = ref.read(clockProvider)();
    final size = MediaQuery.maybeSizeOf(context);
    final provides = _def?.provides;
    final next = <String, Object?>{
      ...global,
      'device': {
        'platform': Theme.of(context).platform == TargetPlatform.iOS ? 'ios' : 'android',
        'isTablet': (size?.width ?? 0) >= kTabletBreakpoint,
        'darkMode': Theme.of(context).brightness == Brightness.dark,
        'width': size?.width,
      },
      'time': {'now': now.toUtc().toIso8601String(), 'dayOfWeek': now.weekday % 7, 'hour': now.hour},
      'params': widget.params,
      'vars': rt.vars.value,
      if (provides != null && _entity != null) provides: _entity,
    };
    return _lastVars = stableVars(_lastVars, next);
  }

  /// docs/ENGINE.md §8: every top-level data source of the screen in one batch (slot templates need their item scope
  /// and load with their repeater).
  void _prefetch(ScreenDef def, ScreenRuntime rt, Map<String, Object?> vars, bool tablet) {
    List<int> recent = const [];
    Set<int> wish = const {};
    var loggedIn = false;
    List<int> cartIds = const [];
    try {
      recent = ref.read(recentlyViewedProvider);
      final wishlistOn = ref.read(appFeaturesProvider).wishlist;
      loggedIn = wishlistOn && ref.read(authProvider).isLoggedIn;
      wish = wishlistOn ? ref.read(wishlistProvider).ids : const {};
      cartIds = [for (final i in ref.read(cartProvider).valueOrNull?.items ?? const []) i.productId];
    } catch (_) {
      // optional sources resolve to nothing
    }
    final productId = intOrNull(_entity?['id']);
    void walk(Node n) {
      if (!isNodeVisible(n, vars)) return;
      final meta = kComponentProps[n.type];
      if (meta != null) {
        final tabletProps = tablet ? asMap(asMap(n.responsive?['tablet'])['props']) : const <String, dynamic>{};
        final props = tabletProps.isEmpty ? n.props : {...n.props, ...tabletProps};
        for (final e in meta.entries) {
          // the category layout blocks also load without a `source` (top-level categories): the same key as the block's own request
          if (e.value.type != 'datasource' || (props[e.key] == null && !kChildTermBlocks.contains(n.type))) continue;
          final spec = specFromSource(
            e.key == 'source' ? categoryLayoutSource(n.type, props, resolveDeep(props[e.key], vars)) : resolveDeep(props[e.key], vars),
            perPage: perPageFor(n.type, props),
            productId: productId,
            cartProductIds: cartIds,
            recentIds: recent,
            wishlistIds: wish,
            loggedIn: loggedIn,
          );
          if (spec != null) rt.data.prefetch(spec);
        }
      }
      for (final c in n.children) {
        walk(c);
      }
    }

    walk(def.body);
    if (def.bottom != null) walk(def.bottom!);
    if (def.floating != null) walk(def.floating!);
  }

  @override
  Widget build(BuildContext context) {
    // re-render from fresh definitions after a preview live reload; a normal hot swap (pending release applied on
    // navigation) only affects screens opened afterwards — a mounted screen keeps its definition, runtime, setVar values
    // and data until pull-to-refresh
    ref.listen<int>(releaseProvider.select((s) => s.reloadRevision), (_, _) {
      _loadDef();
      if (mounted) setState(() {});
    });
    if (widget.modal && const {'login', 'register'}.contains(_def?.kind)) {
      ref.listen<bool>(authProvider.select((a) => a.isLoggedIn), (prev, next) {
        if (next && prev != true && mounted) Navigator.of(context).maybePop(true);
      });
    }
    final rel = ref.watch(currentReleaseProvider);
    final lang = ref.watch(languageProvider);
    final global = ref.watch(globalScopeProvider);
    final registry = ref.watch(nodeRegistryProvider);
    final def = _def;
    if (rel == null || def == null) {
      return _Frame(
        modal: widget.modal,
        child: _defError != null ? StatusView(icon: AppIcons.cloudOff, title: tr(context, kEngineStrings, 'screenMissing'), onRetry: () => setState(_loadDef)) : const _Loading(),
      );
    }
    final rt = _ensureRuntime(def, lang, rel.currency.symbol);
    final vars = _vars(global, rt);
    final scope = EngineScope(
      vars: vars,
      registry: registry,
      lang: lang,
      defaultLang: rel.defaultLanguage,
      options: ExprOptions(currency: rel.currency),
      runtime: rt,
      product: def.provides == 'product' ? _entity : null,
      category: def.provides == 'category' ? _entity : null,
      child: const SizedBox.shrink(),
    );
    // order screens render their blocks even when the order cannot be loaded here (guest orders: the order blocks
    // load it themselves); product/category screens need the entity
    final needsEntity = def.provides != null && _id != null && !(def.provides == 'order' && _entityError != null);
    if (!_tracked) {
      _tracked = true;
      try {
        ref.read(analyticsProvider).track('screen_view', screen: def.slug, props: {'kind': def.kind, if (_id != null) 'id': _id});
      } catch (_) {
        // analytics is optional
      }
    }

    final tablet = (MediaQuery.maybeSizeOf(context)?.width ?? 0) >= kTabletBreakpoint;
    final sticky = def.scroll == 'vertical' && nodeContainsSticky(def.body) ? (_sticky ??= StickyController()) : null;
    final dock = nodeUsesDock(def.body) ? (_dock ??= ScreenDock()) : null;
    sticky?.order = stickyOrderOf(def.body);
    // an entity screen (product / category) without its own app-bar title shows the entity's name rather than the
    // generic screen title ("Product")
    final barTitle = def.appBar['title'];
    final noBarTitle = barTitle == null || (barTitle is String && barTitle.trim().isEmpty);
    final entityName = (def.provides == 'product' || def.provides == 'category') ? str(_entity?['name']) : '';
    final title = noBarTitle && entityName.isNotEmpty ? entityName : screenTitle(barTitle, def.title, scope);
    final bar = def.appBar;
    final mode = str(bar['mode'], 'default');
    // `appBar.showBack` (designer default: true) decides the back button; an explicit `true` shows it even when there is
    // nothing to pop (back then goes to the initial tab), an explicit `false` hides it (the system back gesture still works)
    final showBackRaw = bar['showBack'];
    final showBack = showBackRaw == null ? true : boolOf(showBackRaw);
    // "Sign-in required": the sign-in screen the gate shows first has nowhere to go back to (no skip), even with `showBack: true`
    final canPop = Navigator.of(context).canPop();
    final gateRoot = !widget.modal && !canPop && (def.kind == 'login' || def.kind == 'register') && SignInGate.of(rel) != null;
    final leading = widget.modal
        ? LeadingKind.close
        : (!widget.isRoot && showBack && !gateRoot && (showBackRaw == true || canPop)
            ? LeadingKind.back
            : (widget.drawer != null ? LeadingKind.menu : LeadingKind.none));

    // `screen.edgeToEdge` (docs/QUICKCOMMERCE.md §7): with a hidden / transparent app bar the body runs under the status bar
    final edge = def.edgeToEdge && (mode == 'hidden' || mode == 'transparent');
    Widget body;
    if (needsEntity && _entity == null) {
      body = _entityError != null && !_entityLoading
          ? StatusView(icon: AppIcons.cloudOff, title: tr(context, kEngineStrings, 'loadError'), onRetry: _loadEntity)
          : const _Loading();
    } else {
      _prefetch(def, rt, vars, tablet);
      body = _Body(
        def: def,
        pullToRefresh: def.pullToRefresh,
        onRefresh: _refresh,
        transparentBar: mode == 'transparent',
        edgeToEdge: def.edgeToEdge,
        onFirstExtent: edge ? (h) => _firstExtent.value = h : null,
        sticky: sticky,
      );
      // the scroll offset is read by the transparent bar, the edge-to-edge status bar and parallax galleries (docs/PRODUCT_LAYOUTS.md §1, §6)
      if (mode == 'transparent' || edge || (def.scroll == 'vertical' && nodeUsesParallax(def.body))) body = NotificationListener<ScrollNotification>(onNotification: _onScroll, child: body);
    }

    final t = context.tokens;
    final fill = fillOf(def.background, t);
    final background = fill.color == null && fill.gradient == null && fill.image == null ? null : DecoratedBox(decoration: BoxDecoration(color: fill.color, gradient: fill.gradient, image: fill.image));

    final content = Stack(
      children: [
        if (background != null) Positioned.fill(child: background),
        Positioned.fill(child: body),
        if (def.floating != null && !(needsEntity && _entity == null)) Positioned.fill(child: nodeViewOf(def.floating!, visibilityChecked: false)),
      ],
    );

    final bottom = def.bottom != null && !(needsEntity && _entity == null)
        ? DecoratedBox(
            decoration: BoxDecoration(color: t.background, border: Border(top: BorderSide(color: t.border))),
            child: SafeArea(top: false, child: LayoutParent(axis: LayoutAxis.list, child: nodeViewOf(def.bottom!, visibilityChecked: false))),
          )
        : null;

    // edge-to-edge: the status bar icons follow the first body child's background (the header that is really behind them), not
    // the theme background; once the header has scrolled away they follow the page
    final backdrop = edge ? edgeToEdgeBackdrop(def.body.children.where((c) => isNodeVisible(c, vars)).firstOrNull, t) : null;
    final scaffold = Scaffold(
      backgroundColor: background == null ? t.background : Colors.transparent,
      extendBodyBehindAppBar: mode == 'transparent',
      drawer: widget.drawer,
      appBar: mode == 'hidden'
          ? null
          : EngineAppBar(
              bar: bar,
              title: title,
              scope: scope,
              leading: leading,
              initialQuery: str(widget.params['q']),
              searchScreen: def.kind == 'search',
              scrolled: _barProgress,
              scrollOffset: _scrollY,
              statusBarBackdrop: backdrop,
              // the home screen's plain app bar carries the app's logo (App settings > App > Logo) when the bar has no logo of its own
              appLogo: def.kind == 'home' ? rel.app['logo'] : null,
              onSearch: (q) => context.nav.replace(def.slug, params: {...widget.params, 'q': q}),
            ),
      body: mode == 'hidden'
          ? (edge
              ? _EdgeStatusBar(header: backdrop ?? t.background, page: _pageColor(fill, fillOf(def.body.style['background'], t), t), scroll: _scrollY, extent: _firstExtent, top: MediaQuery.paddingOf(context).top, child: content)
              : SafeArea(bottom: false, child: content))
          : content,
      bottomNavigationBar: dock == null ? bottom : DockedBottom(dock: dock, below: bottom),
    );
    return EngineScope(
      vars: vars,
      registry: registry,
      lang: lang,
      defaultLang: rel.defaultLanguage,
      options: ExprOptions(currency: rel.currency),
      runtime: rt,
      product: scope.product,
      category: scope.category,
      // the body scrolls with the screen's controller (the pinned layer follows it): it is also the primary one, so the iOS status-bar tap
      // still scrolls the body to the top
      child: ScreenScroll(
        offset: _scrollY,
        child: () {
          final page = sticky == null ? scaffold : PrimaryScrollController(controller: sticky.scroll, child: scaffold);
          return dock == null ? page : ScreenDockScope(dock: dock, child: page);
        }(),
      ),
    );
  }
}

/// Scrolling body: one lazily built sliver item per body child (region padding as sliver padding).
class _Body extends StatelessWidget {
  const _Body({required this.def, required this.pullToRefresh, required this.onRefresh, required this.transparentBar, this.edgeToEdge = false, this.onFirstExtent, this.sticky});
  final ScreenDef def;
  final bool pullToRefresh;
  final Future<void> Function() onRefresh;
  final bool transparentBar;
  final bool edgeToEdge;
  /// edge-to-edge: receives the height of the first body child whenever it changes
  final ValueChanged<double>? onFirstExtent;
  /// pinned blocks: the screen's controller (null: the screen has none)
  final StickyController? sticky;

  @override
  Widget build(BuildContext context) {
    final region = def.body;
    final roots = <String>{};
    for (final c in region.children) {
      collectRoots(c.visible, roots);
    }
    final scope = EngineScope.dependOn(context, roots)!;
    final t = context.tokens;
    final pad = edgeInsetsOf(region.style['padding'], t);
    final fill = fillOf(region.style['background'], t);
    final kids = [for (final c in region.children) if (isNodeVisible(c, scope.vars)) c];
    // edge-to-edge: the first child keeps its background up to the top edge, its content is pushed below what covers the top
    // of the body (the status bar; the transparent app bar too). An opaque app bar leaves 0, so nothing changes there.
    final topInset = edgeToEdge ? MediaQuery.paddingOf(context).top : 0.0;
    if (topInset > 0 && kids.isNotEmpty) kids[0] = withTopInset(kids[0], topInset, t);
    if (def.scroll != 'vertical') {
      Widget col = LayoutParent(
        axis: LayoutAxis.v,
        child: EngineFlex(
          direction: Axis.vertical,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [for (final c in kids) nodeViewOf(c)],
        ),
      );
      if (pad != null) col = Padding(padding: pad, child: col);
      return DecoratedBox(decoration: BoxDecoration(color: fill.color, gradient: fill.gradient, image: fill.image), child: col);
    }
    final pins = sticky;
    Widget list = SliverList.builder(
      itemCount: kids.length,
      itemBuilder: (context, i) {
        var child = LayoutParent(axis: LayoutAxis.list, child: nodeViewOf(kids[i]));
        // a child with pinnable nodes stays built (and registered) while it is scrolled far away
        final Widget kept = pins != null && nodeContainsSticky(kids[i]) ? StickyKeepAlive(child: child) : child;
        final report = onFirstExtent;
        return i == 0 && report != null ? _SizeReporter(onHeight: report, child: kept) : kept;
      },
    );
    if (pad != null) list = SliverPadding(padding: pad, sliver: list);
    if (fill.color != null || fill.gradient != null || fill.image != null) {
      list = DecoratedSliver(decoration: BoxDecoration(color: fill.color, gradient: fill.gradient, image: fill.image), sliver: list);
    }
    final view = CustomScrollView(
      controller: pins?.scroll,
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        list,
        const SliverToBoxAdapter(child: SizedBox(height: 8)),
      ],
    );
    final scrolling = pullToRefresh ? RefreshIndicator(onRefresh: onRefresh, edgeOffset: transparentBar ? MediaQuery.paddingOf(context).top + kToolbarHeight : topInset, child: view) : view;
    if (pins == null) return scrolling;
    return StickyViewport(controller: pins, pageColor: _pageColor(fillOf(def.background, t), fill, t), child: scrolling);
  }
}

/// Reports the height of its child after layout (post frame; only when it changed).
class _SizeReporter extends SingleChildRenderObjectWidget {
  const _SizeReporter({required this.onHeight, super.child});
  final ValueChanged<double> onHeight;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderSizeReporter(onHeight);

  @override
  void updateRenderObject(BuildContext context, _RenderSizeReporter renderObject) => renderObject.onHeight = onHeight;
}

class _RenderSizeReporter extends RenderProxyBox {
  _RenderSizeReporter(this.onHeight);
  ValueChanged<double> onHeight;
  double _last = -1;

  @override
  void performLayout() {
    super.performLayout();
    final h = size.height;
    if (h == _last) return;
    _last = h;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (attached) onHeight(h);
    });
  }
}

/// Colour behind the body: the screen background, else the body region's background, else the theme background.
Color _pageColor(({Color? color, Gradient? gradient, DecorationImage? image}) screen, ({Color? color, Gradient? gradient, DecorationImage? image}) region, TokenSet t) {
  for (final f in [screen, region]) {
    final g = f.gradient;
    final stops = g is LinearGradient ? g.colors : (g is RadialGradient ? g.colors : const <Color>[]);
    final c = f.color ?? stops.firstOrNull;
    if (c != null) return c;
  }
  return t.background;
}

/// Status bar of an edge-to-edge screen without app bar. While the first body child (the header) is still behind the status bar
/// nothing is added and the icons follow the header colour. Once it has scrolled away, a status-bar-high strip in the page colour
/// fades in at the very top (120 ms; no layout change, it takes no hits) so scrolled content never runs under the clock, and the
/// icons follow the strip.
class _EdgeStatusBar extends StatelessWidget {
  const _EdgeStatusBar({required this.header, required this.page, required this.scroll, required this.extent, required this.top, required this.child});
  final Color header;
  /// colour behind the body (screen background, else the theme background): the strip and its icon contrast
  final Color page;
  final ValueListenable<double> scroll;
  final ValueListenable<double> extent;
  final double top;
  final Widget child;

  static const Key stripKey = ValueKey('edgeToEdge.statusStrip');

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: Listenable.merge([scroll, extent]),
        child: child,
        builder: (context, child) {
          final covered = scroll.value < extent.value - top;
          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: statusBarStyleOver(covered ? header : page),
            child: top <= 0
                ? child!
                : Stack(
                    fit: StackFit.expand,
                    children: [
                      child!,
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        height: top,
                        child: IgnorePointer(
                          child: ExcludeSemantics(
                            child: AnimatedOpacity(key: stripKey, opacity: covered ? 0 : 1, duration: const Duration(milliseconds: 120), child: ColoredBox(color: page)),
                          ),
                        ),
                      ),
                    ],
                  ),
          );
        },
      );
}

/// Status-bar icon style for a bar drawn over [backdrop] (dark icons on a light colour, light icons on a dark one).
SystemUiOverlayStyle statusBarStyleOver(Color backdrop) => ThemeData.estimateBrightnessForColor(backdrop) == Brightness.light ? SystemUiOverlayStyle.dark : SystemUiOverlayStyle.light;

/// Colour that sits behind the status bar of an edge-to-edge screen: the first body child's background (a colour, or the first
/// stop of a gradient); null when it has none (an image, nothing) — the caller falls back to the theme background.
Color? edgeToEdgeBackdrop(Node? first, TokenSet t) {
  if (first == null) return null;
  final fill = fillOf(first.style['background'], t);
  if (fill.color != null) return fill.color;
  final g = fill.gradient;
  if (g != null && g.colors.isNotEmpty) return g.colors.first;
  // an `account.header` hero without a background of its own paints the theme's primary gradient itself (docs/ACCOUNT_LAYOUTS.md §1)
  if (first.type == 'account.header' && first.props['variant'] == 'hero' && fill.image == null) return t.primary;
  return null;
}

final Expando<({double inset, Node node})> _insetNodes = Expando('edgeToEdgeInset');

/// [n] with [inset] px added to the top padding of its style (and of its tablet override), so its background still reaches the
/// top edge while its content starts below the status bar. One derived node is kept per (node, inset): the node view cache of
/// the screen stays effective.
Node withTopInset(Node n, double inset, TokenSet t) {
  final cached = _insetNodes[n];
  if (cached != null && cached.inset == inset) return cached.node;
  JsonMap pad(JsonMap style) {
    final p = edgeInsetsOf(style['padding'], t) ?? EdgeInsetsDirectional.zero;
    return {...style, 'padding': {'top': p.top + inset, 'start': p.start, 'end': p.end, 'bottom': p.bottom}};
  }

  JsonMap? responsive = n.responsive;
  final tablet = asMap(responsive?['tablet']);
  final tabletStyle = asMap(tablet['style']);
  if (tabletStyle.containsKey('padding')) {
    responsive = {...?responsive, 'tablet': {...tablet, 'style': pad(tabletStyle)}};
  }
  final out = Node(id: n.id, type: n.type, props: n.props, style: pad(n.style), children: n.children, slots: n.slots, visible: n.visible, action: n.action, responsive: responsive);
  _insetNodes[n] = (inset: inset, node: out);
  derivedFrom[out] = n; // a pinned copy of this node is made from the original (no status bar padding)
  return out;
}

final Expando<bool> _parallaxNodes = Expando('usesParallax');

/// Whether any node of the tree is a `product.gallery` with `parallax` on (its own props or its tablet override): the screen then
/// reports its scroll offset to the gallery (checked once per node).
bool nodeUsesParallax(Node n) {
  final known = _parallaxNodes[n];
  if (known != null) return known;
  final tablet = asMap(asMap(n.responsive?['tablet'])['props']);
  final own = n.type == 'product.gallery' && (boolOf(n.props['parallax']) || boolOf(tablet['parallax']));
  final found = own || n.children.any(nodeUsesParallax) || n.slots.values.any((l) => l.any(nodeUsesParallax));
  return _parallaxNodes[n] = found;
}

class _Frame extends StatelessWidget {
  const _Frame({required this.child, this.modal = false});
  final Widget child;
  final bool modal;
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(automaticallyImplyLeading: false, leading: modal ? const CloseButton() : (Navigator.of(context).canPop() ? BackButton(onPressed: () => context.nav.back()) : null)),
        body: child,
      );
}

class _Loading extends StatelessWidget {
  const _Loading();
  @override
  Widget build(BuildContext context) => Center(child: Semantics(label: tr(context, kEngineStrings, 'loading'), child: const CircularProgressIndicator()));
}

/// Centered icon + title (+ body, retry) used for errors, offline and gates.
class StatusView extends StatelessWidget {
  const StatusView({super.key, required this.icon, required this.title, this.body, this.onRetry, this.actionLabel});
  final NamedIcon icon;
  final String title;
  final String? body;
  final VoidCallback? onRetry;
  final String? actionLabel;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: [
            AppIcon(icon, size: 48, color: t.textMuted),
            Text(title, textAlign: TextAlign.center, style: t.text('title').copyWith(color: t.textColor)),
            if (body != null) Text(body!, textAlign: TextAlign.center, style: t.text('body').copyWith(color: t.textMuted)),
            if (onRetry != null) FilledButton(onPressed: onRetry, child: Text(actionLabel ?? tr(context, kEngineStrings, 'retry'))),
          ],
        ),
      ),
    );
  }
}
