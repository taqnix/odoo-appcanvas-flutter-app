// Pure query state of catalog.browser: sort options, filters, facets (from `facets=1`) and the ProductQuery they build.
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/features.dart';
import '../../../core/json.dart';
import '../../../core/models/catalog.dart';

enum SortOption {
  relevance('sortDefault', null, null),
  newest('sortNewest', 'date', 'desc'),
  popular('sortPopular', 'popularity', null),
  rating('sortRating', 'rating', null),
  priceAsc('sortPriceAsc', 'price', 'asc'),
  priceDesc('sortPriceDesc', 'price-desc', null),
  name('sortName', 'title', 'asc');

  const SortOption(this.labelKey, this.orderby, this.order);
  final String labelKey;
  final String? orderby;
  final String? order;
}

class FacetTerm {
  const FacetTerm({required this.id, required this.name, this.slug = '', this.count = 0, this.color});
  final int id;
  final String name;
  final String slug;
  final int count;
  final String? color;
  factory FacetTerm.fromJson(JsonMap j) => FacetTerm(id: intOf(j['id']), name: str(j['name']), slug: str(j['slug']), count: intOf(j['count']), color: strOrNull(j['color']));
}

class AttributeFacet {
  const AttributeFacet({required this.taxonomy, required this.name, this.terms = const []});
  final String taxonomy;
  final String name;
  final List<FacetTerm> terms;
}

/// Price bounds in MAJOR units (the API sends minor units + decimals).
class PriceBounds {
  const PriceBounds(this.min, this.max);
  final double min;
  final double max;
  static PriceBounds? fromJson(Object? v) {
    final j = asMap(v);
    if (j.isEmpty || j['min'] == null || j['max'] == null) return null;
    final div = str(j['unit'], 'minor') == 'minor' ? math.pow(10, intOf(j['decimals'], 2)).toDouble() : 1.0;
    final lo = (dblOf(j['min']) / div).floorToDouble();
    final hi = (dblOf(j['max']) / div).ceilToDouble();
    return hi > lo ? PriceBounds(lo, hi) : null;
  }
}

class Facets {
  const Facets({this.price, this.categories = const [], this.attributes = const [], this.onSale = 0, this.inStock = 0, this.ratings = const []});
  final PriceBounds? price;
  final List<FacetTerm> categories;
  final List<AttributeFacet> attributes;
  final int onSale;
  final int inStock;
  /// (rating, count of products rated ≥ rating)
  final List<(int, int)> ratings;
  static const empty = Facets();
  factory Facets.fromJson(Object? v) {
    final j = asMap(v);
    return Facets(
      price: PriceBounds.fromJson(j['price']),
      categories: [for (final c in asMapList(j['categories'])) FacetTerm.fromJson(c)],
      attributes: [
        for (final a in asMapList(j['attributes']))
          AttributeFacet(taxonomy: str(a['taxonomy'], str(a['slug'])), name: str(a['name']), terms: [for (final t in asMapList(a['terms'])) FacetTerm.fromJson(t)]),
      ],
      onSale: intOf(j['onSale']),
      inStock: intOf(j['inStock']),
      ratings: [for (final r in asMapList(j['ratings'])) (intOf(r['rating']), intOf(r['count']))],
    );
  }
}

class CatalogFilters {
  const CatalogFilters({this.categories = const {}, this.attributes = const {}, this.minPrice, this.maxPrice, this.inStock = false, this.onSale = false, this.rating});
  final Set<int> categories;
  /// taxonomy → term slugs
  final Map<String, Set<String>> attributes;
  final double? minPrice;
  final double? maxPrice;
  final bool inStock;
  final bool onSale;
  final int? rating;

  bool get hasPrice => minPrice != null || maxPrice != null;
  int get count => categories.length + attributes.values.fold<int>(0, (a, s) => a + s.length) + (hasPrice ? 1 : 0) + (inStock ? 1 : 0) + (onSale ? 1 : 0) + (rating != null ? 1 : 0);
  bool get isEmpty => count == 0;

  CatalogFilters copyWith({Set<int>? categories, Map<String, Set<String>>? attributes, double? minPrice, double? maxPrice, bool clearPrice = false, bool? inStock, bool? onSale, int? rating, bool clearRating = false}) => CatalogFilters(
        categories: categories ?? this.categories,
        attributes: attributes ?? this.attributes,
        minPrice: clearPrice ? null : (minPrice ?? this.minPrice),
        maxPrice: clearPrice ? null : (maxPrice ?? this.maxPrice),
        inStock: inStock ?? this.inStock,
        onSale: onSale ?? this.onSale,
        rating: clearRating ? null : (rating ?? this.rating),
      );

  CatalogFilters toggleCategory(int id) => copyWith(categories: categories.contains(id) ? ({...categories}..remove(id)) : {...categories, id});

  CatalogFilters toggleAttribute(String taxonomy, String slug) {
    final cur = {...?attributes[taxonomy]};
    cur.contains(slug) ? cur.remove(slug) : cur.add(slug);
    final next = {...attributes};
    if (cur.isEmpty) {
      next.remove(taxonomy);
    } else {
      next[taxonomy] = cur;
    }
    return copyWith(attributes: next);
  }
}

/// Builds the `GET /products` query of the browser. On a category screen, chosen subcategories replace the base category.
ProductQuery buildProductQuery({String? search, int? baseCategory, CatalogFilters filters = const CatalogFilters(), SortOption sort = SortOption.relevance, int page = 1, int perPage = 20, bool facets = false}) {
  final cats = filters.categories.isNotEmpty ? (filters.categories.toList()..sort()) : [?baseCategory];
  final q = search?.trim();
  return ProductQuery(
    search: q == null || q.isEmpty ? null : q,
    category: cats,
    attributes: {for (final e in filters.attributes.entries) if (e.value.isNotEmpty) e.key: e.value.toList()..sort()},
    minPrice: filters.minPrice,
    maxPrice: filters.maxPrice,
    onSale: filters.onSale ? true : null,
    inStock: filters.inStock ? true : null,
    rating: filters.rating,
    orderby: sort.orderby,
    order: sort.order,
    page: page,
    perPage: perPage,
    facets: facets,
  );
}

/// Recent search terms on this device (newest first).
class RecentSearches {
  RecentSearches({this.max = 8, bool Function()? enabled}) : _enabled = enabled ?? (() => true);
  final int max;
  /// release `features.searchHistory`: while it is off nothing is shown or stored, and what an earlier release stored is erased
  final bool Function() _enabled;
  static const prefsKey = 'appcanvas.catalog.recentSearches';

  Future<List<String>> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!_enabled()) {
        if (prefs.containsKey(prefsKey)) await prefs.remove(prefsKey);
        return const [];
      }
      return prefs.getStringList(prefsKey) ?? const [];
    } catch (_) {
      return const [];
    }
  }

  Future<List<String>> add(String query) async {
    if (!_enabled()) return const [];
    final q = query.trim();
    final list = [...await load()];
    if (q.isEmpty) return list;
    list.removeWhere((e) => e.toLowerCase() == q.toLowerCase());
    list.insert(0, q);
    final out = list.take(max).toList();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(prefsKey, out);
    } catch (_) {
      // storage unavailable: keep the in-memory list
    }
    return out;
  }

  Future<List<String>> remove(String query) async {
    final list = [...await load()]..remove(query);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(prefsKey, list);
    } catch (_) {
      // storage unavailable
    }
    return list;
  }

  Future<void> clear() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(prefsKey);
    } catch (_) {
      // storage unavailable
    }
  }
}

final recentSearchesProvider = Provider<RecentSearches>((ref) => RecentSearches(enabled: () => ref.read(appFeaturesProvider).searchHistory));
