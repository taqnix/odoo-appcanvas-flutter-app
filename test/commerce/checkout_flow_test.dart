import 'dart:async';

import 'package:appcanvas_app/core/models/account.dart';
import 'package:appcanvas_app/core/models/checkout.dart';
import 'package:appcanvas_app/core/models/common.dart';
import 'package:appcanvas_app/core/models/order.dart';
import 'package:appcanvas_app/features/commerce/checkout/checkout_flow.dart';
import 'package:appcanvas_app/features/commerce/payment/payment_page.dart';
import 'package:appcanvas_app/features/commerce/payment/payment_return.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';
import 'support/harness.dart';

class FakeBrowser implements PaymentBrowser {
  FakeBrowser(this.onNavigate);
  final PaymentNav Function(Uri url) onNavigate;
  final List<Uri> loads = [];
  bool disposed = false;
  @override
  Widget build(BuildContext context) => const Center(child: Text('fake-webview'));
  @override
  Future<void> load(Uri url) async => loads.add(url);
  @override
  Future<void> dispose() async => disposed = true;
  PaymentNav navigate(String url) => onNavigate(Uri.parse(url));
}

final _place = find.byKey(const ValueKey('checkout-place'));

Future<void> tapPlace(WidgetTester tester) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle();
  await tester.ensureVisible(_place);
  await tester.pump();
  await tester.tap(_place);
}

CommerceEnv readyEnv({User? user, CheckoutInfo? info}) => CommerceEnv(cart: AsyncData(cartFixture(billing: billingUs)), user: user, info: info);

const webviewGateways = [
  {'id': 'cod', 'title': 'Cash on delivery', 'description': '', 'chosen': false, 'supportsApp': {'type': 'none'}},
  {'id': 'stripe', 'title': 'Card', 'description': 'Pay by card.', 'chosen': true, 'supportsApp': {'type': 'webview'}},
];

CheckoutResult webviewResult() => CheckoutResult(
      order: Order.fromJson(const {'id': 77, 'number': '77', 'status': 'pending'}),
      paymentType: 'webview',
      paymentUrl: 'https://shop.example.com/appcanvas/v1/pay/77?t=abc',
      statusUrl: 'https://shop.example.com/appcanvas/v1/pay/77/status?key=order_key_x',
    );

void main() {
  late List<String> Function() tracked;
  group('checkout.flow', () {
    testWidgets('prefilled single-page checkout places the order and opens order-success', (tester) async {
      final env = readyEnv();
      late FakeNodeContext n;
      await pumpCommerce(tester, env, block(buildCheckoutFlow, props: const {'variant': 'single'}, capture: (c) => n = c));
      await tester.pumpAndSettle();
      expect(find.text('Billing details'), findsOneWidget);
      expect(find.text('Cash on delivery'), findsOneWidget);
      await tapPlace(tester);
      await tester.pumpAndSettle();
      expect(env.checkout.keys, hasLength(1));
      final r = env.checkout.requests.single;
      expect(r.billing['firstName'], 'Sam');
      expect(r.billing['state'], 'CA');
      expect(r.paymentMethod, 'cod');
      expect(env.nav.calls, contains('replace:order-success'));
      expect(env.nav.params.last, {'id': 77});
      expect(n.tracked, contains('purchase'));
      expect(env.cart.calls, contains('refresh()'));
    });

    testWidgets('client validation blocks the request and shows field errors', (tester) async {
      final env = CommerceEnv();
      await pumpCommerce(tester, env, block(buildCheckoutFlow, props: const {'variant': 'single'}));
      await tester.pumpAndSettle();
      await tapPlace(tester);
      await tester.pumpAndSettle();
      expect(env.checkout.keys, isEmpty);
      expect(find.text('This field is required'), findsWidgets);
      expect(find.text('Please check the highlighted fields.'), findsOneWidget);
    });

    testWidgets('422 maps field errors onto inputs, shows general errors; an edited payload gets a new key', (tester) async {
      final env = readyEnv();
      env.checkout.onPlace = (req, key, attempt) async {
        if (attempt == 1) {
          throw ApiException(
            code: 'appcanvas_checkout_invalid',
            message: 'Please fix the errors.',
            status: 422,
            fields: const {'billing_postcode': 'Please enter a valid ZIP.', 'extra_field': 'Server says no.'},
            data: const {'errors': ['Coupon expired.']},
          );
        }
        return CheckoutResult(order: Order.fromJson(const {'id': 78, 'number': '78'}));
      };
      await pumpCommerce(tester, env, block(buildCheckoutFlow, props: const {'variant': 'single'}));
      await tester.pumpAndSettle();
      await tapPlace(tester);
      await tester.pumpAndSettle();
      expect(find.text('Please enter a valid ZIP.'), findsOneWidget);
      expect(find.text('Coupon expired.'), findsOneWidget);
      expect(find.text('Server says no.'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, 'ZIP Code *'), '94107');
      await tester.pump();
      expect(find.text('Please enter a valid ZIP.'), findsNothing);
      await tapPlace(tester);
      await tester.pumpAndSettle();
      expect(env.checkout.keys, hasLength(2));
      expect(env.checkout.keys[1], isNot(env.checkout.keys[0]));
      expect(env.checkout.requests[1].billing['postcode'], '94107');
      expect(env.nav.params.last, {'id': 78});
    });

    testWidgets('double tap on Place order sends one request (button busy while in flight)', (tester) async {
      final env = readyEnv();
      final gate = Completer<CheckoutResult>();
      env.checkout.onPlace = (req, key, attempt) => gate.future;
      await pumpCommerce(tester, env, block(buildCheckoutFlow, props: const {'variant': 'single'}));
      await tester.pumpAndSettle();
      await tapPlace(tester);
      await tester.pump();
      await tester.tap(_place, warnIfMissed: false);
      await tester.pump();
      expect(env.checkout.keys, hasLength(1));
      expect(find.descendant(of: _place, matching: find.byType(CircularProgressIndicator)), findsOneWidget);
      gate.complete(CheckoutResult(order: Order.fromJson(const {'id': 77})));
      await tester.pumpAndSettle();
      expect(env.nav.calls, contains('replace:order-success'));
    });

    testWidgets('network error keeps the form; retry reuses the SAME idempotency key', (tester) async {
      final env = readyEnv();
      env.checkout.onPlace = (req, key, attempt) async {
        if (attempt == 1) throw ApiException(code: 'appcanvas_network', message: 'offline');
        return CheckoutResult(order: Order.fromJson(const {'id': 77}));
      };
      await pumpCommerce(tester, env, block(buildCheckoutFlow, props: const {'variant': 'single'}));
      await tester.pumpAndSettle();
      await tapPlace(tester);
      await tester.pumpAndSettle();
      expect(find.text('No connection. Check your internet and try again.'), findsOneWidget);
      expect(find.text('Sam'), findsOneWidget);
      await tester.ensureVisible(find.text('Try again'));
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(env.checkout.keys, hasLength(2));
      expect(env.checkout.keys[1], env.checkout.keys[0]);
      expect(env.nav.calls, contains('replace:order-success'));
    });

    testWidgets('409 checkout_in_progress waits and retries with the same key', (tester) async {
      final env = readyEnv();
      env.checkout.onPlace = (req, key, attempt) async {
        if (attempt == 1) throw ApiException(code: 'appcanvas_checkout_in_progress', message: 'busy', status: 409);
        return CheckoutResult(order: Order.fromJson(const {'id': 77}), replayed: true);
      };
      await pumpCommerce(tester, env, block(buildCheckoutFlow, props: const {'variant': 'single'}));
      await tester.pumpAndSettle();
      await tapPlace(tester);
      await tester.pump();
      await tester.pump();
      expect(find.text('Your order is being processed…'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(env.checkout.keys, hasLength(2));
      expect(env.checkout.keys.toSet(), hasLength(1));
      expect(env.nav.calls, contains('replace:order-success'));
    });

    testWidgets('401 login_required → login modal → resumes placing the order', (tester) async {
      final env = readyEnv();
      env.nav.onModal = (_) => env.auth.signIn(shopper);
      env.checkout.onPlace = (req, key, attempt) async {
        if (attempt == 1) throw ApiException(code: 'appcanvas_login_required', message: 'Please sign in.', status: 401);
        return CheckoutResult(order: Order.fromJson(const {'id': 77}));
      };
      await pumpCommerce(tester, env, block(buildCheckoutFlow, props: const {'variant': 'single'}));
      await tester.pumpAndSettle();
      await tapPlace(tester);
      await tester.pumpAndSettle();
      expect(env.nav.calls, ['modal:login', 'replace:order-success']);
      expect(env.checkout.keys, hasLength(2));
    });

    testWidgets('webview payment: return deep link closes the page and shows success', (tester) async {
      final env = readyEnv(info: checkoutInfoFixture(gateways: webviewGateways));
      final browsers = <FakeBrowser>[];
      env.browser = ({required onNavigate, required onProgress, required onError}) {
        final b = FakeBrowser(onNavigate);
        browsers.add(b);
        return b;
      };
      env.checkout.onPlace = (req, key, attempt) async => webviewResult();
      env.checkout.onPayStatus = (url) async => const PayStatus(id: 77, status: 'processing', paid: true);
      await pumpCommerce(tester, env, block(buildCheckoutFlow, props: const {'variant': 'single'}));
      await tester.pumpAndSettle();
      expect(find.text('Pay by card.'), findsOneWidget);
      await tapPlace(tester);
      await tester.pumpAndSettle();
      expect(env.checkout.requests.single.paymentMethod, 'stripe');
      expect(find.text('fake-webview'), findsOneWidget);
      expect(browsers.single.loads.single.toString(), contains('/pay/77'));
      expect(browsers.single.navigate('https://shop.example.com/checkout/order-pay/77/'), PaymentNav.allow);
      expect(browsers.single.navigate('appcanvas://order-complete?order=77&status=processing'), PaymentNav.complete);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.text('fake-webview'), findsNothing);
      expect(browsers.single.disposed, isTrue);
      expect(env.nav.calls, contains('replace:order-success'));
    });

    testWidgets('webview payment failed → failed state with Try again (reopens) ', (tester) async {
      final env = readyEnv(info: checkoutInfoFixture(gateways: webviewGateways));
      final browsers = <FakeBrowser>[];
      env.browser = ({required onNavigate, required onProgress, required onError}) {
        final b = FakeBrowser(onNavigate);
        browsers.add(b);
        return b;
      };
      env.checkout.onPlace = (req, key, attempt) async => webviewResult();
      await pumpCommerce(tester, env, block(buildCheckoutFlow, props: const {'variant': 'single'}));
      await tester.pumpAndSettle();
      await tapPlace(tester);
      await tester.pumpAndSettle();
      var paid = false;
      env.checkout.onPayStatus = (url) async => paid ? const PayStatus(id: 77, status: 'processing', paid: true) : const PayStatus(id: 77, status: 'failed', needsPayment: true);
      browsers.single.navigate('appcanvas://order-complete?order=77&status=failed');
      await tester.pumpAndSettle();
      expect(find.text('Payment failed'), findsOneWidget);
      expect(find.text('Order #77 is saved but not paid yet.'), findsOneWidget);
      expect(env.nav.calls, isNot(contains('replace:order-success')));
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(browsers, hasLength(2));
      paid = true;
      browsers.last.navigate('appcanvas://order-complete?order=77&status=completed');
      await tester.pumpAndSettle();
      expect(env.nav.calls, contains('replace:order-success'));
    });

    testWidgets('closing the payment page asks first, then shows the unpaid order with Pay now', (tester) async {
      final env = readyEnv(info: checkoutInfoFixture(gateways: webviewGateways), user: shopper);
      env.browser = ({required onNavigate, required onProgress, required onError}) => FakeBrowser(onNavigate);
      env.checkout.onPlace = (req, key, attempt) async => webviewResult();
      await pumpCommerce(tester, env, block(buildCheckoutFlow, props: const {'variant': 'single'}));
      await tester.pumpAndSettle();
      await tapPlace(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Close payment'));
      await tester.pumpAndSettle();
      expect(find.text('Leave the payment?'), findsOneWidget);
      await tester.tap(find.text('Stay'));
      await tester.pumpAndSettle();
      expect(find.text('fake-webview'), findsOneWidget);
      await tester.tap(find.byTooltip('Close payment'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Leave'));
      await tester.pumpAndSettle();
      expect(find.text('Payment not completed'), findsOneWidget);
      expect(find.text('Pay now'), findsOneWidget);
      await tester.tap(find.text('View order'));
      expect(env.nav.calls.last, 'open:order');
    });

    testWidgets('status polling completes the payment when the return link never arrives', (tester) async {
      final env = readyEnv(info: checkoutInfoFixture(gateways: webviewGateways));
      env.browser = ({required onNavigate, required onProgress, required onError}) => FakeBrowser(onNavigate);
      env.checkout.onPlace = (req, key, attempt) async => webviewResult();
      var polls = 0;
      env.checkout.onPayStatus = (url) async {
        polls++;
        expect(url, contains('key=order_key_x'));
        return PayStatus(id: 77, status: polls < 2 ? 'pending' : 'processing', paid: polls >= 2, needsPayment: polls < 2);
      };
      await pumpCommerce(tester, env, block(buildCheckoutFlow, props: const {'variant': 'single'}));
      await tester.pumpAndSettle();
      await tapPlace(tester);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(milliseconds: 600));
      expect(polls, 2);
      expect(env.nav.calls, contains('replace:order-success'));
    });

    // --- M2: the return link is only a claim; the server decides -------------------------------------------------
    Future<List<FakeBrowser>> startWebviewPayment(WidgetTester tester, CommerceEnv env, {CheckoutResult? result}) async {
      final browsers = <FakeBrowser>[];
      env.browser = ({required onNavigate, required onProgress, required onError}) {
        final b = FakeBrowser(onNavigate);
        browsers.add(b);
        return b;
      };
      env.checkout.onPlace = (req, key, attempt) async => result ?? webviewResult();
      late FakeNodeContext n;
      await pumpCommerce(tester, env, block(buildCheckoutFlow, props: const {'variant': 'single'}, capture: (c) => n = c));
      await tester.pumpAndSettle();
      await tapPlace(tester);
      // (no pumpAndSettle: the 3 s status poll must not run before the test drives the return link)
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      tracked = () => n.tracked;
      return browsers;
    }

    testWidgets('forged order-complete link + unpaid server status → never success, no purchase event', (tester) async {
      final env = readyEnv(info: checkoutInfoFixture(gateways: webviewGateways), user: shopper);
      var statusCalls = 0;
      env.checkout.onPayStatus = (url) async {
        statusCalls++;
        return const PayStatus(id: 77, status: 'pending', needsPayment: true);
      };
      final browsers = await startWebviewPayment(tester, env);
      expect(browsers.single.navigate('appcanvas://order-complete?order=77&status=completed'), PaymentNav.complete);
      await tester.pump();
      expect(find.text('Confirming your payment…'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(statusCalls, greaterThan(1), reason: 'keeps asking the server until the timeout');
      expect(env.nav.calls, isNot(contains('replace:order-success')));
      expect(tracked(), isNot(contains('purchase')));
      expect(find.text('Payment not completed'), findsOneWidget);
      expect(find.text('View order'), findsOneWidget);
    });

    testWidgets('matching link + server paid → success and purchase', (tester) async {
      final env = readyEnv(info: checkoutInfoFixture(gateways: webviewGateways));
      final answer = Completer<PayStatus>();
      env.checkout.onPayStatus = (url) => answer.future;
      final browsers = await startWebviewPayment(tester, env);
      browsers.single.navigate('appcanvas://order-complete?order=77&status=processing');
      await tester.pump();
      expect(find.text('Confirming your payment…'), findsOneWidget);
      expect(tracked(), isNot(contains('purchase')), reason: 'nothing before the server answered');
      answer.complete(const PayStatus(id: 77, status: 'processing', paid: true));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('fake-webview'), findsNothing);
      expect(env.nav.calls, contains('replace:order-success'));
      expect(tracked(), contains('purchase'));
    });

    testWidgets('order-complete link for ANOTHER order is ignored', (tester) async {
      final env = readyEnv(info: checkoutInfoFixture(gateways: webviewGateways));
      var statusCalls = 0;
      env.checkout.onPayStatus = (url) async {
        statusCalls++;
        return const PayStatus(id: 77, status: 'processing', paid: true);
      };
      final browsers = await startWebviewPayment(tester, env);
      expect(browsers.single.navigate('appcanvas://order-complete?order=999&status=completed'), PaymentNav.block);
      expect(browsers.single.navigate('appcanvas://order-complete?status=completed'), PaymentNav.block);
      await tester.pump();
      expect(find.text('Confirming your payment…'), findsNothing);
      expect(find.text('fake-webview'), findsOneWidget);
      expect(statusCalls, 0);
      expect(env.nav.calls, isNot(contains('replace:order-success')));
    });

    testWidgets('server unreachable while confirming → pending state with View order (timeout)', (tester) async {
      final env = readyEnv(info: checkoutInfoFixture(gateways: webviewGateways), user: shopper);
      env.checkout.onPayStatus = (url) async => throw ApiException(code: 'appcanvas_network', message: 'offline');
      final browsers = await startWebviewPayment(tester, env);
      browsers.single.navigate('appcanvas://order-complete?order=77&status=completed');
      await tester.pumpAndSettle();
      expect(env.nav.calls, isNot(contains('replace:order-success')));
      expect(tracked(), isNot(contains('purchase')));
      expect(find.text('Payment not completed'), findsOneWidget);
      await tester.tap(find.text('View order'));
      expect(env.nav.calls.last, 'open:order');
    });

    // --- L3: a webview payment without a usable URL is an error, never "completed" ------------------------------------
    for (final (label, url) in [('missing', null), ('malformed', 'ht!tp://::bad'), ('not http', 'javascript:alert(1)')]) {
      testWidgets('type webview with a $label url → error state with View order, not success', (tester) async {
        final env = readyEnv(info: checkoutInfoFixture(gateways: webviewGateways), user: shopper);
        final result = CheckoutResult(order: Order.fromJson(const {'id': 77, 'number': '77', 'status': 'pending'}), paymentType: 'webview', paymentUrl: url);
        final browsers = await startWebviewPayment(tester, env, result: result);
        expect(browsers, isEmpty);
        expect(env.nav.calls, isNot(contains('replace:order-success')));
        expect(tracked(), isNot(contains('purchase')));
        expect(find.text("The payment couldn't be started"), findsOneWidget);
        expect(find.text('View order'), findsOneWidget);
      });
    }

    testWidgets('steps variant validates each step before moving on', (tester) async {
      final env = CommerceEnv();
      await pumpCommerce(tester, env, block(buildCheckoutFlow));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Step 1 of 3: Address'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const ValueKey('checkout-continue')));
      await tester.tap(find.byKey(const ValueKey('checkout-continue')));
      await tester.pumpAndSettle();
      expect(find.text('This field is required'), findsWidgets);
      for (final (label, value) in [('First name *', 'Sam'), ('Last name *', 'Shopper'), ('Street address *', '1 Market'), ('Town / City *', 'SF'), ('ZIP Code *', '94105'), ('Email address *', 'sam@example.com')]) {
        await tester.enterText(find.widgetWithText(TextField, label), value);
      }
      await tester.ensureVisible(find.text('Country / Region *'));
      await tester.tap(find.widgetWithText(InkWell, 'Country / Region *'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('United States (US)'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('State *'));
      await tester.tap(find.widgetWithText(InkWell, 'State *'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('California'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('checkout-continue')));
      await tester.tap(find.byKey(const ValueKey('checkout-continue')));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Step 2 of 3: Delivery'), findsOneWidget);
      expect(find.text('Flat rate'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const ValueKey('checkout-continue')));
      await tester.tap(find.byKey(const ValueKey('checkout-continue')));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Step 3 of 3: Payment'), findsOneWidget);
      await tapPlace(tester);
      await tester.pumpAndSettle();
      expect(env.checkout.requests.single.billing['country'], 'US');
      expect(env.checkout.requests.single.billing['state'], 'CA');
      expect(env.cart.calls.where((c) => c.startsWith('setCustomer')), isNotEmpty, reason: 'address changes re-price shipping');
    });

    testWidgets('accordion variant opens the section of the first error', (tester) async {
      final env = readyEnv(info: checkoutInfoFixture(termsRequired: true));
      await pumpCommerce(tester, env, block(buildCheckoutFlow, props: const {'variant': 'accordion'}));
      await tester.pumpAndSettle();
      expect(find.text('Billing details'), findsOneWidget);
      await tapPlace(tester);
      await tester.pumpAndSettle();
      expect(find.text('Please accept the terms to continue'), findsOneWidget);
      expect(find.text('Billing details'), findsNothing);
      await tester.tap(find.text('I have read and agree to the terms & conditions'));
      await tester.pump();
      await tester.tap(find.text('Read the terms'));
      expect(env.nav.calls.last, 'url:https://shop.example.com/terms');
      await tapPlace(tester);
      await tester.pumpAndSettle();
      expect(env.checkout.requests.single.terms, isTrue);
    });

    testWidgets('guestCheckout off → sign-in gate for guests', (tester) async {
      final env = readyEnv();
      env.nav.onModal = (_) => env.auth.signIn(shopper);
      await pumpCommerce(tester, env, block(buildCheckoutFlow, props: const {'guestCheckout': false}));
      await tester.pumpAndSettle();
      expect(find.text('Sign in to check out'), findsOneWidget);
      await tester.tap(find.text('Sign in'));
      await tester.pumpAndSettle();
      expect(find.text('Sign in to check out'), findsNothing);
      expect(find.text('Billing details'), findsOneWidget);
    });

    testWidgets('server login_required on load → gate; sign-in reloads', (tester) async {
      final env = readyEnv();
      env.checkout.infoError = ApiException(code: 'appcanvas_login_required', message: 'Please sign in.', status: 401);
      env.nav.onModal = (_) {
        env.checkout.infoError = null;
        env.auth.signIn(shopper);
      };
      await pumpCommerce(tester, env, block(buildCheckoutFlow, props: const {'variant': 'single'}));
      await tester.pumpAndSettle();
      expect(find.text('Sign in to check out'), findsOneWidget);
      await tester.tap(find.text('Sign in'));
      await tester.pumpAndSettle();
      expect(env.checkout.infoCalls, 2);
      expect(find.text('Billing details'), findsOneWidget);
    });

    testWidgets('load error → retry', (tester) async {
      final env = readyEnv();
      env.checkout.infoError = ApiException(code: 'x', message: 'Store down.', status: 503);
      await pumpCommerce(tester, env, block(buildCheckoutFlow));
      await tester.pumpAndSettle();
      expect(find.text('Store down.'), findsOneWidget);
      env.checkout.infoError = null;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('Billing details'), findsOneWidget);
    });

    testWidgets('signed-in: saved default addresses prefill, picker applies another address', (tester) async {
      final env = CommerceEnv(user: shopper, saved: const [
        Address(id: 'adr_1', label: 'Home', firstName: 'Sam', lastName: 'Shopper', address1: '1 Home Rd', city: 'SF', state: 'CA', postcode: '94105', country: 'US', isDefaultBilling: true),
        Address(id: 'adr_2', label: 'Office', firstName: 'Sam', lastName: 'Shopper', address1: '9 Work Ave', city: 'NYC', state: 'NY', postcode: '10001', country: 'US'),
      ]);
      await pumpCommerce(tester, env, (context) => const CheckoutFlowView(variant: 'single', repriceDelay: Duration(milliseconds: 10)));
      await tester.pumpAndSettle();
      expect(find.text('1 Home Rd'), findsOneWidget);
      expect(find.text('shopper@example.com'), findsOneWidget);
      await tester.tap(find.text('Use a saved address'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Office'));
      await tester.pumpAndSettle();
      expect(find.text('9 Work Ave'), findsOneWidget);
      expect(env.cart.lastBilling?.state, 'NY');
      await tapPlace(tester);
      await tester.pumpAndSettle();
      expect(env.checkout.requests.single.billing['address1'], '9 Work Ave');
    });

    testWidgets('guest creating an account sends the password; checkout auth refreshes the user', (tester) async {
      final env = readyEnv();
      env.checkout.onPlace = (req, key, attempt) async => CheckoutResult(order: Order.fromJson(const {'id': 77}), auth: const {'user': {'id': 9}});
      await pumpCommerce(tester, env, block(buildCheckoutFlow, props: const {'variant': 'single', 'orderNotes': false}));
      await tester.pumpAndSettle();
      expect(find.text('Order notes *'), findsNothing);
      await tester.ensureVisible(find.text('Create an account'));
      await tester.tap(find.text('Create an account'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Create account password *'), 'short');
      await tapPlace(tester);
      await tester.pumpAndSettle();
      expect(env.checkout.requests, isEmpty);
      expect(find.text('Use at least 8 characters'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, 'Create account password *'), 'longer-secret');
      await tapPlace(tester);
      await tester.pumpAndSettle();
      final r = env.checkout.requests.single.toJson();
      expect(r['createAccount'], isTrue);
      expect(r['account'], {'password': 'longer-secret'});
      expect(env.auth.refreshUserCalls, 1);
    });

    testWidgets('RTL + text scale 1.3 render without overflow', (tester) async {
      final env = readyEnv();
      await pumpCommerce(tester, env, block(buildCheckoutFlow), rtl: true, textScale: 1.3, size: const Size(320, 900));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await pumpCommerce(tester, readyEnv(), block(buildCheckoutFlow, props: const {'variant': 'single'}), rtl: true, textScale: 1.3, size: const Size(320, 900), locale: const Locale('ar'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('بيانات الفاتورة'), findsOneWidget);
    });

    testWidgets('checkout.flow has no own horizontal outer padding', (tester) async {
      // the screen region / node style supplies the side inset: the form starts at x = 0 (LTR) and ends at the width (RTL)
      const screen = Size(390, 900);
      for (final rtl in [false, true]) {
        await pumpCommerce(tester, readyEnv(), block(buildCheckoutFlow, props: const {'variant': 'single'}), rtl: rtl, size: screen);
        await tester.pumpAndSettle();
        final rect = tester.getRect(find.byType(AutofillGroup));
        expect(rect.left, moreOrLessEquals(0, epsilon: 0.5));
        expect(rect.right, moreOrLessEquals(screen.width, epsilon: 0.5));
        expect(tester.getTopLeft(find.byType(AutofillGroup)).dy, greaterThanOrEqualTo(16), reason: 'vertical rhythm stays');
      }
    });
  });
}
