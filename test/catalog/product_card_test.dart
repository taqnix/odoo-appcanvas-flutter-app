import 'package:appcanvas_app/core/models/catalog.dart';
import 'package:appcanvas_app/core/models/common.dart';
import 'package:appcanvas_app/engine/contracts.dart';
import 'package:appcanvas_app/features/catalog/blocks/category_blocks.dart';
import 'package:appcanvas_app/features/catalog/blocks/product_card.dart';
import 'package:appcanvas_app/features/catalog/widgets/kit.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';
import 'support/fixtures.dart';

void main() {
  FakeNodeContext card(Product? p, {Map<String, dynamic> props = const {}}) => FakeNodeContext(type: 'product.card', product: p, props: props, screenKind: 'home');

  testWidgets('vertical card: name, sale price, struck regular, badge, rating semantics', (tester) async {
    final h = CatalogHarness();
    final p = simpleProduct(price: money(4400, regular: 5900), badges: const [
      {'type': 'sale', 'label': '-25%'},
    ]);
    await h.pump(tester, buildProductCard, card(p));
    expect(find.text('Canvas Tote'), findsOneWidget);
    expect(find.text(r'$44.00'), findsOneWidget);
    final regular = tester.widget<Text>(find.text(r'$59.00'));
    expect(regular.style?.decoration, TextDecoration.lineThrough);
    expect(find.text('-25%'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('4.5 of 5 stars, 12 reviews')), findsOneWidget);
    expect(find.bySemanticsLabel('Add to wishlist'), findsOneWidget);
  });

  testWidgets('quick add on a simple product adds to the cart with analytics + toast', (tester) async {
    final h = CatalogHarness();
    final n = card(simpleProduct());
    await h.pump(tester, buildProductCard, n);
    await tester.tap(find.bySemanticsLabel('Add Canvas Tote to cart'));
    await tester.pump();
    await tester.pump();
    expect(h.cart.adds.single.productId, 1);
    expect(n.tracked.single.name, 'add_to_cart');
    expect(find.text('Added to cart'), findsOneWidget);
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('quick add error shows the server message', (tester) async {
    final h = CatalogHarness(cart: FakeCart(error: ApiException(code: 'appcanvas_out_of_stock', message: 'Only 1 left', status: 409)));
    await h.pump(tester, buildProductCard, card(simpleProduct()));
    await tester.tap(find.bySemanticsLabel('Add Canvas Tote to cart'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Only 1 left'), findsOneWidget);
  });

  testWidgets('quick add on a variable product opens the product', (tester) async {
    final h = CatalogHarness();
    await h.pump(tester, buildProductCard, card(variableDetail()));
    await tester.tap(find.bySemanticsLabel('Select options'));
    await tester.pump();
    expect(h.cart.adds, isEmpty);
    expect(h.nav.calls.single.method, 'openProduct');
  });

  testWidgets('discount badge comes from price.discountPercent when the server sent none', (tester) async {
    final h = CatalogHarness();
    await h.pump(tester, buildProductCard, card(simpleProduct(price: money(4500, regular: 6000))));
    expect(find.text('-25%'), findsOneWidget);
  });

  testWidgets('out of stock: sold out badge + disabled quick add', (tester) async {
    final h = CatalogHarness();
    await h.pump(tester, buildProductCard, card(simpleProduct(stock: 'outofstock')));
    expect(find.text('Sold out'), findsNWidgets(2));
    expect(find.bySemanticsLabel('Add Canvas Tote to cart'), findsNothing);
  });

  testWidgets('tap opens the product by default', (tester) async {
    final h = CatalogHarness();
    await h.pump(tester, buildProductCard, card(simpleProduct()));
    await tester.tap(find.text('Canvas Tote'));
    expect(h.nav.calls.single.toString(), 'openProduct(1)');
  });

  testWidgets('tap runs the action prop when set', (tester) async {
    final h2 = CatalogHarness();
    final n = card(simpleProduct(), props: {
      'action': {'type': 'navigate', 'screen': 'promo'},
    });
    await h2.pump(tester, buildProductCard, n);
    await tester.tap(find.text('Canvas Tote'));
    expect(n.ran.single?['screen'], 'promo');
    expect(h2.nav.calls, isEmpty);
  });

  testWidgets('wishlist heart toggles optimistically', (tester) async {
    final h = CatalogHarness();
    final n = card(simpleProduct());
    await h.pump(tester, buildProductCard, n);
    await tester.tap(find.bySemanticsLabel('Add to wishlist'));
    await tester.pump();
    expect(find.bySemanticsLabel('Remove from wishlist'), findsOneWidget);
    expect(n.tracked.single.name, 'wishlist_add');
  });

  testWidgets('wishlist failure rolls back and shows a toast', (tester) async {
    final h2 = CatalogHarness(wishlist: FakeWishlist(fail: true));
    await h2.pump(tester, buildProductCard, card(simpleProduct()));
    await tester.tap(find.bySemanticsLabel('Add to wishlist'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Wishlist failed'), findsOneWidget);
    expect(find.bySemanticsLabel('Add to wishlist'), findsOneWidget);
  });

  for (final variant in ['vertical', 'horizontal', 'minimal', 'overlay']) {
    testWidgets('$variant variant renders in RTL at text scale 1.3 without overflow', (tester) async {
      final h = CatalogHarness();
      final p = simpleProduct(name: 'A very long product name that should wrap onto two lines at most', price: money(4400, regular: 5900));
      await h.pump(tester, (c, n) => SizedBox(width: variant == 'horizontal' ? 360 : 180, child: buildProductCard(c, n)), card(p, props: {'variant': variant, 'showCategory': true}), rtl: true, textScale: 1.3);
      expect(tester.takeException(), isNull);
      expect(find.byType(ProductCardView), findsOneWidget);
    });
  }

  testWidgets('no product in scope renders a skeleton', (tester) async {
    final h = CatalogHarness();
    await h.pump(tester, buildProductCard, card(null));
    expect(find.byType(ProductCardSkeleton), findsOneWidget);
  });

  testWidgets('images load through CachedNetworkImage with a fixed aspect', (tester) async {
    final h = CatalogHarness();
    final p = Product.fromJson(productJson(extra: {
      'image': {
        'id': 3,
        'url': 'https://shop.example.com/a.jpg',
        'w': 900,
        'h': 900,
        'sizes': {'thumb': 'https://shop.example.com/a-150.jpg', 'medium': 'https://shop.example.com/a-300.jpg'},
      },
    }));
    await h.pump(tester, (c, n) => SizedBox(width: 160, child: buildProductCard(c, n)), card(p, props: {'imageAspect': 0.75}));
    final img = tester.widget<CachedNetworkImage>(find.byType(CachedNetworkImage));
    expect(img.imageUrl, 'https://shop.example.com/a-300.jpg');
    expect(tester.widget<AspectRatio>(find.descendant(of: find.byType(CatalogImage), matching: find.byType(AspectRatio)).first).aspectRatio, 0.75);
  });

  group('category.tile', () {
    const term = Term(id: 22, name: 'Dresses', count: 3);
    for (final v in ['circle', 'card', 'chip', 'overlay']) {
      testWidgets('$v opens the category and shows the count', (tester) async {
        final h = CatalogHarness();
        final n = FakeNodeContext(type: 'category.tile', category: term, props: {'variant': v, 'showCount': true});
        await h.pump(tester, (c, n) => SizedBox(width: 160, child: buildCategoryTile(c, n)), n, textScale: 1.3);
        expect(tester.takeException(), isNull);
        expect(find.text('Dresses'), findsOneWidget);
        await tester.tap(find.text('Dresses'));
        expect(h.nav.calls.single.toString(), 'openCategory(22)');
      });
    }

    testWidgets('missing category renders a skeleton', (tester) async {
      final h = CatalogHarness();
      await h.pump(tester, buildCategoryTile, FakeNodeContext(type: 'category.tile'));
      expect(find.byType(Pulse), findsOneWidget);
    });
  });

  testWidgets('signed number badges stay left-to-right inside RTL ("-20%", not "20%-")', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(extensions: const [TokenExtension(FakeTokens())]),
      home: const Directionality(textDirection: TextDirection.rtl, child: Row(children: [BadgePill(badge: ProductBadge(type: 'sale', label: '-20%')), BadgePill(badge: ProductBadge(type: 'new', label: 'جديد'))])),
    ));
    expect(tester.widget<Text>(find.text('-20%')).textDirection, TextDirection.ltr);
    expect(tester.widget<Text>(find.text('جديد')).textDirection, isNull);
  });
}
