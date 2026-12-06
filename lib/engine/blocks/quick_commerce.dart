// Quick-commerce blocks (docs/QUICKCOMMERCE.md): `particles` (falling decor) and `location.bar` (delivery promise +
// address line + round icon buttons). The other quick-commerce pieces live next to the blocks they extend (search.bar,
// promo.grid, announcement in marketing.dart, tabs in layout.dart, the floating bottom bar in app/navigation.dart).
import 'package:flutter/material.dart';

import '../../core/json.dart';
import '../app_icons.dart';
import '../contracts.dart';
import '../icons.dart';
import '../render/layout_parent.dart';
import '../render/particles.dart';
import '../render/style_box.dart';
import 'kit.dart';

double _finite(num v, double fallback) => v.isFinite ? v.toDouble() : fallback;

/// Whether a `particles` node without an explicit size should fill its Stack (an `inset` of 0 on all four sides is injected).
bool particlesFillStack(JsonMap style) => !hasInset(style) && style['width'] == null && style['height'] == null && style['aspectRatio'] == null;

Widget _particles(BuildContext context, NodeContext n0) {
  final n = impl(n0);
  var style = n.style;
  if (n.parent.axis == LayoutAxis.stack && particlesFillStack(style)) {
    style = {
      ...style,
      'inset': {'top': 0, 'start': 0, 'end': 0, 'bottom': 0},
    };
  }
  final set = ParticleSet(
    seed: n.node.id,
    effect: particleEffectOf(n.option('effect', fallback: 'snow')),
    density: _finite(n.number('density', fallback: 30), 30).round(),
    size: _finite(n.number('size', fallback: 6), 6),
    speed: _finite(n.number('speed', fallback: 1), 1),
    color: n.color('color') ?? Colors.white,
  );
  return n.styledWith(style, ParticleField(set: set));
}

/// 44 px round icon button of the location bar (circle with a fill, or plain), optional pill under the icon.
class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.icon, required this.label, required this.badge, required this.circle, required this.background, required this.color, required this.onTap});
  final IconData icon;
  final String label;
  final String badge;
  final bool circle;
  final Color background;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Semantics(
      button: true,
      label: [label, badge].where((s) => s.isNotEmpty).join(', '),
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(color: circle ? background : null, shape: BoxShape.circle),
                child: SizedBox.square(dimension: 44, child: Icon(icon, size: 22, color: color)),
              ),
              if (badge.isNotEmpty)
                PositionedDirectional(
                  bottom: -6,
                  start: 0,
                  end: 0,
                  child: Center(
                    child: DecoratedBox(
                      decoration: BoxDecoration(color: t.sale, borderRadius: BorderRadius.circular(999)),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                        child: Text(badge, maxLines: 1, softWrap: false, overflow: TextOverflow.clip, style: t.text('caption').copyWith(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700, height: 1.2)),
                      ),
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

Widget _locationBar(BuildContext context, NodeContext n0) {
  final n = impl(n0);
  final t = context.tokens;
  final fg = n.color('color') ?? t.textColor;
  final eyebrow = n.text('eyebrow');
  final title = n.text('title');
  final address = n.text('address');
  final caret = n.flag('showCaret', fallback: true);
  final onAddress = n.action('onAddress');
  final circle = n.option('trailingStyle', fallback: 'circle') != 'plain';
  final bg = n.color('trailingBackground') ?? Colors.white;
  final iconColor = n.color('trailingColor') ?? t.textColor;
  final buttons = n.list('trailing').take(3).toList();

  Widget? addressRow;
  if (address.isNotEmpty) {
    final row = ConstrainedBox(
      constraints: BoxConstraints(minHeight: onAddress == null ? 0 : 36),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 2,
        children: [
          Flexible(child: Text(address, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.text('body').copyWith(color: fg, fontWeight: FontWeight.w600))),
          if (caret) AppIcon(AppIcons.expandMore, size: 20, color: fg),
        ],
      ),
    );
    addressRow = onAddress == null
        ? row
        : Semantics(button: true, label: address, excludeSemantics: true, child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => n.run(onAddress), child: row));
  }

  final texts = Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      if (eyebrow.isNotEmpty) Text(eyebrow, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.text('caption').copyWith(color: withAlpha(fg, 0.85))),
      if (title.isNotEmpty)
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: Text(title, maxLines: 1, softWrap: false, style: t.text('displayMedium').copyWith(color: fg)),
        ),
      ?addressRow,
    ],
  );

  return n.styled(
    Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      spacing: 8,
      children: [
        Expanded(child: texts),
        for (final b in buttons)
          _RoundButton(
            icon: context.designerIcon(b['icon'] ?? 'person') ?? context.designerIcon('person')!,
            label: n.tr(b['label']),
            badge: n.tr(b['badge']),
            circle: circle,
            background: bg,
            color: iconColor,
            onTap: b['action'] is Map ? () => n.run(asMap(b['action'])) : null,
          ),
      ],
    ),
  );
}

void registerQuickCommerceBlocks(NodeRegistry r) {
  r
    ..register('particles', _particles)
    ..register('location.bar', _locationBar);
}
