// Node → widget: visibility, registry lookup, per-node error boundary and the [NodeContext] implementation blocks use
// to read props (tablet overrides, registry defaults, L10n, {{bindings}}, tokens).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/blocks.dart';
import '../../core/json.dart';
import '../../core/models/catalog.dart';
import '../../core/features.dart';
import '../../core/models/common.dart';
import '../../core/providers.dart';
import '../actions/action_runner.dart';
import '../contracts.dart';
import '../expr/conditions.dart';
import '../expr/expr.dart';
import '../expr/l10n.dart';
import '../icons.dart' as icons;
import '../registry.g.dart';
import '../release/release_store.dart';
import '../runtime/feature_gate.dart';
import '../screen/sticky.dart';
import '../theme/tokens.dart';
import 'diagnostics.dart';
import 'engine_scope.dart';
import 'layout_parent.dart';
import 'safe_url.dart';
import 'style_box.dart';

/// type → builder for the whole app (engine + feature workstreams).
final nodeRegistryProvider = Provider<NodeRegistry>((ref) => buildNodeRegistry());

const double kTabletBreakpoint = 600;

bool isNodeVisible(Node n, Map<String, Object?> vars) => n.visible == null || evaluateCondition(n.visible, vars);

/// A button / chip whose only job is an action the release switched off (open the wishlist, apply a coupon …) is not drawn.
bool _buttonOfOffFeature(BuildContext context, Node node) {
  if (node.type != 'button' && node.type != 'chip') return false;
  final action = node.props['action'] is Map ? asMap(node.props['action']) : node.action;
  if (action == null) return false;
  try {
    final container = ProviderScope.containerOf(context, listen: false);
    return actionBlocked(action, container.read(appFeaturesProvider), container.read(currentReleaseProvider));
  } catch (_) {
    return false;
  }
}

/// Engine blocks whose output depends only on the node's own JSON (and its direct children's): they read the scope
/// through their props/style/visible bindings, so they only depend on the root variables those bindings name.
/// Everything else (data lists, scopes, feature blocks reading `n.scope()`/providers) depends on the whole scope.
const Set<String> kScopePureTypes = {
  'region', 'column', 'row', 'stack', 'grid', 'scroller', 'carousel', 'tabs', 'tab.panel', 'accordion', 'accordion.item', 'section', 'spacer',
  'divider', 'text', 'richtext', 'image', 'icon', 'button', 'chip', 'badge', 'video', 'lottie', 'webview', 'countdown', 'progress', 'rating.stars',
  'banner', 'banner.slider', 'promo.grid', 'announcement', 'coupon.banner', 'social.links', 'menu.list', 'experiment.variant', 'location.bar', 'particles', 'info.rows',
};

final Expando<Set<String>> _rootsCache = Expando('roots');
final Expando<NodeView> _viewCache = Expando('view');
final Expando<NodeView> _rootViewCache = Expando('rootView');

final RegExp _rootRe = RegExp(r'^[A-Za-z_$][\w$]*');

/// Root scope variables a JSON value reads: `{{root.…}}` bindings and condition `var` paths.
void collectRoots(Object? v, Set<String> out) {
  if (v is String) {
    if (hasBinding(v)) out.addAll(referencedRoots(v));
  } else if (v is Map) {
    final vr = v['var'];
    if (vr is String) {
      final m = _rootRe.firstMatch(vr.trim());
      if (m != null) out.add(m.group(0)!);
    }
    for (final x in v.values) {
      collectRoots(x, out);
    }
  } else if (v is List) {
    for (final x in v) {
      collectRoots(x, out);
    }
  }
}

/// Scope roots a node's build reads, or null when it must depend on the whole scope.
Set<String>? scopeRootsOf(Node n) {
  if (!kScopePureTypes.contains(n.type) || n.slots.values.any((l) => l.isNotEmpty)) return null;
  return _rootsCache[n] ??= () {
    final out = <String>{};
    collectRoots(n.props, out);
    collectRoots(n.style, out);
    collectRoots(n.visible, out);
    collectRoots(n.responsive, out);
    // containers evaluate their children's visibility (and tabs/accordions read the children's labels)
    for (final c in n.children) {
      collectRoots(c.visible, out);
      collectRoots(c.props, out);
    }
    return out;
  }();
}

/// One shared widget instance per node: a parent that rebuilds hands Flutter the identical widget, so an unchanged
/// subtree is skipped (it still rebuilds when the scope values it reads change).
/// [visibilityChecked]: false when nobody evaluated the node's `visible` condition (screen regions).
NodeView nodeViewOf(Node n, {bool visibilityChecked = true}) => visibilityChecked
    ? (_viewCache[n] ??= NodeView(n, key: ValueKey(n.id), visibilityChecked: true))
    : (_rootViewCache[n] ??= NodeView(n, key: ValueKey(n.id)));

/// Renders one node. Never throws: unknown types and failing builders render nothing (logged once).
class NodeView extends StatelessWidget {
  const NodeView(this.node, {super.key, this.visibilityChecked = false});

  final Node node;
  /// the parent already evaluated `visible` with the same scope
  final bool visibilityChecked;

  @override
  Widget build(BuildContext context) {
    final roots = scopeRootsOf(node);
    final scope = roots == null ? EngineScope.of(context) : EngineScope.dependOn(context, roots)!;
    if (!visibilityChecked && !isNodeVisible(node, scope.vars)) return const SizedBox.shrink();
    // a block of a feature the release switched off (wishlist heart, share, reviews, coupon field) renders nothing
    final gate = kFeatureGatedBlocks[node.type];
    if (gate != null && !featureOn(context, gate)) return const SizedBox.shrink();
    if (_buttonOfOffFeature(context, node)) return const SizedBox.shrink();
    final builder = scope.registry.lookup(node.type);
    if (builder == null) {
      reportEngineIssue('engine_unknown_type', node.type, context: context);
      return const SizedBox.shrink();
    }
    final parent = LayoutParent.of(context);
    Widget out;
    try {
      final nc = NodeContextImpl(node: node, context: context, engine: scope, parent: parent);
      out = builder(context, nc);
      // `style.sticky` (docs/QUICKCOMMERCE.md §12): the in-flow widget registers with the screen's pinned layer. A tabs node with
      // `stickyBar` pins its bar itself (blocks/layout.dart), the node as a whole is then not pinned.
      if (nc.style['sticky'] == true && !(node.type == 'tabs' && nc.flag('stickyBar'))) {
        out = StickyAnchor(node: node, style: nc.style, child: out);
      }
    } catch (e, st) {
      reportEngineIssue('engine_error', '${node.type}#${node.id}', context: context, props: {'type': node.type, 'node': node.id, 'error': '$e'});
      debugPrintStack(stackTrace: st, maxFrames: 6, label: 'engine_error ${node.type}');
      return const SizedBox.shrink();
    }
    final key = scope.runtime?.scrollKey(node.id);
    // the pinned copy of a node is a second render of it: the GlobalKey belongs to the in-flow one
    if (key != null && !PinnedCopyMarker.inside(context)) out = KeyedSubtree(key: key, child: out);
    return LayoutParent(axis: LayoutAxis.none, child: out);
  }
}

/// Re-entrancy guard of node actions: a node's action is ignored while its previous run is still going (double tap
/// on add-to-cart), and navigation-like actions — which complete at once — are also debounced for [kActionDebounce].
class ActionGuard {
  ActionGuard._();
  static final Set<String> _busy = {};
  static final Map<String, DateTime> _recent = {};
  static const Duration kActionDebounce = Duration(milliseconds: 600);
  static const Set<String> _navigation = {'navigate', 'modal', 'back', 'openProduct', 'openCategory', 'openCart', 'search', 'openUrl', 'buyNow', 'requireAuth', 'closeModal'};

  /// Runs [body] unless [key] is busy / was just run. Returns null when ignored.
  static Future<void>? run(String key, String type, Future<void> Function() body) {
    final now = DateTime.now();
    final last = _recent[key];
    if (_busy.contains(key) || (last != null && now.difference(last) < kActionDebounce)) return null;
    _busy.add(key);
    if (_navigation.contains(type)) {
      if (_recent.length > 200) _recent.clear();
      _recent[key] = now;
    }
    return Future<void>.sync(body).whenComplete(() => _busy.remove(key));
  }

  @visibleForTesting
  static void reset() {
    _busy.clear();
    _recent.clear();
  }
}

final Expando<Product> _productCache = Expando('product');
final Expando<Term> _termCache = Expando('term');

/// Parses (once per JSON object) the product in scope: a [ProductDetail] when the JSON is a detail payload.
Product? productFromJson(JsonMap? j) {
  if (j == null || j.isEmpty) return null;
  return _productCache[j] ??= (j.containsKey('description') || j.containsKey('gallery') || j.containsKey('variationIds')) ? ProductDetail.fromJson(j) : Product.fromJson(j);
}

Term? termFromJson(JsonMap? j) {
  if (j == null || j.isEmpty) return null;
  return _termCache[j] ??= Term.fromJson(j);
}

class NodeContextImpl implements NodeContext {
  NodeContextImpl({required this.node, required this.context, required this.engine, required this.parent});

  @override
  final Node node;
  @override
  final BuildContext context;
  final EngineScope engine;
  final LayoutParent parent;

  final Map<String, Object?> _values = {};

  @override
  late final bool isTablet = (MediaQuery.maybeSizeOf(context)?.width ?? 0) >= kTabletBreakpoint;

  JsonMap get _tablet => isTablet ? asMap(node.responsive?['tablet']) : const {};

  late final JsonMap props = () {
    final t = asMap(_tablet['props']);
    return t.isEmpty ? node.props : {...node.props, ...t};
  }();

  /// style with the tablet override shallow-merged
  late final JsonMap style = () {
    final t = asMap(_tablet['style']);
    return t.isEmpty ? node.style : {...node.style, ...t};
  }();

  Map<String, PropMeta> get _meta => kComponentProps[node.type] ?? const {};

  TokenSet get tokens => Theme.of(context).extension<TokenExtension>()!.set;
  AppTokens? get _app => tokens is AppTokens ? tokens as AppTokens : null;

  Map<String, Object?> get vars => engine.vars;
  ScreenRuntime? get runtime => engine.runtime;

  @override
  Object? raw(String name) => props.containsKey(name) ? props[name] : _meta[name]?.def;

  @override
  Object? value(String name) => _values.putIfAbsent(name, () {
        var v = raw(name);
        final m = _meta[name];
        if (m != null && m.translatable && isL10nMap(v)) v = resolveL10n(v, lang, engine.defaultLang);
        if (m == null || m.bindable || m.translatable) v = resolveBinding(v, vars, engine.options);
        return v;
      });

  @override
  String text(String name, {String fallback = ''}) {
    final v = value(name);
    if (v == null) return fallback;
    if (v is String) return v;
    if (v is Map && isL10nMap(v)) return tr(v);
    final s = toText(v);
    return s.isEmpty ? fallback : s;
  }

  @override
  String tr(Object? l10nOrString) {
    final v = isL10nMap(l10nOrString) ? resolveL10n(l10nOrString, lang, engine.defaultLang) : l10nOrString;
    final r = resolveBinding(v, vars, engine.options);
    return r is String ? r : toText(r);
  }

  @override
  String interpolate(String template) {
    final r = resolveBinding(template, vars, engine.options);
    return r is String ? r : toText(r);
  }

  @override
  bool flag(String name, {bool fallback = false}) {
    final v = value(name);
    return v == null ? fallback : boolOf(v, fallback);
  }

  @override
  num number(String name, {num fallback = 0}) {
    final v = value(name);
    if (v is num) return v.isNaN ? fallback : v;
    if (v is String) return num.tryParse(v.trim()) ?? fallback;
    return fallback;
  }

  /// Like [number] but null when unset (props whose absence means "auto").
  double? numberOrNull(String name) {
    final v = value(name);
    if (v is num) return v.isNaN ? null : v.toDouble();
    if (v is String) return double.tryParse(v.trim());
    return null;
  }

  @override
  String option(String name, {String fallback = ''}) {
    final v = value(name);
    final s = v is String ? v : (v == null ? '' : toText(v));
    return s.isEmpty ? fallback : s;
  }

  @override
  Color? color(String name) => colorOf(value(name));

  @override
  Color? colorOf(Object? value) {
    final a = _app;
    if (a != null) return a.tryColor(value);
    return value is String && value.isNotEmpty ? tokens.color(value) : null;
  }

  /// spacing prop (number or token); null when unset
  double? space(String name) {
    final v = value(name);
    final a = _app;
    if (a != null) return a.trySpace(v);
    return v == null ? null : tokens.space(v);
  }

  @override
  Img? image(String name) => imageOf(value(name));

  @override
  Img? imageOf(Object? value) {
    if (value is String) {
      final url = safeMediaUrl(value);
      return url == null ? null : Img(url: url);
    }
    if (value is! Map) return null;
    final j = asMap(value);
    final url = safeMediaUrl(str(j['url']));
    if (url == null) return null;
    final s = asMap(j['sizes']);
    String? size(String k) => safeMediaUrl(strOrNull(s[k]));
    return Img(url: url, id: intOrNull(j['id']), w: intOf(j['w']), h: intOf(j['h']), alt: tr(j['alt']), thumb: size('thumb'), medium: size('medium'), large: size('large'));
  }

  @override
  IconData? icon(String name) => iconOf(value(name));

  @override
  IconData? iconOf(Object? name) => icons.iconOf(name, iconSet: icons.iconSetOf(context));

  @override
  JsonMap? action(String name) {
    final v = raw(name);
    return v is Map && v['type'] is String ? asMap(v) : null;
  }

  /// The block's tap action: prop `action`, else the node-level action.
  JsonMap? get tapAction => action('action') ?? (node.action != null && node.action!['type'] is String ? node.action : null);

  @override
  List<JsonMap> list(String name) => asMapList(raw(name));

  /// Child axis of this container (registry `container.axis`).
  LayoutAxis get childAxis => switch (kContainerAxis[node.type]) { 'h' => LayoutAxis.h, 'stack' => LayoutAxis.stack, 'grid' => LayoutAxis.grid, 'v' => LayoutAxis.v, _ => LayoutAxis.none };

  /// Visible children (conditions evaluated with the live scope).
  List<Node> visibleChildren() => [for (final c in node.children) if (isNodeVisible(c, vars)) c];

  @override
  List<Widget> children() => [for (final c in visibleChildren()) nodeViewOf(c)];

  @override
  List<Widget> slot(String name, {JsonMap scope = const {}}) {
    final nodes = node.slots[name] ?? const <Node>[];
    if (nodes.isEmpty) return const [];
    final item = scope['item'];
    JsonMap? product, category;
    if (item is Map) {
      if (node.type == 'product.list') {
        product = asMap(item);
      } else if (node.type == 'category.list' || node.type == 'category.groups') {
        category = asMap(item);
      } else {
        final e = entityOf(item);
        product = e.product;
        category = e.category;
      }
    }
    final ext = scope.isEmpty ? engine.vars : {...engine.vars, ...scope};
    // slot content is a repeater template (or foreign block internals): `style.sticky` inside it is ignored
    return [
      for (final n in nodes)
        if (isNodeVisible(n, ext))
          engine.extend(
                key: ValueKey('${n.id}@${scope['index'] ?? ''}'),
                extra: scope,
                product: product,
                category: category,
                child: StickyBlocker(child: nodeViewOf(n)),
              ),
    ];
  }

  @override
  Widget styled(Widget child) => styledWith(style, child);

  /// [styled] with an adjusted style (e.g. padding moved into a scroll view).
  Widget styledWith(JsonMap style, Widget child) =>
      StyleBox(style: style, parent: parent, shrinkInRow: kShrinkInRow.contains(node.type), label: '${node.type}#${node.id}', stickyId: style['sticky'] == true ? node.id : null, child: child);

  @override
  Object? scope(String path) => getPath(vars, path);

  @override
  Product? get productScope => productFromJson(engine.product);

  @override
  Term? get categoryScope => termFromJson(engine.category);

  @override
  String get screenSlug => runtime?.slug ?? '';

  @override
  String get screenKind => runtime?.kind ?? '';

  @override
  bool get isDark => Theme.of(context).brightness == Brightness.dark;

  @override
  bool get isRtl => Directionality.of(context) == TextDirection.rtl;

  @override
  String get lang => engine.lang;

  @override
  Future<void> run(JsonMap? action, {JsonMap scope = const {}}) {
    if (action == null) return Future.value();
    // the scope as it is NOW (this node may not have rebuilt since a value it does not render changed)
    final live = (context.mounted ? EngineScope.peek(context) : null) ?? engine;
    final key = '${identityHashCode(live.runtime)}|${node.id}|${live.vars['index'] ?? ''}|${scope['index'] ?? ''}|${identityHashCode(scope['item'] ?? live.vars['item'])}';
    return ActionGuard.run(key, str(action['type']), () => ActionRunner.of(context, scope: live, nodeId: node.id).run(action, extra: scope)) ?? Future.value();
  }

  @override
  void track(String event, {JsonMap props = const {}}) {
    try {
      ProviderScope.containerOf(context, listen: false).read(analyticsProvider).track(event, screen: screenSlug, node: node.id, props: props, experiment: engine.experiment);
    } catch (_) {
      // analytics unavailable
    }
  }
}
