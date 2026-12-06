import 'dart:async';

import 'package:appcanvas_app/core/models/catalog.dart';
import 'package:appcanvas_app/core/models/common.dart';
import 'package:appcanvas_app/core/repositories.dart';
import 'package:appcanvas_app/features/catalog/blocks/catalog_browser.dart';
import 'package:appcanvas_app/features/catalog/blocks/product_card.dart';
import 'package:appcanvas_app/features/catalog/state/browser_query.dart';
import 'package:appcanvas_app/features/catalog/widgets/kit.dart';
import 'package:appcanvas_app/engine/contracts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fakes.dart';
import 'support/fixtures.dart';

/// [total] products split in pages of the requested size.
Future<PageResult<Product>> Function(ProductQuery) pages(int total, {bool withFacets = true}) => (q) async {
      final start = (q.page - 1) * q.perPage;
      final items = [for (var i = start; i < start + q.perPage && i < total; i++) simpleProduct(id: i + 1, name: 'Product ${i + 1}')];
      return PageResult(items: items, total: total, page: q.page, perPage: q.perPage, totalPages: (total / q.perPage).ceil(), extra: {if (q.facets && withFacets) 'facets': facetsJson()});
    };

FakeNodeContext browser({String kind = 'category', Map<String, Object?> scope = const {'params.id': 22}, Map<String, dynamic> props = const {}, Map<String, List<Node>> slots = const {}, Widget Function(Map<String, dynamic>)? slotBuilder}) =>
    FakeNodeContext(type: 'catalog.browser', screenKind: kind, scope: scope, props: props, slots: slots, slotBuilder: slotBuilder);

CatalogBrowserState stateOf(WidgetTester tester) => tester.state<CatalogBrowserState>(find.byType(CatalogBrowser));

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('category screen: skeleton, then products, count and facets query', (tester) async {
    final h = CatalogHarness();
    final c = Completer<PageResult<Product>>();
    h.repo.onProducts = (q) => c.future;
    await h.pump(tester, buildCatalogBrowser, browser(), scroll: false);
    expect(find.byType(ProductCardSkeleton), findsWidgets);
    final q = h.repo.productQueries.single;
    expect(q.category, [22]);
    expect(q.facets, isTrue);
    c.complete(await pages(5)(q));
    await tester.pump();
    expect(find.byType(ProductCardView), findsNWidgets(5));
    expect(find.text('5 products'), findsOneWidget);
    expect(find.byType(ProductCardSkeleton), findsNothing);
  });

  testWidgets('own scroll view: infinite scroll loads the next pages', (tester) async {
    final h = CatalogHarness()..repo.onProducts = pages(50);
    await h.pump(tester, buildCatalogBrowser, browser(), scroll: false, size: const Size(400, 700));
    await tester.pump();
    final first = h.repo.productQueries.length;
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -3000));
    await tester.pump();
    await tester.pump();
    expect(h.repo.productQueries.length, greaterThan(first));
    expect(h.repo.productQueries.last.page, greaterThan(1));
    expect(h.repo.productQueries.last.facets, isFalse);
  });

  testWidgets('embedded in a screen scroll view: loads more from the ancestor position', (tester) async {
    final h = CatalogHarness()..repo.onProducts = pages(60);
    await h.pump(tester, buildCatalogBrowser, browser(), size: const Size(400, 700));
    await tester.pump();
    expect(find.byType(CustomScrollView), findsNothing);
    final before = h.repo.productQueries.length;
    await tester.drag(find.byType(SingleChildScrollView).first, const Offset(0, -2500));
    await tester.pump();
    await tester.pump();
    expect(h.repo.productQueries.length, greaterThan(before));
  });

  testWidgets('pull to refresh reloads page 1', (tester) async {
    final h = CatalogHarness()..repo.onProducts = pages(4);
    await h.pump(tester, buildCatalogBrowser, browser(), scroll: false);
    await tester.pump();
    await tester.fling(find.byType(CustomScrollView), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();
    expect(h.repo.productQueries.length, 2);
    expect(h.repo.productQueries.last.page, 1);
  });

  testWidgets('empty state offers to clear filters; error state retries', (tester) async {
    final h = CatalogHarness();
    var fail = false;
    h.repo.onProducts = (q) => fail ? Future.error(ApiException(code: 'x', message: 'Server error', status: 500)) : Future.value(const PageResult(items: []));
    await h.pump(tester, buildCatalogBrowser, browser(), scroll: false);
    await tester.pump();
    expect(find.text('No products found'), findsOneWidget);
    expect(find.text('Clear filters'), findsNothing);
    stateOf(tester).applyFilters(const CatalogFilters(onSale: true));
    await tester.pump();
    expect(find.text('Clear filters'), findsOneWidget);
    fail = true;
    await tester.tap(find.text('Clear filters'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Server error'), findsOneWidget);
    fail = false;
    await tester.tap(find.text('Retry'));
    await tester.pump();
    await tester.pump();
    expect(find.text('No products found'), findsOneWidget);
  });

  testWidgets('sort sheet changes orderby', (tester) async {
    final h = CatalogHarness()..repo.onProducts = pages(3);
    await h.pump(tester, buildCatalogBrowser, browser(), scroll: false);
    await tester.pump();
    await tester.tap(find.text('Sort'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Price: low to high'));
    await tester.pumpAndSettle();
    expect((h.repo.productQueries.last.orderby, h.repo.productQueries.last.order), ('price', 'asc'));
    expect(find.text('Price: low to high'), findsOneWidget); // toolbar label
  });

  testWidgets('filter sheet: facets → query, active chips, badge, remove chip', (tester) async {
    final h = CatalogHarness()..repo.onProducts = pages(3);
    await h.pump(tester, buildCatalogBrowser, browser(), scroll: false);
    await tester.pump();
    await tester.tap(find.text('Filter'));
    await tester.pumpAndSettle();
    expect(find.text('Dresses (3)'), findsNothing); // base category hidden
    await tester.tap(find.text('Accessories (5)'));
    await tester.pump();
    await tester.tap(find.text('Black (4)'));
    await tester.pump();
    final slider = tester.widget<RangeSlider>(find.byType(RangeSlider));
    expect((slider.min, slider.max), (14.0, 149.0));
    slider.onChanged!(const RangeValues(20.4, 99.6));
    await tester.pump();
    await tester.tap(find.text('On sale (10)'));
    await tester.pump();
    await tester.tap(find.text('4★ & up'));
    await tester.pump();
    await tester.tap(find.text('Show results (5)'));
    await tester.pumpAndSettle();
    final q = h.repo.productQueries.last;
    expect(q.category, [19]);
    expect(q.attributes, {'a2': ['v28']});
    expect((q.minPrice, q.maxPrice), (20.0, 100.0));
    expect(q.onSale, isTrue);
    expect(q.rating, 4);
    expect(find.text('5'), findsOneWidget); // badge
    final black = find.byWidgetPredicate((w) => w is PillChip && w.semanticLabel == 'Remove filter Black');
    await tester.ensureVisible(black);
    await tester.pump();
    await tester.tap(black);
    await tester.pump();
    expect(h.repo.productQueries.last.attributes, isEmpty);
    await tester.ensureVisible(find.text('Clear all'));
    await tester.pump();
    await tester.tap(find.text('Clear all'));
    await tester.pump();
    expect(h.repo.productQueries.last.category, [22]);
  });

  testWidgets('grid/list toggle and tablet columns', (tester) async {
    final h = CatalogHarness()..repo.onProducts = pages(8);
    await h.pump(tester, buildCatalogBrowser, browser(), scroll: false, size: const Size(900, 1200));
    await tester.pump();
    final ys = [for (var i = 1; i <= 4; i++) tester.getTopLeft(find.text('Product $i')).dy];
    expect(ys.toSet(), hasLength(1)); // 4 columns on a 900 dp wide screen
    await tester.tap(find.bySemanticsLabel('Show as list'));
    await tester.pump();
    expect(tester.widget<ProductCardView>(find.byType(ProductCardView).first).config.variant, 'horizontal');
    expect(find.bySemanticsLabel('Show as grid'), findsOneWidget);
  });

  testWidgets('list view draws a plain product.card template as a horizontal card (template flags kept)', (tester) async {
    final h = CatalogHarness()..repo.onProducts = pages(4);
    final n = browser(
      slots: {'item': const [Node(id: 'c', type: 'product.card', props: {'variant': 'vertical', 'showWishlist': false})]},
      slotBuilder: (scope) => Text('Template ${(scope['item'] as Map)['name']}'),
    );
    await h.pump(tester, buildCatalogBrowser, n, scroll: false);
    await tester.pump();
    expect(find.text('Template Product 1'), findsOneWidget); // grid: the template
    await tester.tap(find.bySemanticsLabel('Show as list'));
    await tester.pump();
    final card = tester.widget<ProductCardView>(find.byType(ProductCardView).first);
    expect(card.config.variant, 'horizontal');
    expect(card.config.showWishlist, isFalse);
  });

  testWidgets('custom item template from the slot', (tester) async {
    final h = CatalogHarness()..repo.onProducts = pages(2);
    final n = browser(
      slots: {'item': const [Node(id: 'c', type: 'text')]},
      slotBuilder: (scope) => Text('Custom ${(scope['item'] as Map)['name']} #${scope['index']}'),
    );
    await h.pump(tester, buildCatalogBrowser, n, scroll: false);
    await tester.pump();
    expect(find.text('Custom Product 2 #1'), findsOneWidget);
    expect(find.byType(ProductCardView), findsNothing);
  });

  group('search screen', () {
    testWidgets('suggestions are debounced; picking a product opens it', (tester) async {
      final h = CatalogHarness()..repo.onProducts = pages(3);
      h.repo.suggestions = SearchSuggestions(products: [simpleProduct(id: 36, name: 'Cotton Midi Dress')], categories: const [Term(id: 22, name: 'Dresses')], terms: const ['dress shirt']);
      await h.pump(tester, buildCatalogBrowser, browser(kind: 'search', scope: const {}), scroll: false);
      await tester.pump();
      await tester.tap(find.byType(TextField));
      await tester.enterText(find.byType(TextField), 'd');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.enterText(find.byType(TextField), 'dr');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.enterText(find.byType(TextField), 'dre');
      await tester.pump(const Duration(milliseconds: 299));
      expect(h.repo.suggestQueries, isEmpty);
      await tester.pump(const Duration(milliseconds: 2));
      await tester.pump();
      expect(h.repo.suggestQueries, ['dre']);
      expect(find.text('Search for "dre"'), findsOneWidget);
      expect(find.text('dress shirt'), findsOneWidget);
      await tester.tap(find.text('Dresses'));
      expect(h.nav.calls.last.toString(), 'openCategory(22)');
      await tester.tap(find.text('Cotton Midi Dress'));
      expect(h.nav.calls.last.toString(), 'openProduct(36)');
    });

    testWidgets('submit searches, stores a recent search and tracks the event', (tester) async {
      final h = CatalogHarness()..repo.onProducts = pages(3);
      final n = browser(kind: 'search', scope: const {});
      await h.pump(tester, buildCatalogBrowser, n, scroll: false);
      await tester.pump();
      await tester.tap(find.byType(TextField));
      await tester.enterText(find.byType(TextField), ' linen ');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
      await tester.pump();
      expect(h.repo.productQueries.last.search, 'linen');
      expect(n.tracked.single.name, 'search');
      expect(n.tracked.single.props, {'query': 'linen', 'results': 3});
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList(RecentSearches.prefsKey), ['linen']);
    });

    testWidgets('recent searches show on focus, can be reused and cleared', (tester) async {
      SharedPreferences.setMockInitialValues({RecentSearches.prefsKey: ['sneakers', 'linen dress']});
      final h = CatalogHarness()..repo.onProducts = pages(3);
      await h.pump(tester, buildCatalogBrowser, browser(kind: 'search', scope: const {}), scroll: false);
      await tester.pump();
      await tester.tap(find.byType(TextField));
      await tester.pump();
      expect(find.text('Recent searches'), findsOneWidget);
      await tester.tap(find.text('linen dress'));
      await tester.pump();
      await tester.pump();
      expect(h.repo.productQueries.last.search, 'linen dress');
      await tester.tap(find.byType(TextField));
      await tester.enterText(find.byType(TextField), '');
      await tester.pump();
      await tester.tap(find.text('Clear'));
      await tester.pump();
      await tester.pump();
      expect(find.text('Recent searches'), findsNothing);
      expect((await SharedPreferences.getInstance()).getStringList(RecentSearches.prefsKey), isNull);
    });

    testWidgets('query param pre-fills the search', (tester) async {
      final h = CatalogHarness()..repo.onProducts = pages(1);
      await h.pump(tester, buildCatalogBrowser, browser(kind: 'search', scope: const {'params.q': 'tote'}), scroll: false);
      await tester.pump();
      expect(h.repo.productQueries.single.search, 'tote');
      expect(h.repo.productQueries.single.category, isEmpty);
      expect(find.text('tote'), findsOneWidget);
    });
  });

  testWidgets('RTL + text scale 1.3 + narrow phone without overflow', (tester) async {
    final h = CatalogHarness()..repo.onProducts = pages(6);
    await h.pump(tester, buildCatalogBrowser, browser(kind: 'search', scope: const {'params.q': 'x'}), scroll: false, rtl: true, textScale: 1.3, size: const Size(320, 700));
    await tester.pump();
    stateOf(tester).applyFilters(const CatalogFilters(onSale: true, inStock: true, rating: 4));
    await tester.pump();
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.byType(Pulse), findsNothing);
  });
}
