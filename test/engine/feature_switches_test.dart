// Release `features` switches in the engine (App settings > Features): the central block gate, the action runner, menu rows,
// data sources and the pure rules behind them. A key the release does not carry keeps today's behaviour.
import 'package:appcanvas_app/app/blocks.dart';
import 'package:appcanvas_app/core/api/storage.dart';
import 'package:appcanvas_app/core/features.dart';
import 'package:appcanvas_app/core/json.dart';
import 'package:appcanvas_app/core/providers.dart';
import 'package:appcanvas_app/engine/actions/action_runner.dart';
import 'package:appcanvas_app/engine/contracts.dart';
import 'package:appcanvas_app/engine/data/data_layer.dart';
import 'package:appcanvas_app/engine/expr/expr.dart';
import 'package:appcanvas_app/engine/release/release.dart';
import 'package:appcanvas_app/engine/render/engine_scope.dart';
import 'package:appcanvas_app/engine/render/layout_parent.dart';
import 'package:appcanvas_app/engine/render/node_view.dart';
import 'package:appcanvas_app/engine/runtime/global_scope.dart';
import 'package:appcanvas_app/engine/runtime/feature_gate.dart';
import 'package:appcanvas_app/engine/theme/theme_data.dart';
import 'package:appcanvas_app/engine/theme/tokens.dart';
import 'package:appcanvas_app/features/commerce/cart/cart_coupon.dart';
import 'package:appcanvas_app/features/catalog/blocks/product_reviews.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app/navigation_test.dart' show FakeCart;
import 'actions_test.dart' show FakeAnalytics, FakeAuth, FakeNav;
import 'harness.dart';

Override features(Map<String, Object?> f) => releaseConfigProvider.overrideWithValue({'features': f});

const _product = {
  'id': 5,
  'name': 'Canvas Tote',
  'description': 'A bag',
  'permalink': 'https://shop.example.com/tote',
  'price': {'current': 1000, 'formatted': {'current': r'$10.00'}},
  'rating': {'average': 4.5, 'count': 12},
};

class _OneWishlist extends WishlistController {
  final List<int> toggled = [];
  @override
  WishlistState build() => const WishlistState(ids: {3, 4}, loaded: true);
  @override
  Future<bool> toggle(int productId) async {
    toggled.add(productId);
    return true;
  }
}

/// Pumps [nodes] inside a screen of kind `product` (the product in scope) with the given provider overrides.
Future<({ProviderContainer container, FakeCatalog catalog})> pumpProductNodes(WidgetTester t, List<JsonMap> nodes, {List<Override> overrides = const [], FakeCatalog? catalog}) async {
  final cat = catalog ?? FakeCatalog();
  final rt = ScreenRuntime(
    screen: screenOf(nodes, kind: 'product'),
    params: const {},
    data: DataController(repository: () => cat, cache: DataCache(), lang: 'en', currency: r'$'),
  );
  addTearDown(rt.dispose);
  t.view.physicalSize = const Size(390, 844) * 3;
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  await t.pumpWidget(ProviderScope(
    overrides: [nodeRegistryProvider.overrideWithValue(buildNodeRegistry()), catalogRepositoryProvider.overrideWithValue(cat), ...overrides],
    child: MaterialApp(
      theme: buildThemeData(AppTokens(kTheme, dark: false)),
      home: Scaffold(
        body: EngineScope(
          vars: const {},
          registry: buildNodeRegistry(),
          lang: 'en',
          defaultLang: 'en',
          options: const ExprOptions(),
          runtime: rt,
          product: _product,
          child: SingleChildScrollView(
            child: LayoutParent(axis: LayoutAxis.list, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final n in nodes) NodeView(Node.fromJson(n))])),
          ),
        ),
      ),
    ),
  ));
  await t.pump();
  return (container: ProviderScope.containerOf(t.element(find.byType(Scaffold))), catalog: cat);
}

Release releaseOf({Map<String, Object?> features = const {}, Map<String, String> screens = const {}, JsonMap app = const {}}) => Release.fromJson({
      'release': {'id': 1, 'number': 1, 'etag': 'e'},
      'app': {'name': 'Shop', ...app},
      'features': features,
      'screens': {for (final e in screens.entries) e.key: {'etag': 'x', 'kind': e.value}},
    });

void main() {
  group('AppFeatures', () {
    test('a release without the keys keeps today\'s behaviour', () {
      for (final f in [AppFeatures.fromJson(null), AppFeatures.fromJson(const {}), AppFeatures.fromJson('junk')]) {
        expect([f.wishlist, f.reviews, f.guestCheckout, f.coupons, f.recentlyViewed, f.searchHistory, f.share], everyElement(isTrue));
        expect([f.loginRequired, f.onboarding], everyElement(isFalse));
      }
    });

    test('reads every switch, bools, numbers and "true" / "1" strings', () {
      final f = AppFeatures.fromJson({'wishlist': false, 'reviews': 0, 'guestCheckout': false, 'coupons': 'false', 'recentlyViewed': false, 'searchHistory': false, 'share': false, 'loginRequired': true, 'onboarding': '1'});
      expect([f.wishlist, f.reviews, f.guestCheckout, f.coupons, f.recentlyViewed, f.searchHistory, f.share], everyElement(isFalse));
      expect([f.loginRequired, f.onboarding], everyElement(isTrue));
      expect(f.isOn('wishlist'), isFalse);
      expect(f.isOn('loginRequired'), isTrue);
      expect(f.isOn('somethingElse'), isTrue);
    });

    test('is a value: equal switches are equal', () {
      expect(AppFeatures.fromJson({'wishlist': false}), AppFeatures.fromJson({'wishlist': false, 'junk': 1}));
      expect(AppFeatures.fromJson({'wishlist': false}), isNot(AppFeatures.fromJson(const {})));
    });

    test('appFeaturesProvider follows the release config', () {
      final c = ProviderContainer(overrides: [features(const {'coupons': false})]);
      addTearDown(c.dispose);
      expect(c.read(appFeaturesProvider).coupons, isFalse);
      expect(c.read(appFeaturesProvider).wishlist, isTrue);
    });
  });

  group('blocks of a switched-off feature render nothing', () {
    final blocks = <(String, String, bool Function())>[
      ('product.wishlist', 'wishlist', () => find.bySemanticsLabel('Add to wishlist').evaluate().isNotEmpty),
      ('product.share', 'share', () => find.bySemanticsLabel('Share').evaluate().isNotEmpty),
      ('product.rating', 'reviews', () => find.bySemanticsLabel(RegExp('4.5 of 5 stars')).evaluate().isNotEmpty),
      ('product.reviews', 'reviews', () => find.byType(ReviewsView).evaluate().isNotEmpty),
      ('cart.coupon', 'coupons', () => find.byType(CartCouponView).evaluate().isNotEmpty),
    ];
    for (final (type, key, drawn) in blocks) {
      testWidgets('$type: drawn with no features, with "$key": true; gone with "$key": false', (t) async {
        final overrides = [cartProvider.overrideWith(FakeCart.new), wishlistProvider.overrideWith(_OneWishlist.new), authProvider.overrideWith(FakeAuth.new)];
        for (final f in <Map<String, Object?>>[{}, {key: true}]) {
          await pumpProductNodes(t, [
            {'id': 'n1', 'type': type},
          ], overrides: [...overrides, features(f)]);
          expect(drawn(), isTrue, reason: 'features $f');
        }
        await pumpProductNodes(t, [
          {'id': 'n1', 'type': type},
        ], overrides: [...overrides, features({key: false})]);
        expect(drawn(), isFalse);
      });
    }

    testWidgets('only the switched-off feature disappears', (t) async {
      await pumpProductNodes(t, [
        {'id': 'a', 'type': 'product.share'},
        {'id': 'b', 'type': 'product.wishlist'},
      ], overrides: [wishlistProvider.overrideWith(_OneWishlist.new), authProvider.overrideWith(FakeAuth.new), features(const {'wishlist': false})]);
      expect(find.bySemanticsLabel('Share'), findsOneWidget);
      expect(find.bySemanticsLabel('Add to wishlist'), findsNothing);
    });

    testWidgets('a button / chip whose action leads to a switched-off feature is not drawn; other buttons stay', (t) async {
      final nodes = <JsonMap>[
        {'id': 'b1', 'type': 'button', 'props': {'label': 'My wishlist', 'action': {'type': 'navigate', 'screen': 'wishlist'}}},
        {'id': 'b2', 'type': 'button', 'props': {'label': 'Save it', 'action': {'type': 'requireAuth', 'then': {'type': 'toggleWishlist', 'productId': 1}}}},
        {'id': 'b3', 'type': 'button', 'props': {'label': 'Got a code', 'action': {'type': 'applyCoupon', 'code': 'X'}}},
        {'id': 'b4', 'type': 'button', 'props': {'label': 'Open cart', 'action': {'type': 'openCart'}}},
        {'id': 'c1', 'type': 'chip', 'props': {'label': 'Wishlist chip', 'action': {'type': 'navigate', 'screen': 'wishlist'}}},
      ];
      await pumpProductNodes(t, nodes, overrides: [features(const {'wishlist': false, 'coupons': false})]);
      for (final gone in ['My wishlist', 'Save it', 'Got a code', 'Wishlist chip']) {
        expect(find.text(gone), findsNothing, reason: gone);
      }
      expect(find.text('Open cart'), findsOneWidget);
      await pumpProductNodes(t, nodes, overrides: [features(const {})]);
      for (final shown in ['My wishlist', 'Save it', 'Got a code', 'Open cart']) {
        expect(find.text(shown), findsOneWidget, reason: shown);
      }
    });
  });

  group('the action runner does nothing for a switched-off feature', () {
    late FakeNav nav;
    late List<String> shared;

    List<Override> base(Map<String, Object?> f) => [
          screenNavigatorProvider.overrideWithValue(nav),
          analyticsProvider.overrideWithValue(FakeAnalytics()),
          sharerProvider.overrideWithValue((text) async => shared.add(text)),
          authProvider.overrideWith(FakeAuth.new),
          wishlistProvider.overrideWith(_OneWishlist.new),
          cartProvider.overrideWith(FakeCart.new),
          features(f),
        ];

    Future<void> run(WidgetTester t, JsonMap action, Map<String, Object?> f) async {
      await pumpNodes(t, [
        {'id': 't', 'type': 'text', 'props': {'text': 'x'}},
      ], overrides: base(f));
      final ctx = t.element(find.text('x'));
      await ActionRunner.of(ctx, scope: EngineScope.of(ctx)).run(action);
      await t.pumpAndSettle();
    }

    setUp(() {
      nav = FakeNav();
      shared = [];
    });

    testWidgets('navigate / modal to the wishlist screen: off = nothing, on = opens', (t) async {
      await run(t, {'type': 'navigate', 'screen': 'wishlist'}, {'wishlist': false});
      await run(t, {'type': 'modal', 'screen': 'wishlist'}, {'wishlist': false});
      expect(nav.calls, isEmpty);
      await run(t, {'type': 'navigate', 'screen': 'wishlist'}, {});
      expect(nav.calls, ['open wishlist {}']);
    });

    testWidgets('toggleWishlist: off never reaches the wishlist, on does', (t) async {
      await run(t, {'type': 'toggleWishlist', 'productId': 3}, {'wishlist': false});
      final c = ProviderScope.containerOf(t.element(find.text('x')));
      expect((c.read(wishlistProvider.notifier) as _OneWishlist).toggled, isEmpty);
      await run(t, {'type': 'toggleWishlist', 'productId': 99}, {'wishlist': true});
      final c2 = ProviderScope.containerOf(t.element(find.text('x')));
      expect((c2.read(wishlistProvider.notifier) as _OneWishlist).toggled, [99]);
    });

    testWidgets('share: off = no share sheet, on = shares', (t) async {
      await run(t, {'type': 'share', 'text': 'Look'}, {'share': false});
      expect(shared, isEmpty);
      await run(t, {'type': 'share', 'text': 'Look'}, {});
      expect(shared, ['Look']);
    });

    testWidgets('requireAuth wrapping a blocked action does not even open the sign-in screen', (t) async {
      await run(t, {'type': 'requireAuth', 'then': {'type': 'toggleWishlist', 'productId': 1}}, {'wishlist': false});
      expect(nav.calls, isEmpty);
    });

    testWidgets('a sequence runs the allowed steps and skips the blocked one', (t) async {
      await run(t, {
        'type': 'sequence',
        'steps': [
          {'type': 'navigate', 'screen': 'wishlist'},
          {'type': 'openCart'},
        ],
      }, {'wishlist': false});
      expect(nav.calls, ['cart']);
    });
  });

  group('pure rules', () {
    final rel = releaseOf(screens: {'home': 'home', 'wishlist': 'wishlist', 'favourites': 'wishlist', 'promo': 'custom'});
    const off = AppFeatures(wishlist: false, coupons: false, share: false);

    test('the kind of a screen decides: a custom slug is not the wishlist, a renamed wishlist is', () {
      expect(screenBlocked(rel, off, 'wishlist'), isTrue);
      expect(screenBlocked(rel, off, 'favourites'), isTrue);
      expect(screenBlocked(rel, off, 'promo'), isFalse);
      expect(screenBlocked(rel, off, 'home'), isFalse);
      expect(screenBlocked(rel, const AppFeatures(), 'wishlist'), isFalse);
      expect(screenBlocked(null, off, 'wishlist'), isTrue, reason: 'no release yet: the system slug is the kind');
      expect(screenBlocked(rel, off, ''), isFalse);
    });

    test('actionBlocked', () {
      expect(actionBlocked({'type': 'navigate', 'screen': 'favourites'}, off, rel), isTrue);
      expect(actionBlocked({'type': 'navigate', 'screen': 'promo'}, off, rel), isFalse);
      expect(actionBlocked({'type': 'toggleWishlist', 'productId': 1}, off, rel), isTrue);
      expect(actionBlocked({'type': 'applyCoupon', 'code': 'X'}, off, rel), isTrue);
      expect(actionBlocked({'type': 'share'}, off, rel), isTrue);
      expect(actionBlocked({'type': 'requireAuth', 'then': {'type': 'share'}}, off, rel), isTrue);
      expect(actionBlocked({'type': 'requireAuth'}, off, rel), isFalse);
      expect(actionBlocked({'type': 'openCart'}, off, rel), isFalse);
      expect(actionBlocked(null, off, rel), isFalse);
      expect(actionBlocked({'type': 'share'}, const AppFeatures(), rel), isFalse);
    });

    test('badgeBlocked: only the wishlist counter', () {
      expect(badgeBlocked('wishlist', off), isTrue);
      expect(badgeBlocked('cart', off), isFalse);
      expect(badgeBlocked(null, off), isFalse);
      expect(badgeBlocked('wishlist', const AppFeatures()), isFalse);
    });
  });

  group('expression scope', () {
    test('the wishlist counters ({{wishlist.count}}, {{user.wishlistCount}}) are 0 while the wishlist is off', () {
      for (final (f, expected) in <(Map<String, Object?>, int)>[({}, 2), ({'wishlist': true}, 2), ({'wishlist': false}, 0)]) {
        final c = ProviderContainer(overrides: [features(f), wishlistProvider.overrideWith(_OneWishlist.new), authProvider.overrideWith(FakeAuth.new), cartProvider.overrideWith(FakeCart.new)]);
        addTearDown(c.dispose);
        final scope = c.read(globalScopeProvider);
        expect((scope['wishlist'] as Map)['count'], expected, reason: '$f');
        expect((scope['user'] as Map)['wishlistCount'], expected, reason: '$f');
      }
    });
  });

  group('menu.list', () {
    final items = <JsonMap>[
      {'id': 'm1', 'label': 'My orders', 'action': {'type': 'navigate', 'screen': 'orders'}},
      {'id': 'm2', 'label': 'Wishlist', 'badge': 'wishlist', 'action': {'type': 'navigate', 'screen': 'wishlist'}},
      {'id': 'm3', 'label': 'Favourite things', 'action': {'type': 'navigate', 'screen': 'wishlist'}},
      {'id': 'm4', 'label': 'Addresses', 'action': {'type': 'navigate', 'screen': 'addresses'}},
    ];

    testWidgets('wishlist off: its rows are not drawn, the others stay', (t) async {
      await pumpNodes(t, [
        {'id': 'm', 'type': 'menu.list', 'props': {'items': items}},
      ], overrides: [features(const {'wishlist': false}), authProvider.overrideWith(FakeAuth.new), cartProvider.overrideWith(FakeCart.new), wishlistProvider.overrideWith(_OneWishlist.new)]);
      expect(find.text('My orders'), findsOneWidget);
      expect(find.text('Addresses'), findsOneWidget);
      expect(find.text('Wishlist'), findsNothing);
      expect(find.text('Favourite things'), findsNothing);
    });

    testWidgets('wishlist on (or missing): every row is drawn, the wishlist row shows its count', (t) async {
      await pumpNodes(t, [
        {'id': 'm', 'type': 'menu.list', 'props': {'items': items}},
      ], overrides: [features(const {}), authProvider.overrideWith(FakeAuth.new), cartProvider.overrideWith(FakeCart.new), wishlistProvider.overrideWith(_OneWishlist.new)]);
      expect(find.text('Wishlist'), findsOneWidget);
      expect(find.text('Favourite things'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
    });
  });

  group('Recently viewed section', () {
    final section = <JsonMap>[
      {
        'id': 'rv',
        'type': 'section',
        'props': {'title': 'Recently viewed'},
        'children': [
          {
            'id': 'l',
            'type': 'product.list',
            'props': {
              'source': {'kind': 'products', 'query': {'recent': true}},
            },
          },
        ],
      },
    ];
    final tote = {
      'id': 3,
      'name': 'Canvas Tote',
      'price': {'current': 1000, 'formatted': {'current': r'$10.00'}},
    };

    Future<FakeCatalog> pumpRecent(WidgetTester t, Map<String, Object?> f) async {
      final storage = CoreStorage.memory();
      await storage.init();
      await storage.prefs.setStringList(StorageKeys.recentlyViewed, ['3']);
      final catalog = FakeCatalog(items: {'products': [tote]});
      await pumpNodes(t, section, catalog: catalog, overrides: [coreStorageProvider.overrideWithValue(storage), features(f), cartProvider.overrideWith(FakeCart.new), wishlistProvider.overrideWith(_OneWishlist.new), authProvider.overrideWith(FakeAuth.new)]);
      await t.pumpAndSettle();
      return catalog;
    }

    testWidgets('on (or missing): the stored products are listed under the heading', (t) async {
      for (final f in <Map<String, Object?>>[{}, {'recentlyViewed': true}]) {
        final catalog = await pumpRecent(t, f);
        expect(find.text('Recently viewed'), findsOneWidget, reason: '$f');
        expect(find.text('Canvas Tote'), findsOneWidget, reason: '$f');
        expect((catalog.batches.first.first.source['query'] as Map)['ids'], [3]);
      }
    });

    testWidgets('off: the whole section renders nothing, and no products are requested', (t) async {
      final catalog = await pumpRecent(t, const {'recentlyViewed': false});
      expect(find.text('Recently viewed'), findsNothing);
      expect(find.text('Canvas Tote'), findsNothing);
      expect(catalog.batches, isEmpty);
    });
  });

  group('data sources', () {
    final wishlistSource = <JsonMap>[
      {
        'id': 'l',
        'type': 'product.list',
        'props': {
          'source': {'kind': 'products', 'query': {'wishlist': true}},
        },
      },
    ];

    testWidgets('wishlist off: a "wishlist" product list asks for nothing and stays empty', (t) async {
      final r = await pumpNodes(t, wishlistSource, overrides: [features(const {'wishlist': false}), authProvider.overrideWith(FakeAuth.new), wishlistProvider.overrideWith(_OneWishlist.new)]);
      await t.pumpAndSettle();
      expect(r.catalog.batches, isEmpty);
    });

    testWidgets('wishlist on: the device list is requested by id', (t) async {
      final r = await pumpNodes(t, wishlistSource, overrides: [features(const {}), authProvider.overrideWith(FakeAuth.new), wishlistProvider.overrideWith(_OneWishlist.new)]);
      await t.pumpAndSettle();
      expect(r.catalog.batches, isNotEmpty);
      expect((r.catalog.batches.first.first.source['query'] as Map)['ids'], containsAll([3, 4]));
    });
  });
}
