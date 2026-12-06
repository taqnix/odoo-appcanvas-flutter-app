// Test harness + fixtures shaped like the live API (docs/SPEC.md §6 / §6.1).
import 'package:appcanvas_app/core/json.dart';
import 'package:appcanvas_app/core/models/account.dart';
import 'package:appcanvas_app/core/models/cart.dart';
import 'package:appcanvas_app/core/models/checkout.dart';
import 'package:appcanvas_app/core/models/order.dart';
import 'package:appcanvas_app/core/providers.dart';
import 'package:appcanvas_app/engine/contracts.dart';
import 'package:appcanvas_app/engine/icons.dart';
import 'package:appcanvas_app/features/commerce/commerce_providers.dart' show lastPlacedOrderProvider;
import 'package:appcanvas_app/features/commerce/payment/payment_page.dart';
import 'package:flutter/cupertino.dart' show CupertinoLocalizations, DefaultCupertinoLocalizations;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

/// Everything a commerce widget test can swap.
class CommerceEnv {
  CommerceEnv({AsyncValue<Cart>? cart, User? user, CheckoutInfo? info, List<Order> orders = const [], List<Address> saved = const [], Set<int> wishlistIds = const {}})
      : cart = FakeCartController(cart ?? AsyncData(cartFixture())),
        auth = FakeAuthController(user),
        checkout = FakeCheckoutRepository(infoValue: info ?? checkoutInfoFixture()),
        orders = FakeOrdersRepository(orders: orders),
        account = FakeAccountRepository(saved: saved),
        wishlist = FakeWishlistController(wishlistIds);
  final FakeCartController cart;
  final FakeAuthController auth;
  final FakeCheckoutRepository checkout;
  final FakeOrdersRepository orders;
  final FakeAccountRepository account;
  final FakeWishlistController wishlist;
  final FakeNavigator nav = FakeNavigator();
  final FakeAnalytics analytics = FakeAnalytics();
  PaymentBrowserFactory? browser;

  /// the order the checkout just created (what order.success shows a guest)
  Order? lastPlaced;

  /// extra provider overrides of one test (the release's `features`, …)
  final List<Override> extra = [];

  List<Override> get overrides => [
        cartProvider.overrideWith(() => cart),
        authProvider.overrideWith(() => auth),
        checkoutRepositoryProvider.overrideWithValue(checkout),
        ordersRepositoryProvider.overrideWithValue(orders),
        accountRepositoryProvider.overrideWithValue(account),
        wishlistProvider.overrideWith(() => wishlist),
        analyticsProvider.overrideWithValue(analytics),
        screenNavigatorProvider.overrideWithValue(nav),
        if (browser != null) paymentBrowserProvider.overrideWithValue(browser!),
        if (lastPlaced != null) lastPlacedOrderProvider.overrideWith((ref) => lastPlaced),
        ...extra,
      ];
}

class _AnyLocaleMaterial extends LocalizationsDelegate<MaterialLocalizations> {
  const _AnyLocaleMaterial();
  @override
  bool isSupported(Locale locale) => true;
  @override
  Future<MaterialLocalizations> load(Locale locale) => DefaultMaterialLocalizations.load(locale);
  @override
  bool shouldReload(covariant LocalizationsDelegate<MaterialLocalizations> old) => false;
}

class _AnyLocaleWidgets extends LocalizationsDelegate<WidgetsLocalizations> {
  const _AnyLocaleWidgets();
  @override
  bool isSupported(Locale locale) => true;
  @override
  Future<WidgetsLocalizations> load(Locale locale) => DefaultWidgetsLocalizations.load(locale);
  @override
  bool shouldReload(covariant LocalizationsDelegate<WidgetsLocalizations> old) => false;
}

class _AnyLocaleCupertino extends LocalizationsDelegate<CupertinoLocalizations> {
  const _AnyLocaleCupertino();
  @override
  bool isSupported(Locale locale) => true;
  @override
  Future<CupertinoLocalizations> load(Locale locale) => DefaultCupertinoLocalizations.load(locale);
  @override
  bool shouldReload(covariant LocalizationsDelegate<CupertinoLocalizations> old) => false;
}

/// Pumps [builder] inside MaterialApp + Scaffold + scroll view with the token theme and the env overrides.
Future<void> pumpCommerce(
  WidgetTester tester,
  CommerceEnv env,
  Widget Function(BuildContext context) builder, {
  bool rtl = false,
  double textScale = 1,
  Locale locale = const Locale('en'),
  bool scroll = true,
  Size size = const Size(400, 900),
  String iconSet = 'material',
}) async {
  tester.view.physicalSize = size * tester.view.devicePixelRatio;
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(ProviderScope(
    key: UniqueKey(),
    overrides: env.overrides,
    child: MaterialApp(
      locale: locale,
      supportedLocales: const [Locale('en'), Locale('ar')],
      localizationsDelegates: const [_AnyLocaleMaterial(), _AnyLocaleWidgets(), _AnyLocaleCupertino()],
      theme: ThemeData(extensions: [const TokenExtension(FakeTokens()), IconSetExtension(iconSet)]),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
        child: Directionality(textDirection: rtl ? TextDirection.rtl : TextDirection.ltr, child: child!),
      ),
      home: Scaffold(body: Builder(builder: (context) => scroll ? SingleChildScrollView(child: builder(context)) : builder(context))),
    ),
  ));
}

/// Builds a block through its registry builder with a [FakeNodeContext].
Widget Function(BuildContext) block(NodeBuilder builder, {JsonMap props = const {}, JsonMap scope = const {}, void Function(FakeNodeContext n)? capture}) {
  return (context) {
    final n = FakeNodeContext(context, props: props, scopeValues: scope);
    capture?.call(n);
    return builder(context, n);
  };
}

// ------------------------------------------------------------------------------------------------ fixtures

JsonMap itemJson({
  String key = 'k1',
  int productId = 10,
  String name = 'Blue Shirt',
  int qty = 1,
  int unit = 1000,
  String stock = 'instock',
  int? stockQty,
  int? maxQty,
  int minQty = 1,
  int stepQty = 1,
  bool onSale = false,
  bool backorder = false,
  bool soldIndividually = false,
}) =>
    {
      'key': key,
      'productId': productId,
      'variationId': 0,
      'name': name,
      'qty': qty,
      'minQty': minQty,
      'maxQty': maxQty,
      'stepQty': stepQty,
      'image': null,
      'unitPrice': {
        'current': unit,
        'regular': onSale ? unit + 500 : null,
        'onSale': onSale,
        'formatted': {'current': '\$${(unit / 100).toStringAsFixed(2)}', 'regular': onSale ? '\$${((unit + 500) / 100).toStringAsFixed(2)}' : null},
      },
      'lineTotal': {'current': unit * qty, 'formatted': '\$${(unit * qty / 100).toStringAsFixed(2)}'},
      'attributes': [
        {'name': 'Size', 'value': 'M'},
      ],
      'stock': {'status': stock, 'quantity': stockQty},
      'soldIndividually': soldIndividually,
      'backorder': backorder,
    };

Cart cartFixture({
  List<JsonMap>? items,
  bool needsShipping = true,
  bool needsPayment = true,
  List<JsonMap> rates = const [
    {'id': 'flat_rate:1', 'label': 'Flat rate', 'cost': 500, 'formatted': r'$5.00', 'selected': true, 'methodId': 'flat_rate'},
    {'id': 'free_shipping:2', 'label': 'Free shipping', 'cost': 0, 'formatted': r'$0.00', 'selected': false, 'methodId': 'free_shipping'},
  ],
  List<JsonMap> coupons = const [],
  List<JsonMap> notices = const [],
  JsonMap billing = const {},
  int discount = 0,
  JsonMap extra = const {},
}) {
  final list = items ?? [itemJson()];
  return Cart.fromJson({
    'items': list,
    'count': list.fold<int>(0, (s, i) => s + (i['qty'] as int)),
    'coupons': coupons,
    'totals': {
      'subtotal': 1000,
      'discount': discount,
      'shipping': 500,
      'tax': 0,
      'total': 1500 - discount,
      'fees': const [],
      'formatted': {'subtotal': r'$10.00', 'discount': discount == 0 ? r'$0.00' : r'$1.00', 'shipping': r'$5.00', 'tax': r'$0.00', 'total': discount == 0 ? r'$15.00' : r'$14.00'},
    },
    'needsShipping': needsShipping,
    'needsPayment': needsPayment,
    'shipping': {
      'address': {'country': 'US', 'state': 'CA', 'postcode': '94105', 'city': 'San Francisco'},
      'packages': [
        {'id': '0', 'name': '', 'rates': rates},
      ],
    },
    'customer': {'billing': billing, 'shipping': const {}},
    'notices': notices,
    'currency': {'code': 'USD'},
    ...extra,
  });
}

JsonMap _f(String key, String label, String type, {bool required = true, String autocomplete = '', int priority = 10}) =>
    {'key': key, 'label': label, 'type': type, 'required': required, 'options': const [], 'default': '', 'placeholder': '', 'priority': priority, 'validate': const [], 'autocomplete': autocomplete, 'hidden': false};

List<JsonMap> _address(String g, {bool withContact = false}) => [
      _f('${g}_first_name', 'First name', 'text', autocomplete: 'given-name', priority: 10),
      _f('${g}_last_name', 'Last name', 'text', autocomplete: 'family-name', priority: 20),
      _f('${g}_country', 'Country / Region', 'country', autocomplete: 'country', priority: 40),
      _f('${g}_address_1', 'Street address', 'text', autocomplete: 'address-line1', priority: 50),
      _f('${g}_city', 'Town / City', 'text', autocomplete: 'address-level2', priority: 70),
      _f('${g}_state', 'State', 'state', autocomplete: 'address-level1', priority: 80),
      _f('${g}_postcode', 'ZIP Code', 'text', autocomplete: 'postal-code', priority: 90),
      if (withContact) _f('${g}_phone', 'Phone', 'tel', required: false, autocomplete: 'tel', priority: 100),
      if (withContact) _f('${g}_email', 'Email address', 'email', autocomplete: 'email', priority: 110),
    ];

JsonMap checkoutInfoJson({
  List<JsonMap>? gateways,
  bool guestCheckout = true,
  bool registration = true,
  bool registrationRequired = false,
  bool termsRequired = false,
  bool shipToBillingOnly = false,
  List<JsonMap> extraBilling = const [],
}) =>
    {
      'fields': {
        'billing': [..._address('billing', withContact: true), ...extraBilling],
        'shipping': _address('shipping'),
        'account': [_f('account_password', 'Create account password', 'password', autocomplete: 'new-password')],
        'order': [_f('order_comments', 'Order notes', 'textarea', required: false)],
      },
      'countries': [
        {
          'code': 'US', 'name': 'United States (US)', 'billing': true, 'shipping': true,
          'states': [{'code': 'CA', 'name': 'California'}, {'code': 'NY', 'name': 'New York'}],
          'locale': {'postcode': {'label': 'ZIP Code'}, 'state': {'label': 'State'}},
        },
        {'code': 'GB', 'name': 'United Kingdom (UK)', 'billing': true, 'shipping': true, 'states': const [], 'locale': {'postcode': {'label': 'Postcode'}, 'state': {'label': 'County', 'required': false}}},
        {'code': 'AF', 'name': 'Afghanistan', 'billing': true, 'shipping': false, 'states': const [], 'locale': {'state': {'required': false, 'hidden': true}, 'postcode': []}},
      ],
      'gateways': gateways ??
          [
            {'id': 'bacs', 'title': 'Bank transfer', 'description': 'Transfer to our bank account.', 'chosen': false, 'supportsApp': {'type': 'none'}},
            {'id': 'cod', 'title': 'Cash on delivery', 'description': 'Pay when you receive the order.', 'chosen': true, 'supportsApp': {'type': 'none'}},
          ],
      'terms': {'required': termsRequired, 'pageId': null, 'url': termsRequired ? 'https://shop.example.com/terms' : null, 'text': 'I agree'},
      'privacyText': '',
      'orderNotes': true,
      'coupons': true,
      'guestCheckout': guestCheckout,
      'registration': {'enabled': registration, 'required': registrationRequired, 'generateUsername': true, 'generatePassword': false},
      'shipToDifferentDefault': false,
      'shipToBillingOnly': shipToBillingOnly,
    };

CheckoutInfo checkoutInfoFixture({
  List<JsonMap>? gateways,
  bool guestCheckout = true,
  bool registration = true,
  bool registrationRequired = false,
  bool termsRequired = false,
  bool shipToBillingOnly = false,
  List<JsonMap> extraBilling = const [],
  Cart? cart,
}) {
  final j = checkoutInfoJson(gateways: gateways, guestCheckout: guestCheckout, registration: registration, registrationRequired: registrationRequired, termsRequired: termsRequired, shipToBillingOnly: shipToBillingOnly, extraBilling: extraBilling);
  return CheckoutInfo.fromJson({...j, 'cart': _cartJson(cart ?? cartFixture())});
}

/// Minimal JSON of a cart (enough for CheckoutInfo.cart: needsShipping / needsPayment / items).
JsonMap _cartJson(Cart c) => {
      'items': [for (final i in c.items) itemJson(key: i.key, productId: i.productId, name: i.name, qty: i.qty)],
      'needsShipping': c.needsShipping,
      'needsPayment': c.needsPayment,
      'count': c.count,
    };

const billingUs = {'firstName': 'Sam', 'lastName': 'Shopper', 'address1': '1 Market St', 'city': 'San Francisco', 'state': 'CA', 'postcode': '94105', 'country': 'US', 'phone': '', 'email': 'sam@example.com'};

Order orderFixture({int id = 77, String status = 'processing', bool canPay = false, bool canCancel = false, bool canReorder = true, String? payUrl, List<JsonMap>? timeline}) => Order.fromJson({
      'id': id,
      'number': '$id',
      'status': status,
      'statusLabel': '',
      'date': '2026-11-20T10:00:00Z',
      'total': 1500,
      'formatted': {'total': r'$15.00', 'subtotal': r'$10.00', 'shipping': r'$5.00', 'tax': r'$0.00', 'discount': r'$0.00'},
      'items': [
        {'id': 1, 'productId': 10, 'name': 'Blue Shirt', 'qty': 1, 'image': null, 'total': 1000, 'formatted': r'$10.00', 'attributes': const []},
      ],
      'billing': billingUs,
      'shipping': billingUs,
      'paymentMethod': {'id': 'cod', 'title': 'Cash on delivery'},
      'shippingMethods': [
        {'title': 'Flat rate', 'total': 500},
      ],
      'customerNote': 'Leave at the door',
      'timeline': timeline ??
          [
            {'status': 'pending', 'label': 'Order placed', 'date': '2026-11-20T10:00:00Z', 'note': ''},
            {'status': 'processing', 'label': 'Processing', 'date': '2026-11-20T10:05:00Z', 'note': ''},
          ],
      'tracking': [
        {'provider': 'UPS', 'number': '1Z999', 'url': 'https://ups.example.com/1Z999'},
      ],
      'canCancel': canCancel,
      'canReorder': canReorder,
      'canPay': canPay,
      'payUrl': payUrl,
    });
