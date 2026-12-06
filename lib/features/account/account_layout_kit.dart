// Shared helpers of the account page layout blocks (account.header variants, account.stats, account.orderTracker, menu.list tiles):
// the node's own style, automatic text colours, count formatting, localised defaults. Docs: docs/ACCOUNT_LAYOUTS.md, docs/ENGINE.md.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/json.dart';
import '../../engine/contracts.dart';
import '../../engine/registry.g.dart';
import '../../engine/screen/sticky.dart' show derivedFrom;
import '../../engine/render/node_view.dart' show NodeContextImpl;
import '../../engine/render/style_box.dart' show edgeInsetsOf, fillOf;
import '../../engine/theme/tokens.dart' show AppTokens;
import 'account_strings.dart';

/// The node's `style` with the tablet override merged (what [NodeContext.styled] draws).
JsonMap nodeStyle(NodeContext n) => _styleOf(n.node, n.isTablet);

JsonMap _styleOf(Node node, bool tablet) {
  final s = node.style;
  if (!tablet) return s;
  final t = asMap(asMap(node.responsive?['tablet'])['style']);
  return t.isEmpty ? s : {...s, ...t};
}

/// True when the node's own style paints something behind the content (colour, gradient or image).
bool hasOwnBackground(NodeContext n) {
  final bg = nodeStyle(n)['background'];
  if (bg == null || bg == '') return false;
  if (bg is String) return bg.trim().isNotEmpty;
  return bg is Map && bg.isNotEmpty;
}

/// Mean colour of whatever the node's style paints behind the content, like the designer's `sampleBackground`: a solid colour as is, a
/// gradient as the mean of its stops, transparent parts laid over mid grey, an image as a dark tone. Null when nothing is painted.
Color? ownBackgroundColor(NodeContext n, TokenSet t) {
  final f = fillOf(nodeStyle(n)['background'], t);
  Color over(Color c) => c.a >= 1 ? c : Color.alphaBlend(c, const Color(0xFF808080));
  Color? c = f.color;
  if (c != null) return c.a <= 0 ? null : over(c);
  final g = f.gradient;
  final colors = g is LinearGradient ? g.colors : (g is RadialGradient ? g.colors : null);
  if (colors != null && colors.isNotEmpty) return meanColor([for (final x in colors) over(x)]);
  if (f.image != null) return const Color(0xFF2B2B2B);
  return null;
}

Color meanColor(List<Color> colors) {
  if (colors.isEmpty) return const Color(0x00000000);
  double r = 0, g = 0, b = 0, a = 0;
  for (final c in colors) {
    r += c.r;
    g += c.g;
    b += c.b;
    a += c.a;
  }
  final k = colors.length;
  return Color.from(alpha: a / k, red: r / k, green: g / k, blue: b / k);
}

double _contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

/// Light text on dark or coloured backgrounds, theme text otherwise: whichever of white / the theme text / near-black reads best on
/// [bg] (white wins near-ties: the light-on-colour look is the intended one for brand colours). Same rule as the designer.
Color autoTextColor(Color? bg, Color themeText) {
  if (bg == null) return themeText;
  Color best = Colors.white;
  var bestRatio = _contrast(best, bg);
  for (final c in [themeText, const Color(0xFF111111)]) {
    final r = _contrast(c, bg);
    if (r > bestRatio + 0.5) {
      best = c;
      bestRatio = r;
    }
  }
  return best;
}

/// Text colours on top of a panel: [strong] for names and values, [soft] (80 %) for secondary lines; [onDark] = light text, which
/// also decides the tints of buttons and pills.
class TextInk {
  const TextInk(this.strong, this.soft, {this.onDark = false});
  final Color strong;
  final Color soft;
  final bool onDark;

  /// [custom] = the node's `textColor`; [background] = what the text sits on (null = the page / a theme surface: theme text).
  static TextInk of(TokenSet t, {Color? custom, Color? background}) {
    if (custom == null && background == null) return TextInk(t.textColor, t.textMuted);
    final fg = custom ?? autoTextColor(background, t.textColor);
    return TextInk(fg, fg.withValues(alpha: 0.8), onDark: _isLight(fg));
  }

  static bool _isLight(Color c) => (c.r * 255 * 299 + c.g * 255 * 587 + c.b * 255 * 114) / 1000 > 150;
}

/// `n.styled` for a block that may paint a panel of its own (the hero gradient, the card surface): the node's padding moves INSIDE the
/// panel, as in the designer where panel and node style are one box. [fallback] is the padding of the sides the node leaves unset.
/// An edge-to-edge screen derives the first node with the status-bar height added to its top padding (and writes all four sides):
/// the decision "did the node set this side" is made on the ORIGINAL node and the inset is added on top.
Widget styledWithPanel(NodeContext n, BuildContext context, {required bool panel, required EdgeInsetsDirectional fallback, required Widget Function(EdgeInsetsDirectional padding) builder}) {
  final t = context.tokens;
  final original = derivedFrom[n.node];
  final raw = _styleOf(original ?? n.node, n.isTablet)['padding'];
  final own = edgeInsetsOf(raw, t) ?? EdgeInsetsDirectional.zero;
  final drawn = edgeInsetsOf(nodeStyle(n)['padding'], t) ?? EdgeInsetsDirectional.zero;
  final inset = original == null ? 0.0 : (drawn.top - own.top).clamp(0.0, 1000.0);
  bool has(String side) => raw is Map ? (raw[side] != null && raw[side] != '') : (raw != null && raw != '');
  double pick(String side, double mine, double other) => has(side) ? mine : other;
  if (panel && n is NodeContextImpl && (raw != null && raw != '' || inset > 0)) {
    final merged = EdgeInsetsDirectional.fromSTEB(
      pick('start', own.start, fallback.start),
      pick('top', own.top, fallback.top) + inset,
      pick('end', own.end, fallback.end),
      pick('bottom', own.bottom, fallback.bottom),
    );
    return n.styledWith({...n.style}..remove('padding'), builder(merged));
  }
  // the node pads the sides it sets; the block adds [fallback] on the others
  return n.styled(builder(EdgeInsetsDirectional.fromSTEB(pick('start', 0, fallback.start), pick('top', 0, fallback.top), pick('end', 0, fallback.end), pick('bottom', 0, fallback.bottom))));
}

/// Radius of a theme token in px (`md`, `lg` …), [fallback] when the theme does not define it.
double radiusToken(TokenSet t, String name, double fallback) {
  if (t is AppTokens) return t.tryRadius(name) ?? fallback;
  return t.radius(name);
}

/// Number for a badge / stat: `99+` above 99, never negative.
String countText(int n) => n > 99 ? '99+' : '${n < 0 ? 0 : n}';

/// A designer text prop, or the app's own localised default when the prop was never set (absent, empty or still the registry's English
/// default; [emptyHides]: an empty string is kept as "no text") — so an Arabic app without translated labels still reads Arabic.
String labelOf(NodeContext n, BuildContext context, String prop, String key, {Map<String, Object?> args = const {}, bool emptyHides = false}) {
  final raw = n.raw(prop);
  final def = kComponentProps[n.node.type]?[prop]?.def;
  // a title the designer cleared on purpose stays empty (the block then has no heading)
  if (emptyHides && raw is String && raw.trim().isEmpty && raw != def) return '';
  if (raw == null || (raw is String && (raw.trim().isEmpty || raw == def))) return at(context, key, args: args);
  final text = n.text(prop);
  return text.trim().isEmpty ? at(context, key, args: args) : text;
}

/// Same for a value inside a list item (stats / tracker rows): the item's own text, else [fallback].
String itemLabel(NodeContext n, Object? value, String fallback) {
  if (value == null) return fallback;
  final text = n.tr(value);
  return text.trim().isEmpty ? fallback : text;
}

/// "March 2026" in the app language (en_US when the language has no date data, ISO as the last resort).
String monthYear(BuildContext context, DateTime date) {
  final tag = Localizations.maybeLocaleOf(context)?.toLanguageTag() ?? 'en-US';
  for (final locale in [tag, 'en_US']) {
    try {
      return DateFormat.yMMMM(locale).format(date);
    } catch (_) {
      // date symbols of this locale are not loaded
    }
  }
  return '${date.year}-${date.month.toString().padLeft(2, '0')}';
}

/// Number prop → double (strings parsed, NaN / infinity / garbage = null).
double? numberProp(Object? v) {
  final d = v is num ? v.toDouble() : (v is String ? double.tryParse(v.trim()) : null);
  return d == null || !d.isFinite ? null : d;
}

/// `lo..hi` clamp of a number prop; null when unset or not a number.
double? clampedProp(Object? v, double lo, double hi) {
  final d = numberProp(v);
  return d == null ? null : math.min(hi, math.max(lo, d));
}

/// Large text settings: the two-button rows stack instead of squeezing.
bool largeText(BuildContext context) => MediaQuery.textScalerOf(context).scale(14) > 18;
