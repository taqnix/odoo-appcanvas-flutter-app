// Small shared widgets of the catalog blocks: skeleton pulse, images, stars, prices, badges, steppers, error rows.
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../../core/models/catalog.dart';
import '../../../core/models/common.dart';
import '../../../engine/contracts.dart';
import '../catalog_strings.dart';
import '../../../engine/app_icons.dart';

/// Minimum tap target (dp).
const double kTap = 44;

/// True when [url] parses and uses an allowed scheme (docs/ENGINE.md §7). [webOnly] = http/https only (images, video).
bool isSafeUrl(String? url, {bool webOnly = false}) {
  if (url == null || url.trim().isEmpty) return false;
  final uri = Uri.tryParse(url.trim());
  if (uri == null) return false;
  const web = {'http', 'https'};
  const all = {'http', 'https', 'tel', 'mailto', 'sms', 'whatsapp'};
  final scheme = uri.scheme.toLowerCase();
  if (web.contains(scheme)) return uri.host.isNotEmpty;
  return !webOnly && all.contains(scheme);
}

/// Whether the node itself carries prop [name] (its own props or the tablet override) rather than the registry default: a block that
/// must keep an older release's exact look uses it to tell "not set" from "set to the default".
bool propGiven(NodeContext n, String name) {
  if (n.node.props.containsKey(name)) return true;
  if (!n.isTablet) return false;
  final tablet = n.node.responsive?['tablet'];
  final props = tablet is Map ? tablet['props'] : null;
  return props is Map && props.containsKey(name);
}

/// Store currency from the global scope (only for values without a server `formatted` string).
CurrencyInfo currencyOf(NodeContext n) => CurrencyInfo.fromJson(n.scope('store.currency'));

/// Opacity pulse used by every skeleton (no shimmer). Static when the platform asks to reduce motion.
class Pulse extends StatefulWidget {
  const Pulse({super.key, required this.child});
  final Widget child;
  @override
  State<Pulse> createState() => _PulseState();
}

class _PulseState extends State<Pulse> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900), lowerBound: 0.45, upperBound: 1);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _c.stop();
      _c.value = 0.7;
    } else if (!_c.isAnimating) {
      _c.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(opacity: _c, child: widget.child);
}

/// Grey placeholder block (wrap a group of them in one [Pulse]).
class SkeletonBox extends StatelessWidget {
  const SkeletonBox({super.key, this.width, this.height = 12, this.radius = 6, this.aspect});
  final double? width;
  final double height;
  final double radius;
  final double? aspect;
  @override
  Widget build(BuildContext context) {
    final box = DecoratedBox(decoration: BoxDecoration(color: context.tokens.surfaceAlt, borderRadius: BorderRadius.circular(radius)));
    if (aspect != null) return AspectRatio(aspectRatio: aspect!, child: box);
    return SizedBox(width: width, height: height, child: box);
  }
}

/// Skeleton of a product card (vertical or horizontal).
class ProductCardSkeleton extends StatelessWidget {
  const ProductCardSkeleton({super.key, this.horizontal = false, this.aspect = 1});
  final bool horizontal;
  final double aspect;
  @override
  Widget build(BuildContext context) {
    final r = context.tokens.cardRadius;
    if (horizontal) {
      return Pulse(
        child: Row(children: [
          SizedBox(width: 96, child: SkeletonBox(aspect: 1, radius: r)),
          const SizedBox(width: 12),
          const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [SkeletonBox(width: 160), SizedBox(height: 8), SkeletonBox(width: 90), SizedBox(height: 8), SkeletonBox(width: 60)])),
        ]),
      );
    }
    return Pulse(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        SkeletonBox(aspect: aspect, radius: r),
        const SizedBox(height: 8),
        const FractionallySizedBox(widthFactor: 0.85, child: SkeletonBox()),
        const SizedBox(height: 6),
        const FractionallySizedBox(widthFactor: 0.45, child: SkeletonBox()),
      ]),
    );
  }
}

/// Network image with a fixed aspect, token placeholder and the smallest fitting size variant.
class CatalogImage extends StatelessWidget {
  const CatalogImage({super.key, required this.img, this.aspect, this.radius = 0, this.fit = BoxFit.cover, this.semanticLabel, this.iconSize = 28, this.excludeFromSemantics = false, this.letterbox});
  final Img? img;
  /// colour behind a picture that does not fill its box (`fit: contain`)
  final Color? letterbox;
  /// null = no AspectRatio wrapper (parent sizes it).
  final double? aspect;
  final double radius;
  final BoxFit fit;
  final String? semanticLabel;
  final double iconSize;
  /// decorative image (the name is read next to it)
  final bool excludeFromSemantics;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final placeholder = ColoredBox(color: t.surfaceAlt, child: const SizedBox.expand());
    final image = img;
    Widget child;
    if (image == null || !isSafeUrl(image.url, webOnly: true)) {
      child = ColoredBox(color: t.surfaceAlt, child: Center(child: AppIcon(AppIcons.imageOutlined, size: iconSize, color: t.textMuted)));
    } else {
      child = LayoutBuilder(builder: (context, c) {
        final w = c.hasBoundedWidth ? c.maxWidth : 400.0;
        final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2;
        final url = image.best(w, dpr);
        final picture = CachedNetworkImage(
          imageUrl: isSafeUrl(url, webOnly: true) ? url : image.url,
          fit: fit,
          width: double.infinity,
          height: double.infinity,
          fadeInDuration: const Duration(milliseconds: 180),
          placeholder: (_, _) => placeholder,
          errorWidget: (_, _, _) => ColoredBox(color: t.surfaceAlt, child: Center(child: AppIcon(AppIcons.brokenImageOutlined, size: iconSize, color: t.textMuted))),
        );
        return letterbox == null ? picture : ColoredBox(color: letterbox!, child: picture);
      });
    }
    final label = semanticLabel ?? (image?.alt.isNotEmpty == true ? image!.alt : null);
    Widget out = ClipRRect(borderRadius: BorderRadius.circular(radius), child: child);
    out = excludeFromSemantics ? ExcludeSemantics(child: out) : Semantics(image: true, label: label, excludeSemantics: true, child: out);
    return aspect == null ? out : AspectRatio(aspectRatio: aspect!, child: out);
  }
}

/// Five stars (full / half / empty) in the rating colour.
class StarRow extends StatelessWidget {
  const StarRow({super.key, required this.value, this.size = 14, this.color});
  final double value;
  final double size;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = color ?? t.rating;
    final v = value.clamp(0, 5).toDouble();
    return ExcludeSemantics(
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        for (var i = 1; i <= 5; i++)
          AppIcon(v >= i ? AppIcons.starRounded : (v >= i - 0.5 ? AppIcons.starHalfRounded : AppIcons.starOutlineRounded), size: size, color: v >= i - 0.5 ? c : t.border),
      ]),
    );
  }
}

String formatRating(double v) => v.toStringAsFixed(1);

/// Stars + optional count with an accessible label ("4.5 of 5 stars, 12 reviews").
class RatingLine extends StatelessWidget {
  const RatingLine({super.key, required this.average, required this.count, this.size = 14, this.showAverage = false, this.showCount = true});
  final double average;
  final int count;
  final double size;
  final bool showAverage;
  final bool showCount;
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final small = t.text('bodySmall');
    return Semantics(
      label: cn(context, 'ratingLabel', count, args: {'avg': formatRating(average)}),
      excludeSemantics: true,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        StarRow(value: average, size: size),
        if (showAverage) ...[const SizedBox(width: 6), Text(formatRating(average), style: small.copyWith(color: t.textColor, fontWeight: FontWeight.w600))],
        if (showCount) ...[const SizedBox(width: 4), Flexible(child: Text('($count)', maxLines: 1, overflow: TextOverflow.ellipsis, style: small.copyWith(color: t.textMuted)))],
      ]),
    );
  }
}

/// Price: current (or range) + struck regular + optional savings, all from server-formatted strings.
class PriceView extends StatelessWidget {
  const PriceView({super.key, required this.price, this.size = 'md', this.showRegular = true, this.savings = 'none', this.color, this.saleColor, this.currency, this.wrap = true, this.stacked = false, this.pill = false});
  final Money price;
  /// sm | md | lg
  final String size;
  final bool showRegular;
  /// none | percent | amount
  final String savings;
  final Color? color;
  final Color? saleColor;
  final CurrencyInfo? currency;
  final bool wrap;
  /// the sale / current price on the first line, the crossed-out regular price and the savings under it
  final bool stacked;
  /// savings as a solid pill in the sale colour with light text ("-25%" / "Save $15"), not the soft tinted badge
  final bool pill;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final base = t.text('price');
    final fs = switch (size) { 'sm' => 14.0, 'lg' => 22.0, _ => 17.0 };
    final isRange = price.fRange != null && price.fRange!.isNotEmpty;
    final onSale = price.onSale && !isRange && price.fRegular != null && price.fRegular != price.fCurrent;
    final current = isRange ? price.fRange! : price.fCurrent;
    final mainColor = onSale ? (saleColor ?? t.sale) : (color ?? t.price);
    final pillColor = saleColor ?? t.sale;
    // amount saved ("-$15.00" soft badge / "Save $15.00" pill); needs the store currency, like before
    final saved = onSale && price.regular != null && price.regular! > price.current && currency != null ? currency!.format(price.regular! - price.current) : null;
    final currentText = Text(current, style: base.copyWith(fontSize: fs, color: mainColor, fontWeight: FontWeight.w700));
    final regularText = onSale && showRegular
        ? Text(price.fRegular!, style: base.copyWith(fontSize: fs * 0.72, color: t.textMuted, fontWeight: FontWeight.w400, decoration: TextDecoration.lineThrough, decorationColor: t.textMuted))
        : null;
    Widget? savingsPill;
    if (onSale && savings == 'percent' && price.discountPercent > 0) {
      savingsPill = _SavingsPill(text: '-${price.discountPercent}%', solid: pill, color: pillColor);
    } else if (onSale && savings == 'amount' && saved != null) {
      savingsPill = _SavingsPill(text: pill ? ct(context, 'savePrice', args: {'amount': saved}) : '-$saved', solid: pill, color: pillColor);
    }
    if (current.isEmpty) return const SizedBox.shrink();
    if (stacked) {
      return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        currentText,
        if (regularText != null || savingsPill != null)
          Padding(
            padding: const EdgeInsetsDirectional.only(top: 2),
            child: Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [?regularText, ?savingsPill]),
          ),
      ]);
    }
    final parts = <Widget>[currentText, ?regularText, ?savingsPill];
    if (!wrap) {
      return Row(mainAxisSize: MainAxisSize.min, children: [
        for (var i = 0; i < parts.length; i++) ...[if (i > 0) const SizedBox(width: 6), i == 0 ? parts[i] : Flexible(child: parts[i])],
      ]);
    }
    return Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: parts);
  }
}

class _SavingsPill extends StatelessWidget {
  const _SavingsPill({required this.text, this.solid = false, this.color});
  final String text;
  final bool solid;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = color ?? t.sale;
    if (solid) {
      // a solid sale-coloured pill with light text (dark text on a light sale colour)
      final fg = ThemeData.estimateBrightnessForColor(c) == Brightness.dark ? const Color(0xFFFFFFFF) : const Color(0xFF14171F);
      return DecoratedBox(
        decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(999)),
        child: Padding(padding: const EdgeInsetsDirectional.symmetric(horizontal: 10, vertical: 3), child: Text(text, textDirection: TextDirection.ltr, style: t.text('label').copyWith(color: fg, fontWeight: FontWeight.w700))),
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(color: t.sale.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(6)),
      child: Padding(padding: const EdgeInsetsDirectional.symmetric(horizontal: 6, vertical: 2), child: Text(text, textDirection: TextDirection.ltr, style: t.text('label').copyWith(color: t.sale, fontWeight: FontWeight.w700))),
    );
  }
}

/// (background, foreground) for a badge type — token colours only.
(Color, Color) badgeColors(BuildContext context, String type) {
  final t = context.tokens;
  return switch (type) {
    'sale' => (t.sale, t.onPrimary),
    'new' => (t.primary, t.onPrimary),
    'featured' => (t.secondary, t.color('onSecondary', fallback: t.onPrimary)), // the designer canvas draws the same pair (secondary / onSecondary)
    'soldout' => (t.textMuted, t.background),
    'low' => (t.warning, t.textColor),
    _ => (t.textColor, t.background),
  };
}

class BadgePill extends StatelessWidget {
  const BadgePill({super.key, required this.badge});
  final ProductBadge badge;
  @override
  Widget build(BuildContext context) {
    final (bg, fg) = badgeColors(context, badge.type);
    return DecoratedBox(
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6)),
      child: Padding(
        padding: const EdgeInsetsDirectional.symmetric(horizontal: 7, vertical: 3),
        child: Text(badge.label, textDirection: RegExp(r'^[-+\u2212]?\d').hasMatch(badge.label) ? TextDirection.ltr : null, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tokens.text('caption').copyWith(color: fg, fontWeight: FontWeight.w700)),
      ),
    );
  }
}

/// Badges of a product, adding a "Sold out" badge when the server did not send one and the product is out of stock.
List<ProductBadge> productBadges(BuildContext context, Product p, {int limit = 2}) {
  final list = [...p.badges];
  if (p.price.onSale && p.price.discountPercent > 0 && !list.any((b) => b.type == 'sale')) list.insert(0, ProductBadge(type: 'sale', label: '-${p.price.discountPercent}%'));
  if (!p.inStock && !list.any((b) => b.type == 'soldout')) list.insert(0, ProductBadge(type: 'soldout', label: ct(context, 'soldOut')));
  return list.take(limit.clamp(0, 10)).toList();
}

/// "Could not load" row with a retry button.
class ErrorRow extends StatelessWidget {
  const ErrorRow({super.key, this.message, required this.onRetry});
  final String? message;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsetsDirectional.symmetric(vertical: 8),
      child: Row(children: [
        AppIcon(AppIcons.errorOutlineRounded, color: t.error, size: 20),
        const SizedBox(width: 8),
        Expanded(child: Text(message ?? ct(context, 'loadError'), style: t.text('bodySmall').copyWith(color: t.textMuted))),
        TextButton(onPressed: onRetry, style: TextButton.styleFrom(minimumSize: const Size(kTap, kTap), foregroundColor: t.primary), child: Text(ct(context, 'retry'))),
      ]),
    );
  }
}

/// Circular icon button with a 44 dp target and a semantics label.
class RoundIconButton extends StatelessWidget {
  const RoundIconButton({super.key, required this.icon, required this.label, required this.onTap, this.size = 20, this.color, this.background, this.border, this.selected});
  final NamedIcon icon;
  final String label;
  final VoidCallback? onTap;
  final double size;
  final Color? color;
  final Color? background;
  final Color? border;
  final bool? selected;
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final d = (size + 16).clamp(32, 96).toDouble();
    return Semantics(
      button: true,
      onTap: onTap,
      label: label,
      selected: selected,
      excludeSemantics: true,
      child: SizedBox(
        width: d < kTap ? kTap : d,
        height: d < kTap ? kTap : d,
        child: Center(
          child: Material(
            color: background ?? t.surface,
            shape: CircleBorder(side: border == null ? BorderSide.none : BorderSide(color: border!)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(onTap: onTap, child: SizedBox(width: d, height: d, child: AppIcon(icon, size: size, color: color ?? t.textColor))),
          ),
        ),
      ),
    );
  }
}

/// − value + stepper. [step] > 1 snaps; null [max] = unlimited.
class QtyStepper extends StatelessWidget {
  const QtyStepper({super.key, required this.value, required this.onChanged, this.min = 1, this.max, this.step = 1, this.compact = false});
  final int value;
  final ValueChanged<int>? onChanged;
  final int min;
  final int? max;
  final int step;
  final bool compact;
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final h = compact ? 36.0 : 44.0;
    final s = step < 1 ? 1 : step;
    final canDec = onChanged != null && value - s >= min;
    final canInc = onChanged != null && (max == null || value + s <= max!);
    Widget btn(NamedIcon icon, String label, bool enabled, int next) => Semantics(
          button: true,
          onTap: enabled ? () => onChanged!(next) : null,
          enabled: enabled,
          label: label,
          excludeSemantics: true,
          child: InkResponse(
            onTap: enabled ? () => onChanged!(next) : null,
            radius: h / 2,
            child: SizedBox(width: kTap, height: kTap, child: AppIcon(icon, size: 18, color: enabled ? t.textColor : t.textMuted.withValues(alpha: 0.5))),
          ),
        );
    return Semantics(
      container: true,
      label: ct(context, 'quantity'),
      value: '$value',
      child: Container(
        constraints: BoxConstraints(minHeight: h),
        decoration: BoxDecoration(color: t.background, border: Border.all(color: t.border), borderRadius: BorderRadius.circular(compact ? 999 : t.inputRadius)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          btn(AppIcons.removeRounded, ct(context, 'decrease'), canDec, value - s),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 28),
            child: Text('$value', textAlign: TextAlign.center, style: t.text(compact ? 'label' : 'subtitle').copyWith(color: t.textColor)),
          ),
          btn(AppIcons.addRounded, ct(context, 'increase'), canInc, value + s),
        ]),
      ),
    );
  }
}

/// Section heading used inside blocks and sheets.
class BlockHeading extends StatelessWidget {
  const BlockHeading(this.text, {super.key, this.variant = 'subtitle'});
  final String text;
  final String variant;
  @override
  Widget build(BuildContext context) => Semantics(header: true, child: Text(text, style: context.tokens.text(variant).copyWith(color: context.tokens.textColor)));
}

/// Chip-like pill (filters, tags, subcategories). [selected] uses the primary tint.
class PillChip extends StatelessWidget {
  const PillChip({super.key, required this.label, this.onTap, this.selected = false, this.leading, this.trailing, this.semanticLabel, this.enabled = true, this.strike = false});
  final String label;
  final VoidCallback? onTap;
  final bool selected;
  final Widget? leading;
  final Widget? trailing;
  final String? semanticLabel;
  final bool enabled;
  final bool strike;
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final fg = !enabled ? t.textMuted : (selected ? t.primary : t.textColor);
    return Semantics(
      button: onTap != null,
      onTap: enabled ? onTap : null,
      selected: selected,
      enabled: enabled,
      label: semanticLabel ?? label,
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: kTap),
        child: Center(
          widthFactor: 1,
          child: Material(
            color: selected ? t.primary.withValues(alpha: 0.10) : t.background,
            shape: StadiumBorder(side: BorderSide(color: selected ? t.primary : t.border, width: selected ? 1.5 : 1)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: enabled ? onTap : null,
              child: Padding(
                padding: const EdgeInsetsDirectional.symmetric(horizontal: 14, vertical: 8),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (leading != null) ...[leading!, const SizedBox(width: 6)],
                  Flexible(
                    child: Text(label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.text('label').copyWith(color: fg, decoration: strike ? TextDecoration.lineThrough : null, decorationColor: fg)),
                  ),
                  if (trailing != null) ...[const SizedBox(width: 6), trailing!],
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
