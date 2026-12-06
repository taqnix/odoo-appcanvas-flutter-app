// Regression tests for the rendering-engine review findings (screen level): rebuild storm, hot swap of mounted
// screens, maintenance gate, store link schemes, carousel autoplay visibility, data cache LRU + scoped refresh.
import 'package:appcanvas_app/app/app.dart' show safeStoreUri;
import 'package:appcanvas_app/app/blocks.dart';
import 'package:appcanvas_app/app/navigation.dart';
import 'package:appcanvas_app/core/json.dart';
import 'package:appcanvas_app/core/models/cart.dart';
import 'package:appcanvas_app/core/providers.dart';
import 'package:appcanvas_app/core/repositories.dart';
import 'package:appcanvas_app/engine/blocks/layout.dart';
import 'package:appcanvas_app/engine/contracts.dart';
import 'package:appcanvas_app/engine/data/data_layer.dart';
import 'package:appcanvas_app/engine/release/release_disk.dart';
import 'package:appcanvas_app/engine/release/release_store.dart';
import 'package:appcanvas_app/engine/render/node_view.dart';
import 'package:appcanvas_app/engine/screen/screen_host.dart';
import 'package:appcanvas_app/engine/theme/theme_data.dart';
import 'package:appcanvas_app/engine/theme/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../app/navigation_test.dart' show FakeRecent;
import 'actions_test.dart' show FakeAnalytics, FakeAuth;
import 'harness.dart' show FakeCatalog;
import 'release_store_test.dart' show FakeApi, bootstrap, make, settle;

class MutableCart extends CartController {
  @override
  AsyncValue<Cart> build() => const AsyncData(Cart(count: 1));
  void setCount(int n) => state = AsyncData(Cart(count: n));
}

class MutableWishlist extends WishlistController {
  @override
  WishlistState build() => const WishlistState(loaded: true);
  void setIds(Set<int> ids) => state = WishlistState(loaded: true, ids: ids);
}

JsonMap screenJson(String slug, List<JsonMap> children, {String kind = 'custom'}) => {
      'slug': slug,
      'kind': kind,
      'appBar': {'mode': 'default', 'title': slug},
      'regions': {'body': {'id': 'b-$slug', 'type': 'region', 'children': children}},
    };

Future<(ProviderContainer, GoRouter, EngineNavigator, FakeApi)> bootApp(WidgetTester t, Map<String, JsonMap> inline, {NodeRegistry? registry, FakeCatalog? catalog}) async {
  final api = FakeApi()
    ..boot = bootstrap(extra: {
      'navigation': {'type': 'stack', 'initial': 'home', 'items': []},
      'screens': {for (final s in inline.keys) s: {'etag': 'e-$s', 'kind': inline[s]!['kind']}},
      'inline': inline,
    });
  final c = ProviderContainer(overrides: [
    apiClientProvider.overrideWithValue(api),
    releaseDiskProvider.overrideWithValue(MemoryReleaseDisk()),
    dataDiskProvider.overrideWithValue(null),
    analyticsProvider.overrideWithValue(FakeAnalytics()),
    authProvider.overrideWith(FakeAuth.new),
    cartProvider.overrideWith(MutableCart.new),
    wishlistProvider.overrideWith(MutableWishlist.new),
    recentlyViewedProvider.overrideWith(FakeRecent.new),
    screenNavigatorProvider.overrideWith((ref) => ref.watch(engineNavigatorProvider)),
    catalogRepositoryProvider.overrideWithValue(catalog ?? FakeCatalog()),
    if (registry != null) nodeRegistryProvider.overrideWithValue(registry),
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
    child: MaterialApp.router(theme: buildThemeData(AppTokens(const {}, dark: false)), routerConfig: router),
  ));
  await t.pumpAndSettle();
  return (c, router, nav, api);
}

void main() {
  group('#4 rebuild storm', () {
    testWidgets('static text nodes do not rebuild on keyboard insets or unrelated provider changes', (t) async {
      final registry = buildNodeRegistry();
      final base = registry.lookup('text')!;
      final builds = <String, int>{};
      registry.register('text', (context, n) {
        builds[n.node.id] = (builds[n.node.id] ?? 0) + 1;
        return base(context, n);
      });
      final (c, _, _, _) = await bootApp(t, {
        'home': screenJson('home', [
          {'id': 'cartText', 'type': 'text', 'props': {'text': 'Cart {{cart.count}}'}},
          {'id': 'col', 'type': 'column', 'children': [
            for (var i = 0; i < 50; i++) {'id': 's$i', 'type': 'text', 'props': {'text': 'Static $i'}},
          ]},
        ]),
      }, registry: registry);
      expect(find.text('Cart 1'), findsOneWidget);
      int staticBuilds() => [for (var i = 0; i < 50; i++) builds['s$i'] ?? 0].fold(0, (a, b) => a + b);
      final before = staticBuilds();
      expect(before, greaterThanOrEqualTo(10)); // the visible ones were built once

      // keyboard frames
      t.view.viewInsets = const FakeViewPadding(bottom: 300);
      await t.pump();
      t.view.viewInsets = const FakeViewPadding(bottom: 900);
      await t.pump();
      addTearDown(t.view.resetViewInsets);
      expect(staticBuilds(), before, reason: 'keyboard insets must not rebuild static nodes');

      // unrelated provider change (wishlist) and a cart change: only the cart-bound text rebuilds
      (c.read(wishlistProvider.notifier) as MutableWishlist).setIds({4, 5});
      await t.pump();
      final cartBefore = builds['cartText']!;
      (c.read(cartProvider.notifier) as MutableCart).setCount(3);
      await t.pump();
      expect(find.text('Cart 3'), findsOneWidget);
      expect(builds['cartText'], greaterThan(cartBefore));
      expect(staticBuilds(), before, reason: 'cart/wishlist changes must not rebuild static nodes');
    });
  });

  group('#14 hot swap', () {
    testWidgets('a pending release applies to newly opened screens; the mounted one keeps its runtime and setVar values', (t) async {
      final (c, router, nav, api) = await bootApp(t, {
        'home': screenJson('home', [
          {'id': 'set', 'type': 'button', 'props': {'label': 'Set', 'action': {'type': 'setVar', 'name': 'x', 'value': 'kept'}}},
          {'id': 'show', 'type': 'text', 'props': {'text': 'v={{vars.x}}'}},
        ]),
        'promo': screenJson('promo', [{'id': 'p', 'type': 'text', 'props': {'text': 'Promo v1'}}]),
      });
      await t.tap(find.text('Set'));
      await t.pumpAndSettle();
      expect(find.text('v=kept'), findsOneWidget);

      // a new release changes BOTH screens
      final next = bootstrap(number: 2, etag: 'e2', extra: {
        'navigation': {'type': 'stack', 'initial': 'home', 'items': []},
        'screens': {'home': {'etag': 'e-home-2', 'kind': 'custom'}, 'promo': {'etag': 'e-promo-2', 'kind': 'custom'}},
        'inline': {
          'home': screenJson('home', [{'id': 'show2', 'type': 'text', 'props': {'text': 'NEW HOME'}}]),
          'promo': screenJson('promo', [{'id': 'p', 'type': 'text', 'props': {'text': 'Promo v2'}}]),
        },
      });
      api
        ..boot = next
        ..etag = '"e2"';
      await t.runAsync(() => c.read(releaseProvider.notifier).revalidate());
      expect(c.read(releaseProvider).pending, isNotNull);

      nav.open('promo');
      await t.pumpAndSettle();
      expect(find.text('Promo v2'), findsOneWidget, reason: 'the newly opened screen uses the new release');
      router.pop();
      await t.pumpAndSettle();
      expect(find.text('v=kept'), findsOneWidget, reason: 'the mounted screen kept its definition and setVar values');
      expect(find.text('NEW HOME'), findsNothing);
    });

    test('a release applies at once while the maintenance gate is shown', () async {
      final api = FakeApi()..boot = bootstrap(extra: {'maintenance': {'enabled': true, 'message': 'Back soon'}});
      final c = make(api, MemoryReleaseDisk());
      await c.read(releaseProvider.notifier).start();
      expect(c.read(releaseGateProvider).kind, GateKind.maintenance);
      api
        ..boot = bootstrap(number: 2, etag: 'e2')
        ..etag = '"e2"';
      await c.read(releaseProvider.notifier).revalidate();
      await settle();
      expect(c.read(releaseProvider).release!.number, 2);
      expect(c.read(releaseProvider).pending, isNull);
      expect(c.read(releaseGateProvider).kind, GateKind.none);
    });
  });

  test('#15 update screen opens only https and official store schemes', () {
    expect(safeStoreUri('https://apps.apple.com/app/id1'), isNotNull);
    expect(safeStoreUri('itms-apps://itunes.apple.com/app/id1'), isNotNull);
    expect(safeStoreUri('market://details?id=x'), isNotNull);
    expect(safeStoreUri('http://apps.apple.com/app/id1'), isNull);
    expect(safeStoreUri('javascript:alert(1)'), isNull);
    expect(safeStoreUri('intent://x#Intent;end'), isNull);
    expect(safeStoreUri('file:///etc/passwd'), isNull);
  });

  group('#11 carousel autoplay only while visible', () {
    Future<PageController> pumpCarousel(WidgetTester t, {bool ticker = true}) async {
      await t.pumpWidget(MaterialApp(
        theme: buildThemeData(AppTokens(const {}, dark: false)),
        home: TickerMode(
          enabled: ticker,
          child: const SizedBox(width: 300, child: PagedCarousel(autoplay: true, interval: Duration(seconds: 1), pages: [Text('P1'), Text('P2'), Text('P3')])),
        ),
      ));
      return t.widget<PageView>(find.byType(PageView)).controller!;
    }

    testWidgets('runs when visible', (t) async {
      final ctrl = await pumpCarousel(t);
      await t.pump(const Duration(milliseconds: 1100));
      await t.pumpAndSettle();
      expect(ctrl.page, 1);
    });

    testWidgets('stops while tickers are disabled (hidden tab / offstage route) and resumes after', (t) async {
      final ctrl = await pumpCarousel(t, ticker: false);
      await t.pump(const Duration(seconds: 3));
      await t.pumpAndSettle();
      expect(ctrl.page, 0);
      await pumpCarousel(t);
      await t.pump(const Duration(milliseconds: 1100));
      await t.pumpAndSettle();
      expect(ctrl.page, 1);
    });

    testWidgets('stops while the app is paused', (t) async {
      final ctrl = await pumpCarousel(t);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await t.pump(const Duration(seconds: 3));
      expect(ctrl.page, 0);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pump(const Duration(milliseconds: 1100));
      await t.pumpAndSettle();
      expect(ctrl.page, 1);
    });

    testWidgets('stops while another route covers it', (t) async {
      final ctrl = await pumpCarousel(t);
      final nav = t.state<NavigatorState>(find.byType(Navigator));
      nav.push(MaterialPageRoute<void>(builder: (_) => const Text('Cover')));
      await t.pumpAndSettle();
      final page = ctrl.page;
      await t.pump(const Duration(seconds: 3));
      expect(ctrl.page, page);
      nav.pop();
      await t.pumpAndSettle();
    });
  });

  group('#12 data cache', () {
    test('the in-memory cache is an LRU with a cap', () {
      final cache = DataCache(maxEntries: 3);
      CachedResult r() => CachedResult(const DataResult(), DateTime(2026));
      cache.put('a', r(), persist: false);
      cache.put('b', r(), persist: false);
      cache.put('c', r(), persist: false);
      expect(cache['a'], isNotNull); // a becomes most recently used
      cache.put('d', r(), persist: false);
      expect(cache.keys.toList(), ['c', 'a', 'd']);
      expect(cache['b'], isNull);
      expect(cache.length, 3);
    });

    test("refresh() expires only the refreshing screen's keys", () async {
      final cat = FakeCatalog(items: {'products': [{'id': 1}]});
      final cache = DataCache();
      final now = DateTime(2026, 1, 1, 12);
      final a = DataController(repository: () => cat, cache: cache, lang: 'en', currency: r'$', clock: () => now);
      final b = DataController(repository: () => cat, cache: cache, lang: 'en', currency: r'$', clock: () => now);
      final specA = DataSpec(kind: 'products', query: const {'featured': true});
      final specB = DataSpec(kind: 'products', query: const {'onSale': true});
      a.stateOf(specA);
      b.stateOf(specB);
      await settle();
      final keyB = specB.pageKey('en', r'$', 1);
      final atB = cache[keyB]!.at;
      await a.refresh();
      a.stateOf(specA); // the screen's lists read again after the refresh
      await settle();
      expect(cache[keyB]!.at, atB, reason: 'the other screen keeps its fresh result');
      expect(cat.batches.length, 3, reason: 'only screen A refetched');
      a.dispose();
      b.dispose();
    });
  });

  test('nodeViewOf shares one widget instance per node', () {
    final n = Node.fromJson({'id': 'x', 'type': 'text'});
    expect(identical(nodeViewOf(n), nodeViewOf(n)), isTrue);
  });
}
