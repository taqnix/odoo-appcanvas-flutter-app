// order.detail — one order: status + timeline, items, addresses, methods, totals, tracking, note and actions
// (Pay now, Buy again, Cancel).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/account.dart';
import '../../../core/models/order.dart';
import '../../../core/providers.dart';
import '../../../engine/contracts.dart';
import '../commerce_providers.dart';
import '../common/status.dart';
import '../common/ui.dart';
import '../payment/payment_page.dart';
import '../strings.dart';
import 'order_success.dart' show orderIdOf;
import '../../../engine/app_icons.dart';

Widget buildOrderDetail(BuildContext context, NodeContext n) => n.styled(OrderDetailView(
      orderId: orderIdOf(n),
      showTimeline: n.flag('showTimeline', fallback: true),
      allowReorder: n.flag('allowReorder', fallback: true),
      allowCancel: n.flag('allowCancel', fallback: true),
    ));

class OrderDetailView extends ConsumerStatefulWidget {
  const OrderDetailView({super.key, required this.orderId, this.showTimeline = true, this.allowReorder = true, this.allowCancel = true});
  final int? orderId;
  final bool showTimeline;
  final bool allowReorder;
  final bool allowCancel;
  @override
  ConsumerState<OrderDetailView> createState() => _OrderDetailViewState();
}

class _OrderDetailViewState extends ConsumerState<OrderDetailView> {
  Order? _order;
  Object? _error;
  bool _loading = true;
  String? _busy;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_load()));
  }

  Future<void> _load() async {
    final id = widget.orderId;
    if (id == null) {
      setState(() {
        _loading = false;
        _error = const _MissingOrder();
      });
      return;
    }
    setState(() {
      _loading = _order == null;
      _error = null;
    });
    try {
      final order = await ref.read(ordersRepositoryProvider).get(id);
      if (mounted) _order = order;
    } catch (e) {
      if (mounted) _error = e;
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _run(String action, Future<void> Function() body) async {
    if (_busy != null) return;
    setState(() => _busy = action);
    try {
      await body();
    } catch (e) {
      if (mounted) showToast(context, errorText(context, e), tone: 'error');
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _reorder(Order order) => _run('reorder', () async {
        final skipped = await ref.read(ordersRepositoryProvider).reorder(order.id);
        if (!mounted) return;
        unawaited(ref.read(cartProvider.notifier).refresh().catchError((Object _) {}));
        showToast(context, skipped.isEmpty ? ct(context, 'order.reordered') : ct(context, 'order.skipped', {'reasons': skipped.join('; ')}), tone: skipped.isEmpty ? 'success' : 'neutral');
        context.nav.openCart();
      });

  Future<void> _cancel(Order order) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(ct(d, 'order.cancelTitle')),
        content: Text(ct(d, 'order.cancelText')),
        actions: [
          TextButton(onPressed: () => Navigator.of(d).pop(false), child: Text(ct(d, 'order.keep'))),
          TextButton(onPressed: () => Navigator.of(d).pop(true), style: TextButton.styleFrom(foregroundColor: context.tokens.error), child: Text(ct(d, 'order.cancel'))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _run('cancel', () async {
      final updated = await ref.read(ordersRepositoryProvider).cancel(order.id);
      if (!mounted) return;
      setState(() => _order = updated);
      showToast(context, ct(context, 'order.cancelled'), tone: 'success');
      unawaited(_load());
    });
  }

  Future<void> _pay(Order order) => _run('pay', () async {
        final url = order.payUrl;
        if (url == null || url.isEmpty) return;
        final outcome = await PaymentPage.open(context, paymentUrl: url, orderId: order.id);
        if (!mounted) return;
        if (outcome.isPaid) showToast(context, ct(context, 'order.paid'), tone: 'success');
        await _load();
      });

  @override
  Widget build(BuildContext context) {
    final loggedIn = ref.watch(authProvider).isLoggedIn;
    const pad = EdgeInsetsDirectional.symmetric(vertical: 16);
    if (!loggedIn) {
      return EmptyState(
        icon: AppIcons.receiptLongOutlined,
        title: ct(context, 'orders.signinTitle'),
        cta: ct(context, 'orders.signin'),
        onCta: () async {
          if (await ensureSignedIn(context, ref)) unawaited(_load());
        },
      );
    }
    final order = _order;
    if (order == null) {
      if (_loading) return const Padding(padding: pad, child: SkeletonList(rows: 3, thumb: 56));
      return Padding(padding: pad, child: ErrorRetry(message: (_error == null || _error is _MissingOrder) ? ct(context, 'order.loadError') : errorText(context, _error!), onRetry: _load));
    }
    return Padding(padding: pad, child: _detail(order));
  }

  Widget _detail(Order o) {
    final t = context.tokens;
    const gap = SizedBox(height: 12);
    final totals = [
      ('subtotal', ct(context, 'totals.subtotal')),
      ('discount', ct(context, 'totals.discount')),
      ('shipping', ct(context, 'totals.shipping')),
      ('tax', ct(context, 'totals.tax')),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(header: true, child: Text(ct(context, 'orders.order', {'number': o.number}), style: textOf(context, 'title'))),
                  if (o.date != null) Text(ct(context, 'order.placed', {'date': formatDate(context, o.date)}), style: textOf(context, 'caption', color: t.textMuted)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Flexible(child: StatusPill(status: o.status, label: o.statusLabel)),
          ],
        ),
        gap,
        if (widget.showTimeline && o.timeline.isNotEmpty) ...[
          SectionCard(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [SectionTitle(ct(context, 'order.timeline')), const SizedBox(height: 10), OrderTimeline(events: o.timeline)])),
          gap,
        ],
        SectionCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SectionTitle(ct(context, 'order.items')),
              for (final item in o.items)
                Padding(
                  padding: const EdgeInsetsDirectional.only(top: 10),
                  child: InkWell(
                    onTap: item.productId > 0 ? () => context.nav.openProduct(item.productId) : null,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        CommerceImage(image: item.image, size: 56),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(item.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: textOf(context, 'bodySmall', weight: FontWeight.w600)),
                              if (item.attributes.isNotEmpty) Text(item.attributes.map((a) => '${a.key}: ${a.value}').join(' · '), style: textOf(context, 'caption', color: t.textMuted)),
                              Text(ct(context, 'order.qty', {'n': item.qty}), style: textOf(context, 'caption', color: t.textMuted)),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(item.total.formatted, style: textOf(context, 'bodySmall', weight: FontWeight.w600)),
                      ],
                    ),
                  ),
                ),
              Divider(height: 24, color: t.border),
              for (final (key, label) in totals)
                if (_shows(key, o.f(key))) KeyValueRow(label: label, value: key == 'discount' ? '-${o.f(key)}' : o.f(key), tone: key == 'discount' ? t.success : null),
              KeyValueRow(label: ct(context, 'totals.total'), value: o.f('total'), strong: true),
            ],
          ),
        ),
        gap,
        if (!o.shipping.isEmpty) ...[_addressCard(ct(context, 'order.shippingAddress'), o.shipping), gap],
        if (!o.billing.isEmpty) ...[_addressCard(ct(context, 'order.billing'), o.billing), gap],
        if (o.shippingMethods.isNotEmpty || o.paymentMethodTitle.isNotEmpty) ...[
          SectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (o.shippingMethods.isNotEmpty) KeyValueRow(label: ct(context, 'order.shippingMethod'), value: o.shippingMethods.join(', ')),
                if (o.paymentMethodTitle.isNotEmpty) KeyValueRow(label: ct(context, 'order.paymentMethod'), value: o.paymentMethodTitle),
              ],
            ),
          ),
          gap,
        ],
        if (o.tracking.isNotEmpty) ...[
          SectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SectionTitle(ct(context, 'order.tracking'), icon: AppIcons.localShippingOutlined),
                for (final tr in o.tracking)
                  InkWell(
                    onTap: (tr.url ?? '').isEmpty ? null : () => unawaited(context.nav.openUrl(tr.url!)),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: kTap),
                      child: Row(
                        children: [
                          Expanded(child: Text([tr.provider, tr.number].where((s) => s.isNotEmpty).join(' · '), style: textOf(context, 'body'))),
                          if ((tr.url ?? '').isNotEmpty) AppIcon(AppIcons.openInNew, size: 18, color: t.primary),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          gap,
        ],
        if (o.customerNote.isNotEmpty) ...[
          SectionCard(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [SectionTitle(ct(context, 'order.note')), const SizedBox(height: 6), Text(o.customerNote, style: textOf(context, 'body'))])),
          gap,
        ],
        if (o.canPay && (o.payUrl ?? '').isNotEmpty) ...[
          PrimaryButton(label: ct(context, 'pay.payNow'), icon: AppIcons.lockOutline, busy: _busy == 'pay', onPressed: _busy == null ? () => _pay(o) : null),
          const SizedBox(height: 8),
        ],
        if (widget.allowReorder && o.canReorder) ...[
          SecondaryButton(label: ct(context, 'order.reorder'), icon: AppIcons.replay, expand: true, busy: _busy == 'reorder', onPressed: _busy == null ? () => _reorder(o) : null),
          const SizedBox(height: 8),
        ],
        if (widget.allowCancel && o.canCancel)
          SecondaryButton(label: ct(context, 'order.cancel'), danger: true, expand: true, busy: _busy == 'cancel', onPressed: _busy == null ? () => _cancel(o) : null),
      ],
    );
  }

  Widget _addressCard(String title, Address a) {
    final t = context.tokens;
    final lines = [a.fullName, a.company, a.address1, a.address2, [a.city, a.state, a.postcode].where((s) => s.isNotEmpty).join(' '), a.country, a.phone, a.email ?? ''].where((s) => s.isNotEmpty);
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionTitle(title),
          const SizedBox(height: 6),
          for (final l in lines) Text(l, style: textOf(context, 'bodySmall', color: t.textMuted)),
        ],
      ),
    );
  }
}

/// The order API always sends every formatted total; discount/tax rows are only shown when the amount is not zero
/// (the formatted string contains a non-zero digit — no money is parsed or formatted here).
bool _shows(String key, String formatted) {
  if (formatted.isEmpty) return false;
  if (key == 'discount' || key == 'tax') return RegExp('[1-9]').hasMatch(formatted);
  return true;
}

/// Vertical status timeline (dots + connecting line).
class OrderTimeline extends StatelessWidget {
  const OrderTimeline({super.key, required this.events});
  final List<OrderEvent> events;
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < events.length; i++)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Column(
                  children: [
                    Container(width: 14, height: 14, margin: const EdgeInsetsDirectional.only(top: 3), decoration: BoxDecoration(shape: BoxShape.circle, color: statusColor(t, statusTone(events[i].status)))),
                    if (i < events.length - 1) Expanded(child: Container(width: 2, color: t.border)),
                  ],
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(bottom: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(events[i].label.isNotEmpty ? events[i].label : statusLabel(context, events[i].status), style: textOf(context, 'bodySmall', weight: FontWeight.w600)),
                        if (events[i].date != null) Text(formatDate(context, events[i].date), style: textOf(context, 'caption', color: t.textMuted)),
                        if (events[i].note.isNotEmpty) Text(events[i].note, style: textOf(context, 'caption', color: t.textMuted)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Marker error: no order id in the screen scope.
class _MissingOrder {
  const _MissingOrder();
}
