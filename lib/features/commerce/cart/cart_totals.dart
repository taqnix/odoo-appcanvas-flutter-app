// cart.totals and cart.checkoutButton — server-formatted totals and the button that starts the checkout.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/features.dart';
import '../../../core/models/cart.dart';
import '../../../core/models/common.dart';
import '../../../core/providers.dart';
import '../../../core/strings.dart';
import '../../../engine/contracts.dart';
import '../commerce_providers.dart' show ensureSignedIn;
import '../common/ui.dart';
import '../strings.dart';
import '../../../engine/app_icons.dart';

Widget buildCartTotals(BuildContext context, NodeContext n) => n.styled(Padding(
      padding: const EdgeInsetsDirectional.symmetric(vertical: 8),
      child: CartTotalsView(
        breakdown: n.flag('breakdown', fallback: true),
        variant: n.option('variant', fallback: 'card'),
        // a node without the prop keeps today's totals (no savings row)
        showSavings: optFlag(n, 'showSavings') ?? false,
      ),
    ));

Widget buildCheckoutButton(BuildContext context, NodeContext n) => n.styled(CheckoutButtonView(
      label: n.text('label', fallback: 'Checkout'),
      showTotal: n.flag('showTotal', fallback: true),
      variant: n.option('variant', fallback: 'button'),
      onBeginCheckout: (cart) => n.track('begin_checkout', props: {'value': cart.totals.total, 'items': cart.count, 'currency': cart.currency.code}),
    ));

/// Subtotal / discount / shipping / fees / tax / total rows (only server `formatted` strings), plus the optional "You saved" row.
/// [variant]: `card` (rows on a surface card, today's look) | `plain` (no surface) | `receipt` (dotted leaders, tabular figures, a dashed
/// divider above the total, on a surface card). [card] = false is the older way to ask for `plain`.
class CartTotalsView extends ConsumerWidget {
  const CartTotalsView({super.key, this.breakdown = true, this.card = true, this.variant = 'card', this.showSavings = false});
  final bool breakdown;
  final bool card;
  final String variant;

  /// "You saved $X" in the success colour when coupons + sale prices saved something
  final bool showSavings;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cart = ref.watch(cartProvider).valueOrNull;
    if (cart == null || cart.isEmpty) return const SizedBox.shrink();
    final t = context.tokens;
    final totals = cart.totals;
    final receipt = variant == 'receipt';
    final saved = showSavings ? cart.savings : 0;
    Widget row(String label, String value, {bool strong = false, Color? tone, bool toneLabel = false}) =>
        receipt ? ReceiptRow(label: label, value: value, strong: strong, tone: tone) : KeyValueRow(label: label, value: value, strong: strong, tone: tone, toneLabel: toneLabel);
    final rows = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (breakdown) ...[
          row(ct(context, 'totals.subtotal'), totals.f('subtotal')),
          if (totals.discount != 0 && totals.f('discount').isNotEmpty) row(ct(context, 'totals.discount'), '-${totals.f('discount')}', tone: t.success),
          if (cart.needsShipping && totals.f('shipping').isNotEmpty) row(ct(context, 'totals.shipping'), totals.f('shipping')),
          for (final fee in totals.fees) row(fee.name, fee.formatted),
          if (totals.tax != 0 && totals.f('tax').isNotEmpty) row(ct(context, 'totals.tax'), totals.f('tax')),
          if (receipt) const Padding(padding: EdgeInsetsDirectional.symmetric(vertical: 8), child: DashedLine()) else Divider(height: 16, color: t.border),
        ],
        row(ct(context, 'totals.total'), totals.f('total'), strong: true),
        if (saved > 0) ...[
          const SizedBox(height: 4),
          row(ct(context, 'totals.saved'), ltrIsolate(cart.currency.format(saved)), tone: t.success, toneLabel: true),
        ],
      ],
    );
    return (variant == 'plain' || !card) ? rows : SectionCard(child: rows);
  }
}

/// True when the cart cannot be checked out as is (empty, an out-of-stock line or an error notice).
bool cartBlocksCheckout(Cart cart) => cart.isEmpty || cart.items.any((i) => i.stockStatus == 'outofstock') || cart.notices.any((n) => n.type == 'error');

class CheckoutButtonView extends ConsumerStatefulWidget {
  const CheckoutButtonView({super.key, required this.label, this.showTotal = true, this.variant = 'button', this.onBeginCheckout});
  final String label;
  final bool showTotal;

  /// button (label · total inside the button) | bar (the total as a caption + amount at the start, the button at the end)
  final String variant;
  final void Function(Cart cart)? onBeginCheckout;
  @override
  ConsumerState<CheckoutButtonView> createState() => _CheckoutButtonViewState();
}

class _CheckoutButtonViewState extends ConsumerState<CheckoutButtonView> {
  bool _busy = false;

  Future<void> _go(Cart cart) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (!ref.read(authProvider).isLoggedIn) {
        // Guest checkout off (the release's switch, or the store without guest orders) → sign in first.
        bool needsLogin = !ref.read(appFeaturesProvider).guestCheckout;
        try {
          final info = await ref.read(checkoutRepositoryProvider).info();
          needsLogin = needsLogin || (!info.guestCheckout && !info.registrationEnabled);
        } on ApiException catch (e) {
          needsLogin = needsLogin || e.code == 'appcanvas_login_required';
        } catch (_) {
          // checkout itself reports the problem
        }
        if (!mounted) return;
        if (needsLogin && !await ensureSignedIn(context, ref)) return;
      }
      if (!mounted) return;
      widget.onBeginCheckout?.call(cart);
      context.nav.open('checkout');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cart = ref.watch(cartProvider).valueOrNull ?? Cart.empty;
    final disabled = cartBlocksCheckout(cart);
    final total = cart.totals.f('total');
    if (widget.variant == 'bar') {
      return TotalActionBar(
        label: widget.label,
        total: widget.showTotal && !cart.isEmpty ? total : null,
        busy: _busy,
        onPressed: disabled ? null : () => _go(cart),
      );
    }
    return Padding(
      padding: const EdgeInsetsDirectional.symmetric(vertical: 8),
      child: PrimaryButton(
        label: widget.label,
        trailing: widget.showTotal && total.isNotEmpty && !cart.isEmpty ? ltrIsolate(total) : null,
        icon: AppIcons.lockOutline,
        busy: _busy,
        onPressed: disabled ? null : () => _go(cart),
      ),
    );
  }
}
