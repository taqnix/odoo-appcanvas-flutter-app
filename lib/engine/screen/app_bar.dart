// Screen app bar from `screen.appBar` (designer/src/canvas/Frame.tsx AppBarView): modes default | large | transparent |
// hidden, L10n/bound title, back / menu / close leading, logo, search field, action icons with live badges.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/features.dart';
import '../../core/json.dart';
import '../../core/providers.dart';
import '../../core/strings.dart';
import '../actions/action_runner.dart';
import '../blocks/kit.dart';
import '../contracts.dart';
import '../expr/expr.dart';
import '../expr/l10n.dart';
import '../icons.dart';
import '../release/release_store.dart';
import '../render/engine_scope.dart';
import '../runtime/feature_gate.dart';
import '../strings.dart';
import '../theme/tokens.dart';
import '../app_icons.dart';
import 'app_bar_scroll.dart';

/// Live count for a badge kind (cart | wishlist | notifications).
int badgeCount(WidgetRef ref, Object? kind) {
  try {
    return switch (kind) {
      'cart' => ref.watch(cartCountProvider),
      'wishlist' => ref.watch(appFeaturesProvider).wishlist ? ref.watch(wishlistProvider).ids.length : 0,
      'notifications' => ref.watch(unreadNotificationsProvider),
      _ => 0,
    };
  } catch (_) {
    return 0;
  }
}

enum LeadingKind { none, back, close, menu }

class EngineAppBar extends ConsumerWidget implements PreferredSizeWidget {
  const EngineAppBar({super.key, required this.bar, required this.title, required this.scope, required this.leading, this.onSearch, this.initialQuery = '', this.searchScreen = false, this.scrolled, this.scrollOffset, this.statusBarBackdrop, this.appLogo});

  final JsonMap bar;
  final String title;
  final EngineScope scope;
  final LeadingKind leading;
  /// search field submit (search screens)
  final ValueChanged<String>? onSearch;
  final String initialQuery;
  /// this is the search screen: the app-bar search field edits the query; elsewhere it is a button that opens search
  final bool searchScreen;
  /// transparent mode: 0 (over the hero) → 1 (content scrolled past it); the bar fades in its surface and title
  final ValueListenable<double>? scrolled;
  /// the screen's vertical scroll offset in px (docs/PRODUCT_LAYOUTS.md §6): drives `scrollEffect: solidify` over 0..80 px
  final ValueListenable<double>? scrollOffset;
  /// transparent mode on an edge-to-edge screen: the colour behind the status bar (the first body child's background), which
  /// decides the icon contrast while the bar is still see-through
  final Color? statusBarBackdrop;
  /// App settings > App > Logo (`app.logo`): shown in place of the title of a plain bar that has no logo of its own (the home screen's)
  final Object? appLogo;

  String get mode => str(bar['mode'], 'default');

  /// `appBar.scrollEffect: solidify` (only a transparent bar solidifies; every other mode ignores it)
  bool get solidify => appBarSolidifies(bar);

  /// `appBar.buttonStyle: circle`: 40 px round backings behind the leading button and the action icons
  bool get circle => appBarButtonStyleOf(bar) == 'circle';

  @override
  Size get preferredSize => Size.fromHeight(mode == 'large' ? 104 : kToolbarHeight);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sc = scrolled;
    final off = scrollOffset;
    if (solidify) {
      // the scroll effect: 0..80 px of the screen's scroll offset (without an offset source the bar stays at its start state)
      if (off == null) return _build(context, 0, effect: appBarScrollAt(0));
      return ValueListenableBuilder<double>(valueListenable: off, builder: (context, y, _) => _build(context, 0, effect: appBarScrollAt(y)));
    }
    if (mode == 'transparent' && sc != null) {
      return ValueListenableBuilder<double>(valueListenable: sc, builder: (context, p, _) => _build(context, p.clamp(0.0, 1.0)));
    }
    return _build(context, 0);
  }

  /// [p]: transparent-mode scroll progress (0 = floating icons over the hero, 1 = solid bar with title); with [effect]
  /// (`scrollEffect: solidify`) every progress value comes from the pure scroll mapping instead.
  Widget _build(BuildContext context, double p, {AppBarScroll? effect}) {
    final t = context.tokens as AppTokens;
    final transparent = mode == 'transparent';
    final large = mode == 'large';
    if (effect != null) p = effect.barOpacity;
    // solidify: the bar fades to `appBar.background`, else the theme's SURFACE colour (docs/PRODUCT_LAYOUTS.md §6)
    final solid = t.tryColor(bar['background']) ?? (effect != null ? t.surface : t.background);
    final bg = transparent ? withAlpha(solid, p) : solid;
    // round buttons (and the solidify effect) put the icons over an image: `appBar.foreground`, else white, until the bar is solid;
    // from there they are the on-surface colour. Every other transparent bar keeps its icon colour (scrim style).
    final overImage = transparent && (effect != null || circle);
    final overImageColor = t.tryColor(bar['foreground']) ?? Colors.white;
    final fg = overImage ? Color.lerp(overImageColor, t.textColor, effect?.iconT ?? p)! : (t.tryColor(bar['foreground']) ?? t.textColor);
    final backing = effect?.backingOpacity ?? (1 - p);
    final appBarCfg = t.component('appBar');
    final center = boolOf(appBarCfg['centerTitle']);
    final elevation = transparent ? 0.0 : dblOf(appBarCfg['elevation']);
    String s(String k) => tr(context, kEngineStrings, k);

    // over the hero every icon sits on a translucent circular scrim (token surface); the scrim fades out as the bar
    // becomes solid. The scroll effect has none of it: its icons are white (or `foreground`) and a `plain` button style is bare.
    Widget circled(Widget icon) => circle
        ? _RoundBacking(color: transparent ? withAlpha(const Color(0xFF000000), 0.35 * backing) : t.surfaceAlt, child: icon)
        : transparent && p < 1 && effect == null
        ? DecoratedBox(
            decoration: BoxDecoration(
              color: withAlpha(solid, 0.88 * (1 - p)),
              shape: BoxShape.circle,
              boxShadow: [BoxShadow(color: withAlpha(const Color(0xFF000000), 0.12 * (1 - p)), blurRadius: 6, offset: const Offset(0, 1))],
            ),
            child: Padding(padding: const EdgeInsets.all(6), child: icon),
          )
        : icon;

    // round buttons: the 40 px backing sits inside a 48 px tap target (no extra padding), every other style keeps the stock button
    Widget button({required String tooltip, required VoidCallback? onPressed, required Widget icon}) => IconButton(
          tooltip: tooltip,
          onPressed: onPressed,
          style: circle ? IconButton.styleFrom(padding: EdgeInsets.zero, fixedSize: const Size(48, 48)) : null,
          icon: icon,
        );

    Widget? lead;
    switch (leading) {
      case LeadingKind.back:
        lead = button(
          tooltip: s('back'),
          onPressed: () => context.nav.back(),
          icon: circled(AppIcon(Theme.of(context).platform == TargetPlatform.iOS ? AppIcons.arrowBackIosNew : AppIcons.arrowBack, size: 22, color: fg)),
        );
      case LeadingKind.close:
        lead = button(tooltip: s('close'), onPressed: () => Navigator.of(context).maybePop(), icon: circled(AppIcon(AppIcons.close, color: fg)));
      case LeadingKind.menu:
        lead = Builder(builder: (c) => button(tooltip: s('menu'), onPressed: () => Scaffold.maybeOf(c)?.openDrawer(), icon: circle ? circled(AppIcon(AppIcons.menu, color: fg)) : AppIcon(AppIcons.menu, color: fg)));
      case LeadingKind.none:
        lead = null;
    }

    final logo = scope.registry.lookup('image') == null ? null : (_logoUrl(bar['logo']) ?? (mode == 'default' ? _logoUrl(appLogo) : null));
    Widget? titleW;
    if (boolOf(bar['searchField'])) {
      titleW = Padding(
        // bounded by the toolbar; keeps a gap to the screen edge (or to the action icons) in both directions
        padding: EdgeInsetsDirectional.only(end: asMapList(bar['actions']).isEmpty ? 16 : 4),
        child: _SearchField(
          initial: initialQuery,
          onSubmit: onSearch,
          hint: s('search'),
          editable: searchScreen,
          onOpen: () => context.nav.openSearch(),
        ),
      );
    } else if (logo != null) {
      titleW = SizedBox(height: 28, child: Image.network(logo, fit: BoxFit.contain, semanticLabel: title, errorBuilder: (_, _, _) => Text(title)));
    } else if (!transparent && !large) {
      titleW = Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.text('title').copyWith(color: fg));
    } else if (transparent && p > 0) {
      titleW = Opacity(opacity: p, child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.text('title').copyWith(color: fg)));
    }

    final actions = <Widget>[
      for (final a in asMapList(bar['actions']))
        Consumer(builder: (context, ref, _) {
          final icon = context.designerIcon(a['icon']) ?? context.appIcon(AppIcons.helpOutline);
          final count = a['badge'] == null ? 0 : badgeCount(ref, a['badge']);
          final action = a['action'] is Map ? asMap(a['action']) : null;
          // the wishlist button (or a button to a switched-off feature) is not drawn
          final features = ref.watch(appFeaturesProvider);
          if (badgeBlocked(a['badge'], features) || actionBlocked(action, features, ref.watch(currentReleaseProvider))) return const SizedBox.shrink();
          return button(
            tooltip: str(a['icon']).replaceAll('_', ' '),
            onPressed: action == null ? null : () => _runAction(context, action),
            icon: circled(CountBadge(count: count, child: Icon(icon, size: 24, color: fg))),
          );
        }),
      if (center && asMapList(bar['actions']).isEmpty && titleW != null) const SizedBox(width: 48),
    ];

    final SystemUiOverlayStyle overlay;
    if (transparent && overImage && statusBarBackdrop == null && p < 0.5) {
      // over the image: the status bar icons match the button icons (light icons = a dark image behind them)
      overlay = ThemeData.estimateBrightnessForColor(overImageColor) == Brightness.light ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark;
    } else {
      final overBar = transparent ? (statusBarBackdrop != null && p < 0.5 ? statusBarBackdrop! : (effect != null ? solid : t.background)) : bg;
      overlay = ThemeData.estimateBrightnessForColor(overBar) == Brightness.light ? SystemUiOverlayStyle.dark : SystemUiOverlayStyle.light;
    }

    return AppBar(
      backgroundColor: bg,
      foregroundColor: fg,
      surfaceTintColor: Colors.transparent,
      elevation: elevation,
      scrolledUnderElevation: transparent ? 0 : elevation,
      shadowColor: const Color(0x1F000000),
      shape: transparent && p > 0 ? Border(bottom: BorderSide(color: withAlpha(t.border, p))) : null,
      systemOverlayStyle: overlay,
      automaticallyImplyLeading: false,
      leading: lead,
      titleSpacing: lead == null ? 16 : 0,
      centerTitle: center,
      title: titleW,
      actions: actions,
      toolbarHeight: kToolbarHeight,
      bottom: large
          ? PreferredSize(
              preferredSize: const Size.fromHeight(48),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.text('displayMedium').copyWith(color: fg)),
                ),
              ),
            )
          : null,
    );
  }

  void _runAction(BuildContext context, JsonMap action) {
    ActionRunner.of(context, scope: scope, nodeId: 'appBar').run(action);
  }

  static String? _logoUrl(Object? v) {
    final u = v is Map ? str(v['url']) : (v is String ? v : '');
    if (u.isEmpty) return null;
    final uri = Uri.tryParse(u);
    return uri != null && (uri.scheme == 'https' || uri.scheme == 'http') ? u : null;
  }
}

/// The 40 px round backing of `appBar.buttonStyle: circle` (black at 35 % over an image, surface-alt on a solid bar).
class _RoundBacking extends StatelessWidget {
  const _RoundBacking({required this.color, required this.child});
  final Color color;
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(width: 40, height: 40, alignment: Alignment.center, decoration: BoxDecoration(color: color, shape: BoxShape.circle), child: child);
}

class _SearchField extends StatefulWidget {
  const _SearchField({required this.initial, required this.onSubmit, required this.hint, required this.editable, required this.onOpen});
  final String initial;
  final ValueChanged<String>? onSubmit;
  final String hint;
  /// false: read-only, a tap opens the search screen
  final bool editable;
  final VoidCallback onOpen;
  @override
  State<_SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends State<_SearchField> {
  late final TextEditingController _c = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return SizedBox(
      height: 40,
      width: double.infinity,
      child: TextField(
        key: const ValueKey('appBar.search'),
        controller: _c,
        readOnly: !widget.editable,
        showCursor: widget.editable,
        enableInteractiveSelection: widget.editable,
        onTap: widget.editable ? null : widget.onOpen,
        autofocus: widget.editable && widget.initial.isEmpty,
        textInputAction: TextInputAction.search,
        onSubmitted: (q) => widget.onSubmit?.call(q.trim()),
        style: t.text('body').copyWith(color: t.textColor),
        decoration: InputDecoration(
          hintText: widget.hint,
          isDense: true,
          filled: true,
          fillColor: t.surfaceAlt,
          prefixIcon: AppIcon(AppIcons.search, size: 20, color: t.textMuted),
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(999), borderSide: BorderSide.none),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(999), borderSide: BorderSide.none),
          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(999), borderSide: BorderSide(color: t.primary)),
        ),
      ),
    );
  }
}

/// Screen title: `appBar.title` (else `screen.title`), per language, then `{{bindings}}`.
String screenTitle(Object? appBarTitle, Object? screenTitle, EngineScope scope) {
  final raw = (appBarTitle is String && appBarTitle.isNotEmpty) || appBarTitle is Map ? appBarTitle : screenTitle;
  final l = isL10nMap(raw) ? resolveL10n(raw, scope.lang, scope.defaultLang) : raw;
  return toText(resolveBinding(l, scope.vars, scope.options));
}
