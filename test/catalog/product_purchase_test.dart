import 'package:appcanvas_app/core/models/catalog.dart';
import 'package:appcanvas_app/features/catalog/blocks/product_info.dart';
import 'package:appcanvas_app/features/catalog/blocks/product_purchase.dart';
import 'package:appcanvas_app/engine/contracts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';
import 'support/fixtures.dart';

FakeNodeContext node(String type, Product? p, [Map<String, dynamic> props = const {}, Map<String, Object?> scope = const {}]) =>
    FakeNodeContext(type: type, product: p, props: props, scope: scope);

/// Options + price + stock + quantity + add to cart sharing one selection, like a product screen.
NodeBuilder productScreen(ProductDetail p, {Map<String, dynamic> variations = const {}, Map<String, dynamic> add = const {}, Map<String, Object?> scope = const {}, FakeNodeContext? addNode}) =>
    (c, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          buildProductVariations(c, node('product.variations', p, variations)),
          buildProductPrice(c, node('product.price', p)),
          buildProductStock(c, node('product.stock', p)),
          buildProductQuantity(c, node('product.quantity', p)),
          buildProductAddToCart(c, addNode ?? node('product.addToCart', p, add, scope)),
        ]);

void main() {
  group('product.variations', () {
    testWidgets('choosing options resolves the variation price and stock', (tester) async {
      final h = CatalogHarness()..repo.variationsById = {20: dressVariations()};
      final p = variableDetail();
      await h.pump(tester, productScreen(p), node('x', p));
      await tester.pump();
      await tester.tap(find.bySemanticsLabel('M'));
      await tester.pump();
      await tester.tap(find.bySemanticsLabel('Black'));
      await tester.pump();
      expect(find.text(r'$46.00'), findsOneWidget);
      expect(find.text('Only 3 left'), findsOneWidget);
      expect(find.text('Size'), findsNothing); // label is "Size: M" (rich text)
      expect(find.textContaining('Size: M', findRichText: true), findsOneWidget);
    });

    testWidgets('unavailable combinations are struck and disabled', (tester) async {
      final h = CatalogHarness()..repo.variationsById = {20: dressVariations()};
      final p = variableDetail();
      await h.pump(tester, productScreen(p), node('x', p));
      await tester.pump();
      await tester.tap(find.bySemanticsLabel('S'));
      await tester.pump();
      expect(find.bySemanticsLabel('Blue, Unavailable'), findsOneWidget);
      final blue = tester.widget<Text>(find.text('Blue'));
      expect(blue.style?.decoration, TextDecoration.lineThrough);
      await tester.tap(find.bySemanticsLabel('Blue, Unavailable'), warnIfMissed: false);
      await tester.pump();
      expect(find.textContaining('Color: Blue', findRichText: true), findsNothing);
    });

    testWidgets('hide mode removes unavailable options', (tester) async {
      final h = CatalogHarness()..repo.variationsById = {20: dressVariations()};
      final p = variableDetail(defaults: {'a1': 'v24'});
      await h.pump(tester, productScreen(p, variations: {'outOfStock': 'hide'}), node('x', p));
      await tester.pump();
      expect(find.bySemanticsLabel(RegExp('^Blue')), findsNothing);
      expect(find.bySemanticsLabel('Black'), findsOneWidget);
    });

    testWidgets('swatches use the option colours', (tester) async {
      final h = CatalogHarness()..repo.variationsById = {20: dressVariations()};
      final p = variableDetail();
      await h.pump(tester, productScreen(p, variations: {'variant': 'swatches'}), node('x', p));
      await tester.pump();
      final swatch = tester.widgetList<Container>(find.byType(Container)).where((c) => (c.decoration as BoxDecoration?)?.color == const Color(0xFF000000));
      expect(swatch, isNotEmpty);
      await tester.tap(find.bySemanticsLabel('Black'));
      await tester.pump();
      expect(find.textContaining('Color: Black', findRichText: true), findsOneWidget);
    });

    testWidgets('dropdown style', (tester) async {
      final h = CatalogHarness()..repo.variationsById = {20: dressVariations()};
      final p = variableDetail();
      await h.pump(tester, productScreen(p, variations: {'variant': 'dropdown'}), node('x', p));
      await tester.pump();
      expect(find.byType(DropdownButtonFormField<String>), findsNWidgets(2));
      await tester.tap(find.text('Please select Size'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('L').last);
      await tester.pumpAndSettle();
      expect(find.textContaining('Size: L', findRichText: true), findsOneWidget);
    });

    testWidgets('variation load error shows a retry row', (tester) async {
      final h = CatalogHarness()..repo.variationsError = Exception('offline');
      final p = variableDetail();
      await h.pump(tester, productScreen(p), node('x', p));
      await tester.pump();
      await tester.pump();
      expect(find.text('Retry'), findsOneWidget);
      h.repo
        ..variationsError = null
        ..variationsById = {20: dressVariations()};
      await tester.tap(find.text('Retry'));
      await tester.pump();
      await tester.pump();
      expect(find.text('Retry'), findsNothing);
    });

    testWidgets('RTL + text scale 1.3 without overflow', (tester) async {
      final h = CatalogHarness()..repo.variationsById = {20: dressVariations()};
      final p = variableDetail();
      await h.pump(tester, productScreen(p, add: {'buyNow': true, 'showQuantity': true}), node('x', p), rtl: true, textScale: 1.3, size: const Size(360, 900));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });

  group('product.quantity', () {
    testWidgets('stepper respects min / step / stock', (tester) async {
      final h = CatalogHarness();
      final p = simpleDetail(minQty: 2, stepQty: 2, qty: 6);
      await h.pump(tester, buildProductQuantity, node('product.quantity', p));
      expect(find.text('2'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Increase quantity'));
      await tester.pump();
      expect(find.text('4'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Increase quantity'));
      await tester.pump();
      expect(find.text('6'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Increase quantity'));
      await tester.pump();
      expect(find.text('6'), findsOneWidget);
    });

    testWidgets('grouped and external products have no quantity block', (tester) async {
      final h = CatalogHarness();
      await h.pump(tester, buildProductQuantity, node('product.quantity', simpleDetail(extra: {'type': 'grouped'})));
      expect(find.byType(StyledMarker), findsNothing);
    });
  });

  group('product.addToCart', () {
    testWidgets('simple product adds the chosen quantity', (tester) async {
      final h = CatalogHarness();
      final p = simpleDetail();
      final add = node('product.addToCart', p, {'showQuantity': true});
      await h.pump(tester, productScreen(p, addNode: add), node('x', p));
      await tester.tap(find.bySemanticsLabel('Increase quantity').first);
      await tester.pump();
      await tester.tap(find.text('Add to cart'));
      await tester.pump();
      await tester.pump();
      expect(h.cart.adds.single.quantity, 2);
      expect(add.tracked.single.name, 'add_to_cart');
      expect(find.text('Added'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('Add to cart'), findsOneWidget);
    });

    testWidgets('variable product with missing options highlights them', (tester) async {
      final h = CatalogHarness()..repo.variationsById = {20: dressVariations()};
      final p = variableDetail();
      await h.pump(tester, productScreen(p), node('x', p));
      await tester.pump();
      await tester.tap(find.text('Add to cart'));
      await tester.pump();
      expect(h.cart.adds, isEmpty);
      expect(find.text('Please select Size'), findsNWidgets(2)); // inline + toast
      expect(find.text('Please select Color'), findsOneWidget);
    });

    testWidgets('variable product adds the resolved variation with attributes', (tester) async {
      final h = CatalogHarness()..repo.variationsById = {20: dressVariations()};
      final p = variableDetail(defaults: {'a1': 'v25', 'a2': 'v31'});
      await h.pump(tester, productScreen(p), node('x', p));
      await tester.pump();
      await tester.tap(find.text('Add to cart'));
      await tester.pump();
      await tester.pump();
      final a = h.cart.adds.single;
      expect((a.productId, a.variationId), (20, 24));
      expect(a.attributes, {'a1': 'v25', 'a2': 'v31'});
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('out of stock variation disables the button', (tester) async {
      final h = CatalogHarness()..repo.variationsById = {20: dressVariations()};
      final p = variableDetail(defaults: {'a1': 'v24', 'a2': 'v31'});
      await h.pump(tester, productScreen(p), node('x', p));
      await tester.pump();
      expect(find.text('Out of stock'), findsNWidgets(2)); // stock line + button
      expect(tester.widget<ButtonStyleButton>(find.ancestor(of: find.text('Out of stock').last, matching: find.byWidgetPredicate((w) => w is ButtonStyleButton))).onPressed, isNull);
    });

    testWidgets('backorder variation shows the backorder note', (tester) async {
      final h = CatalogHarness()..repo.variationsById = {20: dressVariations()};
      final p = variableDetail(defaults: {'a1': 'v26', 'a2': 'v28'});
      await h.pump(tester, productScreen(p), node('x', p));
      await tester.pump();
      expect(find.text('Available on backorder'), findsNWidgets(2));
    });

    testWidgets('simple out of stock product', (tester) async {
      final h = CatalogHarness();
      await h.pump(tester, buildProductAddToCart, node('product.addToCart', simpleDetail(stock: 'outofstock')));
      expect(find.text('Out of stock'), findsOneWidget);
    });

    testWidgets('external product opens its URL with the button text', (tester) async {
      final h = CatalogHarness();
      final p = simpleDetail(extra: {'type': 'external', 'externalUrl': 'https://partner.example.com/buy', 'buttonText': 'Buy at Partner'});
      await h.pump(tester, buildProductAddToCart, node('product.addToCart', p));
      await tester.tap(find.text('Buy at Partner'));
      expect(h.nav.calls.single.toString(), 'openUrl(https://partner.example.com/buy)');
    });

    testWidgets('grouped product adds each child with a quantity', (tester) async {
      final h = CatalogHarness();
      final p = simpleDetail(extra: {
        'type': 'grouped',
        'groupedChildren': [productJson(id: 5, name: 'Cup'), productJson(id: 6, name: 'Saucer'), productJson(id: 7, name: 'Spoon', stock: 'outofstock')],
      });
      await h.pump(tester, buildProductAddToCart, node('product.addToCart', p));
      await tester.tap(find.text('Add to cart'));
      await tester.pump();
      expect(find.text('Choose a quantity for at least one item'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Increase quantity').first);
      await tester.pump();
      await tester.tap(find.bySemanticsLabel('Increase quantity').last);
      await tester.pump();
      await tester.tap(find.bySemanticsLabel('Increase quantity').last);
      await tester.pump();
      expect(find.text('Sold out'), findsOneWidget);
      await tester.tap(find.text('Add to cart'));
      await tester.pump();
      await tester.pump();
      expect([for (final a in h.cart.adds) (a.productId, a.quantity)], [(5, 1), (6, 2)]);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('buy now adds then opens checkout', (tester) async {
      final h = CatalogHarness();
      final n = node('product.addToCart', simpleDetail(), {'buyNow': true, 'buyNowLabel': 'Get it now'});
      await h.pump(tester, buildProductAddToCart, n);
      await tester.tap(find.text('Get it now'));
      await tester.pump();
      await tester.pump();
      expect(h.cart.adds, hasLength(1));
      expect(h.nav.calls.last.toString(), 'open(checkout)');
    });

    testWidgets('buy now for guests when guest checkout is off asks to sign in first', (tester) async {
      late CatalogHarness h;
      h = CatalogHarness(nav: FakeNav(onModal: (_) => h.auth.signIn()));
      final n = node('product.addToCart', simpleDetail(), {'buyNow': true}, {'store.guestCheckout': false});
      await h.pump(tester, buildProductAddToCart, n);
      await tester.tap(find.text('Buy now'));
      await tester.pump();
      await tester.pump();
      expect(h.nav.calls.map((c) => c.toString()), ['modal(login)', 'open(checkout)']);
    });

    testWidgets('buy now stops when the guest does not sign in', (tester) async {
      final h = CatalogHarness();
      await h.pump(tester, buildProductAddToCart, node('product.addToCart', simpleDetail(), {'buyNow': true}, {'store.guestCheckout': false}));
      await tester.tap(find.text('Buy now'));
      await tester.pump();
      await tester.pump();
      expect(h.cart.adds, isEmpty);
      expect(h.nav.calls.single.toString(), 'modal(login)');
    });

    testWidgets('list item summary loads the detail first', (tester) async {
      final h = CatalogHarness()..repo.details = {1: simpleDetail()};
      await h.pump(tester, buildProductAddToCart, node('product.addToCart', simpleProduct()));
      expect(find.text('Add to cart'), findsNothing);
      await tester.pump();
      await tester.pump();
      expect(find.text('Add to cart'), findsOneWidget);
    });

    testWidgets('stock line only (no addToCart) still works with selection', (tester) async {
      final h = CatalogHarness();
      await h.pump(tester, buildProductStock, node('product.stock', simpleDetail(qty: 2), {'showQuantity': false}));
      expect(find.text('Low stock'), findsOneWidget);
    });
  });
}
