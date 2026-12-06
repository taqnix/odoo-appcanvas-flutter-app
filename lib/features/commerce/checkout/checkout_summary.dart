// checkout.summary — collapsible list of the cart lines with the total.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../../../core/strings.dart' show ltrIsolate;
import '../../../engine/contracts.dart';
import '../common/ui.dart';
import '../strings.dart';
import '../../../engine/app_icons.dart';

Widget buildCheckoutSummary(BuildContext context, NodeContext n) {
  final variant = n.option('variant', fallback: 'card');
  return n.styled(Padding(
    padding: const EdgeInsetsDirectional.symmetric(vertical: 8),
    // the one-line bar ALWAYS starts collapsed (`collapsed` is only for card / plain, which start open: today's behaviour)
    child: OrderSummaryCard(collapsed: variant == 'bar' || n.flag('collapsed'), showImages: n.flag('showImages', fallback: true), variant: variant),
  ));
}

class OrderSummaryCard extends ConsumerStatefulWidget {
  const OrderSummaryCard({super.key, this.collapsed = false, this.showImages = true, this.variant = 'card'});
  final bool collapsed;
  final bool showImages;

  /// card (today: lines on a surface card) | plain (no surface) | bar (a collapsed one-line "Order summary · $total" bar that expands to the lines)
  final String variant;
  @override
  ConsumerState<OrderSummaryCard> createState() => _OrderSummaryCardState();
}

class _OrderSummaryCardState extends ConsumerState<OrderSummaryCard> {
  late bool _open = !widget.collapsed;

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(cartProvider);
    final cart = async.valueOrNull;
    final t = context.tokens;
    if (cart == null) {
      return SectionCard(child: async.hasError ? ErrorRetry(message: ct(context, 'cart.loadError'), onRetry: () => ref.read(cartProvider.notifier).refresh().catchError((_) {})) : const SkeletonBox(height: 24));
    }
    if (cart.isEmpty) return const SizedBox.shrink();
    final bar = widget.variant == 'bar';
    final total = cart.totals.f('total');
    final header = Semantics(
      button: true,
      expanded: _open,
      hint: ct(context, 'summary.toggle'),
      child: InkWell(
        onTap: () => setState(() => _open = !_open),
        borderRadius: BorderRadius.circular(bar ? t.radius('md') : 8),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: kTap),
          child: Row(
            children: [
              AppIcon(AppIcons.receiptLongOutlined, size: 20, color: t.primary),
              const SizedBox(width: 8),
              if (bar)
                Expanded(child: Text(total.isEmpty ? ct(context, 'summary.bar') : '${ct(context, 'summary.bar')} · ${ltrIsolate(total)}', maxLines: 2, overflow: TextOverflow.ellipsis, style: textOf(context, 'subtitle', weight: FontWeight.w600)))
              else ...[
                Expanded(child: Text(ct(context, 'summary.title', {'count': cart.count}), style: textOf(context, 'subtitle', weight: FontWeight.w600))),
                Text(total, style: textOf(context, 'subtitle', weight: FontWeight.w600)),
              ],
              AppIcon(_open ? AppIcons.expandLess : AppIcons.expandMore, color: t.textMuted),
            ],
          ),
        ),
      ),
    );
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        if (_open)
          for (final line in cart.items)
            Padding(
              padding: const EdgeInsetsDirectional.only(top: 10),
              child: Row(
                children: [
                  if (widget.showImages) ...[CommerceImage(image: line.image, size: 44, radius: 8), const SizedBox(width: 10)],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${line.qty} × ${line.name}', maxLines: 2, overflow: TextOverflow.ellipsis, style: textOf(context, 'bodySmall')),
                        if (line.attributes.isNotEmpty) Text(line.attributes.map((a) => a.value).join(' · '), style: textOf(context, 'caption', color: t.textMuted)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(line.lineTotal.formatted, style: textOf(context, 'bodySmall', weight: FontWeight.w600)),
                ],
              ),
            ),
      ],
    );
    if (widget.variant == 'plain') return content;
    if (bar) {
      // a bar: surface, radius md, the whole block is the bar (its lines open inside it)
      return DecoratedBox(
        decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(t.radius('md'))),
        child: Padding(padding: const EdgeInsetsDirectional.symmetric(horizontal: 14, vertical: 2), child: _open ? Padding(padding: const EdgeInsetsDirectional.only(bottom: 12), child: content) : content),
      );
    }
    return SectionCard(child: content);
  }
}
