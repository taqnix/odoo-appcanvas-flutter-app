// Visual QA of the cart, checkout and order-success layouts (docs/CART_CHECKOUT_LAYOUTS.md) on a simulator, with FAKE in-memory data (no
// live site, nothing on the network): the real app shell + engine + blocks, a release answered by an in-memory HTTP adapter, the cart / auth /
// checkout / orders / account / wishlist providers replaced by the fakes of test/commerce/support.
//
//   tool/e2e/capture.sh <udid> build/cc_shots integration_test/cart_checkout_layouts_test.dart
//
// Screens (all inline in the fake release): `cart` (cards + pill quantity + savings + save for later + free-shipping card + chip coupon + receipt
// totals + bar checkout button + a designed empty state), `cart-classic` (list + stepper + free-shipping bar + inline coupon + card totals + button),
// `checkout` (one-line summary bar + steps with numbered progress, address cards, payment cards, trust row and the sticky Place order bar),
// `success-classic`, `success-celebration`, `success-receipt`. Shots cc-NN: light, dark, Arabic (RTL), the empty cart, every checkout step.
import 'dart:convert';
import 'dart:typed_data';

import 'package:appcanvas_app/app/app.dart';
import 'package:appcanvas_app/core/models/account.dart';
import 'package:appcanvas_app/core/models/cart.dart';
import 'package:appcanvas_app/core/models/order.dart';
import 'package:appcanvas_app/core/providers.dart';
import 'package:appcanvas_app/engine/release/release_disk.dart';
import 'package:appcanvas_app/engine/release/release_store.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../test/commerce/support/fakes.dart';
import '../test/commerce/support/harness.dart' show checkoutInfoFixture, orderFixture;
import 'support/e2e.dart';

Map<String, Object?> _l(String en, String ar) => {'en': en, 'ar': ar};

// ---------------------------------------------------------------------------------------------------------------- fake data
Map<String, Object?> _item(String key, int productId, String name, int qty, int unit, {int? regular, List<(String, String)> attributes = const [], int? stock}) => {
      'key': key,
      'productId': productId,
      'variationId': 0,
      'name': name,
      'qty': qty,
      'minQty': 1,
      'maxQty': stock,
      'stepQty': 1,
      'image': null,
      'unitPrice': {
        'current': unit,
        'regular': regular,
        'onSale': regular != null,
        'formatted': {'current': _money(unit), 'regular': regular == null ? null : _money(regular)},
      },
      'lineTotal': {'current': unit * qty, 'formatted': _money(unit * qty)},
      'attributes': [
        for (final a in attributes) {'name': a.$1, 'value': a.$2},
      ],
      'stock': {'status': 'instock', 'quantity': stock},
      'soldIndividually': false,
      'backorder': false,
    };

String _money(int minor) => '\$${(minor / 100).toStringAsFixed(2)}';

Map<String, Object?> _cartJson({bool empty = false, String? without}) {
  if (empty) {
    return {
      'items': <Object?>[],
      'count': 0,
      'coupons': <Object?>[],
      'totals': {'subtotal': 0, 'discount': 0, 'shipping': 0, 'tax': 0, 'total': 0, 'fees': <Object?>[], 'formatted': <String, Object?>{}},
      'needsShipping': false,
      'needsPayment': false,
      'notices': <Object?>[],
      'currency': {'code': 'USD'},
    };
  }
  final items = [
    _item('k1', 96, 'Aviator Sunglasses', 1, 4900, regular: 6900, attributes: const [('Color', 'Black')], stock: 12),
    _item('k2', 48, 'Classic Oxford Shirt', 2, 4500, attributes: const [('Size', 'M'), ('Color', 'Blue')], stock: 9),
    _item('k3', 77, 'Canvas Tote Bag with a very long product name that wraps', 1, 2400, stock: 30),
  ].where((i) => i['key'] != without).toList();
  final subtotal = items.fold<int>(0, (sum, i) => sum + ((i['lineTotal']! as Map)['current']! as int));
  final total = subtotal - 1000 + 500;
  return {
    'items': items,
    'count': items.fold<int>(0, (sum, i) => sum + (i['qty']! as int)),
    'coupons': [
      {'code': 'save10', 'discount': 1000, 'formatted': _money(1000)},
    ],
    'totals': {
      'subtotal': subtotal,
      'discount': 1000,
      'shipping': 500,
      'tax': 0,
      'total': total,
      'fees': <Object?>[],
      'formatted': {'subtotal': _money(subtotal), 'discount': _money(1000), 'shipping': _money(500), 'tax': _money(0), 'total': _money(total)},
    },
    'needsShipping': true,
    'needsPayment': true,
    'shipping': {
      'address': {'country': 'US', 'state': 'CA', 'postcode': '94105', 'city': 'San Francisco'},
      'packages': [
        {
          'id': '0',
          'name': '',
          'rates': [
            {'id': 'flat_rate:1', 'label': 'Standard delivery (3-5 days)', 'cost': 500, 'formatted': _money(500), 'selected': true, 'methodId': 'flat_rate'},
            {'id': 'express:2', 'label': 'Express delivery (next day)', 'cost': 1500, 'formatted': _money(1500), 'selected': false, 'methodId': 'flat_rate'},
          ],
        },
      ],
    },
    'freeShipping': {'threshold': 20000, 'remaining': 20000 - subtotal, 'qualified': false},
    'customer': {
      'billing': {'firstName': 'Ann', 'lastName': 'Lee', 'address1': '1 Market St', 'city': 'San Francisco', 'state': 'CA', 'postcode': '94105', 'country': 'US', 'email': 'ann.lee@example.com'},
      'shipping': <String, Object?>{},
    },
    'notices': <Object?>[],
    'currency': {'code': 'USD', 'symbol': r'$', 'position': 'left', 'decimals': 2, 'thousandSeparator': ',', 'decimalSeparator': '.'},
  };
}

Cart _cartOf({bool empty = false, String? without}) => Cart.fromJson(_cartJson(empty: empty, without: without));

const _ann = User(id: 4242, email: 'ann.lee@example.com', firstName: 'Ann', lastName: 'Lee', displayName: 'Ann Lee');

const _saved = [
  Address(id: 'a1', label: 'Home', firstName: 'Ann', lastName: 'Lee', address1: '1 Market St', city: 'San Francisco', state: 'CA', postcode: '94105', country: 'US', phone: '+1 415 555 0100', email: 'ann.lee@example.com', isDefaultBilling: true, isDefaultShipping: true),
  Address(id: 'a2', label: 'Office', firstName: 'Ann', lastName: 'Lee', address1: '500 Howard St, Floor 4', city: 'San Francisco', state: 'CA', postcode: '94105', country: 'US', phone: '+1 415 555 0199', email: 'ann.lee@example.com'),
];

Order _order() {
  final base = orderFixture(id: 77);
  return Order.fromJson({
    ...base.raw,
    'number': '10458',
    'items': [
      {'id': 1, 'productId': 96, 'name': 'Aviator Sunglasses', 'qty': 1, 'total': 4900, 'formatted': _money(4900), 'attributes': <Object?>[]},
      {'id': 2, 'productId': 48, 'name': 'Classic Oxford Shirt', 'qty': 2, 'total': 9000, 'formatted': _money(9000), 'attributes': <Object?>[]},
      {'id': 3, 'productId': 77, 'name': 'Canvas Tote Bag', 'qty': 1, 'total': 2400, 'formatted': _money(2400), 'attributes': <Object?>[]},
    ],
    'total': 15800,
    'formatted': {'total': _money(15800), 'subtotal': _money(16300), 'shipping': _money(500), 'tax': _money(0), 'discount': _money(1000)},
  });
}

// ---------------------------------------------------------------------------------------------------------------- screens
Map<String, Object?> _screen(String slug, String kind, String titleEn, String titleAr, List<Map<String, Object?>> body, {List<Map<String, Object?>> bottom = const [], Map<String, Object?> bottomStyle = const {}}) => {
      'slug': slug,
      'kind': kind,
      'etag': 'cc-1',
      'title': _l(titleEn, titleAr),
      'engine': 1,
      'appBar': {'mode': 'default', 'title': _l(titleEn, titleAr)},
      'scroll': 'vertical',
      'params': <Object?>[],
      'meta': <String, Object?>{},
      'regions': {
        'body': {'id': '$slug-body', 'type': 'region', 'children': body},
        if (bottom.isNotEmpty)
          'bottom': {
            'id': '$slug-bottom',
            'type': 'region',
            'style': {
              'padding': {'start': 16, 'end': 16, 'top': 10, 'bottom': 10},
              'background': r'$background',
              ...bottomStyle,
            },
            'children': bottom,
          },
      },
    };

Map<String, Object?> _col(String id, List<Map<String, Object?>> children, {double gap = 12}) => {
      'id': id,
      'type': 'column',
      'props': {'gap': gap},
      'style': {
        'padding': {'start': 16, 'end': 16, 'top': 8, 'bottom': 24},
      },
      'children': children,
    };

Map<String, Object?> _n(String id, String type, [Map<String, Object?> props = const {}, Map<String, Object?>? slots]) => {'id': id, 'type': type, 'props': props, 'slots': ?slots};

final _freeMsg = _l('Add {remaining} more for free shipping', 'أضف {remaining} للحصول على شحن مجاني');
final _freeOk = _l('You\'ve unlocked free shipping!', 'لقد حصلت على شحن مجاني!');

Map<String, Object?> _cart() => _screen(
      'cart',
      'cart',
      'Cart',
      'السلة',
      [
        _col('cart-col', [
          _n('c-free', 'cart.freeShipping', {'variant': 'card', 'message': _freeMsg, 'successMessage': _freeOk}),
          _n('c-items', 'cart.items', const {'layout': 'cards', 'quantityStyle': 'pill', 'showSavings': true, 'moveToWishlist': true}, {
            'empty': [
              {
                'id': 'c-empty',
                'type': 'column',
                'props': {'gap': 10, 'align': 'center'},
                'style': {
                  'padding': {'top': 48, 'bottom': 24},
                },
                'children': [
                  {'id': 'c-empty-i', 'type': 'icon', 'props': {'name': 'shopping_bag', 'size': 56, 'color': r'$primary'}},
                  {'id': 'c-empty-t', 'type': 'text', 'props': {'text': _l('Your bag is feeling light', 'حقيبتك فارغة'), 'variant': 'headline', 'align': 'center'}},
                  {'id': 'c-empty-m', 'type': 'text', 'props': {'text': _l('Add something you love and it will wait for you here.', 'أضف ما يعجبك وسيبقى هنا بانتظارك.'), 'align': 'center', 'color': r'$textMuted'}},
                  {'id': 'c-empty-b', 'type': 'button', 'props': {'label': _l('Start shopping', 'ابدأ التسوق'), 'action': {'type': 'navigate', 'screen': 'home'}}},
                ],
              },
            ],
          }),
          _n('c-coupon', 'cart.coupon', const {'variant': 'chip'}),
          _n('c-totals', 'cart.totals', const {'variant': 'receipt', 'showSavings': true}),
        ]),
      ],
      bottom: [
        _n('c-btn', 'cart.checkoutButton', {'variant': 'bar', 'label': _l('Checkout', 'إتمام الشراء')}),
      ],
      bottomStyle: {
        'border': {'width': 1, 'color': r'$border', 'sides': ['top']},
      },
    );

Map<String, Object?> _cartClassic() => _screen(
      'cart-classic',
      'custom',
      'Cart (classic)',
      'السلة (كلاسيكي)',
      [
        _col('cl-col', [
          _n('cl-free', 'cart.freeShipping', {'variant': 'bar', 'message': _freeMsg, 'successMessage': _freeOk}),
          _n('cl-items', 'cart.items', const {}),
          _n('cl-coupon', 'cart.coupon', const {'variant': 'inline'}),
          _n('cl-totals', 'cart.totals', const {'variant': 'card', 'showSavings': true}),
          _n('cl-btn', 'cart.checkoutButton', {'label': _l('Checkout', 'إتمام الشراء')}),
        ]),
      ],
    );

Map<String, Object?> _checkout() => _screen(
      'checkout',
      'checkout',
      'Checkout',
      'إتمام الشراء',
      [
        _col('co-col', [
          _n('co-sum', 'checkout.summary', const {'variant': 'bar'}),
          _n('co-flow', 'checkout.flow', const {'variant': 'steps', 'progress': 'numbered', 'paymentStyle': 'cards', 'addressStyle': 'cards', 'stickyPlaceOrder': true, 'showTrustRow': true}),
        ]),
      ],
    );

Map<String, Object?> _success(String slug, String variant, String en, String ar) => _screen(
      slug,
      'order-success',
      'Order placed',
      'تم الطلب',
      [
        _col('$slug-col', [
          _n('$slug-os', 'order.success', {
            'variant': variant,
            'trackLabel': _l('Track order', 'تتبّع الطلب'),
            'continueLabel': _l('Continue shopping', 'متابعة التسوق'),
            'title': _l('Thank you, Ann!', 'شكرًا لك يا آن!'),
            'message': _l('Your order has been placed. We sent the details to your email.', 'تم استلام طلبك وأرسلنا التفاصيل إلى بريدك الإلكتروني.'),
          }),
        ]),
      ],
    );

Map<String, Object?> _home() => _screen('home', 'home', 'Home', 'الرئيسية', [
      _col('home-col', [
        {'id': 'home-t', 'type': 'text', 'props': {'text': 'Home screen', 'variant': 'headline'}},
      ]),
    ]);

Map<String, Object?> _bootstrap() {
  final screens = [_home(), _cart(), _cartClassic(), _checkout(), _success('success-classic', 'classic', '', ''), _success('success-celebration', 'celebration', '', ''), _success('success-receipt', 'receipt', '', '')];
  return {
    'engine': 1,
    'minEngine': 1,
    'release': {'id': 1, 'number': 1, 'etag': 'cc-1', 'preview': false},
    'app': {'name': 'Demo shop'},
    'theme': {
      'colors': {
        'light': {'primary': '#2F6BFF', 'onPrimary': '#FFFFFF', 'text': '#14171F', 'textMuted': '#6B7280', 'background': '#FFFFFF', 'surface': '#F4F6FA', 'surfaceAlt': '#E8ECF3', 'border': '#DDE2EA', 'sale': '#E11D48', 'success': '#15803D', 'error': '#DC2626', 'warning': '#B45309', 'price': '#14171F'},
        'dark': {'primary': '#7BA0FF', 'onPrimary': '#0B1020', 'text': '#F2F4F8', 'textMuted': '#9AA3B2', 'background': '#0E1117', 'surface': '#171B24', 'surfaceAlt': '#222836', 'border': '#2C3445', 'sale': '#FB7185', 'success': '#4ADE80', 'error': '#F87171', 'warning': '#FBBF24', 'price': '#F2F4F8'},
      },
      'spacing': {'xs': 4, 'sm': 8, 'md': 16, 'lg': 24},
      'shape': {
        'radius': {'sm': 6, 'md': 12, 'lg': 20, 'pill': 999},
      },
      'elevation': {
        'sm': {'y': 1, 'blur': 3, 'opacity': 0.1},
        'md': {'y': 4, 'blur': 12, 'opacity': 0.12},
      },
      'typography': {
        'fontFamily': null,
        'scale': {
          'headline': {'size': 24, 'weight': 700, 'height': 1.25},
          'title': {'size': 18, 'weight': 600, 'height': 1.35},
          'body': {'size': 15, 'weight': 400, 'height': 1.45},
          'price': {'size': 16, 'weight': 700, 'height': 1.3},
        },
      },
      'components': {
        'button': {'height': 50, 'radius': 'md'},
        'card': {'radius': 'lg'},
      },
    },
    'navigation': {'type': 'stack', 'initial': 'home', 'items': <Object?>[]},
    'features': {'darkMode': 'system'},
    'languages': {
      'default': 'en',
      'supported': [
        {'code': 'en', 'rtl': false},
        {'code': 'ar', 'rtl': true},
      ],
    },
    'i18n': <String, Object?>{},
    'store': {
      'currency': {'code': 'USD', 'symbol': r'$', 'position': 'left', 'decimals': 2, 'thousandSeparator': ',', 'decimalSeparator': '.'},
    },
    'maintenance': {'enabled': false, 'message': ''},
    'update': {'min': {'ios': '', 'android': ''}, 'storeUrls': <String, Object?>{}},
    'screens': {for (final s in screens) s['slug'] as String: {'etag': 'cc-1', 'kind': s['kind']}},
    'inline': {for (final s in screens) s['slug'] as String: s},
  };
}

/// The release from memory; every other request is a 404 (the providers that matter are faked).
class _MemoryAdapter implements HttpClientAdapter {
  final String _release = jsonEncode(_bootstrap());

  ResponseBody _json(String body, [int status = 200]) => ResponseBody.fromString(body, status, headers: {
        Headers.contentTypeHeader: ['application/json; charset=utf-8'],
        'etag': ['"cc-1"'],
      });

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    if (options.uri.path.endsWith('/bootstrap')) return _json(_release);
    return _json(jsonEncode({'code': 'rest_no_route', 'message': 'not faked', 'data': {'status': 404}}), 404);
  }

  @override
  void close({bool force = false}) {}
}

/// The app calls `restore()` at boot; with no stored tokens that would make the shopper a guest. The walkthrough shopper stays signed in.
class _SignedInAuth extends FakeAuthController {
  _SignedInAuth(User super.user);
  @override
  Future<void> restore() async => state = AuthState(status: AuthStatus.authenticated, user: user);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('cart, checkout and order success layouts walkthrough', (tester) async {
    final e = E2E(tester);
    final cart = FakeCartController(AsyncData(_cartOf()));
    final auth = _SignedInAuth(_ann);
    final checkout = FakeCheckoutRepository(infoValue: checkoutInfoFixture(cart: _cartOf(), gateways: _gateways));
    final orders = FakeOrdersRepository(orders: [_order()]);
    final account = FakeAccountRepository(saved: _saved);
    final wishlist = FakeWishlistController();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        ...engineOverrides(const BootValues()),
        apiAdapterProvider.overrideWithValue(_MemoryAdapter()),
        releaseDiskProvider.overrideWithValue(MemoryReleaseDisk()),
        cartProvider.overrideWith(() => cart),
        authProvider.overrideWith(() => auth),
        checkoutRepositoryProvider.overrideWithValue(checkout),
        ordersRepositoryProvider.overrideWithValue(orders),
        accountRepositoryProvider.overrideWithValue(account),
        wishlistProvider.overrideWith(() => wishlist),
        analyticsProvider.overrideWithValue(FakeAnalytics()),
      ],
      child: const AppCanvasApp(),
    ));
    await e.until(find.text('Home screen'), seconds: 40);
    await e.wait(1200);

    Future<void> open(String slug, {Map<String, Object?> params = const {}, int wait = 1800}) async {
      e.nav.open(slug, params: params);
      await e.wait(wait);
    }

    /// A shot taken [afterMs] after the screen opened (animations: the confetti runs 2.8 s).
    Future<void> early(String name, int afterMs) async {
      await e.wait(afterMs);
      debugPrint('E2E-SHOT:$name');
      await e.wait(2400);
    }

    // ---- the cart: cards ------------------------------------------------------------------------------------------------
    await open('cart');
    await e.shot('cc-01-cart-cards-top');
    await e.scroll(520);
    await e.shot('cc-02-cart-cards-scrolled');
    await e.scrollToTop();
    // save for later (cards): the line moves to the wishlist
    cart.handler = (call, args) async => call == 'remove' ? _cartOf(without: '${args.first}') : null;
    await e.tapText('Save for later');
    await e.wait(900);
    await e.shot('cc-03-cart-saved-for-later');
    ScaffoldMessenger.of(tester.element(find.byType(Scaffold).first)).clearSnackBars();
    // the promo row opens the coupon sheet
    await e.tapText('Have a promo code?');
    await e.wait(900);
    await e.shot('cc-04-cart-coupon-sheet');
    await e.back();
    await e.wait(600);

    // ---- the classic list --------------------------------------------------------------------------------------------------
    await e.back();
    cart.handler = (call, args) async => _cartOf();
    await cart.refresh();
    await open('cart-classic');
    await e.shot('cc-05-cart-classic-top');
    await e.scroll(560);
    await e.shot('cc-06-cart-classic-scrolled');
    await e.scrollToTop();
    await e.back();

    // ---- the designed empty cart -----------------------------------------------------------------------------------------------
    cart.handler = (call, args) async => _cartOf(empty: true);
    await cart.refresh();
    await open('cart', wait: 1200);
    await e.shot('cc-07-cart-empty-slot');
    await e.back();
    cart.handler = (call, args) async => _cartOf();
    await cart.refresh();

    // ---- the checkout: every step with the numbered progress, address / payment cards and the sticky bar -----------------------------
    await open('checkout', wait: 2500);
    await e.shot('cc-10-checkout-step1-address-cards');
    await e.tapText('Add new address');
    await e.wait(600);
    await e.shot('cc-11-checkout-new-address-form');
    await e.tapText('Home');
    await e.tapText('Continue');
    await e.wait(900);
    await e.shot('cc-12-checkout-step2-delivery');
    await e.tapText('Continue');
    await e.wait(900);
    await e.shot('cc-13-checkout-step3-payment-cards');
    await e.scrollToEnd();
    await e.shot('cc-14-checkout-step3-bottom-trust');
    await e.scrollToTop();

    // ---- order success ---------------------------------------------------------------------------------------------------------------
    await e.back();
    await open('success-classic', params: const {'id': 77}, wait: 2000);
    await e.shot('cc-20-success-classic');
    await e.back();
    e.nav.open('success-celebration', params: const {'id': 77});
    await early('cc-21-success-celebration-falling', 1500);
    await early('cc-22-success-celebration-falling-later', 600);
    await e.wait(3500);
    await e.shot('cc-24-success-celebration-done');
    await e.back();
    await open('success-receipt', params: const {'id': 77}, wait: 2200);
    await e.shot('cc-23-success-receipt');
    await e.back();

    // ---- dark mode ---------------------------------------------------------------------------------------------------------------------
    await e.appearance('dark');
    await open('cart');
    await e.shot('cc-30-cart-dark');
    await e.scroll(520);
    await e.shot('cc-31-cart-dark-scrolled');
    await e.back();
    await open('checkout', wait: 2500);
    await e.shot('cc-32-checkout-dark');
    await e.tapText('Continue');
    await e.tapText('Continue');
    await e.wait(900);
    await e.shot('cc-33-checkout-dark-payment');
    await e.back();
    await open('success-receipt', params: const {'id': 77}, wait: 2200);
    await e.shot('cc-34-success-receipt-dark');
    await e.back();
    e.nav.open('success-celebration', params: const {'id': 77});
    await early('cc-35-success-celebration-dark', 1900);
    await e.back();
    await e.appearance('light');

    // ---- Arabic (RTL) --------------------------------------------------------------------------------------------------------------------
    e.c.read(languageProvider.notifier).state = 'ar';
    await e.wait(2500);
    await open('cart');
    await e.shot('cc-40-cart-rtl');
    await e.scroll(520);
    await e.shot('cc-41-cart-rtl-scrolled');
    await e.back();
    await open('cart-classic');
    await e.shot('cc-42-cart-classic-rtl');
    await e.back();
    await open('checkout', wait: 2500);
    await e.shot('cc-43-checkout-rtl');
    await e.tapText('متابعة');
    await e.tapText('متابعة');
    await e.wait(900);
    await e.shot('cc-44-checkout-rtl-payment');
    await e.back();
    e.nav.open('success-celebration', params: const {'id': 77});
    await early('cc-45-success-celebration-rtl', 1900);
    await e.back();
    await open('success-receipt', params: const {'id': 77}, wait: 2200);
    await e.shot('cc-46-success-receipt-rtl');
    await e.back();
    e.c.read(languageProvider.notifier).state = 'en';
    await e.wait(1500);
    e.report();
  });
}

const _gateways = [
  {'id': 'stripe', 'title': 'Credit / debit card', 'description': 'Pay securely with Visa, Mastercard or Amex. You will be asked for the card details on the next page.', 'chosen': true, 'supportsApp': {'type': 'webview'}},
  {'id': 'bacs', 'title': 'Bank transfer', 'description': 'Transfer to our bank account. We ship once the payment arrives.', 'chosen': false, 'supportsApp': {'type': 'none'}},
  {'id': 'cod', 'title': 'Cash on delivery', 'description': 'Pay when you receive the order.', 'chosen': false, 'supportsApp': {'type': 'none'}},
];
