// Floating bottom bar (docs/QUICKCOMMERCE.md §6): `theme.components.bottomNav.radius` and `navigation.trailingAction`.
import 'package:appcanvas_app/app/navigation.dart';
import 'package:appcanvas_app/core/providers.dart';
import 'package:appcanvas_app/engine/blocks/kit.dart' show NetImage;
import 'package:appcanvas_app/engine/contracts.dart';
import 'package:appcanvas_app/engine/release/release_disk.dart';
import 'package:appcanvas_app/engine/release/release_store.dart';
import 'package:appcanvas_app/engine/theme/theme_data.dart';
import 'package:appcanvas_app/engine/theme/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../engine/actions_test.dart' show FakeAnalytics, FakeAuth;
import '../engine/harness.dart' show FakeCatalog;
import '../engine/release_store_test.dart' show FakeApi, bootstrap;
import 'navigation_test.dart' show FakeCart, FakeRecent, FakeWishlist, screen;

Future<(ProviderContainer, GoRouter)> bootBar(
  WidgetTester t, {
  Map<String, Object?> bottomNav = const {'floating': true},
  Object? trailing,
  bool rtl = false,
  bool loggedIn = false,
}) async {
  t.view.physicalSize = const Size(390 * 3, 844 * 3);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  await t.pumpWidget(const SizedBox.shrink()); // a fresh tree for every boot of a test
  final api = FakeApi()
    ..boot = bootstrap(extra: {
      'navigation': {
        'type': 'bottomTabs',
        'initial': 'tab_home',
        'items': [
          {'id': 'tab_home', 'label': 'Home', 'icon': 'home', 'screen': 'home'},
          {'id': 'tab_cart', 'label': 'Cart', 'icon': 'shopping_bag', 'screen': 'cart'},
        ],
        'trailingAction': ?trailing,
      },
      'screens': {
        for (final s in ['home', 'cart', 'promo']) s: {'etag': 'e-$s', 'kind': s == 'promo' ? 'custom' : s},
      },
      'inline': {'home': screen('home', 'home'), 'cart': screen('cart', 'cart'), 'promo': screen('promo', 'custom')},
    });
  final c = ProviderContainer(overrides: [
    apiClientProvider.overrideWithValue(api),
    releaseDiskProvider.overrideWithValue(MemoryReleaseDisk()),
    analyticsProvider.overrideWithValue(FakeAnalytics()),
    authProvider.overrideWith(FakeAuth.new),
    cartProvider.overrideWith(FakeCart.new),
    wishlistProvider.overrideWith(FakeWishlist.new),
    recentlyViewedProvider.overrideWith(FakeRecent.new),
    screenNavigatorProvider.overrideWith((ref) => ref.watch(engineNavigatorProvider)),
    catalogRepositoryProvider.overrideWithValue(FakeCatalog()),
  ]);
  addTearDown(c.dispose);
  await t.runAsync(() => c.read(releaseProvider.notifier).start());
  final rel = c.read(currentReleaseProvider)!;
  final nav = c.read(engineNavigatorProvider);
  final cfg = NavConfig.of(rel);
  final router = buildRouter(nav, cfg);
  nav
    ..router = router
    ..config = cfg;
  addTearDown(router.dispose);
  await t.pumpWidget(UncontrolledProviderScope(
    container: c,
    child: MaterialApp.router(
      theme: buildThemeData(AppTokens({'components': {'bottomNav': bottomNav}}, dark: false)),
      routerConfig: router,
      builder: (context, child) => Directionality(textDirection: rtl ? TextDirection.rtl : TextDirection.ltr, child: child!),
    ),
  ));
  await t.pumpAndSettle();
  return (c, router);
}

/// The bar itself: the only Material with a border radius under the shell (a non-floating bar has none).
Finder get _bar => find.byWidgetPredicate((w) => w is Material && w.borderRadius != null && w.elevation == 8 && w.shape == null);

double _radius(WidgetTester t) => ((t.widget<Material>(_bar).borderRadius!) as BorderRadius).topLeft.x;

Finder _round(String label) => find.bySemanticsLabel(label);

void main() {
  group('bottomNav.radius', () {
    testWidgets('default 22; 0..48; a pill is 48; out of range is clamped; junk falls back', (t) async {
      await bootBar(t);
      expect(_radius(t), 22);
      for (final e in {48: 48.0, 30: 30.0, 0: 0.0, 400: 48.0, -5: 0.0, 'pill': 48.0, 'abc': 22.0, null: 22.0}.entries) {
        await bootBar(t, bottomNav: {'floating': true, 'radius': e.key});
        expect(_radius(t), e.value, reason: '${e.key}');
      }
    });

    testWidgets('a flat bar has no rounded corners and the radius is ignored', (t) async {
      await bootBar(t, bottomNav: {'floating': false, 'radius': 40});
      expect(_bar, findsNothing);
    });
  });

  group('navigation.trailingAction', () {
    final base = {'icon': 'add', 'label': {'en': 'Quick order'}, 'action': {'type': 'navigate', 'screen': 'promo'}};

    testWidgets('a 56 px round button beside the floating bar, same row; the bar shrinks by size + 12', (t) async {
      await bootBar(t);
      final full = t.getSize(_bar).width;
      expect(full, 390 - 32);
      await bootBar(t, trailing: base);
      final btn = find.byWidgetPredicate((w) => w is Material && w.shape is CircleBorder);
      expect(btn, findsOneWidget);
      expect(t.getSize(btn), const Size(56, 56));
      expect(t.getSize(_bar).width, full - 56 - 12);
      expect(t.getRect(_bar).right + 12, closeTo(t.getRect(btn).left, 0.01));
      expect(t.getRect(btn).right, 390 - 16);
      expect(t.getRect(btn).center.dy, closeTo(t.getRect(_bar).center.dy, 0.6), reason: 'same row');
      expect(t.widget<Material>(btn).elevation, 8, reason: 'shadow like the bar');
      expect(t.widget<Material>(btn).color, AppTokens(const {}, dark: false).primary);
      expect(find.byIcon(Icons.add), findsOneWidget);
    });

    testWidgets('size is clamped to 40..72 and junk gives 56', (t) async {
      final btn = find.byWidgetPredicate((w) => w is Material && w.shape is CircleBorder);
      for (final e in {40: 40.0, 72: 72.0, 10: 40.0, 500: 72.0, 'big': 56.0, null: 56.0}.entries) {
        await bootBar(t, trailing: {...base, 'size': e.key});
        expect(t.getSize(btn).width, e.value, reason: '${e.key}');
        expect(t.getSize(_bar).width, 358 - e.value - 12);
      }
    });

    testWidgets('ignored unless the bar floats', (t) async {
      await bootBar(t, bottomNav: {'floating': false}, trailing: base);
      expect(find.byWidgetPredicate((w) => w is Material && w.shape is CircleBorder), findsNothing);
      expect(find.byIcon(Icons.add), findsNothing);
    });

    testWidgets('the action runs through the action runner', (t) async {
      final (_, router) = await bootBar(t, trailing: base);
      await t.tap(find.byIcon(Icons.add));
      await t.pumpAndSettle();
      expect(router.state.uri.toString(), '/s/promo');
    });

    testWidgets('background and color take tokens and hex; the icon defaults to the on-primary colour', (t) async {
      await bootBar(t, trailing: {...base, 'background': r'$secondary', 'color': '#112233'});
      final btn = find.byWidgetPredicate((w) => w is Material && w.shape is CircleBorder);
      expect(t.widget<Material>(btn).color, AppTokens(const {}, dark: false).secondary);
      expect(t.widget<Icon>(find.byIcon(Icons.add)).color, const Color(0xFF112233));
      await bootBar(t, trailing: {...base, 'background': '#FFCC00'});
      expect(t.widget<Material>(btn).color, const Color(0xFFFFCC00));
      expect(t.widget<Icon>(find.byIcon(Icons.add)).color, const Color(0xFF111111), reason: 'readable on yellow');
    });

    testWidgets('image beats icon beats label; a label alone is drawn as text; nothing to draw = no button', (t) async {
      final btn = find.byWidgetPredicate((w) => w is Material && w.shape is CircleBorder);
      await bootBar(t, trailing: {...base, 'image': {'url': 'https://shop.example.com/b.png'}});
      expect(find.descendant(of: btn, matching: find.byType(NetImage)), findsOneWidget);
      expect(find.byIcon(Icons.add), findsNothing);
      await bootBar(t, trailing: {'label': {'en': 'GO'}, 'action': base['action']});
      expect(find.text('GO'), findsOneWidget);
      await bootBar(t, trailing: {'background': '#000000'});
      expect(btn, findsNothing);
      await bootBar(t, trailing: {'icon': 'add', 'image': {'url': 'javascript:alert(1)'}});
      expect(find.byIcon(Icons.add), findsOneWidget, reason: 'an unsafe image url is dropped');
    });

    testWidgets('visible condition (evaluated with the live global scope)', (t) async {
      await bootBar(t, trailing: {...base, 'visible': {'var': 'user.loggedIn', 'op': 'truthy'}});
      expect(find.byIcon(Icons.add), findsNothing);
      expect(t.getSize(_bar).width, 358, reason: 'the bar takes the full width again');
      final (c, _) = await bootBar(t, trailing: {...base, 'visible': {'var': 'user.loggedIn', 'op': 'falsy'}});
      expect(find.byIcon(Icons.add), findsOneWidget);
      expect(c, isNotNull);
    });

    testWidgets('accessibility label, RTL puts the button on the start side', (t) async {
      final handle = t.ensureSemantics();
      await bootBar(t, trailing: base, rtl: true);
      expect(_round('Quick order'), findsOneWidget);
      final btn = find.byWidgetPredicate((w) => w is Material && w.shape is CircleBorder);
      expect(t.getRect(btn).left, 16);
      expect(t.getRect(_bar).left, closeTo(16 + 56 + 12, 0.01));
      handle.dispose();
    });

    testWidgets('a trailingAction that is not an object is ignored', (t) async {
      await bootBar(t, trailing: 'plus');
      expect(find.byWidgetPredicate((w) => w is Material && w.shape is CircleBorder), findsNothing);
      expect(t.takeException(), isNull);
    });
  });
}
