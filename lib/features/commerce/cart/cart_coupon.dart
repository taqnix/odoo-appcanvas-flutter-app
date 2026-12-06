// cart.coupon — inline coupon field (or a "Have a coupon?" row opening a sheet) + applied coupon chips.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../../../engine/contracts.dart';
import '../common/ui.dart';
import '../strings.dart';
import '../../../engine/app_icons.dart';

Widget buildCartCoupon(BuildContext context, NodeContext n) {
  final variant = n.option('variant', fallback: 'inline');
  return n.styled(CartCouponView(sheet: variant == 'sheet', chip: variant == 'chip'));
}

class CartCouponView extends ConsumerWidget {
  const CartCouponView({super.key, this.sheet = false, this.chip = false});
  final bool sheet;

  /// `chip`: a compact "Have a promo code?" row with an add icon that opens the same sheet as [sheet]; applied coupons are removable chips under it
  final bool chip;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cart = ref.watch(cartProvider).valueOrNull;
    if (cart == null || cart.isEmpty) return const SizedBox.shrink();
    if (!sheet && !chip) return const Padding(padding: EdgeInsetsDirectional.symmetric(vertical: 8), child: CouponBox());
    final t = context.tokens;
    if (chip) {
      return Padding(
        padding: const EdgeInsetsDirectional.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              button: true,
              label: ct(context, 'coupon.add'),
              excludeSemantics: true,
              child: InkWell(
                borderRadius: BorderRadius.circular(t.cardRadius),
                onTap: () => _openSheet(context),
                child: Container(
                  constraints: const BoxConstraints(minHeight: kTap),
                  child: Row(
                    children: [
                      AppIcon(AppIcons.localOfferOutlined, color: t.primary, size: 20),
                      const SizedBox(width: 10),
                      Expanded(child: Text(ct(context, 'coupon.promo'), style: textOf(context, 'bodySmall', weight: FontWeight.w700))),
                      Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(color: t.primary.withValues(alpha: 0.12), shape: BoxShape.circle),
                        child: AppIcon(AppIcons.add, size: 18, color: t.primary),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (cart.coupons.isNotEmpty) ...[const SizedBox(height: 8), const AppliedCoupons()],
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsetsDirectional.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            color: t.surface,
            borderRadius: BorderRadius.circular(t.cardRadius),
            child: InkWell(
              borderRadius: BorderRadius.circular(t.cardRadius),
              onTap: () => _openSheet(context),
              child: Container(
                constraints: const BoxConstraints(minHeight: kTap + 8),
                padding: const EdgeInsetsDirectional.symmetric(horizontal: 14, vertical: 10),
                child: Row(
                  children: [
                    AppIcon(AppIcons.localOfferOutlined, color: t.primary, size: 20),
                    const SizedBox(width: 10),
                    Expanded(child: Text(ct(context, 'coupon.have'), style: textOf(context, 'body'))),
                    AppIcon(Directionality.of(context) == TextDirection.rtl ? AppIcons.chevronLeft : AppIcons.chevronRight, color: t.textMuted),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          const AppliedCoupons(),
        ],
      ),
    );
  }

  static void _openSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: context.tokens.background,
      builder: (sheetContext) => Padding(
        padding: EdgeInsetsDirectional.only(start: 16, end: 16, top: 20, bottom: MediaQuery.viewInsetsOf(sheetContext).bottom + 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionTitle(ct(sheetContext, 'coupon.have'), icon: AppIcons.localOfferOutlined),
            const SizedBox(height: 12),
            CouponBox(autofocus: true, onApplied: () => Navigator.of(sheetContext).maybePop()),
          ],
        ),
      ),
    );
  }
}

/// Field + Apply button; coupon errors (appcanvas_coupon_invalid …) are shown under the field.
class CouponBox extends ConsumerStatefulWidget {
  const CouponBox({super.key, this.autofocus = false, this.onApplied, this.showApplied = true});
  final bool autofocus;
  final VoidCallback? onApplied;
  final bool showApplied;
  @override
  ConsumerState<CouponBox> createState() => _CouponBoxState();
}

class _CouponBoxState extends ConsumerState<CouponBox> {
  final _controller = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _apply() async {
    if (_busy) return;
    final code = _controller.text.trim();
    if (code.isEmpty) {
      setState(() => _error = ct(context, 'coupon.empty'));
      return;
    }
    final applied = ct(context, 'coupon.applied');
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(cartProvider.notifier).applyCoupon(code);
      if (!mounted) return;
      _controller.clear();
      showToast(context, applied, tone: 'success');
      widget.onApplied?.call();
    } catch (e) {
      if (mounted) _error = errorText(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final border = OutlineInputBorder(borderRadius: BorderRadius.circular(t.inputRadius), borderSide: BorderSide(color: t.border));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextField(
                controller: _controller,
                autofocus: widget.autofocus,
                enabled: !_busy,
                textCapitalization: TextCapitalization.characters,
                autocorrect: false,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _apply(),
                onChanged: (_) {
                  if (_error != null) setState(() => _error = null);
                },
                style: textOf(context, 'body'),
                decoration: InputDecoration(
                  labelText: ct(context, 'coupon.label'),
                  prefixIcon: AppIcon(AppIcons.localOfferOutlined, color: t.textMuted),
                  errorText: _error,
                  errorMaxLines: 3,
                  isDense: true,
                  filled: true,
                  fillColor: t.background,
                  border: border,
                  enabledBorder: border,
                  focusedBorder: border.copyWith(borderSide: BorderSide(color: t.primary, width: 1.5)),
                  errorBorder: border.copyWith(borderSide: BorderSide(color: t.error)),
                  focusedErrorBorder: border.copyWith(borderSide: BorderSide(color: t.error, width: 1.5)),
                ),
              ),
            ),
            const SizedBox(width: 8),
            SecondaryButton(label: ct(context, 'coupon.apply'), busy: _busy, onPressed: _apply),
          ],
        ),
        if (widget.showApplied) ...[const SizedBox(height: 8), const AppliedCoupons()],
      ],
    );
  }
}

class AppliedCoupons extends ConsumerStatefulWidget {
  const AppliedCoupons({super.key});
  @override
  ConsumerState<AppliedCoupons> createState() => _AppliedCouponsState();
}

class _AppliedCouponsState extends ConsumerState<AppliedCoupons> {
  final Set<String> _removing = {};

  Future<void> _remove(String code) async {
    if (_removing.contains(code)) return;
    setState(() => _removing.add(code));
    try {
      await ref.read(cartProvider.notifier).removeCoupon(code);
    } catch (e) {
      if (mounted) showToast(context, errorText(context, e), tone: 'error');
    } finally {
      if (mounted) setState(() => _removing.remove(code));
    }
  }

  @override
  Widget build(BuildContext context) {
    final coupons = ref.watch(cartProvider).valueOrNull?.coupons ?? const [];
    if (coupons.isEmpty) return const SizedBox.shrink();
    final t = context.tokens;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final c in coupons)
          Container(
            padding: const EdgeInsetsDirectional.only(start: 10),
            decoration: BoxDecoration(color: t.success.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(999)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppIcon(AppIcons.checkCircle, size: 16, color: t.success),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    c.formatted.isEmpty ? c.code.toUpperCase() : '${c.code.toUpperCase()} · -${c.formatted}',
                    overflow: TextOverflow.ellipsis,
                    style: textOf(context, 'label', color: t.success, weight: FontWeight.w600),
                  ),
                ),
                Semantics(
                  button: true,
                  label: ct(context, 'coupon.remove', {'code': c.code}),
                  excludeSemantics: true,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: _removing.contains(c.code) ? null : () => _remove(c.code),
                    child: SizedBox(
                      width: kTap,
                      height: kTap,
                      child: _removing.contains(c.code)
                          ? Center(child: SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: t.success)))
                          : AppIcon(AppIcons.close, size: 16, color: t.success),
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
