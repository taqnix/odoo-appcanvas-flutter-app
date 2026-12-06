// cart.freeShipping — "Add $X more for free shipping" with an animated progress bar (docs/CART_CHECKOUT_LAYOUTS.md §2).
// Reads `freeShipping` ({threshold, remaining, qualified}, minor units) from the cart; nothing is drawn (not even the node's own
// margin / padding) while the cart is empty, the server sent no (or a malformed) rule, the shopper qualified and `showWhenQualified` is off,
// or the minimum is met but the rule is not (`qualified` false with nothing remaining: a rule that also needs a coupon still waits for it;
// the block never says "Add $0.00 more"). Progress comes from the server's `remaining`, never from the cart subtotal.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/cart.dart';
import '../../../core/models/common.dart' show CurrencyInfo;
import '../../../core/providers.dart';
import '../../../core/strings.dart' show ltrIsolate;
import '../../../engine/app_icons.dart';
import '../../../engine/contracts.dart';
import '../common/ui.dart';
import '../strings.dart';

Widget buildCartFreeShipping(BuildContext context, NodeContext n) {
  final t = context.tokens;
  final rawIcon = n.raw('icon');
  // absent = the default truck; an explicitly empty icon draws none
  final icon = n.iconOf(rawIcon ?? 'local_shipping') ?? (rawIcon == null ? context.appIcon(AppIcons.localShippingOutlined) : null);
  return FreeShippingView(
    wrap: n.styled,
    message: n.text('message', fallback: ct(context, 'free.message')),
    successMessage: n.text('successMessage', fallback: ct(context, 'free.success')),
    showWhenQualified: n.flag('showWhenQualified', fallback: true),
    variant: n.option('variant', fallback: 'card'),
    icon: icon,
    barColor: n.color('barColor') ?? t.primary,
  );
}

/// `{remaining}` / `{threshold}` replaced by the shop-formatted amounts (isolated left-to-right inside RTL text).
String freeShippingText(String template, FreeShipping fs, CurrencyInfo currency) =>
    template.replaceAll('{remaining}', ltrIsolate(currency.format(fs.remaining))).replaceAll('{threshold}', ltrIsolate(currency.format(fs.threshold)));

class FreeShippingView extends ConsumerWidget {
  const FreeShippingView({
    super.key,
    this.wrap,
    required this.message,
    required this.successMessage,
    this.showWhenQualified = true,
    this.variant = 'card',
    this.icon,
    this.barColor,
  });

  /// the node's style box (null in isolation)
  final Widget Function(Widget child)? wrap;
  final String message;
  final String successMessage;
  final bool showWhenQualified;

  /// card | bar
  final String variant;
  final IconData? icon;
  final Color? barColor;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cart = ref.watch(cartProvider).valueOrNull;
    final fs = cart?.freeShipping;
    if (cart == null || cart.isEmpty || fs == null || (fs.qualified && !showWhenQualified) || (!fs.qualified && fs.remaining <= 0)) return const SizedBox.shrink();
    final t = context.tokens;
    final color = barColor ?? t.primary;
    final text = fs.qualified ? successMessage : freeShippingText(message, fs, cart.currency);
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final lead = fs.qualified ? context.appIcon(AppIcons.checkCircle) : icon;
    final leadColor = fs.qualified ? t.success : color;
    final percent = (fs.progress * 100).round();

    final caption = Row(
      children: [
        if (lead != null) ...[Icon(lead, size: variant == 'bar' ? 18 : 22, color: leadColor), const SizedBox(width: 8)],
        Expanded(child: Text(text, style: textOf(context, 'bodySmall', weight: FontWeight.w600))),
      ],
    );
    final bar = TweenAnimationBuilder<double>(
      tween: Tween<double>(end: fs.progress),
      duration: reduce ? Duration.zero : const Duration(milliseconds: 250),
      curve: Curves.easeOut,
      builder: (context, v, _) => ClipRRect(
        borderRadius: BorderRadius.circular(999),
        child: SizedBox(
          height: 6,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(color: color.withValues(alpha: 0.18)),
              FractionallySizedBox(key: const ValueKey('free-shipping-fill'), alignment: AlignmentDirectional.centerStart, widthFactor: v.clamp(0.0, 1.0).toDouble(), child: ColoredBox(color: color)),
            ],
          ),
        ),
      ),
    );
    final body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [caption, const SizedBox(height: 8), bar]);
    final child = Semantics(
      container: true,
      liveRegion: true,
      label: text,
      value: '$percent%',
      child: ExcludeSemantics(
        child: variant == 'bar'
            ? Padding(padding: const EdgeInsetsDirectional.symmetric(vertical: 8), child: body)
            : Padding(
                padding: const EdgeInsetsDirectional.symmetric(vertical: 8),
                child: DecoratedBox(
                  key: const ValueKey('free-shipping-card'),
                  decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(t.radius('lg'))),
                  child: Padding(padding: const EdgeInsetsDirectional.all(12), child: body),
                ),
              ),
      ),
    );
    return wrap == null ? child : wrap!(child);
  }
}
