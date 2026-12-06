// Sort and filter bottom sheets of catalog.browser.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/features.dart';
import '../../../core/models/common.dart';
import '../../../engine/contracts.dart';
import '../catalog_strings.dart';
import '../state/browser_query.dart';
import '../widgets/kit.dart';
import '../../../engine/app_icons.dart';

/// "$10 – $50" from MAJOR units (filter values) using the store currency.
String priceLabel(CurrencyInfo c, double min, double max) {
  final f = math.pow(10, c.decimals);
  String fmt(double v) => c.format((v * f).round());
  return '${fmt(min)} – ${fmt(max)}';
}

class SortSheet extends StatelessWidget {
  const SortSheet({super.key, required this.current, this.includeRelevance = true});
  final SortOption current;
  final bool includeRelevance;
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    // sorting by rating needs the reviews switch (App settings > Features)
    final reviews = featureOn(context, 'reviews') || current == SortOption.rating;
    return SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(padding: const EdgeInsetsDirectional.fromSTEB(20, 16, 20, 8), child: BlockHeading(ct(context, 'sortBy'), variant: 'title')),
        for (final o in SortOption.values)
          if ((includeRelevance || o != SortOption.relevance) && (o != SortOption.rating || reviews))
            Semantics(
              selected: o == current,
              child: ListTile(
                minTileHeight: 48,
                contentPadding: const EdgeInsetsDirectional.symmetric(horizontal: 20),
                title: Text(ct(context, o.labelKey), style: t.text('body').copyWith(color: o == current ? t.primary : t.textColor, fontWeight: o == current ? FontWeight.w600 : null)),
                trailing: o == current ? AppIcon(AppIcons.checkRounded, color: t.primary) : null,
                onTap: () => Navigator.of(context).pop(o),
              ),
            ),
        const SizedBox(height: 8),
      ]),
    );
  }
}

class FilterSheet extends StatefulWidget {
  const FilterSheet({super.key, required this.initial, required this.facets, this.bounds, this.baseCategory, this.currency = const CurrencyInfo()});
  final CatalogFilters initial;
  final Facets facets;
  final PriceBounds? bounds;
  final int? baseCategory;
  final CurrencyInfo currency;
  @override
  State<FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<FilterSheet> {
  late CatalogFilters _f = widget.initial;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final facets = widget.facets;
    final cats = [for (final c in facets.categories) if (c.id != widget.baseCategory && (c.count > 0 || _f.categories.contains(c.id))) c];
    final sections = <Widget>[];
    Widget section(String title, Widget body) => Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [BlockHeading(title, variant: 'subtitle'), const SizedBox(height: 8), body]);

    if (cats.isNotEmpty) {
      sections.add(section(
        ct(context, 'categories'),
        Wrap(spacing: 8, runSpacing: 4, children: [
          for (final c in cats) PillChip(label: '${c.name} (${c.count})', selected: _f.categories.contains(c.id), onTap: () => setState(() => _f = _f.toggleCategory(c.id))),
        ]),
      ));
    }
    for (final a in facets.attributes) {
      if (a.terms.isEmpty) continue;
      final picked = _f.attributes[a.taxonomy] ?? const <String>{};
      sections.add(section(
        a.name,
        Wrap(spacing: 8, runSpacing: 4, children: [
          for (final term in a.terms)
            PillChip(
              label: '${term.name} (${term.count})',
              selected: picked.contains(term.slug),
              leading: term.color == null
                  ? null
                  : DecoratedBox(decoration: BoxDecoration(color: t.color(term.color, fallback: t.surfaceAlt), shape: BoxShape.circle, border: Border.all(color: t.border)), child: const SizedBox(width: 16, height: 16)),
              onTap: () => setState(() => _f = _f.toggleAttribute(a.taxonomy, term.slug)),
            ),
        ]),
      ));
    }
    final b = widget.bounds;
    if (b != null) {
      final lo = (_f.minPrice ?? b.min).clamp(b.min, b.max).toDouble();
      final hi = (_f.maxPrice ?? b.max).clamp(lo, b.max).toDouble();
      final span = b.max - b.min;
      sections.add(section(
        ct(context, 'price'),
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Text(priceLabel(widget.currency, lo, hi), style: t.text('body').copyWith(color: t.textColor, fontWeight: FontWeight.w600)),
          RangeSlider(
            values: RangeValues(lo, hi),
            min: b.min,
            max: b.max,
            divisions: span >= 1 ? math.min(100, span.round()) : null,
            activeColor: t.primary,
            inactiveColor: t.surfaceAlt,
            labels: RangeLabels(priceLabel(widget.currency, lo, lo).split(' – ').first, priceLabel(widget.currency, hi, hi).split(' – ').first),
            onChanged: (v) => setState(() {
              final full = v.start <= b.min && v.end >= b.max;
              _f = full ? _f.copyWith(clearPrice: true) : _f.copyWith(clearPrice: true).copyWith(minPrice: v.start.roundToDouble(), maxPrice: v.end.roundToDouble());
            }),
          ),
        ]),
      ));
    }
    sections.add(Column(mainAxisSize: MainAxisSize.min, children: [
      SwitchListTile.adaptive(
        contentPadding: EdgeInsetsDirectional.zero,
        activeTrackColor: t.primary,
        title: Text(facets.onSale > 0 ? '${ct(context, 'onSale')} (${facets.onSale})' : ct(context, 'onSale'), style: t.text('body').copyWith(color: t.textColor)),
        value: _f.onSale,
        onChanged: (v) => setState(() => _f = _f.copyWith(onSale: v)),
      ),
      SwitchListTile.adaptive(
        contentPadding: EdgeInsetsDirectional.zero,
        activeTrackColor: t.primary,
        title: Text(ct(context, 'inStockOnly'), style: t.text('body').copyWith(color: t.textColor)),
        value: _f.inStock,
        onChanged: (v) => setState(() => _f = _f.copyWith(inStock: v)),
      ),
    ]));
    final ratings = facets.ratings.isEmpty ? [4, 3, 2] : [for (final (r, c) in facets.ratings) if (r >= 2 && r <= 4 && c > 0) r];
    ratings.sort((a, b) => b.compareTo(a));
    if (ratings.isNotEmpty && featureOn(context, 'reviews')) {
      sections.add(section(
        ct(context, 'minRating'),
        Wrap(spacing: 8, runSpacing: 4, children: [
          PillChip(label: ct(context, 'any'), selected: _f.rating == null, onTap: () => setState(() => _f = _f.copyWith(clearRating: true))),
          for (final r in ratings)
            PillChip(label: ct(context, 'ratingUp', args: {'n': r}), selected: _f.rating == r, onTap: () => setState(() => _f = _f.copyWith(rating: r))),
        ]),
      ));
    }

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      builder: (context, scroll) => Column(children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(20, 12, 8, 4),
          child: Row(children: [
            Expanded(child: BlockHeading(ct(context, 'filters'), variant: 'title')),
            RoundIconButton(icon: AppIcons.closeRounded, label: ct(context, 'close'), background: t.background, onTap: () => Navigator.of(context).pop()),
          ]),
        ),
        Expanded(
          child: ListView.separated(
            controller: scroll,
            padding: const EdgeInsetsDirectional.fromSTEB(20, 8, 20, 20),
            itemCount: sections.length,
            separatorBuilder: (_, _) => Divider(height: 28, color: t.border),
            itemBuilder: (_, i) => sections[i],
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(color: t.background, border: Border(top: BorderSide(color: t.border))),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(20, 10, 20, 10),
              child: Row(children: [
                TextButton(
                  onPressed: _f.isEmpty ? null : () => setState(() => _f = const CatalogFilters()),
                  style: TextButton.styleFrom(minimumSize: const Size(kTap, kTap), foregroundColor: t.primary),
                  child: Text(ct(context, 'clearAll')),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: () => Navigator.of(context).pop(_f),
                    style: FilledButton.styleFrom(minimumSize: const Size(kTap, kTap + 4), backgroundColor: t.primary, foregroundColor: t.onPrimary, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(t.buttonRadius))),
                    child: Text(_f.count > 0 ? '${ct(context, 'showResults')} (${_f.count})' : ct(context, 'showResults')),
                  ),
                ),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}
