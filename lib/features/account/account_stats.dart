// account.stats — 1..4 counters of the signed-in shopper (orders, wishlist, addresses, unread notifications, items in the cart)
// in one row (docs/ACCOUNT_LAYOUTS.md §2). Counts come from `GET /me/summary` (accountSummaryProvider) and the local cart; "–" while
// they are unknown; `99+` above 99. Every cell is a button: the item's own action, else the matching screen.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/features.dart';
import '../../core/json.dart';
import '../../core/models/summary.dart';
import '../../core/providers.dart';
import '../../engine/blocks/kit.dart' show FitLabel;
import '../../engine/contracts.dart';
import '../../engine/icons.dart';
import '../../engine/runtime/feature_gate.dart';
import 'account_layout_kit.dart';
import 'account_strings.dart';
import 'account_summary.dart';

Widget buildAccountStats(BuildContext context, NodeContext n) {
  final items = _parseItems(n);
  if (items.isEmpty) return const SizedBox.shrink();
  final variant = switch (n.option('variant', fallback: 'divided')) {
    'cards' => 'cards',
    'plain' => 'plain',
    _ => 'divided',
  };
  // 8 px above and below unless the node has a padding of its own (like the designer)
  final pad = nodeStyle(n)['padding'] == null ? const EdgeInsetsDirectional.symmetric(vertical: 8) : EdgeInsetsDirectional.zero;
  return n.styled(
    Padding(
      padding: pad,
      child: _AccountStats(n: n, items: items, variant: variant, showIcons: n.flag('showIcons'), hideForGuests: n.flag('hideForGuests', fallback: true)),
    ),
  );
}

const _kinds = {'orders', 'wishlist', 'addresses', 'notifications', 'cart'};
const _standardIcon = {'orders': 'receipt_long', 'wishlist': 'favorite_border', 'addresses': 'location_on', 'notifications': 'notifications', 'cart': 'shopping_bag'};

class _Item {
  const _Item({required this.kind, required this.label, required this.icon, this.action});
  final String kind;
  final String label;
  final String icon;
  final JsonMap? action;
}

/// The first four valid rows; a row that is not a map is skipped, an unknown `kind` is `orders` (the registry default).
List<_Item> _parseItems(NodeContext n) {
  final rows = n.list('items');
  return [
    for (final r in rows.take(4))
      () {
        final kind = _kinds.contains(str(r['kind'])) ? str(r['kind']) : 'orders';
        final action = r['action'];
        return _Item(kind: kind, label: itemLabel(n, r['label'], ''), icon: str(r['icon']).trim(), action: action is Map && action['type'] is String ? asMap(action) : null);
      }(),
  ];
}

class _AccountStats extends ConsumerWidget {
  const _AccountStats({required this.n, required this.items, required this.variant, required this.showIcons, required this.hideForGuests});
  final NodeContext n;
  final List<_Item> items;
  final String variant;
  final bool showIcons;
  final bool hideForGuests;

  /// null = unknown ("–")
  int? _value(String kind, {required bool member, required AccountSummary? summary, required int cart}) {
    if (kind == 'cart') return cart;
    if (!member) return 0;
    if (summary == null) return null;
    return switch (kind) {
      'orders' => summary.ordersTotal,
      'wishlist' => summary.wishlist,
      'addresses' => summary.addresses,
      _ => summary.notificationsUnread,
    };
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final member = ref.watch(authProvider.select((a) => a.isLoggedIn));
    if (!member && hideForGuests) return const SizedBox.shrink();
    // the wishlist counter is not offered when the release switched the wishlist off
    final features = ref.watch(appFeaturesProvider);
    final items = [for (final i in this.items) if (!(i.kind == 'wishlist' && !features.wishlist) && !actionBlocked(i.action, features, null)) i];
    if (items.isEmpty) return const SizedBox.shrink();
    final t = context.tokens;
    final summary = member ? ref.watch(accountSummaryProvider.select((s) => s.data)) : null;
    final cart = ref.watch(cartCountProvider);
    final md = radiusToken(t, 'md', 12);

    return LayoutBuilder(
      builder: (context, box) {
        final cells = <Widget>[];
        final padH = variant == 'cards' ? 24.0 : 16.0;
        final gaps = variant == 'cards' ? 8.0 * (items.length - 1) : (variant == 'divided' ? 1.0 * (items.length - 1) : 0.0);
        final labelWidth = box.maxWidth.isFinite ? math.max(0.0, (box.maxWidth - gaps) / items.length - padH) : double.infinity;
        for (final item in items) {
          final value = _value(item.kind, member: member, summary: summary, cart: cart);
          final label = item.label.isEmpty ? at(context, 'stat.${item.kind}') : item.label;
          final text = value == null ? '–' : countText(value);
          final iconName = item.icon.isEmpty ? _standardIcon[item.kind]! : item.icon;
          final action = item.action ?? {'type': 'navigate', 'screen': systemScreenSlug(ref, item.kind)};
          cells.add(
            _Cell(
              key: ValueKey('account.stat.${item.kind}'),
              label: label,
              labelWidth: labelWidth,
              value: text,
              icon: showIcons ? context.designerIcon(iconName) : null,
              filled: variant == 'cards',
              radius: md,
              padding: variant == 'cards'
                  ? const EdgeInsetsDirectional.all(12)
                  : (variant == 'plain' ? const EdgeInsetsDirectional.symmetric(horizontal: 8, vertical: 6) : const EdgeInsetsDirectional.symmetric(horizontal: 8, vertical: 14)),
              onTap: () => n.run(action),
            ),
          );
        }

        final Widget row;
        if (variant == 'divided') {
          row = DecoratedBox(
            decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(md)),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < cells.length; i++) ...[if (i > 0) VerticalDivider(width: 1, thickness: 1, indent: 14, endIndent: 14, color: t.border), Expanded(child: cells[i])],
                ],
              ),
            ),
          );
        } else {
          row = IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: variant == 'cards' ? 8 : 0,
              children: [for (final c in cells) Expanded(child: c)],
            ),
          );
        }

        return member ? SummaryRefresh(child: row) : row;
      },
    );
  }
}

class _Cell extends StatelessWidget {
  const _Cell({
    super.key,
    required this.label,
    required this.labelWidth,
    required this.value,
    required this.icon,
    required this.filled,
    required this.radius,
    required this.padding,
    required this.onTap,
  });
  final String label;
  final double labelWidth;
  final String value;
  final IconData? icon;
  final bool filled;
  final double radius;
  final EdgeInsetsDirectional padding;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final content = Padding(
      padding: padding,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (icon != null) ...[Icon(icon, size: 22, color: t.primary), const SizedBox(height: 6)],
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              maxLines: 1,
              textDirection: TextDirection.ltr,
              style: t.text('headline').copyWith(fontWeight: FontWeight.w700, color: t.textColor),
            ),
          ),
          const SizedBox(height: 2),
          FitLabel(
            label,
            width: labelWidth,
            style: t.text('caption').copyWith(color: t.textMuted),
          ),
        ],
      ),
    );
    return Semantics(
      button: true,
      label: '$label, $value',
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: filled ? t.surfaceAlt : Colors.transparent,
        borderRadius: BorderRadius.circular(radius),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Center(child: content),
          ),
        ),
      ),
    );
  }
}
