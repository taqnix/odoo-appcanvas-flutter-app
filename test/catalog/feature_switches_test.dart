// Release `features` switches in the catalog (App settings > Features): Wishlist hearts and Reviews stars on product cards, and the
// rating sort / filter of the product browser. A release without the key keeps today's behaviour.
import 'package:appcanvas_app/core/models/catalog.dart';
import 'package:appcanvas_app/core/providers.dart';
import 'package:appcanvas_app/features/catalog/blocks/browser_sheets.dart';
import 'package:appcanvas_app/features/catalog/blocks/product_card.dart';
import 'package:appcanvas_app/features/catalog/state/browser_query.dart';
import 'package:appcanvas_app/engine/contracts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';
import 'support/fixtures.dart';

CatalogHarness harness(Map<String, Object?>? features) {
  final h = CatalogHarness();
  if (features != null) h.extra.add(releaseConfigProvider.overrideWithValue({'features': features}));
  return h;
}

FakeNodeContext card(Product p) => FakeNodeContext(type: 'product.card', product: p, screenKind: 'home');

void main() {
  group('product card', () {
    for (final f in <Map<String, Object?>?>[null, {}, {'wishlist': true, 'reviews': true}]) {
      testWidgets('heart and stars are drawn with features $f', (tester) async {
        await harness(f).pump(tester, buildProductCard, card(simpleProduct()));
        expect(find.bySemanticsLabel('Add to wishlist'), findsOneWidget);
        expect(find.bySemanticsLabel(RegExp('4.5 of 5 stars, 12 reviews')), findsOneWidget);
      });
    }

    testWidgets('wishlist off: no heart, the rest of the card stays', (tester) async {
      await harness({'wishlist': false}).pump(tester, buildProductCard, card(simpleProduct()));
      expect(find.bySemanticsLabel('Add to wishlist'), findsNothing);
      expect(find.bySemanticsLabel('Remove from wishlist'), findsNothing);
      expect(find.text('Canvas Tote'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('4.5 of 5 stars')), findsOneWidget);
    });

    testWidgets('reviews off: no stars, the heart stays', (tester) async {
      await harness({'reviews': false}).pump(tester, buildProductCard, card(simpleProduct()));
      expect(find.bySemanticsLabel(RegExp('of 5 stars')), findsNothing);
      expect(find.bySemanticsLabel('Add to wishlist'), findsOneWidget);
      expect(find.text('Canvas Tote'), findsOneWidget);
    });

    testWidgets('the block\'s own switch still works when the release has the feature on', (tester) async {
      final n = FakeNodeContext(type: 'product.card', product: simpleProduct(), screenKind: 'home', props: const {'showWishlist': false, 'showRating': false});
      await harness({'wishlist': true, 'reviews': true}).pump(tester, buildProductCard, n);
      expect(find.bySemanticsLabel('Add to wishlist'), findsNothing);
      expect(find.bySemanticsLabel(RegExp('of 5 stars')), findsNothing);
    });
  });

  group('rating sort and filter of the product browser', () {
    Future<void> pumpSort(WidgetTester tester, Map<String, Object?>? features, {SortOption current = SortOption.newest}) async {
      await tester.pumpWidget(ProviderScope(
        key: UniqueKey(),
        overrides: [if (features != null) releaseConfigProvider.overrideWithValue({'features': features})],
        child: MaterialApp(theme: ThemeData(extensions: const [TokenExtension(FakeTokens())]), home: Scaffold(body: SortSheet(current: current))),
      ));
    }

    testWidgets('"Top rated" is offered by default and when reviews are on', (tester) async {
      await pumpSort(tester, null);
      expect(find.text('Top rated'), findsOneWidget);
      await pumpSort(tester, {'reviews': true});
      expect(find.text('Top rated'), findsOneWidget);
    });

    testWidgets('reviews off: "Top rated" is gone, the other sorts stay', (tester) async {
      await pumpSort(tester, {'reviews': false});
      expect(find.text('Top rated'), findsNothing);
      expect(find.text('Newest'), findsOneWidget);
    });

    testWidgets('reviews off but a rating sort is the current one: it stays visible so the choice is not hidden', (tester) async {
      await pumpSort(tester, {'reviews': false}, current: SortOption.rating);
      expect(find.text('Top rated'), findsOneWidget);
    });

    Future<void> pumpFilter(WidgetTester tester, Map<String, Object?>? features) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        key: UniqueKey(),
        overrides: [if (features != null) releaseConfigProvider.overrideWithValue({'features': features})],
        child: MaterialApp(
          theme: ThemeData(extensions: const [TokenExtension(FakeTokens())]),
          home: const Scaffold(body: FilterSheet(initial: CatalogFilters(), facets: Facets())),
        ),
      ));
      await tester.pump();
    }

    testWidgets('the minimum-rating filter shows by default and is gone when reviews are off', (tester) async {
      await pumpFilter(tester, null);
      expect(find.text('Minimum rating'), findsOneWidget);
      await pumpFilter(tester, {'reviews': false});
      expect(find.text('Minimum rating'), findsNothing);
    });
  });
}
