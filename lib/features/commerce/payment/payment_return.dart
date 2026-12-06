// Pure payment-return logic: deep link parsing, status → outcome mapping and the WebView navigation policy.
//
// SECURITY: the `appcanvas://order-complete?order=&status=` link is only a HINT that the gateway is done — any page or
// iframe inside the WebView can navigate to it. Success is decided ONLY by the server (`GET /pay/{id}/status` → `paid` /
// `needsPayment`, see [outcomeForServerStatus]); the PaymentPage confirms every return link before reporting `paid`.
import 'package:flutter/foundation.dart' show kReleaseMode;

import '../../../app/config.dart';
import '../../../core/deep_link.dart';
import '../../../core/models/checkout.dart';
import '../common/status.dart';

/// `error`: the payment could not even start (missing / malformed / insecure payment URL).
enum PaymentOutcomeKind { paid, failed, pending, cancelled, error }

class PaymentOutcome {
  const PaymentOutcome(this.kind, {this.orderId, this.status = ''});
  final PaymentOutcomeKind kind;
  final int? orderId;
  final String status;
  bool get isPaid => kind == PaymentOutcomeKind.paid;
}

/// Order status key after the gateway → outcome. paid/processing/completed/on-hold count as success.
PaymentOutcomeKind outcomeForStatus(String status) {
  switch (normalizeStatus(status)) {
    case 'paid':
    case 'processing':
    case 'completed':
    case 'on-hold':
      return PaymentOutcomeKind.paid;
    case 'failed':
    case 'cancelled':
      return PaymentOutcomeKind.failed;
    default:
      return PaymentOutcomeKind.pending;
  }
}

/// The server's answer → outcome. Only `paid` / `needsPayment` (+ the order status key) from the SERVER count.
PaymentOutcomeKind outcomeForServerStatus(PayStatus s) {
  if (s.paid || (!s.needsPayment && outcomeForStatus(s.status) == PaymentOutcomeKind.paid)) return PaymentOutcomeKind.paid;
  if (outcomeForStatus(s.status) == PaymentOutcomeKind.failed) return PaymentOutcomeKind.failed;
  return PaymentOutcomeKind.pending;
}

/// The payment page URL, or null when it may not be opened: malformed, not http(s), no host, or plain http in a release
/// build.
Uri? paymentUriOf(String? url, {bool isRelease = kReleaseMode}) {
  final u = Uri.tryParse((url ?? '').trim());
  if (u == null || u.host.isEmpty || u.userInfo.isNotEmpty) return null;
  final scheme = u.scheme.toLowerCase();
  if (scheme == 'https' || (scheme == 'http' && !isRelease)) return u;
  return null;
}

/// `appcanvas://order-complete?order=ID&status=STATUS` → the CLAIMED outcome (null for any other link). Never trust its
/// kind for success — confirm with [outcomeForServerStatus].
PaymentOutcome? parsePaymentReturn(Object? url) {
  final link = DeepLink.parse(url);
  if (link == null || link.kind != DeepLinkKind.orderComplete) return null;
  final status = link.params['status'] ?? '';
  return PaymentOutcome(outcomeForStatus(status), orderId: link.id, status: status);
}

enum PaymentNav { allow, block, complete }

/// What the payment WebView does with a navigation:
/// * the app scheme → `complete` (the return deep link — still only a claim) or `block` (any other app link);
/// * https → `allow` (pay bridge, gateway redirects, 3-D Secure); plain http only to the pay-bridge host and never in a
///   release build;
/// * every other scheme (tel:, sms:, mailto:, intent:, javascript:, file:, data: …) → `block` (never auto-launched).
PaymentNav decidePaymentNavigation(Uri url, Uri payUrl, {bool isRelease = kReleaseMode}) {
  final scheme = url.scheme.toLowerCase();
  if (scheme == AppConfig.scheme) return parsePaymentReturn(url) != null ? PaymentNav.complete : PaymentNav.block;
  if (scheme == 'about' && url.path == 'blank') return PaymentNav.allow;
  if (scheme == 'https') return PaymentNav.allow;
  if (scheme == 'http' && !isRelease && url.host.toLowerCase() == payUrl.host.toLowerCase()) return PaymentNav.allow;
  return PaymentNav.block;
}
