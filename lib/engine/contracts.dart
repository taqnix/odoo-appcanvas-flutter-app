// The ENGINE CONTRACT: everything a block (a widget that renders one registry component) may use. The ENGINE workstream
// implements NodeContext/TokenSet/ScreenNavigator; feature workstreams only call them. Semantics are defined in
// docs/ENGINE.md (props, tokens, expressions, conditions, actions, data) — read it before writing a block.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/json.dart';
import '../core/models/catalog.dart';
import '../core/models/common.dart';

/// Immutable node of a compiled screen (docs/SPEC.md §2-§3). Tablet overrides are already merged by [NodeContext].
class Node {
  const Node({required this.id, required this.type, this.props = const {}, this.style = const {}, this.children = const [], this.slots = const {}, this.visible, this.action, this.responsive});
  final String id;
  final String type;
  final JsonMap props;
  final JsonMap style;
  final List<Node> children;
  final Map<String, List<Node>> slots;
  /// Condition tree (docs/ENGINE.md §6) — evaluated by the engine, blocks never need it.
  final JsonMap? visible;
  /// Node-level tap action (also available as prop `action` on interactive components).
  final JsonMap? action;
  /// {tablet:{props:{…},style:{…}}}
  final JsonMap? responsive;

  factory Node.fromJson(JsonMap j) => Node(
        id: str(j['id']),
        type: str(j['type']),
        props: asMap(j['props']),
        style: asMap(j['style']),
        children: [for (final c in asMapList(j['children'])) Node.fromJson(c)],
        slots: {for (final e in asMap(j['slots']).entries) e.key: [for (final c in asMapList(e.value)) Node.fromJson(c)]},
        visible: j['visible'] is Map ? asMap(j['visible']) : null,
        action: j['action'] is Map ? asMap(j['action']) : null,
        responsive: j['responsive'] is Map ? asMap(j['responsive']) : null,
      );
}

/// What a block receives. ALWAYS read props through it: it merges tablet overrides and resolves `$tokens`, `{{expressions}}`
/// and per-language maps. Instances are cheap and rebuilt with the node.
abstract class NodeContext {
  Node get node;
  BuildContext get context;

  // ---- props -------------------------------------------------------------------------------------------------------
  /// Prop as stored (tablet override merged, nothing resolved).
  Object? raw(String name);
  /// Prop after `{{expr}}` evaluation; a value that is exactly one expression keeps its type (num/bool/map/list).
  Object? value(String name);
  /// Translatable text: per-language map → current language (fallback default → first), then `{{expr}}` interpolation.
  String text(String name, {String fallback = ''});
  /// Same as [text] for an arbitrary value (list-item props such as slide titles).
  String tr(Object? l10nOrString);
  /// `{{ path | filter }}` interpolation of a string with the node's scope.
  String interpolate(String template);
  bool flag(String name, {bool fallback = false});
  num number(String name, {num fallback = 0});
  /// enum prop value (e.g. variant, layout)
  String option(String name, {String fallback = ''});
  /// `$primary`, `#RRGGBB[AA]`, … (null when unset)
  Color? color(String name);
  Color? colorOf(Object? value);
  Img? image(String name);
  Img? imageOf(Object? value);
  IconData? icon(String name);
  IconData? iconOf(Object? name);
  /// raw action map (run it with [run])
  JsonMap? action(String name);
  /// list props (slides, items, …) as raw maps
  List<JsonMap> list(String name);

  // ---- structure ---------------------------------------------------------------------------------------------------
  /// Built children of the default slot (conditions applied, errors isolated).
  List<Widget> children();
  /// Built nodes of a named template slot (e.g. `item`, `empty`) with extra scope variables, e.g. {'item': json, 'index': 3}.
  List<Widget> slot(String name, {JsonMap scope = const {}});
  /// Wraps [child] in the universal style box (margin, size, flex, background, radius, border, shadow, opacity, padding).
  /// Every block must return `n.styled(...)` as its outermost widget unless it renders nothing.
  Widget styled(Widget child);

  // ---- scope & environment -----------------------------------------------------------------------------------------
  /// Reads a scope path: scope('item.name'), scope('params.id'), scope('product.price.formatted.current'), scope('user.loggedIn'), scope('vars.x').
  Object? scope(String path);
  /// Nearest product in scope (repeater `item`, data block alias, or the product screen's `product`) — a [ProductDetail] on the product screen.
  Product? get productScope;
  Term? get categoryScope;
  String get screenSlug;
  String get screenKind;
  bool get isTablet;
  bool get isDark;
  bool get isRtl;
  /// active language code (en, ar, …)
  String get lang;

  // ---- behaviour ---------------------------------------------------------------------------------------------------
  /// Runs an action map (docs/ENGINE.md §7). Errors are shown as a toast; never throws.
  Future<void> run(JsonMap? action, {JsonMap scope = const {}});
  /// Analytics event with this node's id attached.
  void track(String event, {JsonMap props = const {}});
}

typedef NodeBuilder = Widget Function(BuildContext context, NodeContext n);

/// type → builder. Unknown types render nothing (the engine logs them once).
class NodeRegistry {
  final Map<String, NodeBuilder> _builders = {};
  void register(String type, NodeBuilder builder) => _builders[type] = builder;
  NodeBuilder? lookup(String type) => _builders[type];
  bool has(String type) => _builders.containsKey(type);
  Iterable<String> get types => _builders.keys;
}

// ---------------------------------------------------------------------------------------------------------------------
// Navigation (go_router behind it; implemented by the engine)
// ---------------------------------------------------------------------------------------------------------------------
abstract class ScreenNavigator {
  /// Opens a screen by slug (`product`, `cart`, a custom slug …) with route params (`id`, `q`, `slug`).
  void open(String slug, {Map<String, Object?> params = const {}});
  void replace(String slug, {Map<String, Object?> params = const {}});
  /// Opens the screen as a full-height bottom sheet and completes when it closes.
  Future<T?> modal<T>(String slug, {Map<String, Object?> params = const {}});
  void back();
  /// Only http(s), tel, mailto, sms, whatsapp are allowed (docs/ENGINE.md §7).
  Future<void> openUrl(String url, {bool inApp = true});
  void openProduct(int id);
  void openCategory(int id);
  void openSearch([String? query]);
  void openCart();
}

final screenNavigatorProvider = Provider<ScreenNavigator>((ref) => throw UnimplementedError('ScreenNavigator is provided by the engine'));

extension ScreenNavContext on BuildContext {
  ScreenNavigator get nav => ProviderScope.containerOf(this, listen: false).read(screenNavigatorProvider);
}

// ---------------------------------------------------------------------------------------------------------------------
// Design tokens (theme JSON → widgets). Installed on ThemeData by the engine.
// ---------------------------------------------------------------------------------------------------------------------
abstract class TokenSet {
  /// "$primary" | "primary" | "#RRGGBB" | "#RRGGBBAA"
  Color color(Object? tokenOrHex, {Color? fallback});
  /// px number or spacing token ("$md", "md")
  double space(Object? value);
  /// px number or radius token ("$lg", "pill")
  double radius(Object? value);
  /// displayLarge | displayMedium | headline | title | subtitle | body | bodySmall | label | caption | button | price
  TextStyle text(String variant);
  /// none | sm | md | lg
  List<BoxShadow> shadow(String name);
  Color get primary;
  Color get onPrimary;
  Color get secondary;
  Color get background;
  Color get surface;
  Color get surfaceAlt;
  Color get textColor;
  Color get textMuted;
  Color get border;
  Color get success;
  Color get warning;
  Color get error;
  Color get price;
  Color get sale;
  Color get rating;
  /// component defaults from theme.components
  double get buttonHeight;
  double get buttonRadius;
  double get inputRadius;
  double get cardRadius;
}

class TokenExtension extends ThemeExtension<TokenExtension> {
  const TokenExtension(this.set);
  final TokenSet set;
  @override
  TokenExtension copyWith({TokenSet? set}) => TokenExtension(set ?? this.set);
  @override
  TokenExtension lerp(ThemeExtension<TokenExtension>? other, double t) => t < 0.5 ? this : (other as TokenExtension? ?? this);
}

extension TokensContext on BuildContext {
  TokenSet get tokens => Theme.of(this).extension<TokenExtension>()!.set;
}

/// Floating toast (SnackBar). tone: neutral | success | error
void showToast(BuildContext context, String message, {String tone = 'neutral'}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null || message.isEmpty) return;
  final t = Theme.of(context).extension<TokenExtension>()?.set;
  final bg = switch (tone) { 'success' => t?.success, 'error' => t?.error, _ => null };
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message), behavior: SnackBarBehavior.floating, backgroundColor: bg, duration: const Duration(seconds: 3)));
}
