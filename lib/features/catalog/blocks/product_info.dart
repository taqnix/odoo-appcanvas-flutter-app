// Small product detail blocks: title, price, rating, badges, short description, stock, meta, wishlist, share.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/json.dart';
import '../../../core/models/catalog.dart';
import '../../../core/providers.dart';
import '../../../engine/contracts.dart';
import '../catalog_strings.dart';
import '../state/actions.dart';
import '../state/selection.dart';
import '../widgets/kit.dart';
import '../widgets/product_scope.dart';
import '../../../engine/app_icons.dart';

/// Opens the platform share sheet. Overridable (tests, previews).
final catalogShareProvider = Provider<Future<void> Function(String text, String subject)>((ref) => (text, subject) async {
      await SharePlus.instance.share(ShareParams(text: text, subject: subject));
    });

/// Rebuilds with the shared selection when the scope holds a [ProductDetail] (variation price/stock/sku), else null.
class _WithSelection extends ConsumerWidget {
  const _WithSelection({required this.product, required this.builder});
  final Product product;
  final Widget Function(BuildContext context, ProductSelection? sel) builder;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = product;
    return builder(context, p is ProductDetail ? watchSelection(ref, p) : null);
  }
}

// ---------------------------------------------------------------------------------------------------- title
Widget buildProductTitle(BuildContext context, NodeContext n) {
  final p = n.productScope;
  if (p == null) return const SizedBox.shrink();
  final t = context.tokens;
  final lines = n.number('maxLines').toInt();
  return n.styled(Semantics(
    header: true,
    child: Text(p.name, maxLines: lines > 0 ? lines : null, overflow: lines > 0 ? TextOverflow.ellipsis : null, style: t.text(n.option('variant', fallback: 'headline')).copyWith(color: t.textColor)),
  ));
}

// ---------------------------------------------------------------------------------------------------- price
Widget buildProductPrice(BuildContext context, NodeContext n) {
  final p = n.productScope;
  if (p == null) return const SizedBox.shrink();
  final size = n.option('size', fallback: 'lg');
  final showRegular = n.flag('showRegular', fallback: true);
  final savings = n.option('savings', fallback: 'percent');
  final color = n.color('color');
  final saleColor = n.color('saleColor');
  final currency = currencyOf(n);
  // docs/PRODUCT_LAYOUTS.md §3: `layout` inline | stacked and `savingsStyle` text | pill (anything else = the default)
  final stacked = n.option('layout', fallback: 'inline') == 'stacked';
  final pill = n.option('savingsStyle', fallback: 'text') == 'pill';
  return n.styled(_WithSelection(
    product: p,
    builder: (context, sel) => PriceView(price: sel?.price ?? p.price, size: size, showRegular: showRegular, savings: savings, color: color, saleColor: saleColor, currency: currency, stacked: stacked, pill: pill),
  ));
}

// ---------------------------------------------------------------------------------------------------- rating
Widget buildProductRating(BuildContext context, NodeContext n) {
  final p = n.productScope;
  if (p == null) return const SizedBox.shrink();
  final size = n.number('size', fallback: 16).toDouble().clamp(8, 40).toDouble();
  final action = n.action('action');
  Widget line = RatingLine(average: p.ratingAverage, count: p.ratingCount, size: size, showAverage: true, showCount: n.flag('showCount', fallback: true));
  if (action != null && action.isNotEmpty) {
    line = InkWell(onTap: () => n.run(action), child: ConstrainedBox(constraints: const BoxConstraints(minHeight: kTap), child: Align(alignment: AlignmentDirectional.centerStart, widthFactor: 1, heightFactor: 1, child: line)));
  }
  return n.styled(line);
}

// ---------------------------------------------------------------------------------------------------- badges
Widget buildProductBadges(BuildContext context, NodeContext n) {
  final p = n.productScope;
  if (p == null) return const SizedBox.shrink();
  final list = productBadges(context, p, limit: n.number('limit', fallback: 2).toInt().clamp(1, 5));
  if (list.isEmpty) return const SizedBox.shrink();
  return n.styled(Wrap(spacing: 6, runSpacing: 6, children: [for (final b in list) BadgePill(badge: b)]));
}

// ------------------------------------------------------------------------------------------ short description
Widget buildProductShortDescription(BuildContext context, NodeContext n) {
  final p = n.productScope;
  if (p == null || p.shortDescription.trim().isEmpty) return const SizedBox.shrink();
  return n.styled(ExpandableText(text: p.shortDescription.trim(), maxLines: n.number('maxLines').toInt(), expandable: n.flag('expandable')));
}

class ExpandableText extends StatefulWidget {
  const ExpandableText({super.key, required this.text, this.maxLines = 0, this.expandable = false});
  final String text;
  /// 0 = unlimited
  final int maxLines;
  final bool expandable;
  @override
  State<ExpandableText> createState() => _ExpandableTextState();
}

class _ExpandableTextState extends State<ExpandableText> {
  bool _open = false;
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final style = t.text('body').copyWith(color: t.textMuted);
    if (widget.maxLines <= 0) return Text(widget.text, style: style);
    return LayoutBuilder(builder: (context, c) {
      final painter = TextPainter(
        text: TextSpan(text: widget.text, style: style),
        maxLines: widget.maxLines,
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout(maxWidth: c.maxWidth.isFinite ? c.maxWidth : 400);
      final overflows = painter.didExceedMaxLines;
      painter.dispose();
      return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          alignment: AlignmentDirectional.topStart,
          child: Text(widget.text, style: style, maxLines: _open ? null : widget.maxLines, overflow: _open ? null : TextOverflow.ellipsis),
        ),
        if (widget.expandable && (overflows || _open))
          TextButton(
            onPressed: () => setState(() => _open = !_open),
            style: TextButton.styleFrom(minimumSize: const Size(kTap, kTap), padding: const EdgeInsetsDirectional.symmetric(horizontal: 0), foregroundColor: t.primary),
            child: Text(ct(context, _open ? 'showLess' : 'readMore'), style: t.text('label').copyWith(color: t.primary)),
          ),
      ]);
    });
  }
}

// ---------------------------------------------------------------------------------------------------- stock
Widget buildProductStock(BuildContext context, NodeContext n) {
  final p = n.productScope;
  if (p == null) return const SizedBox.shrink();
  final showQty = n.flag('showQuantity', fallback: true);
  final threshold = n.number('lowStockThreshold', fallback: 5).toInt();
  return n.styled(_WithSelection(
    product: p,
    builder: (context, sel) => StockLine(
      status: sel?.stockStatus ?? p.stockStatus,
      quantity: sel != null ? sel.stockQuantity : p.stockQuantity,
      lowFlag: sel?.variation == null && p.lowStock,
      showQuantity: showQty,
      threshold: threshold,
    ),
  ));
}

class StockLine extends StatelessWidget {
  const StockLine({super.key, required this.status, this.quantity, this.lowFlag = false, this.showQuantity = true, this.threshold = 5});
  final String status;
  final int? quantity;
  final bool lowFlag;
  final bool showQuantity;
  final int threshold;
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final q = quantity;
    final (Color c, String label) = switch (status) {
      'outofstock' => (t.error, ct(context, 'outOfStock')),
      'onbackorder' => (t.warning, ct(context, 'backorder')),
      _ when (q != null && q > 0 && q <= threshold) || lowFlag =>
        (t.warning, showQuantity && q != null && q > 0 ? ct(context, 'onlyLeft', args: {'n': q}) : ct(context, 'lowStock')),
      _ => (t.success, ct(context, 'inStock')),
    };
    return Row(mainAxisSize: MainAxisSize.min, children: [
      DecoratedBox(decoration: BoxDecoration(color: c, shape: BoxShape.circle), child: const SizedBox(width: 8, height: 8)),
      const SizedBox(width: 6),
      Flexible(child: Text(label, style: t.text('label').copyWith(color: c))),
    ]);
  }
}

// ---------------------------------------------------------------------------------------------------- meta
Widget buildProductMeta(BuildContext context, NodeContext n) {
  final p = n.productScope;
  if (p == null) return const SizedBox.shrink();
  final raw = n.value('show');
  final show = raw is List ? [for (final e in raw) e.toString()] : const ['sku', 'categories'];
  return n.styled(_WithSelection(product: p, builder: (context, sel) => ProductMetaView(product: p, show: show, sku: sel?.sku ?? p.sku)));
}

class ProductMetaView extends StatelessWidget {
  const ProductMetaView({super.key, required this.product, required this.show, required this.sku});
  final Product product;
  final List<String> show;
  final String sku;
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final p = product;
    final meta = p is ProductDetail ? p.meta : const <String, dynamic>{};
    final label = t.text('bodySmall').copyWith(color: t.textMuted);
    final value = t.text('bodySmall').copyWith(color: t.textColor);
    Widget textRow(String k, String v) => Padding(
          padding: const EdgeInsetsDirectional.symmetric(vertical: 3),
          child: Text.rich(TextSpan(children: [TextSpan(text: '${ct(context, k)}: ', style: label), TextSpan(text: v, style: value)])),
        );
    Widget chipRow(String k, List<Widget> chips) => Padding(
          padding: const EdgeInsetsDirectional.symmetric(vertical: 2),
          child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            Text('${ct(context, k)}: ', style: label),
            Expanded(child: Wrap(spacing: 6, runSpacing: 0, children: chips)),
          ]),
        );
    final rows = <Widget>[];
    for (final k in show) {
      switch (k) {
        case 'sku':
          final s = sku.isNotEmpty ? sku : str(meta['sku']);
          if (s.isNotEmpty) rows.add(textRow('sku', s));
        case 'categories':
          if (p.categories.isNotEmpty) rows.add(chipRow('categories', [for (final c in p.categories) PillChip(label: c.name, onTap: () => context.nav.openCategory(c.id))]));
        case 'tags':
          final tags = [for (final e in asMapList(meta['tags'])) str(e['name'])].where((s) => s.isNotEmpty).toList();
          if (tags.isNotEmpty) rows.add(textRow('tags', tags.join(', ')));
        case 'brand':
          if (p.brand != null && p.brand!.name.isNotEmpty) rows.add(textRow('brand', p.brand!.name));
        case 'weight':
          final w = str(meta['weight']);
          if (w.isNotEmpty) rows.add(textRow('weight', w));
        case 'dimensions':
          final d = str(meta['dimensions']);
          if (d.isNotEmpty) rows.add(textRow('dimensions', d));
      }
    }
    if (rows.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: rows);
  }
}

// ---------------------------------------------------------------------------------------------------- wishlist
Widget buildProductWishlist(BuildContext context, NodeContext n) {
  final p = n.productScope;
  if (p == null) return const SizedBox.shrink();
  return n.styled(_WishlistButton(n: n, productId: p.id, button: n.option('variant', fallback: 'icon') == 'button', size: n.number('size', fallback: 24).toDouble().clamp(12, 48).toDouble()));
}

class _WishlistButton extends ConsumerWidget {
  const _WishlistButton({required this.n, required this.productId, required this.button, required this.size});
  final NodeContext n;
  final int productId;
  final bool button;
  final double size;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final on = ref.watch(wishlistProvider.select((w) => w.has(productId)));
    final icon = on ? AppIcons.favoriteRounded : AppIcons.favoriteBorderRounded;
    void tap() => toggleWishlist(context, ref, n, productId);
    if (button) {
      return Semantics(
        selected: on,
        child: OutlinedButton.icon(
          onPressed: tap,
          icon: AppIcon(icon, color: on ? t.sale : t.textColor),
          label: Text(ct(context, on ? 'saved' : 'save')),
          style: OutlinedButton.styleFrom(minimumSize: const Size(kTap, kTap), foregroundColor: t.textColor, side: BorderSide(color: t.border), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(t.buttonRadius))),
        ),
      );
    }
    return RoundIconButton(icon: icon, size: size, label: ct(context, on ? 'wishlistRemove' : 'wishlistAdd'), selected: on, color: on ? t.sale : t.textColor, background: t.background, border: t.border, onTap: tap);
  }
}

// ---------------------------------------------------------------------------------------------------- share
Widget buildProductShare(BuildContext context, NodeContext n) {
  final p = n.productScope;
  if (p == null) return const SizedBox.shrink();
  return n.styled(_ShareButton(n: n, product: p, button: n.option('variant', fallback: 'icon') == 'button'));
}

class _ShareButton extends ConsumerWidget {
  const _ShareButton({required this.n, required this.product, required this.button});
  final NodeContext n;
  final Product product;
  final bool button;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    Future<void> share() async {
      final link = isSafeUrl(product.permalink, webOnly: true) ? product.permalink : '';
      try {
        await ref.read(catalogShareProvider)(link.isEmpty ? product.name : '${product.name}\n$link', product.name);
        n.track('share', props: {'productId': product.id});
      } catch (e) {
        if (context.mounted) showToast(context, errorText(context, e), tone: 'error');
      }
    }

    if (button) {
      return FilledButton.tonalIcon(
        onPressed: share,
        icon: const AppIcon(AppIcons.iosShareRounded, size: 18),
        label: Text(ct(context, 'share')),
        style: FilledButton.styleFrom(minimumSize: const Size(kTap, kTap), backgroundColor: t.surface, foregroundColor: t.textColor, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(t.buttonRadius))),
      );
    }
    return RoundIconButton(icon: AppIcons.iosShareRounded, label: ct(context, 'share'), onTap: share, background: t.surface);
  }
}
