// Scope chain (docs/ENGINE.md §5): innermost first — repeater item/index, data.scope aliases, screen params,
// screen-kind entity (product/category/order), globals. Each level is an [EngineScope] whose `vars` map already
// contains everything visible at that point, so lookups are a single map read.
import 'package:flutter/widgets.dart';

import '../../core/json.dart';
import '../contracts.dart';
import '../data/data_layer.dart';
import '../expr/expr.dart';
import '../release/release.dart';

/// Per-screen state shared by every node of one screen instance.
class ScreenRuntime {
  ScreenRuntime({required this.screen, required this.params, required this.data, this.modal = false, Set<String> scrollTargets = const {}, this.refresh})
      : _scrollTargets = scrollTargets;

  final ScreenDef screen;
  final JsonMap params;
  final DataController data;
  final bool modal;
  /// screen-local variables written by `setVar` (scope `vars`)
  final ValueNotifier<JsonMap> vars = ValueNotifier(const {});
  final Set<String> _scrollTargets;
  final Map<String, GlobalKey> _keys = {};
  /// pull-to-refresh / `refresh` action
  Future<void> Function()? refresh;
  /// extra work of blocks that own remote state outside the data layer (the account counts); awaited by the screen's pull-to-refresh
  final Set<Future<void> Function()> refreshHooks = {};

  String get slug => screen.slug;
  String get kind => screen.kind;

  /// Key of a node that a `scrollTo` action targets (null for every other node: no GlobalKey cost).
  GlobalKey? scrollKey(String nodeId) => _scrollTargets.contains(nodeId) ? (_keys[nodeId] ??= GlobalKey(debugLabel: nodeId)) : null;

  BuildContext? contextOf(String nodeId) => _keys[nodeId]?.currentContext;

  void dispose() {
    vars.dispose();
    data.dispose();
  }
}

/// Collects `scrollTo` targets of a screen (so only those nodes get GlobalKeys).
Set<String> scrollTargetsOf(Object? json) {
  final out = <String>{};
  void walk(Object? v) {
    if (v is Map) {
      if (v['type'] == 'scrollTo' && v['nodeId'] is String) out.add(v['nodeId'] as String);
      v.values.forEach(walk);
    } else if (v is List) {
      v.forEach(walk);
    }
  }

  walk(json);
  return out;
}

/// Aspect a node registers for "structural" scope changes only (language, runtime, entities, registry, experiment).
const String kScopeStructure = '#';

/// The scope chain is an [InheritedModel] keyed by root variable name: a node that only reads `{{cart.count}}` depends
/// on the aspect `cart` and is not rebuilt when `user` or `device` change ([EngineScope.of] without an aspect still
/// depends on everything).
class EngineScope extends InheritedModel<String> {
  const EngineScope({
    super.key,
    required this.vars,
    required this.registry,
    required this.lang,
    required this.defaultLang,
    this.options = const ExprOptions(),
    this.runtime,
    this.product,
    this.category,
    this.experiment,
    required super.child,
  });

  /// merged scope map for `{{expressions}}` and conditions
  final Map<String, Object?> vars;
  final NodeRegistry registry;
  final String lang;
  final String defaultLang;
  final ExprOptions options;
  final ScreenRuntime? runtime;
  /// raw JSON of the nearest product (item of a product list, data block alias, product screen)
  final JsonMap? product;
  final JsonMap? category;
  /// {key, variant} when inside an A/B variant (goal events are tagged with it)
  final JsonMap? experiment;

  static EngineScope? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<EngineScope>();

  /// Depends only on the given root variables (plus structural changes).
  static EngineScope? dependOn(BuildContext context, Iterable<String> roots) {
    EngineScope? s;
    s = InheritedModel.inheritFrom<EngineScope>(context, aspect: kScopeStructure);
    for (final r in roots) {
      InheritedModel.inheritFrom<EngineScope>(context, aspect: r);
    }
    return s;
  }

  /// The current scope without registering a dependency (actions read the live values at tap time).
  static EngineScope? peek(BuildContext context) => context.getInheritedWidgetOfExactType<EngineScope>();

  static EngineScope of(BuildContext context) {
    final s = maybeOf(context);
    assert(s != null, 'EngineScope missing: render nodes inside a ScreenHost or EngineScope');
    return s!;
  }

  /// A nested scope with [extra] variables (repeater item, data alias…).
  EngineScope extend({required Widget child, JsonMap extra = const {}, JsonMap? product, JsonMap? category, JsonMap? experiment, Key? key}) => EngineScope(
        key: key,
        vars: extra.isEmpty ? vars : {...vars, ...extra},
        registry: registry,
        lang: lang,
        defaultLang: defaultLang,
        options: options,
        runtime: runtime,
        product: product ?? this.product,
        category: category ?? this.category,
        experiment: experiment ?? this.experiment,
        child: child,
      );

  bool _structureChanged(EngineScope old) =>
      lang != old.lang || defaultLang != old.defaultLang || runtime != old.runtime || !identical(product, old.product) || !identical(category, old.category) || registry != old.registry || !_sameExperiment(experiment, old.experiment) || !identical(options.currency, old.options.currency);

  static bool _sameExperiment(JsonMap? a, JsonMap? b) => identical(a, b) || (a != null && b != null && a['key'] == b['key'] && a['variant'] == b['variant'] && a['goal'] == b['goal']);

  @override
  bool updateShouldNotify(EngineScope old) => !identical(vars, old.vars) || _structureChanged(old);

  @override
  bool updateShouldNotifyDependent(EngineScope old, Set<String> dependencies) {
    if (_structureChanged(old)) return true;
    if (identical(vars, old.vars)) return false;
    for (final d in dependencies) {
      if (d == kScopeStructure) continue;
      if (!identical(vars[d], old.vars[d]) || vars.containsKey(d) != old.vars.containsKey(d)) return true;
    }
    return false;
  }
}

/// Structural equality of JSON-like values (maps, lists, scalars).
bool jsonEquals(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final e in a.entries) {
      if (!b.containsKey(e.key) || !jsonEquals(e.value, b[e.key])) return false;
    }
    return true;
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!jsonEquals(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}

/// [next] with every top-level value that equals (by value) the one in [prev] replaced by [prev]'s object, and [prev]
/// itself when nothing changed — so identity comparisons in [EngineScope] only see real changes.
Map<String, Object?> stableVars(Map<String, Object?>? prev, Map<String, Object?> next) {
  if (prev == null) return next;
  var same = prev.length == next.length;
  final out = <String, Object?>{};
  for (final e in next.entries) {
    final old = prev[e.key];
    if (prev.containsKey(e.key) && jsonEquals(old, e.value)) {
      out[e.key] = old;
    } else {
      out[e.key] = e.value;
      same = false;
    }
  }
  return same ? prev : out;
}

/// Heuristic used when a foreign block passes `{'item': json}` to a slot: products carry a price, terms a taxonomy/count.
({JsonMap? product, JsonMap? category}) entityOf(Object? item) {
  if (item is! Map) return (product: null, category: null);
  final m = item is JsonMap ? item : asMap(item);
  if (m.containsKey('price') && m.containsKey('id')) return (product: m, category: null);
  if (m.containsKey('taxonomy') || (m.containsKey('count') && m.containsKey('slug') && !m.containsKey('price'))) return (product: null, category: m);
  return (product: null, category: null);
}
