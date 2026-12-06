// menu.list — rows of icon + label (+ subtitle, value, badge, chevron) in a card / plain / grouped list, or the `tiles` grid of icon
// shortcuts (docs/ACCOUNT_LAYOUTS.md §4). The designer's renderer (designer/src/canvas/renderer/account.tsx) is the reference.
//
// A menu saved before `iconStyle` existed (the prop is absent from the node) keeps the tinted rounded square it always had; once the
// prop is present it decides: plain = the bare icon, circle / rounded = the icon on a tinted container (the row's `tint` at 14 %, else
// the accent at 12 %). Bad input never throws: columns are clamped to 2..4, unknown enum values are the default, malformed rows are
// skipped.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/features.dart';
import '../../core/json.dart';
import '../../core/providers.dart';
import '../app_icons.dart';
import '../contracts.dart';
import '../expr/conditions.dart';
import '../release/release.dart';
import '../release/release_store.dart';
import '../render/node_view.dart';
import '../runtime/feature_gate.dart';
import 'kit.dart';

const _variants = {'card', 'plain', 'grouped', 'tiles'};

class _MenuRow {
  const _MenuRow({
    required this.icon,
    required this.label,
    required this.subtitle,
    required this.value,
    required this.action,
    required this.badgeCount,
    required this.badgeText,
    required this.tint,
    required this.destructive,
    required this.requiresAuth,
    required this.locked,
  });
  final IconData? icon;
  final String label;
  final String subtitle;
  final String value;
  final JsonMap? action;
  final int badgeCount;
  final String badgeText;
  final Color? tint;
  final bool destructive;
  final bool requiresAuth;
  final bool locked;

  /// the pill text: a fixed `badgeText` wins over the counter
  String get pill => badgeText.isNotEmpty ? badgeText : (badgeCount > 0 ? '$badgeCount' : '');
}

Widget buildMenuList(BuildContext context, NodeContext n0) {
  final n = impl(n0);
  return Consumer(
    builder: (context, ref, _) {
      final t = context.tokens;
      int watchOr(int Function() f) {
        try {
          return f();
        } catch (_) {
          return 0;
        }
      }

      final loggedIn = watchOr(() => ref.watch(authProvider).isLoggedIn ? 1 : 0) == 1;
      int badge(String b) => switch (b) {
        'cart' => watchOr(() => ref.watch(cartCountProvider)),
        'wishlist' => watchOr(() => ref.watch(appFeaturesProvider).wishlist ? ref.watch(wishlistProvider).ids.length : 0),
        'orders' => watchOr(() => ref.watch(authProvider).user?.ordersCount ?? 0),
        'notifications' => watchOr(() => ref.watch(unreadNotificationsProvider)),
        _ => 0,
      };
      final variantProp = n.option('variant', fallback: 'card');
      final variant = _variants.contains(variantProp) ? variantProp : 'card';
      final tiles = variant == 'tiles';
      final legacyIcons = !tiles && !n.node.props.containsKey('iconStyle');
      final iconStyle = switch (n.option('iconStyle', fallback: 'plain')) {
        'circle' => 'circle',
        'rounded' => 'rounded',
        _ => 'plain',
      };
      final dividers = n.flag('dividers', fallback: true);

      // a row that leads to a feature the release switched off (the wishlist) is not drawn
      final features = ref.watch(appFeaturesProvider);
      Release? rel;
      try {
        rel = ref.watch(currentReleaseProvider);
      } catch (_) {
        // no release (a plain widget test): screens are judged by their slug
      }
      bool blocked(JsonMap r) => badgeBlocked(r['badge'], features) || actionBlocked(r['action'] is Map ? asMap(r['action']) : null, features, rel);
      final rows = <_MenuRow>[
        for (final r in n.list('items'))
          if ((r['visible'] == null || evaluateCondition(r['visible'], n.vars)) && !blocked(r))
            _MenuRow(
              icon: n.iconOf(r['icon']),
              label: n.tr(r['label']),
              subtitle: n.tr(r['subtitle']),
              value: n.tr(r['value']).trim(),
              action: r['action'] is Map ? asMap(r['action']) : null,
              badgeCount: badge(str(r['badge'])),
              badgeText: n.tr(r['badgeText']).trim(),
              tint: n.colorOf(r['tint']),
              destructive: boolOf(r['destructive']),
              requiresAuth: boolOf(r['requiresAuth']),
              locked: boolOf(r['requiresAuth']) && !loggedIn,
            ),
      ];
      void tap(_MenuRow r) => n.run(r.requiresAuth ? {'type': 'requireAuth', 'then': ?r.action} : r.action);

      if (tiles) {
        final columns = _columns(n);
        final md = appTokens(context)?.tryRadius('md') ?? 12;
        return n.styled(
          LayoutBuilder(
            builder: (context, box) {
              // the label width of a tile (padding 12 on both sides), known up front: the rows are an IntrinsicHeight, which cannot host a LayoutBuilder
              final labelWidth = box.maxWidth.isFinite ? math.max(0.0, (box.maxWidth - 8.0 * (columns - 1)) / columns - 24) : double.infinity;
              final gridRows = <Widget>[];
              for (var i = 0; i < rows.length; i += columns) {
                final chunk = rows.sublist(i, math.min(i + columns, rows.length));
                gridRows.add(
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 8,
                      children: [
                        for (final r in chunk)
                          Expanded(
                            child: _Tile(row: r, iconStyle: iconStyle, radius: md, labelWidth: labelWidth, onTap: () => tap(r)),
                          ),
                        for (var k = chunk.length; k < columns; k++) const Expanded(child: SizedBox.shrink()),
                      ],
                    ),
                  ),
                );
              }
              return Material(
                type: MaterialType.transparency,
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 8, children: gridRows),
              );
            },
          ),
        );
      }

      final r12 = appTokens(context)?.tryRadius('md') ?? 12;
      final children = <Widget>[];
      for (final (i, r) in rows.indexed) {
        final accent = r.destructive ? t.error : (r.tint ?? t.primary);
        final row = InkWell(
          onTap: () => tap(r),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            decoration: BoxDecoration(
              color: variant == 'grouped' ? t.surface : null,
              borderRadius: variant == 'grouped' ? BorderRadius.circular(12) : null,
              border: i > 0 && variant != 'grouped' && dividers ? Border(top: BorderSide(color: t.border)) : null,
            ),
            child: LayoutBuilder(
              builder: (context, c) {
                final pill = r.pill;
                return Row(
                  spacing: 12,
                  children: [
                    if (r.icon != null) _rowIcon(r, accent, legacy: legacyIcons, style: iconStyle, primaryTint: r.tint != null || r.destructive),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            r.label,
                            style: t.text('body').copyWith(fontWeight: FontWeight.w500, color: r.destructive ? t.error : t.textColor),
                          ),
                          if (r.subtitle.isNotEmpty) Text(r.subtitle, style: t.text('caption').copyWith(color: t.textMuted)),
                        ],
                      ),
                    ),
                    if (r.locked) AppIcon(AppIcons.lockOutline, size: 16, color: t.textMuted),
                    if (r.value.isNotEmpty)
                      ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: c.maxWidth.isFinite ? c.maxWidth * 0.45 : 160),
                        child: Text(
                          r.value,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.end,
                          style: t.text('bodySmall').copyWith(color: t.textMuted),
                        ),
                      ),
                    if (pill.isNotEmpty)
                      Container(
                        constraints: const BoxConstraints(minWidth: 20),
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(color: t.primary, borderRadius: BorderRadius.circular(999)),
                        child: Text(
                          pill,
                          textAlign: TextAlign.center,
                          style: t.text('caption').copyWith(color: t.onPrimary, fontWeight: FontWeight.w700),
                        ),
                      ),
                    if (!r.destructive) AppIcon(AppIcons.chevronRight, size: 20, color: t.textMuted),
                  ],
                );
              },
            ),
          ),
        );
        children.add(
          Semantics(
            button: true,
            label: r.label,
            child: variant == 'grouped' ? Padding(padding: const EdgeInsets.only(bottom: 8), child: row) : row,
          ),
        );
      }
      Widget list = Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
      if (variant == 'card') {
        list = ClipRRect(
          borderRadius: BorderRadius.circular(r12),
          child: ColoredBox(
            color: t.surface,
            child: Material(type: MaterialType.transparency, child: list),
          ),
        );
      } else {
        list = Material(type: MaterialType.transparency, child: list);
      }
      return n.styled(list);
    },
  );
}

/// `columns` 2..4, default 3 (a missing, non-numeric or non-finite value is the default).
int _columns(NodeContextImpl n) {
  final v = n.number('columns', fallback: 3);
  if (!v.isFinite) return 3;
  return v.round().clamp(2, 4);
}

/// The icon of a list row: the legacy tinted square, the bare icon (plain) or the icon on a tinted circle / rounded square.
Widget _rowIcon(_MenuRow r, Color accent, {required bool legacy, required String style, required bool primaryTint}) {
  // alpha of the container: the row's tint 14 %, the accent (and the error colour) 12 %; the legacy square keeps its 10 %
  final alpha = legacy && !primaryTint ? 0.10 : (r.tint != null ? 0.14 : 0.12);
  final tint = accent.withValues(alpha: alpha);
  if (legacy) {
    return Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(color: tint, borderRadius: BorderRadius.circular(10)),
      child: Icon(r.icon, size: 20, color: accent),
    );
  }
  if (style == 'plain') return SizedBox(width: 28, child: Icon(r.icon, size: 22, color: accent));
  return Container(
    width: 36,
    height: 36,
    decoration: BoxDecoration(color: tint, shape: style == 'circle' ? BoxShape.circle : BoxShape.rectangle, borderRadius: style == 'circle' ? null : BorderRadius.circular(10)),
    child: Icon(r.icon, size: 20, color: accent),
  );
}

class _Tile extends StatelessWidget {
  const _Tile({required this.row, required this.iconStyle, required this.radius, required this.labelWidth, required this.onTap});
  final _MenuRow row;
  final String iconStyle;
  final double radius;
  final double labelWidth;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final accent = row.destructive ? t.error : (row.tint ?? t.primary);
    final pill = row.pill;
    Widget? icon;
    if (row.icon != null) {
      if (iconStyle == 'plain') {
        icon = SizedBox(height: 28, child: Icon(row.icon, size: 28, color: accent));
      } else {
        icon = Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: accent.withValues(alpha: row.tint != null ? 0.14 : 0.12),
            shape: iconStyle == 'circle' ? BoxShape.circle : BoxShape.rectangle,
            borderRadius: iconStyle == 'circle' ? null : BorderRadius.circular(12),
          ),
          child: Icon(row.icon, size: 24, color: accent),
        );
      }
    }
    return Semantics(
      button: true,
      label: pill.isEmpty ? row.label : '${row.label}, $pill',
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: t.surfaceAlt,
        borderRadius: BorderRadius.circular(radius),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Stack(
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  spacing: 8,
                  children: [
                    ?icon,
                    SizedBox(
                      width: double.infinity,
                      child: FitLabel(
                        row.label,
                        width: labelWidth,
                        style: t.text('label').copyWith(fontWeight: FontWeight.w500, color: row.destructive ? t.error : t.textColor),
                      ),
                    ),
                  ],
                ),
              ),
              if (row.locked) PositionedDirectional(top: 6, start: 6, child: AppIcon(AppIcons.lockOutline, size: 14, color: t.textMuted)),
              if (pill.isNotEmpty)
                PositionedDirectional(
                  top: 6,
                  end: 6,
                  child: Container(
                    constraints: const BoxConstraints(minWidth: 18),
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(color: t.primary, borderRadius: BorderRadius.circular(999)),
                    child: Text(
                      pill,
                      maxLines: 1,
                      textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.15),
                      textAlign: TextAlign.center,
                      style: t.text('caption').copyWith(color: t.onPrimary, fontWeight: FontWeight.w700, fontSize: 10, height: 1.3),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
