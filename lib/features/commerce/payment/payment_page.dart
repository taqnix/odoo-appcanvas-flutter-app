// Full-screen payment WebView: loads the single-use pay-bridge URL, intercepts `appcanvas://order-complete`, polls the
// order status every 3 s as a fallback, asks before leaving and clears cookies/cache when it closes.
// The return link is never trusted: it must name the order being paid, then the page shows "Confirming your payment…"
// and asks the SERVER (status URL, or the order for its signed-in owner); only a server-confirmed payment is `paid`.
// A missing / malformed / insecure payment URL ends at once with `error`; tel:/sms:/mailto: are never launched.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../../core/models/order.dart';
import '../../../core/providers.dart';
import '../../../engine/contracts.dart';
import '../common/ui.dart';
import '../strings.dart';
import 'payment_return.dart';
import '../../../engine/app_icons.dart';

/// The browser surface behind [PaymentPage] (a WebView in the app, a fake in tests).
abstract class PaymentBrowser {
  Widget build(BuildContext context);
  Future<void> load(Uri url);
  /// Clears cookies, cache and storage (nothing persists beyond the payment session).
  Future<void> dispose();
}

typedef PaymentBrowserFactory = PaymentBrowser Function({
  required PaymentNav Function(Uri url) onNavigate,
  required void Function(int progress) onProgress,
  required void Function(Uri? url, String description) onError,
});

final paymentBrowserProvider = Provider<PaymentBrowserFactory>((ref) => WebViewPaymentBrowser.new);

class WebViewPaymentBrowser implements PaymentBrowser {
  WebViewPaymentBrowser({required this.onNavigate, required this.onProgress, required this.onError}) {
    _controller
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(NavigationDelegate(
        onNavigationRequest: (request) {
          final uri = Uri.tryParse(request.url);
          if (uri == null) return NavigationDecision.prevent;
          return onNavigate(uri) == PaymentNav.allow ? NavigationDecision.navigate : NavigationDecision.prevent;
        },
        onProgress: onProgress,
        onWebResourceError: (error) {
          if (error.isForMainFrame == false) return;
          final uri = error.url == null ? null : Uri.tryParse(error.url!);
          // Some platforms report the custom-scheme redirect as a load error instead of a navigation request.
          if (uri != null && onNavigate(uri) == PaymentNav.complete) return;
          onError(uri, error.description);
        },
      ));
  }
  final PaymentNav Function(Uri url) onNavigate;
  final void Function(int progress) onProgress;
  final void Function(Uri? url, String description) onError;
  final WebViewController _controller = WebViewController();

  @override
  Widget build(BuildContext context) => WebViewWidget(controller: _controller);

  @override
  Future<void> load(Uri url) async {
    await WebViewCookieManager().clearCookies();
    await _controller.loadRequest(url);
  }

  @override
  Future<void> dispose() async {
    try {
      await WebViewCookieManager().clearCookies();
      await _controller.clearCache();
      await _controller.clearLocalStorage();
    } catch (_) {
      // the platform view may already be gone
    }
  }
}

class PaymentPage extends ConsumerStatefulWidget {
  const PaymentPage({
    super.key,
    required this.paymentUrl,
    this.statusUrl,
    this.orderId,
    this.confirmTimeout = const Duration(seconds: 15),
    this.confirmEvery = const Duration(seconds: 2),
  });
  final String paymentUrl;
  final String? statusUrl;
  final int? orderId;
  /// how long a return link waits for the server to confirm the payment before showing "not completed"
  final Duration confirmTimeout;
  final Duration confirmEvery;

  /// Pushes the page and completes with the outcome (cancelled when the shopper left).
  static Future<PaymentOutcome> open(BuildContext context, {required String paymentUrl, String? statusUrl, int? orderId}) async {
    final result = await Navigator.of(context, rootNavigator: true).push<PaymentOutcome>(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => PaymentPage(paymentUrl: paymentUrl, statusUrl: statusUrl, orderId: orderId),
    ));
    return result ?? PaymentOutcome(PaymentOutcomeKind.cancelled, orderId: orderId);
  }

  @override
  ConsumerState<PaymentPage> createState() => _PaymentPageState();
}

class _PaymentPageState extends ConsumerState<PaymentPage> {
  static const pollEvery = Duration(seconds: 3);
  late final Uri? _payUri = paymentUriOf(widget.paymentUrl);
  late final PaymentBrowser _browser;
  Timer? _poll;
  bool _polling = false;
  bool _finished = false;
  bool _confirming = false;
  int _progress = 0;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _browser = ref.read(paymentBrowserProvider)(onNavigate: _onNavigate, onProgress: _onProgress, onError: _onError);
    if (_payUri == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _finish(PaymentOutcome(PaymentOutcomeKind.error, orderId: widget.orderId)));
      return;
    }
    unawaited(_load());
    if (widget.statusUrl != null) _poll = Timer.periodic(pollEvery, (_) => _checkStatus());
  }

  Future<void> _load() async {
    final uri = _payUri;
    if (uri == null) return;
    try {
      await _browser.load(uri);
    } catch (e) {
      if (mounted) setState(() => _loadError = ct(context, 'pay.loadError'));
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
    unawaited(_browser.dispose());
    super.dispose();
  }

  PaymentNav _onNavigate(Uri url) {
    final pay = _payUri;
    if (pay == null) return PaymentNav.block;
    final decision = decidePaymentNavigation(url, pay);
    if (decision == PaymentNav.complete) {
      final claim = parsePaymentReturn(url);
      final expected = widget.orderId;
      // a return link for another order (or none) is ignored
      if (claim == null || claim.orderId == null || (expected != null && claim.orderId != expected)) return PaymentNav.block;
      if (!_confirming && !_finished) unawaited(_confirm(claim));
    }
    return decision;
  }

  /// Server truth for the order being paid: the status URL (carries the order key), else the order for its owner.
  Future<PaymentOutcomeKind?> _serverOutcome(int orderId) async {
    final statusUrl = widget.statusUrl;
    if (statusUrl != null) return outcomeForServerStatus(await ref.read(checkoutRepositoryProvider).payStatus(statusUrl));
    if (!ref.read(authProvider).isLoggedIn) return null;
    final Order order = await ref.read(ordersRepositoryProvider).get(orderId);
    if (!order.canPay && outcomeForStatus(order.status) == PaymentOutcomeKind.paid) return PaymentOutcomeKind.paid;
    return outcomeForStatus(order.status) == PaymentOutcomeKind.failed ? PaymentOutcomeKind.failed : PaymentOutcomeKind.pending;
  }

  /// The return link arrived: "Confirming your payment…" until the server says paid (success), or — when the gateway
  /// itself reported no success — the first server answer, or the timeout (→ not completed, with "View order").
  Future<void> _confirm(PaymentOutcome claim) async {
    final orderId = claim.orderId ?? widget.orderId!;
    _poll?.cancel();
    setState(() => _confirming = true);
    final deadline = DateTime.now().add(widget.confirmTimeout);
    var waited = Duration.zero;
    while (mounted && !_finished) {
      PaymentOutcomeKind? server;
      try {
        server = await _serverOutcome(orderId);
      } catch (_) {
        server = null; // offline / server error: keep trying until the deadline
      }
      if (!mounted || _finished) return;
      if (server == PaymentOutcomeKind.paid) {
        _finish(PaymentOutcome(PaymentOutcomeKind.paid, orderId: orderId, status: claim.status));
        return;
      }
      if (server != null && (server == PaymentOutcomeKind.failed || !claim.isPaid)) {
        final kind = server == PaymentOutcomeKind.failed || claim.kind == PaymentOutcomeKind.failed ? PaymentOutcomeKind.failed : PaymentOutcomeKind.pending;
        _finish(PaymentOutcome(kind, orderId: orderId, status: claim.status));
        return;
      }
      if (server == null && widget.statusUrl == null && !ref.read(authProvider).isLoggedIn) break; // nothing can confirm it
      if (DateTime.now().isAfter(deadline) || waited >= widget.confirmTimeout) break;
      await Future<void>.delayed(widget.confirmEvery);
      waited += widget.confirmEvery;
    }
    _finish(PaymentOutcome(PaymentOutcomeKind.pending, orderId: orderId, status: claim.status));
  }

  void _onProgress(int p) {
    if (mounted) setState(() => _progress = p);
  }

  void _onError(Uri? url, String description) {
    if (mounted && !_finished) setState(() => _loadError = ct(context, 'pay.loadError'));
  }

  Future<void> _checkStatus() async {
    final statusUrl = widget.statusUrl;
    if (statusUrl == null || _polling || _finished) return;
    _polling = true;
    try {
      final s = await ref.read(checkoutRepositoryProvider).payStatus(statusUrl);
      if (outcomeForServerStatus(s) == PaymentOutcomeKind.paid) {
        _finish(PaymentOutcome(PaymentOutcomeKind.paid, orderId: widget.orderId ?? s.id, status: s.status));
      }
    } catch (_) {
      // polling is only a fallback for the return link
    } finally {
      _polling = false;
    }
  }

  void _finish(PaymentOutcome outcome) {
    if (_finished || !mounted) return;
    _finished = true;
    _poll?.cancel();
    Navigator.of(context).pop(outcome);
  }

  Future<void> _confirmClose() async {
    if (_finished) return;
    final leave = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(ct(dialogContext, 'pay.leaveTitle')),
        content: Text(ct(dialogContext, 'pay.leaveText')),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: Text(ct(dialogContext, 'pay.stay'))),
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(true), child: Text(ct(dialogContext, 'pay.leave'))),
        ],
      ),
    );
    if (leave == true) _finish(PaymentOutcome(PaymentOutcomeKind.cancelled, orderId: widget.orderId));
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_confirmClose());
      },
      child: Scaffold(
        backgroundColor: t.background,
        appBar: AppBar(
          backgroundColor: t.background,
          foregroundColor: t.textColor,
          elevation: 0,
          leading: IconButton(tooltip: ct(context, 'pay.close'), icon: const AppIcon(AppIcons.close), onPressed: _confirmClose),
          title: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppIcon(AppIcons.lockOutline, size: 18, color: t.success),
              const SizedBox(width: 6),
              Flexible(child: Text(ct(context, 'pay.title'), overflow: TextOverflow.ellipsis, style: textOf(context, 'subtitle', weight: FontWeight.w600))),
            ],
          ),
          bottom: _progress > 0 && _progress < 100
              ? PreferredSize(preferredSize: const Size.fromHeight(2), child: LinearProgressIndicator(value: _progress / 100, minHeight: 2, color: t.primary, backgroundColor: t.surfaceAlt))
              : null,
        ),
        body: _confirming
            ? Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  CircularProgressIndicator(color: t.primary),
                  const SizedBox(height: 16),
                  Text(ct(context, 'pay.confirming'), textAlign: TextAlign.center, style: textOf(context, 'body', color: t.textMuted)),
                ]),
              )
            : _loadError != null
            ? Center(child: ErrorRetry(message: _loadError!, onRetry: () {
                setState(() => _loadError = null);
                unawaited(_load());
              }))
            : _browser.build(context),
      ),
    );
  }
}
