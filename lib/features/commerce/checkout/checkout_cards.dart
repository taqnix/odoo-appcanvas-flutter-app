// Selectable cards of checkout.flow: payment methods (`paymentStyle: cards`) and saved addresses (`addressStyle: cards`).
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../../core/models/account.dart';
import '../../../core/models/checkout.dart';
import '../../../core/strings.dart' show bidiIsolate;
import '../../../engine/app_icons.dart';
import '../../../engine/contracts.dart';
import '../../../engine/render/safe_url.dart';
import '../common/ui.dart';
import '../strings.dart';

/// A full-width card that is one choice of a mutually exclusive group: radio at the start, [child] beside it.
class SelectableCard extends StatelessWidget {
  const SelectableCard({
    super.key,
    required this.selected,
    required this.child,
    this.onTap,
    this.enabled = true,
    this.dense = false,
    this.leading,
    this.semanticsLabel,
    this.dashed = false,
  });
  final bool selected;
  final Widget child;
  final VoidCallback? onTap;
  final bool enabled;
  final bool dense;

  /// replaces the radio (the "Add new address" card shows a plus)
  final Widget? leading;
  final String? semanticsLabel;

  /// a dashed outline while it is not selected (the "add new" card)
  final bool dashed;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final radius = BorderRadius.circular(t.radius('lg'));
    final dashedNow = dashed && !selected;
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: selected,
      button: true,
      enabled: enabled,
      label: semanticsLabel,
      child: Material(
        color: selected ? t.primary.withValues(alpha: 0.06) : t.surface,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: dashedNow
              ? BorderSide.none
              : BorderSide(
                  color: selected ? t.primary : t.border,
                  width: selected ? 1.5 : 1,
                ),
        ),
        child: InkWell(
          customBorder: RoundedRectangleBorder(borderRadius: radius),
          onTap: enabled ? onTap : null,
          child: CustomPaint(
            foregroundPainter: dashedNow
                ? _DashedOutline(
                    color: t.textMuted.withValues(alpha: 0.6),
                    radius: radius.topLeft.x,
                  )
                : null,
            child: Container(
              constraints: BoxConstraints(minHeight: dense ? kTap : kTap + 12),
              padding: EdgeInsetsDirectional.symmetric(
                horizontal: 12,
                vertical: dense ? 8 : 12,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  leading ??
                      AppIcon(
                        selected
                            ? AppIcons.radioButtonChecked
                            : AppIcons.radioButtonUnchecked,
                        size: 22,
                        color: selected ? t.primary : t.textMuted,
                      ),
                  const SizedBox(width: 12),
                  Expanded(child: child),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A dashed rounded outline (1.2 px, 6 on / 4 off).
class _DashedOutline extends CustomPainter {
  _DashedOutline({required this.color, required this.radius});
  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Offset.zero & size,
          Radius.circular(radius),
        ).deflate(0.6),
      );
    for (final metric in path.computeMetrics()) {
      var d = 0.0;
      while (d < metric.length) {
        canvas.drawPath(
          metric.extractPath(d, (d + 6).clamp(0, metric.length).toDouble()),
          paint,
        );
        d += 10;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedOutline old) =>
      old.color != color || old.radius != radius;
}

/// Payment method as a card: radio, gateway icon (the gateway's own image when it sends one, else a generic glyph), title, description.
class PaymentCardTile extends StatelessWidget {
  const PaymentCardTile({
    super.key,
    required this.gateway,
    required this.selected,
    this.onTap,
    this.enabled = true,
    this.dense = false,
  });
  final Gateway gateway;
  final bool selected;
  final VoidCallback? onTap;
  final bool enabled;
  final bool dense;

  static NamedIcon glyphFor(String id) => switch (id) {
    'cod' => AppIcons.payments,
    'bacs' => AppIcons.accountBalance,
    'cheque' => AppIcons.receiptLongOutlined,
    _ => AppIcons.creditCard,
  };

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final url = safeMediaUrl(gateway.icon);
    final icon = Container(
      width: 40,
      height: 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: t.background,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: t.border),
      ),
      child: url == null
          ? AppIcon(
              glyphFor(gateway.id),
              size: 22,
              color: selected ? t.primary : t.textMuted,
            )
          : Padding(
              padding: const EdgeInsets.all(6),
              child: CachedNetworkImage(
                imageUrl: url,
                fit: BoxFit.contain,
                errorWidget: (_, _, _) =>
                    AppIcon(glyphFor(gateway.id), size: 22, color: t.textMuted),
                placeholder: (_, _) => const SizedBox.shrink(),
              ),
            ),
    );
    return SelectableCard(
      selected: selected,
      enabled: enabled,
      dense: dense,
      onTap: onTap,
      semanticsLabel: gateway.title,
      child: Row(
        children: [
          icon,
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  gateway.title,
                  style: textOf(context, 'body', weight: FontWeight.w600),
                ),
                if (gateway.description.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    gateway.description,
                    maxLines: selected ? null : 2,
                    overflow: selected ? null : TextOverflow.ellipsis,
                    style: textOf(context, 'bodySmall', color: t.textMuted),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A saved address as a card: radio, name (+ "Default"), the address on one line, the phone.
class AddressCardTile extends StatelessWidget {
  const AddressCardTile({
    super.key,
    required this.address,
    required this.selected,
    required this.forGroup,
    this.onTap,
    this.enabled = true,
    this.dense = false,
  });
  final Address address;
  final bool selected;

  /// billing | shipping: which default flag shows the "Default" pill
  final String forGroup;
  final VoidCallback? onTap;
  final bool enabled;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final title = (address.label ?? '').isNotEmpty
        ? address.label!
        : address.fullName;
    final isDefault = forGroup == 'shipping'
        ? address.isDefaultShipping
        : address.isDefaultBilling;
    return SelectableCard(
      selected: selected,
      enabled: enabled,
      dense: dense,
      onTap: onTap,
      semanticsLabel: [
        title,
        address.oneLine,
      ].where((e) => e.isNotEmpty).join(', '),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Flexible(
                child: Text(
                  title.isEmpty ? bidiIsolate(address.oneLine) : title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textOf(context, 'body', weight: FontWeight.w600),
                ),
              ),
              if (isDefault) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsetsDirectional.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: t.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    ct(context, 'checkout.defaultAddress'),
                    style: textOf(
                      context,
                      'caption',
                      color: t.primary,
                      weight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ],
          ),
          if (title.isNotEmpty && address.oneLine.isNotEmpty)
            Padding(
              padding: const EdgeInsetsDirectional.only(top: 2),
              child: Text(
                bidiIsolate(address.oneLine),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: textOf(context, 'bodySmall', color: t.textMuted),
              ),
            ),
          if (address.phone.isNotEmpty)
            Padding(
              padding: const EdgeInsetsDirectional.only(top: 2),
              child: Text(
                bidiIsolate(address.phone),
                style: textOf(context, 'caption', color: t.textMuted),
              ),
            ),
        ],
      ),
    );
  }
}

/// "Add new address": a card with a plus that reveals the form.
class AddAddressCard extends StatelessWidget {
  const AddAddressCard({
    super.key,
    required this.selected,
    this.onTap,
    this.enabled = true,
    this.dense = false,
  });
  final bool selected;
  final VoidCallback? onTap;
  final bool enabled;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return SelectableCard(
      selected: selected,
      enabled: enabled,
      dense: dense,
      onTap: onTap,
      semanticsLabel: ct(context, 'checkout.addAddress'),
      dashed: true,
      leading: Container(
        width: 22,
        height: 22,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: selected ? t.primary : t.surfaceAlt,
        ),
        child: AppIcon(
          AppIcons.add,
          size: 16,
          color: selected ? t.onPrimary : t.textMuted,
        ),
      ),
      child: Text(
        ct(context, 'checkout.addAddress'),
        style: textOf(context, 'body', weight: FontWeight.w600),
      ),
    );
  }
}
