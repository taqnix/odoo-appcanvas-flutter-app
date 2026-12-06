// Shared presentational pieces of the engine blocks (theme-aware; mirror designer/src/canvas/renderer/kit.tsx).
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../core/json.dart';
import '../../core/models/common.dart';
import '../contracts.dart';
import '../render/engine_scope.dart';
import '../render/layout_parent.dart';
import '../render/node_view.dart';
import '../theme/tokens.dart';
import '../app_icons.dart';

NodeContextImpl impl(NodeContext n) => n as NodeContextImpl;

AppTokens? appTokens(BuildContext context) {
  final t = context.tokens;
  return t is AppTokens ? t : null;
}

/// Colour with alpha (0..1).
Color withAlpha(Color c, double a) => c.withValues(alpha: a.clamp(0.0, 1.0));

/// Placeholder block (skeleton) in the token surface colour.
class Skeleton extends StatelessWidget {
  const Skeleton({super.key, this.width, this.height = 14, this.radius = 6, this.aspectRatio});
  final double? width;
  final double height;
  final double radius;
  final double? aspectRatio;

  @override
  Widget build(BuildContext context) {
    final box = DecoratedBox(decoration: BoxDecoration(color: context.tokens.surfaceAlt, borderRadius: BorderRadius.circular(radius)));
    final sized = aspectRatio != null ? EngineAspectRatio(aspectRatio: aspectRatio!, child: box) : SizedBox(width: width, height: height, child: box);
    return ExcludeSemantics(child: sized);
  }
}

/// Cached network image with size variants, placeholder colour and broken-image fallback.
class NetImage extends StatelessWidget {
  const NetImage({super.key, required this.image, this.fit = BoxFit.cover, this.widthHint, this.alt, this.iconSize = 28, this.alignment = Alignment.center});
  final Img? image;
  final BoxFit fit;
  /// expected logical width (variant choice + decode size); defaults to the screen width
  final double? widthHint;
  final String? alt;
  final double iconSize;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final img = image;
    final placeholder = ColoredBox(color: t.surfaceAlt, child: Center(child: AppIcon(AppIcons.imageOutlined, size: iconSize, color: t.textMuted)));
    if (img == null) return ExcludeSemantics(child: placeholder);
    final mq = MediaQuery.maybeOf(context);
    final dpr = mq?.devicePixelRatio ?? 2;
    final w = widthHint ?? mq?.size.width ?? 400;
    final url = img.best(w, dpr);
    final label = alt ?? img.alt;
    final child = CachedNetworkImage(
      imageUrl: url,
      fit: fit,
      alignment: alignment,
      memCacheWidth: (w * dpr).isFinite ? math.min(2048, (w * dpr).round()) : null,
      fadeInDuration: const Duration(milliseconds: 180),
      placeholder: (_, _) => ColoredBox(color: t.surfaceAlt),
      errorWidget: (_, _, _) => placeholder,
    );
    return Semantics(image: true, label: label.isEmpty ? null : label, excludeSemantics: true, child: child);
  }
}

/// Tap target that runs an action map (no-op wrapper when [action] is null). Keeps 44 dp hit areas via padding-free
/// ink so the visual box is unchanged.
class Tappable extends StatelessWidget {
  const Tappable({super.key, required this.n, required this.action, required this.child, this.label, this.scope = const {}});
  final NodeContext n;
  final JsonMap? action;
  final Widget child;
  final String? label;
  final JsonMap scope;

  @override
  Widget build(BuildContext context) {
    if (action == null) return child;
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => n.run(action, scope: scope), child: child),
    );
  }
}

/// Dots / bars / "n / count" page indicator (carousels, sliders).
class PageIndicator extends StatelessWidget {
  const PageIndicator({super.key, required this.kind, required this.count, required this.active, this.color, this.onPick, this.overlay = true});
  final String kind;
  final int count;
  final int active;
  final Color? color;
  final ValueChanged<int>? onPick;
  final bool overlay;

  @override
  Widget build(BuildContext context) {
    if (kind == 'none' || count < 2) return const SizedBox.shrink();
    final t = context.tokens;
    final c = color ?? (overlay ? Colors.white : t.primary);
    if (kind == 'number') {
      return DecoratedBox(
        decoration: BoxDecoration(color: const Color(0x73000000), borderRadius: BorderRadius.circular(999)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          child: Text('${active + 1} / $count', style: t.text('caption').copyWith(color: Colors.white)),
        ),
      );
    }
    final bars = kind == 'bars';
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < count; i++)
          GestureDetector(
            onTap: onPick == null ? null : () => onPick!(i),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 6),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                width: bars ? (i == active ? 22 : 12) : (i == active ? 18 : 6),
                height: bars ? 3 : 6,
                decoration: BoxDecoration(color: i == active ? c : withAlpha(c, 0.35), borderRadius: BorderRadius.circular(6)),
              ),
            ),
          ),
      ],
    );
  }
}

/// Theme button (filled / tonal / outline / text) — mirrors the designer's Btn.
class ThemedButton extends StatelessWidget {
  const ThemedButton({
    super.key,
    required this.label,
    this.icon,
    this.iconEnd = false,
    this.variant = 'filled',
    this.size = 'md',
    this.shape = 'default',
    this.color,
    this.foreground,
    this.fullWidth = false,
    this.onPressed,
  });
  final String label;
  final IconData? icon;
  final bool iconEnd;
  final String variant;
  final String size;
  final String shape;
  final Color? color;
  final Color? foreground;
  final bool fullWidth;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final base = color ?? t.primary;
    final h = size == 'sm' ? 36.0 : (size == 'lg' ? math.max(52.0, t.buttonHeight) : t.buttonHeight);
    final r = shape == 'pill' ? 999.0 : (shape == 'square' ? 4.0 : t.buttonRadius);
    final bg = switch (variant) { 'filled' => base, 'tonal' => withAlpha(base, 0.14), _ => Colors.transparent };
    final fg = foreground ?? (variant == 'filled' ? (color == null || color == t.primary ? t.onPrimary : onColor(base)) : base);
    final ts = t.text('button');
    final style = ts.copyWith(color: fg, fontSize: size == 'sm' ? (ts.fontSize ?? 15) - 2 : ts.fontSize);
    final iconW = icon == null ? null : Icon(icon, size: size == 'sm' ? 16 : 20, color: fg);
    final text = label.isEmpty ? null : Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: style));
    final content = Row(
      mainAxisSize: fullWidth ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      spacing: 8,
      children: [if (!iconEnd) ?iconW, ?text, if (iconEnd) ?iconW],
    );
    return Semantics(
      button: true,
      enabled: onPressed != null,
      label: label.isEmpty ? null : label,
      excludeSemantics: label.isNotEmpty,
      child: Opacity(
        opacity: onPressed == null ? 0.5 : 1,
        child: Material(
          color: bg,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(r), side: variant == 'outline' ? BorderSide(color: base, width: 1.5) : BorderSide.none),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onPressed,
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: h, minWidth: math.max(44, h)),
              child: Padding(padding: EdgeInsets.symmetric(horizontal: size == 'sm' ? 14 : 20), child: Center(widthFactor: 1, child: content)),
            ),
          ),
        ),
      ),
    );
  }
}

/// 5-star rating (half stars at .25/.75 thresholds like the designer).
class StarRating extends StatelessWidget {
  const StarRating({super.key, required this.value, this.size = 14, this.color});
  final double value;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? context.tokens.rating;
    final v = value.clamp(0.0, 5.0);
    return Semantics(
      label: '${v.toStringAsFixed(1)} / 5',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < 5; i++)
            AppIcon(v >= i + 0.75 ? AppIcons.starRounded : (v >= i + 0.25 ? AppIcons.starHalfRounded : AppIcons.starBorderRounded), size: size, color: c),
        ],
      ),
    );
  }
}

/// Small counter badge (app bar / tab icons).
class CountBadge extends StatelessWidget {
  const CountBadge({super.key, required this.count, required this.child});
  final int count;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (count <= 0) return child;
    final t = context.tokens;
    return Badge(
      label: Text(count > 99 ? '99+' : '$count'),
      backgroundColor: t.sale,
      textColor: Colors.white,
      child: child,
    );
  }
}

/// Sliver-free vertical list of widgets with a gap (blocks' internal columns).
Widget gapColumn(List<Widget> children, {double gap = 0, CrossAxisAlignment cross = CrossAxisAlignment.stretch}) =>
    Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: cross, spacing: gap, children: children);

/// EngineScope of a node (shortcut).
EngineScope engineOf(NodeContext n) => impl(n).engine;


/// A short label that wraps at spaces (up to [maxLines]) but never inside a word: when the widest word does not fit the width it
/// is given, the font shrinks (down to 50 %) instead. Used by narrow cells (stat tiles, tracker steps, icon tiles) at large text sizes.
/// [width] = the width the label gets, when the caller knows it (a cell inside an `IntrinsicHeight` cannot host a `LayoutBuilder`);
/// without it the label measures its own constraints.
class FitLabel extends StatelessWidget {
  const FitLabel(this.text, {super.key, required this.style, this.maxLines = 2, this.textAlign = TextAlign.center, this.width});
  final String text;
  final TextStyle style;
  final int maxLines;
  final TextAlign textAlign;
  final double? width;

  Widget _label(BuildContext context, double maxWidth) {
    final base = style.fontSize ?? 14;
    var size = base;
    if (maxWidth.isFinite && maxWidth > 0) {
      final scaler = MediaQuery.textScalerOf(context);
      final dir = Directionality.of(context);
      // measured with the style the Text will really get (the inherited family, letter spacing … included)
      final effective = DefaultTextStyle.of(context).style.merge(style);
      var widest = 0.0;
      for (final word in text.split(RegExp(r'\s+'))) {
        if (word.isEmpty) continue;
        final tp = TextPainter(text: TextSpan(text: word, style: effective), textDirection: dir, textScaler: scaler, maxLines: 1)..layout();
        widest = math.max(widest, tp.width);
        tp.dispose();
      }
      if (widest > maxWidth) size = math.max(base * 0.5, base * maxWidth / widest * 0.95);
    }
    return Text(text, maxLines: maxLines, overflow: TextOverflow.ellipsis, textAlign: textAlign, style: style.copyWith(fontSize: size));
  }

  @override
  Widget build(BuildContext context) {
    final w = width;
    if (w != null) return _label(context, w);
    return LayoutBuilder(builder: (context, box) => _label(context, box.maxWidth));
  }
}
