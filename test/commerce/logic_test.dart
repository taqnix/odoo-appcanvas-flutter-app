import 'package:appcanvas_app/features/commerce/checkout/idempotency.dart';
import 'package:appcanvas_app/features/commerce/common/status.dart';
import 'package:appcanvas_app/features/commerce/payment/payment_return.dart';
import 'package:appcanvas_app/features/commerce/cart/cart_items.dart';
import 'package:appcanvas_app/core/models/cart.dart';
import 'package:appcanvas_app/core/models/checkout.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart';

void main() {
  group('IdempotencyKeeper', () {
    test('same payload reuses the key, a changed payload gets a new one, reset starts over', () {
      var n = 0;
      final k = IdempotencyKeeper(generate: () => 'key-${++n}');
      expect(k.keyFor('a'), 'key-1');
      expect(k.keyFor('a'), 'key-1');
      expect(k.keyFor('b'), 'key-2');
      expect(k.keyFor('a'), 'key-3');
      k.reset();
      expect(k.keyFor('a'), 'key-4');
    });

    test('default keys are uuids within the 8–128 char limit', () {
      final key = IdempotencyKeeper().keyFor('x');
      expect(key.length, inInclusiveRange(8, 128));
    });
  });

  group('payment return', () {
    test('parses appcanvas://order-complete and maps statuses', () {
      final ok = parsePaymentReturn('appcanvas://order-complete?order=12&status=processing');
      expect(ok?.kind, PaymentOutcomeKind.paid);
      expect(ok?.orderId, 12);
      for (final s in ['completed', 'on-hold', 'paid', 'wc-processing']) {
        expect(outcomeForStatus(s), PaymentOutcomeKind.paid, reason: s);
      }
      expect(parsePaymentReturn('appcanvas://order-complete?order=12&status=failed')?.kind, PaymentOutcomeKind.failed);
      expect(outcomeForStatus('cancelled'), PaymentOutcomeKind.failed);
      expect(parsePaymentReturn('appcanvas://order-complete?order=12&status=pending')?.kind, PaymentOutcomeKind.pending);
      expect(parsePaymentReturn('appcanvas://order-complete?order=12')?.kind, PaymentOutcomeKind.pending);
      expect(parsePaymentReturn('appcanvas://product?id=3'), isNull);
      expect(parsePaymentReturn('https://shop.example.com/'), isNull);
    });

    test('navigation policy', () {
      final pay = Uri.parse('https://shop.example.com/appcanvas/v1/pay/12?t=abc');
      PaymentNav d(String u) => decidePaymentNavigation(Uri.parse(u), pay);
      expect(d('https://shop.example.com/payment/pay/12'), PaymentNav.allow);
      expect(d('https://www.paypal.com/checkoutnow'), PaymentNav.allow);
      expect(d('http://evil.example.net/'), PaymentNav.block);
      expect(d('appcanvas://order-complete?order=12&status=processing'), PaymentNav.complete);
      expect(d('appcanvas://product?id=1'), PaymentNav.block);
      // L4: never auto-launched from the payment page
      expect(d('tel:+15550100'), PaymentNav.block);
      expect(d('sms:+15550100'), PaymentNav.block);
      expect(d('mailto:a@example.com'), PaymentNav.block);
      expect(d('intent://scan#Intent;end'), PaymentNav.block);
      expect(d('javascript:alert(1)'), PaymentNav.block);
      expect(d('about:blank'), PaymentNav.allow);
    });

    test('L3: plain http pay-bridge pages only outside release builds', () {
      final pay = Uri.parse('http://localhost:8071/appcanvas/v1/pay/12?t=abc');
      expect(decidePaymentNavigation(Uri.parse('http://localhost:8071/shop/checkout'), pay, isRelease: false), PaymentNav.allow);
      expect(decidePaymentNavigation(Uri.parse('http://localhost:8071/shop/checkout'), pay, isRelease: true), PaymentNav.block);
      expect(paymentUriOf('http://localhost:8071/appcanvas/v1/pay/1', isRelease: false), isNotNull);
      expect(paymentUriOf('http://localhost:8071/appcanvas/v1/pay/1', isRelease: true), isNull);
      expect(paymentUriOf('https://shop.example.com/pay/1', isRelease: true), isNotNull);
      for (final bad in [null, '', 'not a url', 'javascript:alert(1)', 'https://', 'https://user:pw@shop.example.com/pay', 'file:///etc/passwd']) {
        expect(paymentUriOf(bad, isRelease: false), isNull, reason: '$bad');
      }
    });

    test('M2: only the server status decides success', () {
      expect(outcomeForServerStatus(const PayStatus(id: 1, status: 'pending', needsPayment: true)), PaymentOutcomeKind.pending);
      expect(outcomeForServerStatus(const PayStatus(id: 1, status: 'completed', needsPayment: true)), PaymentOutcomeKind.pending, reason: 'still needs payment');
      expect(outcomeForServerStatus(const PayStatus(id: 1, status: 'processing', paid: true)), PaymentOutcomeKind.paid);
      expect(outcomeForServerStatus(const PayStatus(id: 1, status: 'on-hold')), PaymentOutcomeKind.paid);
      expect(outcomeForServerStatus(const PayStatus(id: 1, status: 'cancelled')), PaymentOutcomeKind.failed);
      expect(outcomeForServerStatus(const PayStatus(id: 1, status: 'failed', needsPayment: true)), PaymentOutcomeKind.failed);
    });
  });

  test('order status → pill tone', () {
    expect(statusTone('processing'), StatusTone.primary);
    expect(statusTone('completed'), StatusTone.success);
    expect(statusTone('on-hold'), StatusTone.warning);
    expect(statusTone('wc-cancelled'), StatusTone.error);
    expect(statusTone('failed'), StatusTone.error);
    expect(statusTone('pending'), StatusTone.muted);
    expect(statusTone('refunded'), StatusTone.muted);
    expect(statusTone('custom-status'), StatusTone.muted);
  });

  test('line max quantity respects product limit and stock unless on backorder', () {
    CartItem item(JsonLike j) => CartItem.fromJson(j);
    expect(lineMaxQty(item(itemJson(maxQty: 5, stockQty: 3))), 3);
    expect(lineMaxQty(item(itemJson(maxQty: 2, stockQty: 3))), 2);
    expect(lineMaxQty(item(itemJson(stockQty: 3, backorder: true))), isNull);
    expect(lineMaxQty(item(itemJson(maxQty: -1))), isNull);
  });
}

typedef JsonLike = Map<String, dynamic>;
