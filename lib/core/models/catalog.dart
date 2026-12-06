import '../json.dart';
import 'common.dart';

class TermRef {
  const TermRef({required this.id, required this.name, this.slug = ''});
  final int id;
  final String name;
  final String slug;
  static TermRef? fromJsonOrNull(Object? v) {
    final j = asMap(v);
    return j.isEmpty ? null : TermRef(id: intOf(j['id']), name: str(j['name']), slug: str(j['slug']));
  }
}

class ProductBadge {
  const ProductBadge({required this.type, required this.label});
  /// sale | new | featured | soldout | low | custom
  final String type;
  final String label;
}

/// Product summary (list/card shape). `raw` is the original JSON, used for {{expression}} scopes.
class Product {
  const Product({
    required this.id, required this.type, required this.name, this.slug = '', this.permalink = '', this.sku = '', this.price = Money.zero, this.image, this.images = const [],
    this.ratingAverage = 0, this.ratingCount = 0, this.badges = const [], this.stockStatus = 'instock', this.stockQuantity, this.lowStock = false, this.categories = const [],
    this.shortDescription = '', this.purchasable = true, this.requiresOptions = false, this.brand, this.isFavorite, this.raw = const {},
  });
  final int id;
  /// simple | variable | grouped | external | …
  final String type;
  final String name;
  final String slug;
  final String permalink;
  final String sku;
  final Money price;
  final Img? image;
  final List<Img> images;
  final double ratingAverage;
  final int ratingCount;
  final List<ProductBadge> badges;
  final String stockStatus;
  final int? stockQuantity;
  final bool lowStock;
  final List<TermRef> categories;
  final String shortDescription;
  final bool purchasable;
  /// true → must open the product page to choose options (variable/grouped).
  final bool requiresOptions;
  final TermRef? brand;
  /// null = unknown (guest). Wishlist state lives in `wishlistProvider`; prefer that.
  final bool? isFavorite;
  final JsonMap raw;

  bool get inStock => stockStatus != 'outofstock';
  bool get isVariable => type == 'variable';

  factory Product.fromJson(JsonMap j) {
    final r = asMap(j['rating']);
    final s = asMap(j['stock']);
    return Product(
      id: intOf(j['id']), type: str(j['type'], 'simple'), name: str(j['name']), slug: str(j['slug']), permalink: str(j['permalink']), sku: str(j['sku']),
      price: Money.fromJson(j['price']), image: Img.fromJsonOrNull(j['image']), images: Img.listFrom(j['images']),
      ratingAverage: dblOf(r['average']), ratingCount: intOf(r['count']),
      badges: [for (final b in asMapList(j['badges'])) ProductBadge(type: str(b['type']), label: str(b['label']))],
      stockStatus: str(s['status'], 'instock'), stockQuantity: intOrNull(s['quantity']), lowStock: boolOf(s['lowStock']),
      categories: [for (final c in asMapList(j['categories'])) TermRef(id: intOf(c['id']), name: str(c['name']), slug: str(c['slug']))],
      shortDescription: str(j['shortDescription']), purchasable: boolOf(j['purchasable'], true), requiresOptions: boolOf(j['requiresOptions']),
      brand: TermRef.fromJsonOrNull(j['brand']), isFavorite: j['isFavorite'] is bool ? j['isFavorite'] as bool : null, raw: j,
    );
  }
}

class AttributeOption {
  const AttributeOption({required this.id, required this.name, required this.slug, this.color, this.image});
  final int id;
  final String name;
  final String slug;
  final String? color;
  final Img? image;
}

class ProductAttribute {
  const ProductAttribute({required this.id, required this.name, required this.slug, this.options = const [], this.visible = true, this.variation = false});
  final int id;
  final String name;
  /// Opaque attribute slug, e.g. `a12` (also the key used in `Variation.attributes`); never parse it
  final String slug;
  final List<AttributeOption> options;
  final bool visible;
  /// true → customer must pick a value to resolve a variation
  final bool variation;
}

class Variation {
  const Variation({required this.id, required this.attributes, required this.price, this.image, this.stockStatus = 'instock', this.stockQuantity, this.sku = '', this.purchasable = true, this.minQty, this.maxQty, this.raw = const {}});
  final int id;
  /// attribute slug → option slug (empty value = "any")
  final Map<String, String> attributes;
  final Money price;
  final Img? image;
  final String stockStatus;
  final int? stockQuantity;
  final String sku;
  final bool purchasable;
  final int? minQty;
  final int? maxQty;
  final JsonMap raw;
  bool get inStock => stockStatus != 'outofstock';
  factory Variation.fromJson(JsonMap j) {
    final s = asMap(j['stock']);
    return Variation(id: intOf(j['id']), attributes: strMap(j['attributes']), price: Money.fromJson(j['price']), image: Img.fromJsonOrNull(j['image']), stockStatus: str(s['status'], 'instock'), stockQuantity: intOrNull(s['quantity']), sku: str(j['sku']), purchasable: boolOf(j['purchasable'], true), minQty: intOrNull(j['minQty']), maxQty: intOrNull(j['maxQty']), raw: j);
  }
}

class ReviewSummary {
  const ReviewSummary({this.average = 0, this.count = 0, this.distribution = const {}, this.canReview = false});
  final double average;
  final int count;
  /// star (1..5) → count
  final Map<int, int> distribution;
  final bool canReview;
  factory ReviewSummary.fromJson(Object? v) {
    final j = asMap(v);
    return ReviewSummary(average: dblOf(j['average']), count: intOf(j['count']), distribution: {for (final e in asMap(j['distribution']).entries) intOf(e.key): intOf(e.value)}, canReview: boolOf(j['canReview']));
  }
}

class ProductDetail extends Product {
  const ProductDetail({
    required super.id, required super.type, required super.name, super.slug, super.permalink, super.sku, super.price, super.image, super.images, super.ratingAverage, super.ratingCount,
    super.badges, super.stockStatus, super.stockQuantity, super.lowStock, super.categories, super.shortDescription, super.purchasable, super.requiresOptions, super.brand, super.isFavorite, super.raw,
    this.description = '', this.shortDescriptionHtml = '', this.gallery = const [], this.attributes = const [], this.defaultAttributes = const {}, this.variationIds = const [],
    this.related = const [], this.upsells = const [], this.crossSells = const [], this.reviews = const ReviewSummary(), this.meta = const {}, this.soldIndividually = false,
    this.minQty = 1, this.maxQty, this.stepQty = 1, this.externalUrl, this.buttonText, this.groupedChildren = const [], this.videoUrl,
  });
  /// Sanitised HTML.
  final String description;
  final String shortDescriptionHtml;
  final List<Img> gallery;
  final List<ProductAttribute> attributes;
  final Map<String, String> defaultAttributes;
  final List<int> variationIds;
  final List<Product> related;
  final List<Product> upsells;
  final List<Product> crossSells;
  final ReviewSummary reviews;
  /// weight, dimensions, sku, tags …
  final JsonMap meta;
  final bool soldIndividually;
  final int minQty;
  final int? maxQty;
  final int stepQty;
  final String? externalUrl;
  final String? buttonText;
  final List<Product> groupedChildren;
  final String? videoUrl;

  factory ProductDetail.fromJson(JsonMap j) {
    final p = Product.fromJson(j);
    List<Product> prods(Object? v) => [for (final e in asMapList(v)) Product.fromJson(e)];
    return ProductDetail(
      id: p.id, type: p.type, name: p.name, slug: p.slug, permalink: p.permalink, sku: p.sku, price: p.price, image: p.image, images: p.images, ratingAverage: p.ratingAverage, ratingCount: p.ratingCount,
      badges: p.badges, stockStatus: p.stockStatus, stockQuantity: p.stockQuantity, lowStock: p.lowStock, categories: p.categories, shortDescription: p.shortDescription, purchasable: p.purchasable,
      requiresOptions: p.requiresOptions, brand: p.brand, isFavorite: p.isFavorite, raw: j,
      description: str(j['description']), shortDescriptionHtml: str(j['shortDescriptionHtml']), gallery: Img.listFrom(j['gallery']),
      attributes: [
        for (final a in asMapList(j['attributes']))
          ProductAttribute(
            id: intOf(a['id']), name: str(a['name']), slug: str(a['slug']), visible: boolOf(a['visible'], true), variation: boolOf(a['variation']),
            options: [for (final o in asMapList(a['options'])) AttributeOption(id: intOf(o['id']), name: str(o['name']), slug: str(o['slug']), color: strOrNull(o['color']), image: Img.fromJsonOrNull(o['image']))],
          ),
      ],
      defaultAttributes: strMap(j['defaultAttributes']), variationIds: [for (final e in asList<Object?>(j['variationIds'])) intOf(e)],
      related: prods(j['related']), upsells: prods(j['upsells']), crossSells: prods(j['crossSells']), reviews: ReviewSummary.fromJson(j['reviews']), meta: asMap(j['meta']),
      soldIndividually: boolOf(j['soldIndividually']), minQty: intOf(j['minQty'], 1), maxQty: intOrNull(j['maxQty']), stepQty: intOf(j['stepQty'], 1),
      externalUrl: strOrNull(j['externalUrl']), buttonText: strOrNull(j['buttonText']), groupedChildren: prods(j['groupedChildren']), videoUrl: strOrNull(j['videoUrl']),
    );
  }
}

/// Category / brand / tag.
class Term {
  const Term({required this.id, required this.name, this.slug = '', this.taxonomy = 'product_cat', this.parent = 0, this.count = 0, this.image, this.description = '', this.children = const [], this.raw = const {}});
  final int id;
  final String name;
  final String slug;
  final String taxonomy;
  final int parent;
  final int count;
  final Img? image;
  final String description;
  final List<Term> children;
  final JsonMap raw;
  factory Term.fromJson(JsonMap j) => Term(id: intOf(j['id']), name: str(j['name']), slug: str(j['slug']), taxonomy: str(j['taxonomy'], 'product_cat'), parent: intOf(j['parent']), count: intOf(j['count']), image: Img.fromJsonOrNull(j['image']), description: str(j['description']), children: [for (final c in asMapList(j['children'])) Term.fromJson(c)], raw: j);
}

class Review {
  const Review({required this.id, this.productId = 0, this.author = '', this.avatar, this.rating = 0, this.content = '', this.date, this.verified = false, this.photos = const [], this.raw = const {}});
  final int id;
  final int productId;
  final String author;
  final String? avatar;
  final int rating;
  final String content;
  final DateTime? date;
  final bool verified;
  final List<Img> photos;
  final JsonMap raw;
  factory Review.fromJson(JsonMap j) => Review(id: intOf(j['id']), productId: intOf(j['productId']), author: str(j['author']), avatar: strOrNull(j['avatar']), rating: intOf(j['rating']), content: str(j['content']), date: dateOf(j['date']), verified: boolOf(j['verified']), photos: Img.listFrom(j['photos']), raw: j);
}

/// Query for `GET /products` (see SPEC §6). Null/empty values are omitted by [toQuery].
class ProductQuery {
  const ProductQuery({this.search, this.category = const [], this.tag = const [], this.brand = const [], this.attributes = const {}, this.minPrice, this.maxPrice, this.onSale, this.featured, this.inStock, this.rating, this.orderby, this.order, this.page = 1, this.perPage = 12, this.include = const [], this.facets = false});
  final String? search;
  final List<int> category;
  final List<int> tag;
  final List<int> brand;
  /// attribute key (the facet's `taxonomy`, e.g. `a12`) → option slugs (e.g. `v34`)
  final Map<String, List<String>> attributes;
  /// MAJOR currency units (e.g. 19.99), see SPEC §6
  final double? minPrice;
  final double? maxPrice;
  final bool? onSale;
  final bool? featured;
  final bool? inStock;
  final int? rating;
  /// date | popularity | rating | price | price-desc | title | menu_order | rand
  final String? orderby;
  final String? order;
  final int page;
  final int perPage;
  final List<int> include;
  final bool facets;

  ProductQuery copyWith({String? search, List<int>? category, List<int>? tag, List<int>? brand, Map<String, List<String>>? attributes, double? minPrice, double? maxPrice, bool? onSale, bool? featured, bool? inStock, int? rating, String? orderby, String? order, int? page, int? perPage, List<int>? include, bool? facets, bool clearPrice = false}) => ProductQuery(
        search: search ?? this.search, category: category ?? this.category, tag: tag ?? this.tag, brand: brand ?? this.brand, attributes: attributes ?? this.attributes,
        minPrice: clearPrice ? null : (minPrice ?? this.minPrice), maxPrice: clearPrice ? null : (maxPrice ?? this.maxPrice), onSale: onSale ?? this.onSale, featured: featured ?? this.featured,
        inStock: inStock ?? this.inStock, rating: rating ?? this.rating, orderby: orderby ?? this.orderby, order: order ?? this.order, page: page ?? this.page, perPage: perPage ?? this.perPage, include: include ?? this.include, facets: facets ?? this.facets);

  Map<String, dynamic> toQuery() => {
        if (search != null && search!.isNotEmpty) 'search': search,
        if (category.isNotEmpty) 'category': category.join(','),
        if (tag.isNotEmpty) 'tag': tag.join(','),
        if (brand.isNotEmpty) 'brand': brand.join(','),
        for (final e in attributes.entries) if (e.value.isNotEmpty) 'attributes[${e.key}]': e.value.join(','),
        if (minPrice != null) 'min_price': minPrice,
        if (maxPrice != null) 'max_price': maxPrice,
        if (onSale == true) 'on_sale': 1,
        if (featured == true) 'featured': 1,
        if (inStock == true) 'in_stock': 1,
        if (rating != null) 'rating': rating,
        if (orderby != null) 'orderby': orderby,
        if (order != null) 'order': order,
        if (include.isNotEmpty) 'include': include.join(','),
        if (facets) 'facets': 1,
        'page': page,
        'per_page': perPage,
      };
}
