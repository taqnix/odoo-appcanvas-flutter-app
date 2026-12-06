import '../json.dart';
import 'order.dart';
import 'cart.dart';

class FieldOption {
  const FieldOption(this.value, this.label);
  final String value;
  final String label;
}

class CheckoutField {
  const CheckoutField({required this.key, required this.label, this.type = 'text', this.required = false, this.options = const [], this.defaultValue = '', this.placeholder = '', this.priority = 50, this.validate = const [], this.autocomplete = '', this.hidden = false});
  /// Checkout field key, e.g. billing_first_name (also the key in 422 error maps)
  final String key;
  final String label;
  /// text | email | tel | textarea | select | country | state | checkbox | password | …
  final String type;
  final bool required;
  final List<FieldOption> options;
  final String defaultValue;
  final String placeholder;
  final int priority;
  final List<String> validate;
  final String autocomplete;
  final bool hidden;
  factory CheckoutField.fromJson(JsonMap j) => CheckoutField(key: str(j['key']), label: str(j['label']), type: str(j['type'], 'text'), required: boolOf(j['required']), options: [for (final o in asMapList(j['options'])) FieldOption(str(o['value']), str(o['label']))], defaultValue: str(j['default']), placeholder: str(j['placeholder']), priority: intOf(j['priority'], 50), validate: [for (final v in asList<Object?>(j['validate'])) v.toString()], autocomplete: str(j['autocomplete']), hidden: boolOf(j['hidden']));
}

class StateInfo {
  const StateInfo(this.code, this.name);
  final String code;
  final String name;
}

class CountryInfo {
  const CountryInfo({required this.code, required this.name, this.billing = true, this.shipping = true, this.states = const [], this.locale = const {}});
  final String code;
  final String name;
  final bool billing;
  final bool shipping;
  final List<StateInfo> states;
  /// per-field overrides {postcode:{label,required,hidden}, state:{…}, …}
  final JsonMap locale;
  factory CountryInfo.fromJson(JsonMap j) => CountryInfo(code: str(j['code']), name: str(j['name']), billing: boolOf(j['billing'], true), shipping: boolOf(j['shipping'], true), states: [for (final s in asMapList(j['states'])) StateInfo(str(s['code']), str(s['name']))], locale: asMap(j['locale']));
}

class Gateway {
  const Gateway({required this.id, required this.title, this.description = '', this.icon, this.chosen = false, this.native = true});
  final String id;
  final String title;
  final String description;
  final String? icon;
  final bool chosen;
  /// true → completes inside the app (cod, bacs, cheque); false → opens the payment page in a WebView
  final bool native;
  factory Gateway.fromJson(JsonMap j) => Gateway(id: str(j['id']), title: str(j['title']), description: str(j['description']), icon: strOrNull(j['icon']), chosen: boolOf(j['chosen']), native: str(asMap(j['supportsApp'])['type'], 'none') == 'none');
}

class CheckoutInfo {
  const CheckoutInfo({this.billing = const [], this.shipping = const [], this.account = const [], this.order = const [], this.countries = const [], this.gateways = const [], this.termsRequired = false, this.termsText = '', this.termsUrl, this.privacyText = '', this.orderNotes = true, this.couponsEnabled = true, this.guestCheckout = true, this.registrationEnabled = false, this.registrationRequired = false, this.shipToDifferentDefault = false, this.shipToBillingOnly = false, this.cart = Cart.empty, this.raw = const {}});
  final List<CheckoutField> billing;
  final List<CheckoutField> shipping;
  final List<CheckoutField> account;
  final List<CheckoutField> order;
  final List<CountryInfo> countries;
  final List<Gateway> gateways;
  final bool termsRequired;
  final String termsText;
  final String? termsUrl;
  final String privacyText;
  final bool orderNotes;
  final bool couponsEnabled;
  final bool guestCheckout;
  final bool registrationEnabled;
  final bool registrationRequired;
  final bool shipToDifferentDefault;
  final bool shipToBillingOnly;
  final Cart cart;
  final JsonMap raw;
  factory CheckoutInfo.fromJson(JsonMap j) {
    List<CheckoutField> fields(Object? v) => [for (final f in asMapList(v)) CheckoutField.fromJson(f)]..sort((a, b) => a.priority.compareTo(b.priority));
    final f = asMap(j['fields']);
    final t = asMap(j['terms']);
    final r = asMap(j['registration']);
    return CheckoutInfo(
      billing: fields(f['billing']), shipping: fields(f['shipping']), account: fields(f['account']), order: fields(f['order']),
      countries: [for (final c in asMapList(j['countries'])) CountryInfo.fromJson(c)], gateways: [for (final g in asMapList(j['gateways'])) Gateway.fromJson(g)],
      termsRequired: boolOf(t['required']), termsText: str(t['text']), termsUrl: strOrNull(t['url']), privacyText: str(j['privacyText']), orderNotes: boolOf(j['orderNotes'], true), couponsEnabled: boolOf(j['coupons'], true),
      guestCheckout: boolOf(j['guestCheckout'], true), registrationEnabled: boolOf(r['enabled']), registrationRequired: boolOf(r['required']), shipToDifferentDefault: boolOf(j['shipToDifferentDefault']), shipToBillingOnly: boolOf(j['shipToBillingOnly']),
      cart: j['cart'] is Map ? Cart.fromJson(asMap(j['cart'])) : Cart.empty, raw: j,
    );
  }
}

/// Body of `POST /checkout`.
class CheckoutRequest {
  const CheckoutRequest({required this.billing, this.shipping, this.shipToDifferent = false, required this.paymentMethod, this.note = '', this.terms = false, this.createAccount = false, this.accountPassword, this.fields = const {}});
  final JsonMap billing;
  final JsonMap? shipping;
  final bool shipToDifferent;
  final String paymentMethod;
  final String note;
  final bool terms;
  final bool createAccount;
  final String? accountPassword;
  /// extra third-party checkout fields {wcFieldKey: value}
  final JsonMap fields;
  JsonMap toJson() => {'billing': billing, if (shipping != null) 'shipping': shipping, 'shipToDifferent': shipToDifferent, 'paymentMethod': paymentMethod, if (note.isNotEmpty) 'note': note, 'terms': terms, if (createAccount) 'createAccount': true, if (createAccount && accountPassword != null) 'account': {'password': accountPassword}, if (fields.isNotEmpty) 'fields': fields};
}

class CheckoutResult {
  const CheckoutResult({required this.order, this.paymentType = 'none', this.paymentUrl, this.returnUrl, this.statusUrl, this.replayed = false, this.auth});
  final Order order;
  /// none → done; webview → open [paymentUrl] and wait for appcanvas://order-complete
  final String paymentType;
  final String? paymentUrl;
  final String? returnUrl;
  final String? statusUrl;
  final bool replayed;
  /// set when the checkout created/signed in an account
  final JsonMap? auth;
  bool get needsWebview => paymentType == 'webview' && paymentUrl != null;
  factory CheckoutResult.fromJson(JsonMap j, {bool replayed = false}) {
    final p = asMap(j['payment']);
    return CheckoutResult(order: Order.fromJson(asMap(j['order'])), paymentType: str(p['type'], 'none'), paymentUrl: strOrNull(p['url']), returnUrl: strOrNull(p['returnUrl']), statusUrl: strOrNull(p['statusUrl']), replayed: replayed, auth: j['auth'] is Map ? asMap(j['auth']) : null);
  }
}

class PayStatus {
  const PayStatus({required this.id, this.status = '', this.statusLabel = '', this.paid = false, this.needsPayment = false});
  final int id;
  final String status;
  final String statusLabel;
  final bool paid;
  final bool needsPayment;
  factory PayStatus.fromJson(JsonMap j) => PayStatus(id: intOf(j['id']), status: str(j['status']), statusLabel: str(j['statusLabel']), paid: boolOf(j['paid']), needsPayment: boolOf(j['needsPayment']));
}
