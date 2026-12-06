// Checkout form state + validation (pure Dart, unit-tested). Field keys are the API's checkout keys (`billing_first_name` …),
// which are also the keys of the 422 error map, so server errors land on the right input.
import 'dart:convert';

import '../../../core/json.dart';
import '../../../core/models/account.dart';
import '../../../core/models/checkout.dart';

/// camelCase Address key ← checkout field suffix.
const addressSuffixes = <String, String>{
  'first_name': 'firstName',
  'last_name': 'lastName',
  'company': 'company',
  'address_1': 'address1',
  'address_2': 'address2',
  'city': 'city',
  'state': 'state',
  'postcode': 'postcode',
  'country': 'country',
  'phone': 'phone',
  'email': 'email',
};

/// Fields whose change re-prices shipping.
const locationSuffixes = {'country', 'state', 'postcode', 'city'};

/// Form groups in display order.
const checkoutGroups = ['billing', 'shipping', 'account', 'order'];

/// Error kinds the UI translates; [FormError.message] carries a server message instead.
enum FormErrorKind { required, email, phone, password, option, payment, terms, server }

class FormError {
  const FormError(this.kind, [this.message = '']);
  const FormError.server(this.message) : kind = FormErrorKind.server;
  final FormErrorKind kind;
  final String message;
}

/// A checkout field after country locale overrides and block props were applied.
class ResolvedField {
  const ResolvedField({required this.field, required this.group, required this.label, required this.required, required this.kind, this.options = const []});
  final CheckoutField field;
  final String group;
  final String label;
  final bool required;
  /// text | email | tel | textarea | select | checkbox | password
  final String kind;
  final List<FieldOption> options;
  String get key => field.key;
  String get suffix => field.key.startsWith('${group}_') ? field.key.substring(group.length + 1) : field.key;
}

class CheckoutFormModel {
  CheckoutFormModel({required this.info, this.loggedIn = false, this.requirePhone = false, this.orderNotes = true, bool? needsShipping})
      : needsShipping = needsShipping ?? info.cart.needsShipping,
        shipToDifferent = !info.shipToBillingOnly && info.shipToDifferentDefault {
    for (final group in checkoutGroups) {
      for (final f in _raw(group)) {
        if (f.defaultValue.isNotEmpty) values[f.key] = f.defaultValue;
      }
    }
    Gateway? chosen;
    for (final g in info.gateways) {
      if (g.chosen) chosen = g;
    }
    paymentMethod = chosen?.id ?? (info.gateways.isEmpty ? null : info.gateways.first.id);
    createAccount = mustCreateAccount;
  }

  final CheckoutInfo info;
  bool loggedIn;
  final bool requirePhone;
  final bool orderNotes;
  /// live value from the cart (a coupon/rate change can flip it)
  bool needsShipping;
  bool needsPayment = true;
  bool shipToDifferent;
  String? paymentMethod;
  bool terms = false;
  late bool createAccount;
  final Map<String, String> values = {};
  final Map<String, FormError> errors = {};

  bool get showShipToDifferent => needsShipping && !info.shipToBillingOnly;
  bool get usesShippingAddress => showShipToDifferent && shipToDifferent;
  bool get canCreateAccount => !loggedIn && info.registrationEnabled;
  bool get mustCreateAccount => canCreateAccount && (info.registrationRequired || !info.guestCheckout);
  bool get showOrderNotes => orderNotes && info.orderNotes;

  List<CheckoutField> _raw(String group) => switch (group) {
        'billing' => info.billing,
        'shipping' => info.shipping,
        'account' => info.account,
        'order' => info.order.isEmpty ? const [CheckoutField(key: 'order_comments', label: '', type: 'textarea')] : info.order,
        _ => const [],
      };

  /// Groups shown right now.
  List<String> get activeGroups => [
        'billing',
        if (usesShippingAddress) 'shipping',
        if (canCreateAccount && createAccount) 'account',
        if (showOrderNotes) 'order',
      ];

  String value(String key) => values[key] ?? '';

  List<CountryInfo> countriesFor(String group) => [for (final c in info.countries) if (group == 'shipping' ? c.shipping : c.billing) c];

  CountryInfo? countryOf(String group) {
    final code = value('${group}_country');
    for (final c in info.countries) {
      if (c.code == code) return c;
    }
    return null;
  }

  /// Visible fields of [group] with the selected country's locale overrides (label/required/hidden) applied.
  List<ResolvedField> fieldsFor(String group) {
    final country = (group == 'billing' || group == 'shipping') ? countryOf(group) : null;
    final out = <ResolvedField>[];
    for (final f in _raw(group)) {
      final suffix = f.key.startsWith('${group}_') ? f.key.substring(group.length + 1) : f.key;
      final locale = asMap(country?.locale[suffix]);
      final hidden = locale.containsKey('hidden') ? boolOf(locale['hidden']) : f.hidden;
      if (hidden) continue;
      var required = locale.containsKey('required') ? boolOf(locale['required']) : f.required;
      if (suffix == 'phone' && requirePhone && group == 'billing') required = true;
      if (suffix == 'email' && group == 'billing' && !loggedIn) required = true;
      if (group == 'account' && suffix == 'password') required = true;
      final label = strOrNull(locale['label']) ?? f.label;
      var kind = f.type;
      var options = f.options;
      switch (f.type) {
        case 'country':
          kind = 'select';
          options = [for (final c in countriesFor(group)) FieldOption(c.code, c.name)];
        case 'state':
          final states = country?.states ?? const <StateInfo>[];
          if (states.isEmpty) {
            kind = 'text';
          } else {
            kind = 'select';
            options = [for (final s in states) FieldOption(s.code, s.name)];
          }
        case 'radio':
          kind = 'select';
        case 'text' || 'email' || 'tel' || 'textarea' || 'select' || 'checkbox' || 'password':
          kind = f.type;
        default:
          kind = f.options.isNotEmpty ? 'select' : 'text';
      }
      out.add(ResolvedField(field: f, group: group, label: label, required: required, kind: kind, options: options));
    }
    return out;
  }

  /// Sets a value and clears its error. Returns true when the change affects shipping prices.
  bool set(String key, String v) {
    final old = value(key);
    values[key] = v;
    errors.remove(key);
    for (final group in const ['billing', 'shipping']) {
      if (key == '${group}_country' && old != v) {
        final states = countryOf(group)?.states ?? const <StateInfo>[];
        final state = value('${group}_state');
        if (state.isNotEmpty && (states.isEmpty || !states.any((s) => s.code == state))) values['${group}_state'] = '';
        errors.remove('${group}_state');
        errors.remove('${group}_postcode');
      }
    }
    return old != v && isLocationKey(key);
  }

  bool isLocationKey(String key) {
    for (final group in const ['billing', 'shipping']) {
      if (key.startsWith('${group}_') && locationSuffixes.contains(key.substring(group.length + 1))) return true;
    }
    return false;
  }

  /// Fills empty fields of [group] from an address (or all fields when [overwrite]).
  void prefill(String group, Address a, {bool overwrite = false}) {
    final map = a.toJson();
    for (final e in addressSuffixes.entries) {
      final v = str(map[e.value]);
      final key = '${group}_${e.key}';
      if (v.isEmpty) continue;
      if (overwrite || value(key).isEmpty) {
        values[key] = v;
        errors.remove(key);
      }
    }
  }

  Address addressOf(String group) {
    String v(String suffix) => value('${group}_$suffix');
    return Address(
      firstName: v('first_name'), lastName: v('last_name'), company: v('company'), address1: v('address_1'), address2: v('address_2'),
      city: v('city'), state: v('state'), postcode: v('postcode'), country: v('country'), phone: v('phone'),
      email: group == 'billing' && v('email').isNotEmpty ? v('email') : null,
    );
  }

  JsonMap _addressJson(String group) {
    final shown = {for (final f in fieldsFor(group)) f.suffix};
    return {
      for (final e in addressSuffixes.entries)
        if (shown.contains(e.key) || (e.key == 'email' && group == 'billing' && value('billing_email').isNotEmpty)) e.value: value('${group}_${e.key}'),
    };
  }

  /// Third-party fields (keys that are not part of an Address and not the built-in note/account fields).
  JsonMap extraFields() {
    final out = <String, dynamic>{};
    for (final group in activeGroups) {
      for (final f in fieldsFor(group)) {
        if ((group == 'billing' || group == 'shipping') && addressSuffixes.containsKey(f.suffix)) continue;
        if (f.key == 'order_comments' || f.key == 'account_password' || f.key == 'account_username') continue;
        final v = value(f.key);
        if (v.isNotEmpty) out[f.key] = v;
      }
    }
    return out;
  }

  CheckoutRequest toRequest() {
    final password = value('account_password');
    return CheckoutRequest(
      billing: _addressJson('billing'),
      shipping: usesShippingAddress ? _addressJson('shipping') : null,
      shipToDifferent: usesShippingAddress,
      paymentMethod: needsPayment ? (paymentMethod ?? '') : '',
      note: showOrderNotes ? value('order_comments').trim() : '',
      terms: terms,
      createAccount: canCreateAccount && createAccount,
      accountPassword: (canCreateAccount && createAccount && password.isNotEmpty) ? password : null,
      fields: extraFields(),
    );
  }

  /// Stable description of what would be sent (decides whether a retry may reuse the idempotency key).
  String fingerprint({int? userId}) => jsonEncode({'u': userId, 'r': toRequest().toJson()});

  /// Client-side validation of [sections] (address | shipping | payment; all when null). Returns the error map.
  Map<String, FormError> validate({Set<String>? sections}) {
    bool wants(String s) => sections == null || sections.contains(s);
    final checkGroups = [
      if (wants('address')) ...['billing', if (usesShippingAddress) 'shipping', if (canCreateAccount && createAccount) 'account'],
      if (wants('payment') && showOrderNotes) 'order',
    ];
    for (final key in errors.keys.toList()) {
      if (sections == null || sections.contains(sectionOf(key))) errors.remove(key);
    }
    for (final group in checkGroups) {
      for (final f in fieldsFor(group)) {
        final v = value(f.key).trim();
        final error = validateField(f, v);
        if (error != null) errors[f.key] = error;
      }
    }
    if (wants('payment')) {
      if (needsPayment && info.gateways.isNotEmpty && (paymentMethod == null || !info.gateways.any((g) => g.id == paymentMethod))) {
        errors['payment_method'] = const FormError(FormErrorKind.payment);
      }
      if (info.termsRequired && !terms) errors['terms'] = const FormError(FormErrorKind.terms);
    }
    return errors;
  }

  static final _email = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');
  static final _phone = RegExp(r'^\+?[0-9()\-.\s]{6,20}$');

  static FormError? validateField(ResolvedField f, String v) {
    if (f.kind == 'checkbox') {
      return (f.required && v != '1') ? const FormError(FormErrorKind.required) : null;
    }
    if (v.isEmpty) return f.required ? const FormError(FormErrorKind.required) : null;
    if (f.kind == 'email' || f.field.validate.contains('email')) {
      if (!_email.hasMatch(v)) return const FormError(FormErrorKind.email);
    }
    if (f.kind == 'tel' || f.field.validate.contains('phone')) {
      if (!_phone.hasMatch(v)) return const FormError(FormErrorKind.phone);
    }
    if (f.kind == 'password' && v.length < 8) return const FormError(FormErrorKind.password);
    if (f.kind == 'select' && f.options.isNotEmpty && !f.options.any((o) => o.value == v)) return const FormError(FormErrorKind.option);
    return null;
  }

  /// 422 `data.fields` (checkout field keys → messages).
  void applyServerErrors(Map<String, String> fields) {
    for (final e in fields.entries) {
      errors[e.key] = FormError.server(e.value);
    }
  }

  /// Which checkout section owns an error key.
  static String sectionOf(String key) {
    if (key == 'payment_method' || key == 'terms' || key.startsWith('order_')) return 'payment';
    if (key == 'shipping_method' || key.startsWith('shipping_method')) return 'shipping';
    return 'address';
  }

  /// First error in display order (fields of the active groups, then payment/terms, then unknown keys).
  String? firstErrorKey() {
    if (errors.isEmpty) return null;
    final order = [
      for (final group in activeGroups.where((g) => g != 'order')) ...fieldsFor(group).map((f) => f.key),
      'shipping_method',
      'payment_method',
      if (showOrderNotes) ...fieldsFor('order').map((f) => f.key),
      'terms',
    ];
    for (final key in order) {
      if (errors.containsKey(key)) return key;
    }
    return errors.keys.first;
  }
}
