// Design tokens (docs/ENGINE.md §4): release.theme → colours (light/dark), spacing, radius, typography scale, elevation,
// component defaults. Resolution rules match designer/src/canvas/renderer/theme.ts.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/json.dart';
import '../contracts.dart';
import '../icons.dart';

/// Loads a font family for a base style (google_fonts in the app; identity in tests). Must not throw.
typedef FontResolver = TextStyle Function(String family, TextStyle base);

const Map<String, String> _fallbackColors = {
  'primary': '#2F6BFF', 'onPrimary': '#FFFFFF', 'secondary': '#FF8A3D', 'onSecondary': '#FFFFFF', 'background': '#FFFFFF', 'surface': '#F5F6F8',
  'surfaceAlt': '#ECEEF2', 'text': '#14171F', 'textMuted': '#6B7280', 'border': '#E3E6EB', 'success': '#17A34A', 'warning': '#F59E0B', 'error': '#DC2626',
  'price': '#14171F', 'sale': '#E11D48', 'rating': '#F5A524', 'overlay': '#00000066',
};

const Map<String, List<num>> _fallbackScale = {
  // size, weight, line height
  'displayLarge': [32, 700, 1.2], 'displayMedium': [26, 700, 1.25], 'headline': [22, 700, 1.3], 'title': [18, 600, 1.35], 'subtitle': [16, 600, 1.4],
  'body': [14, 400, 1.5], 'bodySmall': [13, 400, 1.45], 'label': [12, 600, 1.3], 'caption': [11, 400, 1.3], 'button': [15, 600, 1.2], 'price': [16, 700, 1.2],
};

const Set<String> _headingVariants = {'displayLarge', 'displayMedium', 'headline', 'title'};

/// Parses a CSS colour: `#RGB`, `#RGBA`, `#RRGGBB`, `#RRGGBBAA` (CSS order: alpha last), `rgb()/rgba()` and
/// `hsl()/hsla()` (comma or space syntax, `/ alpha`, percentages). Null when invalid.
Color? parseHexColor(String v) {
  var h = v.trim();
  if (!h.startsWith('#')) return _parseFunctionColor(h);
  h = h.substring(1);
  if (h.length == 3 || h.length == 4) h = h.split('').map((c) => '$c$c').join();
  if (h.length != 6 && h.length != 8) return null;
  final n = int.tryParse(h, radix: 16);
  if (n == null) return null;
  if (h.length == 6) return Color(0xFF000000 | n);
  return Color(((n & 0xFF) << 24) | (n >> 8));
}

final RegExp _fnColorRe = RegExp(r'^(rgba?|hsla?)\(\s*([^)]*)\)$', caseSensitive: false);

Color? _parseFunctionColor(String v) {
  final m = _fnColorRe.firstMatch(v.trim());
  if (m == null) return null;
  final fn = m.group(1)!.toLowerCase();
  final parts = m.group(2)!.replaceAll('/', ' / ').split(RegExp(r'[\s,]+')).where((p) => p.isNotEmpty).toList();
  String? alphaPart;
  final slash = parts.indexOf('/');
  if (slash >= 0) {
    alphaPart = slash + 1 < parts.length ? parts[slash + 1] : null;
    parts.removeRange(slash, parts.length);
  } else if (parts.length == 4) {
    alphaPart = parts.removeLast();
  }
  if (parts.length != 3) return null;
  double? num(String s, double percentOf) {
    final pct = s.endsWith('%');
    final d = double.tryParse(pct ? s.substring(0, s.length - 1) : (s.endsWith('deg') ? s.substring(0, s.length - 3) : s));
    if (d == null || !d.isFinite) return null;
    return pct ? d / 100 * percentOf : d;
  }

  var a = 1.0;
  if (alphaPart != null) {
    final x = num(alphaPart, 1);
    if (x == null) return null;
    a = x.clamp(0.0, 1.0);
  }
  if (fn.startsWith('rgb')) {
    final r = num(parts[0], 255), g = num(parts[1], 255), b = num(parts[2], 255);
    if (r == null || g == null || b == null) return null;
    int c(double x) => x.round().clamp(0, 255);
    return Color.fromARGB((a * 255).round(), c(r), c(g), c(b));
  }
  final hue = num(parts[0], 360), sat = num(parts[1], 1), light = num(parts[2], 1);
  if (hue == null || sat == null || light == null) return null;
  return HSLColor.fromAHSL(a, ((hue % 360) + 360) % 360, sat.clamp(0.0, 1.0), light.clamp(0.0, 1.0)).toColor();
}

FontWeight fontWeightOf(num w) {
  final i = ((w.clamp(100, 900) / 100).round() - 1).clamp(0, 8);
  return FontWeight.values[i];
}

class AppTokens implements TokenSet {
  AppTokens(JsonMap theme, {required this.dark, FontResolver? font})
      : _theme = theme,
        _font = font,
        _colors = {
          ..._fallbackColors,
          for (final e in asMap(asMap(theme['colors'])[dark ? 'dark' : 'light']).entries) if (e.value is String) e.key: e.value as String,
        };

  final JsonMap _theme;
  final FontResolver? _font;
  final Map<String, String> _colors;
  final bool dark;
  final Map<String, TextStyle> _textCache = {};

  JsonMap get theme => _theme;

  /// `theme.iconSet` (docs/ICONS.md): `material` (default) | `fluent`; absent or unknown -> `material`.
  String get iconSet => normalizeIconSet(_theme['iconSet']);
  JsonMap get components => asMap(_theme['components']);
  JsonMap component(String name) => asMap(components[name]);

  /// Colour for a token or hex; null when the value is unset or unknown.
  Color? tryColor(Object? v) {
    if (v is! String || v.isEmpty) return null;
    if (v.startsWith('#') || v.startsWith('rgb') || v.startsWith('hsl')) return parseHexColor(v);
    final key = v.startsWith(r'$') ? v.substring(1) : v;
    final hex = _colors[key];
    return hex == null ? null : parseHexColor(hex);
  }

  @override
  Color color(Object? tokenOrHex, {Color? fallback}) => tryColor(tokenOrHex) ?? fallback ?? const Color(0x00000000);

  double? _lookup(Object? v, JsonMap table) {
    if (v == null || v == '') return null;
    if (v is num) return v.toDouble();
    if (v is String) {
      final key = v.startsWith(r'$') ? v.substring(1) : v;
      final t = table[key];
      if (t is num) return t.toDouble();
      return double.tryParse(v);
    }
    return null;
  }

  /// Spacing value; null when unset or unknown (distinguishes "0" from "not set").
  double? trySpace(Object? v) => _lookup(v, asMap(_theme['spacing']));
  double? tryRadius(Object? v) {
    final r = _lookup(v, asMap(asMap(_theme['shape'])['radius']));
    if (r != null) return r;
    return (v == 'pill' || v == r'$pill') ? 999 : null;
  }

  @override
  double space(Object? value) => trySpace(value) ?? 0;

  @override
  double radius(Object? value) => tryRadius(value) ?? 0;

  JsonMap _scaleEntry(String variant) {
    final scale = asMap(asMap(_theme['typography'])['scale']);
    final e = scale[variant] ?? scale['body'];
    if (e is Map) return asMap(e);
    final f = _fallbackScale[variant] ?? _fallbackScale['body']!;
    return {'size': f[0], 'weight': f[1], 'height': f[2]};
  }

  /// Font family a variant uses (heading family for display/headline/title when set).
  String? familyFor(String variant) {
    final typo = asMap(_theme['typography']);
    final heading = strOrNull(typo['headingFamily']);
    if (_headingVariants.contains(variant) && heading != null) return heading;
    return strOrNull(typo['fontFamily']);
  }

  @override
  TextStyle text(String variant) => _textCache.putIfAbsent(variant, () {
        final s = _scaleEntry(variant);
        var style = TextStyle(
          fontSize: dblOf(s['size'], 14),
          fontWeight: fontWeightOf(dblOf(s['weight'], 400)),
          height: s['height'] is num ? dblOf(s['height']) : 1.4,
          letterSpacing: s['letterSpacing'] is num ? dblOf(s['letterSpacing']) : null,
          color: textColor,
        );
        final fam = familyFor(variant);
        if (fam != null) style = _font != null ? _font(fam, style) : style.copyWith(fontFamily: fam);
        return style;
      });

  @override
  List<BoxShadow> shadow(String name) {
    final e = asMap(asMap(_theme['elevation'])[name.startsWith(r'$') ? name.substring(1) : name]);
    final op = dblOf(e['opacity']);
    if (e.isEmpty || op <= 0) return const [];
    final a = dark ? math.min(0.6, op * 2.5) : op;
    return [BoxShadow(color: Color.fromRGBO(0, 0, 0, a), offset: Offset(0, dblOf(e['y'])), blurRadius: dblOf(e['blur']), spreadRadius: dblOf(e['spread']))];
  }

  Color _c(String k) => parseHexColor(_colors[k] ?? '') ?? parseHexColor(_fallbackColors[k]!)!;

  @override
  Color get primary => _c('primary');
  @override
  Color get onPrimary => _c('onPrimary');
  @override
  Color get secondary => _c('secondary');
  Color get onSecondary => _c('onSecondary');
  @override
  Color get background => _c('background');
  @override
  Color get surface => _c('surface');
  @override
  Color get surfaceAlt => _c('surfaceAlt');
  @override
  Color get textColor => _c('text');
  @override
  Color get textMuted => _c('textMuted');
  @override
  Color get border => _c('border');
  @override
  Color get success => _c('success');
  @override
  Color get warning => _c('warning');
  @override
  Color get error => _c('error');
  @override
  Color get price => _c('price');
  @override
  Color get sale => _c('sale');
  @override
  Color get rating => _c('rating');
  Color get overlay => _c('overlay');

  @override
  double get buttonHeight => dblOf(component('button')['height'], 48);
  @override
  double get buttonRadius => tryRadius(component('button')['radius'] ?? 'md') ?? 12;
  @override
  double get inputRadius => tryRadius(component('input')['radius'] ?? 'md') ?? 12;
  @override
  double get cardRadius => tryRadius(component('card')['radius'] ?? 'md') ?? 12;
}

/// Readable foreground for a background colour (chips, badges with custom colours) — same threshold as the designer.
Color onColor(Color bg) {
  final r = (bg.r * 255).round(), g = (bg.g * 255).round(), b = (bg.b * 255).round();
  return (r * 299 + g * 587 + b * 114) / 1000 > 150 ? const Color(0xFF111111) : const Color(0xFFFFFFFF);
}
