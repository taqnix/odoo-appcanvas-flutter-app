// Router + ScreenNavigator (docs/ENGINE.md §7, §11): go_router with one branch per bottom tab (StatefulShellRoute keeps
// each tab's stack), `/s/<slug>?id=…&q=…&slug=…` for every other release screen (pushed full screen over the tabs),
// modal screens as full-height bottom sheets, deep links and push taps routed through the same navigator.
import 'dart:async';

import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/deep_link.dart';
import '../core/features.dart';
import '../core/json.dart';
import '../core/models/common.dart' show Img;
import '../core/preview_policy.dart';
import '../core/providers.dart';
import '../core/strings.dart';
import '../engine/actions/action_runner.dart';
import '../engine/contracts.dart';
import '../engine/expr/expr.dart';
import '../engine/expr/l10n.dart';
import '../engine/icons.dart';
import '../engine/release/release.dart';
import '../engine/release/release_store.dart';
import '../engine/render/engine_scope.dart';
import '../engine/render/node_view.dart' show nodeRegistryProvider;
import '../engine/render/safe_url.dart';
import '../engine/runtime/feature_gate.dart';
import '../engine/runtime/global_scope.dart';
import '../engine/screen/app_bar.dart';
import '../engine/screen/screen_host.dart';
import '../engine/strings.dart';
import '../engine/blocks/kit.dart';
import '../engine/expr/conditions.dart';
import '../engine/theme/tokens.dart';
import 'security_ui.dart';
import '../engine/app_icons.dart';

/// Navigation config extracted from a release (the router is rebuilt only when this changes).
class NavConfig {
  NavConfig(this.type, this.items, this.initial, this.drawer, {this.gate});

  factory NavConfig.of(Release rel) {
    final nav = rel.navigation;
    final features = AppFeatures.fromJson(rel.features);
    // a tab / drawer entry of a screen whose feature is switched off (the wishlist) is not offered
    bool offered(JsonMap i) => !screenBlocked(rel, features, str(i['screen']));
    final type = str(nav['type'], 'bottomTabs');
    final items = [for (final i in asMapList(nav['items'])) if (str(i['screen']).isNotEmpty && offered(i)) i];
    final drawer = asMap(nav['drawer']);
    final drawerItems = [for (final i in asMapList(drawer['items'])) if (offered(i)) i];
    final all = type == 'drawer' && drawerItems.isNotEmpty ? drawerItems : items;
    final initialId = str(nav['initial']);
    final initialItem = all.where((i) => str(i['id']) == initialId).firstOrNull ?? all.firstOrNull;
    final initial = str(initialItem?['screen'], rel.slugOfKind('home') ?? 'home');
    return NavConfig(type, type == 'bottomTabs' ? items : all, initial, drawer, gate: SignInGate.of(rel));
  }

  final String type;
  final List<JsonMap> items;
  final String initial;
  final JsonMap drawer;
  /// Features > Sign-in required: guests only reach the sign-in screens (null = no gate)
  final SignInGate? gate;

  bool get tabs => type == 'bottomTabs' && items.length >= 2;
  List<String> get tabSlugs => [for (final i in items) str(i['screen'])];
  String get signature => '$type|${tabSlugs.join(',')}|$initial|${gate?.signature ?? ''}';
}

String _qs(Map<String, Object?> params) {
  final q = {for (final e in params.entries) if (e.value != null && '${e.value}'.isNotEmpty) e.key: '${e.value}'};
  return q.isEmpty ? '' : '?${Uri(queryParameters: q).query}';
}

/// The engine's [ScreenNavigator]. The app installs the current [GoRouter] into it.
class EngineNavigator implements ScreenNavigator {
  EngineNavigator(this._ref);
  final Ref _ref;

  GoRouter? router;
  NavConfig? config;
  final GlobalKey<NavigatorState> rootKey = GlobalKey<NavigatorState>(debugLabel: 'root');

  /// Bumped when the shopper signs in or out: the router re-checks the sign-in gate (Features > Sign-in required).
  final ValueNotifier<int> signInChanges = ValueNotifier<int>(0);

  bool get _signedIn {
    try {
      return _ref.read(authProvider).isLoggedIn;
    } catch (_) {
      return false;
    }
  }

  Release? get _rel => _ref.read(currentReleaseProvider);
  BuildContext? get _ctx => rootKey.currentContext;

  void _swap() => _ref.read(releaseProvider.notifier).applyPending();

  String _slugOf(String kind) => _rel?.slugOfKind(kind) ?? kind;

  bool _isRoot(String slug) => config?.tabSlugs.contains(slug) ?? false;

  /// A screen of a feature the release switched off (the wishlist) is not reachable: deep links, push taps and actions all end here.
  bool _blocked(String slug) => screenBlocked(_rel, _ref.read(appFeaturesProvider), slug);

  /// "Sign-in required": while a guest waits at the sign-in screen, any other screen (a link, a button of the welcome screen) leads to
  /// sign-in instead (the router's redirect is the second line). true when the request was handled here.
  bool _toSignIn(String slug) {
    final gate = config?.gate;
    if (gate == null || _signedIn || gate.admits(slug)) return false;
    router?.go('/s/${gate.login}');
    return true;
  }

  @override
  void open(String slug, {Map<String, Object?> params = const {}}) {
    final r = router;
    if (r == null || slug.isEmpty || _blocked(slug) || _toSignIn(slug)) return;
    _swap();
    if (_isRoot(slug) && params.isEmpty) {
      r.go('/t/$slug');
    } else {
      unawaited(r.push<Object?>('/s/$slug${_qs(params)}'));
    }
  }

  @override
  void replace(String slug, {Map<String, Object?> params = const {}}) {
    final r = router;
    if (r == null || slug.isEmpty || _blocked(slug) || _toSignIn(slug)) return;
    _swap();
    if (_isRoot(slug) && params.isEmpty) {
      r.go('/t/$slug');
    } else if (r.canPop()) {
      unawaited(r.pushReplacement<Object?>('/s/$slug${_qs(params)}'));
    } else {
      unawaited(r.push<Object?>('/s/$slug${_qs(params)}'));
    }
  }

  @override
  Future<T?> modal<T>(String slug, {Map<String, Object?> params = const {}}) async {
    final ctx = _ctx;
    if (ctx == null || slug.isEmpty || _blocked(slug)) return null;
    _swap();
    return showModalBottomSheet<T>(
      context: ctx,
      isScrollControlled: true,
      useSafeArea: true,
      useRootNavigator: true,
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (_) => ScreenHost(slug: slug, params: params, modal: true),
    );
  }

  @override
  void back() {
    final r = router;
    if (r == null) return;
    if (r.canPop()) {
      _swap();
      r.pop();
      return;
    }
    final nav = _ctx == null ? null : Navigator.maybeOf(_ctx!);
    if (nav != null && nav.canPop()) {
      nav.pop();
    } else if (config != null && config!.tabs) {
      r.go('/t/${config!.initial}');
    }
  }

  @override
  Future<void> openUrl(String url, {bool inApp = true}) async {
    final uri = safeLinkUri(url);
    if (uri == null) {
      final ctx = _ctx;
      if (ctx != null && ctx.mounted) showToast(ctx, tr(ctx, kEngineStrings, 'linkBlocked'), tone: 'error');
      return;
    }
    final web = uri.scheme == 'http' || uri.scheme == 'https';
    await _ref.read(urlOpenerProvider)(uri, external: !(web && inApp));
  }

  @override
  void openProduct(int id) => open(_slugOf('product'), params: {'id': id});

  @override
  void openCategory(int id) => open(_slugOf('category'), params: {'id': id});

  @override
  void openSearch([String? query]) => open(_slugOf('search'), params: {'q': ?query});

  @override
  void openCart() => open(_slugOf('cart'));

  /// Routes an `appcanvas://…` link (deep link, push tap). [coldStart] also routes `order-complete` (normally handled by
  /// the payment WebView) — to the ORDER screen, which shows the server's status: a link alone never claims success.
  /// `preview` links are checked ([previewSiteAllowed]) and always confirmed by the user (Cancel is the default);
  /// nothing about them is persisted. Push taps never reach here with preview / order-complete links.
  void routeLink(DeepLink link, {bool coldStart = false}) {
    switch (link.kind) {
      case DeepLinkKind.product:
        if (link.id != null) openProduct(link.id!);
      case DeepLinkKind.category:
        if (link.id != null) openCategory(link.id!);
      case DeepLinkKind.order:
        if (link.id != null) open(_slugOf('order'), params: {'id': link.id});
      case DeepLinkKind.screen:
        final params = {...link.params}..remove('slug');
        open(link.params['slug']!, params: params);
      case DeepLinkKind.search:
        openSearch(link.params['q']);
      case DeepLinkKind.cart:
        openCart();
      case DeepLinkKind.orderComplete:
        if (coldStart && link.id != null) open(_slugOf('order'), params: {'id': link.id});
      case DeepLinkKind.preview:
        unawaited(_confirmPreview(link.params['site']!, link.params['token']!));
    }
  }

  bool _askingPreview = false;

  Future<void> _confirmPreview(String site, String token) async {
    final ctx = _ctx;
    if (!previewSiteAllowed(site, isRelease: kReleaseMode) || token.isEmpty) {
      if (ctx != null && ctx.mounted) showToast(ctx, tr(ctx, kSecurityStrings, 'previewBlocked'), tone: 'error');
      return;
    }
    if (ctx == null || !ctx.mounted || _askingPreview) return;
    _askingPreview = true;
    try {
      if (await confirmPreview(ctx, site)) _ref.read(previewSessionProvider.notifier).state = PreviewSession(site: site.trim(), token: token);
    } finally {
      _askingPreview = false;
    }
  }
}

final engineNavigatorProvider = Provider<EngineNavigator>((ref) => EngineNavigator(ref));

Map<String, Object?> _paramsOf(GoRouterState s) => {...s.uri.queryParameters};

/// Builds the router for a navigation config.
GoRouter buildRouter(EngineNavigator nav, NavConfig cfg, {String? initialLocation}) {
  Widget drawer() => EngineDrawer(cfg: cfg, nav: nav);
  final RouteBase root = cfg.tabs
      ? StatefulShellRoute.indexedStack(
          builder: (context, state, shell) => TabShell(shell: shell, cfg: cfg, nav: nav),
          branches: [
            for (final slug in cfg.tabSlugs)
              StatefulShellBranch(
                routes: [
                  GoRoute(path: '/t/$slug', builder: (context, state) => ScreenHost(key: ValueKey('tab-$slug'), slug: slug, params: _paramsOf(state), isRoot: true)),
                ],
              ),
          ],
        )
      : GoRoute(
          path: '/t/:slug',
          builder: (context, state) {
            final slug = state.pathParameters['slug']!;
            return ScreenHost(key: ValueKey('root-$slug'), slug: slug, params: _paramsOf(state), isRoot: true, drawer: cfg.type == 'drawer' ? drawer() : null);
          },
        );
  final gate = cfg.gate;
  return GoRouter(
    navigatorKey: nav.rootKey,
    initialLocation: initialLocation ?? '/t/${cfg.initial}',
    // Features > Sign-in required: a guest only gets the sign-in / register screens (there is no skip); once signed in, the first screen
    redirect: gate == null ? null : (context, state) => gate.redirect(path: state.uri.path, loggedIn: nav._signedIn, initial: cfg.initial),
    refreshListenable: gate == null ? null : nav.signInChanges,
    routes: [
      root,
      GoRoute(
        path: '/s/:slug',
        parentNavigatorKey: nav.rootKey,
        builder: (context, state) => ScreenHost(key: ValueKey(state.uri.toString()), slug: state.pathParameters['slug']!, params: _paramsOf(state)),
      ),
    ],
    errorBuilder: (context, state) => ScreenHost(slug: cfg.initial, isRoot: true),
  );
}

/// Bottom tab bar (designer Frame.tsx BottomNav): labels per language, icon/activeIcon, live badges, label modes,
/// pill/line indicator, floating style, requiresAuth tabs, visibility conditions.
class TabShell extends ConsumerWidget {
  const TabShell({super.key, required this.shell, required this.cfg, required this.nav});
  final StatefulNavigationShell shell;
  final NavConfig cfg;
  final EngineNavigator nav;

  Future<void> _tap(BuildContext context, WidgetRef ref, int index) async {
    final item = cfg.items[index];
    if (boolOf(item['requiresAuth']) && !ref.read(authProvider).isLoggedIn) {
      await nav.modal<Object?>(ref.read(currentReleaseProvider)?.slugOfKind('login') ?? 'login');
      if (!ref.read(authProvider).isLoggedIn) return;
    }
    ref.read(releaseProvider.notifier).applyPending();
    shell.goBranch(index, initialLocation: index == shell.currentIndex);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens as AppTokens;
    final rel = ref.watch(currentReleaseProvider);
    final lang = ref.watch(languageProvider);
    final vars = ref.watch(globalScopeProvider);
    final c = t.component('bottomNav');
    final floating = boolOf(c['floating']);
    final labelMode = str(c['labelMode'], 'always');
    final indicator = str(c['indicator'], 'pill');
    final height = dblOf(c['height'], 64);
    final initialIndex = cfg.tabSlugs.indexOf(cfg.initial);
    final items = <Widget>[];
    for (var i = 0; i < cfg.items.length; i++) {
      final it = cfg.items[i];
      if (it['visible'] != null && !evaluateCondition(it['visible'], vars)) continue;
      final on = i == shell.currentIndex;
      final color = on ? t.primary : t.textMuted;
      final label = resolveL10n(it['label'], lang, rel?.defaultLanguage ?? 'en');
      final showLabel = labelMode == 'always' || (labelMode == 'selected' && on);
      // An "icon when selected" equal to the normal icon (what the templates ship) is no distinct active icon: Fluent then draws
      // the filled twin of the tab icon (see iconOfSelected).
      final hasActiveIcon = it['activeIcon'] != null && it['activeIcon'] != it['icon'];
      final icon = (on ? (hasActiveIcon ? context.designerIcon(it['activeIcon']) : context.designerIconSelected(it['icon'])) : context.designerIcon(it['icon'])) ??
          context.appIcon(AppIcons.circleOutlined);
      items.add(Expanded(
        child: Semantics(
          selected: on,
          button: true,
          label: label,
          excludeSemantics: true,
          child: InkResponse(
            onTap: () => _tap(context, ref, i),
            containedInkWell: true,
            highlightShape: BoxShape.rectangle,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              spacing: 2,
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  decoration: BoxDecoration(
                    color: on && indicator == 'pill' ? withAlpha(t.primary, 0.14) : Colors.transparent,
                    borderRadius: BorderRadius.circular(indicator == 'line' ? 0 : 999),
                    border: Border(top: BorderSide(color: on && indicator == 'line' ? t.primary : Colors.transparent, width: 2)),
                  ),
                  child: Consumer(builder: (context, ref, _) => CountBadge(count: it['badge'] == null ? 0 : badgeCount(ref, it['badge']), child: Icon(icon, size: 24, color: color))),
                ),
                if (showLabel) Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.text('caption').copyWith(color: color, fontWeight: on ? FontWeight.w600 : FontWeight.w500)),
              ],
            ),
          ),
        ),
      ));
    }
    final bar = Material(
      color: floating ? t.surface : t.background,
      elevation: floating ? 8 : 0,
      shadowColor: const Color(0x24000000),
      borderRadius: floating ? BorderRadius.circular(floatingBarRadius(t, c['radius'])) : null,
      child: SizedBox(height: height, child: Row(children: items)),
    );
    // `navigation.trailingAction`: a round button at the end of the FLOATING bar, in the same row (ignored otherwise)
    final trailing = floating ? _trailingAction(context, ref, rel, lang, vars, t) : null;
    final bottom = floating
        ? SafeArea(
            top: false,
            minimum: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: trailing == null ? bar : Row(crossAxisAlignment: CrossAxisAlignment.center, spacing: 12, children: [Expanded(child: bar), trailing]),
          )
        : DecoratedBox(
            decoration: BoxDecoration(color: t.background, border: Border(top: BorderSide(color: t.border))),
            child: SafeArea(top: false, child: bar),
          );
    return PopScope(
      canPop: shell.currentIndex == initialIndex || initialIndex < 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && initialIndex >= 0) shell.goBranch(initialIndex);
      },
      child: Scaffold(body: shell, bottomNavigationBar: bottom, extendBody: floating),
    );
  }
}

/// Corner radius of the floating bottom bar: `theme.components.bottomNav.radius`, 0..48 (a pill = 48), default 22.
double floatingBarRadius(AppTokens t, Object? v) {
  final r = t.tryRadius(v);
  return r == null || !r.isFinite ? 22 : r.clamp(0.0, 48.0).toDouble();
}

extension on TabShell {
  /// The round action button next to the floating bar (docs/QUICKCOMMERCE.md §6) or null (absent, hidden by its `visible`
  /// condition, nothing to draw). Size 40..72 (default 56); image, else icon, else label; the action runs through the
  /// normal action runner.
  Widget? _trailingAction(BuildContext context, WidgetRef ref, Release? rel, String lang, Map<String, Object?> vars, AppTokens t) {
    final raw = rel?.navigation['trailingAction'];
    if (raw is! Map) return null;
    final cfg = asMap(raw);
    if (cfg['visible'] != null && !evaluateCondition(cfg['visible'], vars)) return null;
    final def = rel?.defaultLanguage ?? 'en';
    final label = toText(resolveBinding(resolveL10n(cfg['label'], lang, def), vars)).trim();
    final img = cfg['image'];
    final url = safeMediaUrl(img is Map ? strOrNull(img['url']) : (img is String ? img : null));
    final icon = context.designerIcon(cfg['icon']);
    if (url == null && icon == null && label.isEmpty) return null;
    final rs = cfg['size'];
    final size = rs is num && rs.isFinite ? rs.toDouble().clamp(40.0, 72.0) : 56.0;
    final bg = t.tryColor(cfg['background']) ?? t.primary;
    final fg = t.tryColor(cfg['color']) ?? (bg == t.primary ? t.onPrimary : onColor(bg));
    final action = cfg['action'] is Map ? asMap(cfg['action']) : null;
    void run() {
      if (action == null || !context.mounted) return;
      final scope = EngineScope(
        vars: vars,
        registry: ref.read(nodeRegistryProvider),
        lang: lang,
        defaultLang: def,
        options: ExprOptions(currency: rel!.currency),
        child: const SizedBox.shrink(),
      );
      ActionRunner.of(context, scope: scope, nodeId: 'nav.trailingAction').run(action);
    }

    final Widget content = url != null
        ? SizedBox.square(dimension: size, child: ClipOval(child: NetImage(image: Img(url: url), widthHint: size)))
        : icon != null
            ? Icon(icon, size: size * 0.46, color: fg)
            : Padding(
                padding: const EdgeInsets.all(6),
                child: FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1, style: t.text('button').copyWith(color: fg))),
              );
    return Semantics(
      button: true,
      label: label.isEmpty ? str(cfg['icon']).replaceAll('_', ' ') : label,
      excludeSemantics: true,
      child: Material(
        color: bg,
        elevation: 8,
        shadowColor: const Color(0x24000000),
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(onTap: action == null ? null : run, child: SizedBox.square(dimension: size, child: Center(child: content))),
      ),
    );
  }
}

/// Drawer navigation (navigation.type == drawer).
class EngineDrawer extends ConsumerWidget {
  const EngineDrawer({super.key, required this.cfg, required this.nav});
  final NavConfig cfg;
  final EngineNavigator nav;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final rel = ref.watch(currentReleaseProvider);
    final lang = ref.watch(languageProvider);
    final vars = ref.watch(globalScopeProvider);
    final def = rel?.defaultLanguage ?? 'en';
    final header = asMap(cfg.drawer['header']);
    String l(Object? v) => toText(resolveBinding(resolveL10n(v, lang, def), vars));
    return Drawer(
      backgroundColor: t.background,
      child: SafeArea(
        child: ListView(
          children: [
            if (header.isNotEmpty)
              Padding(
                padding: const EdgeInsets.all(20),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 4, children: [
                  if (l(header['title']).isNotEmpty) Text(l(header['title']), style: t.text('headline').copyWith(color: t.textColor)),
                  if (l(header['subtitle']).isNotEmpty) Text(l(header['subtitle']), style: t.text('body').copyWith(color: t.textMuted)),
                ]),
              ),
            for (final it in cfg.items)
              if (it['visible'] == null || evaluateCondition(it['visible'], vars))
                ListTile(
                  leading: Icon(context.designerIcon(it['icon']) ?? context.appIcon(AppIcons.circleOutlined), color: t.textColor),
                  title: Text(l(it['label']), style: t.text('body').copyWith(color: t.textColor)),
                  trailing: it['badge'] == null ? null : Consumer(builder: (c, ref, _) => CountBadge(count: badgeCount(ref, it['badge']), child: const SizedBox(width: 8))),
                  onTap: () {
                    Navigator.of(context).pop();
                    nav.open(str(it['screen']), params: {for (final e in asMap(it['params']).entries) e.key: e.value});
                  },
                ),
          ],
        ),
      ),
    );
  }
}
