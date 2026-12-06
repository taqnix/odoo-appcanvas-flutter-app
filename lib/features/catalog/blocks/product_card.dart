import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/features.dart';
import '../../../core/models/catalog.dart';
import '../../../core/providers.dart';
import '../../../engine/contracts.dart';
import '../catalog_strings.dart';
import '../state/actions.dart';
import '../widgets/kit.dart';
import '../../../engine/app_icons.dart';

/// Props of the ready-made card (also used by catalog.browser when no custom item template is designed).
class CardConfig {
  const CardConfig({this.variant = 'vertical', this.imageAspect = 1, this.showRating = true, this.showBadges = true, this.showWishlist = true, this.showQuickAdd = true, this.showCategory = false});
  factory CardConfig.of(NodeContext n) => CardConfig(
        variant: n.option('variant', fallback: 'vertical'),
        imageAspect: n.number('imageAspect', fallback: 1).toDouble().clamp(0.5, 2).toDouble(),
        showRating: n.flag('showRating', fallback: true),
        showBadges: n.flag('showBadges', fallback: true),
        showWishlist: n.flag('showWishlist', fallback: true),
        showQuickAdd: n.flag('showQuickAdd', fallback: true),
        showCategory: n.flag('showCategory'),
      );
  final String variant;
  final double imageAspect;
  final bool showRating;
  final bool showBadges;
  final bool showWishlist;
  final bool showQuickAdd;
  final bool showCategory;
}

Widget buildProductCard(BuildContext context, NodeContext n) {
  final p = n.productScope;
  final cfg = CardConfig.of(n);
  if (p == null) return n.styled(ProductCardSkeleton(horizontal: cfg.variant == 'horizontal', aspect: cfg.imageAspect));
  return n.styled(ProductCardView(product: p, config: cfg, n: n, onTap: () => runOr(n, () => context.nav.openProduct(p.id))));
}

class ProductCardView extends ConsumerWidget {
  const ProductCardView({super.key, required this.product, required this.config, required this.n, required this.onTap});
  final Product product;
  final CardConfig config;
  /// host node (analytics, actions)
  final NodeContext n;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final p = product;
    // release `features`: no heart without the wishlist, no stars without reviews
    final features = ref.watch(appFeaturesProvider);
    final showWishlist = config.showWishlist && features.wishlist;
    final r = t.cardRadius;
    final v = config.variant;
    final out = !p.inStock;
    final badges = config.showBadges ? productBadges(context, p) : const <ProductBadge>[];
    final quick = config.showQuickAdd && v != 'minimal' ? _QuickAdd(product: p, n: n, onDark: v == 'overlay') : null;

    Widget imageStack({required bool overlay}) => Stack(fit: StackFit.passthrough, children: [
          Opacity(opacity: out && !overlay ? 0.6 : 1, child: CatalogImage(img: p.image ?? (p.images.isEmpty ? null : p.images.first), aspect: config.imageAspect, radius: r, excludeFromSemantics: true)),
          if (overlay)
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(r),
                    gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [t.textColor.withValues(alpha: 0.72), t.textColor.withValues(alpha: 0)], stops: const [0, 0.6]),
                  ),
                ),
              ),
            ),
          if (badges.isNotEmpty)
            PositionedDirectional(
              top: 8,
              start: 8,
              end: showWishlist ? 52 : 8,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [for (final b in badges) Padding(padding: const EdgeInsetsDirectional.only(bottom: 4), child: BadgePill(badge: b))]),
            ),
          if (showWishlist) PositionedDirectional(top: 0, end: 0, child: _Heart(productId: p.id, n: n)),
        ]);

    final category = config.showCategory && p.categories.isNotEmpty
        ? Text(p.categories.first.name.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: t.text('caption').copyWith(color: t.textMuted, letterSpacing: 0.6))
        : null;
    final name = Text(p.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.text('bodySmall').copyWith(color: t.textColor, fontWeight: FontWeight.w500));
    final rating = config.showRating && features.reviews && p.ratingCount > 0 && v != 'minimal' ? RatingLine(average: p.ratingAverage, count: p.ratingCount, size: 12) : null;
    final price = PriceView(price: p.price, size: 'sm', showRegular: v != 'minimal');

    Widget body;
    if (v == 'overlay') {
      final fg = t.background;
      body = Stack(children: [
        imageStack(overlay: true),
        PositionedDirectional(
          start: 10,
          end: 10,
          bottom: 10,
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.text('label').copyWith(color: fg)),
                Text(p.price.display, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.text('price').copyWith(color: fg, fontSize: 14)),
              ]),
            ),
            ?quick,
          ]),
        ),
      ]);
    } else if (v == 'horizontal') {
      body = Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        SizedBox(width: 96, child: imageStack(overlay: false)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            ?category,
            name,
            if (rating != null) ...[const SizedBox(height: 4), rating],
            const SizedBox(height: 4),
            Row(children: [Expanded(child: price), ?quick]),
          ]),
        ),
      ]);
    } else {
      body = Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        imageStack(overlay: false),
        const SizedBox(height: 8),
        if (category != null) ...[category, const SizedBox(height: 2)],
        name,
        if (rating != null) ...[const SizedBox(height: 4), rating],
        const SizedBox(height: 4),
        Row(crossAxisAlignment: CrossAxisAlignment.center, children: [Expanded(child: price), ?quick]),
      ]);
    }
    return Material(
      type: MaterialType.transparency,
      child: InkWell(onTap: onTap, borderRadius: BorderRadius.circular(r), child: body),
    );
  }
}

class _Heart extends ConsumerWidget {
  const _Heart({required this.productId, required this.n});
  final int productId;
  final NodeContext n;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final on = ref.watch(wishlistProvider.select((w) => w.has(productId)));
    return RoundIconButton(
      icon: on ? AppIcons.favoriteRounded : AppIcons.favoriteBorderRounded,
      label: ct(context, on ? 'wishlistRemove' : 'wishlistAdd'),
      selected: on,
      size: 18,
      color: on ? t.sale : t.textColor,
      background: t.surface.withValues(alpha: 0.92),
      onTap: () => toggleWishlist(context, ref, n, productId),
    );
  }
}

class _QuickAdd extends ConsumerStatefulWidget {
  const _QuickAdd({required this.product, required this.n, this.onDark = false});
  final Product product;
  final NodeContext n;
  final bool onDark;
  @override
  ConsumerState<_QuickAdd> createState() => _QuickAddState();
}

class _QuickAddState extends ConsumerState<_QuickAdd> {
  bool _busy = false;
  bool _done = false;

  bool get _needsOptions {
    final p = widget.product;
    return p.requiresOptions || p.isVariable || p.type == 'grouped' || p.type == 'external';
  }

  Future<void> _tap() async {
    final p = widget.product;
    if (_needsOptions) {
      context.nav.openProduct(p.id);
      return;
    }
    setState(() => _busy = true);
    final ok = await addToCart(context, ref, widget.n, productId: p.id);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _done = ok;
    });
    if (ok) {
      await Future<void>.delayed(const Duration(milliseconds: 1400));
      if (mounted) setState(() => _done = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final p = widget.product;
    if (!p.inStock || !p.purchasable) {
      return Padding(
        padding: const EdgeInsetsDirectional.only(start: 6),
        child: Text(ct(context, p.inStock ? 'unavailable' : 'soldOut'), maxLines: 1, style: t.text('caption').copyWith(color: widget.onDark ? t.background : t.textMuted, fontWeight: FontWeight.w600)),
      );
    }
    final label = _needsOptions ? ct(context, 'selectOptions') : ct(context, 'quickAdd', args: {'name': p.name});
    return Semantics(
      button: true,
      onTap: _busy ? null : _tap,
      label: label,
      excludeSemantics: true,
      child: SizedBox(
        width: kTap,
        height: kTap,
        child: Center(
          child: Material(
            color: t.primary,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: _busy ? null : _tap,
              child: SizedBox(
                width: 34,
                height: 34,
                child: Center(
                  child: _busy
                      ? SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: t.onPrimary))
                      : AppIcon(_done ? AppIcons.checkRounded : (_needsOptions ? AppIcons.tuneRounded : AppIcons.addRounded), size: 20, color: t.onPrimary),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
