// info.rows — icon + text rows (delivery, returns, payment, warranty…) as a list, a grid of cards or wrapping chips
// (docs/PRODUCT_LAYOUTS.md §5). A row with an `action` is tappable (the action runs through the action runner).
//
// Bad input never throws: 1..8 rows are used (extra ones dropped, non-maps and rows with neither a title nor an icon skipped), `columns`
// is clamped to 2..4, unknown enum values are the defaults. Icons go through the release's icon set (`NodeContext.iconOf`).
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/json.dart';
import '../app_icons.dart';
import '../contracts.dart';
import 'kit.dart';

const _layouts = {'list', 'grid', 'chips'};
const _iconStyles = {'plain', 'circle', 'rounded'};

class _InfoRow {
  const _InfoRow({required this.icon, required this.title, required this.subtitle, required this.action});
  final IconData? icon;
  final String title;
  final String subtitle;
  final JsonMap? action;

  String get label => subtitle.isEmpty ? title : '$title, $subtitle';
}

Widget buildInfoRows(BuildContext context, NodeContext n0) {
  final n = impl(n0);
  final t = context.tokens;
  final layoutProp = n.option('layout', fallback: 'list');
  final layout = _layouts.contains(layoutProp) ? layoutProp : 'list';
  final styleProp = n.option('iconStyle', fallback: 'plain');
  final iconStyle = _iconStyles.contains(styleProp) ? styleProp : 'plain';
  final accent = n.color('iconColor') ?? t.primary;
  final dividers = n.flag('dividers', fallback: true);
  final columnsProp = n.number('columns', fallback: 2).toDouble();
  final columns = (columnsProp.isFinite ? columnsProp.round() : 2).clamp(2, 4);

  final rows = <_InfoRow>[];
  for (final r in n.list('items').take(8)) {
    final title = n.tr(r['title']).trim();
    final icon = n.iconOf(r['icon']);
    if (title.isEmpty && icon == null) continue;
    final action = r['action'];
    rows.add(_InfoRow(icon: icon, title: title, subtitle: layout == 'chips' ? '' : n.tr(r['subtitle']).trim(), action: action is Map && action['type'] is String ? asMap(action) : null));
  }
  if (rows.isEmpty) return const SizedBox.shrink();
  void tap(_InfoRow r) => n.run(r.action);

  final Widget body = switch (layout) {
    'grid' => _grid(context, rows, columns: columns, iconStyle: iconStyle, accent: accent, tap: tap),
    'chips' => _chips(context, rows, iconStyle: iconStyle, accent: accent, tap: tap),
    _ => _list(context, rows, iconStyle: iconStyle, accent: accent, dividers: dividers, tap: tap),
  };
  return n.styled(Material(type: MaterialType.transparency, child: body));
}

/// The icon of a row: bare, or on a container tinted with the icon colour at 14 % (round / rounded square).
Widget? _icon(_InfoRow r, String style, Color accent, {required double plain, required double box, required double glyph}) {
  final icon = r.icon;
  if (icon == null) return null;
  if (style == 'plain') return SizedBox(width: plain, height: plain, child: Icon(icon, size: plain - 2, color: accent));
  return Container(
    width: box,
    height: box,
    alignment: Alignment.center,
    decoration: BoxDecoration(color: accent.withValues(alpha: 0.14), shape: style == 'circle' ? BoxShape.circle : BoxShape.rectangle, borderRadius: style == 'circle' ? null : BorderRadius.circular(10)),
    child: Icon(icon, size: glyph, color: accent),
  );
}

Widget _tappable(_InfoRow r, VoidCallback onTap, {required Widget child, BorderRadius? radius}) {
  if (r.action == null) return MergeSemantics(child: Semantics(label: r.label, excludeSemantics: true, child: child));
  return Semantics(button: true, label: r.label, onTap: onTap, excludeSemantics: true, child: InkWell(onTap: onTap, borderRadius: radius, child: child));
}

Widget _list(BuildContext context, List<_InfoRow> rows, {required String iconStyle, required Color accent, required bool dividers, required void Function(_InfoRow) tap}) {
  final t = context.tokens;
  return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    for (final (i, r) in rows.indexed)
      _tappable(
        r,
        () => tap(r),
        child: Container(
          constraints: BoxConstraints(minHeight: r.action == null ? 40 : 48),
          padding: const EdgeInsetsDirectional.symmetric(vertical: 12),
          decoration: BoxDecoration(border: i > 0 && dividers ? Border(top: BorderSide(color: t.border)) : null),
          child: Row(crossAxisAlignment: CrossAxisAlignment.center, spacing: 12, children: [
            ?_icon(r, iconStyle, accent, plain: 28, box: 40, glyph: 20),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                if (r.title.isNotEmpty) Text(r.title, style: t.text('body').copyWith(color: t.textColor, fontWeight: FontWeight.w600)),
                if (r.subtitle.isNotEmpty) Text(r.subtitle, style: t.text('bodySmall').copyWith(color: t.textMuted)),
              ]),
            ),
            if (r.action != null) AppIcon(AppIcons.chevronRight, size: 20, color: t.textMuted),
          ]),
        ),
      ),
  ]);
}

Widget _grid(BuildContext context, List<_InfoRow> rows, {required int columns, required String iconStyle, required Color accent, required void Function(_InfoRow) tap}) {
  final t = context.tokens;
  final radius = appTokens(context)?.tryRadius('md') ?? 12;
  Widget card(_InfoRow r) => _tappable(
        r,
        () => tap(r),
        radius: BorderRadius.circular(radius),
        child: Ink(
          decoration: BoxDecoration(color: t.surfaceAlt, borderRadius: BorderRadius.circular(radius)),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, spacing: 8, children: [
              ?_icon(r, iconStyle, accent, plain: 26, box: 40, glyph: 20),
              if (r.title.isNotEmpty) Text(r.title, style: t.text('label').copyWith(color: t.textColor, fontWeight: FontWeight.w600)),
              if (r.subtitle.isNotEmpty) Text(r.subtitle, style: t.text('caption').copyWith(color: t.textMuted)),
            ]),
          ),
        ),
      );
  final lines = <Widget>[];
  for (var i = 0; i < rows.length; i += columns) {
    final chunk = rows.sublist(i, math.min(i + columns, rows.length));
    lines.add(IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 8, children: [
        for (final r in chunk) Expanded(child: card(r)),
        for (var k = chunk.length; k < columns; k++) const Expanded(child: SizedBox.shrink()),
      ]),
    ));
  }
  return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 8, children: lines);
}

Widget _chips(BuildContext context, List<_InfoRow> rows, {required String iconStyle, required Color accent, required void Function(_InfoRow) tap}) {
  final t = context.tokens;
  return Wrap(spacing: 8, runSpacing: 8, children: [
    for (final r in rows)
      _tappable(
        r,
        () => tap(r),
        radius: BorderRadius.circular(999),
        child: Ink(
          decoration: BoxDecoration(color: t.surfaceAlt, borderRadius: BorderRadius.circular(999)),
          child: Padding(
            padding: const EdgeInsetsDirectional.symmetric(horizontal: 12, vertical: 8),
            child: Row(mainAxisSize: MainAxisSize.min, spacing: 6, children: [
              if (r.icon != null) Icon(r.icon, size: 18, color: accent),
              if (r.title.isNotEmpty) Flexible(child: Text(r.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.text('label').copyWith(color: t.textColor, fontWeight: FontWeight.w500))),
            ]),
          ),
        ),
      ),
  ]);
}
