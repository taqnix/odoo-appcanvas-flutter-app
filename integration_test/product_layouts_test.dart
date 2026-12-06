// Visual QA of the product detail page layouts (docs/PRODUCT_LAYOUTS.md) on a simulator: five product screens built from the new blocks —
//   marketplace      rail gallery, stacked price + pill, segmented options + size guide, info rows list, pinned tabs bar with a reviews
//                    carousel, related products, buy bar (price + add to cart)
//   peek & buy bar   peek gallery, price pill, swatches with the chosen label, info chips, accordion details, reviews list, related,
//                    quantity + add to cart bar
//   parallax sheet   transparent solidifying app bar with round buttons, parallax gallery with a curved bottom edge, option cards,
//                    reviews carousel
//   editorial mosaic mosaic gallery, large title, swatches + chips with a size guide, info grid, description, "Complete the look" rail
//   compact quick buy compact contain gallery, inline price with stock, short description, info chips, quantity stepper + add to cart bar
// each scrolled to the top / middle / bottom (the parallax page also with the app bar half way through its fade), in English, Arabic (RTL),
// dark mode and with large text.
//
//   python3 -m http.server 8765 --directory <dir with d1..d6.jpg>      (the product photos: crops of the fashion demo pack, see below)
//   tool/e2e/capture.sh <udid> build/pl_shots integration_test/product_layouts_test.dart
//
// The release is the Odoo dev site's bootstrap document with five extra screens (rewritten in the HTTP adapter); the product (id 701:
// 6 pictures of three shapes, Color x Size variations with prices and pictures, reviews) and its related products are answered here, so
// nothing is changed on the site. The pictures are the fashion demo pack the addon ships (served by the dev site) and square / portrait /
// landscape crops of it served by `python3 -m http.server 8765` (`_crops`). Needs the Odoo dev site (docs/FLUTTER_BUILD.md). Places no orders.
import 'dart:convert';
import 'dart:typed_data';

import 'package:appcanvas_app/app/app.dart';
import 'package:appcanvas_app/core/providers.dart';
import 'package:appcanvas_app/engine/release/release_disk.dart';
import 'package:appcanvas_app/engine/release/release_store.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'support/e2e.dart';

const _demo = 'http://localhost:8071/taqnix_appcanvas/static/demo/fashion/images/';

/// Crops of the dress photos (square / portrait / landscape) served by a throw-away `python3 -m http.server 8765`.
const _crops = 'http://localhost:8765/';

const _pid = 701;

Map<String, Object?> _l(String en, String ar) => {'en': en, 'ar': ar};

// ---------------------------------------------------------------------------------------------------------------- the fake product
Map<String, Object?> _img(int id, String url, {int w = 800, int h = 800, String alt = 'Linen Summer Dress'}) => {
      'id': id,
      'url': url,
      'w': w,
      'h': h,
      'alt': alt,
      'sizes': {'thumb': url, 'medium': url, 'large': url},
    };

/// The six pictures of the gallery: square, square, portrait 4:5, landscape 3:2, square detail, portrait 3:4.
List<Map<String, Object?>> _gallery() => [
      _img(901, '${_crops}d1.jpg'),
      _img(902, '${_crops}d2.jpg'),
      _img(903, '${_crops}d3.jpg', w: 640, h: 800),
      _img(904, '${_crops}d4.jpg', w: 800, h: 533),
      _img(905, '${_crops}d5.jpg', w: 520, h: 520),
      _img(906, '${_crops}d6.jpg', w: 600, h: 800),
    ];

String _fmt(int minor) => '\$${(minor ~/ 100)}.${(minor % 100).toString().padLeft(2, '0')}';

Map<String, Object?> _money(int current, {int? regular}) {
  final sale = regular != null && regular > current;
  return {
    'current': current,
    'regular': regular ?? current,
    'sale': sale ? current : null,
    'onSale': sale,
    'discountPercent': sale ? ((regular - current) * 100 / regular).round() : 0,
    'range': null,
    'formatted': {'current': _fmt(current), 'regular': _fmt(regular ?? current), 'sale': sale ? _fmt(current) : null, 'range': null},
  };
}

const _colors = [('black', 'Black', '#1B1B1D', 4400, 5900, 'd1'), ('blue', 'Blue', '#2F5FA8', 4400, 5900, 'd2'), ('sand', 'Sand', '#D8C3A5', 4900, 6400, 'd5')];
const _sizes = ['XS', 'S', 'M', 'L', 'XL'];

/// Variations: 3 colours x 5 sizes; XL costs $4 more, Black XS and Blue XL are sold out.
List<Map<String, Object?>> _variations() {
  var id = 7100;
  return [
    for (final c in _colors)
      for (final (i, s) in _sizes.indexed)
        {
          'id': id++,
          'attributes': {'a2': c.$1, 'a1': s.toLowerCase()},
          'price': _money(c.$4 + (s == 'XL' ? 400 : 0), regular: c.$5 + (s == 'XL' ? 400 : 0)),
          'image': _img(920 + i + _colors.indexOf(c) * 10, '$_crops${c.$6}.jpg', alt: 'Linen Summer Dress ${c.$2}'),
          'stock': {'status': (c.$1 == 'black' && s == 'XS') || (c.$1 == 'blue' && s == 'XL') ? 'outofstock' : 'instock', 'quantity': 12},
          'sku': 'LSD-${c.$1.toUpperCase()}-$s',
          'purchasable': true,
          'minQty': 1,
          'maxQty': 12,
        },
  ];
}

Map<String, Object?> _related(int id, String name, String file, int price, {int? regular}) => {
      'id': id,
      'type': 'simple',
      'name': name,
      'slug': name.toLowerCase().replaceAll(' ', '-'),
      'permalink': 'http://localhost:8071/shop/${name.toLowerCase().replaceAll(' ', '-')}/',
      'sku': 'REL-$id',
      'price': _money(price, regular: regular),
      'image': _img(id, '$_demo$file.webp', alt: name),
      'images': [_img(id, '$_demo$file.webp', alt: name)],
      'rating': {'average': 4.5, 'count': 18},
      'badges': <Object?>[],
      'stock': {'status': 'instock', 'quantity': null, 'lowStock': false},
      'categories': [
        {'id': 17, 'name': 'Women', 'slug': 'women'},
      ],
      'shortDescription': 'A customer favourite.',
      'purchasable': true,
      'requiresOptions': false,
      'brand': null,
      'isFavorite': null,
    };

List<Map<String, Object?>> _relatedProducts() => [
      _related(801, 'Oxford Button-Down Shirt', 'oxford-button-down-shirt', 3900),
      _related(802, 'Denim Trucker Jacket', 'denim-trucker-jacket', 6900, regular: 8900),
      _related(803, 'Leather Crossbody Bag', 'leather-crossbody-bag', 5400),
      _related(804, 'Merino Wool Scarf', 'merino-wool-winter-scarf', 2900),
      _related(805, 'Ribbed Knit Beanie', 'ribbed-knit-beanie', 1900),
    ];

Map<String, Object?> _product() {
  final gallery = _gallery();
  return {
    'id': _pid,
    'type': 'variable',
    'name': 'Linen Summer Dress',
    'slug': 'linen-summer-dress',
    'permalink': 'http://localhost:8071/shop/linen-summer-dress/',
    'sku': 'LSD-100',
    'price': _money(4400, regular: 5900),
    'image': gallery.first,
    'images': gallery,
    'rating': {'average': 4.6, 'count': 128},
    'badges': [
      {'type': 'sale', 'label': '-25%'},
    ],
    'stock': {'status': 'instock', 'quantity': null, 'lowStock': false},
    'categories': [
      {'id': 17, 'name': 'Women', 'slug': 'women'},
    ],
    'shortDescription': 'Breezy European linen with a relaxed A-line cut. Cool on the warmest days.',
    'purchasable': true,
    'requiresOptions': true,
    'brand': null,
    'isFavorite': null,
    'description': '<p>A summer staple cut from washed European linen. The relaxed A-line silhouette skims the body, the side pockets are deep enough for a phone, '
        'and the fabric softens with every wash.</p><ul><li>100% European flax linen</li><li>Side pockets, concealed zip</li><li>Machine washable at 30&deg;C</li></ul>'
        '<p>Model is 1.76 m tall and wears size S.</p>',
    'shortDescriptionHtml': '<p>Breezy European linen with a relaxed A-line cut.</p>',
    'gallery': gallery,
    'attributes': [
      {
        'id': 2,
        'name': 'Color',
        'slug': 'a2',
        'visible': true,
        'variation': true,
        'options': [
          for (final (i, c) in _colors.indexed) {'id': 30 + i, 'name': c.$2, 'slug': c.$1, 'color': c.$3},
        ],
      },
      {
        'id': 1,
        'name': 'Size',
        'slug': 'a1',
        'visible': true,
        'variation': true,
        'options': [
          for (final (i, s) in _sizes.indexed) {'id': 20 + i, 'name': s, 'slug': s.toLowerCase()},
        ],
      },
      {
        'id': 3,
        'name': 'Material',
        'slug': 'a3',
        'visible': true,
        'variation': false,
        'options': [
          {'id': 40, 'name': 'Linen', 'slug': 'linen'},
        ],
      },
      {
        'id': 4,
        'name': 'Care',
        'slug': 'a4',
        'visible': true,
        'variation': false,
        'options': [
          {'id': 41, 'name': 'Machine wash 30°C', 'slug': 'wash'},
        ],
      },
    ],
    'defaultAttributes': {'a2': 'v28', 'a1': 'v25'},
    'variationIds': [for (var i = 0; i < 15; i++) 7100 + i],
    'related': _relatedProducts(),
    'upsells': <Object?>[],
    'crossSells': <Object?>[],
    'reviews': {
      'average': 4.6,
      'count': 128,
      'distribution': {'1': 2, '2': 3, '3': 9, '4': 34, '5': 80},
      'canReview': true,
    },
    'meta': {'weight': '0.45 kg', 'dimensions': '70 x 40 x 3 cm', 'sku': 'LSD-100', 'tags': <Object?>[]},
    'soldIndividually': false,
    'minQty': 1,
    'maxQty': null,
    'stepQty': 1,
  };
}

List<Map<String, Object?>> _reviews() => [
      for (final r in [
        ('Maya R.', 5, 'Fits perfectly and the linen is so soft. I bought a second colour the same week. The length is great on me at 1.65 m and it does not wrinkle as much as I feared.', true, 2),
        ('Sofia L.', 5, 'Lovely dress, worth every penny.', true, 6),
        ('Noor A.', 4, 'Beautiful fabric and colour. Runs slightly large, so I would size down if you are between sizes.', false, 12),
        ('Hannah B.', 5, 'Wore it all weekend in the heat and stayed cool. The pockets are a real bonus and it survived the washing machine without any shrinking.', true, 20),
        ('Lina K.', 3, 'Nice but the hem was uneven on mine.', true, 31),
        ('Emma W.', 5, 'Exactly as pictured. Quick delivery too.', false, 44),
      ].indexed)
        {
          'id': 5000 + r.$1,
          'productId': _pid,
          'author': r.$2.$1,
          'avatar': null,
          'rating': r.$2.$2,
          'content': r.$2.$3,
          'date': DateTime.now().subtract(Duration(days: r.$2.$5)).toIso8601String(),
          'verified': r.$2.$4,
          'photos': <Object?>[],
        },
    ];

// ---------------------------------------------------------------------------------------------------------------- screen parts
Map<String, Object?> _text(String id, Object text, {String variant = 'body', String? color, String? weight, Map<String, Object?> style = const {}}) => {
      'id': id,
      'type': 'text',
      'props': {'text': text, 'variant': variant, 'color': ?color, 'weight': ?weight},
      if (style.isNotEmpty) 'style': style,
    };

Map<String, Object?> _column(String id, List<Map<String, Object?>> children, {double gap = 12, Map<String, Object?> style = const {}}) => {
      'id': id,
      'type': 'column',
      'props': {'gap': gap},
      if (style.isNotEmpty) 'style': style,
      'children': children,
    };

Map<String, Object?> _block(String id, String type, [Map<String, Object?> props = const {}, Map<String, Object?> style = const {}]) => {
      'id': id,
      'type': type,
      if (props.isNotEmpty) 'props': props,
      if (style.isNotEmpty) 'style': style,
    };

Map<String, Object?> _pad({double start = 16, double end = 16, double top = 0, double bottom = 0}) => {'start': start, 'end': end, 'top': top, 'bottom': bottom};

Map<String, Object?> _infoRows(String id, {String layout = 'list', String iconStyle = 'circle', Map<String, Object?> style = const {}}) => _block(
      id,
      'info.rows',
      {
        'layout': layout,
        'iconStyle': iconStyle,
        'columns': 2,
        'items': [
          {'id': 'd', 'icon': 'local_shipping', 'title': _l('Free delivery over \$50', 'توصيل مجاني فوق 50\$'), 'subtitle': _l('Arrives in 2-4 days', 'يصل خلال 2-4 أيام')},
          {'id': 'r', 'icon': 'autorenew', 'title': _l('Free 30-day returns', 'إرجاع مجاني خلال 30 يومًا'), 'subtitle': _l('No questions asked', 'بدون أسئلة'), 'action': {'type': 'toast', 'text': _l('Returns policy', 'سياسة الإرجاع')}},
          {'id': 's', 'icon': 'verified_user', 'title': _l('Secure checkout', 'دفع آمن'), 'subtitle': _l('Your payment details stay private', 'بياناتك محمية')},
        ],
      },
      style,
    );

Map<String, Object?> _guide() => {'type': 'toast', 'text': _l('Size guide opens here', 'يفتح دليل المقاسات هنا'), 'tone': 'success'};

Map<String, Object?> _relatedList(String id, {String layout = 'carousel', int columns = 2}) => _block(id, 'product.list', {
      'source': {
        'kind': 'products',
        'query': {'related': true, 'limit': 5},
      },
      'layout': layout,
      'columns': columns,
      'itemWidth': 150,
      'gap': 12,
      'maxItems': 5,
    }, {'padding': _pad(end: 16)});

Map<String, Object?> _buyBar(String id, {bool quantity = false, bool price = true}) => {
      'id': id,
      'type': 'row',
      'props': {'gap': 12, 'crossAlign': 'center'},
      'style': {'padding': {'start': 16, 'end': 16, 'top': 10, 'bottom': 10}},
      'children': [
        if (price) _block('$id-price', 'product.price', {'size': 'md', 'savings': 'none', 'showRegular': false}),
        if (quantity) _block('$id-qty', 'product.quantity', {'variant': 'compact'}),
        _block('$id-add', 'product.addToCart', {'size': 'md', 'fullWidth': true}, {'flex': 1}),
      ],
    };

Map<String, Object?> _screen(
  String slug,
  List<Map<String, Object?>> body, {
  Map<String, Object?> appBar = const {'mode': 'default'},
  Map<String, Object?>? bottom,
  bool edgeToEdge = false,
}) =>
    {
      'slug': slug,
      'kind': 'product',
      'etag': 'pl-walk-1',
      'title': _l('Product', 'المنتج'),
      'engine': 1,
      'appBar': appBar,
      if (edgeToEdge) 'edgeToEdge': true,
      'scroll': 'vertical',
      'pullToRefresh': false,
      'params': [
        {'name': 'id', 'type': 'int', 'required': true},
      ],
      'meta': {'variantOf': 'product'},
      'regions': {
        'body': {'id': 'body', 'type': 'region', 'children': body},
        'bottom': ?bottom,
      },
    };

Map<String, Object?> _cartAction() => {'id': 'cart', 'icon': 'shopping_bag', 'badge': 'cart', 'action': {'type': 'openCart'}};
Map<String, Object?> _heartAction() => {'id': 'fav', 'icon': 'favorite_border', 'action': {'type': 'toast', 'text': _l('Saved to your wishlist', 'تمت الإضافة إلى المفضلة')}};

/// 1. Marketplace: rail gallery, stacked price + pill, segmented options + size guide, info rows, pinned tabs, related, buy bar.
Map<String, Object?> _marketplace() => _screen(
      'pdp-marketplace',
      [
        _block('g', 'product.gallery', {'layout': 'rail', 'aspectRatio': 0.85, 'gap': 8}, {'padding': _pad(start: 12, end: 12, top: 12)}),
        _column('info', [
          _block('t', 'product.title', {'variant': 'headline'}),
          _block('rt', 'product.rating', {'size': 16}),
          _block('pr', 'product.price', {'layout': 'stacked', 'savingsStyle': 'pill', 'savings': 'percent', 'size': 'lg'}),
          _block('v', 'product.variations', {'variant': 'segmented', 'showSelectedLabel': true, 'guideLabel': _l('Size guide', 'دليل المقاسات'), 'guideAction': _guide()}),
          _infoRows('ir'),
        ], gap: 14, style: {'padding': _pad(top: 14, bottom: 8)}),
        {
          'id': 'tabs',
          'type': 'tabs',
          'props': {'variant': 'underline', 'stickyBar': true},
          'style': {'margin': {'top': 8}},
          'children': [
            {
              'id': 'tp1',
              'type': 'tab.panel',
              'props': {'label': _l('Description', 'الوصف')},
              'children': [
                _block('desc', 'product.description', {'collapsedHeight': 140}, {'padding': _pad(top: 16, bottom: 8)}),
              ],
            },
            {
              'id': 'tp2',
              'type': 'tab.panel',
              'props': {'label': _l('Specs', 'المواصفات')},
              'children': [
                _block('attrs', 'product.attributes', {'variant': 'table'}, {'padding': _pad(top: 16, bottom: 8)}),
              ],
            },
            {
              'id': 'tp3',
              'type': 'tab.panel',
              'props': {'label': _l('Reviews', 'التقييمات')},
              'children': [
                _block('rev', 'product.reviews', {'layout': 'carousel', 'limit': 6, 'allowWrite': false}, {'padding': _pad(top: 16, bottom: 8)}),
              ],
            },
          ],
        },
        _text('rel-h', _l('You may also like', 'قد يعجبك أيضًا'), variant: 'title', style: {'padding': _pad(top: 20, bottom: 8)}),
        _relatedList('rel'),
        _block('end-space', 'spacer', {'size': 24}),
      ],
      appBar: {
        'mode': 'default',
        'title': _l('Product', 'المنتج'),
        'actions': [_heartAction(), _cartAction()],
      },
      bottom: _buyBar('bar1'),
    );

/// 2. Peek & buy bar.
Map<String, Object?> _peek() => _screen(
      'pdp-peek',
      [
        _block('g', 'product.gallery', {'layout': 'peek', 'aspectRatio': 0.95, 'gap': 8, 'indicator': 'dots'}, {'padding': _pad(start: 12, end: 0, top: 12)}),
        _column('info', [
          _block('t', 'product.title', {'variant': 'headline'}),
          _block('pr', 'product.price', {'savingsStyle': 'pill', 'savings': 'percent', 'size': 'lg'}),
          _block('v', 'product.variations', {'variant': 'swatches', 'showSelectedLabel': true}),
          _infoRows('ir', layout: 'chips'),
          {
            'id': 'acc',
            'type': 'accordion',
            'props': {'variant': 'divided'},
            'children': [
              {
                'id': 'a1',
                'type': 'accordion.item',
                'props': {'title': _l('Description', 'الوصف'), 'initiallyOpen': true},
                'children': [_block('desc', 'product.description', {'collapsedHeight': 0})],
              },
              {
                'id': 'a2',
                'type': 'accordion.item',
                'props': {'title': _l('Specs', 'المواصفات')},
                'children': [_block('attrs', 'product.attributes', {'variant': 'table'})],
              },
              {
                'id': 'a3',
                'type': 'accordion.item',
                'props': {'title': _l('Delivery', 'التوصيل')},
                'children': [_text('del', _l('Ships within 24 hours. Free delivery over \$50.', 'يُشحن خلال 24 ساعة. توصيل مجاني فوق 50\$.'))],
              },
            ],
          },
          _block('rev', 'product.reviews', {'layout': 'list', 'limit': 3, 'allowWrite': false}),
          _text('rel-h', _l('You may also like', 'قد يعجبك أيضًا'), variant: 'title', style: {'padding': _pad(start: 0, end: 0, top: 8)}),
        ], gap: 16, style: {'padding': _pad(top: 14, bottom: 4)}),
        _relatedList('rel'),
        _block('end-space', 'spacer', {'size': 24}),
      ],
      appBar: {
        'mode': 'default',
        'title': _l('Product', 'المنتج'),
        'actions': [_cartAction()],
      },
      bottom: _buyBar('bar2', quantity: true, price: false),
    );

/// 3. Parallax sheet: transparent solidifying bar with round buttons, parallax gallery with a curved bottom edge, option cards, reviews carousel.
Map<String, Object?> _parallax() => _screen(
      'pdp-parallax',
      [
        _block(
          'g',
          'product.gallery',
          {'layout': 'carousel', 'aspectRatio': 0.9, 'indicator': 'dots', 'parallax': true, 'zoom': false},
          {
            'edge': {
              'bottom': {'shape': 'curve', 'size': 28},
            },
          },
        ),
        _column('info', [
          _block('t', 'product.title', {'variant': 'headline'}),
          _block('pr', 'product.price', {'layout': 'inline', 'savingsStyle': 'pill', 'savings': 'percent', 'size': 'lg'}),
          _block('v', 'product.variations', {'variant': 'cards', 'showSelectedLabel': true, 'guideLabel': _l('Size guide', 'دليل المقاسات'), 'guideAction': _guide()}),
          _text('desc-h', _l('Details', 'التفاصيل'), variant: 'title', style: {'padding': _pad(start: 0, end: 0, top: 6)}),
          _block('sd', 'product.shortDescription', {}),
          _block('rev', 'product.reviews', {'layout': 'carousel', 'limit': 6, 'allowWrite': false}),
          _block('end-space', 'spacer', {'size': 24}),
        ], gap: 16, style: {'padding': _pad(top: 6, bottom: 8)}),
      ],
      appBar: {
        'mode': 'transparent',
        'scrollEffect': 'solidify',
        'buttonStyle': 'circle',
        'actions': [_heartAction(), _cartAction()],
      },
      bottom: _buyBar('bar3'),
    );

/// 4. Editorial mosaic.
Map<String, Object?> _editorial() => _screen(
      'pdp-editorial',
      [
        _block('g', 'product.gallery', {'layout': 'mosaic', 'aspectRatio': 0.9, 'gap': 4}, {'padding': _pad(start: 4, end: 4, top: 4)}),
        _column('info', [
          _block('t', 'product.title', {'variant': 'displayMedium'}),
          _block('pr', 'product.price', {'savings': 'amount', 'savingsStyle': 'text', 'size': 'lg'}),
          _block('v', 'product.variations', {'variant': 'swatches', 'showSelectedLabel': true, 'guideLabel': _l('Size guide', 'دليل المقاسات'), 'guideAction': _guide()}),
          _infoRows('ir', layout: 'grid', iconStyle: 'rounded'),
          _block('desc', 'product.description', {'collapsedHeight': 120}),
          _text('look-h', _l('Complete the look', 'أكمل الإطلالة'), variant: 'title', style: {'padding': _pad(start: 0, end: 0, top: 8)}),
        ], gap: 18, style: {'padding': _pad(top: 18, bottom: 4)}),
        _relatedList('rel'),
        _block('end-space', 'spacer', {'size': 24}),
      ],
      appBar: {
        'mode': 'default',
        'title': _l('Product', 'المنتج'),
        'actions': [_heartAction(), _cartAction()],
      },
      bottom: _buyBar('bar4'),
    );

/// 5. Compact quick buy.
Map<String, Object?> _compact() => _screen(
      'pdp-compact',
      [
        _block('g', 'product.gallery', {'layout': 'carousel', 'aspectRatio': 1.5, 'fit': 'contain', 'indicator': 'dots'}),
        _column('info', [
          _block('t', 'product.title', {'variant': 'title'}),
          _block('pr', 'product.price', {'layout': 'inline', 'savings': 'percent', 'size': 'lg'}),
          _block('st', 'product.stock', {'showQuantity': true}),
          _block('v', 'product.variations', {'variant': 'chips', 'showSelectedLabel': true}),
          _block('sd', 'product.shortDescription', {}),
          _infoRows('ir', layout: 'chips'),
          _block('end-space', 'spacer', {'size': 24}),
        ], gap: 12, style: {'padding': _pad(top: 14, bottom: 8)}),
      ],
      appBar: {
        'mode': 'default',
        'title': _l('Product', 'المنتج'),
        'actions': [_cartAction()],
      },
      bottom: _buyBar('bar5', quantity: true, price: false),
    );

// ---------------------------------------------------------------------------------------------------------------- adapter
/// Real HTTP, with the five screens added to the bootstrap document and the product, its variations, reviews and related products faked.
class _ProductAdapter implements HttpClientAdapter {
  final HttpClientAdapter _inner = IOHttpClientAdapter();

  ResponseBody _json(Object body, [int status = 200]) => ResponseBody.fromString(jsonEncode(body), status, headers: {
        Headers.contentTypeHeader: ['application/json; charset=utf-8'],
      });

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    final path = options.uri.path;
    if (options.method == 'GET' && path.endsWith('/appcanvas/v1/products/$_pid')) return _json(_product());
    if (options.method == 'GET' && path.endsWith('/appcanvas/v1/products/$_pid/variations')) return _json({'items': _variations()});
    if (options.method == 'GET' && path.endsWith('/appcanvas/v1/products/$_pid/reviews')) {
      final per = int.tryParse(options.uri.queryParameters['per_page'] ?? '') ?? 10;
      final all = _reviews();
      return _json({
        'items': all.take(per).toList(),
        'total': all.length,
        'totalPages': 1,
        'page': 1,
        'perPage': per,
        'summary': {
          'average': 4.6,
          'count': 128,
          'distribution': {'1': 2, '2': 3, '3': 9, '4': 34, '5': 80},
          'canReview': true,
        },
      });
    }
    if (path.endsWith('/data/batch') && options.method == 'POST' && requestStream != null) {
      final bytes = <int>[];
      await for (final c in requestStream) {
        bytes.addAll(c);
      }
      final body = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
      final requests = (body['requests'] as List).cast<Map<String, dynamic>>();
      bool related(Map<String, dynamic> r) {
        final s = r['source'] as Map<String, dynamic>;
        return s['kind'] == 'products' && (s['query'] as Map)['related'] == true;
      }

      if (requests.isNotEmpty && requests.every(related)) {
        final items = _relatedProducts();
        await Future<void>.delayed(const Duration(milliseconds: 200));
        return _json({
          'results': {
            for (final r in requests) r['key'] as String: {'items': items, 'total': items.length, 'totalPages': 1, 'kind': 'products'},
          },
        });
      }
      return _inner.fetch(options, Stream.value(Uint8List.fromList(bytes)), cancelFuture);
    }
    final boot = path.endsWith('/bootstrap');
    if (boot) options.headers.remove('If-None-Match');
    final res = await _inner.fetch(options, requestStream, cancelFuture);
    if (!boot || res.statusCode != 200) return res;
    final bytes = <int>[];
    await for (final c in res.stream) {
      bytes.addAll(c);
    }
    final json = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    final screens = json['screens'] as Map<String, dynamic>;
    final inline = json['inline'] as Map<String, dynamic>;
    for (final def in [_marketplace(), _peek(), _parallax(), _editorial(), _compact()]) {
      final slug = def['slug'] as String;
      screens[slug] = {'etag': 'pl-walk-1', 'kind': def['kind']};
      inline[slug] = def;
    }
    final headers = {...res.headers}..remove('content-length')..remove('content-encoding');
    return ResponseBody.fromString(jsonEncode(json), 200, headers: headers);
  }

  @override
  void close({bool force = false}) => _inner.close(force: force);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('product layouts walkthrough', (tester) async {
    final e = E2E(tester);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        ...engineOverrides(const BootValues()),
        apiAdapterProvider.overrideWithValue(_ProductAdapter()),
        releaseDiskProvider.overrideWithValue(MemoryReleaseDisk()), // never reuse a release cached by an earlier walk
      ],
      child: const AppCanvasApp(),
    ));
    await e.until(find.text('Home'), seconds: 40);
    await e.wait(1500);

    Future<void> open(String slug, {int wait = 3500}) async {
      e.nav.open(slug, params: {'id': _pid});
      await e.until(find.text('Linen Summer Dress'), seconds: 25);
      await e.wait(wait);
    }

    ScrollPosition? page() {
      ScrollPosition? best;
      var bestArea = 0.0;
      for (final el in find.byType(Scrollable).evaluate()) {
        final st = (el as StatefulElement).state as ScrollableState;
        final box = el.renderObject as RenderBox?;
        if (st.position.axis != Axis.vertical || box == null || !box.hasSize) continue;
        final area = box.size.width * box.size.height;
        if (area >= bestArea) {
          bestArea = area;
          best = st.position;
        }
      }
      return best;
    }

    Future<void> jump(double y, {int wait = 700}) async {
      page()?.jumpTo(y.clamp(0, page()!.maxScrollExtent).toDouble());
      await e.wait(wait);
    }

    // ---- 1. marketplace ---------------------------------------------------------------------------------------------
    await open('pdp-marketplace');
    await e.shot('pl-01-marketplace-top');
    await jump(520);
    await e.shot('pl-02-marketplace-options-info');
    await jump(900);
    await e.shot('pl-03-marketplace-tabs-description');
    await e.tapText('Reviews');
    await e.wait(1500);
    await jump(640);
    await e.shot('pl-04-marketplace-tabs-pinned-reviews');
    await jump(1400);
    await e.shot('pl-05-marketplace-related');
    await jump(100000);
    await e.shot('pl-06-marketplace-bottom');
    await e.back();

    // ---- 2. peek & buy bar ------------------------------------------------------------------------------------------------
    await open('pdp-peek');
    await e.shot('pl-10-peek-top');
    await jump(560);
    await e.shot('pl-11-peek-options-chips');
    await jump(1100);
    await e.shot('pl-12-peek-accordion-reviews');
    await jump(100000);
    await e.shot('pl-13-peek-bottom');
    await e.back();

    // ---- 3. parallax sheet ----------------------------------------------------------------------------------------------------
    await open('pdp-parallax');
    await e.shot('pl-20-parallax-top-transparent-bar');
    await jump(30);
    await e.shot('pl-21-parallax-bar-fading-30px');
    await jump(55, wait: 500);
    await e.shot('pl-22-parallax-bar-fading-55px');
    await jump(120);
    await e.shot('pl-23-parallax-bar-solid');
    await jump(480);
    await e.shot('pl-24-parallax-option-cards');
    await jump(900);
    await e.shot('pl-25-parallax-reviews-carousel');
    await jump(100000);
    await e.shot('pl-26-parallax-bottom');
    await jump(0);
    await e.back();

    // ---- 4. editorial mosaic ----------------------------------------------------------------------------------------------------
    await open('pdp-editorial');
    await e.shot('pl-30-editorial-top');
    await jump(560);
    await e.shot('pl-31-editorial-options-info-grid');
    await jump(100000);
    await e.shot('pl-32-editorial-bottom');
    await jump(0);
    // a mosaic tile opens the viewer at its index
    await e.tap(find.bySemanticsLabel(RegExp('^Image 2 of 6')), what: 'mosaic tile 2');
    await e.wait(1500);
    await e.shot('pl-33-editorial-viewer-at-tile-2');
    await e.tapSemantics('Close');
    await e.back();

    // ---- 5. compact quick buy -------------------------------------------------------------------------------------------------------
    await open('pdp-compact');
    await e.shot('pl-40-compact-top');
    await jump(100000);
    await e.shot('pl-41-compact-bottom');
    await e.back();

    // ---- Arabic (RTL) ---------------------------------------------------------------------------------------------------------------------
    e.c.read(languageProvider.notifier).state = 'ar';
    await e.wait(3000);
    await open('pdp-marketplace');
    await e.shot('pl-50-marketplace-rtl-top');
    await jump(520);
    await e.shot('pl-51-marketplace-rtl-options-info');
    await jump(1000);
    await e.tapText('التقييمات');
    await e.wait(1200);
    await e.shot('pl-52-marketplace-rtl-reviews-carousel');
    await e.back();
    await open('pdp-peek');
    await e.shot('pl-53-peek-rtl-top');
    await e.back();
    await open('pdp-parallax');
    await e.shot('pl-54-parallax-rtl-top');
    await jump(55, wait: 500);
    await e.shot('pl-55-parallax-rtl-bar-fading');
    await jump(520);
    await e.shot('pl-56-parallax-rtl-cards');
    await e.back();
    await open('pdp-editorial');
    await e.shot('pl-57-editorial-rtl-top');
    await e.back();
    e.c.read(languageProvider.notifier).state = 'en';
    await e.wait(2500);

    // ---- dark mode ---------------------------------------------------------------------------------------------------------------------------------
    await e.appearance('dark');
    await open('pdp-parallax');
    await e.shot('pl-60-parallax-dark-top');
    await jump(55, wait: 500);
    await e.shot('pl-61-parallax-dark-bar-fading');
    await jump(520);
    await e.shot('pl-62-parallax-dark-cards');
    await e.back();
    await open('pdp-marketplace');
    await e.shot('pl-63-marketplace-dark-top');
    await jump(520);
    await e.shot('pl-64-marketplace-dark-options');
    await e.back();
    await open('pdp-editorial');
    await e.shot('pl-65-editorial-dark-top');
    await e.back();
    await e.appearance('light');

    // ---- large text ------------------------------------------------------------------------------------------------------------------------------------
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await e.wait(1500);
    await open('pdp-marketplace');
    await e.shot('pl-70-marketplace-text-1_5');
    await jump(560);
    await e.shot('pl-71-marketplace-text-1_5-options');
    await e.back();
    await open('pdp-parallax');
    await jump(520);
    await e.shot('pl-72-parallax-text-1_5-cards');
    await e.back();
    await open('pdp-compact');
    await e.shot('pl-73-compact-text-1_5');
    await e.back();
    tester.platformDispatcher.clearTextScaleFactorTestValue();

    e.report();
  });
}
