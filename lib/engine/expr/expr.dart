// Binding expressions `{{ path.to.value | filter:arg | filter }}` (docs/ENGINE.md §5, docs/SPEC.md §5).
// Dart port of designer/src/model/expr.ts — behaviour is pinned by designer/tests/fixtures/expr.json, which the test
// suite runs case by case. No code execution: paths and a fixed filter table only; nothing here ever throws.

import 'package:characters/characters.dart';

/// Currency descriptor (bootstrap `store.currency`).
class CurrencyFormat {
  const CurrencyFormat({this.symbol = r'$', this.position = 'left', this.decimals = 2, this.thousandSeparator = ',', this.decimalSeparator = '.'});
  final String symbol;
  final String position;
  final int decimals;
  final String thousandSeparator;
  final String decimalSeparator;

  /// Parses `{symbol, position?, decimals?, thousandSeparator?, decimalSeparator?}`; null when [v] has no symbol.
  static CurrencyFormat? fromJson(Object? v) {
    if (v is! Map || v['symbol'] is! String) return null;
    return CurrencyFormat(
      symbol: v['symbol'] as String,
      position: v['position'] is String ? v['position'] as String : 'left',
      decimals: v['decimals'] is num ? (v['decimals'] as num).toInt() : 2,
      thousandSeparator: v['thousandSeparator'] is String ? v['thousandSeparator'] as String : ',',
      decimalSeparator: v['decimalSeparator'] is String ? v['decimalSeparator'] as String : '.',
    );
  }
}

class ExprOptions {
  const ExprOptions({this.now, this.currency});
  /// epoch milliseconds used by `ago` (defaults to the wall clock)
  final int? now;
  /// overrides `store.currency` from the scope
  final CurrencyFormat? currency;
}

final RegExp _exprRe = RegExp(r'\{\{([\s\S]*?)\}\}');
final RegExp _singleRe = RegExp(r'^\s*\{\{([\s\S]*?)\}\}\s*$');
final RegExp _numberRe = RegExp(r'^-?\d+(\.\d+)?$');
final RegExp _pathRe = RegExp(r'^[A-Za-z_$][\w$]*(\.[\w$]+|\[\d+\])*$');
final RegExp _indexRe = RegExp(r'\[(\d+)\]');
final RegExp _intRe = RegExp(r'^-?\d+$');
final RegExp _dateOnlyRe = RegExp(r'^\d{4}-\d{2}-\d{2}$');
final RegExp _groupRe = RegExp(r'\B(?=(\d{3})+(?!\d))');
final RegExp _dateTokenRe = RegExp('YYYY|YY|MMMM|MMM|MM|M|dddd|ddd|DD|D|HH|H|mm|ss');

const _months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
const _days = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];

/// Marker for "no value" distinct from an explicit JSON null (JS `undefined`).
class _Undefined {
  const _Undefined();
}

const Object _undef = _Undefined();

bool hasBinding(Object? v) => v is String && v.contains('{{') && v.contains('}}');

/// Splits on [sep] outside single/double quotes.
List<String> _splitOutsideQuotes(String s, String sep) {
  final out = <String>[];
  final cur = StringBuffer();
  String? q;
  for (var i = 0; i < s.length; i++) {
    final ch = s[i];
    if (q != null) {
      if (ch == q) q = null;
      cur.write(ch);
      continue;
    }
    if (ch == '"' || ch == "'") {
      q = ch;
      cur.write(ch);
      continue;
    }
    if (ch == sep) {
      out.add(cur.toString());
      cur.clear();
      continue;
    }
    cur.write(ch);
  }
  out.add(cur.toString());
  return out;
}

String _unquote(String s) {
  final t = s.trim();
  if (t.length >= 2 && ((t.startsWith('"') && t.endsWith('"')) || (t.startsWith("'") && t.endsWith("'")))) return t.substring(1, t.length - 1);
  return t;
}

/// Reads `a.b.0.c` / `a.b[0].c` from nested maps/lists. Returns null when any segment is missing.
Object? getPath(Object? root, String path) {
  final v = _getPath(root, path);
  return identical(v, _undef) ? null : v;
}

/// True when [path] resolves to a present key (even if its value is null).
bool hasPath(Object? root, String path) => !identical(_getPath(root, path), _undef);

Object? _getPath(Object? root, String path) {
  final parts = path.replaceAllMapped(_indexRe, (m) => '.${m.group(1)}').split('.').where((p) => p.isNotEmpty);
  Object? cur = root;
  for (final p in parts) {
    if (cur == null || identical(cur, _undef)) return _undef;
    if (cur is List) {
      if (p == 'length') {
        cur = cur.length;
        continue;
      }
      if (!_intRe.hasMatch(p)) return _undef;
      var i = int.parse(p);
      if (i < 0) i = cur.length + i;
      if (i < 0 || i >= cur.length) return _undef;
      cur = cur[i];
    } else if (cur is Map) {
      if (!cur.containsKey(p)) return _undef;
      cur = cur[p];
    } else if (cur is String && p == 'length') {
      cur = cur.length;
    } else {
      return _undef;
    }
  }
  return cur;
}

Object? _head(String term, Map<String, Object?> scope) {
  final t = term.trim();
  if (t.isEmpty) return _undef;
  if (t.length >= 2 && (t[0] == '"' || t[0] == "'") && t[t.length - 1] == t[0]) return t.substring(1, t.length - 1);
  if (_numberRe.hasMatch(t)) return t.contains('.') ? double.parse(t) : int.parse(t);
  if (t == 'true') return true;
  if (t == 'false') return false;
  if (t == 'null') return null;
  if (!_pathRe.hasMatch(t)) return _undef;
  return _getPath(scope, t);
}

/// JavaScript `String(number)` for finite numbers (2.0 → "2", 1.5 → "1.5").
String jsNumberText(num n) {
  if (n is int) return '$n';
  if (n.isNaN || n.isInfinite) return '';
  if (n == n.truncateToDouble() && n.abs() < 1e21) return n.toInt().toString();
  return n.toString();
}

/// Text form of a resolved value: null → "", numbers plain, booleans true/false, lists joined, Money → formatted.current,
/// objects → name/label/url.
String toText(Object? v) {
  if (v == null || identical(v, _undef)) return '';
  if (v is String) return v;
  if (v is num) return jsNumberText(v);
  if (v is bool) return v ? 'true' : 'false';
  if (v is List) return v.map(toText).where((s) => s.isNotEmpty).join(', ');
  if (v is Map) {
    final f = v['formatted'];
    if (f is Map && f['current'] is String) return f['current'] as String;
    if (v['name'] is String) return v['name'] as String;
    if (v['label'] is String) return v['label'] as String;
    if (v['url'] is String) return v['url'] as String;
  }
  return '';
}

/// JavaScript `Number(v)` subset (NaN when not numeric).
double jsNumber(Object? v) {
  if (v is num) return v.toDouble();
  if (v is bool) return v ? 1 : 0;
  if (v is String) {
    final t = v.trim();
    if (t.isEmpty) return 0;
    return double.tryParse(t) ?? double.nan;
  }
  return double.nan;
}

double _toNum(Object? v) {
  if (v is num) return v.toDouble();
  if (v is bool) return v ? 1 : 0;
  if (v is String && v.trim().isNotEmpty) return double.tryParse(v.trim()) ?? double.nan;
  return double.nan;
}

num _numOut(double n) => (n == n.truncateToDouble() && n.abs() < 9e15) ? n.toInt() : n;

bool _isEmpty(Object? v) => v == null || identical(v, _undef) || v == '' || (v is List && v.isEmpty) || (v is double && v.isNaN);

/// JavaScript Math.round (half rounds towards +infinity).
int jsRound(double n) => (n + 0.5).floor();

String formatNumber(num n, int decimals, [String thousand = ',', String dec = '.']) {
  final neg = n < 0;
  final fixed = n.abs().toStringAsFixed(decimals.clamp(0, 10));
  final parts = fixed.split('.');
  final grouped = parts[0].replaceAll(_groupRe, thousand);
  return '${neg ? '-' : ''}$grouped${parts.length > 1 ? '$dec${parts[1]}' : ''}';
}

/// Spaced positions use a non-breaking space (U+00A0), like the designer.
String formatMoney(num minor, [CurrencyFormat c = const CurrencyFormat()]) {
  final d = c.decimals;
  var div = 1;
  for (var i = 0; i < d; i++) {
    div *= 10;
  }
  final amount = formatNumber(minor / div, d, c.thousandSeparator, c.decimalSeparator);
  switch (c.position) {
    case 'right':
      return '$amount${c.symbol}';
    case 'left_space':
      return '${c.symbol}\u00A0$amount';
    case 'right_space':
      return '$amount\u00A0${c.symbol}';
    default:
      return '${c.symbol}$amount';
  }
}

/// Like JavaScript `new Date(v)`: epoch seconds (< 1e12) or ms, ISO strings (date-only strings are UTC).
DateTime? toDate(Object? v) {
  if (v is DateTime) return v;
  if (v is num) {
    final ms = v < 1e12 ? v * 1000 : v;
    return DateTime.fromMillisecondsSinceEpoch(ms.round(), isUtc: true);
  }
  if (v is String && v.trim().isNotEmpty) {
    final s = v.trim();
    if (_dateOnlyRe.hasMatch(s)) return DateTime.tryParse('${s}T00:00:00Z');
    return DateTime.tryParse(s);
  }
  return null;
}

String formatDate(DateTime date, String fmt) {
  final d = date.toUtc();
  String pad(int n) => n.toString().padLeft(2, '0');
  final day = _days[d.weekday % 7];
  final month = _months[d.month - 1];
  return fmt.replaceAllMapped(_dateTokenRe, (m) {
    switch (m.group(0)) {
      case 'YYYY':
        return '${d.year}';
      case 'YY':
        final y = '${d.year}';
        return y.substring(y.length - 2);
      case 'MMMM':
        return month;
      case 'MMM':
        return month.substring(0, 3);
      case 'MM':
        return pad(d.month);
      case 'M':
        return '${d.month}';
      case 'dddd':
        return day;
      case 'ddd':
        return day.substring(0, 3);
      case 'DD':
        return pad(d.day);
      case 'D':
        return '${d.day}';
      case 'HH':
        return pad(d.hour);
      case 'H':
        return '${d.hour}';
      case 'mm':
        return pad(d.minute);
      default:
        return pad(d.second);
    }
  });
}

String timeAgo(DateTime d, int nowMs) {
  final diff = jsRound((nowMs - d.millisecondsSinceEpoch) / 1000);
  final future = diff < 0;
  final s = diff.abs();
  if (s < 45) return 'just now';
  const units = [(31536000, 'year'), (2592000, 'month'), (604800, 'week'), (86400, 'day'), (3600, 'hour'), (60, 'minute')];
  for (final (sec, name) in units) {
    if (s >= sec) {
      final n = s ~/ sec;
      final label = '$n $name${n == 1 ? '' : 's'}';
      return future ? 'in $label' : '$label ago';
    }
  }
  return 'just now';
}

CurrencyFormat _currencyFrom(Map<String, Object?> scope, ExprOptions opts) =>
    opts.currency ?? CurrencyFormat.fromJson(getPath(scope, 'store.currency')) ?? const CurrencyFormat();

Object? _applyFilter(String name, List<String> args, Object? v, Map<String, Object?> scope, ExprOptions opts) {
  String? arg(int i) => i < args.length ? args[i] : null;
  switch (name) {
    case 'money':
      if (v is Map) return toText(v);
      final n = _toNum(v);
      return n.isNaN ? '' : formatMoney(n, _currencyFrom(scope, opts));
    case 'number':
      final n = _toNum(v);
      if (n.isNaN) return '';
      final dArg = arg(0) == null ? 0.0 : jsNumber(arg(0));
      return formatNumber(n, dArg.isNaN ? 0 : dArg.toInt());
    case 'date':
      final d = toDate(identical(v, _undef) ? null : v);
      final f = arg(0);
      return d == null ? '' : formatDate(d, (f == null || f.isEmpty) ? 'YYYY-MM-DD' : f);
    case 'ago':
      final d = toDate(identical(v, _undef) ? null : v);
      return d == null ? '' : timeAgo(d, opts.now ?? DateTime.now().millisecondsSinceEpoch);
    case 'upper':
      return toText(v).toUpperCase();
    case 'lower':
      return toText(v).toLowerCase();
    // string filters work on grapheme clusters: never split a surrogate pair / emoji (a lone surrogate makes the
    // text engine throw "string is not well-formed UTF-16")
    case 'capitalize':
      final s = toText(v);
      if (s.isEmpty) return s;
      final c = s.characters;
      return c.first.toUpperCase() + c.skip(1).string;
    case 'truncate':
      final s = toText(v);
      final len = jsNumber(arg(0));
      if (len.isNaN || len.isInfinite || len <= 0) return s;
      final c = s.characters;
      if (c.length <= len) return s;
      return '${c.take(len.toInt()).string.trimRight()}…';
    case 'default':
      return _isEmpty(v) ? (arg(0) ?? '') : v;
    case 'plural':
      final n = _toNum(v);
      final word = n == 1 ? (arg(0) ?? '') : (arg(1) ?? arg(0) ?? '');
      return word.replaceAll('#', n.isNaN ? '0' : jsNumberText(_numOut(n)));
    case 'percent':
      final n = _toNum(v);
      return n.isNaN ? '' : '${jsRound(n)}%';
    case 'join':
      return v is List ? v.map(toText).join(arg(0) ?? ', ') : toText(v);
    case 'first':
      if (v is List) return v.isEmpty ? _undef : v.first;
      if (v is String) return v.isEmpty ? '' : v.characters.first;
      return _undef;
    case 'count':
      if (v is List) return v.length;
      if (v is String) return v.length;
      if (v is Map) return v.length;
      return 0;
    case 'replace':
      final from = arg(0) ?? '';
      final to = arg(1) ?? '';
      final s = toText(v);
      return from.isEmpty ? s.characters.join(to) : s.split(from).join(to);
    default:
      return v;
  }
}

Object? _evaluate(String body, Map<String, Object?> scope, ExprOptions opts) {
  try {
    final parts = _splitOutsideQuotes(body, '|');
    var v = _head(parts.first, scope);
    for (final f in parts.skip(1)) {
      final seg = _splitOutsideQuotes(f, ':');
      v = _applyFilter(seg.first.trim(), seg.skip(1).map(_unquote).toList(), v, scope, opts);
    }
    return v;
  } catch (_) {
    return _undef;
  }
}

/// Evaluates the body of one `{{ … }}` to a raw value (null when missing).
Object? evaluate(String body, Map<String, Object?> scope, [ExprOptions opts = const ExprOptions()]) {
  final v = _evaluate(body, scope, opts);
  return identical(v, _undef) ? null : v;
}

/// Replaces every `{{ … }}` in [template] with its text value.
String interpolate(String template, Map<String, Object?> scope, [ExprOptions opts = const ExprOptions()]) {
  if (!hasBinding(template)) return template;
  return template.replaceAllMapped(_exprRe, (m) => toText(_evaluate(m.group(1)!, scope, opts)));
}

/// [interpolate] with every substituted value passed through [encode] (e.g. HTML escaping for richtext).
String interpolateEncoded(String template, Map<String, Object?> scope, ExprOptions opts, String Function(String) encode) {
  if (!hasBinding(template)) return template;
  return template.replaceAllMapped(_exprRe, (m) => encode(toText(_evaluate(m.group(1)!, scope, opts))));
}

/// Prop binding: a lone `{{x}}` yields the raw value (numbers, images, maps…), any other string interpolates.
Object? resolveBinding(Object? value, Map<String, Object?> scope, [ExprOptions opts = const ExprOptions()]) {
  if (!hasBinding(value)) return value;
  final s = value as String;
  final single = _singleRe.firstMatch(s);
  if (single != null && !single.group(1)!.contains('}}')) return evaluate(single.group(1)!, scope, opts);
  return interpolate(s, scope, opts);
}

/// Root scope names a template reads (`time` for `{{time.hour}}`) — used to decide what a node depends on.
Iterable<String> referencedRoots(String template) sync* {
  for (final m in _exprRe.allMatches(template)) {
    final h = _splitOutsideQuotes(m.group(1)!, '|').first.trim();
    final r = RegExp(r'^[A-Za-z_$][\w$]*').firstMatch(h);
    if (r != null) yield r.group(0)!;
  }
}
