// account.orderTracker — "My orders" with one circle per status (docs/ACCOUNT_LAYOUTS.md §3). The count badge of a step is
// `orders.byStatus[status]` of `GET /me/summary` (absent while loading / unavailable); a tap opens the `orders` screen filtered to
// that status (`navigate orders {status}`), "View all" opens it unfiltered.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/json.dart';
import '../../core/models/summary.dart';
import '../../core/providers.dart';
import '../../engine/app_icons.dart';
import '../../engine/blocks/kit.dart' show FitLabel;
import '../../engine/contracts.dart';
import '../../engine/icons.dart';
import '../../engine/render/style_box.dart' show borderRadiusOf;
import 'account_layout_kit.dart';
import 'account_strings.dart';
import 'account_summary.dart';

Widget buildOrderTracker(BuildContext context, NodeContext n) {
  final steps = _parseSteps(n);
  if (steps.isEmpty) return const SizedBox.shrink();
  final asCard = n.option('variant', fallback: 'card') != 'plain';
  // the card surface is drawn unless the node paints a background of its own; it keeps the node's padding inside (16 px when the node has
  // none); plain pads 16 px above and below
  final card = asCard && !hasOwnBackground(n);
  return styledWithPanel(
    n,
    context,
    panel: card,
    fallback: asCard ? const EdgeInsetsDirectional.all(16) : const EdgeInsetsDirectional.symmetric(vertical: 16),
    builder: (padding) => _OrderTracker(
      n: n,
      steps: steps,
      title: labelOf(n, context, 'title', 'tracker.title', emptyHides: true),
      showViewAll: n.flag('showViewAll', fallback: true),
      viewAllLabel: labelOf(n, context, 'viewAllLabel', 'tracker.viewAll'),
      card: card,
      padding: padding,
      hideForGuests: n.flag('hideForGuests', fallback: true),
    ),
  );
}

const _defaultIcon = {
  'pending': 'payments',
  'processing': 'inventory_2',
  'on-hold': 'pause',
  'completed': 'verified',
  'cancelled': 'cancel',
  'refunded': 'assignment_return',
  'failed': 'error_outline',
};

class _Step {
  const _Step({required this.status, required this.label, required this.icon});
  final String status;
  final String label;
  final String icon;
}

/// The first six rows; an unknown `status` is `processing` (the registry default).
List<_Step> _parseSteps(NodeContext n) => [
      for (final r in n.list('steps').take(6))
        () {
          var status = str(r['status']).trim().toLowerCase();
          if (status.startsWith('wc-')) status = status.substring(3);
          if (!kSummaryStatuses.contains(status)) status = 'processing';
          return _Step(status: status, label: itemLabel(n, r['label'], ''), icon: str(r['icon']).trim());
        }(),
    ];

class _OrderTracker extends ConsumerWidget {
  const _OrderTracker({required this.n, required this.steps, required this.title, required this.showViewAll, required this.viewAllLabel, required this.card, required this.padding, required this.hideForGuests});
  final NodeContext n;
  final List<_Step> steps;
  final String title;
  final bool showViewAll;
  final String viewAllLabel;
  final bool card;
  final EdgeInsetsDirectional padding;
  final bool hideForGuests;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final member = ref.watch(authProvider.select((a) => a.isLoggedIn));
    if (!member && hideForGuests) return const SizedBox.shrink();
    final t = context.tokens;
    final summary = member ? ref.watch(accountSummaryProvider.select((s) => s.data)) : null;
    final ordersSlug = systemScreenSlug(ref, 'orders');
    void openOrders([String? status]) => n.run({'type': 'navigate', 'screen': ordersSlug, if (status != null) 'params': {'status': status}});

    final header = (title.isEmpty && !showViewAll)
        ? null
        : Padding(
            padding: const EdgeInsetsDirectional.only(bottom: 8),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(header: true, child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.text('title').copyWith(color: t.textColor))),
                ),
                if (showViewAll)
                  Semantics(
                    button: true,
                    label: viewAllLabel,
                    onTap: () => openOrders(),
                    excludeSemantics: true,
                    child: InkWell(
                      key: const ValueKey('account.tracker.viewAll'),
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => openOrders(),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 44, maxWidth: 160),
                        child: Padding(
                          padding: const EdgeInsetsDirectional.only(start: 8),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(child: Text(viewAllLabel, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.text('label').copyWith(color: t.primary))),
                              AppIcon(AppIcons.chevronRight, size: 18, color: t.primary),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );

    final row = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final s in steps)
          Expanded(
            child: _StepCell(
              ring: card ? t.surface : t.background,
              key: ValueKey('account.tracker.${s.status}'),
              label: s.label.isEmpty ? at(context, 'tracker.status.${s.status}') : s.label,
              icon: context.designerIcon(s.icon.isEmpty ? _defaultIcon[s.status] : s.icon),
              count: summary?.ordersIn(s.status) ?? 0,
              onTap: () => openOrders(s.status),
            ),
          ),
      ],
    );

    Widget body = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [?header, row],
    );
    body = Padding(padding: padding, child: body);
    if (card) {
      final style = nodeStyle(n);
      final radius = borderRadiusOf(style['radius'], t) ?? BorderRadiusDirectional.circular(radiusToken(t, 'lg', 20));
      body = DecoratedBox(
        decoration: BoxDecoration(color: t.surface, borderRadius: radius, boxShadow: style['shadow'] == null ? t.shadow('sm') : null),
        child: body,
      );
    }
    return member ? SummaryRefresh(child: body) : body;
  }
}

class _StepCell extends StatelessWidget {
  final Color ring;
  const _StepCell({super.key, required this.ring, required this.label, required this.icon, required this.count, required this.onTap});
  final String label;
  final IconData? icon;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Semantics(
      button: true,
      label: count > 0 ? at(context, 'tracker.a11y', args: {'label': label, 'count': count}) : label,
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 2, vertical: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: t.surfaceAlt, shape: BoxShape.circle),
                    child: Icon(icon, size: 22, color: t.textColor),
                  ),
                  if (count > 0) PositionedDirectional(top: -4, end: -6, child: _CountPill(count: count, ring: ring)),
                ],
              ),
              const SizedBox(height: 8),
              FitLabel(label, style: t.text('caption').copyWith(color: t.textColor)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Accent pill with the count (1..99, `99+`).
class _CountPill extends StatelessWidget {
  const _CountPill({required this.count, required this.ring});
  final int count;
  final Color ring;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Container(
      constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
      padding: const EdgeInsetsDirectional.symmetric(horizontal: 5),
      alignment: Alignment.center,
      decoration: BoxDecoration(color: t.sale, borderRadius: BorderRadius.circular(999), border: Border.all(color: ring, width: 2)),
      child: Text(countText(count), maxLines: 1, textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.15), textDirection: TextDirection.ltr, style: t.text('caption').copyWith(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 11, height: 1.2)),
    );
  }
}
