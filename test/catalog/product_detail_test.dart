import 'package:appcanvas_app/core/models/catalog.dart';
import 'package:appcanvas_app/features/catalog/blocks/category_blocks.dart';
import 'package:appcanvas_app/features/catalog/blocks/product_content.dart';
import 'package:appcanvas_app/features/catalog/blocks/product_gallery.dart';
import 'package:appcanvas_app/features/catalog/blocks/product_info.dart';
import 'package:appcanvas_app/features/catalog/blocks/product_purchase.dart';
import 'package:appcanvas_app/features/catalog/register.dart';
import 'package:appcanvas_app/engine/contracts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';
import 'support/fixtures.dart';

FakeNodeContext node(String type, Product? p, [Map<String, dynamic> props = const {}, Map<String, Object?> scope = const {}]) =>
    FakeNodeContext(type: type, product: p, props: props, scope: scope);

const _img = {'url': 'https://shop.example.com/1.jpg', 'w': 900, 'h': 900};

ProductDetail withGallery(ProductDetail base) => ProductDetail.fromJson({
      ...base.raw,
      'gallery': [
        {..._img, 'id': 1},
        {'id': 2, 'url': 'https://shop.example.com/2.jpg', 'w': 900, 'h': 900},
        {'id': 3, 'url': 'https://shop.example.com/3.jpg', 'w': 900, 'h': 900},
      ],
    });

void main() {
  testWidgets('every catalog component is registered', (tester) async {
    final r = NodeRegistry();
    registerCatalogBlocks(r);
    expect(r.types.toSet(), catalogBlockTypes.toSet());
    expect(catalogBlockTypes, hasLength(20));
  });

  group('outside a product context', () {
    for (final entry in {
      'product.title': buildProductTitle,
      'product.price': buildProductPrice,
      'product.rating': buildProductRating,
      'product.badges': buildProductBadges,
      'product.shortDescription': buildProductShortDescription,
      'product.stock': buildProductStock,
      'product.meta': buildProductMeta,
      'product.wishlist': buildProductWishlist,
      'product.share': buildProductShare,
      'product.gallery': buildProductGallery,
      'product.variations': buildProductVariations,
      'product.quantity': buildProductQuantity,
      'product.addToCart': buildProductAddToCart,
      'product.description': buildProductDescription,
      'product.attributes': buildProductAttributes,
      'category.header': buildCategoryHeader,
    }.entries) {
      testWidgets('${entry.key} renders nothing', (tester) async {
        final h = CatalogHarness();
        await h.pump(tester, entry.value, node(entry.key, null));
        expect(find.byType(StyledMarker), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('info blocks', () {
    testWidgets('title honours maxLines', (tester) async {
      final h = CatalogHarness();
      await h.pump(tester, buildProductTitle, node('product.title', simpleDetail(), {'maxLines': 1}));
      expect(tester.widget<Text>(find.text('Canvas Tote')).maxLines, 1);
    });

    testWidgets('price shows savings percent / amount on sale', (tester) async {
      final h = CatalogHarness();
      final p = simpleDetail(price: money(4400, regular: 5900));
      await h.pump(tester, buildProductPrice, node('product.price', p, {'savings': 'percent'}));
      expect(find.text(r'$44.00'), findsOneWidget);
      expect(find.text(r'$59.00'), findsOneWidget);
      expect(find.text('-25%'), findsOneWidget);
    });

    testWidgets('price savings amount uses the store currency', (tester) async {
      final h = CatalogHarness();
      final p = simpleDetail(price: money(4400, regular: 5900));
      await h.pump(tester, buildProductPrice, node('product.price', p, {'savings': 'amount', 'showRegular': false}, {
        'store.currency': {'code': 'USD', 'symbol': r'$', 'decimals': 2},
      }));
      expect(find.text(r'-$15.00'), findsOneWidget);
      expect(find.text(r'$59.00'), findsNothing);
    });

    testWidgets('variable price shows the range until a variation is chosen', (tester) async {
      final h = CatalogHarness();
      final p = ProductDetail.fromJson({...variableDetail().raw, 'price': money(4400, range: r'$44.00 – $48.00')});
      await h.pump(tester, buildProductPrice, node('product.price', p));
      expect(find.text(r'$44.00 – $48.00'), findsOneWidget);
    });

    testWidgets('rating shows average + count and runs its action', (tester) async {
      final h = CatalogHarness();
      final n = node('product.rating', simpleDetail(), {
        'action': {'type': 'scrollTo', 'target': 'reviews'},
      });
      await h.pump(tester, buildProductRating, n);
      expect(find.text('4.5'), findsOneWidget);
      expect(find.text('(12)'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('4.5 of 5 stars, 12 reviews'));
      expect(n.ran.single?['type'], 'scrollTo');
    });

    testWidgets('badges respect the limit and add sold out', (tester) async {
      final h = CatalogHarness();
      final p = Product.fromJson(productJson(stock: 'outofstock', badges: const [
        {'type': 'sale', 'label': '-10%'},
        {'type': 'new', 'label': 'New'},
      ]));
      await h.pump(tester, buildProductBadges, node('product.badges', p, {'limit': 2}));
      expect(find.text('Sold out'), findsOneWidget);
      expect(find.text('-10%'), findsOneWidget);
      expect(find.text('New'), findsNothing);
    });

    testWidgets('short description expands with Read more', (tester) async {
      final h = CatalogHarness();
      final long = ProductDetail.fromJson({...simpleDetail().raw, 'shortDescription': List.filled(60, 'word').join(' ')});
      await h.pump(tester, buildProductShortDescription, node('product.shortDescription', long, {'maxLines': 2, 'expandable': true}));
      expect(find.text('Read more'), findsOneWidget);
      await tester.tap(find.text('Read more'));
      await tester.pumpAndSettle();
      expect(find.text('Show less'), findsOneWidget);
    });

    for (final c in [
      ('instock', null, 'In stock'),
      ('instock', 3, 'Only 3 left'),
      ('outofstock', null, 'Out of stock'),
      ('onbackorder', null, 'Available on backorder'),
    ]) {
      testWidgets('stock: ${c.$3}', (tester) async {
        final h = CatalogHarness();
        await h.pump(tester, buildProductStock, node('product.stock', simpleDetail(stock: c.$1, qty: c.$2)));
        expect(find.text(c.$3), findsOneWidget);
      });
    }

    testWidgets('meta shows the chosen rows; category chips open the category', (tester) async {
      final h = CatalogHarness();
      await h.pump(tester, buildProductMeta, node('product.meta', simpleDetail(), {
        'show': ['sku', 'categories', 'tags', 'weight', 'dimensions', 'brand'],
      }));
      expect(find.textContaining('SKU-1'), findsOneWidget);
      expect(find.textContaining('summer'), findsOneWidget);
      expect(find.textContaining('0.4 kg'), findsOneWidget);
      expect(find.textContaining('40 × 30 × 10 cm'), findsOneWidget);
      expect(find.textContaining('Brand'), findsNothing);
      await tester.tap(find.text('Dresses'));
      expect(h.nav.calls.single.toString(), 'openCategory(22)');
    });

    testWidgets('wishlist block (button style) toggles', (tester) async {
      final h = CatalogHarness();
      await h.pump(tester, buildProductWishlist, node('product.wishlist', simpleDetail(), {'variant': 'button'}));
      await tester.tap(find.text('Save'));
      await tester.pump();
      expect(find.text('Saved'), findsOneWidget);
      expect(h.wishlist.state.has(1), isTrue);
    });

    testWidgets('share sends name + permalink and tracks', (tester) async {
      final h = CatalogHarness();
      final n = node('product.share', simpleDetail());
      await h.pump(tester, buildProductShare, n);
      await tester.tap(find.bySemanticsLabel('Share'));
      await tester.pump();
      expect(h.shared.single, 'Canvas Tote\nhttps://shop.example.com/product/1/');
      expect(n.tracked.single.name, 'share');
    });
  });

  group('content blocks', () {
    testWidgets('description collapses long HTML behind Read more', (tester) async {
      final h = CatalogHarness();
      final p = ProductDetail.fromJson({...simpleDetail().raw, 'description': List.filled(30, '<p>Paragraph of text that takes space.</p>').join()});
      await h.pump(tester, buildProductDescription, node('product.description', p, {'collapsedHeight': 100}));
      await tester.pump();
      await tester.pump();
      expect(find.text('Read more'), findsOneWidget);
      await tester.tap(find.text('Read more'));
      await tester.pumpAndSettle();
      expect(find.text('Show less'), findsOneWidget);
    });

    testWidgets('short description is shown without a toggle', (tester) async {
      final h = CatalogHarness();
      await h.pump(tester, buildProductDescription, node('product.description', simpleDetail(), {'collapsedHeight': 160}));
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('Strong cotton tote.', findRichText: true), findsOneWidget);
      expect(find.text('Read more'), findsNothing);
    });

    testWidgets('description of a list product loads the detail (loading → data)', (tester) async {
      final h = CatalogHarness();
      h.repo.details = {1: simpleDetail()};
      await h.pump(tester, buildProductDescription, node('product.description', simpleProduct()));
      expect(find.textContaining('Strong cotton tote.', findRichText: true), findsNothing);
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('Strong cotton tote.', findRichText: true), findsOneWidget);
    });

    testWidgets('detail load error shows retry', (tester) async {
      final h = CatalogHarness();
      await h.pump(tester, buildProductAttributes, node('product.attributes', simpleProduct()));
      await tester.pump();
      await tester.pump();
      expect(find.text('Retry'), findsOneWidget);
      h.repo.details = {1: simpleDetail()};
      await tester.tap(find.text('Retry'));
      await tester.pump();
      await tester.pump();
      expect(find.text('Material'), findsOneWidget);
    });

    testWidgets('attributes table and chips', (tester) async {
      final h = CatalogHarness();
      await h.pump(tester, buildProductAttributes, node('product.attributes', variableDetail(), {'variant': 'table'}));
      expect(find.text('Size'), findsOneWidget);
      expect(find.text('S, M, L'), findsOneWidget);
      final h2 = CatalogHarness();
      await h2.pump(tester, buildProductAttributes, node('product.attributes', variableDetail(), {'variant': 'chips'}));
      expect(find.text('Color: Black, Blue'), findsOneWidget);
    });
  });

  group('gallery', () {
    testWidgets('carousel with dots, number indicator and fullscreen viewer', (tester) async {
      final h = CatalogHarness();
      await h.pump(tester, buildProductGallery, node('product.gallery', withGallery(simpleDetail()), {'indicator': 'number'}));
      expect(find.text('1/3'), findsOneWidget);
      await tester.drag(find.byType(PageView), const Offset(-300, 0));
      await tester.pumpAndSettle();
      expect(find.text('2/3'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Open image fullscreen'));
      await tester.pumpAndSettle();
      expect(find.byType(GalleryViewer), findsOneWidget);
      expect(find.byType(InteractiveViewer), findsWidgets);
      await tester.tap(find.bySemanticsLabel('Close'));
      await tester.pumpAndSettle();
      expect(find.byType(GalleryViewer), findsNothing);
    });

    testWidgets('thumbs layout switches pages', (tester) async {
      final h = CatalogHarness();
      await h.pump(tester, buildProductGallery, node('product.gallery', withGallery(simpleDetail()), {'layout': 'thumbs', 'zoom': false}));
      await tester.tap(find.bySemanticsLabel('Image 3 of 3').last);
      await tester.pumpAndSettle();
      expect(tester.widget<PageView>(find.byType(PageView)).controller!.page, 2);
    });

    testWidgets('grid layout and RTL', (tester) async {
      final h = CatalogHarness();
      await h.pump(tester, buildProductGallery, node('product.gallery', withGallery(simpleDetail()), {'layout': 'grid'}), rtl: true);
      expect(find.bySemanticsLabel(RegExp('Image [0-9] of 3')), findsNWidgets(3));
      expect(tester.takeException(), isNull);
    });

    testWidgets('switches to the chosen variation image', (tester) async {
      final h = CatalogHarness();
      final vars = dressVariations();
      h.repo.variationsById = {
        20: [
          Variation.fromJson({...vars[3].raw, 'image': {'id': 3, 'url': 'https://shop.example.com/3.jpg', 'w': 900, 'h': 900}}),
          ...vars.where((v) => v.id != 24),
        ],
      };
      final p = withGallery(variableDetail());
      await h.pump(
        tester,
        (c, _) => Column(children: [buildProductGallery(c, node('product.gallery', p)), buildProductVariations(c, node('product.variations', p))]),
        node('x', p),
      );
      await tester.pump();
      await tester.tap(find.bySemanticsLabel('M'));
      await tester.pump();
      await tester.tap(find.bySemanticsLabel('Blue'));
      await tester.pumpAndSettle();
      expect(tester.widget<PageView>(find.byType(PageView)).controller!.page, 2);
    });

    testWidgets('video opens through the navigator', (tester) async {
      final h = CatalogHarness();
      final p = ProductDetail.fromJson({...withGallery(simpleDetail()).raw, 'videoUrl': 'https://video.example.com/a.mp4'});
      await h.pump(tester, buildProductGallery, node('product.gallery', p));
      await tester.tap(find.bySemanticsLabel('Play video'));
      expect(h.nav.calls.single.toString(), 'openUrl(https://video.example.com/a.mp4)');
    });
  });
}
