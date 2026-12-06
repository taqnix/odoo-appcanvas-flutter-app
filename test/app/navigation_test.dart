import 'package:appcanvas_app/app/navigation.dart';
import 'package:appcanvas_app/core/deep_link.dart';
import 'package:appcanvas_app/core/models/cart.dart';
import 'package:appcanvas_app/core/providers.dart';
import 'package:appcanvas_app/engine/contracts.dart';
import 'package:appcanvas_app/engine/release/release_disk.dart';
import 'package:appcanvas_app/engine/release/release_store.dart';
import 'package:appcanvas_app/engine/screen/screen_host.dart';
import 'package:appcanvas_app/engine/theme/theme_data.dart';
import 'package:appcanvas_app/engine/theme/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../engine/actions_test.dart' show FakeAnalytics, FakeAuth;
import '../engine/harness.dart' show FakeCatalog;
import '../engine/release_store_test.dart' show FakeApi, bootstrap;

class FakeCart extends CartController {
  @override
  AsyncValue<Cart> build() => const AsyncData(Cart(count: 2));
}

class FakeWishlist extends WishlistController {
  @override
  WishlistState build() => const WishlistState(loaded: true);
}

class FakeRecent extends RecentlyViewedController {
  @override
  List<int> build() => const [];
}

Map<String, dynamic> screen(String slug, String kind, {Map<String, dynamic> appBar = const {}}) => {
      'slug': slug,
      'kind': kind,
      'appBar': {'mode': 'default', 'title': slug.toUpperCase(), ...appBar},
      'regions': {
        'body': {'id': 'b-$slug', 'type': 'region', 'children': [{'id': 't-$slug', 'type': 'text', 'props': {'text': 'Body of $slug {{params.id}}{{params.q}}'}}]},
      },
    };

Future<(ProviderContainer, GoRouter, EngineNavigator)> boot(WidgetTester t, {String iconSet = 'material'}) async {
  final api = FakeApi()
    ..boot = bootstrap(extra: {
      'navigation': {
        'type': 'bottomTabs',
        'initial': 'tab_home',
        'items': [
          {'id': 'tab_home', 'label': {'en': 'Home'}, 'icon': 'home', 'screen': 'home'},
          {'id': 'tab_cart', 'label': 'Cart', 'icon': 'shopping_bag', 'screen': 'cart', 'badge': 'cart'},
        ],
      },
      'screens': {
        for (final s in ['home', 'cart', 'product', 'search', 'order-success', 'promo', 'promo-nb', 'deals', 'hero']) s: {'etag': 'e-$s', 'kind': const {'promo', 'promo-nb', 'deals', 'hero'}.contains(s) ? 'custom' : s},
      },
      'inline': {
        'home': screen('home', 'home'),
        'cart': screen('cart', 'cart'),
        'search': screen('search', 'search'),
        'promo': screen('promo', 'custom', appBar: {'showBack': true}),
        'promo-nb': screen('promo-nb', 'custom', appBar: {'showBack': false}),
        'deals': screen('deals', 'custom', appBar: {'searchField': true}),
        'hero': {
          'slug': 'hero',
          'kind': 'custom',
          'appBar': {'mode': 'transparent', 'title': 'HERO TITLE', 'actions': [{'id': 'c', 'icon': 'shopping_bag', 'action': {'type': 'openCart'}}]},
          'regions': {
            'body': {'id': 'b-hero', 'type': 'region', 'children': [
              {'id': 'tall', 'type': 'column', 'style': {'height': 3000, 'background': '#CCCCCC'}, 'children': []},
            ]},
          },
        },
        'order-success': screen('order-success', 'order-success'),
        'product': screen('product', 'product', appBar: {'title': '{{product.name}}'}),
      },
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
    child: MaterialApp.router(theme: buildThemeData(AppTokens({'iconSet': iconSet}, dark: false)), routerConfig: router),
  ));
  await t.pumpAndSettle();
  return (c, router, nav);
}

void main() {
  testWidgets('initial tab, tab bar labels and live badge', (t) async {
    await boot(t);
    expect(find.text('Body of home '), findsOneWidget);
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
  });

  testWidgets('tab screens switch branches; other screens push with params; back pops', (t) async {
    final (_, router, nav) = await boot(t);
    nav.open('cart');
    await t.pumpAndSettle();
    expect(find.text('Body of cart '), findsOneWidget);
    nav.openSearch('shoes');
    await t.pumpAndSettle();
    expect(router.state.uri.toString(), '/s/search?q=shoes');
    expect(find.text('Body of search shoes'), findsOneWidget);
    nav.open('promo');
    await t.pumpAndSettle();
    expect(find.byType(BackButtonIcon).evaluate().isNotEmpty || find.byIcon(Icons.arrow_back).evaluate().isNotEmpty, isTrue);
    nav.back();
    await t.pumpAndSettle();
    expect(find.text('Body of search shoes'), findsOneWidget);
    nav.open('home');
    await t.pumpAndSettle();
    expect(find.text('Body of home '), findsOneWidget);
  });

  testWidgets('app-bar search field stays inside the screen and opens the search screen', (t) async {
    final (_, router, nav) = await boot(t);
    nav.open('deals');
    await t.pumpAndSettle();
    final field = find.byKey(const ValueKey('appBar.search'));
    expect(field, findsOneWidget);
    final width = t.view.physicalSize.width / t.view.devicePixelRatio;
    final r = t.getRect(field);
    expect(r.right, lessThanOrEqualTo(width - 8));
    expect(r.left, greaterThanOrEqualTo(0));
    expect(t.takeException(), isNull);
    await t.tap(field);
    await t.pumpAndSettle();
    expect(router.state.uri.path, '/s/search');
  });

  testWidgets('transparent app bar: scrimmed icons over the hero, solid surface + title once scrolled', (t) async {
    final (_, _, nav) = await boot(t);
    nav.open('hero');
    await t.pumpAndSettle();
    AppBar bar() => t.widget<AppBar>(find.byType(AppBar));
    expect(bar().backgroundColor!.a, 0);
    expect(find.text('HERO TITLE'), findsNothing);
    // icons sit on a circular scrim
    final scrims = find.ancestor(of: find.byIcon(Icons.shopping_bag), matching: find.byWidgetPredicate((w) => w is DecoratedBox && w.decoration is BoxDecoration && (w.decoration as BoxDecoration).shape == BoxShape.circle));
    expect(scrims, findsWidgets);
    await t.drag(find.byType(CustomScrollView), const Offset(0, -1200));
    await t.pumpAndSettle();
    expect(bar().backgroundColor!.a, closeTo(1, 0.001));
    expect(find.text('HERO TITLE'), findsOneWidget);
    // scrolled back to the top: transparent again
    await t.drag(find.byType(CustomScrollView), const Offset(0, 1500));
    await t.pumpAndSettle();
    expect(bar().backgroundColor!.a, 0);
  });

  testWidgets('a pushed screen whose app bar sets showBack:false has no back button', (t) async {
    final (_, _, nav) = await boot(t);
    nav.open('promo-nb');
    await t.pumpAndSettle();
    expect(find.text('Body of promo-nb '), findsOneWidget);
    expect(find.byType(BackButtonIcon), findsNothing);
    expect(find.byIcon(Icons.arrow_back), findsNothing);
    expect(find.byIcon(Icons.arrow_back_ios_new), findsNothing);
    expect(find.byTooltip('Back'), findsNothing);
  });

  testWidgets('deep links: screen, search, cart, cold-start order-complete', (t) async {
    final (_, router, nav) = await boot(t);
    nav.routeLink(DeepLink.parse('appcanvas://screen?slug=promo&id=5')!);
    await t.pumpAndSettle();
    expect(router.state.uri.toString(), '/s/promo?id=5');
    nav.routeLink(DeepLink.parse('appcanvas://order-complete?order=77&status=processing')!);
    await t.pumpAndSettle();
    expect(router.state.uri.toString(), '/s/promo?id=5');
    // M2: a cold-start order-complete link never claims success — it opens the order (server status)
    nav.routeLink(DeepLink.parse('appcanvas://order-complete?order=77&status=completed')!, coldStart: true);
    await t.pumpAndSettle();
    expect(router.state.uri.toString(), '/s/order?id=77');
    nav.routeLink(DeepLink.parse('appcanvas://cart')!);
    await t.pumpAndSettle();
    expect(find.text('Body of cart '), findsOneWidget);
  });

  testWidgets('preview links ask first (Cancel is the default) and start a session only when confirmed', (t) async {
    final (c, _, nav) = await boot(t);
    nav.routeLink(DeepLink.parse('appcanvas://preview?site=https://s.test&token=abc')!);
    await t.pumpAndSettle();
    expect(find.text('Preview unpublished design from s.test? Only continue if you opened this link from your own store designer.'), findsOneWidget);
    expect(c.read(previewSessionProvider), isNull, reason: 'nothing before the user confirms');
    final cancel = t.widget<FilledButton>(find.byKey(const ValueKey('preview-cancel')));
    expect(cancel.autofocus, isTrue);
    await t.tap(find.byKey(const ValueKey('preview-cancel')));
    await t.pumpAndSettle();
    expect(c.read(previewSessionProvider), isNull);

    // own-origin links are confirmed too
    nav.routeLink(DeepLink.parse('appcanvas://preview?site=https://s.test&token=abc')!);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('preview-confirm')));
    await t.pumpAndSettle();
    expect(c.read(previewSessionProvider)!.token, 'abc');
    c.read(previewSessionProvider.notifier).state = null;
    await t.pumpAndSettle();
  });

  testWidgets('preview links to plain-http foreign hosts are refused without a dialog', (t) async {
    final (c, _, nav) = await boot(t);
    nav.routeLink(DeepLink.parse('appcanvas://preview?site=http://evil.example&token=abc')!);
    await t.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(c.read(previewSessionProvider), isNull);
  });

  testWidgets('modal screens open as bottom sheets', (t) async {
    final (_, _, nav) = await boot(t);
    nav.modal<Object?>('promo');
    await t.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.byIcon(Icons.close), findsOneWidget);
    expect(find.byType(ScreenHost), findsWidgets);
  });

  testWidgets('blocked URL schemes are refused by the navigator', (t) async {
    final (_, _, nav) = await boot(t);
    await nav.openUrl('javascript:alert(1)');
    await t.pump();
    expect(find.text("This link can't be opened"), findsOneWidget);
  });
}
