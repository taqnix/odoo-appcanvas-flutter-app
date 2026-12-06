// Small token-driven building blocks shared by the commerce blocks (cards, rows, skeletons, states, buttons, images).
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/models/common.dart';
import '../../../core/strings.dart' show ltrIsolate;
import '../../../engine/contracts.dart';
import '../strings.dart';
import 'status.dart';
import '../../../engine/app_icons.dart';

/// Minimum interactive size (accessibility).
const double kTap = 44;

TextStyle textOf(BuildContext context, String variant, {Color? color, FontWeight? weight}) {
  final t = context.tokens;
  return t.text(variant).copyWith(color: color ?? t.textColor, fontWeight: weight);
}

/// Localised medium date (falls back to en_US, then ISO, when the locale has no date symbols loaded).
String formatDate(BuildContext context, DateTime? date) {
  if (date == null) return '';
  final lang = Localizations.maybeLocaleOf(context)?.toLanguageTag() ?? 'en_US';
  for (final locale in [lang, 'en_US']) {
    try {
      return DateFormat.yMMMd(locale).format(date);
    } catch (_) {
      // date symbols of this locale are not loaded
    }
  }
  String two(int v) => v.toString().padLeft(2, '0');
  return '${date.year}-${two(date.month)}-${two(date.day)}';
}

/// Message for any failure (ApiException carries the server text).
String errorText(BuildContext context, Object error) {
  if (error is ApiException) {
    if (error.isNetwork) return ct(context, 'error.network');
    if (error.message.isNotEmpty) return error.message;
  }
  return ct(context, 'error.generic');
}

class SectionCard extends StatelessWidget {
  const SectionCard({super.key, required this.child, this.padding = const EdgeInsetsDirectional.all(14)});
  final Widget child;
  final EdgeInsetsGeometry padding;
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return DecoratedBox(
      decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(t.cardRadius)),
      child: Padding(padding: padding, child: child),
    );
  }
}

class SkeletonBox extends StatelessWidget {
  const SkeletonBox({super.key, this.width, this.height = 14, this.radius = 6});
  final double? width;
  final double height;
  final double radius;
  @override
  Widget build(BuildContext context) => Container(
        width: width,
        height: height,
        decoration: BoxDecoration(color: context.tokens.surfaceAlt, borderRadius: BorderRadius.circular(radius)),
      );
}

/// Placeholder rows shown while a block loads for the first time.
class SkeletonList extends StatelessWidget {
  const SkeletonList({super.key, this.rows = 3, this.thumb = 72});
  final int rows;
  final double thumb;
  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: MaterialLocalizations.of(context).refreshIndicatorSemanticLabel,
      child: ExcludeSemantics(
        child: Column(
          children: [
            for (var i = 0; i < rows; i++)
              Padding(
                padding: const EdgeInsetsDirectional.only(bottom: 14),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SkeletonBox(width: thumb, height: thumb, radius: 12),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [SkeletonBox(width: double.infinity), SizedBox(height: 8), SkeletonBox(width: 120), SizedBox(height: 8), SkeletonBox(width: 80)],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class ErrorRetry extends StatelessWidget {
  const ErrorRetry({super.key, required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsetsDirectional.symmetric(vertical: 16, horizontal: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppIcon(AppIcons.errorOutline, color: t.error, size: 32),
          const SizedBox(height: 8),
          Text(message, textAlign: TextAlign.center, style: textOf(context, 'body', color: t.textMuted)),
          const SizedBox(height: 8),
          SecondaryButton(label: ct(context, 'retry'), icon: AppIcons.refresh, onPressed: onRetry),
        ],
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, this.message = '', this.cta, this.onCta});
  final NamedIcon icon;
  final String title;
  final String message;
  final String? cta;
  final VoidCallback? onCta;
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsetsDirectional.symmetric(vertical: 32, horizontal: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 88,
            height: 88,
            decoration: BoxDecoration(color: t.primary.withValues(alpha: 0.1), shape: BoxShape.circle),
            child: AppIcon(icon, size: 44, color: t.primary),
          ),
          const SizedBox(height: 14),
          Text(title, textAlign: TextAlign.center, style: textOf(context, 'title')),
          if (message.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(message, textAlign: TextAlign.center, style: textOf(context, 'bodySmall', color: t.textMuted)),
          ],
          if (cta != null && onCta != null) ...[
            const SizedBox(height: 16),
            PrimaryButton(label: cta!, onPressed: onCta, expand: false),
          ],
        ],
      ),
    );
  }
}

class KeyValueRow extends StatelessWidget {
  const KeyValueRow({super.key, required this.label, required this.value, this.strong = false, this.tone, this.toneLabel = false});
  final String label;
  final String value;
  final bool strong;
  final Color? tone;

  /// colour the label with [tone] as well (a row that is "all success")
  final bool toneLabel;
  @override
  Widget build(BuildContext context) {
    final variant = strong ? 'subtitle' : 'body';
    final weight = strong ? FontWeight.w700 : null;
    return Padding(
      padding: const EdgeInsetsDirectional.symmetric(vertical: 3),
      child: LayoutBuilder(
        // The label keeps its natural width (at most 62 % of the row), the value gets all the rest and sits at the END of it. (An Expanded
        // label next to a Flexible value used to split the row in two halves, so the values started in the middle of the row.)
        builder: (context, c) => Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: c.hasBoundedWidth ? c.maxWidth * 0.62 : double.infinity),
              child: Text(label, style: textOf(context, variant, color: toneLabel && tone != null ? tone : (strong ? null : context.tokens.textMuted), weight: weight)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: Text(value, textAlign: TextAlign.end, style: textOf(context, variant, color: tone, weight: weight ?? FontWeight.w600)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class InlineBanner extends StatelessWidget {
  const InlineBanner({super.key, required this.text, this.tone = 'error', this.action, this.onAction});
  final String text;
  /// error | warning | success | info
  final String tone;
  final String? action;
  final VoidCallback? onAction;
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final color = switch (tone) { 'error' => t.error, 'warning' => t.warning, 'success' => t.success, _ => t.primary };
    final icon = switch (tone) { 'error' => AppIcons.errorOutline, 'warning' => AppIcons.warningAmberRounded, 'success' => AppIcons.checkCircleOutline, _ => AppIcons.infoOutline };
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsetsDirectional.fromSTEB(12, 10, 8, 10),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(10)),
        child: Row(
          children: [
            AppIcon(icon, color: color, size: 20),
            const SizedBox(width: 8),
            Expanded(child: Text(text, style: textOf(context, 'bodySmall'))),
            if (action != null && onAction != null) TextButton(onPressed: onAction, style: TextButton.styleFrom(foregroundColor: color, minimumSize: const Size(kTap, kTap)), child: Text(action!)),
          ],
        ),
      ),
    );
  }
}

class PrimaryButton extends StatelessWidget {
  const PrimaryButton({super.key, required this.label, this.onPressed, this.busy = false, this.icon, this.expand = true, this.trailing});
  final String label;
  final VoidCallback? onPressed;
  final bool busy;
  final NamedIcon? icon;
  final bool expand;
  final String? trailing;
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final height = t.buttonHeight < kTap ? kTap : t.buttonHeight;
    final enabled = onPressed != null && !busy;
    final fg = t.onPrimary;
    final content = busy
        ? SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: fg))
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[AppIcon(icon!, size: 18, color: enabled ? fg : null), const SizedBox(width: 8)],
              Flexible(child: Text(trailing == null ? label : '$label · $trailing', maxLines: 1, overflow: TextOverflow.ellipsis)),
            ],
          );
    final button = FilledButton(
      onPressed: enabled ? onPressed : null,
      style: FilledButton.styleFrom(
        backgroundColor: t.primary,
        foregroundColor: fg,
        disabledBackgroundColor: busy ? t.primary : t.surfaceAlt,
        disabledForegroundColor: busy ? fg : t.textMuted,
        minimumSize: Size(kTap, height),
        textStyle: t.text('button'),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(t.buttonRadius)),
      ),
      child: content,
    );
    return Semantics(
      button: true,
      enabled: enabled,
      label: busy ? label : null,
      child: expand ? SizedBox(width: double.infinity, child: button) : button,
    );
  }
}

class SecondaryButton extends StatelessWidget {
  const SecondaryButton({super.key, required this.label, this.onPressed, this.icon, this.busy = false, this.danger = false, this.expand = false});
  final String label;
  final VoidCallback? onPressed;
  final NamedIcon? icon;
  final bool busy;
  final bool danger;
  final bool expand;
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final color = danger ? t.error : t.primary;
    final button = OutlinedButton(
      onPressed: busy ? null : onPressed,
      style: OutlinedButton.styleFrom(
        foregroundColor: color,
        side: BorderSide(color: danger ? t.error : t.border),
        minimumSize: const Size(kTap, kTap),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(t.buttonRadius)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (busy)
            SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: color))
          else if (icon != null)
            AppIcon(icon!, size: 18),
          if (busy || icon != null) const SizedBox(width: 8),
          Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis)),
        ],
      ),
    );
    return expand ? SizedBox(width: double.infinity, child: button) : button;
  }
}

class StatusPill extends StatelessWidget {
  const StatusPill({super.key, required this.status, this.label = ''});
  final String status;
  final String label;
  @override
  Widget build(BuildContext context) {
    final color = statusColor(context.tokens, statusTone(status));
    final text = label.isNotEmpty ? label : statusLabel(context, status);
    return Container(
      padding: const EdgeInsetsDirectional.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(999)),
      child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: textOf(context, 'label', color: color, weight: FontWeight.w600)),
    );
  }
}

/// Product/order thumbnail; empty images show a neutral placeholder.
class CommerceImage extends StatelessWidget {
  const CommerceImage({super.key, required this.image, required this.size, this.radius = 10});
  final Img? image;
  final double size;
  final double radius;
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final placeholder = Container(width: size, height: size, color: t.surfaceAlt, alignment: Alignment.center, child: AppIcon(AppIcons.imageOutlined, size: size * 0.4, color: t.textMuted));
    final img = image;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: img == null
          ? placeholder
          : CachedNetworkImage(
              imageUrl: img.best(size, MediaQuery.maybeDevicePixelRatioOf(context) ?? 2),
              width: size,
              height: size,
              fit: BoxFit.cover,
              placeholder: (_, _) => Container(width: size, height: size, color: t.surfaceAlt),
              errorWidget: (_, _, _) => placeholder,
            ),
    );
  }
}

/// −/qty/+ stepper with 44 dp targets. [onChanged] receives the next valid value.
class QtyStepper extends StatelessWidget {
  const QtyStepper({super.key, required this.value, this.min = 1, this.max, this.step = 1, this.enabled = true, required this.onChanged});
  final int value;
  final int min;
  final int? max;
  final int step;
  final bool enabled;
  final ValueChanged<int> onChanged;
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final s = step < 1 ? 1 : step;
    final canDec = enabled && value - s >= min;
    final canInc = enabled && (max == null || value + s <= max!);
    Widget btn(NamedIcon icon, String label, bool on, int next) => Semantics(
          button: true,
          label: label,
          enabled: on,
          excludeSemantics: true,
          child: InkWell(
            borderRadius: BorderRadius.circular(999),
            onTap: on ? () => onChanged(next) : null,
            child: SizedBox(width: kTap, height: kTap, child: AppIcon(icon, size: 18, color: on ? t.textColor : t.textMuted.withValues(alpha: 0.5))),
          ),
        );
    return Container(
      decoration: BoxDecoration(border: Border.all(color: t.border), borderRadius: BorderRadius.circular(999)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          btn(AppIcons.remove, ct(context, 'cart.decrease'), canDec, value - s),
          Semantics(
            label: ct(context, 'cart.qty', {'qty': value}),
            excludeSemantics: true,
            child: ConstrainedBox(constraints: const BoxConstraints(minWidth: 28), child: Text('$value', textAlign: TextAlign.center, style: textOf(context, 'label', weight: FontWeight.w600))),
          ),
          btn(AppIcons.add, ct(context, 'cart.increase'), canInc, value + s),
        ],
      ),
    );
  }
}

/// Heading used inside commerce sections.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.icon, this.trailing});
  final String text;
  final NamedIcon? icon;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) {
    return Semantics(
      header: true,
      child: Row(
        children: [
          if (icon != null) ...[AppIcon(icon!, size: 20, color: context.tokens.primary), const SizedBox(width: 8)],
          Expanded(child: Text(text, style: textOf(context, 'subtitle', weight: FontWeight.w600))),
          ?trailing,
        ],
      ),
    );
  }
}

/// Selectable row drawn with radio icons (mutually exclusive group).
class ChoiceTile extends StatelessWidget {
  const ChoiceTile({super.key, required this.selected, required this.title, this.subtitle, this.trailing, this.onTap, this.enabled = true});
  final bool selected;
  final String title;
  final String? subtitle;
  final String? trailing;
  final VoidCallback? onTap;
  final bool enabled;
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: selected,
      button: true,
      enabled: enabled,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: enabled ? onTap : null,
        child: Container(
          constraints: const BoxConstraints(minHeight: kTap + 4),
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: selected ? t.primary : t.border, width: 1.5)),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppIcon(selected ? AppIcons.radioButtonChecked : AppIcons.radioButtonUnchecked, size: 22, color: selected ? t.primary : t.textMuted),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: textOf(context, 'body', weight: FontWeight.w500)),
                    if (subtitle != null && subtitle!.isNotEmpty) ...[const SizedBox(height: 4), Text(subtitle!, style: textOf(context, 'bodySmall', color: t.textMuted))],
                  ],
                ),
              ),
              if (trailing != null && trailing!.isNotEmpty) ...[const SizedBox(width: 8), Text(trailing!, style: textOf(context, 'body', weight: FontWeight.w600))],
            ],
          ),
        ),
      ),
    );
  }
}

/// Checkbox + label row (whole row tappable, 44 dp high).
class CheckRow extends StatelessWidget {
  const CheckRow({super.key, required this.value, required this.label, required this.onChanged, this.error, this.enabled = true, this.trailing});
  final bool value;
  final String label;
  final ValueChanged<bool> onChanged;
  final String? error;
  final bool enabled;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MergeSemantics(
          child: InkWell(
            onTap: enabled ? () => onChanged(!value) : null,
            borderRadius: BorderRadius.circular(8),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: kTap),
              child: Row(
                children: [
                  Checkbox(value: value, activeColor: t.primary, side: BorderSide(color: error != null ? t.error : t.textMuted, width: 1.5), onChanged: enabled ? (v) => onChanged(v ?? false) : null),
                  Expanded(child: Text(label, style: textOf(context, 'body'))),
                ],
              ),
            ),
          ),
        ),
        ?trailing,
        if (error != null) Padding(padding: const EdgeInsetsDirectional.only(start: 12), child: Text(error!, style: textOf(context, 'caption', color: t.error))),
      ],
    );
  }
}


/// `n.flag(name)` when the node carries the prop, else null: lets a block keep today's look for releases that never set an option
/// (the designer writes every registry default into the nodes it creates, older releases simply do not have the prop).
bool? optFlag(NodeContext n, String name) => n.raw(name) == null ? null : n.flag(name);

/// [s] with tabular (equal-width) figures, so columns of amounts line up.
TextStyle tabular(TextStyle s) => s.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);

// ---------------------------------------------------------------------------------------------------- quantity controls

/// Quantity control in one of the looks of `cart.items.quantityStyle`: `stepper` (the classic outlined pill, 44 dp targets),
/// `pill` (a filled pill with a round − and + at its ends) or `compact` (small inline −/count/+). [onChanged] receives the next valid value.
class QtyControl extends StatelessWidget {
  const QtyControl({super.key, this.style = 'stepper', required this.value, this.min = 1, this.max, this.step = 1, this.enabled = true, required this.onChanged});
  final String style;
  final int value;
  final int min;
  final int? max;
  final int step;
  final bool enabled;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    if (style != 'pill' && style != 'compact') return QtyStepper(value: value, min: min, max: max, step: step, enabled: enabled, onChanged: onChanged);
    final t = context.tokens;
    final s = step < 1 ? 1 : step;
    final canDec = enabled && value - s >= min;
    final canInc = enabled && (max == null || value + s <= max!);
    final pill = style == 'pill';
    // pill: a 36 px tonal pill (44 px to touch); compact: 26 px round outlined buttons (36 px to touch)
    final tapH = pill ? kTap : 36.0;
    final tapW = pill ? 40.0 : 36.0;
    Widget btn(NamedIcon icon, String label, bool on, int next) {
      final glyph = AppIcon(icon, size: pill ? 18 : 14, color: on ? t.textColor : t.textMuted.withValues(alpha: 0.5));
      return Semantics(
        button: true,
        label: label,
        enabled: on,
        excludeSemantics: true,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: on ? () => onChanged(next) : null,
          child: SizedBox(
            width: tapW,
            height: tapH,
            child: Center(
              child: pill
                  ? glyph
                  : Container(width: 26, height: 26, alignment: Alignment.center, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: t.border)), child: glyph),
            ),
          ),
        ),
      );
    }

    final count = Semantics(
      label: ct(context, 'cart.qty', {'qty': value}),
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: BoxConstraints(minWidth: pill ? 28 : 26),
        child: Text('$value', textAlign: TextAlign.center, style: tabular(textOf(context, 'label', weight: FontWeight.w700))),
      ),
    );
    final row = Row(mainAxisSize: MainAxisSize.min, children: [btn(AppIcons.remove, ct(context, 'cart.decrease'), canDec, value - s), count, btn(AppIcons.add, ct(context, 'cart.increase'), canInc, value + s)]);
    if (!pill) return row;
    return Stack(
      alignment: Alignment.center,
      children: [
        Positioned.fill(
          top: 4,
          bottom: 4,
          child: DecoratedBox(decoration: BoxDecoration(color: t.surfaceAlt, borderRadius: BorderRadius.circular(999))),
        ),
        row,
      ],
    );
  }
}

// ---------------------------------------------------------------------------------------------------- receipt pieces

/// Horizontal dashed rule (1 px) across the available width.
class DashedLine extends StatelessWidget {
  const DashedLine({super.key, this.color, this.dash = 6, this.gap = 4, this.thickness = 1});
  final Color? color;
  final double dash;
  final double gap;
  final double thickness;
  @override
  Widget build(BuildContext context) => SizedBox(
        height: thickness,
        width: double.infinity,
        child: CustomPaint(painter: _DashPainter(color: color ?? context.tokens.border, dash: dash, gap: gap, thickness: thickness, round: false)),
      );
}

class _DashPainter extends CustomPainter {
  _DashPainter({required this.color, required this.dash, required this.gap, required this.thickness, required this.round});
  final Color color;
  final double dash;
  final double gap;
  final double thickness;
  final bool round;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = thickness
      ..strokeCap = round ? StrokeCap.round : StrokeCap.butt;
    final y = size.height / 2;
    // paint from the start side of the box: the caller's Directionality decides which side that is
    var x = 0.0;
    while (x < size.width) {
      final end = (x + dash).clamp(0.0, size.width).toDouble();
      canvas.drawLine(Offset(x, y), Offset(end, y), paint);
      x += dash + gap;
    }
  }

  @override
  bool shouldRepaint(_DashPainter old) => old.color != color || old.dash != dash || old.gap != gap || old.thickness != thickness || old.round != round;
}

/// "Label ......... value" row of a receipt: a dotted leader between the two, tabular figures for the amount.
class ReceiptRow extends StatelessWidget {
  const ReceiptRow({super.key, required this.label, required this.value, this.strong = false, this.tone});
  final String label;
  final String value;
  final bool strong;
  final Color? tone;
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final variant = strong ? 'subtitle' : 'body';
    final weight = strong ? FontWeight.w700 : FontWeight.w600;
    final labelStyle = textOf(context, variant, color: tone ?? (strong ? null : t.textMuted), weight: strong ? FontWeight.w700 : null);
    return Padding(
      padding: const EdgeInsetsDirectional.symmetric(vertical: 3),
      child: LayoutBuilder(
        // the label keeps its natural width (at most 62 % of the row), the leader takes ALL the rest and the amount ends the row
        // (a Flexible label next to an Expanded leader would split the free space between them and leave a gap at the end)
        builder: (context, c) => Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            ConstrainedBox(constraints: BoxConstraints(maxWidth: c.hasBoundedWidth ? c.maxWidth * 0.62 : double.infinity), child: Text(label, style: labelStyle)),
            Expanded(
              child: Padding(
                padding: const EdgeInsetsDirectional.only(start: 6, end: 6, bottom: 5),
                child: SizedBox(
                  height: 2,
                  child: CustomPaint(painter: _DashPainter(color: t.textMuted.withValues(alpha: 0.55), dash: 1, gap: 3.5, thickness: 1.6, round: true)),
                ),
              ),
            ),
            Text(value, textAlign: TextAlign.end, style: tabular(textOf(context, variant, color: tone, weight: weight))),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------------------------------- total + action bar

/// One bar: the order total (caption over a bold amount) at the start and the primary action at the end. Used by the cart's
/// checkout button (`variant: bar`) and the checkout's sticky "Place order" bar. Without [total] the button fills the bar.
/// It has no outer inset: the screen's bottom region (or the dock) supplies the padding.
class TotalActionBar extends StatelessWidget {
  const TotalActionBar({super.key, required this.label, this.total, this.caption, this.onPressed, this.busy = false, this.buttonKey, this.icon});
  final String label;
  final String? total;
  final String? caption;
  final VoidCallback? onPressed;
  final bool busy;
  final Key? buttonKey;
  final NamedIcon? icon;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final amount = total ?? '';
    final button = PrimaryButton(key: buttonKey, label: label, icon: icon, busy: busy, onPressed: onPressed);
    if (amount.isEmpty) return button;
    return LayoutBuilder(
      builder: (context, c) {
        final maxTotal = c.hasBoundedWidth ? c.maxWidth * 0.46 : 160.0;
        return Row(
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxTotal),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(caption ?? ct(context, 'totals.total'), maxLines: 1, style: textOf(context, 'caption', color: t.textMuted)),
                    Text(ltrIsolate(amount), maxLines: 1, style: tabular(textOf(context, 'headline', weight: FontWeight.w700))),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(child: button),
          ],
        );
      },
    );
  }
}
