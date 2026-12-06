// Product fixtures shaped like the live API (docs/SPEC.md §6).
import 'package:appcanvas_app/core/json.dart';
import 'package:appcanvas_app/core/models/catalog.dart';

JsonMap money(int current, {int? regular, String? range}) {
  String f(int v) => '\$${(v / 100).toStringAsFixed(2)}';
  final onSale = regular != null && regular > current;
  return {
    'current': current,
    'regular': regular ?? current,
    'sale': onSale ? current : null,
    'onSale': onSale,
    'discountPercent': onSale ? ((regular - current) * 100 ~/ regular) : 0,
    'range': null,
    'formatted': {'current': f(current), 'regular': f(regular ?? current), 'sale': onSale ? f(current) : null, 'range': range},
  };
}

JsonMap productJson({
  int id = 1,
  String name = 'Canvas Tote',
  String type = 'simple',
  JsonMap? price,
  String stock = 'instock',
  int? qty,
  bool lowStock = false,
  List<JsonMap> badges = const [],
  double rating = 4.5,
  int ratingCount = 12,
  bool requiresOptions = false,
  bool purchasable = true,
  Map<String, Object?> extra = const {},
}) =>
    {
      'id': id,
      'type': type,
      'name': name,
      'slug': name.toLowerCase().replaceAll(' ', '-'),
      'permalink': 'https://shop.example.com/product/$id/',
      'sku': 'SKU-$id',
      'price': price ?? money(2500),
      'image': null,
      'images': const [],
      'rating': {'average': rating, 'count': ratingCount},
      'badges': badges,
      'stock': {'status': stock, 'quantity': qty, 'lowStock': lowStock},
      'categories': const [
        {'id': 22, 'name': 'Dresses', 'slug': 'dresses'},
      ],
      'shortDescription': 'A customer favourite.',
      'purchasable': purchasable,
      'requiresOptions': requiresOptions,
      'brand': null,
      'isFavorite': null,
      ...extra,
    };

Product simpleProduct({int id = 1, String name = 'Canvas Tote', String stock = 'instock', int? qty, JsonMap? price, List<JsonMap> badges = const []}) =>
    Product.fromJson(productJson(id: id, name: name, stock: stock, qty: qty, price: price, badges: badges));

ProductDetail simpleDetail({int id = 1, String stock = 'instock', int? qty, int minQty = 1, int? maxQty, int stepQty = 1, bool soldIndividually = false, JsonMap? price, Map<String, Object?> extra = const {}}) =>
    ProductDetail.fromJson({
      ...productJson(id: id, stock: stock, qty: qty, price: price),
      'description': '<p>Strong cotton tote.</p>',
      'shortDescriptionHtml': '<p>A customer favourite.</p>',
      'gallery': const [],
      'attributes': const [
        {
          'id': 3,
          'name': 'Material',
          'slug': 'a3',
          'visible': true,
          'variation': false,
          'options': [
            {'id': 40, 'name': 'Cotton', 'slug': 'v40'},
          ],
        },
      ],
      'defaultAttributes': const {},
      'variationIds': const [],
      'reviews': {'average': 4.5, 'count': 12, 'distribution': {'1': 0, '2': 1, '3': 1, '4': 4, '5': 6}, 'canReview': true},
      'meta': {
        'weight': '0.4 kg',
        'dimensions': '40 × 30 × 10 cm',
        'sku': 'SKU-$id',
        'tags': [
          {'id': 5, 'name': 'summer'},
        ],
      },
      'soldIndividually': soldIndividually,
      'minQty': minQty,
      'maxQty': maxQty,
      'stepQty': stepQty,
      ...extra,
    });

/// Linen Summer Dress: size s/m/l × color black/blue. s+blue is out of stock; l has an "any colour" variation.
ProductDetail variableDetail({Map<String, String> defaults = const {}, int id = 20}) => ProductDetail.fromJson({
      ...productJson(id: id, name: 'Linen Summer Dress', type: 'variable', requiresOptions: true, price: money(4400, regular: 5900), badges: const [
        {'type': 'sale', 'label': '-25%'},
      ]),
      'description': '<p>Breezy linen.</p>',
      'gallery': const [],
      'attributes': const [
        {
          'id': 1,
          'name': 'Size',
          'slug': 'a1',
          'visible': true,
          'variation': true,
          'options': [
            {'id': 24, 'name': 'S', 'slug': 'v24'},
            {'id': 25, 'name': 'M', 'slug': 'v25'},
            {'id': 26, 'name': 'L', 'slug': 'v26'},
          ],
        },
        {
          'id': 2,
          'name': 'Color',
          'slug': 'a2',
          'visible': true,
          'variation': true,
          'options': [
            {'id': 28, 'name': 'Black', 'slug': 'v28', 'color': '#000000'},
            {'id': 31, 'name': 'Blue', 'slug': 'v31', 'color': '#2255EE'},
          ],
        },
      ],
      'defaultAttributes': defaults,
      'variationIds': const [21, 22, 23, 24, 25],
      'reviews': {'average': 4.5, 'count': 2, 'distribution': {'4': 1, '5': 1}, 'canReview': true},
      'meta': const {},
      'minQty': 1,
      'stepQty': 1,
    });

List<Variation> dressVariations() => [
      for (final j in [
        {'id': 21, 'attributes': {'a1': 'v24', 'a2': 'v28'}, 'price': money(4400, regular: 5900), 'stock': {'status': 'instock', 'quantity': 20}, 'maxQty': 20},
        {'id': 22, 'attributes': {'a1': 'v24', 'a2': 'v31'}, 'price': money(4400, regular: 5900), 'stock': {'status': 'outofstock', 'quantity': 0}},
        {'id': 23, 'attributes': {'a1': 'v25', 'a2': 'v28'}, 'price': money(4600), 'stock': {'status': 'instock', 'quantity': 3}, 'maxQty': 3},
        {'id': 24, 'attributes': {'a1': 'v25', 'a2': 'v31'}, 'price': money(4600), 'stock': {'status': 'instock', 'quantity': 8}},
        // "any colour" in L
        {'id': 25, 'attributes': {'a1': 'v26', 'a2': ''}, 'price': money(4800), 'stock': {'status': 'onbackorder', 'quantity': null}},
      ])
        Variation.fromJson(j),
    ];

JsonMap facetsJson() => {
      'price': {'min': 1400, 'max': 14900, 'unit': 'minor', 'decimals': 2},
      'categories': [
        {'id': 19, 'name': 'Accessories', 'slug': 'accessories', 'count': 5},
        {'id': 22, 'name': 'Dresses', 'slug': 'dresses', 'count': 3},
      ],
      'attributes': [
        {
          'taxonomy': 'a2',
          'name': 'Color',
          'slug': 'a2',
          'terms': [
            {'id': 28, 'name': 'Black', 'slug': 'v28', 'count': 4, 'color': '#000000'},
            {'id': 31, 'name': 'Blue', 'slug': 'v31', 'count': 4},
          ],
        },
      ],
      'onSale': 10,
      'inStock': 22,
      'ratings': [
        {'rating': 4, 'count': 12},
        {'rating': 3, 'count': 12},
      ],
    };
