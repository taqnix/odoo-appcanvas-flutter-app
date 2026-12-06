// Repeaters and data blocks (designer/src/canvas/renderer/commerce.tsx + layout.tsx): product.list, category.list,
// review.list, post.list (item template slot per row with scope {item,index}, `empty` slot, maxItems, load more,
// skeletons), menu.list, data.scope, experiment, experiment.variant.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/features.dart';
import '../../core/json.dart';
import '../../core/providers.dart';
import '../../core/strings.dart';
import '../contracts.dart';
import '../data/data_layer.dart';
import '../expr/expr.dart';
import '../render/engine_scope.dart';
import '../render/layout_parent.dart';
import '../render/node_view.dart';
import '../runtime/engine_state.dart';
import '../screen/sticky.dart' show StickyBlocker;
import '../strings.dart';
import 'kit.dart';
import 'layout.dart';
import 'menu_list.dart';
import '../app_icons.dart';

/// Resolves a node's `source` prop into a request (bindings substituted, recent/wishlist resolved locally).
DataSpec? sourceSpec(NodeContextImpl n, WidgetRef ref, {int? perPage, String prop = 'source'}) {
  var resolved = resolveDeep(n.raw(prop), n.vars, n.engine.options);
  // category.groups / category.panes: the request also asks for the children of every term (docs/CATEGORY_LAYOUTS.md)
  if (prop == 'source') resolved = categoryLayoutSource(n.node.type, n.props, resolved);
  List<int> recent = const [];
  Set<int> wish = const {};
  var loggedIn = false;
  List<int> cartIds = const [];
  final query = resolved is Map ? asMap(resolved['query']) : const <String, dynamic>{};
  try {
    if (boolOf(query['recent'])) recent = ref.watch(recentlyViewedProvider);
    // wishlist switched off: the "wishlist" source is an empty list for everyone (never the account's server list)
    if (boolOf(query['wishlist']) && ref.watch(appFeaturesProvider).wishlist) {
      loggedIn = ref.watch(authProvider).isLoggedIn;
      if (!loggedIn) wish = ref.watch(wishlistProvider).ids;
    }
    if (boolOf(query['crossSells'])) cartIds = [for (final i in ref.watch(cartProvider).valueOrNull?.items ?? const []) i.productId];
  } catch (_) {
    // providers unavailable: resolve to nothing
  }
  return specFromSource(
    resolved,
    perPage: perPage,
    productId: intOrNull(n.engine.product?['id']),
    cartProductIds: cartIds,
    recentIds: recent,
    wishlistIds: wish,
    loggedIn: loggedIn,
  );
}

/// Rebuilds when the screen's data controller delivers results.
class DataView extends StatelessWidget {
  const DataView({super.key, required this.controller, required this.spec, required this.builder});
  final DataController? controller;
  final DataSpec? spec;
  final Widget Function(BuildContext context, DataState state) builder;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final s = spec;
    if (c == null || s == null) return builder(context, DataState.empty);
    return ListenableBuilder(listenable: c, builder: (context, _) => builder(context, c.stateOf(s)));
  }
}

/// Error row with retry (a failed block degrades, never throws).
class DataErrorRow extends StatelessWidget {
  const DataErrorRow({super.key, required this.onRetry});
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        spacing: 8,
        children: [
          AppIcon(AppIcons.cloudOff, size: 18, color: t.textMuted),
          Expanded(child: Text(tr(context, kEngineStrings, 'loadError'), style: t.text('bodySmall').copyWith(color: t.textMuted))),
          TextButton(onPressed: onRetry, child: Text(tr(context, kEngineStrings, 'retry'))),
        ],
      ),
    );
  }
}

class OfflinePill extends StatelessWidget {
  const OfflinePill({super.key});
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: DecoratedBox(
        decoration: BoxDecoration(color: t.surfaceAlt, borderRadius: BorderRadius.circular(999)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
          child: Row(mainAxisSize: MainAxisSize.min, spacing: 4, children: [
            AppIcon(AppIcons.cloudOff, size: 13, color: t.textMuted),
            Text(tr(context, kEngineStrings, 'offline'), style: t.text('caption').copyWith(color: t.textMuted)),
          ]),
        ),
      ),
    );
  }
}

/// Calls [onVisible] when it scrolls within 400 px of the viewport (infinite lists).
class LoadMoreSentinel extends StatefulWidget {
  const LoadMoreSentinel({super.key, required this.onVisible, this.horizontal = false});
  final VoidCallback onVisible;
  final bool horizontal;
  @override
  State<LoadMoreSentinel> createState() => _LoadMoreSentinelState();
}

class _LoadMoreSentinelState extends State<LoadMoreSentinel> {
  ScrollPosition? _pos;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _pos?.removeListener(_check);
    _pos = Scrollable.maybeOf(context)?.position;
    _pos?.addListener(_check);
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  void _check() {
    if (!mounted) return;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached) return;
    final size = MediaQuery.sizeOf(context);
    final o = box.localToGlobal(Offset.zero);
    if (widget.horizontal ? o.dx < size.width + 400 : o.dy < size.height + 400) widget.onVisible();
  }

  @override
  void dispose() {
    _pos?.removeListener(_check);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox(width: 1, height: 1);
}

Widget _skeletonCard(bool horizontal) => horizontal
    ? const Row(spacing: 10, children: [
        Skeleton(width: 84, height: 84, radius: 10),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [Skeleton(width: 160), Skeleton(width: 80)])),
      ])
    : const Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, spacing: 8, children: [
        Skeleton(aspectRatio: 1, radius: 12),
        FractionallySizedBox(widthFactor: 0.85, child: Skeleton(height: 12)),
        FractionallySizedBox(widthFactor: 0.45, child: Skeleton(height: 12)),
      ]);

/// One repeater instance: the designer's item template, or the registry default card when the template is missing.
Widget itemTemplate(NodeContextImpl n, JsonMap item, int index, {String fallbackType = 'product.card', JsonMap fallbackProps = const {}, JsonMap extra = const {}}) {
  final scope = {'item': item, 'index': index, ...extra};
  var kids = n.slot('item', scope: scope);
  if ((n.node.slots['item'] ?? const []).isEmpty) {
    final ent = entityOf(item);
    kids = [
      n.engine.extend(
        key: ValueKey('${n.node.id}~$index'),
        extra: scope,
        product: n.node.type == 'product.list' ? item : ent.product,
        category: n.node.type == 'category.list' ? item : ent.category,
        child: NodeView(Node(id: '${n.node.id}~$fallbackType', type: fallbackType, props: fallbackProps), visibilityChecked: true),
      ),
    ];
  }
  if (kids.length == 1) return kids.first;
  return LayoutParent(axis: LayoutAxis.list, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: kids));
}

/// grid / list / carousel layout of N widgets.
Widget listLayout(String layout, List<Widget> items, {int columns = 2, double gap = 12, double itemWidth = 160, EdgeInsetsGeometry? padding}) {
  switch (layout) {
    case 'carousel':
      // `itemMaxWidth` = the cell width: the items sit in a SizedBox, so a block inside must not wrap itself in Flexible / Expanded (a
      // ParentDataWidget error, the item would not render in a release build): same rule as the `scroller` block
      return HScroll(gap: gap, padding: padding, itemMaxWidth: itemWidth, children: [for (final i in items) SizedBox(width: itemWidth, child: i)]);
    case 'list':
      return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, spacing: gap, children: items);
    default:
      return gridOf(items, columns: columns, gap: gap, rowGap: gap);
  }
}

Widget _emptySlot(NodeContextImpl n) {
  final kids = n.slot('empty');
  if (kids.isEmpty) return const SizedBox.shrink();
  return LayoutParent(axis: LayoutAxis.list, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: kids));
}

Widget _productList(BuildContext context, NodeContext n0) {
  final n = impl(n0);
  return Consumer(builder: (context, ref, _) {
    final maxItems = n.number('maxItems', fallback: 6).toInt().clamp(1, 48);
    final layout = n.option('layout', fallback: 'grid');
    final loadMore = n.option('loadMore', fallback: 'none');
    final perPage = perPageFor('product.list', n.props) ?? maxItems;
    final spec = sourceSpec(n, ref, perPage: perPage);
    final gap = n.space('gap') ?? 12;
    final cols = n.number('columns', fallback: 2).toInt().clamp(1, 6);
    final iw = n.number('itemWidth', fallback: 160).toDouble();
    final data = n.runtime?.data;
    final (style, pad) = layout == 'carousel' ? splitPadding(n) : (n.style, null);
    return n.styledWith(
      style,
      DataView(
        controller: data,
        spec: spec,
        builder: (context, st) {
          if (st.loading) {
            final count = layout == 'carousel' ? 3 : (perPage < cols * 2 ? perPage : cols * 2);
            return listLayout(layout, [for (var i = 0; i < count; i++) _skeletonCard(layout == 'list')], columns: cols, gap: gap, itemWidth: iw, padding: pad);
          }
          if (st.items.isEmpty) return st.error != null ? DataErrorRow(onRetry: () => data?.retry()) : ListContentReporter(id: n.node.id, empty: (n.node.slots['empty'] ?? const []).isEmpty, child: _emptySlot(n));
          final items = loadMore == 'none' && st.items.length > maxItems ? st.items.sublist(0, maxItems) : st.items;
          final cards = [
            for (final (i, it) in items.indexed) itemTemplate(n, it, i, fallbackProps: {'variant': layout == 'list' ? 'horizontal' : 'vertical'}),
            if (loadMore == 'infinite' && st.hasMore && layout == 'carousel') LoadMoreSentinel(horizontal: true, onVisible: () => data?.loadMore(spec!)),
          ];
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: gap,
            children: [
              if (st.offline) const OfflinePill(),
              listLayout(layout, cards, columns: cols, gap: gap, itemWidth: iw, padding: pad),
              if (st.loadingMore) const Center(child: Padding(padding: EdgeInsets.all(8), child: SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2)))),
              if (st.hasMore && !st.loadingMore && loadMore == 'button' && layout != 'carousel')
                Center(child: ThemedButton(label: tr(context, kEngineStrings, 'loadMore'), variant: 'outline', size: 'sm', onPressed: () => data?.loadMore(spec!))),
              if (st.hasMore && !st.loadingMore && loadMore == 'infinite' && layout != 'carousel') LoadMoreSentinel(onVisible: () => data?.loadMore(spec!)),
            ],
          );
        },
      ),
    );
  });
}

Widget _categoryList(BuildContext context, NodeContext n0) {
  final n = impl(n0);
  return Consumer(builder: (context, ref, _) {
    final layout = n.option('layout', fallback: 'circles');
    final spec = sourceSpec(n, ref, perPage: perPageFor('category.list', n.props));
    final gap = n.space('gap') ?? 12;
    final cols = n.number('columns', fallback: 4).toInt().clamp(1, 8);
    final scroll = n.flag('scrollable') || layout == 'chips';
    final double? cellW = switch (layout) { 'chips' => null, 'cards' => 140, 'circles' => 76, _ => 120 };
    final showCount = n.flag('showCount');
    final tileVariant = switch (layout) { 'chips' => 'chip', 'cards' || 'grid' => 'card', 'list' => 'card', _ => 'circle' };
    final data = n.runtime?.data;
    final padded = scroll && layout != 'list';
    final (style, pad) = padded ? splitPadding(n) : (n.style, null);
    Widget arrange(List<Widget> cells) {
      if (layout == 'list') return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: cells);
      if (scroll) return HScroll(gap: gap, padding: pad, itemMaxWidth: cellW, children: [for (final c in cells) cellW == null ? c : SizedBox(width: cellW, child: c)]);
      return gridOf(cells, columns: cols, gap: gap, rowGap: gap);
    }

    return n.styledWith(
      style,
      DataView(
        controller: data,
        spec: spec,
        builder: (context, st) {
          if (st.loading) {
            return arrange([
              for (var i = 0; i < 4; i++)
                // chips have no cell width: a column with a FractionallySizedBox label in the unbounded scroll row throws "forces an
                // infinite width", so the placeholder is a chip-shaped bar
                if (cellW == null)
                  const Skeleton(width: 84, height: 36, radius: 999)
                else
                  Column(mainAxisSize: MainAxisSize.min, spacing: 6, children: [
                    layout == 'circles' ? const Skeleton(width: 64, height: 64, radius: 999) : const Skeleton(height: 80, radius: 12),
                    const FractionallySizedBox(widthFactor: 0.7, child: Skeleton(height: 10)),
                  ]),
            ]);
          }
          if (st.items.isEmpty) return st.error != null ? DataErrorRow(onRetry: () => data?.retry()) : ListContentReporter(id: n.node.id, empty: true, child: const SizedBox.shrink());
          final list = arrange([
            for (final (i, it) in st.items.indexed)
              itemTemplate(n, it, i, fallbackType: 'category.tile', fallbackProps: {'variant': tileVariant}, extra: {r'$listShowCount': showCount}),
          ]);
          if (!st.offline) return list;
          return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 8, children: [
            Padding(padding: pad ?? EdgeInsets.zero, child: const OfflinePill()),
            list,
          ]);
        },
      ),
    );
  });
}

Widget _reviewFallback(BuildContext context, JsonMap r) {
  final t = context.tokens;
  return DecoratedBox(
    decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(12)),
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 4, children: [
        Row(spacing: 8, children: [
          Expanded(child: Text(str(r['author']), style: t.text('label').copyWith(color: t.textColor))),
          StarRating(value: dblOf(r['rating']), size: 12),
        ]),
        Text(str(r['content']), style: t.text('bodySmall').copyWith(color: t.textColor)),
      ]),
    ),
  );
}

Widget _reviewList(BuildContext context, NodeContext n0) {
  final n = impl(n0);
  return Consumer(builder: (context, ref, _) {
    final max = n.number('maxItems', fallback: 5).toInt().clamp(1, 30);
    final spec = sourceSpec(n, ref, perPage: perPageFor('review.list', n.props));
    final gap = n.space('gap') ?? 12;
    final data = n.runtime?.data;
    return n.styled(DataView(
      controller: data,
      spec: spec,
      builder: (context, st) {
        if (st.loading) return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, spacing: gap, children: const [Skeleton(height: 64, radius: 12), Skeleton(height: 64, radius: 12)]);
        if (st.items.isEmpty) return st.error != null ? DataErrorRow(onRetry: () => data?.retry()) : ListContentReporter(id: n.node.id, empty: true, child: const SizedBox.shrink());
        final hasTemplate = (n.node.slots['item'] ?? const []).isNotEmpty;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: gap,
          children: [for (final (i, it) in st.items.take(max).indexed) hasTemplate ? itemTemplate(n, it, i) : _reviewFallback(context, it)],
        );
      },
    ));
  });
}

Widget _postFallback(NodeContextImpl n, BuildContext context, JsonMap p) {
  final t = context.tokens;
  final img = n.imageOf(p['image']);
  return GestureDetector(
    onTap: str(p['link']).isEmpty ? null : () => n.run({'type': 'openUrl', 'url': str(p['link'])}),
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, spacing: 6, children: [
      if (img != null) ClipRRect(borderRadius: BorderRadius.circular(12), child: EngineAspectRatio(aspectRatio: 16 / 9, child: NetImage(image: img))),
      Text(toText(p['title']), maxLines: 2, overflow: TextOverflow.ellipsis, style: t.text('subtitle').copyWith(color: t.textColor)),
    ]),
  );
}

Widget _postList(BuildContext context, NodeContext n0) {
  final n = impl(n0);
  return Consumer(builder: (context, ref, _) {
    final spec = sourceSpec(n, ref, perPage: perPageFor('post.list', n.props));
    final layout = n.option('layout', fallback: 'list');
    final gap = n.space('gap') ?? 12;
    final iw = n.number('itemWidth', fallback: 240).toDouble();
    final data = n.runtime?.data;
    final hasTemplate = (n.node.slots['item'] ?? const []).isNotEmpty;
    final (style, pad) = layout == 'carousel' ? splitPadding(n) : (n.style, null);
    return n.styledWith(
      style,
      DataView(
        controller: data,
        spec: spec,
        builder: (context, st) {
          if (st.loading) return listLayout(layout, [for (var i = 0; i < 2; i++) const Skeleton(height: 120, radius: 12)], columns: 2, gap: gap, itemWidth: iw, padding: pad);
          if (st.items.isEmpty) return st.error != null ? DataErrorRow(onRetry: () => data?.retry()) : ListContentReporter(id: n.node.id, empty: true, child: const SizedBox.shrink());
          return listLayout(
            layout,
            [for (final (i, it) in st.items.indexed) hasTemplate ? itemTemplate(n, it, i) : _postFallback(n, context, it)],
            columns: 2,
            gap: gap,
            itemWidth: iw,
            padding: pad,
          );
        },
      ),
    );
  });
}

Widget _dataScope(BuildContext context, NodeContext n0) {
  final n = impl(n0);
  return Consumer(builder: (context, ref, _) {
    final source = asMap(n.raw('source'));
    final kind = str(source['kind']);
    final spec = sourceSpec(n, ref, perPage: perPageFor('data.scope', n.props));
    final alias = n.option('as', fallback: 'spot');
    final hide = n.flag('hideWhenEmpty', fallback: true);
    final entity = kind == 'single' ? str(asMap(source['query'])['entity'], 'product') : kind;
    return DataView(
      controller: n.runtime?.data,
      spec: spec,
      builder: (context, st) {
        final item = st.items.isEmpty ? null : st.items.first;
        if (st.loading) return n.styled(const Skeleton(height: 48, radius: 12));
        if (item == null && hide) return const SizedBox.shrink();
        return n.engine.extend(
          extra: {alias: item},
          product: entity == 'products' || entity == 'product' ? item : null,
          category: entity == 'terms' || entity == 'category' ? item : null,
          // a data scope is a repeater of one: `style.sticky` below it is not supported
          child: StickyBlocker(child: Builder(builder: (context) => n.styled(verticalFlex(NodeContextImpl(node: n.node, context: context, engine: EngineScope.of(context), parent: n.parent), gap: 8)))),
        );
      },
    );
  });
}

final Set<String> _exposed = {};

Widget _experiment(BuildContext context, NodeContext n0) {
  final n = impl(n0);
  return Consumer(builder: (context, ref, _) {
    final variants = n.visibleChildren();
    if (variants.isEmpty) return const SizedBox.shrink();
    final key = n.option('key', fallback: n.node.id);
    final labels = [for (final (i, v) in variants.indexed) str(v.props['label'], String.fromCharCode(65 + i))];
    final stored = ref.watch(engineStateProvider.select((s) => s.experiments[key]));
    var index = stored == null ? -1 : labels.indexOf(stored);
    if (index < 0) {
      String device;
      try {
        device = ref.read(apiClientProvider).deviceId;
      } catch (_) {
        device = 'anonymous';
      }
      index = pickVariant(device, key, [for (final v in variants) weightOf(v.props['weight'])]);
      final label = labels[index];
      WidgetsBinding.instance.addPostFrameCallback((_) => ref.read(engineStateProvider.notifier).assign(key, label));
    }
    final label = labels[index];
    if (_exposed.add(key)) n.track('experiment_exposure', props: {'key': key, 'variant': label});
    final chosen = variants[index];
    return n.styled(
      n.engine.extend(
        experiment: {'key': key, 'variant': label, 'goal': n.option('goal', fallback: 'tap')},
        child: LayoutParent(axis: LayoutAxis.v, child: EngineFlex(direction: Axis.vertical, mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [NodeView(chosen, key: ValueKey(chosen.id), visibilityChecked: true)])),
      ),
    );
  });
}

Widget _variant(BuildContext context, NodeContext n0) {
  final n = impl(n0);
  return n.styled(ConstrainedBox(constraints: const BoxConstraints(minHeight: 24), child: verticalFlex(n, gap: 8)));
}

void registerListBlocks(NodeRegistry r) {
  r
    ..register('product.list', _productList)
    ..register('category.list', _categoryList)
    ..register('review.list', _reviewList)
    ..register('post.list', _postList)
    ..register('menu.list', buildMenuList)
    ..register('data.scope', _dataScope)
    ..register('experiment', _experiment)
    ..register('experiment.variant', _variant);
}

/// A variant's weight like the designer (`Number(weight) || 0`): missing or non-numeric weights count 0.
num weightOf(Object? w) {
  if (w is num) return w.isFinite ? w : 0;
  if (w is String) return num.tryParse(w.trim()) ?? 0;
  return 0;
}
