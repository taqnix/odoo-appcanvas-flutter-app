// App root: boot (core session + release, stale-while-revalidate), theme/locale/RTL from the release, gates
// (maintenance, forced update, engine banner), router, deep links, push links, preview ribbon.
import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/api/storage.dart';
import '../core/deep_link.dart';
import '../core/features.dart';
import '../core/json.dart';
import '../core/providers.dart';
import '../core/push/push_banner.dart';
import '../core/strings.dart';
import '../engine/actions/action_runner.dart';
import '../engine/contracts.dart';
import '../engine/expr/l10n.dart';
import '../engine/release/language_choice.dart';
import '../engine/release/release.dart';
import '../engine/release/release_store.dart';
import '../engine/render/diagnostics.dart';
import '../engine/runtime/engine_state.dart';
import '../engine/runtime/feature_gate.dart';
import '../engine/runtime/prefs.dart';
import '../engine/screen/screen_host.dart';
import '../engine/strings.dart';
import '../engine/theme/theme_data.dart';
import '../engine/theme/tokens.dart';
import '../features/catalog/state/browser_query.dart' show recentSearchesProvider;
import '../features/commerce/commerce_providers.dart' show lastPlacedOrderProvider;
import 'navigation.dart';
import 'security_ui.dart';
import '../engine/app_icons.dart';

/// Values read from disk before the first frame.
class BootValues {
  const BootValues({this.language, this.themeMode, this.engineState = const EngineState(), this.appVersion = '1.0.0'});
  final String? language;
  final String? themeMode;
  final EngineState engineState;
  final String appVersion;
}

/// Provider overrides that wire the engine into the shared contracts.
List<Override> engineOverrides(BootValues boot) => [
      initialEngineStateProvider.overrideWithValue(boot.engineState),
      appVersionProvider.overrideWithValue(boot.appVersion),
      screenNavigatorProvider.overrideWith((ref) => ref.watch(engineNavigatorProvider)),
      releaseConfigProvider.overrideWith((ref) => ref.watch(currentReleaseProvider)?.raw ?? emptyJson()),
      if (boot.language != null) languageProvider.overrideWith((ref) => boot.language!),
      if (boot.themeMode != null) themeModeProvider.overrideWith((ref) => boot.themeMode!),
      userLanguageProvider.overrideWithValue(boot.language != null),
      signOutCleanersProvider.overrideWith((ref) => [
            () => ref.read(recentSearchesProvider).clear(),
            () => ref.read(dataCacheProvider).clear(),
            () => ref.read(lastPlacedOrderProvider.notifier).state = null,
          ]),
    ];

/// true when the user picked a language before (else the release default is used).
final userLanguageProvider = Provider<bool>((ref) => false);

/// Deep-link source (app_links in the app, fakes in tests).
final linkSourceProvider = Provider<({Future<Uri?> Function() initial, Stream<Uri> stream})>((ref) {
  final links = AppLinks();
  return (initial: links.getInitialLink, stream: links.uriLinkStream);
});

class AppCanvasApp extends ConsumerStatefulWidget {
  const AppCanvasApp({super.key});
  @override
  ConsumerState<AppCanvasApp> createState() => _AppCanvasAppState();
}

class _AppCanvasAppState extends ConsumerState<AppCanvasApp> {
  GoRouter? _router;
  String _routerSig = '';
  final List<(DeepLink, bool)> _pendingLinks = [];
  StreamSubscription<Uri>? _linkSub;
  StreamSubscription<DeepLink>? _pushSub;
  StreamSubscription<void>? _keychainSub;
  bool _keychainNoticePending = false;
  bool _keychainNoticeShown = false;
  bool _coreWired = false;
  final Map<bool, AppTokens> _tokens = {};
  Object? _tokensFrom;
  late bool _userPickedLanguage = ref.read(userLanguageProvider);
  bool _settingDefault = false;
  /// preview sessions whose welcome screen was already shown (`preview:<token>`)
  final Set<String> _welcomeDone = {};

  EngineNavigator get _nav => ref.read(engineNavigatorProvider);

  @override
  void initState() {
    super.initState();
    Future.microtask(() => ref.read(releaseProvider.notifier).start());
    _listenLinks();
  }

  Future<void> _listenLinks() async {
    try {
      final src = ref.read(linkSourceProvider);
      final first = await src.initial();
      final l = DeepLink.parse(first);
      if (l != null) _route(l, coldStart: true);
      _linkSub = src.stream.listen((u) {
        final l = DeepLink.parse(u);
        if (l != null) _route(l);
      });
    } catch (e) {
      if (kDebugMode) debugPrint('[appcanvas] deep links unavailable: $e');
    }
  }

  void _route(DeepLink link, {bool coldStart = false}) {
    // every link (preview included: it needs the confirmation dialog) waits for the router
    if (_router == null) {
      _pendingLinks.add((link, coldStart));
      return;
    }
    _nav.routeLink(link, coldStart: coldStart);
  }

  void _wireCore() {
    if (_coreWired) return;
    _coreWired = true;
    try {
      // a notification never starts a preview session nor claims a payment result
      _pushSub = ref.read(pushLinkStreamProvider).listen((l) {
        if (l.kind != DeepLinkKind.preview && l.kind != DeepLinkKind.orderComplete) _route(l);
      });
      final secure = ref.read(coreStorageProvider).secure;
      if (secure is KeychainSecureStore) {
        if (secure.usingFallback) {
          _keychainNoticePending = true;
        } else {
          _keychainSub = secure.fallbackActivated.listen((_) => setState(() => _keychainNoticePending = true));
        }
      }
      unawaited(ref.read(pushServiceProvider).requestPermissionIfNeeded());
      ref.read(analyticsProvider).track('app_open');
    } catch (e) {
      if (kDebugMode) debugPrint('[appcanvas] core services unavailable: $e');
    }
  }

  @override
  void dispose() {
    _linkSub?.cancel();
    _pushSub?.cancel();
    _keychainSub?.cancel();
    _router?.dispose();
    super.dispose();
  }

  /// One-time, non-blocking: the keychain is unavailable, so the sign-in lives in memory only.
  void _showKeychainNotice() {
    final ctx = _nav.rootKey.currentContext;
    if (_keychainNoticeShown || ctx == null || !ctx.mounted) return;
    _keychainNoticeShown = true;
    _keychainNoticePending = false;
    showToast(ctx, tr(ctx, kSecurityStrings, 'keychainNotice'));
  }

  AppTokens _tokensFor(Release rel, bool dark) {
    if (!identical(_tokensFrom, rel.raw)) {
      _tokens.clear();
      _tokensFrom = rel.raw;
    }
    return _tokens[dark] ??= AppTokens(rel.theme, dark: dark, font: googleFont);
  }

  ThemeMode _themeMode(Release rel, String user) {
    final policy = str(rel.features['darkMode'], 'system');
    final mode = policy == 'user' ? user : policy;
    return switch (mode) { 'light' => ThemeMode.light, 'dark' => ThemeMode.dark, _ => ThemeMode.system };
  }

  /// Features > Welcome screens: the screen to open now (first launch on this device; once per preview session), or null.
  String? _pendingWelcome(Release rel) {
    final preview = ref.read(previewSessionProvider);
    final key = preview == null ? 'live' : 'preview:${preview.token}';
    return pendingWelcome(
      rel,
      shownOnDevice: ref.read(engineStateProvider).welcomeShown || _welcomeDone.contains(key),
      previewActive: preview != null,
      shownInThisPreview: _welcomeDone.contains(key),
    );
  }

  void _welcomeShown() {
    final preview = ref.read(previewSessionProvider);
    _welcomeDone.add(preview == null ? 'live' : 'preview:${preview.token}');
    // the device flag is written after this frame (a provider must not change while the tree builds)
    if (preview == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) ref.read(engineStateProvider.notifier).markWelcomeShown();
      });
    }
  }

  GoRouter _routerFor(Release rel) {
    final cfg = NavConfig.of(rel);
    final nav = _nav;
    if (_router == null || cfg.signature != _routerSig) {
      final old = _router;
      // the welcome screen is the first screen of the first launch (no flash of the home screen under it)
      final welcome = _pendingWelcome(rel);
      _router = buildRouter(nav, cfg, initialLocation: welcome == null ? null : '/s/$welcome');
      if (welcome != null) _welcomeShown();
      _routerSig = cfg.signature;
      nav
        ..router = _router
        ..config = cfg;
      if (old != null) WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
      if (_pendingLinks.isNotEmpty) {
        final pending = List.of(_pendingLinks);
        _pendingLinks.clear();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          for (final (l, cold) in pending) {
            nav.routeLink(l, coldStart: cold);
          }
        });
      }
    }
    // a preview session started after the router was built: its welcome screen opens on top of what is showing
    final late = _router != null ? _pendingWelcome(rel) : null;
    if (late != null && ref.read(previewSessionProvider) != null) {
      _welcomeShown();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) nav.open(late);
      });
    }
    return _router!;
  }

  @override
  Widget build(BuildContext context) {
    // language: the customer's own choice while the release offers it; else the phone's language when the release lists it, else the
    // release default. Only an explicit choice is persisted.
    ref.listen<Release?>(currentReleaseProvider, (_, rel) {
      if (rel == null || rel.languages.isEmpty) return;
      final lang = ref.read(languageProvider);
      final want = startLanguage(rel, current: lang, userPicked: _userPickedLanguage, device: ref.read(deviceLocalesProvider));
      if (want != lang) {
        _settingDefault = true;
        ref.read(languageProvider.notifier).state = want;
        _settingDefault = false;
      }
      // Features > Search history is off: what an earlier release stored on this device goes away
      if (!AppFeatures.fromJson(rel.features).searchHistory) unawaited(ref.read(recentSearchesProvider).load());
    });
    ref.listen<String>(languageProvider, (_, l) {
      if (_settingDefault) return;
      _userPickedLanguage = true;
      ref.read(enginePrefsProvider).set(kPrefLanguage, l);
    });
    ref.listen<String>(themeModeProvider, (_, m) => ref.read(enginePrefsProvider).set(kPrefTheme, m));
    // Features > Sign-in required: the router re-checks its gate when the shopper signs in or out
    ref.listen<bool>(authProvider.select((a) => a.isLoggedIn), (_, _) => _nav.signInChanges.value++);

    final core = ref.watch(coreReadyProvider);
    final rs = ref.watch(releaseProvider);
    final rel = rs.release;
    final lang = ref.watch(languageProvider);
    if (!core.isLoading) _wireCore();

    if (rel == null) {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildThemeData(AppTokens(const {}, dark: false)),
        darkTheme: buildThemeData(AppTokens(const {}, dark: true)),
        home: rs.error != null
            ? Builder(
                builder: (context) => Scaffold(
                  body: StatusView(
                    icon: AppIcons.wifiOff,
                    title: tr(context, kEngineStrings, 'offlineTitle'),
                    body: tr(context, kEngineStrings, 'offlineBody'),
                    onRetry: () => ref.read(releaseProvider.notifier).retry(),
                  ),
                ),
              )
            : const SplashView(),
      );
    }

    final light = _tokensFor(rel, false);
    final dark = _tokensFor(rel, true);
    final language = rel.language(lang);
    final locales = rel.languages.isEmpty ? [Locale(lang)] : [for (final l in rel.languages) Locale(l.code)];
    final theme = buildThemeData(light);
    final darkTheme = buildThemeData(dark);
    final mode = _themeMode(rel, ref.watch(themeModeProvider));
    const delegates = [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate];
    Widget decorate(BuildContext context, Widget? child) => Directionality(
          textDirection: language.rtl ? TextDirection.rtl : TextDirection.ltr,
          child: PushBannerHost(child: EngineOverlays(child: child ?? const SizedBox.shrink())),
        );

    if (core.isLoading) {
      return MaterialApp(debugShowCheckedModeBanner: false, theme: theme, darkTheme: darkTheme, themeMode: mode, home: SplashView(release: rel));
    }

    final gate = ref.watch(releaseGateProvider);
    if (gate.kind != GateKind.none) {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme,
        darkTheme: darkTheme,
        themeMode: mode,
        locale: Locale(lang),
        supportedLocales: locales,
        localizationsDelegates: delegates,
        builder: decorate,
        home: GateView(gate: gate),
      );
    }

    if (_keychainNoticePending && !_keychainNoticeShown) WidgetsBinding.instance.addPostFrameCallback((_) => _showKeychainNotice());
    return MaterialApp.router(
      debugShowCheckedModeBanner: false,
      title: rel.appName,
      theme: theme,
      darkTheme: darkTheme,
      themeMode: mode,
      locale: Locale(lang),
      supportedLocales: locales,
      localizationsDelegates: delegates,
      routerConfig: _routerFor(rel),
      builder: decorate,
    );
  }
}

/// Splash from `app.splash` (background colour, image) or the app name.
class SplashView extends ConsumerWidget {
  const SplashView({super.key, this.release});
  final Release? release;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final splash = asMap(release?.app['splash']);
    // App settings > App > Tagline: one line under the app name (in the customer's language)
    final tagline = release == null ? '' : resolveL10n(release!.app['tagline'], ref.watch(languageProvider), release!.defaultLanguage).trim();
    final bg = parseHexColor(str(splash['background'])) ?? const Color(0xFF2F6BFF);
    // the splash image, else the logo (App settings > App > Logo), else the app name over a spinner
    final splashUrl = str(asMap(splash['image'])['url']);
    final logoUrl = str(asMap(release?.app['logo'])['url']);
    final url = splashUrl.startsWith('http') ? splashUrl : (logoUrl.startsWith('http') ? logoUrl : '');
    final fg = onColor(bg);
    final taglineText = tagline.isEmpty
        ? null
        : Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Text(tagline, key: const ValueKey('splash.tagline'), textAlign: TextAlign.center, style: TextStyle(color: fg.withValues(alpha: 0.8), fontSize: 15)),
          );
    return Scaffold(
      backgroundColor: bg,
      body: Center(
        child: url.isNotEmpty
            ? Column(mainAxisSize: MainAxisSize.min, spacing: 16, children: [
                Image.network(url, width: 160, errorBuilder: (_, _, _) => const SizedBox.shrink()),
                ?taglineText,
              ])
            : Column(mainAxisSize: MainAxisSize.min, spacing: 24, children: [
                if (release != null) Text(release!.appName, textAlign: TextAlign.center, style: TextStyle(color: fg, fontSize: 26, fontWeight: FontWeight.w700)),
                ?taglineText,
                SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2.5, color: fg)),
              ]),
      ),
    );
  }
}

/// Maintenance and forced-update screens.
class GateView extends ConsumerWidget {
  const GateView({super.key, required this.gate});
  final ReleaseGate gate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final maintenance = gate.kind == GateKind.maintenance;
    final view = Scaffold(
      body: SafeArea(
        child: maintenance
            ? StatusView(
                icon: AppIcons.construction,
                title: tr(context, kEngineStrings, 'maintenanceTitle'),
                body: gate.message.isNotEmpty ? gate.message : tr(context, kEngineStrings, 'maintenanceBody'),
                onRetry: () => ref.read(releaseProvider.notifier).refreshNow(),
              )
            : StatusView(
                icon: AppIcons.systemUpdate,
                title: tr(context, kEngineStrings, 'updateTitle'),
                body: tr(context, kEngineStrings, 'updateBody'),
                actionLabel: tr(context, kEngineStrings, 'updateAction'),
                onRetry: gate.storeUrl.isEmpty ? null : () => _openStore(ref, gate.storeUrl),
              ),
      ),
    );
    return maintenance ? MaintenancePoller(child: view) : view;
  }
}

/// While the maintenance screen shows, the release is revalidated every [interval] and on resume; a new release is
/// applied at once by the release store (no manual retry needed).
class MaintenancePoller extends ConsumerStatefulWidget {
  const MaintenancePoller({super.key, required this.child, this.interval = const Duration(seconds: 30)});
  final Widget child;
  final Duration interval;

  @override
  ConsumerState<MaintenancePoller> createState() => _MaintenancePollerState();
}

class _MaintenancePollerState extends ConsumerState<MaintenancePoller> {
  Timer? _timer;
  late final AppLifecycleListener _lifecycle;

  void _check() => unawaited(ref.read(releaseProvider.notifier).revalidate());

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(widget.interval, (_) => _check());
    _lifecycle = AppLifecycleListener(onResume: _check);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Store link of the update screen: only https and the official store schemes (`itms-apps:`, `market:`) are opened.
Uri? safeStoreUri(String url) {
  final uri = Uri.tryParse(url.trim());
  if (uri == null) return null;
  final scheme = uri.scheme.toLowerCase();
  if (scheme == 'https') return uri.host.isEmpty ? null : uri;
  if (scheme == 'itms-apps' || scheme == 'market') return uri;
  return null;
}

void _openStore(WidgetRef ref, String url) {
  final uri = safeStoreUri(url);
  if (uri == null) {
    reportEngineIssue('engine_blocked_url', url);
    return;
  }
  unawaited(ref.read(urlOpenerProvider)(uri, external: true));
}

/// Preview ribbon (+ exit) and the non-blocking "update the app" banner.
class EngineOverlays extends ConsumerWidget {
  const EngineOverlays({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final preview = ref.watch(previewSessionProvider);
    final gate = ref.watch(releaseGateProvider);
    final t = Theme.of(context).extension<TokenExtension>()?.set;
    // Settings > App versions > Latest version: a gentle "new version" bar (dismissible, once per version) for an app that is
    // older than it; the required-update screen and the engine banner come first
    final newVersionId = 'update:${gate.latestVersion}';
    final newVersion = gate.updateAvailable && !gate.engineOutdated && !ref.watch(engineStateProvider.select((s) => s.dismissed.contains(newVersionId)));
    if (preview == null && !gate.engineOutdated && !newVersion) return child;
    final top = MediaQuery.paddingOf(context).top;
    return Stack(
      children: [
        child,
        if (preview != null)
          PositionedDirectional(
            top: top + 6,
            end: 8,
            child: Material(
              color: const Color(0xE6F59E0B),
              borderRadius: BorderRadius.circular(999),
              child: Padding(
                padding: const EdgeInsetsDirectional.only(start: 12, end: 4),
                child: Row(mainAxisSize: MainAxisSize.min, spacing: 4, children: [
                  const AppIcon(AppIcons.visibility, size: 16, color: Colors.black),
                  Text(tr(context, kEngineStrings, 'preview'), style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w700, fontSize: 12)),
                  TextButton(
                    style: TextButton.styleFrom(foregroundColor: Colors.black, minimumSize: const Size(44, 32), padding: const EdgeInsets.symmetric(horizontal: 8)),
                    onPressed: () => ref.read(previewSessionProvider.notifier).state = null,
                    child: Text(tr(context, kEngineStrings, 'exitPreview')),
                  ),
                ]),
              ),
            ),
          ),
        if ((gate.engineOutdated || newVersion) && preview == null)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Material(
              color: t?.textColor ?? Colors.black87,
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  child: Row(children: [
                    Expanded(child: Text(tr(context, kEngineStrings, 'updateBanner'), style: TextStyle(color: t?.background ?? Colors.white))),
                    if (gate.storeUrl.isNotEmpty)
                      TextButton(key: const ValueKey('update.open'), onPressed: () => _openStore(ref, gate.storeUrl), child: Text(tr(context, kEngineStrings, 'update'))),
                    if (newVersion)
                      // (no tooltip: this bar sits above the app's Navigator, so there is no Overlay for it)
                      Semantics(
                        button: true,
                        label: tr(context, kEngineStrings, 'close'),
                        onTap: () => ref.read(engineStateProvider.notifier).dismiss(newVersionId),
                        excludeSemantics: true,
                        child: IconButton(
                          key: const ValueKey('update.dismiss'),
                          color: t?.background ?? Colors.white,
                          icon: const AppIcon(AppIcons.close, size: 18),
                          onPressed: () => ref.read(engineStateProvider.notifier).dismiss(newVersionId),
                        ),
                      ),
                  ]),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Global build-error fallback: a block whose subtree fails while building renders nothing (and is logged once).
Widget engineErrorWidget(FlutterErrorDetails details) {
  if (kDebugMode) debugPrint('[appcanvas] build error: ${details.exceptionAsString()}');
  return const SizedBox.shrink();
}
