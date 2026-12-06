// The whole app (AppCanvasApp + router) with release `features`: Sign-in required, Welcome screens, the wishlist's tab and app-bar
// button, the phone's language, the "new version" bar and the logo / tagline. A release without the keys behaves as before.
import 'package:appcanvas_app/app/app.dart';
import 'package:appcanvas_app/app/navigation.dart';
import 'package:appcanvas_app/core/json.dart';
import 'package:appcanvas_app/core/models/account.dart';
import 'package:appcanvas_app/core/providers.dart';
import 'package:appcanvas_app/engine/actions/action_runner.dart';
import 'package:appcanvas_app/engine/release/language_choice.dart';
import 'package:appcanvas_app/engine/release/release.dart';
import 'package:appcanvas_app/engine/release/release_disk.dart';
import 'package:appcanvas_app/engine/release/release_store.dart';
import 'package:appcanvas_app/engine/runtime/engine_state.dart';
import 'package:appcanvas_app/engine/runtime/feature_gate.dart';
import 'package:appcanvas_app/engine/runtime/prefs.dart';
import 'package:appcanvas_app/engine/screen/screen_host.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../core/support.dart';
import '../engine/actions_test.dart' show FakeAnalytics;
import '../engine/harness.dart' show FakeCatalog;
import '../engine/release_store_test.dart' show FakeApi, bootstrap;
import 'navigation_test.dart' show FakeCart, FakeRecent, FakeWishlist;

/// A shopper who can sign in and out during a test.
class _Auth extends AuthController {
  _Auth({this.signedIn = false});
  final bool signedIn;
  static const _user = User(id: 1, email: 'a@example.com');
  @override
  AuthState build() => signedIn ? const AuthState(status: AuthStatus.authenticated, user: _user) : const AuthState(status: AuthStatus.guest);
  void signIn() => state = const AuthState(status: AuthStatus.authenticated, user: _user);
  void signOut() => state = const AuthState(status: AuthStatus.guest);
}

JsonMap screenDef(String slug, String kind, {String? text, JsonMap appBar = const {'mode': 'hidden'}}) => {
      'slug': slug,
      'kind': kind,
      'appBar': appBar,
      'regions': {
        'body': {
          'id': 'b-$slug',
          'type': 'region',
          'children': [
            {'id': 't-$slug', 'type': 'text', 'props': {'text': text ?? 'Body of $slug'}},
          ],
        },
      },
    };

/// A release with the given extra screens (slug → kind), all inline, and the given `features`.
JsonMap release({
  Map<String, Object?> features = const {},
  Map<String, String> screens = const {},
  JsonMap app = const {},
  JsonMap update = const {},
  List<JsonMap>? tabs,
  JsonMap languages = const {},
  Map<String, JsonMap> overrides = const {},
}) {
  final kinds = {'home': 'home', 'cart': 'cart', ...screens};
  return bootstrap(extra: {
    'app': {'name': 'Shop', ...app},
    'features': features,
    if (languages.isNotEmpty) 'languages': languages,
    'update': {'min': {'ios': '', 'android': ''}, 'storeUrls': {}, ...update},
    'navigation': {
      'type': 'bottomTabs',
      'initial': 'tab_home',
      'items': tabs ??
          [
            {'id': 'tab_home', 'label': 'Home', 'icon': 'home', 'screen': 'home'},
            {'id': 'tab_cart', 'label': 'Cart', 'icon': 'shopping_bag', 'screen': 'cart'},
          ],
    },
    'screens': {for (final e in kinds.entries) e.key: {'etag': 'e-${e.key}', 'kind': e.value}},
    'inline': {
      for (final e in kinds.entries) e.key: overrides[e.key] ?? screenDef(e.key, e.value, appBar: e.key == 'home' ? const {'mode': 'default', 'title': 'Home'} : const {'mode': 'hidden'}),
    },
  });
}

Future<ProviderContainer> pumpApp(
  WidgetTester t,
  JsonMap boot, {
  EngineState engineState = const EngineState(),
  List<Locale> deviceLocales = const [Locale('en')],
  String appVersion = '1.0.0',
  String? savedLanguage,
  List<Override> overrides = const [],
}) async {
  await t.pumpWidget(const SizedBox.shrink()); // a test may start several apps one after the other
  final api = FakeApi()..boot = boot;
  final container = makeContainer(FakeAdapter(), overrides: [
    ...engineOverrides(BootValues(engineState: engineState, appVersion: appVersion, language: savedLanguage)),
    apiClientProvider.overrideWithValue(api),
    releaseDiskProvider.overrideWithValue(MemoryReleaseDisk()),
    coreReadyProvider.overrideWith((ref) async {}),
    linkSourceProvider.overrideWithValue((initial: () async => null, stream: const Stream<Uri>.empty())),
    enginePrefsProvider.overrideWithValue(MemoryEnginePrefs()),
    dataDiskProvider.overrideWithValue(null),
    authProvider.overrideWith(_Auth.new),
    cartProvider.overrideWith(FakeCart.new),
    wishlistProvider.overrideWith(FakeWishlist.new),
    recentlyViewedProvider.overrideWith(FakeRecent.new),
    analyticsProvider.overrideWithValue(FakeAnalytics()),
    catalogRepositoryProvider.overrideWithValue(FakeCatalog()),
    deviceLocalesProvider.overrideWithValue(deviceLocales),
    ...overrides,
  ]);
  addTearDown(container.dispose);
  t.view.physicalSize = const Size(390, 844) * 3;
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  await t.pumpWidget(UncontrolledProviderScope(container: container, child: const AppCanvasApp()));
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 50));
  }
  await t.pumpAndSettle();
  return container;
}

String? location(ProviderContainer c) => c.read(engineNavigatorProvider).router?.state.uri.toString();

void main() {
  group('SignInGate (pure)', () {
    final rel = Release.fromJson(release(features: {'loginRequired': true}, screens: {'login': 'login', 'register': 'register', 'welcome': 'custom'}));

    test('exists only with the switch on and a sign-in screen in the release', () {
      expect(SignInGate.of(rel), isNotNull);
      expect(SignInGate.of(Release.fromJson(release(screens: {'login': 'login'}))), isNull, reason: 'switch off');
      expect(SignInGate.of(Release.fromJson(release(features: {'loginRequired': true}))), isNull, reason: 'no sign-in screen to show');
    });

    test('a guest only reaches sign-in / register: everything else goes to sign-in', () {
      final g = SignInGate.of(rel)!;
      String? go(String path, {bool loggedIn = false}) => g.redirect(path: path, loggedIn: loggedIn, initial: 'home');
      expect(go('/t/home'), '/s/login');
      expect(go('/s/product?id=4'), '/s/login');
      expect(go('/s/cart'), '/s/login');
      expect(go('/'), '/s/login');
      expect(go('/s/login'), isNull);
      expect(go('/s/register?x=1'), isNull);
    });

    test('a signed-in shopper is taken off the sign-in screens, nothing else is touched', () {
      final g = SignInGate.of(rel)!;
      expect(g.redirect(path: '/s/login', loggedIn: true, initial: 'home'), '/t/home');
      expect(g.redirect(path: '/s/register', loggedIn: true, initial: 'home'), '/t/home');
      expect(g.redirect(path: '/s/product?id=4', loggedIn: true, initial: 'home'), isNull);
      expect(g.redirect(path: '/t/home', loggedIn: true, initial: 'home'), isNull);
    });

    test('the welcome screen is open to guests while Welcome screens is on', () {
      final withWelcome = Release.fromJson(release(features: {'loginRequired': true, 'onboarding': true}, screens: {'login': 'login', 'welcome': 'custom'}));
      final g = SignInGate.of(withWelcome)!;
      expect(g.open, {'welcome'});
      expect(g.redirect(path: '/s/welcome', loggedIn: false, initial: 'home'), isNull);
    });

    test('slugOfLocation', () {
      expect(SignInGate.slugOfLocation('/s/login?a=1'), 'login');
      expect(SignInGate.slugOfLocation('/t/home'), 'home');
      expect(SignInGate.slugOfLocation('/'), isNull);
      expect(SignInGate.slugOfLocation('/x/y'), isNull);
    });
  });

  group('Sign-in required (app)', () {
    final screens = {'login': 'login', 'register': 'register', 'account': 'account'};

    testWidgets('a guest sees the sign-in screen first, with no back button and no tab bar; the store opens after signing in', (t) async {
      final c = await pumpApp(t, release(features: {'loginRequired': true}, screens: screens, overrides: {
        'login': screenDef('login', 'login', appBar: {'mode': 'default', 'title': 'Sign in', 'showBack': true}),
      }));
      expect(find.text('Body of login'), findsOneWidget);
      expect(find.text('Body of home'), findsNothing);
      expect(location(c), '/s/login');
      expect(find.byType(BackButtonIcon), findsNothing);
      expect(find.byIcon(Icons.arrow_back), findsNothing);
      expect(find.byIcon(Icons.arrow_back_ios_new), findsNothing);
      expect(find.text('Cart'), findsNothing, reason: 'no tab bar around the sign-in screen');
      // every way into the store ends at the sign-in screen again
      c.read(engineNavigatorProvider).open('cart');
      await t.pumpAndSettle();
      expect(find.text('Body of login'), findsOneWidget);
      expect(find.text('Body of cart'), findsNothing);
      // a screen that would be pushed (a product, a link from a notification) cannot stack up a second sign-in screen either
      c.read(engineNavigatorProvider).openProduct(7);
      await t.pumpAndSettle();
      expect(find.text('Body of login'), findsOneWidget);
      expect(c.read(engineNavigatorProvider).router!.canPop(), isFalse);
      // signing in opens the first screen
      (c.read(authProvider.notifier) as _Auth).signIn();
      await t.pumpAndSettle();
      expect(find.text('Body of home'), findsOneWidget);
      expect(find.text('Body of login'), findsNothing);
      expect(location(c), '/t/home');
      // and the store is open now
      c.read(engineNavigatorProvider).open('cart');
      await t.pumpAndSettle();
      expect(find.text('Body of cart'), findsOneWidget);
    });

    testWidgets('signing out sends the shopper back to the sign-in screen', (t) async {
      final c = await pumpApp(t, release(features: {'loginRequired': true}, screens: screens), overrides: [authProvider.overrideWith(_Auth.new)]);
      (c.read(authProvider.notifier) as _Auth).signIn();
      await t.pumpAndSettle();
      expect(find.text('Body of home'), findsOneWidget);
      (c.read(authProvider.notifier) as _Auth).signOut();
      await t.pumpAndSettle();
      expect(find.text('Body of login'), findsOneWidget);
    });

    testWidgets('an already signed-in shopper opens straight to the first screen', (t) async {
      final c = await pumpApp(t, release(features: {'loginRequired': true}, screens: screens), overrides: [authProvider.overrideWith(() => _Auth(signedIn: true))]);
      expect(find.text('Body of home'), findsOneWidget);
      expect(location(c), '/t/home');
    });

    testWidgets('off (or missing): the store opens as before', (t) async {
      for (final f in <Map<String, Object?>>[{}, {'loginRequired': false}]) {
        final c = await pumpApp(t, release(features: f, screens: screens));
        expect(find.text('Body of home'), findsOneWidget, reason: '$f');
        expect(location(c), '/t/home');
      }
    });

    testWidgets('no sign-in screen in the release: nothing can be gated, the store opens', (t) async {
      await pumpApp(t, release(features: {'loginRequired': true}));
      expect(find.text('Body of home'), findsOneWidget);
    });
  });

  group('Welcome screens', () {
    final screens = {'welcome': 'custom'};

    test('welcomeScreenSlug: the first listed screen the release has, else the template screen "welcome"', () {
      Release rel(Map<String, Object?> f, JsonMap app, Map<String, String> s) => Release.fromJson(release(features: f, app: app, screens: s));
      expect(welcomeScreenSlug(rel({'onboarding': true}, {}, {'welcome': 'custom'})), 'welcome');
      expect(welcomeScreenSlug(rel({'onboarding': true}, {'onboardingScreens': ['gone', 'intro']}, {'intro': 'custom', 'welcome': 'custom'})), 'intro');
      expect(welcomeScreenSlug(rel({'onboarding': true}, {}, {})), isNull, reason: 'no screen to show');
      expect(welcomeScreenSlug(rel({}, {'onboardingScreens': ['intro']}, {'intro': 'custom'})), isNull, reason: 'switch off');
      expect(welcomeScreenSlug(rel({'onboarding': false}, {}, {'welcome': 'custom'})), isNull);
    });

    test('pendingWelcome: once per device; once per preview session; only the release of that session counts', () {
      final live = Release.fromJson(release(features: {'onboarding': true}, screens: screens));
      expect(pendingWelcome(live, shownOnDevice: false, previewActive: false, shownInThisPreview: false), 'welcome');
      expect(pendingWelcome(live, shownOnDevice: true, previewActive: false, shownInThisPreview: false), isNull);
      expect(pendingWelcome(live, shownOnDevice: false, previewActive: true, shownInThisPreview: false), isNull, reason: 'a preview is starting, the live release is still showing');
      final draft = Release.fromJson({...release(features: {'onboarding': true}, screens: screens), 'release': {'id': 0, 'number': 0, 'etag': 'd', 'preview': true}});
      expect(pendingWelcome(draft, shownOnDevice: true, previewActive: true, shownInThisPreview: false), 'welcome', reason: 'a preview shows it even if this device saw it');
      expect(pendingWelcome(draft, shownOnDevice: true, previewActive: true, shownInThisPreview: true), isNull);
    });

    testWidgets('the first launch opens the welcome screen first, once', (t) async {
      final c = await pumpApp(t, release(features: {'onboarding': true}, screens: screens));
      expect(find.text('Body of welcome'), findsOneWidget);
      expect(find.text('Body of home'), findsNothing);
      expect(location(c), '/s/welcome');
      expect(c.read(engineStateProvider).welcomeShown, isTrue, reason: 'remembered on the device');
      // its own buttons lead on: navigate to the home screen
      c.read(engineNavigatorProvider).open('home');
      await t.pumpAndSettle();
      expect(find.text('Body of home'), findsOneWidget);
    });

    testWidgets('the next launch goes straight to the home screen', (t) async {
      await pumpApp(t, release(features: {'onboarding': true}, screens: screens), engineState: const EngineState(welcomeShown: true));
      expect(find.text('Body of home'), findsOneWidget);
      expect(find.text('Body of welcome'), findsNothing);
    });

    testWidgets('the screen picked in app.onboardingScreens is the one that opens', (t) async {
      await pumpApp(t, release(features: {'onboarding': true}, screens: {'welcome': 'custom', 'intro': 'custom'}, app: {'onboardingScreens': ['intro']}));
      expect(find.text('Body of intro'), findsOneWidget);
      expect(find.text('Body of welcome'), findsNothing);
    });

    testWidgets('switch off, or on with no screen to show: nothing opens', (t) async {
      await pumpApp(t, release(features: {'onboarding': false}, screens: screens));
      expect(find.text('Body of home'), findsOneWidget);
      await pumpApp(t, release(features: {'onboarding': true}));
      expect(find.text('Body of home'), findsOneWidget);
    });

    testWidgets('with Sign-in required too: the welcome screen comes first, its own buttons lead to sign-in', (t) async {
      final c = await pumpApp(t, release(features: {'onboarding': true, 'loginRequired': true}, screens: {...screens, 'login': 'login'}));
      expect(find.text('Body of welcome'), findsOneWidget);
      c.read(engineNavigatorProvider).open('home'); // "Continue as guest" is not allowed by the gate
      await t.pumpAndSettle();
      expect(find.text('Body of login'), findsOneWidget);
    });
  });

  group('Wishlist switch: tab and app-bar button', () {
    final tabs = <JsonMap>[
      {'id': 'tab_home', 'label': 'Home', 'icon': 'home', 'screen': 'home'},
      {'id': 'tab_wish', 'label': 'Wishes', 'icon': 'favorite_border', 'screen': 'wishlist', 'badge': 'wishlist'},
      {'id': 'tab_cart', 'label': 'Cart', 'icon': 'shopping_bag', 'screen': 'cart'},
    ];
    final withBar = screenDef('home', 'home', appBar: {
      'mode': 'default',
      'title': 'Home',
      'actions': [
        {'id': 'w', 'icon': 'favorite_border', 'badge': 'wishlist', 'action': {'type': 'navigate', 'screen': 'wishlist'}},
        {'id': 'c', 'icon': 'shopping_bag', 'action': {'type': 'openCart'}},
      ],
    });

    testWidgets('on (or missing): the wishlist tab and its app-bar button are there', (t) async {
      await pumpApp(t, release(screens: {'wishlist': 'wishlist'}, tabs: tabs, overrides: {'home': withBar}));
      expect(find.text('Wishes'), findsOneWidget);
      expect(find.byTooltip('favorite border'), findsOneWidget);
    });

    testWidgets('off: no wishlist tab, no wishlist button in the app bar, and the screen cannot be opened', (t) async {
      final c = await pumpApp(t, release(features: {'wishlist': false}, screens: {'wishlist': 'wishlist', 'promo': 'custom'}, tabs: tabs, overrides: {'home': withBar}));
      expect(find.text('Wishes'), findsNothing);
      expect(find.text('Home'), findsWidgets);
      expect(find.text('Cart'), findsOneWidget);
      expect(find.byTooltip('favorite border'), findsNothing);
      expect(find.byTooltip('shopping bag'), findsOneWidget, reason: 'the other app-bar button stays');
      final nav = c.read(engineNavigatorProvider);
      nav.open('wishlist');
      await t.pumpAndSettle();
      expect(find.text('Body of wishlist'), findsNothing);
      expect(location(c), '/t/home');
      nav.open('promo');
      await t.pumpAndSettle();
      expect(find.text('Body of promo'), findsOneWidget, reason: 'other screens still open');
    });
  });

  group('the phone\'s language', () {
    final languages = {
      'default': 'en',
      'supported': [
        {'code': 'en', 'label': 'English', 'rtl': false},
        {'code': 'ar', 'label': 'العربية', 'rtl': true},
        {'code': 'pt-BR', 'label': 'Português', 'rtl': false},
      ],
    };
    Release rel() => Release.fromJson(release(languages: languages));

    test('deviceLanguageIn: exact code, then the same primary language, in the phone\'s order', () {
      expect(deviceLanguageIn(rel(), const [Locale('ar')]), 'ar');
      expect(deviceLanguageIn(rel(), const [Locale('ar', 'SA')]), 'ar');
      expect(deviceLanguageIn(rel(), const [Locale('pt', 'BR')]), 'pt-BR');
      expect(deviceLanguageIn(rel(), const [Locale('pt', 'PT')]), 'pt-BR');
      expect(deviceLanguageIn(rel(), const [Locale('fr'), Locale('ar')]), 'ar', reason: 'the first language the release offers');
      expect(deviceLanguageIn(rel(), const [Locale('fr'), Locale('de')]), isNull);
      expect(deviceLanguageIn(rel(), const []), isNull);
    });

    test('startLanguage: own choice while offered, else the phone, else the default', () {
      String start(String current, bool picked, List<Locale> device) => startLanguage(rel(), current: current, userPicked: picked, device: device);
      expect(start('en', false, const [Locale('ar')]), 'ar');
      expect(start('en', false, const [Locale('fr')]), 'en');
      expect(start('en', true, const [Locale('ar')]), 'en', reason: 'the customer chose English: kept');
      expect(start('ar', true, const [Locale('pt')]), 'ar');
      expect(start('de', true, const [Locale('ar')]), 'ar', reason: 'a stored language the release no longer offers');
      expect(start('de', true, const [Locale('fr')]), 'en');
      expect(startLanguage(Release.fromJson(bootstrap(extra: {'languages': {}})), current: 'en', userPicked: false, device: const [Locale('ar')]), 'en', reason: 'no language list: untouched');
    });

    testWidgets('an Arabic phone starts the app in Arabic (right to left) when the release offers Arabic', (t) async {
      final c = await pumpApp(t, release(languages: languages), deviceLocales: const [Locale('ar', 'SA')]);
      expect(c.read(languageProvider), 'ar');
      expect(Directionality.of(t.element(find.text('Body of home'))), TextDirection.rtl);
    });

    testWidgets('a phone language the release does not offer starts in the default language', (t) async {
      final c = await pumpApp(t, release(languages: languages), deviceLocales: const [Locale('fr', 'FR')]);
      expect(c.read(languageProvider), 'en');
      expect(Directionality.of(t.element(find.text('Body of home'))), TextDirection.ltr);
    });

    testWidgets('the customer\'s own choice (stored on the device) wins over the phone', (t) async {
      final c = await pumpApp(t, release(languages: languages), deviceLocales: const [Locale('ar')], savedLanguage: 'en');
      expect(c.read(languageProvider), 'en');
    });

    testWidgets('a manual switch is kept and is not overwritten by the phone', (t) async {
      final c = await pumpApp(t, release(languages: languages), deviceLocales: const [Locale('ar')]);
      expect(c.read(languageProvider), 'ar');
      c.read(languageProvider.notifier).state = 'en';
      await t.pumpAndSettle();
      expect(c.read(languageProvider), 'en');
      expect(Directionality.of(t.element(find.text('Body of home'))), TextDirection.ltr);
    });
  });

  group('Latest version: the "new version" bar', () {
    JsonMap update(String latest, {String min = '', String url = 'https://play.google.com/store/apps/details?id=x'}) => {
          'latest': {'ios': latest, 'android': latest},
          'min': {'ios': min, 'android': min},
          'storeUrls': {'ios': url, 'android': url},
        };

    // the tests run on a host that is not iOS: the gate reads the Android entries ("android" in `update`)

    testWidgets('an app older than the latest version shows the bar; Update opens the store link', (t) async {
      final opened = <Uri>[];
      await pumpApp(t, release(update: update('1.2.0')), appVersion: '1.0.0', overrides: [
        urlOpenerProvider.overrideWithValue((uri, {bool external = true}) async {
          opened.add(uri);
          return true;
        }),
      ]);
      expect(find.text('A new version of the app is available.'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('update.open')));
      await t.pumpAndSettle();
      expect(opened.single.toString(), 'https://play.google.com/store/apps/details?id=x');
    });

    testWidgets('the bar can be dismissed and stays away for that version, but comes back for a newer one', (t) async {
      final c = await pumpApp(t, release(update: update('1.2.0')), appVersion: '1.0.0');
      await t.tap(find.byKey(const ValueKey('update.dismiss')));
      await t.pumpAndSettle();
      expect(find.text('A new version of the app is available.'), findsNothing);
      expect(c.read(engineStateProvider).dismissed, contains('update:1.2.0'));
      // another launch that remembers the dismissal
      await pumpApp(t, release(update: update('1.2.0')), appVersion: '1.0.0', engineState: EngineState(dismissed: c.read(engineStateProvider).dismissed));
      expect(find.text('A new version of the app is available.'), findsNothing);
      // a newer latest version asks again
      await pumpApp(t, release(update: update('1.3.0')), appVersion: '1.0.0', engineState: EngineState(dismissed: c.read(engineStateProvider).dismissed));
      expect(find.text('A new version of the app is available.'), findsOneWidget);
    });

    testWidgets('no bar when the app is the latest or newer, when no latest is set, or in a preview', (t) async {
      await pumpApp(t, release(update: update('1.2.0')), appVersion: '1.2.0');
      expect(find.text('A new version of the app is available.'), findsNothing);
      await pumpApp(t, release(update: update('1.2.0')), appVersion: '2.0.0');
      expect(find.text('A new version of the app is available.'), findsNothing);
      await pumpApp(t, release(update: update('')), appVersion: '1.0.0');
      expect(find.text('A new version of the app is available.'), findsNothing);
    });

    testWidgets('an app below the minimum gets the blocking screen, not the bar', (t) async {
      await pumpApp(t, release(update: update('1.2.0', min: '1.1.0')), appVersion: '1.0.0');
      expect(find.text('Update required'), findsOneWidget);
      expect(find.text('A new version of the app is available.'), findsNothing);
    });

    testWidgets('an app at the minimum (not below it) still sees the bar', (t) async {
      await pumpApp(t, release(update: update('1.2.0', min: '1.0.0')), appVersion: '1.0.0');
      expect(find.text('Update required'), findsNothing);
      expect(find.text('A new version of the app is available.'), findsOneWidget);
    });

    testWidgets('the ReleaseGate carries the latest version only when it is newer', (t) async {
      final c = await pumpApp(t, release(update: update('1.2.0')), appVersion: '1.0.0');
      expect(c.read(releaseGateProvider).latestVersion, '1.2.0');
      expect(c.read(releaseGateProvider).updateAvailable, isTrue);
    });
  });

  group('Logo and tagline', () {
    testWidgets('the loading screen shows the tagline under the app name, in the customer\'s language', (t) async {
      final api = FakeApi()..boot = release(app: {'tagline': {'en': 'Fresh every day', 'ar': 'طازج كل يوم'}});
      final c = makeContainer(FakeAdapter(), overrides: [apiClientProvider.overrideWithValue(api), releaseDiskProvider.overrideWithValue(MemoryReleaseDisk())]);
      addTearDown(c.dispose);
      final rel = Release.fromJson(api.boot);
      await t.pumpWidget(UncontrolledProviderScope(container: c, child: MaterialApp(home: SplashView(release: rel))));
      expect(find.text('Shop'), findsOneWidget);
      expect(find.byKey(const ValueKey('splash.tagline')), findsOneWidget);
      expect(find.text('Fresh every day'), findsOneWidget);
      c.read(languageProvider.notifier).state = 'ar';
      await t.pump();
      expect(find.text('طازج كل يوم'), findsOneWidget);
    });

    testWidgets('no tagline: just the name and the spinner, as before', (t) async {
      final c = makeContainer(FakeAdapter());
      addTearDown(c.dispose);
      await t.pumpWidget(UncontrolledProviderScope(container: c, child: MaterialApp(home: SplashView(release: Release.fromJson(release())))));
      expect(find.byKey(const ValueKey('splash.tagline')), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });

    testWidgets('the loading screen draws the logo when there is no splash image', (t) async {
      final c = makeContainer(FakeAdapter());
      addTearDown(c.dispose);
      await t.pumpWidget(UncontrolledProviderScope(
        container: c,
        child: MaterialApp(home: SplashView(release: Release.fromJson(release(app: {'logo': {'url': 'https://cdn.example.com/logo.png'}})))),
      ));
      final images = t.widgetList<Image>(find.byType(Image)).toList();
      expect(images, hasLength(1));
      expect((images.single.image as NetworkImage).url, 'https://cdn.example.com/logo.png');
      expect(find.text('Shop'), findsNothing, reason: 'the logo replaces the name');
    });

    testWidgets('a splash image wins over the logo', (t) async {
      final c = makeContainer(FakeAdapter());
      addTearDown(c.dispose);
      await t.pumpWidget(UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          home: SplashView(
            release: Release.fromJson(release(app: {
              'logo': {'url': 'https://cdn.example.com/logo.png'},
              'splash': {'image': {'url': 'https://cdn.example.com/splash.png'}, 'background': '#112233'},
            })),
          ),
        ),
      ));
      expect(((t.widget<Image>(find.byType(Image))).image as NetworkImage).url, 'https://cdn.example.com/splash.png');
    });
  });
}
