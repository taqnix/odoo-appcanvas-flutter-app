// Checkout layouts (docs/CART_CHECKOUT_LAYOUTS.md §6-§8): checkout.flow progress / payment cards / address cards / sticky bar / density /
// trust row, checkout.summary variants and the three order.success looks.
import 'dart:async';

import 'package:appcanvas_app/core/models/account.dart';
import 'package:appcanvas_app/core/models/checkout.dart';
import 'package:appcanvas_app/core/models/common.dart';
import 'package:appcanvas_app/core/models/order.dart';
import 'package:appcanvas_app/engine/contracts.dart';
import 'package:appcanvas_app/engine/icons.dart';
import 'package:appcanvas_app/engine/render/edge_path.dart';
import 'package:appcanvas_app/engine/render/particles.dart';
import 'package:appcanvas_app/engine/screen/dock.dart';
import 'package:appcanvas_app/engine/app_icons.dart';
import 'package:appcanvas_app/features/commerce/checkout/checkout_cards.dart';
import 'package:appcanvas_app/features/commerce/checkout/checkout_flow.dart';
import 'package:appcanvas_app/features/commerce/checkout/checkout_progress.dart';
import 'package:appcanvas_app/features/commerce/checkout/checkout_summary.dart';
import 'package:appcanvas_app/features/commerce/common/ui.dart';
import 'package:appcanvas_app/features/commerce/orders/order_success.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';
import 'support/harness.dart';

final _place = find.byKey(const ValueKey('checkout-place'));
final _continue = find.byKey(const ValueKey('checkout-continue'));

CommerceEnv readyEnv({User? user, CheckoutInfo? info}) => CommerceEnv(cart: AsyncData(cartFixture(billing: billingUs)), user: user, info: info);

const homeAddress = Address(id: 'adr_1', label: 'Home', firstName: 'Sam', lastName: 'Shopper', address1: '1 Home Rd', city: 'SF', state: 'CA', postcode: '94105', country: 'US', isDefaultBilling: true);
const officeAddress = Address(id: 'adr_2', label: 'Office', firstName: 'Sam', lastName: 'Shopper', address1: '9 Work Ave', city: 'NYC', state: 'NY', postcode: '10001', country: 'US');

Future<void> tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pump();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

/// The flow inside a Scaffold with a screen dock (what ScreenHost builds for a checkout with `stickyPlaceOrder`).
Future<ScreenDock> pumpDocked(
  WidgetTester tester,
  CommerceEnv env, {
  Map<String, Object?> props = const {'stickyPlaceOrder': true},
  bool rtl = false,
  double textScale = 1,
  Size size = const Size(400, 900),
}) async {
  final dock = ScreenDock();
  tester.view.physicalSize = size * tester.view.devicePixelRatio;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetViewInsets);
  addTearDown(tester.view.resetPadding);
  addTearDown(tester.view.resetViewPadding);
  await tester.pumpWidget(ProviderScope(
    key: UniqueKey(),
    overrides: env.overrides,
    child: MaterialApp(
      theme: ThemeData(extensions: [const TokenExtension(FakeTokens()), const IconSetExtension('material')]),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
        child: Directionality(textDirection: rtl ? TextDirection.rtl : TextDirection.ltr, child: child!),
      ),
      home: ScreenDockScope(
        dock: dock,
        child: Scaffold(
          body: Builder(builder: (context) => SingleChildScrollView(child: block(buildCheckoutFlow, props: props)(context))),
          bottomNavigationBar: DockedBottom(dock: dock),
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
  return dock;
}

Finder inDock(Finder f) => find.descendant(of: find.byType(DockedBottom), matching: f);

void main() {
  // ------------------------------------------------------------------------------------------------ progress
  group('checkout.flow progress', () {
    testWidgets('a node without `progress` keeps the older step header (exactly as before)', (tester) async {
      await pumpCommerce(tester, readyEnv(), block(buildCheckoutFlow));
      await tester.pumpAndSettle();
      expect(find.byType(CheckoutProgress), findsNothing);
      expect(find.bySemanticsLabel('Step 1 of 3: Address'), findsOneWidget);
    });

    testWidgets('numbered: circles 1-2-3 joined by lines, the step name under the CURRENT one, completed steps with a check', (tester) async {
      await pumpCommerce(tester, readyEnv(), block(buildCheckoutFlow, props: const {'progress': 'numbered'}));
      await tester.pumpAndSettle();
      expect(find.byType(CheckoutProgress), findsOneWidget);
      expect(find.bySemanticsLabel('Step 1 of 3: Address'), findsOneWidget);
      for (final n in ['1', '2', '3']) {
        expect(find.descendant(of: find.byType(CheckoutProgress), matching: find.text(n)), findsOneWidget);
      }
      expect(find.descendant(of: find.byType(CheckoutProgress), matching: find.text('Address')), findsOneWidget);
      expect(find.descendant(of: find.byType(CheckoutProgress), matching: find.text('Delivery')), findsNothing, reason: 'only the current step is named');
      // the circles sit at the two ends of the row; the name of the first step is under it, at the start edge
      final c1 = tester.getRect(find.descendant(of: find.byType(CheckoutProgress), matching: find.text('1')));
      final name = tester.getRect(find.descendant(of: find.byType(CheckoutProgress), matching: find.text('Address')));
      expect(name.left, closeTo(c1.left - 7, 8), reason: 'start edge');
      expect(name.top, greaterThan(c1.bottom));
      expect(tester.getRect(find.byType(CheckoutProgress)).left, closeTo(0, 0.5));
      await tap(tester, _continue);
      expect(find.bySemanticsLabel('Step 2 of 3: Delivery'), findsOneWidget);
      expect(find.descendant(of: find.byType(CheckoutProgress), matching: find.byIcon(Icons.check)), findsOneWidget, reason: 'step 1 is done');
      expect(find.descendant(of: find.byType(CheckoutProgress), matching: find.text('1')), findsNothing);
      expect(find.descendant(of: find.byType(CheckoutProgress), matching: find.text('Delivery')), findsOneWidget);
      expect(find.descendant(of: find.byType(CheckoutProgress), matching: find.text('Address')), findsNothing);
      // the name of a middle step is centred under its circle (the circles run edge to edge: 3 steps = the middle of the row)
      final nameBox = tester.getRect(find.descendant(of: find.byType(CheckoutProgress), matching: find.text('Delivery')));
      final row = tester.getRect(find.byType(CheckoutProgress));
      expect(nameBox.center.dx, closeTo(row.center.dx, 1));
      // a completed step can be tapped to go back
      await tester.tap(find.descendant(of: find.byType(CheckoutProgress), matching: find.byIcon(Icons.check)));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Step 1 of 3: Address'), findsOneWidget);
    });

    testWidgets('numbered is the value for anything unknown', (tester) async {
      await pumpCommerce(tester, readyEnv(), block(buildCheckoutFlow, props: const {'progress': 'zigzag'}));
      await tester.pumpAndSettle();
      expect(find.descendant(of: find.byType(CheckoutProgress), matching: find.text('1')), findsOneWidget);
      expect(progressStyleOf('dots'), 'dots');
      expect(progressStyleOf('x'), 'numbered');
    });

    testWidgets('dots: one per step, the current one is the longer pill', (tester) async {
      await pumpCommerce(tester, readyEnv(), block(buildCheckoutFlow, props: const {'progress': 'dots'}));
      await tester.pumpAndSettle();
      Finder dots() => find.descendant(of: find.byType(CheckoutProgress), matching: find.byType(AnimatedContainer));
      expect(dots(), findsNWidgets(3));
      List<double> widths() => [for (final d in tester.widgetList<AnimatedContainer>(dots())) d.constraints!.maxWidth];
      expect(widths(), [22, 8, 8]);
      await tap(tester, _continue);
      expect(widths(), [8, 22, 8]);
      expect(find.bySemanticsLabel('Step 2 of 3: Delivery'), findsOneWidget);
    });

    testWidgets('bar: one rounded bar that fills a step at a time (animated)', (tester) async {
      await pumpCommerce(tester, readyEnv(), block(buildCheckoutFlow, props: const {'progress': 'bar'}));
      await tester.pumpAndSettle();
      double fill() => tester.widget<FractionallySizedBox>(find.descendant(of: find.byType(CheckoutProgress), matching: find.byType(FractionallySizedBox))).widthFactor!;
      expect(fill(), closeTo(1 / 3, 1e-9));
      await tester.ensureVisible(_continue);
      await tester.tap(_continue);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 125));
      expect(fill(), allOf(greaterThan(1 / 3), lessThan(2 / 3)));
      await tester.pumpAndSettle();
      expect(fill(), closeTo(2 / 3, 1e-9));
    });

    testWidgets('none: no header at all (and no gap), the steps still work', (tester) async {
      await pumpCommerce(tester, readyEnv(), block(buildCheckoutFlow, props: const {'progress': 'none'}));
      await tester.pumpAndSettle();
      expect(find.byType(CheckoutProgress), findsNothing);
      expect(find.bySemanticsLabel('Step 1 of 3: Address'), findsNothing);
      expect(find.text('Billing details'), findsOneWidget);
      await tap(tester, _continue);
      expect(find.text('Flat rate'), findsOneWidget);
    });

    testWidgets('accordion and single never show it', (tester) async {
      for (final v in ['accordion', 'single']) {
        await pumpCommerce(tester, readyEnv(), block(buildCheckoutFlow, props: {'variant': v, 'progress': 'numbered'}));
        await tester.pumpAndSettle();
        expect(find.byType(CheckoutProgress), findsNothing, reason: v);
      }
    });

    testWidgets('RTL numbered: the first step is on the right; text scale 1.5 and a phone-narrow width do not overflow', (tester) async {
      await pumpCommerce(tester, readyEnv(), block(buildCheckoutFlow, props: const {'progress': 'numbered'}), rtl: true, textScale: 1.5, size: const Size(320, 800), locale: const Locale('ar'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final one = tester.getCenter(find.descendant(of: find.byType(CheckoutProgress), matching: find.text('1')));
      final three = tester.getCenter(find.descendant(of: find.byType(CheckoutProgress), matching: find.text('3')));
      expect(one.dx, greaterThan(three.dx));
    });
  });

  // ------------------------------------------------------------------------------------------------ payment cards
  group('checkout.flow paymentStyle', () {
    testWidgets('list (default): the radio tiles of today', (tester) async {
      await pumpCommerce(tester, readyEnv(), block(buildCheckoutFlow, props: const {'variant': 'single'}));
      await tester.pumpAndSettle();
      expect(find.byType(PaymentCardTile), findsNothing);
      expect(find.widgetWithText(ChoiceTile, 'Bank transfer'), findsOneWidget);
      expect(find.widgetWithText(ChoiceTile, 'Cash on delivery'), findsOneWidget);
    });

    testWidgets('cards: full-width selectable cards with radio, icon, title and description; selecting one decides the payment method', (tester) async {
      final env = readyEnv();
      await pumpCommerce(tester, env, block(buildCheckoutFlow, props: const {'variant': 'single', 'paymentStyle': 'cards'}));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ChoiceTile, 'Bank transfer'), findsNothing);
      expect(find.byType(PaymentCardTile), findsNWidgets(2));
      expect(find.text('Bank transfer'), findsOneWidget);
      expect(find.text('Transfer to our bank account.'), findsOneWidget);
      expect(find.text('Pay when you receive the order.'), findsOneWidget);
      // the chosen gateway (cod) has the checked radio, the other the empty one
      expect(find.descendant(of: find.byType(PaymentCardTile), matching: find.byIcon(Icons.radio_button_checked)), findsOneWidget);
      expect(find.descendant(of: find.byType(PaymentCardTile), matching: find.byIcon(Icons.radio_button_unchecked)), findsOneWidget);
      // gateway glyphs: bank / cash
      expect(find.byIcon(Icons.account_balance), findsOneWidget);
      expect(find.byIcon(Icons.payments), findsOneWidget);
      // full width of the section it sits in (the section card has 14 px of padding)
      expect(tester.getRect(find.byType(PaymentCardTile).first).width, 400 - 28);
      expect(tester.getRect(find.byType(PaymentCardTile).last).width, 400 - 28);
      await tester.ensureVisible(find.text('Bank transfer'));
      await tester.tap(find.text('Bank transfer'));
      await tester.pumpAndSettle();
      expect(tester.widget<PaymentCardTile>(find.byType(PaymentCardTile).first).selected, isTrue);
      expect(tester.widget<PaymentCardTile>(find.byType(PaymentCardTile).last).selected, isFalse);
      await tester.ensureVisible(_place);
      await tester.tap(_place);
      await tester.pumpAndSettle();
      expect(env.checkout.requests.single.paymentMethod, 'bacs');
    });

    testWidgets('cards: the glyph per gateway id, the Fluent set draws its twin', (tester) async {
      expect(PaymentCardTile.glyphFor('cod'), AppIcons.payments);
      expect(PaymentCardTile.glyphFor('bacs'), AppIcons.accountBalance);
      expect(PaymentCardTile.glyphFor('stripe'), AppIcons.creditCard);
      await pumpCommerce(tester, readyEnv(), block(buildCheckoutFlow, props: const {'variant': 'single', 'paymentStyle': 'cards'}), iconSet: 'fluent');
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.payments), findsNothing);
      expect(find.byIcon(resolveNamedIcon(AppIcons.payments, 'fluent')), findsOneWidget);
    });

    testWidgets('cards in RTL at text scale 1.5: no overflow, radio at the start (right)', (tester) async {
      await pumpCommerce(tester, readyEnv(), block(buildCheckoutFlow, props: const {'variant': 'single', 'paymentStyle': 'cards'}), rtl: true, textScale: 1.5, locale: const Locale('ar'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final radio = tester.getCenter(find.descendant(of: find.byType(PaymentCardTile), matching: find.byIcon(Icons.radio_button_checked)));
      expect(radio.dx, greaterThan(200));
    });
  });

  // ------------------------------------------------------------------------------------------------ address cards
  group('checkout.flow addressStyle', () {
    Future<CommerceEnv> pumpAddresses(WidgetTester tester, {User? user = shopper, List<Address> saved = const [homeAddress, officeAddress], String style = 'cards', bool rtl = false, double textScale = 1}) async {
      final env = CommerceEnv(user: user, saved: saved);
      await pumpCommerce(tester, env, (context) => CheckoutFlowView(variant: 'single', addressStyle: style, repriceDelay: const Duration(milliseconds: 10)), rtl: rtl, textScale: textScale);
      await tester.pumpAndSettle();
      return env;
    }

    testWidgets('a signed-in shopper with saved addresses gets selectable cards + "Add new address" instead of the form', (tester) async {
      await pumpAddresses(tester);
      expect(find.byType(AddressCardTile), findsNWidgets(2));
      expect(find.byType(AddAddressCard), findsOneWidget);
      expect(find.text('Add new address'), findsOneWidget);
      expect(find.text('Home'), findsOneWidget);
      expect(find.text('Office'), findsOneWidget);
      expect(find.text('Default'), findsOneWidget, reason: 'the billing default is marked');
      // the address line is a first-strong isolate: a Latin address keeps its order inside right-to-left text
      expect(find.text('\u20681 Home Rd, SF, CA, 94105, US\u2069'), findsOneWidget);
      // the default is chosen; the form is not drawn
      expect(tester.widget<AddressCardTile>(find.byType(AddressCardTile).first).selected, isTrue);
      expect(tester.widget<AddressCardTile>(find.byType(AddressCardTile).last).selected, isFalse);
      expect(find.widgetWithText(TextField, 'Street address *'), findsNothing);
      expect(find.text('Use a saved address'), findsNothing, reason: 'the cards are the picker');
    });

    testWidgets('picking another card fills the order with it and re-prices shipping; the order is placed with that address', (tester) async {
      final env = await pumpAddresses(tester);
      await tester.tap(find.text('Office'));
      await tester.pumpAndSettle();
      expect(tester.widget<AddressCardTile>(find.byType(AddressCardTile).last).selected, isTrue);
      expect(tester.widget<AddressCardTile>(find.byType(AddressCardTile).first).selected, isFalse);
      expect(env.cart.lastBilling?.state, 'NY');
      await tester.ensureVisible(_place);
      await tester.tap(_place);
      await tester.pumpAndSettle();
      final billing = env.checkout.requests.single.billing;
      expect(billing['address1'], '9 Work Ave');
      expect(billing['postcode'], '10001');
      expect(billing['email'], 'shopper@example.com');
    });

    testWidgets('"Add new address" reveals the form with the address details empty (name stays), and the typed address is what is sent', (tester) async {
      final env = await pumpAddresses(tester);
      await tester.tap(find.text('Add new address'));
      await tester.pumpAndSettle();
      expect(tester.widget<AddAddressCard>(find.byType(AddAddressCard)).selected, isTrue);
      expect(tester.widgetList<AddressCardTile>(find.byType(AddressCardTile)).every((c) => !c.selected), isTrue);
      final street = find.widgetWithText(TextField, 'Street address *');
      expect(street, findsOneWidget);
      expect(tester.widget<TextField>(street).controller!.text, isEmpty);
      expect(tester.widget<TextField>(find.widgetWithText(TextField, 'First name *')).controller!.text, 'Sam');
      await tester.enterText(street, '3 New Street');
      await tester.enterText(find.widgetWithText(TextField, 'Town / City *'), 'Oakland');
      await tester.enterText(find.widgetWithText(TextField, 'ZIP Code *'), '94601');
      await tester.ensureVisible(find.text('State *'));
      await tester.tap(find.widgetWithText(InkWell, 'State *'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('California'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(_place);
      await tester.tap(_place);
      await tester.pumpAndSettle();
      expect(env.checkout.requests.single.billing['address1'], '3 New Street');
      expect(env.checkout.requests.single.billing['city'], 'Oakland');
    });

    testWidgets('choosing a saved card again hides the form and restores that address', (tester) async {
      final env = await pumpAddresses(tester);
      await tester.tap(find.text('Add new address'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, 'Street address *'), findsOneWidget);
      await tester.tap(find.text('Home'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, 'Street address *'), findsNothing);
      await tester.ensureVisible(_place);
      await tester.tap(_place);
      await tester.pumpAndSettle();
      expect(env.checkout.requests.single.billing['address1'], '1 Home Rd');
    });

    testWidgets('a required field the saved address does not fill stays on screen; a server error on a hidden field opens it', (tester) async {
      final env = CommerceEnv(user: shopper, saved: const [Address(id: 'a', label: 'Home', firstName: 'Sam', lastName: 'Shopper', address1: '1 Home Rd', city: 'SF', state: 'CA', country: 'US', isDefaultBilling: true)]);
      await pumpCommerce(tester, env, (context) => const CheckoutFlowView(variant: 'single', addressStyle: 'cards'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, 'ZIP Code *'), findsOneWidget, reason: 'the saved address has no postcode');
      expect(find.widgetWithText(TextField, 'Street address *'), findsNothing);
      await tester.ensureVisible(_place);
      await tester.tap(_place);
      await tester.pumpAndSettle();
      expect(env.checkout.requests, isEmpty);
      expect(find.text('This field is required'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, 'ZIP Code *'), '94105');
      // the server rejects the street line
      env.checkout.onPlace = (r, k, a) async => throw ApiException(code: 'appcanvas_checkout_invalid', message: 'Fix it', status: 422, fields: const {'billing_address_1': 'Street not found.'});
      await tester.ensureVisible(_place);
      await tester.tap(_place);
      await tester.pumpAndSettle();
      expect(find.text('Street not found.'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'Street address *'), findsOneWidget, reason: 'the field with the error is shown');
    });

    testWidgets('guests and shoppers without saved addresses get the form; style form keeps the picker button', (tester) async {
      await pumpAddresses(tester, user: null);
      expect(find.byType(AddressCardTile), findsNothing);
      expect(find.widgetWithText(TextField, 'Street address *'), findsOneWidget);
      await pumpAddresses(tester, saved: const []);
      expect(find.byType(AddressCardTile), findsNothing);
      expect(find.widgetWithText(TextField, 'Street address *'), findsOneWidget);
      await pumpAddresses(tester, style: 'form');
      expect(find.byType(AddressCardTile), findsNothing);
      expect(find.text('Use a saved address'), findsOneWidget);
    });

    testWidgets('ship to a different address: the shipping group gets its own cards (its default)', (tester) async {
      final env = CommerceEnv(user: shopper, saved: const [homeAddress, Address(id: 'adr_3', label: 'Depot', firstName: 'Sam', lastName: 'Shopper', address1: '5 Depot Rd', city: 'LA', state: 'CA', postcode: '90001', country: 'US', isDefaultShipping: true)]);
      await pumpCommerce(tester, env, (context) => const CheckoutFlowView(variant: 'single', addressStyle: 'cards'));
      await tester.pumpAndSettle();
      await tap(tester, find.text('Ship to a different address'));
      expect(find.byType(AddressCardTile), findsNWidgets(4), reason: 'two for billing, two for shipping');
      expect(find.text('Shipping address'), findsOneWidget);
      final shippingCards = find.descendant(of: find.byType(AddressCardTile), matching: find.text('Depot'));
      expect(shippingCards, findsNWidgets(2));
      final selected = tester.widgetList<AddressCardTile>(find.byType(AddressCardTile)).map((c) => c.selected).toList();
      expect(selected, [true, false, false, true], reason: 'billing = Home (its default), shipping = Depot (its default)');
    });

    testWidgets('RTL + text scale 1.5 + Arabic strings: no overflow', (tester) async {
      await pumpAddresses(tester, rtl: true, textScale: 1.5);
      expect(tester.takeException(), isNull);
      expect(find.byType(AddressCardTile), findsNWidgets(2));
    });
  });

  // ------------------------------------------------------------------------------------------------ sticky bar
  group('checkout.flow stickyPlaceOrder', () {
    testWidgets('off (default): the primary button is in the flow, nothing is docked', (tester) async {
      final env = readyEnv();
      final dock = await pumpDocked(tester, env, props: const {'variant': 'single'});
      expect(dock.isEmpty, isTrue);
      expect(find.descendant(of: find.byType(SingleChildScrollView), matching: _place), findsOneWidget);
      expect(inDock(_place), findsNothing);
    });

    testWidgets('on: the bar (total + Continue) is fixed at the bottom of the screen and replaces the in-flow button', (tester) async {
      final env = readyEnv();
      final dock = await pumpDocked(tester, env);
      expect(dock.isEmpty, isFalse);
      expect(inDock(_continue), findsOneWidget);
      expect(find.descendant(of: find.byType(SingleChildScrollView), matching: _continue), findsNothing, reason: 'replaced, not duplicated');
      expect(inDock(find.text('Total')), findsOneWidget, reason: 'the bar has the caption');
      expect(inDock(find.text('\u2066\$15.00\u2069')), findsOneWidget);
      final bar = tester.getRect(find.byType(DockedBottom));
      expect(bar.bottom, 900);
      expect(bar.height, lessThan(120));
      // the scrolling body ends where the bar starts: nothing is hidden behind it
      expect(tester.getRect(find.byType(SingleChildScrollView)).bottom, lessThanOrEqualTo(bar.top + 0.5));
      // the button label follows the step: Continue, Continue, Place order
      expect(inDock(find.text('Continue')), findsOneWidget);
      await tester.tap(_continue);
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Step 2 of 3: Delivery'), findsOneWidget);
      expect(inDock(find.text('Continue')), findsOneWidget);
      await tester.tap(_continue);
      await tester.pumpAndSettle();
      expect(inDock(find.text('Place order')), findsOneWidget);
      expect(inDock(_place), findsOneWidget);
      expect(inDock(_continue), findsNothing);
    });

    testWidgets('the docked Place order places the order (validation, idempotency and result handling are the flow\'s own)', (tester) async {
      final env = readyEnv();
      await pumpDocked(tester, env, props: const {'variant': 'single', 'stickyPlaceOrder': true});
      expect(inDock(find.text('Place order')), findsOneWidget);
      await tester.tap(_place);
      await tester.pumpAndSettle();
      expect(env.checkout.keys, hasLength(1));
      expect(env.checkout.requests.single.paymentMethod, 'cod');
      expect(env.nav.calls, contains('replace:order-success'));
      // gone with the flow
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets('validation errors from the bar behave like the button (client errors, nothing sent)', (tester) async {
      final env = CommerceEnv();
      await pumpDocked(tester, env, props: const {'variant': 'single', 'stickyPlaceOrder': true});
      await tester.tap(_place);
      await tester.pumpAndSettle();
      expect(env.checkout.requests, isEmpty);
      expect(find.text('This field is required'), findsWidgets);
    });

    testWidgets('busy while the order is placed, one request for a double tap', (tester) async {
      final env = readyEnv();
      final gate = Completer<CheckoutResult>();
      env.checkout.onPlace = (r, k, a) => gate.future;
      await pumpDocked(tester, env, props: const {'variant': 'single', 'stickyPlaceOrder': true});
      await tester.tap(_place);
      await tester.pump();
      await tester.pump();
      await tester.tap(_place, warnIfMissed: false);
      await tester.pump();
      expect(env.checkout.keys, hasLength(1));
      expect(find.descendant(of: _place, matching: find.byType(CircularProgressIndicator)), findsOneWidget);
      gate.complete(CheckoutResult(order: Order.fromJson(const {'id': 77})));
      await tester.pumpAndSettle();
    });

    testWidgets('the on-screen keyboard hides the bar (it would sit on the keyboard and take room from the field); it returns afterwards', (tester) async {
      final env = readyEnv();
      await pumpDocked(tester, env);
      expect(inDock(_continue), findsOneWidget);
      tester.view.viewInsets = FakeViewPadding(bottom: 300 * tester.view.devicePixelRatio);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('checkout-continue')), findsNothing);
      expect(find.byType(DockedBottom), findsOneWidget);
      expect(tester.getSize(find.byType(DockedBottom)).height, 0);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(inDock(_continue), findsOneWidget);
    });

    testWidgets('the bar respects the bottom safe area and no outer horizontal inset except the dock\'s own 16', (tester) async {
      final env = readyEnv();
      tester.view.padding = FakeViewPadding(bottom: 34 * tester.view.devicePixelRatio);
      tester.view.viewPadding = FakeViewPadding(bottom: 34 * tester.view.devicePixelRatio);
      await pumpDocked(tester, env);
      final button = tester.getRect(find.descendant(of: find.byType(DockedBottom), matching: find.byType(FilledButton)));
      expect(button.bottom, lessThanOrEqualTo(900 - 34));
      expect(button.right, closeTo(400 - 16, 0.5));
    });

    testWidgets('the bar goes when the order form goes (the cart emptied) and when the flow is disposed', (tester) async {
      final env = readyEnv();
      env.cart.handler = (call, args) async => cartFixture(items: const []);
      final dock = await pumpDocked(tester, env);
      expect(dock.isEmpty, isFalse);
      unawaited(env.cart.applyCoupon('x'));
      await tester.pumpAndSettle();
      expect(inDock(_continue), findsNothing);
      expect(dock.isEmpty, isTrue);
    });

    testWidgets('the bar is removed when the screen is left', (tester) async {
      final env = readyEnv();
      final dock = await pumpDocked(tester, env);
      expect(dock.isEmpty, isFalse);
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      // the dock is owned by the host: what the flow handed over is taken back
      expect(dock.isEmpty, isTrue);
    });

    testWidgets('without a dock around it (a preview, a test) the bar sits in the flow in place of the button', (tester) async {
      final env = readyEnv();
      await pumpCommerce(tester, env, block(buildCheckoutFlow, props: const {'variant': 'single', 'stickyPlaceOrder': true}));
      await tester.pumpAndSettle();
      expect(find.byType(StickyPlaceBar), findsOneWidget);
      expect(find.byType(DockedBottom), findsNothing);
      expect(find.descendant(of: find.byType(StickyPlaceBar), matching: find.text('Total')), findsOneWidget);
      await tapIn(tester);
      expect(env.checkout.requests, hasLength(1));
    });

    testWidgets('RTL + text scale 1.5 + Arabic: the total is at the start (right), nothing overflows', (tester) async {
      final env = readyEnv();
      await pumpDocked(tester, env, rtl: true, textScale: 1.5);
      expect(tester.takeException(), isNull);
      final total = tester.getRect(inDock(find.text('\u2066\$15.00\u2069')));
      final button = tester.getRect(find.descendant(of: find.byType(DockedBottom), matching: find.byType(FilledButton)));
      expect(total.center.dx, greaterThan(button.center.dx));
    });

    testWidgets('tablet width: the bar spans the screen', (tester) async {
      await pumpDocked(tester, readyEnv(), size: const Size(820, 1100));
      expect(tester.getSize(find.byType(DockedBottom)).width, 820);
    });
  });

  // ------------------------------------------------------------------------------------------------ density + trust row
  group('checkout.flow density and trust row', () {
    testWidgets('compact is tighter than comfortable (same content)', (tester) async {
      Future<double> height(String density) async {
        await pumpCommerce(tester, readyEnv(), block(buildCheckoutFlow, props: {'variant': 'single', 'density': density}));
        await tester.pumpAndSettle();
        return tester.getSize(find.byType(CheckoutFlowView)).height;
      }

      final comfortable = await height('comfortable');
      final compact = await height('compact');
      expect(compact, lessThan(comfortable - 40));
      expect(await height('whatever'), comfortable, reason: 'unknown = comfortable');
    });

    testWidgets('compact keeps 44 dp tap targets', (tester) async {
      await pumpCommerce(tester, readyEnv(), block(buildCheckoutFlow, props: const {'variant': 'single', 'density': 'compact'}));
      await tester.pumpAndSettle();
      expect(tester.getSize(_place).height, greaterThanOrEqualTo(44));
      expect(tester.getSize(find.byType(ChoiceTile).first).height, greaterThanOrEqualTo(44));
    });

    testWidgets('showTrustRow: "Payments are encrypted" with a lock under the primary action on the last step only', (tester) async {
      await pumpCommerce(tester, readyEnv(), block(buildCheckoutFlow, props: const {'showTrustRow': true}));
      await tester.pumpAndSettle();
      expect(find.text('Payments are encrypted'), findsNothing, reason: 'not on the first steps');
      await tap(tester, _continue);
      await tap(tester, _continue);
      expect(find.text('Payments are encrypted'), findsOneWidget);
      final caption = tester.getRect(find.text('Payments are encrypted'));
      expect(caption.top, greaterThan(tester.getRect(_place).bottom));
      expect(find.byIcon(Icons.lock_outline), findsWidgets);
    });

    testWidgets('showTrustRow false, and a node that never set it, show nothing', (tester) async {
      await pumpCommerce(tester, readyEnv(), block(buildCheckoutFlow, props: const {'variant': 'single', 'showTrustRow': false}));
      await tester.pumpAndSettle();
      expect(find.text('Payments are encrypted'), findsNothing);
      await pumpCommerce(tester, readyEnv(), block(buildCheckoutFlow, props: const {'variant': 'single'}));
      await tester.pumpAndSettle();
      expect(find.text('Payments are encrypted'), findsNothing);
      await pumpCommerce(tester, readyEnv(), block(buildCheckoutFlow, props: const {'variant': 'single', 'showTrustRow': true}));
      await tester.pumpAndSettle();
      expect(find.text('Payments are encrypted'), findsOneWidget);
    });

    testWidgets('the trust row stays in the flow when the primary action is docked; Arabic text', (tester) async {
      await pumpDocked(tester, readyEnv(), props: const {'variant': 'single', 'stickyPlaceOrder': true, 'showTrustRow': true});
      expect(find.descendant(of: find.byType(SingleChildScrollView), matching: find.text('Payments are encrypted')), findsOneWidget);
      await pumpCommerce(tester, readyEnv(), block(buildCheckoutFlow, props: const {'variant': 'single', 'showTrustRow': true}), rtl: true, locale: const Locale('ar'));
      await tester.pumpAndSettle();
      expect(find.text('المدفوعات مشفّرة'), findsOneWidget);
    });
  });

  // ------------------------------------------------------------------------------------------------ checkout.summary
  group('checkout.summary variants', () {
    testWidgets('card (default): the surface card, open, with the lines', (tester) async {
      await pumpCommerce(tester, CommerceEnv(), block(buildCheckoutSummary));
      expect(find.byType(SectionCard), findsOneWidget);
      expect(find.text('1 × Blue Shirt'), findsOneWidget);
      expect(find.text('Order summary (1)'), findsOneWidget);
    });

    testWidgets('plain: the same content without the surface', (tester) async {
      await pumpCommerce(tester, CommerceEnv(), block(buildCheckoutSummary, props: const {'variant': 'plain'}));
      expect(find.byType(SectionCard), findsNothing);
      expect(find.text('1 × Blue Shirt'), findsOneWidget);
      await pumpCommerce(tester, CommerceEnv(), block(buildCheckoutSummary, props: const {'variant': 'plain', 'collapsed': true}));
      expect(find.text('1 × Blue Shirt'), findsNothing);
    });

    testWidgets('bar: a collapsed one-line "Order summary · total" that expands to the lines, and collapses again', (tester) async {
      await pumpCommerce(tester, CommerceEnv(), block(buildCheckoutSummary, props: const {'variant': 'bar'}));
      expect(find.text('Order summary · \u2066\$15.00\u2069'), findsOneWidget);
      expect(find.text('1 × Blue Shirt'), findsNothing, reason: 'default collapsed for the bar');
      expect(find.byIcon(Icons.expand_more), findsOneWidget);
      expect(find.byType(SectionCard), findsNothing);
      await tester.tap(find.text('Order summary · \u2066\$15.00\u2069'));
      await tester.pumpAndSettle();
      expect(find.text('1 × Blue Shirt'), findsOneWidget);
      expect(find.byIcon(Icons.expand_less), findsOneWidget);
      await tester.tap(find.text('Order summary · \u2066\$15.00\u2069'));
      await tester.pumpAndSettle();
      expect(find.text('1 × Blue Shirt'), findsNothing);
    });

    testWidgets('bar ALWAYS starts collapsed (`collapsed` is for card and plain, which start open)', (tester) async {
      await pumpCommerce(tester, CommerceEnv(), block(buildCheckoutSummary, props: const {'variant': 'bar', 'collapsed': false}));
      expect(find.text('1 × Blue Shirt'), findsNothing);
      await pumpCommerce(tester, CommerceEnv(), block(buildCheckoutSummary, props: const {'variant': 'bar', 'collapsed': true}));
      expect(find.text('1 × Blue Shirt'), findsNothing);
      await pumpCommerce(tester, CommerceEnv(), block(buildCheckoutSummary, props: const {'collapsed': true}));
      expect(find.text('1 × Blue Shirt'), findsNothing);
      await pumpCommerce(tester, CommerceEnv(), block(buildCheckoutSummary, props: const {'collapsed': false}));
      expect(find.text('1 × Blue Shirt'), findsOneWidget);
    });

    testWidgets('bar RTL / large text: no overflow, no own inset', (tester) async {
      await pumpCommerce(tester, CommerceEnv(), block(buildCheckoutSummary, props: const {'variant': 'bar'}), rtl: true, textScale: 1.5, locale: const Locale('ar'));
      await tester.tap(find.byIcon(Icons.expand_more));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('ملخص الطلب · \u2066\$15.00\u2069'), findsOneWidget);
    });
  });

  // ------------------------------------------------------------------------------------------------ order.success
  group('order.success variants', () {
    CommerceEnv env({User? user = shopper}) => CommerceEnv(user: user, orders: [orderFixture()]);
    const scope = {'params.id': '77'};

    testWidgets('classic (default) is today\'s look: View order + Continue shopping', (tester) async {
      await pumpCommerce(tester, env(), block(buildOrderSuccess, scope: scope));
      await tester.pumpAndSettle();
      expect(find.text('View order'), findsOneWidget);
      expect(find.text('Continue shopping'), findsOneWidget);
      expect(find.byType(ConfettiBurst), findsNothing);
      expect(find.byType(ClipPath), findsNothing);
      expect(find.text('Order number'), findsOneWidget);
    });

    testWidgets('track / continue buttons: labels, switches, and where they go', (tester) async {
      final e = env();
      await pumpCommerce(tester, e, block(buildOrderSuccess, scope: scope, props: const {'trackLabel': 'Where is it?', 'continueLabel': 'Keep browsing'}));
      await tester.pumpAndSettle();
      expect(find.text('Where is it?'), findsOneWidget);
      expect(find.text('View order'), findsNothing);
      await tester.tap(find.text('Where is it?'));
      expect(e.nav.calls.last, 'open:order');
      expect(e.nav.params.last, {'id': 77}, reason: 'the order screen with the id');
      await tester.tap(find.text('Keep browsing'));
      expect(e.nav.calls.last, 'open:home');
      await pumpCommerce(tester, env(), block(buildOrderSuccess, scope: scope, props: const {'showTrackButton': false, 'showContinueButton': false}));
      await tester.pumpAndSettle();
      expect(find.byType(PrimaryButton), findsNothing);
      expect(find.text('Continue shopping'), findsNothing);
      await pumpCommerce(tester, env(), block(buildOrderSuccess, scope: scope, props: const {'variant': 'celebration'}));
      await tester.pumpAndSettle();
      expect(find.text('Track order'), findsOneWidget, reason: 'the default label of the new looks');
      expect(find.text('Continue shopping'), findsOneWidget);
    });

    testWidgets('a guest has no Track button (guests cannot read orders) but keeps Continue', (tester) async {
      await pumpCommerce(tester, env(user: null), block(buildOrderSuccess, scope: scope, props: const {'variant': 'receipt', 'showTrackButton': true}));
      await tester.pumpAndSettle();
      expect(find.text('Track order'), findsNothing);
      expect(find.text('Continue shopping'), findsOneWidget);
    });

    testWidgets('celebration: the check scales in over 400 ms above a confetti layer of 40 pieces that plays once', (tester) async {
      await pumpCommerce(tester, env(), block(buildOrderSuccess, scope: scope, props: const {'variant': 'celebration'}));
      await tester.pump();
      expect(find.byType(ConfettiBurst), findsOneWidget);
      final burst = tester.widget<ConfettiBurst>(find.byType(ConfettiBurst));
      expect(burst.set.count, 40);
      expect(burst.set.effect, ParticleEffect.confetti);
      double scale() => tester.widget<ScaleTransition>(find.byKey(const ValueKey('order-success-check'))).scale.value;
      await tester.pump();
      expect(scale(), lessThan(0.2));
      await tester.pump(const Duration(milliseconds: 200));
      expect(scale(), allOf(greaterThan(0.3), lessThan(1.3)));
      await tester.pump(const Duration(milliseconds: 210));
      expect(scale(), closeTo(1.0, 1e-6), reason: '400 ms later the check is settled at full size');
      // the confetti layer is 300 px tall, behind the content from the top of the block; the check sits over it, above the title
      final layer = tester.getRect(find.byType(ConfettiBurst));
      expect(layer.height, 300);
      expect(layer.width, 400);
      final check = tester.getRect(find.byKey(const ValueKey('order-success-check')));
      expect(check.top, greaterThanOrEqualTo(layer.top));
      expect(check.bottom, lessThan(tester.getRect(find.text('Thank you!')).top));
      expect(check.center.dx, closeTo(200, 1));
      // one run: nothing keeps animating afterwards (pumpAndSettle would never return for a loop)
      await tester.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 12));
      expect(tester.hasRunningAnimations, isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('celebration under reduced motion: the check is at full size at once and the confetti is a static scatter, no ticker', (tester) async {
      await pumpCommerce(tester, env(), (context) => MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: true), child: block(buildOrderSuccess, scope: scope, props: const {'variant': 'celebration'})(context)));
      await tester.pump();
      await tester.pump();
      expect(tester.widget<ScaleTransition>(find.byKey(const ValueKey('order-success-check'))).scale.value, 1.0);
      final painter = tester.widget<CustomPaint>(find.descendant(of: find.byType(ConfettiBurst), matching: find.byType(CustomPaint)).first).painter! as ConfettiBurstPainter;
      expect(painter.staticScatter, isTrue);
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('celebration keeps the title, message, details and buttons below the burst', (tester) async {
      await pumpCommerce(tester, env(), block(buildOrderSuccess, scope: scope, props: const {'variant': 'celebration', 'title': 'Hooray', 'message': 'On its way'}));
      await tester.pumpAndSettle();
      expect(find.text('Hooray'), findsOneWidget);
      expect(find.text('On its way'), findsOneWidget);
      expect(find.text('Order number'), findsOneWidget);
      expect(find.text('Track order'), findsOneWidget);
    });

    testWidgets('receipt: check, title and message, then a ticket with the details (number, date | payment, items, bold total), then the buttons', (tester) async {
      await pumpCommerce(tester, env(), block(buildOrderSuccess, scope: scope, props: const {'variant': 'receipt'}));
      await tester.pumpAndSettle();
      expect(find.byType(ConfettiBurst), findsNothing);
      final ticket = find.byKey(const ValueKey('order-success-ticket'));
      final clipper = tester.widget<ClipPath>(ticket).clipper! as EdgeClipper;
      expect(clipper.edges.start?.kind, EdgeShapeKind.notch);
      expect(clipper.edges.end?.kind, EdgeShapeKind.notch);
      expect(clipper.edges.start?.size, 10);
      expect(clipper.edges.top, isNull);
      expect(clipper.edges.bottom, isNull);
      final box = tester.getRect(ticket);
      // the check, title and message are ABOVE the ticket, the buttons below it
      expect(tester.getRect(find.text('Thank you!')).bottom, lessThan(box.top));
      expect(tester.getRect(find.byKey(const ValueKey('order-success-check'))).bottom, lessThan(box.top));
      expect(tester.getRect(find.text('Track order')).top, greaterThan(box.bottom));
      // rows
      for (final label in ['Order number', 'Date', 'Payment', 'Items', 'Total']) {
        expect(find.descendant(of: ticket, matching: find.text(label)), findsOneWidget, reason: label);
      }
      expect(find.text('#77'), findsOneWidget);
      expect(find.text('Cash on delivery'), findsOneWidget);
      expect(find.text('1 item'), findsOneWidget);
      expect(tester.widget<Text>(find.text(r'$15.00')).style?.fontWeight, FontWeight.w700);
      // top half: number + date; bottom half: payment, items, total
      final divider = tester.getRect(find.byType(DashedLine));
      expect(tester.getRect(find.text('Date')).bottom, lessThan(divider.top));
      expect(tester.getRect(find.text('Payment')).top, greaterThan(divider.bottom));
      expect(tester.getRect(find.text('Total')).top, greaterThan(tester.getRect(find.text('Items')).bottom));
    });

    testWidgets('receipt: the two halves are equally tall, so the notch (the middle of each side) sits ON the dashed divider', (tester) async {
      await pumpCommerce(tester, env(), block(buildOrderSuccess, scope: scope, props: const {'variant': 'receipt'}));
      await tester.pumpAndSettle();
      final box = tester.getRect(find.byKey(const ValueKey('order-success-ticket')));
      final divider = tester.getRect(find.byType(DashedLine));
      expect(divider.center.dy, closeTo(box.center.dy, 0.6), reason: 'the middle of the ticket is the middle of the divider');
      // the bottom half is the taller one here (3 rows + a rule): the top half has the same height, its rows are centred in it
      final top = divider.top - box.top;
      final bottom = box.bottom - divider.bottom;
      expect(top, closeTo(bottom, 1.0));
      // and the clip really cuts a disc out of both sides there, nothing elsewhere on the edge
      final clipper = tester.widget<ClipPath>(find.byKey(const ValueKey('order-success-ticket'))).clipper! as EdgeClipper;
      final y = divider.center.dy - box.top;
      final path = clipper.getClip(box.size);
      expect(path.contains(Offset(4, y)), isFalse, reason: 'cut out at the start side');
      expect(path.contains(Offset(box.width - 4, y)), isFalse, reason: 'cut out at the end side');
      expect(path.contains(Offset(20, y)), isTrue);
      expect(path.contains(Offset(4, y - 40)), isTrue, reason: 'the edge is intact away from the divider');
      expect(path.contains(Offset(4, y + 40)), isTrue);
    });

    testWidgets('receipt: with a long message and a long payment name the halves stay equal (the taller decides)', (tester) async {
      final e = CommerceEnv(user: shopper, orders: [orderFixture()]);
      await pumpCommerce(tester, e, block(buildOrderSuccess, scope: scope, props: const {'variant': 'receipt', 'message': 'A long message that goes on and on and on and on and on and on and on and on and on and on and on.'}), textScale: 1.5);
      await tester.pumpAndSettle();
      final box = tester.getRect(find.byKey(const ValueKey('order-success-ticket')));
      final divider = tester.getRect(find.byType(DashedLine));
      expect(divider.center.dy, closeTo(box.center.dy, 0.6));
      expect(tester.takeException(), isNull);
    });

    testWidgets('receipt without details: no ticket (just check, title, message, buttons); while the order loads the ticket shows skeleton rows', (tester) async {
      await pumpCommerce(tester, env(), block(buildOrderSuccess, scope: scope, props: const {'variant': 'receipt', 'showDetails': false}));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('order-success-ticket')), findsNothing);
      expect(find.byType(DashedLine), findsNothing);
      expect(find.text('Thank you!'), findsOneWidget);
      // a signed-in shopper whose order has not arrived yet
      final e = env();
      final gate = Completer<void>();
      e.orders.gate = gate.future;
      await pumpCommerce(tester, e, block(buildOrderSuccess, scope: scope, props: const {'variant': 'receipt'}));
      await tester.pump();
      await tester.pump();
      expect(find.byType(DashedLine), findsOneWidget);
      expect(find.byType(SkeletonBox), findsWidgets);
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text('#77'), findsOneWidget);
      // an order that cannot be loaded: the retry row instead of the ticket
      final failing = env();
      failing.orders.error = ApiException(code: 'x', message: 'Orders are down', status: 500);
      await pumpCommerce(tester, failing, block(buildOrderSuccess, scope: scope, props: const {'variant': 'receipt'}));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('order-success-ticket')), findsNothing);
      expect(find.text('Orders are down'), findsOneWidget);
    });

    testWidgets('receipt guest: the order the checkout just created fills the ticket', (tester) async {
      final e = env(user: null)..lastPlaced = orderFixture();
      await pumpCommerce(tester, e, block(buildOrderSuccess, scope: scope, props: const {'variant': 'receipt'}));
      await tester.pumpAndSettle();
      expect(find.text('#77'), findsOneWidget);
    });

    for (final variant in ['classic', 'celebration', 'receipt']) {
      testWidgets('$variant: RTL (Arabic), dark-ish large text 1.5 and a tablet width render without overflow', (tester) async {
        for (final size in [const Size(390, 800), const Size(820, 1100)]) {
          await pumpCommerce(tester, env(), block(buildOrderSuccess, scope: scope, props: {'variant': variant, 'title': 'شكرًا لك!', 'message': 'تم استلام طلبك.'}), rtl: true, textScale: 1.5, size: size, locale: const Locale('ar'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '$variant $size');
          expect(find.text('شكرًا لك!'), findsOneWidget);
          expect(find.text('رقم الطلب'), findsOneWidget);
        }
      });
    }

    testWidgets('an unknown variant is classic', (tester) async {
      await pumpCommerce(tester, env(), block(buildOrderSuccess, scope: scope, props: const {'variant': 'fireworks'}));
      await tester.pumpAndSettle();
      expect(find.byType(ConfettiBurst), findsNothing);
      expect(find.byType(ClipPath), findsNothing);
      expect(find.text('View order'), findsOneWidget);
    });
  });
}

Future<void> tapIn(WidgetTester tester) async {
  final f = find.byKey(const ValueKey('checkout-place'));
  await tester.ensureVisible(f);
  await tester.pump();
  await tester.tap(f);
  await tester.pumpAndSettle();
}
