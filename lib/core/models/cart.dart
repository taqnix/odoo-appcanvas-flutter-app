import '../json.dart';
import 'common.dart';
import 'catalog.dart';
import 'account.dart';

class NameValue {
  const NameValue(this.name, this.value);
  final String name;
  final String value;
}

class CartItem {
  const CartItem({required this.key, required this.productId, this.variationId = 0, required this.name, this.slug = '', required this.qty, this.minQty = 1, this.maxQty, this.stepQty = 1, this.image, required this.unitPrice, required this.lineTotal, this.attributes = const [], this.stockStatus = 'instock', this.stockQuantity, this.soldIndividually = false, this.backorder = false});
  /// Cart line key (use for update/remove)
  final String key;
  final int productId;
  final int variationId;
  final String name;
  final String slug;
  final int qty;
  final int minQty;
  final int? maxQty;
  final int stepQty;
  final Img? image;
  final Money unitPrice;
  final Amount lineTotal;
  final List<NameValue> attributes;
  final String stockStatus;
  final int? stockQuantity;
  final bool soldIndividually;
  final bool backorder;

  /// What the shopper saves on this line because it is on sale: (regular - price) x quantity, minor units (0 when not on sale).
  int get saving {
    final regular = unitPrice.regular;
    if (!unitPrice.onSale || regular == null || regular <= unitPrice.current) return 0;
    return (regular - unitPrice.current) * qty;
  }

  factory CartItem.fromJson(JsonMap j) {
    final s = asMap(j['stock']);
    return CartItem(key: str(j['key']), productId: intOf(j['productId']), variationId: intOf(j['variationId']), name: str(j['name']), slug: str(j['slug']), qty: intOf(j['qty'], 1), minQty: intOf(j['minQty'], 1), maxQty: intOrNull(j['maxQty']), stepQty: intOf(j['stepQty'], 1), image: Img.fromJsonOrNull(j['image']), unitPrice: Money.fromJson(j['unitPrice']), lineTotal: Amount.fromJson(j['lineTotal']), attributes: [for (final a in asMapList(j['attributes'])) NameValue(str(a['name']), str(a['value']))], stockStatus: str(s['status'], 'instock'), stockQuantity: intOrNull(s['quantity']), soldIndividually: boolOf(j['soldIndividually']), backorder: boolOf(j['backorder']));
  }
}

class CartCoupon {
  const CartCoupon({required this.code, required this.discount, required this.formatted});
  final String code;
  final int discount;
  final String formatted;
}

class CartFee {
  const CartFee(this.name, this.amount, this.formatted);
  final String name;
  final int amount;
  final String formatted;
}

class CartTotals {
  const CartTotals({this.subtotal = 0, this.discount = 0, this.shipping = 0, this.tax = 0, this.total = 0, this.fees = const [], this.formatted = const {}});
  final int subtotal;
  final int discount;
  final int shipping;
  final int tax;
  final int total;
  final List<CartFee> fees;
  /// keys: subtotal, discount, shipping, tax, total
  final Map<String, String> formatted;
  String f(String key) => formatted[key] ?? '';
  factory CartTotals.fromJson(Object? v) {
    final j = asMap(v);
    return CartTotals(subtotal: intOf(j['subtotal']), discount: intOf(j['discount']), shipping: intOf(j['shipping']), tax: intOf(j['tax']), total: intOf(j['total']), fees: [for (final f in asMapList(j['fees'])) CartFee(str(f['name']), intOf(f['amount']), str(f['formatted']))], formatted: strMap(j['formatted']));
  }
}

class ShippingRate {
  const ShippingRate({required this.id, required this.label, this.cost = 0, this.formatted = '', this.selected = false, this.methodId = ''});
  final String id;
  final String label;
  final int cost;
  final String formatted;
  final bool selected;
  final String methodId;
}

class ShippingPackage {
  const ShippingPackage({required this.id, this.name = '', this.rates = const []});
  final String id;
  final String name;
  final List<ShippingRate> rates;
  ShippingRate? get selected {
    for (final r in rates) {
      if (r.selected) return r;
    }
    return null;
  }
}

/// `freeShipping` of a cart response (docs/CART_CHECKOUT_LAYOUTS.md §9; minor units). Parsed defensively: a missing, null or
/// malformed value, a missing / non-positive threshold, is "no free-shipping rule" (null on the cart), never an error.
class FreeShipping {
  const FreeShipping({required this.threshold, this.remaining = 0, this.qualified = false});
  final int threshold;
  final int remaining;
  final bool qualified;

  /// share of the threshold already reached, 0..1 (1 once qualified)
  double get progress {
    if (qualified) return 1;
    return ((threshold - remaining) / threshold).clamp(0.0, 1.0).toDouble();
  }

  static FreeShipping? tryParse(Object? v) {
    if (v is! Map) return null;
    final threshold = intOrNull(v['threshold']);
    if (threshold == null || threshold <= 0) return null;
    final qualified = boolOf(v['qualified']);
    final remaining = qualified ? 0 : (intOrNull(v['remaining']) ?? 0).clamp(0, threshold).toInt();
    return FreeShipping(threshold: threshold, remaining: remaining, qualified: qualified);
  }
}

class CartNotice {
  const CartNotice(this.type, this.text);
  /// error | notice | success
  final String type;
  final String text;
}

class Cart {
  const Cart({this.token, this.items = const [], this.coupons = const [], this.totals = const CartTotals(), this.count = 0, this.needsShipping = false, this.needsPayment = true, this.shippingAddress = const Address(), this.packages = const [], this.billing = const Address(), this.shippingCustomer = const Address(), this.crossSells = const [], this.notices = const [], this.currency = const CurrencyInfo(), this.freeShipping});
  final String? token;
  final List<CartItem> items;
  final List<CartCoupon> coupons;
  final CartTotals totals;
  /// number of units
  final int count;
  final bool needsShipping;
  final bool needsPayment;
  /// address used to calculate shipping (country/state/postcode/city enough)
  final Address shippingAddress;
  final List<ShippingPackage> packages;
  final Address billing;
  final Address shippingCustomer;
  final List<Product> crossSells;
  final List<CartNotice> notices;
  final CurrencyInfo currency;
  /// null: the server sent none, or there is no applicable free-shipping rule
  final FreeShipping? freeShipping;
  bool get isEmpty => items.isEmpty;

  /// Σ (regular − price) × qty over the lines on sale (minor units)
  int get lineSavings => items.fold<int>(0, (sum, i) => sum + i.saving);

  /// what coupons took off: the cart's discount total, else the sum of the coupons
  int get couponSavings => totals.discount > 0 ? totals.discount : coupons.fold<int>(0, (sum, c) => sum + (c.discount > 0 ? c.discount : 0));

  /// "You saved": coupon discounts + sale savings (0 = nothing to show)
  int get savings => lineSavings + couponSavings;
  static const empty = Cart();

  factory Cart.fromJson(JsonMap j) {
    final ship = asMap(j['shipping']);
    final cust = asMap(j['customer']);
    return Cart(
      token: strOrNull(j['token']), items: [for (final i in asMapList(j['items'])) CartItem.fromJson(i)],
      coupons: [for (final c in asMapList(j['coupons'])) CartCoupon(code: str(c['code']), discount: intOf(c['discount']), formatted: str(c['formatted']))],
      totals: CartTotals.fromJson(j['totals']), count: intOf(j['count']), needsShipping: boolOf(j['needsShipping']), needsPayment: boolOf(j['needsPayment'], true),
      shippingAddress: Address.fromJson(asMap(ship['address'])),
      packages: [for (final p in asMapList(ship['packages'])) ShippingPackage(id: str(p['id']), name: str(p['name']), rates: [for (final r in asMapList(p['rates'])) ShippingRate(id: str(r['id']), label: str(r['label']), cost: intOf(r['cost']), formatted: str(r['formatted']), selected: boolOf(r['selected']), methodId: str(r['methodId']))])],
      billing: Address.fromJson(asMap(cust['billing'])), shippingCustomer: Address.fromJson(asMap(cust['shipping'])),
      crossSells: [for (final p in asMapList(j['crossSells'])) Product.fromJson(p)], notices: [for (final n in asMapList(j['notices'])) CartNotice(str(n['type']), str(n['text']))], currency: CurrencyInfo.fromJson(j['currency']), freeShipping: FreeShipping.tryParse(j['freeShipping']),
    );
  }
}
