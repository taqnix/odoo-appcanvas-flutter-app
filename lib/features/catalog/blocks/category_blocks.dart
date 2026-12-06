import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/catalog.dart';
import '../../../core/providers.dart';
import '../../../engine/contracts.dart';
import '../catalog_strings.dart';
import '../state/actions.dart';
import '../widgets/kit.dart';

/// Direct children of a category (subcategory chips).
final subcategoriesProvider = FutureProvider.autoDispose.family<List<Term>, int>((ref, parent) async {
  final res = await ref.watch(catalogRepositoryProvider).terms(parent: parent, perPage: 30);
  return res.items;
});

// ------------------------------------------------------------------------------------------------- category.tile
Widget buildCategoryTile(BuildContext context, NodeContext n) {
  final cat = n.categoryScope;
  final variant = n.option('variant', fallback: 'circle');
  if (cat == null) {
    return n.styled(Pulse(child: SkeletonBox(height: variant == 'chip' ? 36 : 72, radius: variant == 'circle' ? 36 : 12, width: variant == 'circle' ? 72 : null)));
  }
  return n.styled(CategoryTileView(term: cat, variant: variant, showCount: n.flag('showCount'), onTap: () => runOr(n, () => context.nav.openCategory(cat.id))));
}

class CategoryTileView extends StatelessWidget {
  const CategoryTileView({super.key, required this.term, required this.onTap, this.variant = 'circle', this.showCount = false});
  final Term term;
  final String variant;
  final bool showCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final count = cn(context, 'itemsCount', term.count);
    final caption = t.text('caption');
    Widget tap(Widget child, {BorderRadius? radius, ShapeBorder? shape}) => Semantics(
          button: true,
          onTap: onTap,
          label: showCount ? '${term.name}, $count' : term.name,
          excludeSemantics: true,
          child: Material(type: MaterialType.transparency, child: InkWell(onTap: onTap, borderRadius: radius, customBorder: shape, child: child)),
        );
    switch (variant) {
      case 'chip':
        return ConstrainedBox(
          constraints: const BoxConstraints(minHeight: kTap),
          child: Center(
            widthFactor: 1,
            child: Material(
              color: t.surface,
              shape: StadiumBorder(side: BorderSide(color: t.border)),
              clipBehavior: Clip.antiAlias,
              child: tap(Padding(
                padding: const EdgeInsetsDirectional.symmetric(horizontal: 14, vertical: 8),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Flexible(child: Text(term.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.text('label').copyWith(color: t.textColor))),
                  if (showCount) ...[const SizedBox(width: 6), Text('${term.count}', style: t.text('label').copyWith(color: t.textMuted, fontWeight: FontWeight.w400))],
                ]),
              )),
            ),
          ),
        );
      case 'overlay':
        final r = BorderRadius.circular(t.cardRadius);
        // text over a photo: a dark scrim + light text in BOTH themes (theme colours would invert in dark mode)
        const fg = Color(0xFFFFFFFF);
        return tap(
          AspectRatio(
            aspectRatio: 1.3,
            child: Stack(fit: StackFit.expand, children: [
              CatalogImage(img: term.image, radius: t.cardRadius, semanticLabel: term.name),
              DecoratedBox(decoration: BoxDecoration(borderRadius: r, gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [const Color(0xFF000000).withValues(alpha: 0.65), const Color(0xFF000000).withValues(alpha: 0.05)]))),
              PositionedDirectional(
                start: 12,
                end: 12,
                bottom: 10,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text(term.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.text('subtitle').copyWith(color: fg)),
                  if (showCount) Text(count, maxLines: 1, style: caption.copyWith(color: fg.withValues(alpha: 0.85))),
                ]),
              ),
            ]),
          ),
          radius: r,
        );
      case 'card':
        final r = BorderRadius.circular(t.cardRadius);
        return Material(
          color: t.surface,
          borderRadius: r,
          clipBehavior: Clip.antiAlias,
          child: tap(
            Padding(
              padding: const EdgeInsetsDirectional.all(8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                CatalogImage(img: term.image, aspect: 1, radius: 10, semanticLabel: term.name),
                const SizedBox(height: 8),
                Text(term.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.text('label').copyWith(color: t.textColor)),
                if (showCount) Text(count, maxLines: 1, overflow: TextOverflow.ellipsis, style: caption.copyWith(color: t.textMuted)),
              ]),
            ),
            radius: r,
          ),
        );
      default:
        return tap(
          Padding(
            padding: const EdgeInsetsDirectional.symmetric(vertical: 4),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 72),
                child: DecoratedBox(
                  decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: t.primary.withValues(alpha: 0.18), width: 2)),
                  child: ClipOval(child: CatalogImage(img: term.image, aspect: 1, semanticLabel: term.name, iconSize: 20)),
                ),
              ),
              const SizedBox(height: 6),
              Text(term.name, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: caption.copyWith(color: t.textColor, fontWeight: FontWeight.w600)),
              if (showCount) Text(count, maxLines: 1, overflow: TextOverflow.ellipsis, style: caption.copyWith(color: t.textMuted)),
            ]),
          ),
          shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(12))),
        );
    }
  }
}

// ----------------------------------------------------------------------------------------------- category.header
Widget buildCategoryHeader(BuildContext context, NodeContext n) {
  final cat = n.categoryScope;
  if (cat == null) return const SizedBox.shrink();
  return n.styled(CategoryHeaderView(term: cat, showImage: n.flag('showImage', fallback: true), showDescription: n.flag('showDescription', fallback: true), showSubcategories: n.flag('showSubcategories', fallback: true)));
}

class CategoryHeaderView extends ConsumerWidget {
  const CategoryHeaderView({super.key, required this.term, this.showImage = true, this.showDescription = true, this.showSubcategories = true});
  final Term term;
  final bool showImage;
  final bool showDescription;
  final bool showSubcategories;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    // Category counts may exclude subcategories: a parent whose products all sit in children reports 0, so a zero
    // count is not shown (the listing below shows the real total)
    final countText = cn(context, 'productsCount', term.count);
    const pad = EdgeInsetsDirectional.symmetric(horizontal: 16);
    final children = <Widget>[];
    if (showImage && term.image != null) {
      // text over a photo: a dark scrim + light text in BOTH themes (theme text colours would invert in dark mode and
      // wash the image out)
      const fg = Color(0xFFFFFFFF);
      children.add(AspectRatio(
        aspectRatio: 2.4,
        child: Stack(fit: StackFit.expand, children: [
          CatalogImage(img: term.image, semanticLabel: term.name),
          DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [const Color(0xFF000000).withValues(alpha: 0.6), const Color(0xFF000000).withValues(alpha: 0.05)]))),
          PositionedDirectional(
            start: 16,
            end: 16,
            bottom: 12,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Semantics(header: true, child: Text(term.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.text('headline').copyWith(color: fg))),
              if (term.count > 0) Text(countText, style: t.text('caption').copyWith(color: fg.withValues(alpha: 0.85))),
            ]),
          ),
        ]),
      ));
    } else {
      children.add(Padding(
        padding: pad,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Semantics(header: true, child: Text(term.name, style: t.text('headline').copyWith(color: t.textColor))),
          if (term.count > 0) Text(countText, style: t.text('caption').copyWith(color: t.textMuted)),
        ]),
      ));
    }
    final desc = _plain(term.description);
    if (showDescription && desc.isNotEmpty) {
      children.add(Padding(padding: pad, child: Text(desc, style: t.text('bodySmall').copyWith(color: t.textMuted))));
    }
    if (showSubcategories) {
      final subs = term.children.isNotEmpty ? AsyncValue.data(term.children) : ref.watch(subcategoriesProvider(term.id));
      final list = subs.value ?? const <Term>[];
      if (subs.isLoading && list.isEmpty) {
        children.add(Padding(padding: pad, child: Pulse(child: Row(children: [for (var i = 0; i < 3; i++) const Padding(padding: EdgeInsetsDirectional.only(end: 8), child: SkeletonBox(width: 80, height: 36, radius: 18))]))));
      } else if (list.isNotEmpty) {
        children.add(SizedBox(
          height: kTap + 4,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: pad,
            itemCount: list.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, i) => PillChip(label: list[i].name, onTap: () => context.nav.openCategory(list[i].id)),
          ),
        ));
      }
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      for (var i = 0; i < children.length; i++) ...[if (i > 0) const SizedBox(height: 10), children[i]],
    ]);
  }
}

/// Term descriptions may carry simple HTML; headers show plain text.
String _plain(String html) => html.replaceAll(RegExp(r'<[^>]*>'), ' ').replaceAll('&amp;', '&').replaceAll('&nbsp;', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
