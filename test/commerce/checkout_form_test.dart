import 'package:appcanvas_app/core/models/account.dart';
import 'package:appcanvas_app/features/commerce/checkout/checkout_form.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart';

CheckoutFormModel model({bool loggedIn = false, bool requirePhone = false, bool guestCheckout = true, bool registration = true, bool registrationRequired = false, bool termsRequired = false, bool shipToBillingOnly = false, bool needsShipping = true}) =>
    CheckoutFormModel(
      info: checkoutInfoFixture(guestCheckout: guestCheckout, registration: registration, registrationRequired: registrationRequired, termsRequired: termsRequired, shipToBillingOnly: shipToBillingOnly, extraBilling: [
        {'key': 'billing_vat', 'label': 'VAT number', 'type': 'text', 'required': false, 'priority': 120},
      ]),
      loggedIn: loggedIn,
      requirePhone: requirePhone,
      needsShipping: needsShipping,
    );

void fillBilling(CheckoutFormModel m, {String country = 'US', String state = 'CA'}) {
  m.prefill('billing', Address(firstName: 'Sam', lastName: 'Shopper', address1: '1 Market St', city: 'SF', country: country, state: state, postcode: '94105', email: 'sam@example.com'));
}

void main() {
  group('defaults', () {
    test('preselects the chosen gateway and starts with billing only', () {
      final m = model();
      expect(m.paymentMethod, 'cod');
      expect(m.shipToDifferent, isFalse);
      expect(m.activeGroups, ['billing', 'order']);
      expect(m.createAccount, isFalse);
    });

    test('account creation is forced when guest checkout is off and registration is on', () {
      final m = model(guestCheckout: false);
      expect(m.mustCreateAccount, isTrue);
      expect(m.createAccount, isTrue);
      expect(m.activeGroups, contains('account'));
      expect(model(loggedIn: true, guestCheckout: false).canCreateAccount, isFalse);
    });
  });

  group('country locale rules', () {
    test('US: state is a dropdown of the states with the locale label', () {
      final m = model()..set('billing_country', 'US');
      final state = m.fieldsFor('billing').firstWhere((f) => f.suffix == 'state');
      expect(state.kind, 'select');
      expect(state.options.map((o) => o.value), ['CA', 'NY']);
      expect(state.required, isTrue);
      expect(m.fieldsFor('billing').firstWhere((f) => f.suffix == 'postcode').label, 'ZIP Code');
    });

    test('GB: state becomes an optional text field labelled County', () {
      final m = model()..set('billing_country', 'GB');
      final state = m.fieldsFor('billing').firstWhere((f) => f.suffix == 'state');
      expect(state.kind, 'text');
      expect(state.required, isFalse);
      expect(state.label, 'County');
    });

    test('AF: state is hidden; country options follow billing/shipping availability', () {
      final m = model()..set('billing_country', 'AF');
      expect(m.fieldsFor('billing').any((f) => f.suffix == 'state'), isFalse);
      final billingCountries = m.fieldsFor('billing').firstWhere((f) => f.suffix == 'country').options.map((o) => o.value);
      final shippingCountries = m.fieldsFor('shipping').firstWhere((f) => f.suffix == 'country').options.map((o) => o.value);
      expect(billingCountries, contains('AF'));
      expect(shippingCountries, isNot(contains('AF')));
    });

    test('changing the country clears a state that does not exist there and reports a location change', () {
      final m = model();
      fillBilling(m);
      expect(m.set('billing_country', 'GB'), isTrue);
      expect(m.value('billing_state'), '');
      expect(m.set('billing_first_name', 'Al'), isFalse);
      expect(m.set('billing_postcode', '10001'), isTrue);
    });
  });

  group('required / hidden fields', () {
    test('email required for guests, phone required with requirePhone', () {
      final guest = model(requirePhone: true);
      expect(guest.fieldsFor('billing').firstWhere((f) => f.suffix == 'email').required, isTrue);
      expect(guest.fieldsFor('billing').firstWhere((f) => f.suffix == 'phone').required, isTrue);
      expect(model().fieldsFor('billing').firstWhere((f) => f.suffix == 'phone').required, isFalse);
    });

    test('validate flags empty required fields, bad email/phone and missing terms', () {
      final m = model(termsRequired: true, requirePhone: true)
        ..set('billing_email', 'nope')
        ..set('billing_phone', 'abc');
      final errors = m.validate();
      expect(errors['billing_first_name']?.kind, FormErrorKind.required);
      expect(errors['billing_email']?.kind, FormErrorKind.email);
      expect(errors['billing_phone']?.kind, FormErrorKind.phone);
      expect(errors['terms']?.kind, FormErrorKind.terms);
      expect(errors.containsKey('billing_vat'), isFalse);
    });

    test('a complete form validates; state must be a listed option', () {
      final m = model();
      fillBilling(m);
      expect(m.validate(), isEmpty);
      m.values['billing_state'] = 'ZZ';
      expect(m.validate()['billing_state']?.kind, FormErrorKind.option);
    });

    test('account password needs 8+ characters when creating an account', () {
      final m = model()..createAccount = true;
      fillBilling(m);
      m.set('account_password', 'short');
      expect(m.validate()['account_password']?.kind, FormErrorKind.password);
      m.set('account_password', 'long enough');
      expect(m.validate(), isEmpty);
      expect(m.toRequest().accountPassword, 'long enough');
      expect(m.toRequest().createAccount, isTrue);
    });

    test('section-scoped validation leaves other sections alone', () {
      final m = model(termsRequired: true);
      final errors = m.validate(sections: {'payment'});
      expect(errors.keys, ['terms']);
      m.validate(sections: {'address'});
      expect(m.errors.containsKey('terms'), isTrue);
      expect(m.errors.containsKey('billing_first_name'), isTrue);
    });

    test('payment method required when the cart needs payment', () {
      final m = model()..paymentMethod = null;
      fillBilling(m);
      expect(m.validate()['payment_method']?.kind, FormErrorKind.payment);
      m.needsPayment = false;
      expect(m.validate(), isEmpty);
      expect(m.toRequest().paymentMethod, '');
    });
  });

  group('ship to a different address', () {
    test('shipping fields join the request only when toggled', () {
      final m = model();
      fillBilling(m);
      expect(m.toRequest().shipping, isNull);
      m.shipToDifferent = true;
      expect(m.activeGroups, contains('shipping'));
      expect(m.validate().keys, contains('shipping_first_name'));
      m.prefill('shipping', const Address(firstName: 'Kim', lastName: 'K', address1: '2 Main', city: 'NYC', state: 'NY', postcode: '10001', country: 'US'));
      expect(m.validate(), isEmpty);
      final r = m.toRequest();
      expect(r.shipToDifferent, isTrue);
      expect(r.shipping?['firstName'], 'Kim');
      expect(r.shipping?['state'], 'NY');
    });

    test('shipToBillingOnly and virtual carts hide the toggle', () {
      expect(model(shipToBillingOnly: true).showShipToDifferent, isFalse);
      final virtual = model(needsShipping: false)..shipToDifferent = true;
      expect(virtual.usesShippingAddress, isFalse);
    });
  });

  group('request + server errors', () {
    test('toRequest maps checkout field keys to Address keys and passes third-party fields', () {
      final m = model();
      fillBilling(m);
      m
        ..set('billing_vat', 'GB123')
        ..set('order_comments', ' ring twice ');
      final r = m.toRequest().toJson();
      expect(r['billing']['firstName'], 'Sam');
      expect(r['billing']['address1'], '1 Market St');
      expect(r['billing']['email'], 'sam@example.com');
      expect(r['fields'], {'billing_vat': 'GB123'});
      expect(r['note'], 'ring twice');
      expect(r['paymentMethod'], 'cod');
    });

    test('fingerprint changes with the payload and the user', () {
      final m = model();
      fillBilling(m);
      final a = m.fingerprint();
      expect(m.fingerprint(), a);
      expect(m.fingerprint(userId: 5), isNot(a));
      m.set('billing_city', 'Oakland');
      expect(m.fingerprint(), isNot(a));
    });

    test('422 field errors land on their keys; first error follows display order', () {
      final m = model(termsRequired: true);
      m.applyServerErrors({'terms': 'Accept', 'billing_postcode': 'Invalid ZIP', 'billing_first_name': 'Required'});
      expect(m.errors['billing_postcode']?.message, 'Invalid ZIP');
      expect(m.firstErrorKey(), 'billing_first_name');
      expect(CheckoutFormModel.sectionOf('terms'), 'payment');
      expect(CheckoutFormModel.sectionOf('billing_postcode'), 'address');
      expect(CheckoutFormModel.sectionOf('shipping_method'), 'shipping');
      m.set('billing_postcode', '94105');
      expect(m.errors.containsKey('billing_postcode'), isFalse);
    });
  });
}
