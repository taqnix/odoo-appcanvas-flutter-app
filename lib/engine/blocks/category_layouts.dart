// Category page layouts (docs/CATEGORY_LAYOUTS.md): `category.groups` (grouped grid: one section per top-level category with
// a tile grid of its sub-categories) and `category.panes` (two-pane browser: a rail of categories + the selected one's tiles).
// Both read ONE `terms` request that also asks for the children of every term (`withChildren`, see `categoryLayoutSource` in
// data/data_layer.dart). Bad input never throws: numbers are clamped, unknown enum values fall back to the default, malformed
// lists / terms are skipped; an old server that returns no `children` degrades (groups: sections hidden or an empty line,
// panes: the pane shows only the "All" tile).
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/json.dart';
import '../../core/models/catalog.dart';
import '../../core/models/common.dart';
import '../../core/strings.dart';
import '../app_icons.dart';
import '../contracts.dart';
import '../data/data_layer.dart';
import '../icons.dart';
import '../render/layout_parent.dart';
import '../render/node_view.dart';
import '../render/style_box.dart' show fillOf;
import '../strings.dart';
import '../theme/tokens.dart';
import 'kit.dart';
import 'layout.dart';
import 'lists.dart';

// ------------------------------------------------------------------------------------------------------ data

/// One category as the two blocks use it, parsed leniently from a `terms` item or from one of its `children`.
class CatEntry {
  const CatEntry({required this.id, required this.name, required this.raw, this.image, this.children = const [], this.initialOf});
  final int id;
  final String name;
  /// the name whose first letter the placeholder shows (the "All (name)" tile shows the category's, not "A")
  final String? initialOf;
  /// the item as the server sent it (scope `item` of the custom tile slot)
  final JsonMap raw;
  final Img? image;
  /// first level only (the server does not recurse)
  final List<CatEntry> children;

  /// The entry as the "All (name)" tile: the same category, a different label.
  CatEntry withName(String label) => CatEntry(id: id, name: label, raw: {...raw, 'name': label}, image: image, initialOf: name);
}

CatEntry? _entryOf(NodeContextImpl n, Term t, {bool deep = true}) {
  final name = t.name.trim();
  if (t.id <= 0 || name.isEmpty) return null; // malformed term: nothing to open, nothing to show
  return CatEntry(
    id: t.id,
    name: name,
    raw: t.raw,
    image: n.imageOf(t.raw['image']),
    children: deep ? [for (final c in t.children) ?_entryOf(n, c, deep: false)] : const [],
  );
}

/// The valid categories of a `terms` result (items with an id and a name, children included).
List<CatEntry> categoryEntries(NodeContextImpl n, List<JsonMap> items) => [
      for (final it in items) ?_entryOf(n, termFromJson(it) ?? Term.fromJson(it)),
    ];

// ------------------------------------------------------------------------------------------------------ props

int _int(NodeContextImpl n, String name, int def, int min, int max) {
  final d = n.number(name, fallback: def).toDouble();
  return (d.isFinite ? d.round() : def).clamp(min, max);
}

double _dbl(NodeContextImpl n, String name, double def, double min, double max) {
  final d = n.number(name, fallback: def).toDouble();
  return (d.isFinite ? d : def).clamp(min, max).toDouble();
}

double _gap(NodeContextImpl n, String name, double def) {
  final d = n.space(name) ?? def;
  return (d.isFinite ? d : def).clamp(0.0, 48.0).toDouble();
}

String _enum(NodeContextImpl n, String name, Set<String> allowed, String def) {
  final v = n.option(name, fallback: def);
  return allowed.contains(v) ? v : def;
}

/// A translatable text prop that the designer overrides; absent or empty → the app's own localized string.
String _labelOr(BuildContext context, NodeContextImpl n, String prop, String key) {
  final set = n.props.containsKey(prop) ? n.text(prop).trim() : '';
  return set.isNotEmpty ? set : tr(context, kEngineStrings, key);
}

/// Colour behind the screen: its own fill, else the body's, else the theme background.
Color _pageColor(NodeContextImpl n) {
  final t = n.tokens;
  for (final v in [n.runtime?.screen.background, n.runtime?.screen.body.style['background']]) {
    final f = fillOf(v, t);
    if (f.color != null) return f.color!;
  }
  return t.background;
}

const Set<String> _shapes = {'rounded', 'circle', 'square'};

/// How a tile looks (both blocks).
class TileLook {
  const TileLook({this.shape = 'rounded', this.background, this.radius = 16, this.fit = BoxFit.contain, this.padding = 8, this.labelLines = 2, this.centerLabel = true, this.iconPlaceholder = false});
  final String shape;
  /// null → the theme's `surfaceAlt`
  final Color? background;
  final double radius;
  final BoxFit fit;
  final double padding;
  final int labelLines;
  final bool centerLabel;
  /// true: the `category` icon, false: the first letter of the name
  final bool iconPlaceholder;
}

// ------------------------------------------------------------------------------------------------------ tile

/// A category tile (docs/CATEGORY_LAYOUTS.md §3): the image area (shape, background, padding, fit; the placeholder when the
/// category has no image) with the label under it. The whole tile is the tap target.
class CategoryTile extends StatefulWidget {
  const CategoryTile({super.key, required this.name, required this.look, required this.onTap, this.image, this.widthHint, this.initialOf});
  final String name;
  /// the placeholder's letter comes from this name instead of [name]
  final String? initialOf;
  final Img? image;
  final TileLook look;
  final VoidCallback onTap;
  /// expected logical width of the image area (image variant choice)
  final double? widthHint;

  @override
  State<CategoryTile> createState() => _CategoryTileState();
}

class _CategoryTileState extends State<CategoryTile> {
  bool _down = false;

  void _set(bool v) {
    if (_down != v && mounted) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final look = widget.look;
    final label = Text(
      widget.name,
      maxLines: look.labelLines,
      overflow: TextOverflow.ellipsis,
      textAlign: look.centerLabel ? TextAlign.center : TextAlign.start,
      style: t.text('label').copyWith(color: t.textColor, fontWeight: FontWeight.w500),
    );
    return Semantics(
      button: true,
      label: widget.name,
      onTap: widget.onTap,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onTapDown: (_) => _set(true),
        onTapUp: (_) => _set(false),
        onTapCancel: () => _set(false),
        child: AnimatedOpacity(
          opacity: _down ? 0.6 : 1,
          duration: const Duration(milliseconds: 80),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _TileImage(name: widget.initialOf ?? widget.name, image: widget.image, look: look, widthHint: widget.widthHint),
              const SizedBox(height: 6),
              label,
            ],
          ),
        ),
      ),
    );
  }
}

class _TileImage extends StatelessWidget {
  const _TileImage({required this.name, required this.image, required this.look, this.widthHint});
  final String name;
  final Img? image;
  final TileLook look;
  final double? widthHint;

  Widget _placeholder(BuildContext context) {
    final t = context.tokens;
    if (look.iconPlaceholder) {
      final icon = context.designerIcon('category');
      return ExcludeSemantics(
        child: Center(
          child: FractionallySizedBox(
            widthFactor: 0.4,
            heightFactor: 0.4,
            child: FittedBox(fit: BoxFit.contain, child: Icon(icon, size: 100, color: t.textMuted)),
          ),
        ),
      );
    }
    final trimmed = name.trim();
    final initial = trimmed.isEmpty ? '' : trimmed.characters.first.toUpperCase();
    return ExcludeSemantics(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: FittedBox(fit: BoxFit.scaleDown, child: Text(initial, style: t.text('title').copyWith(color: t.textColor.withValues(alpha: 0.7)))),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final img = image;
    Widget content;
    if (img == null) {
      content = _placeholder(context);
    } else {
      final mq = MediaQuery.maybeOf(context);
      final dpr = mq?.devicePixelRatio ?? 2;
      final w = widthHint ?? (mq == null ? 120.0 : mq.size.width / 4);
      content = Padding(
        padding: EdgeInsets.all(look.padding),
        child: ExcludeSemantics(
          child: CachedNetworkImage(
            imageUrl: img.best(w, dpr),
            fit: look.fit,
            memCacheWidth: (w * dpr).isFinite ? math.min(1024, math.max(32, (w * dpr).round())) : null,
            fadeInDuration: const Duration(milliseconds: 180),
            placeholder: (_, _) => const SizedBox.shrink(),
            errorWidget: (context, _, _) => _placeholder(context),
          ),
        ),
      );
    }
    final fill = ColoredBox(color: look.background ?? t.surfaceAlt, child: content);
    final Widget shaped = switch (look.shape) {
      'circle' => ClipOval(child: fill),
      'square' => fill,
      _ => ClipRRect(borderRadius: BorderRadius.circular(look.radius), child: fill),
    };
    return AspectRatio(aspectRatio: 1, child: shaped);
  }
}

/// The custom `item` slot of a tile (or null when the template has no visible node): scope `item` = the category.
Widget? _customTile(NodeContextImpl n, CatEntry c, int index, VoidCallback onTap) {
  final kids = n.slot('item', scope: {'item': c.raw, 'index': index});
  if (kids.isEmpty) return null;
  final content = kids.length == 1 ? kids.first : LayoutParent(axis: LayoutAxis.list, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: kids));
  // a template without a tap target of its own opens the category; a button inside it still wins the tap
  return Semantics(button: true, label: c.name, child: GestureDetector(behavior: HitTestBehavior.translucent, onTap: onTap, child: content));
}

/// Opens [c] through the normal `openCategory` action (analytics, guard against double taps).
void _open(NodeContextImpl n, CatEntry c, int index) => n.run({'type': 'openCategory', 'id': c.id}, scope: {'item': c.raw, 'index': index});

// ------------------------------------------------------------------------------------------------------ category.groups

Widget _categoryGroups(BuildContext context, NodeContext n0) {
  final n = impl(n0);
  return Consumer(builder: (context, ref, _) {
    final spec = sourceSpec(n, ref, perPage: perPageFor('category.groups', n.props));
    final usable = spec != null && spec.kind == 'terms';
    final data = n.runtime?.data;
    final cols = _int(n, 'columns', 4, 3, 5);
    final gap = _gap(n, 'gap', 12);
    final rowGap = _gap(n, 'rowGap', 12);
    final shape = _enum(n, 'tileShape', _shapes, 'rounded');
    final look = TileLook(
      shape: shape,
      background: n.color('tileBackground'),
      radius: _dbl(n, 'tileRadius', 16, 0, 48),
      fit: _enum(n, 'imageFit', const {'contain', 'cover'}, 'contain') == 'cover' ? BoxFit.cover : BoxFit.contain,
      padding: _dbl(n, 'imagePadding', 8, 0, 24),
      labelLines: _int(n, 'labelLines', 2, 1, 3),
      centerLabel: _enum(n, 'labelAlign', const {'center', 'start'}, 'center') == 'center',
      iconPlaceholder: _enum(n, 'placeholder', const {'initial', 'icon'}, 'initial') == 'icon',
    );
    final headingStyle = switch (_enum(n, 'sectionTitle', const {'headline', 'title', 'subtitle'}, 'headline')) { 'title' => 'title', 'subtitle' => 'subtitle', _ => 'headline' };
    final hideEmpty = n.flag('hideEmptyGroups', fallback: true);
    final viewAll = n.flag('showViewAll');
    final withParent = n.flag('includeParentTile');
    final viewAllLabel = viewAll ? _labelOr(context, n, 'viewAllLabel', 'seeAll') : '';
    final custom = (n.node.slots['item'] ?? const []).isNotEmpty;
    final t = context.tokens;
    final width = MediaQuery.sizeOf(context).width;

    Widget skeleton() => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 24, children: [
          for (var s = 0; s < 2; s++)
            Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 12, children: [
              const Align(alignment: AlignmentDirectional.centerStart, child: Skeleton(width: 140, height: 18)),
              gridOf([
                for (var i = 0; i < cols; i++)
                  Column(mainAxisSize: MainAxisSize.min, spacing: 6, children: [
                    EngineAspectRatio(aspectRatio: 1, child: Skeleton(height: 60, radius: shape == 'circle' ? 999 : (shape == 'square' ? 0 : look.radius))),
                    const FractionallySizedBox(widthFactor: 0.7, child: Skeleton(height: 10)),
                  ]),
              ], columns: cols, gap: gap, rowGap: rowGap),
            ]),
        ]);

    return n.styled(DataView(
      controller: data,
      spec: usable ? spec : null,
      builder: (context, st) {
        if (usable && st.loading) return skeleton();
        final cats = usable ? categoryEntries(n, st.items) : const <CatEntry>[];
        if (cats.isEmpty) {
          if (usable && st.error != null) return DataErrorRow(onRetry: () => data?.retry());
          return ListContentReporter(id: n.node.id, empty: true, child: const SizedBox.shrink());
        }
        final limit = (intOrNull(spec?.query['childLimit']) ?? 0).clamp(0, kChildLimitMax);
        final sections = <Widget>[];
        var allHidden = true;
        for (final (si, p) in cats.indexed) {
          var kids = p.children;
          if (limit > 0 && kids.length > limit) kids = kids.sublist(0, limit);
          if (kids.isEmpty && hideEmpty) continue; // no children (or an old server that sends none)
          allHidden = false;
          final tiles = <Widget>[];
          var index = 0;
          void add(CatEntry c, {bool all = false}) {
            final i = index++;
            void tap() => _open(n, c, i);
            tiles.add(
              (custom ? _customTile(n, c, i, tap) : null) ??
                  CategoryTile(key: ValueKey('tile:${p.id}:${c.id}:${all ? 'all' : ''}'), name: c.name, initialOf: c.initialOf, image: c.image, look: look, onTap: tap, widthHint: width / cols),
            );
          }

          if (withParent) add(p.withName(tr(context, kEngineStrings, 'allOf', args: {'name': p.name})), all: true);
          for (final c in kids) {
            add(c);
          }
          final link = viewAll
              ? _SeeAllLink(label: viewAllLabel, onTap: () => _open(n, p, si))
              : null;
          sections.add(Column(
            key: ValueKey('section:${p.id}'),
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              Row(children: [
                Expanded(child: Semantics(header: true, child: Text(p.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.text(headingStyle).copyWith(color: t.textColor)))),
                if (link != null) ConstrainedBox(constraints: BoxConstraints(maxWidth: width * 0.4), child: link),
              ]),
              if (tiles.isEmpty)
                Text(tr(context, kEngineStrings, 'noResults'), style: t.text('bodySmall').copyWith(color: t.textMuted))
              else
                gridOf(tiles, columns: cols, gap: gap, rowGap: rowGap),
            ],
          ));
        }
        if (allHidden) return ListContentReporter(id: n.node.id, empty: true, child: const SizedBox.shrink());
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 24,
          children: [if (st.offline) const OfflinePill(), ...sections],
        );
      },
    ));
  });
}

class _SeeAllLink extends StatelessWidget {
  const _SeeAllLink({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.end, children: [
            Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.text('label').copyWith(color: t.primary))),
            const SizedBox(width: 2),
            AppIcon(AppIcons.chevronRight, size: 18, color: t.primary),
          ]),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------------------------------------------ category.panes

const Set<String> _railStyles = {'bar', 'pill', 'fill'};

/// Height of a pane block that gets none from its parent in a scrolling screen: `max(520, 70 % of the viewport)`.
double panesFallbackHeight(double viewportHeight) => math.max(520.0, viewportHeight * 0.7);

Widget _categoryPanes(BuildContext context, NodeContext n0) {
  final n = impl(n0);
  return Consumer(builder: (context, ref, _) {
    final spec = sourceSpec(n, ref, perPage: perPageFor('category.panes', n.props));
    final style = n.style;
    // fills the body of a screen without scrolling (a vertical flex parent); otherwise `style.height`, else a fixed height
    final ownSize = style['height'] != null || dblOf(style['flex']) > 0 || style['aspectRatio'] is num;
    final fillBody = !ownSize && n.parent.axis == LayoutAxis.v && (n.runtime?.screen.scroll ?? 'vertical') != 'vertical';
    return n.styledWith(
      fillBody ? {...style, 'flex': 1} : style,
      LayoutBuilder(builder: (context, c) {
        final h = c.hasBoundedHeight && c.maxHeight.isFinite ? c.maxHeight : panesFallbackHeight(MediaQuery.sizeOf(context).height);
        return SizedBox(height: h, child: _PanesView(key: ValueKey('panes-${n.node.id}'), n: n, spec: spec?.kind == 'terms' ? spec : null, data: n.runtime?.data));
      }),
    );
  });
}

class _PanesView extends StatefulWidget {
  const _PanesView({super.key, required this.n, required this.spec, required this.data});
  final NodeContextImpl n;
  final DataSpec? spec;
  final DataController? data;

  @override
  State<_PanesView> createState() => _PanesViewState();
}

class _PanesViewState extends State<_PanesView> {
  /// the category the user tapped (or the one restored from the page storage)
  int? _chosen;
  final ScrollController _rail = ScrollController();
  final ScrollController _pane = ScrollController();
  final GlobalKey _railKey = GlobalKey(debugLabel: 'panes.rail');
  final Map<int, GlobalKey> _rowKeys = {};
  bool _revealQueued = false;
  bool _firstReveal = true;

  String get _storeId => 'category.panes:${widget.n.node.id}';

  @override
  void initState() {
    super.initState();
    try {
      final stored = PageStorage.maybeOf(context)?.readState(context, identifier: _storeId);
      if (stored is int) _chosen = stored;
    } catch (_) {
      // no storage: the selection lives in this state only
    }
  }

  @override
  void dispose() {
    _rail.dispose();
    _pane.dispose();
    super.dispose();
  }

  void _select(int id) {
    if (_chosen == id) return;
    setState(() => _chosen = id);
    try {
      PageStorage.maybeOf(context)?.writeState(context, id, identifier: _storeId);
    } catch (_) {
      // best effort
    }
    if (_pane.hasClients) _pane.jumpTo(0);
    _queueReveal();
  }

  void _queueReveal() {
    if (_revealQueued) return;
    _revealQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _revealQueued = false;
      if (mounted) _reveal();
    });
  }

  /// Scrolls the rail (never an outer scroll view) so the selected row is fully visible; a row that is out of view is centered.
  void _reveal() {
    final id = _selectedId;
    final row = id == null ? null : _rowKeys[id]?.currentContext?.findRenderObject();
    final rail = _railKey.currentContext?.findRenderObject();
    if (row is! RenderBox || rail is! RenderBox || !row.attached || !rail.attached || !_rail.hasClients) return;
    final top = row.localToGlobal(Offset.zero, ancestor: rail).dy;
    final bottom = top + row.size.height;
    final viewport = rail.size.height;
    if (top >= 0 && bottom <= viewport) {
      _firstReveal = false;
      return;
    }
    final pos = _rail.position;
    final target = (pos.pixels + top - (viewport - row.size.height) / 2).clamp(pos.minScrollExtent, pos.maxScrollExtent).toDouble();
    if (_firstReveal || MediaQuery.disableAnimationsOf(context)) {
      _rail.jumpTo(target);
    } else {
      _rail.animateTo(target, duration: const Duration(milliseconds: 220), curve: Curves.easeOutCubic);
    }
    _firstReveal = false;
  }

  /// The category shown now (set per build, read by [_reveal]).
  int? _selectedId;

  @override
  Widget build(BuildContext context) {
    final n = widget.n;
    final data = widget.data;
    final t = context.tokens;
    final railWidth = _dbl(n, 'railWidth', 96, 72, 140);
    return DataView(
      controller: data,
      spec: widget.spec,
      builder: (context, st) {
        final spec = widget.spec;
        if (spec != null && st.loading) return _skeleton(context, n, railWidth);
        final cats = spec == null ? const <CatEntry>[] : categoryEntries(n, st.items);
        final extras = _extraEntries(n);
        if (cats.isEmpty && extras.isEmpty) {
          if (spec != null && st.error != null) return Center(child: DataErrorRow(onRetry: () => data?.retry()));
          return ListContentReporter(id: n.node.id, empty: true, child: const SizedBox.shrink());
        }
        final initialFirst = _enum(n, 'initial', const {'first', 'none'}, 'first') == 'first';
        final chosen = _chosen;
        final sel = chosen != null && cats.any((c) => c.id == chosen) ? chosen : (initialFirst && cats.isNotEmpty ? cats.first.id : null);
        if (sel != _selectedId) {
          _selectedId = sel;
          _queueReveal();
        }
        CatEntry? current;
        for (final c in cats) {
          if (c.id == sel) current = c;
        }
        final pageColor = _pageColor(n);
        final railBg = n.color('railBackground') ?? t.surfaceAlt;
        final rail = _buildRail(context, n, cats, extras, sel, railWidth, railBg, pageColor);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ColoredBox(color: railBg, child: SizedBox(width: railWidth, child: rail)),
            Expanded(child: _buildPane(context, n, current, st.offline)),
          ],
        );
      },
    );
  }

  // ---- rail ----------------------------------------------------------------------------------------------------

  List<_Extra> _extraEntries(NodeContextImpl n) {
    final out = <_Extra>[];
    for (final (i, e) in n.list('extraEntries').indexed) {
      if (out.length >= 4) break;
      final label = n.tr(e['label']).trim();
      final icon = n.iconOf(e['icon']);
      if (label.isEmpty && icon == null) continue;
      final action = e['action'] is Map && e['action']['type'] is String ? asMap(e['action']) : null;
      out.add(_Extra(index: i, label: label, icon: icon, action: action, raw: e));
    }
    return out;
  }

  Widget _buildRail(BuildContext context, NodeContextImpl n, List<CatEntry> cats, List<_Extra> extras, int? sel, double railWidth, Color railBg, Color pageColor) {
    final t = context.tokens;
    final railStyle = _enum(n, 'railStyle', _railStyles, 'bar');
    final accent = n.color('accent') ?? t.primary;
    final selectedBg = n.color('selectedBackground');
    final lines = _int(n, 'railLabelLines', 3, 1, 3);
    final atEnd = _enum(n, 'extraPosition', const {'start', 'end'}, 'start') == 'end';
    Widget extraRow(_Extra e) => CategoryRailRow(
          key: ValueKey('rail-extra-${e.index}'),
          label: e.label,
          icon: e.icon,
          selected: false,
          railStyle: railStyle,
          accent: accent,
          selectedBackground: selectedBg ?? pageColor,
          explicitSelectedBackground: selectedBg != null,
          lines: lines,
          onTap: () => n.run(e.action, scope: {'item': e.raw, 'index': e.index}),
        );
    Widget catRow(CatEntry c) => CategoryRailRow(
          key: _rowKeys.putIfAbsent(c.id, () => GlobalKey(debugLabel: 'rail-${c.id}')),
          label: c.name,
          selected: c.id == sel,
          railStyle: railStyle,
          accent: accent,
          selectedBackground: selectedBg ?? pageColor,
          explicitSelectedBackground: selectedBg != null,
          lines: lines,
          onTap: () => _select(c.id),
        );
    _rowKeys.removeWhere((id, _) => !cats.any((c) => c.id == id));
    return SingleChildScrollView(
      key: _railKey,
      controller: _rail,
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!atEnd) for (final e in extras) extraRow(e),
          for (final c in cats) catRow(c),
          if (atEnd) for (final e in extras) extraRow(e),
        ],
      ),
    );
  }

  // ---- pane ----------------------------------------------------------------------------------------------------

  Widget _buildPane(BuildContext context, NodeContextImpl n, CatEntry? cat, bool offline) {
    final t = context.tokens;
    final cols = _int(n, 'columns', 3, 2, 4);
    final gap = _gap(n, 'gap', 12);
    final shape = _enum(n, 'tileShape', _shapes, 'circle');
    final cover = _enum(n, 'imageFit', const {'contain', 'cover'}, 'cover') == 'cover';
    final look = TileLook(
      shape: shape,
      background: n.color('tileBackground'),
      radius: 16,
      fit: cover ? BoxFit.cover : BoxFit.contain,
      padding: cover ? 0 : 8,
      labelLines: _int(n, 'labelLines', 2, 1, 3),
    );
    final showAll = n.flag('showAllTile', fallback: true);
    final fixedHeading = _enum(n, 'headingFrom', const {'category', 'fixed'}, 'category') == 'fixed';
    final mq = MediaQuery.sizeOf(context);
    final railWidth = _dbl(n, 'railWidth', 96, 72, 140);
    final tileWidth = (mq.width - railWidth - 24 - gap * (cols - 1)) / cols;

    final top = n.slot('top');
    Widget? content;
    if (cat != null) {
      final tiles = <Widget>[];
      var index = 0;
      void add(CatEntry c, {required bool all}) {
        final i = index++;
        tiles.add(CategoryTile(
          key: ValueKey('tile:${cat.id}:${c.id}:${all ? 'all' : ''}'),
          name: c.name,
          initialOf: c.initialOf,
          image: c.image,
          look: look,
          widthHint: tileWidth > 0 ? tileWidth : null,
          onTap: () => _open(n, c, i),
        ));
      }

      if (showAll) add(cat.withName(tr(context, kEngineStrings, 'allOf', args: {'name': cat.name})), all: true);
      for (final c in cat.children) {
        add(c, all: false);
      }
      final heading = fixedHeading ? _labelOr(context, n, 'headingText', 'recommendations') : cat.name;
      content = Padding(
        key: ValueKey('pane:${cat.id}'),
        padding: const EdgeInsetsDirectional.fromSTEB(12, 12, 12, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: [
            if (offline) const OfflinePill(),
            if (heading.isNotEmpty) Semantics(header: true, child: Text(heading, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.text('title').copyWith(color: t.textColor))),
            if (tiles.isEmpty)
              Padding(padding: const EdgeInsets.symmetric(vertical: 24), child: Text(tr(context, kEngineStrings, 'noResults'), textAlign: TextAlign.center, style: t.text('bodySmall').copyWith(color: t.textMuted)))
            else
              gridOf(tiles, columns: cols, gap: gap, rowGap: gap),
          ],
        ),
      );
    }
    final reduce = MediaQuery.disableAnimationsOf(context);
    return SingleChildScrollView(
      controller: _pane,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (top.isNotEmpty) LayoutParent(axis: LayoutAxis.list, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: top)),
          AnimatedSwitcher(
            duration: reduce ? Duration.zero : const Duration(milliseconds: 160),
            switchInCurve: Curves.easeOut,
            switchOutCurve: Curves.easeIn,
            layoutBuilder: (current, previous) => Stack(alignment: AlignmentDirectional.topStart, children: [...previous, ?current]),
            child: content ?? const SizedBox.shrink(key: ValueKey('pane:none')),
          ),
        ],
      ),
    );
  }

  Widget _skeleton(BuildContext context, NodeContextImpl n, double railWidth) {
    final t = context.tokens;
    final cols = _int(n, 'columns', 3, 2, 4);
    final gap = _gap(n, 'gap', 12);
    final shape = _enum(n, 'tileShape', _shapes, 'circle');
    return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ColoredBox(
        color: n.color('railBackground') ?? t.surfaceAlt,
        child: SizedBox(
          width: railWidth,
          child: SingleChildScrollView(
            physics: const NeverScrollableScrollPhysics(),
            primary: false,
            child: Column(children: [for (var i = 0; i < 6; i++) const Padding(padding: EdgeInsets.symmetric(horizontal: 12, vertical: 20), child: Skeleton(height: 12))]),
          ),
        ),
      ),
      Expanded(
        child: SingleChildScrollView(
          physics: const NeverScrollableScrollPhysics(),
          primary: false,
          padding: const EdgeInsetsDirectional.fromSTEB(12, 12, 12, 0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, spacing: 12, children: [
            const Align(alignment: AlignmentDirectional.centerStart, child: Skeleton(width: 120, height: 18)),
            gridOf([
              for (var i = 0; i < cols * 2; i++)
                Column(mainAxisSize: MainAxisSize.min, spacing: 6, children: [
                  EngineAspectRatio(aspectRatio: 1, child: Skeleton(height: 60, radius: shape == 'circle' ? 999 : (shape == 'square' ? 0 : 16))),
                  const FractionallySizedBox(widthFactor: 0.7, child: Skeleton(height: 10)),
                ]),
            ], columns: cols, gap: gap, rowGap: gap),
          ]),
        ),
      ),
    ]);
  }
}

class _Extra {
  const _Extra({required this.index, required this.label, required this.icon, required this.action, required this.raw});
  final int index;
  final String label;
  final IconData? icon;
  final JsonMap? action;
  final JsonMap raw;
}

/// One row of the rail of `category.panes`: a category (selectable) or an extra entry (an action, never selected).
class CategoryRailRow extends StatelessWidget {
  const CategoryRailRow({
    super.key,
    required this.label,
    required this.selected,
    required this.railStyle,
    required this.accent,
    required this.selectedBackground,
    required this.explicitSelectedBackground,
    required this.lines,
    required this.onTap,
    this.icon,
  });
  final String label;
  final IconData? icon;
  final bool selected;
  final String railStyle;
  final Color accent;
  /// the selected row's fill (the page colour unless the designer set one)
  final Color selectedBackground;
  final bool explicitSelectedBackground;
  final int lines;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    // the selected row's colours per style: bar = page-coloured row + accent bar; pill = tinted pill; fill = full row
    Color? bg;
    Color fg = selected ? t.textColor : t.textMuted;
    if (selected) {
      switch (railStyle) {
        case 'pill':
          bg = explicitSelectedBackground ? selectedBackground : accent.withValues(alpha: 0.14);
          fg = explicitSelectedBackground ? t.textColor : accent;
        case 'fill':
          bg = explicitSelectedBackground ? selectedBackground : accent;
          fg = onColor(bg);
        default:
          bg = selectedBackground;
      }
    }
    final text = Text(
      label,
      maxLines: lines,
      overflow: TextOverflow.ellipsis,
      textAlign: TextAlign.center,
      style: t.text('label').copyWith(color: fg, fontWeight: selected ? FontWeight.w700 : FontWeight.w500),
    );
    final body = icon == null ? text : Column(mainAxisSize: MainAxisSize.min, spacing: 6, children: [Icon(icon, size: 22, color: fg), text]);
    final pad = EdgeInsets.symmetric(horizontal: 8, vertical: icon == null ? 14 : 10);
    const minHeight = BoxConstraints(minHeight: 56);
    Widget row;
    if (railStyle == 'pill') {
      row = Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: Container(constraints: minHeight, alignment: Alignment.center, padding: pad, decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(22)), child: body),
      );
    } else {
      row = Container(constraints: minHeight, alignment: Alignment.center, padding: pad, color: bg, child: body);
      if (selected && railStyle == 'bar') {
        row = Stack(children: [
          row,
          PositionedDirectional(
            start: 0,
            top: 0,
            bottom: 0,
            width: 4,
            child: DecoratedBox(decoration: BoxDecoration(color: accent, borderRadius: const BorderRadiusDirectional.horizontal(end: Radius.circular(4)))),
          ),
        ]);
      }
    }
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: row),
    );
  }
}

void registerCategoryLayoutBlocks(NodeRegistry r) {
  r
    ..register('category.groups', _categoryGroups)
    ..register('category.panes', _categoryPanes);
}
