// catalog.browser — the category / search listing system block: search with suggestions + recent searches, sort,
// facet filters, grid/list toggle, infinite scroll, pull to refresh, empty and error states.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/json.dart';
import '../../../core/models/catalog.dart';
import '../../../core/providers.dart';
import '../../../core/repositories.dart';
import '../../../engine/contracts.dart';
import '../catalog_strings.dart';
import '../state/actions.dart';
import '../state/browser_query.dart';
import '../widgets/kit.dart';
import 'browser_sheets.dart';
import 'product_card.dart';
import '../../../engine/app_icons.dart';

Widget buildCatalogBrowser(BuildContext context, NodeContext n) => n.styled(CatalogBrowser(n: n));

class CatalogBrowser extends ConsumerStatefulWidget {
  const CatalogBrowser({super.key, required this.n, this.perPage = 20, this.debounce = const Duration(milliseconds: 300)});
  final NodeContext n;
  final int perPage;
  final Duration debounce;
  @override
  ConsumerState<CatalogBrowser> createState() => CatalogBrowserState();
}

class CatalogBrowserState extends ConsumerState<CatalogBrowser> {
  NodeContext get n => widget.n;

  // query
  String _search = '';
  int? _baseCategory;
  CatalogFilters _filters = const CatalogFilters();
  SortOption _sort = SortOption.relevance;
  bool _grid = true;

  // results
  final List<Product> _items = [];
  int _page = 0;
  int _totalPages = 1;
  int _total = 0;
  bool _loading = false;
  bool _loadingMore = false;
  Object? _error;
  Object? _moreError;
  Facets _facets = Facets.empty;
  PriceBounds? _bounds;
  int _seq = 0;
  bool _trackSearch = false;

  // search box
  final _text = TextEditingController();
  final _focus = FocusNode();
  Timer? _debounce;
  int _suggestSeq = 0;
  SearchSuggestions? _suggestions;
  bool _suggesting = false;
  List<String> _recent = const [];

  // scrolling
  final _own = ScrollController();
  ScrollPosition? _ancestor;

  /// Last query sent (tests).
  ProductQuery? lastQuery;

  bool get _isSearch => n.screenKind == 'search';
  bool get _hasMore => _page < _totalPages;

  (int?, String) _params() {
    final id = intOrNull(n.scope('params.id')) ?? (_isSearch ? null : n.categoryScope?.id);
    return (id != null && id > 0 ? id : null, str(n.scope('params.q')).trim());
  }

  @override
  void initState() {
    super.initState();
    final (id, q) = _params();
    _baseCategory = id;
    _search = q;
    _text.text = q;
    _focus.addListener(() => setState(() {}));
    _own.addListener(() => _onScroll(_own.position));
    if (n.flag('recentSearches', fallback: true)) {
      ref.read(recentSearchesProvider).load().then((v) {
        if (mounted) setState(() => _recent = v);
      });
    }
    _reload(clear: true);
  }

  @override
  void didUpdateWidget(CatalogBrowser oldWidget) {
    super.didUpdateWidget(oldWidget);
    final (id, q) = _params();
    if (id != _baseCategory || (q.isNotEmpty && q != _search)) {
      _baseCategory = id;
      _search = q;
      _text.text = q;
      _filters = const CatalogFilters();
      _bounds = null;
      _reload(clear: true);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final pos = Scrollable.maybeOf(context, axis: Axis.vertical)?.position;
    if (pos != _ancestor) {
      _ancestor?.removeListener(_onAncestorScroll);
      _ancestor = pos;
      _ancestor?.addListener(_onAncestorScroll);
    }
  }

  @override
  void dispose() {
    _ancestor?.removeListener(_onAncestorScroll);
    _debounce?.cancel();
    _text.dispose();
    _focus.dispose();
    _own.dispose();
    super.dispose();
  }

  void _onAncestorScroll() {
    final p = _ancestor;
    if (p != null) _onScroll(p);
  }

  void _onScroll(ScrollPosition p) {
    if (!p.hasContentDimensions) return;
    if (p.extentAfter < 900) _loadMore();
  }

  ProductQuery _query(int page) => buildProductQuery(search: _search, baseCategory: _baseCategory, filters: _filters, sort: _sort, page: page, perPage: widget.perPage, facets: page == 1);

  Future<void> _reload({bool clear = false}) async {
    final seq = ++_seq;
    setState(() {
      _loading = true;
      _error = null;
      _moreError = null;
      _loadingMore = false;
      if (clear) _items.clear();
    });
    final q = _query(1);
    lastQuery = q;
    try {
      final res = await ref.read(catalogRepositoryProvider).products(q);
      if (!mounted || seq != _seq) return;
      final facets = res.extra['facets'] != null ? Facets.fromJson(res.extra['facets']) : _facets;
      setState(() {
        _items
          ..clear()
          ..addAll(res.items);
        _page = res.page < 1 ? 1 : res.page;
        _totalPages = res.totalPages;
        _total = res.total;
        _facets = facets;
        _bounds ??= facets.price;
        _loading = false;
      });
      if (_trackSearch) {
        _trackSearch = false;
        n.track('search', props: {'query': _search, 'results': res.total});
      }
      WidgetsBinding.instance.addPostFrameCallback((_) => _fillViewport());
    } catch (e) {
      if (!mounted || seq != _seq) return;
      setState(() {
        _loading = false;
        _error = e;
      });
    }
  }

  /// Short first pages do not scroll: keep loading until the viewport is filled.
  void _fillViewport() {
    if (!mounted) return;
    final p = _own.hasClients ? _own.position : _ancestor;
    if (p != null && p.hasContentDimensions) _onScroll(p);
  }

  Future<void> _loadMore() async {
    if (_loading || _loadingMore || !_hasMore || _moreError != null || _items.isEmpty) return;
    final seq = _seq;
    setState(() => _loadingMore = true);
    final q = _query(_page + 1);
    lastQuery = q;
    try {
      final res = await ref.read(catalogRepositoryProvider).products(q);
      if (!mounted || seq != _seq) return;
      setState(() {
        final ids = _items.map((p) => p.id).toSet();
        _items.addAll(res.items.where((p) => !ids.contains(p.id)));
        _page = res.page <= _page ? _page + 1 : res.page;
        _totalPages = res.totalPages;
        _total = res.total;
        _loadingMore = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) => _fillViewport());
    } catch (e) {
      if (!mounted || seq != _seq) return;
      setState(() {
        _loadingMore = false;
        _moreError = e;
      });
    }
  }

  void _retryMore() {
    setState(() => _moreError = null);
    _loadMore();
  }

  Future<void> _refresh() => _reload();

  // ---------------------------------------------------------------------------------------------- search box
  void _onChanged(String v) {
    _debounce?.cancel();
    final q = v.trim();
    if (q.isEmpty || !n.flag('suggestions', fallback: true)) {
      setState(() {
        _suggestions = null;
        _suggesting = false;
      });
      return;
    }
    _debounce = Timer(widget.debounce, () => _suggest(q));
  }

  Future<void> _suggest(String q) async {
    final seq = ++_suggestSeq;
    setState(() => _suggesting = true);
    try {
      final s = await ref.read(catalogRepositoryProvider).suggest(q);
      if (!mounted || seq != _suggestSeq) return;
      setState(() {
        _suggestions = s;
        _suggesting = false;
      });
    } catch (_) {
      if (!mounted || seq != _suggestSeq) return;
      setState(() {
        _suggestions = null;
        _suggesting = false;
      });
    }
  }

  Future<void> submit(String raw) async {
    final q = raw.trim();
    _debounce?.cancel();
    _focus.unfocus();
    _text.text = q;
    _search = q;
    _bounds = null;
    _filters = const CatalogFilters();
    _trackSearch = q.isNotEmpty;
    if (q.isNotEmpty && n.flag('recentSearches', fallback: true)) {
      ref.read(recentSearchesProvider).add(q).then((v) {
        if (mounted) setState(() => _recent = v);
      });
    }
    await _reload(clear: true);
  }

  Future<void> _clearRecent() async {
    await ref.read(recentSearchesProvider).clear();
    if (mounted) setState(() => _recent = const []);
  }

  // ---------------------------------------------------------------------------------------------- sheets
  Future<void> _openSort() async {
    final picked = await showModalBottomSheet<SortOption>(
      context: context,
      useSafeArea: true,
      backgroundColor: context.tokens.background,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadiusDirectional.vertical(top: Radius.circular(20))),
      builder: (_) => SortSheet(current: _sort, includeRelevance: true),
    );
    if (picked == null || picked == _sort || !mounted) return;
    _sort = picked;
    _reload(clear: true);
  }

  Future<void> _openFilters() async {
    final picked = await showModalBottomSheet<CatalogFilters>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: context.tokens.background,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadiusDirectional.vertical(top: Radius.circular(20))),
      builder: (_) => FilterSheet(initial: _filters, facets: _facets, bounds: _bounds, baseCategory: _baseCategory, currency: currencyOf(n)),
    );
    if (picked == null || !mounted) return;
    applyFilters(picked);
  }

  void applyFilters(CatalogFilters f) {
    _filters = f;
    _reload(clear: true);
  }

  // ---------------------------------------------------------------------------------------------- build
  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final width = c.hasBoundedWidth ? c.maxWidth : MediaQuery.sizeOf(context).width;
      final propCols = n.number('columns', fallback: 2).toInt().clamp(1, 6);
      final cols = _grid ? math.max(propCols, (width / 220).floor()).clamp(1, 6) : (width >= 700 ? 2 : 1);
      final gap = n.number('gap', fallback: 12).toDouble().clamp(0, 48).toDouble();
      final header = _header(context);
      final panel = _focus.hasFocus ? _searchPanel(context) : null;
      final rowCount = panel != null ? 0 : _rowCount(cols);
      Widget row(int i) => _row(context, i, cols, gap);

      if (c.hasBoundedHeight && _ancestor == null) {
        return RefreshIndicator(
          onRefresh: _refresh,
          color: context.tokens.primary,
          child: CustomScrollView(
            controller: _own,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverToBoxAdapter(child: header),
              if (panel != null) SliverToBoxAdapter(child: panel) else SliverList(delegate: SliverChildBuilderDelegate((context, i) => row(i), childCount: rowCount)),
            ],
          ),
        );
      }
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        header,
        if (panel != null) panel else for (var i = 0; i < rowCount; i++) row(i),
      ]);
    });
  }

  Widget _header(BuildContext context) {
    final t = context.tokens;
    final children = <Widget>[];
    if (_isSearch) children.add(_searchField(context));
    final showFilters = n.flag('filters', fallback: true);
    final showSort = n.flag('sort', fallback: true);
    final showToggle = n.flag('layoutToggle', fallback: true);
    if (!_focus.hasFocus) {
      final pills = [
        if (showFilters)
          _ToolbarPill(
            icon: AppIcons.tuneRounded,
            label: ct(context, 'filter'),
            badge: _filters.count,
            semanticLabel: _filters.count > 0 ? '${ct(context, 'filter')}, ${cn(context, 'activeFilters', _filters.count)}' : null,
            onTap: _openFilters,
          ),
        if (showSort) _ToolbarPill(icon: AppIcons.swapVertRounded, label: _sort == SortOption.relevance ? ct(context, 'sort') : ct(context, _sort.labelKey), onTap: _openSort),
      ];
      children.add(Row(children: [
        if (pills.isNotEmpty) ...[
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [for (var i = 0; i < pills.length; i++) ...[if (i > 0) const SizedBox(width: 8), pills[i]]]),
            ),
          ),
          const SizedBox(width: 8),
        ],
        // natural width, capped so the filter/sort pills keep most of the row
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.28),
          child: Text(
            _loading && _items.isEmpty ? '' : cn(context, 'productsCount', _total),
            textAlign: TextAlign.end,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: t.text('caption').copyWith(color: t.textMuted),
          ),
        ),
        if (showToggle) ...[
          const SizedBox(width: 4),
          RoundIconButton(
            icon: _grid ? AppIcons.viewListRounded : AppIcons.gridViewRounded,
            label: ct(context, _grid ? 'listView' : 'gridView'),
            size: 20,
            onTap: () => setState(() => _grid = !_grid),
          ),
        ],
      ]));
      if (!_filters.isEmpty) children.add(_activeChips(context));
    }
    return Padding(
      padding: const EdgeInsetsDirectional.only(bottom: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        for (var i = 0; i < children.length; i++) ...[if (i > 0) const SizedBox(height: 10), children[i]],
      ]),
    );
  }

  Widget _searchField(BuildContext context) {
    final t = context.tokens;
    return TextField(
      controller: _text,
      focusNode: _focus,
      textInputAction: TextInputAction.search,
      onChanged: (v) {
        setState(() {});
        _onChanged(v);
      },
      onSubmitted: submit,
      style: t.text('body').copyWith(color: t.textColor),
      decoration: InputDecoration(
        hintText: ct(context, 'searchHint'),
        hintStyle: t.text('body').copyWith(color: t.textMuted),
        filled: true,
        fillColor: t.surfaceAlt,
        contentPadding: const EdgeInsetsDirectional.symmetric(horizontal: 16, vertical: 12),
        prefixIcon: AppIcon(AppIcons.searchRounded, color: t.textMuted),
        suffixIcon: _text.text.isEmpty
            ? null
            : IconButton(
                tooltip: ct(context, 'clearSearch'),
                icon: AppIcon(AppIcons.closeRounded, color: t.textMuted),
                onPressed: () {
                  _text.clear();
                  _onChanged('');
                  _focus.requestFocus();
                },
              ),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(999), borderSide: BorderSide.none),
      ),
    );
  }

  Widget? _searchPanel(BuildContext context) {
    final t = context.tokens;
    final q = _text.text.trim();
    final tiles = <Widget>[];
    if (q.isEmpty) {
      if (!n.flag('recentSearches', fallback: true) || _recent.isEmpty) return null;
      tiles.add(Row(children: [
        Expanded(child: BlockHeading(ct(context, 'recentSearches'), variant: 'label')),
        TextButton(onPressed: _clearRecent, style: TextButton.styleFrom(minimumSize: const Size(kTap, kTap), foregroundColor: t.primary), child: Text(ct(context, 'clear'))),
      ]));
      for (final r in _recent) {
        tiles.add(_PanelTile(icon: AppIcons.historyRounded, label: r, onTap: () => submit(r)));
      }
    } else {
      tiles.add(_PanelTile(icon: AppIcons.searchRounded, label: ct(context, 'searchFor', args: {'q': q}), onTap: () => submit(q), strong: true));
      if (_suggesting && _suggestions == null) tiles.add(const Padding(padding: EdgeInsetsDirectional.symmetric(vertical: 8), child: Pulse(child: SkeletonBox(height: 40, radius: 8))));
      final s = _suggestions;
      if (s != null) {
        for (final term in s.terms) {
          if (term.toLowerCase() != q.toLowerCase()) tiles.add(_PanelTile(icon: AppIcons.northWestRounded, label: term, onTap: () => submit(term)));
        }
        if (s.categories.isNotEmpty) {
          tiles.add(Padding(padding: const EdgeInsetsDirectional.only(top: 8), child: BlockHeading(ct(context, 'categoriesHeading'), variant: 'label')));
          for (final c in s.categories) {
            tiles.add(_PanelTile(icon: AppIcons.categoryOutlined, label: c.name, onTap: () => context.nav.openCategory(c.id)));
          }
        }
        if (s.products.isNotEmpty) {
          tiles.add(Padding(padding: const EdgeInsetsDirectional.only(top: 8), child: BlockHeading(ct(context, 'products'), variant: 'label')));
          for (final p in s.products) {
            tiles.add(InkWell(
              onTap: () => context.nav.openProduct(p.id),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 56),
                child: Row(children: [
                  SizedBox(width: 44, child: CatalogImage(img: p.image, aspect: 1, radius: 8, iconSize: 16, semanticLabel: p.name)),
                  const SizedBox(width: 12),
                  Expanded(child: Text(p.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.text('body').copyWith(color: t.textColor))),
                  const SizedBox(width: 8),
                  PriceView(price: p.price, size: 'sm', showRegular: false),
                ]),
              ),
            ));
          }
        }
      }
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: tiles);
  }

  Widget _activeChips(BuildContext context) {
    final chips = <Widget>[
      TextButton(
        onPressed: () => applyFilters(const CatalogFilters()),
        style: TextButton.styleFrom(minimumSize: const Size(kTap, kTap), foregroundColor: context.tokens.primary),
        child: Text(ct(context, 'clearAll')),
      ),
    ];
    void add(String label, CatalogFilters next) => chips.add(Padding(
          padding: const EdgeInsetsDirectional.only(end: 8),
          child: PillChip(
            label: label,
            selected: true,
            semanticLabel: ct(context, 'removeFilter', args: {'name': label}),
            trailing: AppIcon(AppIcons.closeRounded, size: 16, color: context.tokens.primary),
            onTap: () => applyFilters(next),
          ),
        ));
    for (final id in _filters.categories) {
      final name = _facets.categories.where((c) => c.id == id).map((c) => c.name).firstOrNull ?? '#$id';
      add(name, _filters.toggleCategory(id));
    }
    for (final e in _filters.attributes.entries) {
      final group = _facets.attributes.where((a) => a.taxonomy == e.key).firstOrNull;
      for (final slug in e.value) {
        add(group?.terms.where((t) => t.slug == slug).map((t) => t.name).firstOrNull ?? slug, _filters.toggleAttribute(e.key, slug));
      }
    }
    if (_filters.hasPrice) add(priceLabel(currencyOf(n), _filters.minPrice ?? _bounds?.min ?? 0, _filters.maxPrice ?? _bounds?.max ?? 0), _filters.copyWith(clearPrice: true));
    if (_filters.onSale) add(ct(context, 'onSale'), _filters.copyWith(onSale: false));
    if (_filters.inStock) add(ct(context, 'inStockOnly'), _filters.copyWith(inStock: false));
    if (_filters.rating != null) add(ct(context, 'ratingUp', args: {'n': _filters.rating}), _filters.copyWith(clearRating: true));
    return SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: chips));
  }

  // ---------------------------------------------------------------------------------------------- results
  int _rowCount(int cols) {
    if (_items.isEmpty) {
      if (_loading) return 3;
      return 1; // empty or error state
    }
    var rows = (_items.length / cols).ceil();
    if (_loadingMore || _moreError != null) rows++;
    return rows;
  }

  Widget _row(BuildContext context, int i, int cols, double gap) {
    if (_items.isEmpty) {
      if (_loading) return _skeletonRow(cols, gap);
      if (_error != null) return _errorState(context);
      return _emptyState(context);
    }
    final start = i * cols;
    if (start >= _items.length) {
      if (_moreError != null) return ErrorRow(message: errorText(context, _moreError!), onRetry: _retryMore);
      return _skeletonRow(cols, gap);
    }
    return Padding(
      padding: EdgeInsetsDirectional.only(bottom: gap),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (var c = 0; c < cols; c++) ...[
          if (c > 0) SizedBox(width: gap),
          Expanded(child: start + c < _items.length ? _item(context, start + c) : const SizedBox.shrink()),
        ],
      ]),
    );
  }

  Widget _item(BuildContext context, int index) {
    final p = _items[index];
    final template = n.node.slots['item'];
    // list view: a plain product.card template is drawn as a horizontal card (keeping its show* flags); a custom
    // template is the designer's own layout and is used as is
    final plainCard = template != null && template.length == 1 && template.first.type == 'product.card' ? template.first : null;
    if (!_grid && (template == null || template.isEmpty || plainCard != null)) {
      final pr = plainCard?.props ?? const <String, dynamic>{};
      return ProductCardView(
        key: ValueKey('p${p.id}'),
        product: p,
        config: CardConfig(
          variant: 'horizontal',
          showRating: boolOf(pr['showRating'], true),
          showBadges: boolOf(pr['showBadges'], true),
          showWishlist: boolOf(pr['showWishlist'], true),
          showQuickAdd: boolOf(pr['showQuickAdd'], true),
          showCategory: boolOf(pr['showCategory']),
        ),
        n: n,
        onTap: () => context.nav.openProduct(p.id),
      );
    }
    if (template != null && template.isNotEmpty) {
      final built = n.slot('item', scope: {'item': p.raw, 'index': index});
      if (built.length == 1) return built.first;
      if (built.isNotEmpty) return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: built);
    }
    return ProductCardView(
      key: ValueKey('p${p.id}'),
      product: p,
      config: CardConfig(variant: _grid ? 'vertical' : 'horizontal'),
      n: n,
      onTap: () => context.nav.openProduct(p.id),
    );
  }

  Widget _skeletonRow(int cols, double gap) => Padding(
        padding: EdgeInsetsDirectional.only(bottom: gap),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (var c = 0; c < cols; c++) ...[if (c > 0) SizedBox(width: gap), Expanded(child: ProductCardSkeleton(horizontal: !_grid))],
        ]),
      );

  Widget _errorState(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsetsDirectional.symmetric(vertical: 40, horizontal: 16),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        AppIcon(AppIcons.cloudOffRounded, size: 48, color: t.textMuted),
        const SizedBox(height: 12),
        Text(errorText(context, _error!), textAlign: TextAlign.center, style: t.text('body').copyWith(color: t.textColor)),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: () => _reload(clear: true),
          style: FilledButton.styleFrom(minimumSize: const Size(120, kTap), backgroundColor: t.primary, foregroundColor: t.onPrimary),
          child: Text(ct(context, 'retry')),
        ),
      ]),
    );
  }

  Widget _emptyState(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsetsDirectional.symmetric(vertical: 40, horizontal: 16),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        AppIcon(AppIcons.searchOffRounded, size: 48, color: t.textMuted),
        const SizedBox(height: 12),
        Text(ct(context, 'noResults'), textAlign: TextAlign.center, style: t.text('subtitle').copyWith(color: t.textColor)),
        const SizedBox(height: 4),
        Text(ct(context, 'noResultsHint'), textAlign: TextAlign.center, style: t.text('bodySmall').copyWith(color: t.textMuted)),
        if (!_filters.isEmpty) ...[
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: () => applyFilters(const CatalogFilters()),
            style: OutlinedButton.styleFrom(minimumSize: const Size(kTap, kTap), foregroundColor: t.primary, side: BorderSide(color: t.primary)),
            child: Text(ct(context, 'clearFilters')),
          ),
        ],
      ]),
    );
  }
}

class _ToolbarPill extends StatelessWidget {
  const _ToolbarPill({required this.icon, required this.label, required this.onTap, this.badge = 0, this.semanticLabel});
  final NamedIcon icon;
  final String label;
  final VoidCallback onTap;
  final int badge;
  final String? semanticLabel;
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return PillChip(
      label: label,
      semanticLabel: semanticLabel,
      onTap: onTap,
      selected: badge > 0,
      leading: AppIcon(icon, size: 18, color: badge > 0 ? t.primary : t.textColor),
      trailing: badge > 0
          ? DecoratedBox(
              decoration: BoxDecoration(color: t.primary, shape: BoxShape.circle),
              child: SizedBox(width: 20, height: 20, child: Center(child: Text('$badge', style: t.text('caption').copyWith(color: t.onPrimary, fontWeight: FontWeight.w700)))),
            )
          : null,
    );
  }
}

class _PanelTile extends StatelessWidget {
  const _PanelTile({required this.icon, required this.label, required this.onTap, this.strong = false});
  final NamedIcon icon;
  final String label;
  final VoidCallback onTap;
  final bool strong;
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: kTap + 4),
        child: Row(children: [
          AppIcon(icon, size: 20, color: t.textMuted),
          const SizedBox(width: 12),
          Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.text('body').copyWith(color: t.textColor, fontWeight: strong ? FontWeight.w600 : null))),
        ]),
      ),
    );
  }
}
