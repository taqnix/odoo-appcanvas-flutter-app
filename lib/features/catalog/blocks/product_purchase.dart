// Options (variations), quantity and add-to-cart — all bound to the shared productSelectionProvider.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/features.dart';
import '../../../core/models/catalog.dart';
import '../../../core/models/common.dart';
import '../../../core/providers.dart';
import '../../../engine/contracts.dart';
import '../catalog_strings.dart';
import '../state/actions.dart';
import '../state/selection.dart';
import '../widgets/kit.dart';
import '../widgets/product_scope.dart';
import '../../../engine/app_icons.dart';

// ------------------------------------------------------------------------------------------------ product.variations
const _variationVariants = {'chips', 'dropdown', 'swatches', 'segmented', 'cards'};

Widget buildProductVariations(BuildContext context, NodeContext n) {
  final p = n.productScope;
  if (p == null) return const SizedBox.shrink();
  if (p is! ProductDetail && !p.isVariable) return const SizedBox.shrink();
  final rawVariant = n.option('variant', fallback: 'chips');
  final guideAction = n.action('guideAction');
  return n.styled(ProductDetailScope(
    n: n,
    skeletonHeight: 80,
    builder: (context, d) => d.isVariable
        ? VariationsView(
            product: d,
            variant: _variationVariants.contains(rawVariant) ? rawVariant : 'chips',
            hideUnavailable: n.option('outOfStock', fallback: 'strike') == 'hide',
            showSelectedLabel: n.flag('showSelectedLabel'),
            guideLabel: n.text('guideLabel').trim(),
            onGuide: guideAction == null ? null : () => n.run(guideAction),
            currency: currencyOf(n),
          )
        : const SizedBox.shrink(),
  ));
}

/// The attribute that carries the size-guide link: the one NAMED "size" (`مقاس` in Arabic; the slug is opaque and never read), else the last one.
int guideAttributeIndex(List<ProductAttribute> attrs) {
  final at = attrs.indexWhere((a) => RegExp('size|مقاس', caseSensitive: false).hasMatch(a.name));
  return at >= 0 ? at : attrs.length - 1;
}

class VariationsView extends ConsumerWidget {
  const VariationsView({super.key, required this.product, this.variant = 'chips', this.hideUnavailable = false, this.showSelectedLabel = false, this.guideLabel = '', this.onGuide, this.currency});
  final ProductDetail product;
  /// chips | dropdown | swatches | segmented | cards
  final String variant;
  final bool hideUnavailable;
  /// the heading reads "Color: **Black**" (the chosen value in bold)
  final bool showSelectedLabel;
  /// underlined link at the end of the heading row of the size attribute (docs/PRODUCT_LAYOUTS.md §2); empty = none
  final String guideLabel;
  final VoidCallback? onGuide;
  /// formats the price differences of `cards` ("+$5")
  final CurrencyInfo? currency;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final sel = watchSelection(ref, product);
    final ctl = selectionOf(ref, product);
    final attrs = sel.variationAttributes;
    if (attrs.isEmpty) return const SizedBox.shrink();
    final guideAt = guideLabel.isEmpty ? -1 : guideAttributeIndex(attrs);
    final groups = <Widget>[];
    for (final (index, a) in attrs.indexed) {
      final picked = sel.selected[a.slug];
      final pickedName = a.options.where((o) => o.slug == picked).map((o) => o.name).firstOrNull;
      final missing = sel.showMissing && (picked ?? '').isEmpty;
      final options = [
        for (final o in a.options)
          if (!hideUnavailable || o.slug == picked || sel.isOptionAvailable(a, o.slug)) o,
      ];
      void pick(String slug) {
        HapticFeedback.selectionClick();
        ctl.select(a.slug, slug);
      }

      Widget heading = Text.rich(
        TextSpan(children: [
          TextSpan(text: a.name, style: t.text('label').copyWith(color: missing ? t.error : t.textColor)),
          if (pickedName != null && showSelectedLabel) ...[
            TextSpan(text: ': ', style: t.text('label').copyWith(color: t.textMuted, fontWeight: FontWeight.w400)),
            TextSpan(text: pickedName, style: t.text('label').copyWith(color: t.textColor, fontWeight: FontWeight.w700)),
          ] else if (pickedName != null)
            TextSpan(text: ': $pickedName', style: t.text('label').copyWith(color: t.textMuted, fontWeight: FontWeight.w400)),
        ]),
      );
      if (index == guideAt) {
        // the link keeps its own width (at most half the row) and sits at the end; the heading takes the rest
        final title = heading;
        heading = LayoutBuilder(
          builder: (context, box) => Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            Expanded(child: title),
            const SizedBox(width: 12),
            ConstrainedBox(constraints: BoxConstraints(maxWidth: box.hasBoundedWidth ? box.maxWidth * 0.5 : 200), child: _GuideLink(label: guideLabel, onTap: onGuide)),
          ]),
        );
      }
      groups.add(Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        heading,
        const SizedBox(height: 8),
        if (variant == 'dropdown')
          _Dropdown(attr: a, options: options, picked: picked, sel: sel, onPick: (v) => ctl.select(a.slug, v), error: missing)
        else if (variant == 'segmented')
          _Segmented(attr: a, options: options, picked: picked, sel: sel, onPick: pick, error: missing)
        else if (variant == 'cards')
          _Cards(attr: a, options: options, picked: picked, sel: sel, onPick: pick, error: missing, currency: currency)
        else
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final o in options)
              _OptionChip(
                option: o,
                selected: o.slug == picked,
                available: sel.isOptionAvailable(a, o.slug),
                swatch: variant == 'swatches',
                error: missing,
                onTap: () => pick(o.slug),
              ),
          ]),
        if (missing) ...[
          const SizedBox(height: 6),
          Semantics(liveRegion: true, child: Text(ct(context, 'selectAttr', args: {'name': a.name}), style: t.text('caption').copyWith(color: t.error))),
        ],
      ]));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      for (var i = 0; i < groups.length; i++) ...[if (i > 0) const SizedBox(height: 16), groups[i]],
      if (sel.variationsError != null) ErrorRow(onRetry: ctl.retryVariations),
      if (sel.combinationUnavailable) ...[
        const SizedBox(height: 10),
        Semantics(liveRegion: true, child: Text(ct(context, 'comboUnavailable'), style: t.text('bodySmall').copyWith(color: t.error))),
      ],
    ]);
  }
}

/// The underlined link at the end of a heading row ("Size guide").
class _GuideLink extends StatelessWidget {
  const _GuideLink({required this.label, required this.onTap});
  final String label;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final text = Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.text('label').copyWith(color: t.textColor, decoration: TextDecoration.underline, decorationColor: t.textColor, fontWeight: FontWeight.w500));
    return Semantics(
      button: onTap != null,
      link: onTap != null,
      label: label,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(constraints: const BoxConstraints(minHeight: kTap), child: Align(alignment: AlignmentDirectional.centerEnd, widthFactor: 1, heightFactor: 1, child: text)),
      ),
    );
  }
}

/// `segmented`: one joined button group — equal-width cells, 1 px dividers, the chosen cell filled with the accent; wraps to rows.
class _Segmented extends StatelessWidget {
  const _Segmented({required this.attr, required this.options, required this.picked, required this.sel, required this.onPick, this.error = false});
  final ProductAttribute attr;
  final List<AttributeOption> options;
  final String? picked;
  final ProductSelection sel;
  final ValueChanged<String> onPick;
  final bool error;

  @override
  Widget build(BuildContext context) {
    if (options.isEmpty) return const SizedBox.shrink();
    final t = context.tokens;
    final style = t.text('label');
    final scaler = MediaQuery.textScalerOf(context);
    final dir = Directionality.of(context);
    return LayoutBuilder(builder: (context, c) {
      // the narrowest equal cell that fits the longest label decides how many cells a row holds
      var longest = 0.0;
      for (final o in options) {
        final tp = TextPainter(text: TextSpan(text: o.name, style: style.copyWith(fontWeight: FontWeight.w600)), textDirection: dir, textScaler: scaler, maxLines: 1)..layout();
        longest = math.max(longest, tp.width);
        tp.dispose();
      }
      final avail = c.hasBoundedWidth ? c.maxWidth : 360.0;
      final cellMin = math.max(longest + 28, 56.0);
      final perRow = math.max(1, math.min(options.length, (avail / cellMin).floor()));
      final rows = <List<AttributeOption>>[for (var i = 0; i < options.length; i += perRow) options.sublist(i, math.min(i + perRow, options.length))];
      final line = BorderSide(color: error ? t.error : t.border);
      return Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: line.color)),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final (r, row) in rows.indexed)
            DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(border: r == 0 ? null : Border(top: line)),
              child: IntrinsicHeight(
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  for (var k = 0; k < perRow; k++)
                    Expanded(
                      child: DecoratedBox(
                        position: DecorationPosition.foreground,
                        decoration: BoxDecoration(border: k == perRow - 1 ? null : BorderDirectional(end: line)),
                        child: k < row.length ? _SegmentCell(option: row[k], selected: row[k].slug == picked, available: sel.isOptionAvailable(attr, row[k].slug), onTap: () => onPick(row[k].slug)) : const SizedBox.shrink(),
                      ),
                    ),
                ]),
              ),
            ),
        ]),
      );
    });
  }
}

class _SegmentCell extends StatelessWidget {
  const _SegmentCell({required this.option, required this.selected, required this.available, required this.onTap});
  final AttributeOption option;
  final bool selected;
  final bool available;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final fg = selected ? t.onPrimary : (available ? t.textColor : t.textMuted);
    final label = available ? option.name : '${option.name}, ${ct(context, 'unavailable')}';
    return Semantics(
      button: true,
      onTap: available || selected ? onTap : null,
      selected: selected,
      enabled: available,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: selected ? t.primary : (available ? t.background : t.surface),
        child: InkWell(
          onTap: available || selected ? onTap : null,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: kTap),
            child: Center(
              child: Padding(
                padding: const EdgeInsetsDirectional.symmetric(horizontal: 8, vertical: 6),
                child: Text(
                  option.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: t.text('label').copyWith(color: fg, fontWeight: selected ? FontWeight.w700 : FontWeight.w500, decoration: available ? null : TextDecoration.lineThrough, decorationColor: fg),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// `cards`: each option a small card — its picture (when the options differ in one), the label and the price, or "+$5" against the
/// cheapest option when the prices differ; the chosen card has a 2 px accent border.
class _Cards extends StatelessWidget {
  const _Cards({required this.attr, required this.options, required this.picked, required this.sel, required this.onPick, this.error = false, this.currency});
  final ProductAttribute attr;
  final List<AttributeOption> options;
  final String? picked;
  final ProductSelection sel;
  final ValueChanged<String> onPick;
  final bool error;
  final CurrencyInfo? currency;

  @override
  Widget build(BuildContext context) {
    if (options.isEmpty) return const SizedBox.shrink();
    // per option: the variations it leads to (price + picture)
    final prices = <String, Money?>{};
    final images = <String, Img?>{};
    for (final o in options) {
      final vs = sel.variationsFor(attr, o.slug);
      Money? cheapest;
      for (final v in vs) {
        if (cheapest == null || v.price.current < cheapest.current) cheapest = v.price;
      }
      prices[o.slug] = cheapest;
      images[o.slug] = vs.map((v) => v.image).whereType<Img>().firstOrNull ?? o.image;
    }
    final known = [for (final m in prices.values) ?m];
    final lowest = known.isEmpty ? null : known.map((m) => m.current).reduce(math.min);
    final differ = known.map((m) => m.current).toSet().length > 1;
    // a picture only tells the options apart when they are not all the same one
    final shown = images.values.whereType<Img>().map((i) => i.url).toSet();
    final showThumbs = shown.length > 1;
    return LayoutBuilder(builder: (context, c) {
      final avail = c.hasBoundedWidth ? c.maxWidth : 360.0;
      final perRow = math.max(1, math.min(options.length, math.max(2, ((avail + 8) / 104).floor())));
      final width = (avail - 8 * (perRow - 1)) / perRow;
      return Wrap(spacing: 8, runSpacing: 8, children: [
        for (final o in options)
          SizedBox(
            width: width,
            child: _OptionCard(
              option: o,
              selected: o.slug == picked,
              available: sel.isOptionAvailable(attr, o.slug),
              error: error,
              image: images[o.slug],
              showThumb: showThumbs,
              priceText: _price(prices[o.slug], lowest, differ),
              onTap: () => onPick(o.slug),
            ),
          ),
      ]);
    });
  }

  String? _price(Money? m, int? lowest, bool differ) {
    if (m == null) return null;
    if (differ && lowest != null && m.current > lowest && currency != null) return '+${currency!.format(m.current - lowest)}';
    return m.fCurrent.isEmpty ? null : m.fCurrent;
  }
}

class _OptionCard extends StatelessWidget {
  const _OptionCard({required this.option, required this.selected, required this.available, required this.error, required this.image, required this.showThumb, required this.priceText, required this.onTap});
  final AttributeOption option;
  final bool selected;
  final bool available;
  final bool error;
  final Img? image;
  final bool showThumb;
  final String? priceText;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final fg = available ? t.textColor : t.textMuted;
    final label = [available ? option.name : '${option.name}, ${ct(context, 'unavailable')}', ?priceText].join(', ');
    return Semantics(
      button: true,
      onTap: available || selected ? onTap : null,
      selected: selected,
      enabled: available,
      label: label,
      excludeSemantics: true,
      child: Opacity(
        opacity: available ? 1 : 0.5,
        child: Material(
          color: t.background,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(t.cardRadius), side: BorderSide(color: selected ? t.primary : (error ? t.error : t.border), width: selected ? 2 : 1)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: available || selected ? onTap : null,
            child: Padding(
              padding: const EdgeInsetsDirectional.all(8),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (showThumb) ...[CatalogImage(img: image, aspect: 1, radius: 8, iconSize: 20, excludeFromSemantics: true), const SizedBox(height: 6)],
                Text(option.name, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: t.text('label').copyWith(color: fg, fontWeight: FontWeight.w600, decoration: available ? null : TextDecoration.lineThrough, decorationColor: fg)),
                if (priceText != null) Text(priceText!, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, textDirection: TextDirection.ltr, style: t.text('caption').copyWith(color: t.textMuted)),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _OptionChip extends StatelessWidget {
  const _OptionChip({required this.option, required this.selected, required this.available, required this.swatch, required this.onTap, this.error = false});
  final AttributeOption option;
  final bool selected;
  final bool available;
  final bool swatch;
  final bool error;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final label = available ? option.name : '${option.name}, ${ct(context, 'unavailable')}';
    final canSwatch = swatch && (option.color != null || option.image != null);
    if (canSwatch) {
      final fill = option.color != null ? t.color(option.color, fallback: t.surfaceAlt) : t.surfaceAlt;
      return Semantics(
        button: true,
        onTap: available || selected ? onTap : null,
        selected: selected,
        enabled: available,
        label: label,
        excludeSemantics: true,
        child: InkResponse(
          onTap: available || selected ? onTap : null,
          radius: 26,
          child: SizedBox(
            width: kTap,
            height: kTap,
            child: Center(
              child: Opacity(
                opacity: available ? 1 : 0.4,
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: fill,
                    border: Border.all(color: t.background, width: 2),
                    boxShadow: [BoxShadow(color: selected ? t.primary : (error ? t.error : t.border), spreadRadius: selected ? 2 : 1)],
                  ),
                  child: Stack(fit: StackFit.expand, children: [
                    if (option.color == null && option.image != null) ClipOval(child: CatalogImage(img: option.image, iconSize: 14)),
                    if (!available) CustomPaint(painter: _StrikePainter(t.textMuted)),
                  ]),
                ),
              ),
            ),
          ),
        ),
      );
    }
    final fg = selected ? t.primary : (available ? t.textColor : t.textMuted);
    return Semantics(
      button: true,
      onTap: available || selected ? onTap : null,
      selected: selected,
      enabled: available,
      label: label,
      excludeSemantics: true,
      child: Opacity(
        opacity: available ? 1 : 0.5,
        child: Material(
          color: selected ? t.primary.withValues(alpha: 0.08) : t.background,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: selected ? t.primary : (error ? t.error : t.border), width: 1.5)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: available || selected ? onTap : null,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 48, minHeight: kTap),
              child: Padding(
                padding: const EdgeInsetsDirectional.symmetric(horizontal: 14),
                child: Center(
                  widthFactor: 1,
                  child: Text(option.name, style: t.text('label').copyWith(color: fg, decoration: available ? null : TextDecoration.lineThrough, decorationColor: fg)),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StrikePainter extends CustomPainter {
  const _StrikePainter(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawLine(Offset(size.width * 0.15, size.height * 0.85), Offset(size.width * 0.85, size.height * 0.15), Paint()
      ..color = color
      ..strokeWidth = 2);
  }

  @override
  bool shouldRepaint(_StrikePainter old) => old.color != color;
}

class _Dropdown extends StatelessWidget {
  const _Dropdown({required this.attr, required this.options, required this.picked, required this.sel, required this.onPick, this.error = false});
  final ProductAttribute attr;
  final List<AttributeOption> options;
  final String? picked;
  final ProductSelection sel;
  final ValueChanged<String> onPick;
  final bool error;
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final value = options.any((o) => o.slug == picked) ? picked : null;
    return DropdownButtonFormField<String>(
      key: ValueKey('dd-${attr.slug}-$value'),
      initialValue: value,
      isExpanded: true,
      hint: Text(ct(context, 'selectAttr', args: {'name': attr.name}), style: t.text('body').copyWith(color: t.textMuted)),
      decoration: InputDecoration(
        isDense: false,
        contentPadding: const EdgeInsetsDirectional.symmetric(horizontal: 14, vertical: 10),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(t.inputRadius), borderSide: BorderSide(color: error ? t.error : t.border)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(t.inputRadius), borderSide: BorderSide(color: t.primary, width: 1.5)),
      ),
      items: [
        for (final o in options)
          DropdownMenuItem(
            value: o.slug,
            enabled: sel.isOptionAvailable(attr, o.slug) || o.slug == picked,
            child: Text(
              sel.isOptionAvailable(attr, o.slug) ? o.name : '${o.name} — ${ct(context, 'unavailable')}',
              style: t.text('body').copyWith(color: sel.isOptionAvailable(attr, o.slug) ? t.textColor : t.textMuted),
            ),
          ),
      ],
      onChanged: (v) {
        if (v != null && v != picked) onPick(v);
      },
    );
  }
}

// ------------------------------------------------------------------------------------------------ product.quantity
Widget buildProductQuantity(BuildContext context, NodeContext n) {
  final p = n.productScope;
  if (p == null || p.type == 'grouped' || p.type == 'external') return const SizedBox.shrink();
  return n.styled(ProductDetailScope(
    n: n,
    builder: (context, d) => d.type == 'grouped' || d.type == 'external' ? const SizedBox.shrink() : Align(alignment: AlignmentDirectional.centerStart, widthFactor: 1, heightFactor: 1, child: QuantityView(product: d, compact: n.option('variant', fallback: 'stepper') == 'compact')),
  ));
}

class QuantityView extends ConsumerWidget {
  const QuantityView({super.key, required this.product, this.compact = false});
  final ProductDetail product;
  final bool compact;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sel = watchSelection(ref, product);
    final enabled = sel.inStock && sel.purchasable && (sel.maxQty == null || sel.maxQty! > sel.minQty);
    return QtyStepper(
      value: sel.quantity,
      min: sel.minQty,
      max: sel.maxQty,
      step: sel.step,
      compact: compact,
      onChanged: enabled ? selectionOf(ref, product).setQuantity : null,
    );
  }
}

// ------------------------------------------------------------------------------------------------ product.addToCart
Widget buildProductAddToCart(BuildContext context, NodeContext n) {
  final p = n.productScope;
  if (p == null) return const SizedBox.shrink();
  return n.styled(ProductDetailScope(n: n, builder: (context, d) => AddToCartView(product: d, n: n)));
}

class AddToCartView extends ConsumerStatefulWidget {
  const AddToCartView({super.key, required this.product, required this.n});
  final ProductDetail product;
  final NodeContext n;
  @override
  ConsumerState<AddToCartView> createState() => _AddToCartViewState();
}

class _AddToCartViewState extends ConsumerState<AddToCartView> {
  bool _busy = false;
  bool _buyBusy = false;
  bool _done = false;

  NodeContext get n => widget.n;
  ProductDetail get p => widget.product;

  /// Adds the current selection. Returns true on success.
  Future<bool> _add({required bool toast}) async {
    final sel = ref.read(productSelectionProvider(ProductKey(p)));
    final ctl = selectionOf(ref, p);
    if (p.type == 'grouped') {
      final lines = [for (final c in p.groupedChildren) if ((sel.groupedQty[c.id] ?? 0) > 0) (c, sel.groupedQty[c.id]!)];
      if (lines.isEmpty) {
        showToast(context, ct(context, 'chooseQty'), tone: 'error');
        return false;
      }
      for (final (c, q) in lines) {
        if (!mounted) return false;
        final ok = await addToCart(context, ref, n, productId: c.id, quantity: q, toast: false);
        if (!ok) return false;
      }
      if (toast && mounted) showToast(context, ct(context, 'added'), tone: 'success');
      return true;
    }
    if (p.isVariable) {
      if (!sel.complete) {
        ctl.revealMissing();
        HapticFeedback.mediumImpact();
        showToast(context, ct(context, 'selectAttr', args: {'name': sel.missing.first.name}), tone: 'error');
        return false;
      }
      if (sel.variationsLoading) return false;
      final v = sel.variation;
      if (v == null || sel.combinationUnavailable) {
        showToast(context, ct(context, 'comboUnavailable'), tone: 'error');
        return false;
      }
      return addToCart(context, ref, n, productId: p.id, variationId: v.id, quantity: sel.quantity, attributes: sel.cartAttributes, toast: toast);
    }
    return addToCart(context, ref, n, productId: p.id, quantity: sel.quantity, toast: toast);
  }

  Future<void> _onAdd() async {
    setState(() => _busy = true);
    final ok = await _add(toast: true);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _done = ok;
    });
    if (ok) {
      await Future<void>.delayed(const Duration(milliseconds: 1600));
      if (mounted) setState(() => _done = false);
    }
  }

  Future<void> _onBuyNow() async {
    final nav = context.nav;
    final guestCheckout = n.scope('store.guestCheckout');
    // the release's guest-checkout switch counts like the store's setting
    if ((guestCheckout == false || !ref.read(appFeaturesProvider).guestCheckout) && !ref.read(authProvider).isLoggedIn) {
      final ok = await ensureLoggedIn(context, ref);
      if (!ok || !mounted) return;
    }
    setState(() => _buyBusy = true);
    final ok = await _add(toast: false);
    if (!mounted) return;
    setState(() => _buyBusy = false);
    if (ok) {
      n.track('begin_checkout', props: {'productId': p.id, 'source': 'buyNow'});
      nav.open('checkout');
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final sel = ref.watch(productSelectionProvider(ProductKey(p)));
    final size = n.option('size', fallback: 'lg');
    final full = n.flag('fullWidth', fallback: true);
    final h = switch (size) { 'sm' => kTap, 'md' => 48.0, _ => t.buttonHeight < 52 ? 52.0 : t.buttonHeight };
    final label = n.text('label', fallback: ct(context, 'addToCart'));
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(t.buttonRadius));
    final textStyle = t.text('button');

    // external / affiliate product
    if (p.type == 'external') {
      final url = p.externalUrl;
      return _expand(full, FilledButton.icon(
        onPressed: isSafeUrl(url, webOnly: true) ? () => context.nav.openUrl(url!, inApp: false) : null,
        icon: const AppIcon(AppIcons.openInNewRounded, size: 18),
        label: Text(p.buttonText?.isNotEmpty == true ? p.buttonText! : label, maxLines: 1, overflow: TextOverflow.ellipsis),
        style: FilledButton.styleFrom(minimumSize: Size(kTap, h), backgroundColor: t.primary, foregroundColor: t.onPrimary, shape: shape, textStyle: textStyle),
      ));
    }

    final out = p.type == 'grouped' ? false : !sel.inStock;
    final notPurchasable = p.type != 'grouped' && !sel.purchasable && !p.isVariable;
    final disabled = out || notPurchasable || sel.combinationUnavailable;
    final mainLabel = out ? ct(context, 'outOfStock') : (notPurchasable || sel.combinationUnavailable ? ct(context, 'unavailable') : (_done ? ct(context, 'addedShort') : label));
    final addBtn = Semantics(
      liveRegion: _done,
      child: FilledButton.icon(
        onPressed: disabled || _busy || _buyBusy ? null : _onAdd,
        icon: _busy
            ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: t.onPrimary))
            : AppIcon(_done ? AppIcons.checkRounded : (disabled ? AppIcons.blockRounded : AppIcons.addShoppingCartRounded), size: 20),
        label: Text(mainLabel, maxLines: 1, overflow: TextOverflow.ellipsis),
        style: FilledButton.styleFrom(
          minimumSize: Size(kTap, h),
          backgroundColor: _done ? t.success : t.primary,
          foregroundColor: t.onPrimary,
          disabledBackgroundColor: t.surfaceAlt,
          disabledForegroundColor: t.textMuted,
          shape: shape,
          textStyle: textStyle,
        ),
      ),
    );
    final buyBtn = n.flag('buyNow') && !disabled
        ? OutlinedButton(
            onPressed: _busy || _buyBusy ? null : _onBuyNow,
            style: OutlinedButton.styleFrom(minimumSize: Size(kTap, h), foregroundColor: t.primary, side: BorderSide(color: t.primary, width: 1.5), shape: shape, textStyle: textStyle),
            child: _buyBusy
                ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: t.primary))
                : Text(n.text('buyNowLabel', fallback: ct(context, 'buyNow')), maxLines: 1, overflow: TextOverflow.ellipsis),
          )
        : null;
    final showQty = n.flag('showQuantity') && p.type != 'grouped' && !disabled;

    final row = Row(children: [
      if (showQty) ...[QuantityView(product: p), const SizedBox(width: 10)],
      full ? Expanded(child: addBtn) : Flexible(child: addBtn),
      if (buyBtn != null) ...[const SizedBox(width: 10), full ? Expanded(child: buyBtn) : Flexible(child: buyBtn)],
    ]);

    final children = <Widget>[];
    if (p.type == 'grouped') children.add(_GroupedRows(product: p, n: n));
    children.add(row);
    if (sel.onBackorder && !out) {
      children.add(Padding(padding: const EdgeInsetsDirectional.only(top: 6), child: Text(ct(context, 'backorder'), style: t.text('caption').copyWith(color: t.warning))));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: children);
  }

  Widget _expand(bool full, Widget child) => full ? SizedBox(width: double.infinity, child: child) : Align(alignment: AlignmentDirectional.centerStart, widthFactor: 1, heightFactor: 1, child: child);
}

class _GroupedRows extends ConsumerWidget {
  const _GroupedRows({required this.product, required this.n});
  final ProductDetail product;
  final NodeContext n;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final sel = watchSelection(ref, product);
    final ctl = selectionOf(ref, product);
    return Padding(
      padding: const EdgeInsetsDirectional.only(bottom: 12),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        for (final c in product.groupedChildren)
          Padding(
            padding: const EdgeInsetsDirectional.symmetric(vertical: 6),
            child: Row(children: [
              SizedBox(width: 56, child: CatalogImage(img: c.image, aspect: 1, radius: 8, iconSize: 18, semanticLabel: c.name)),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text(c.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.text('bodySmall').copyWith(color: t.textColor, fontWeight: FontWeight.w500)),
                  PriceView(price: c.price, size: 'sm'),
                ]),
              ),
              const SizedBox(width: 8),
              if (!c.inStock)
                Text(ct(context, 'soldOut'), style: t.text('caption').copyWith(color: t.textMuted, fontWeight: FontWeight.w600))
              else if (c.requiresOptions || c.isVariable)
                TextButton(onPressed: () => context.nav.openProduct(c.id), style: TextButton.styleFrom(minimumSize: const Size(kTap, kTap), foregroundColor: t.primary), child: Text(ct(context, 'selectOptions')))
              else
                QtyStepper(value: sel.groupedQty[c.id] ?? 0, min: 0, max: c.stockQuantity, compact: true, onChanged: (q) => ctl.setGroupedQuantity(c.id, q)),
            ]),
          ),
      ]),
    );
  }
}
