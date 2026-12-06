import 'package:appcanvas_app/core/models/common.dart';
import 'package:appcanvas_app/features/catalog/blocks/browser_sheets.dart';
import 'package:appcanvas_app/features/catalog/state/browser_query.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixtures.dart';

void main() {
  group('buildProductQuery', () {
    test('defaults: base category, relevance, page size', () {
      final q = buildProductQuery(baseCategory: 22, perPage: 20, facets: true);
      expect(q.toQuery(), {'category': '22', 'facets': 1, 'page': 1, 'per_page': 20});
    });

    test('search is trimmed; empty search is omitted', () {
      expect(buildProductQuery(search: '  linen ').search, 'linen');
      expect(buildProductQuery(search: '   ').toQuery().containsKey('search'), isFalse);
    });

    test('chosen categories replace the base category; attributes/price/flags/rating', () {
      final f = const CatalogFilters()
          .toggleCategory(31)
          .toggleCategory(30)
          .toggleAttribute('a2', 'v31')
          .toggleAttribute('a2', 'v28')
          .toggleAttribute('a1', 'v25')
          .copyWith(minPrice: 20, maxPrice: 80, onSale: true, inStock: true, rating: 4);
      final q = buildProductQuery(baseCategory: 22, filters: f, sort: SortOption.priceAsc, page: 2).toQuery();
      expect(q['category'], '30,31');
      expect(q['attributes[a2]'], 'v28,v31');
      expect(q['attributes[a1]'], 'v25');
      expect(q['min_price'], 20);
      expect(q['max_price'], 80);
      expect(q['on_sale'], 1);
      expect(q['in_stock'], 1);
      expect(q['rating'], 4);
      expect(q['orderby'], 'price');
      expect(q['order'], 'asc');
      expect(q['page'], 2);
      expect(q.containsKey('facets'), isFalse);
      expect(f.count, 9);
    });

    test('sort options map to API orderby/order', () {
      final m = {for (final s in SortOption.values) s: (buildProductQuery(sort: s).orderby, buildProductQuery(sort: s).order)};
      expect(m[SortOption.relevance], (null, null));
      expect(m[SortOption.newest], ('date', 'desc'));
      expect(m[SortOption.popular], ('popularity', null));
      expect(m[SortOption.rating], ('rating', null));
      expect(m[SortOption.priceDesc], ('price-desc', null));
      expect(m[SortOption.name], ('title', 'asc'));
    });
  });

  group('filters', () {
    test('toggling removes empty attribute groups; clear helpers', () {
      final f = const CatalogFilters().toggleAttribute('a2', 'v31').toggleAttribute('a2', 'v31');
      expect(f.attributes, isEmpty);
      final p = const CatalogFilters(minPrice: 5, rating: 3).copyWith(clearPrice: true, clearRating: true);
      expect(p.isEmpty, isTrue);
    });
  });

  group('facets', () {
    test('price facet minor units become MAJOR units (floor/ceil)', () {
      final f = Facets.fromJson(facetsJson());
      expect(f.price!.min, 14);
      expect(f.price!.max, 149);
      expect(f.categories.map((c) => c.name), ['Accessories', 'Dresses']);
      expect(f.attributes.single.terms.first.color, '#000000');
      expect(f.ratings, [(4, 12), (3, 12)]);
      expect(f.onSale, 10);
    });

    test('zero-decimal currencies and odd values', () {
      expect(PriceBounds.fromJson({'min': 1999, 'max': 5000, 'unit': 'minor', 'decimals': 0})!.max, 5000);
      expect(PriceBounds.fromJson({'min': 1000, 'max': 1000, 'unit': 'minor', 'decimals': 2}), isNull);
      expect(PriceBounds.fromJson(null), isNull);
      expect(Facets.fromJson('nonsense').categories, isEmpty);
    });

    test('price label formats major units with the store currency', () {
      expect(priceLabel(const CurrencyInfo(), 14, 149), r'$14.00 – $149.00');
      expect(priceLabel(const CurrencyInfo(symbol: 'ر.س', position: 'right_space', decimals: 0), 10, 20), '10 ر.س – 20 ر.س');
    });
  });

  group('RecentSearches', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('newest first, case-insensitive de-dupe, capped', () async {
      final r = RecentSearches(max: 3);
      await r.add('Linen');
      await r.add('shoes');
      await r.add('linen');
      expect(await r.load(), ['linen', 'shoes']);
      await r.add('a');
      await r.add('b');
      expect(await r.load(), ['b', 'a', 'linen']);
      expect(await r.remove('a'), ['b', 'linen']);
      await r.add('   ');
      expect(await r.load(), hasLength(2));
      await r.clear();
      expect(await r.load(), isEmpty);
    });
  });
}
