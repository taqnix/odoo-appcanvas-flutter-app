// Visibility conditions (docs/ENGINE.md §6): {all:[…]} | {any:[…]} | {not:c} | {var,op,value}. Dart port of
// designer/src/model/conditions.ts. A missing variable is falsy for every op except empty/falsy/neq/nin; `between`
// works on numbers and ISO datetimes (inclusive); dotted versions compare numerically. Never throws.
import 'package:flutter/foundation.dart';

import 'expr.dart';

final RegExp _versionRe = RegExp(r'^\d+(\.\d+){0,3}$');
final RegExp _isoRe = RegExp(r'^\d{4}-\d{2}-\d{2}');

const Set<String> kConditionOps = {'eq', 'neq', 'gt', 'gte', 'lt', 'lte', 'in', 'nin', 'contains', 'between', 'empty', 'notEmpty', 'truthy', 'falsy'};

final Set<String> _loggedOps = {};

int _cmpVersion(String a, String b) {
  final pa = a.split('.').map(int.parse).toList();
  final pb = b.split('.').map(int.parse).toList();
  for (var i = 0; i < (pa.length > pb.length ? pa.length : pb.length); i++) {
    final d = (i < pa.length ? pa[i] : 0) - (i < pb.length ? pb[i] : 0);
    if (d != 0) return d < 0 ? -1 : 1;
  }
  return 0;
}

double? _asTime(Object? v) {
  if (v is num) return v.toDouble();
  if (v is String && _isoRe.hasMatch(v)) return toDate(v)?.millisecondsSinceEpoch.toDouble();
  return null;
}

/// Orders two values: numbers, ISO dates, versions, then strings. Null when not comparable.
int? _compare(Object? a, Object? b) {
  if (a == null || b == null) return null;
  if (a is num || b is num) {
    final x = jsNumber(a), y = jsNumber(b);
    if (x.isNaN || y.isNaN) return null;
    return x == y ? 0 : (x < y ? -1 : 1);
  }
  final ta = _asTime(a), tb = _asTime(b);
  if (ta != null && tb != null) return ta == tb ? 0 : (ta < tb ? -1 : 1);
  if (a is String && b is String) {
    if (_versionRe.hasMatch(a) && _versionRe.hasMatch(b)) return _cmpVersion(a, b);
    final c = a.compareTo(b);
    return c == 0 ? 0 : (c < 0 ? -1 : 1);
  }
  return null;
}

String _jsString(Object? v) => v is num ? jsNumberText(v) : '$v';

bool _looseEq(Object? a, Object? b) {
  if (identical(a, b) || (a is! Map && a is! List && a == b)) return true;
  if (a == null || b == null) return false;
  if (a is bool || b is bool) return _jsString(a) == _jsString(b);
  if (a is num || b is num) {
    final x = jsNumber(a), y = jsNumber(b);
    return !x.isNaN && x == y;
  }
  return _jsString(a) == _jsString(b);
}

List<Object?> _asList(Object? v) {
  if (v is List) return v;
  if (v is String) return v.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
  return v == null ? const [] : [v];
}

bool _isEmptyVal(Object? v) => v == null || v == '' || v == false || (v is List && v.isEmpty) || v == 0;

/// Reads a condition variable: a flat key (`"user.loggedIn"` stored as is) or a dotted path.
Object? readVar(Map<String, Object?> ctx, String name) => ctx.containsKey(name) ? ctx[name] : getPath(ctx, name);

void _logOnce(String what) {
  if (_loggedOps.add(what) && kDebugMode) debugPrint('[appcanvas] condition: $what → false');
}

bool evaluateCondition(Object? c, Map<String, Object?> ctx) {
  if (c is! Map) return true;
  try {
    if (c.containsKey('all')) {
      final l = c['all'];
      return l is List ? l.every((x) => evaluateCondition(x, ctx)) : true;
    }
    if (c.containsKey('any')) {
      final l = c['any'];
      return l is List ? (l.isEmpty || l.any((x) => evaluateCondition(x, ctx))) : true;
    }
    if (c.containsKey('not')) return !evaluateCondition(c['not'], ctx);
    final name = c['var'];
    if (name is! String) return false;
    final v = readVar(ctx, name);
    final want = c['value'];
    switch (c['op']) {
      case 'eq':
        return _looseEq(v, want);
      case 'neq':
        return !_looseEq(v, want);
      case 'gt':
        final r = _compare(v, want);
        return r != null && r > 0;
      case 'gte':
        final r = _compare(v, want);
        return r != null && r >= 0;
      case 'lt':
        final r = _compare(v, want);
        return r != null && r < 0;
      case 'lte':
        final r = _compare(v, want);
        return r != null && r <= 0;
      case 'in':
        return v != null && _asList(want).any((w) => _looseEq(v, w));
      case 'nin':
        return !_asList(want).any((w) => _looseEq(v, w));
      case 'contains':
        if (v is List) return v.any((x) => _looseEq(x, want));
        return v is String && want != null && v.toLowerCase().contains(_jsString(want).toLowerCase());
      case 'between':
        if (want is! List || want.length < 2) return false;
        final from = want[0], to = want[1];
        final openLo = from == null || from == '';
        final openHi = to == null || to == '';
        final lo = openLo ? null : _compare(v, from);
        final hi = openHi ? null : _compare(v, to);
        if ((!openLo && lo == null) || (!openHi && hi == null)) return false;
        return (lo == null || lo >= 0) && (hi == null || hi <= 0);
      case 'empty':
        return _isEmptyVal(v);
      case 'notEmpty':
        return !_isEmptyVal(v);
      case 'truthy':
        return !_isEmptyVal(v) && v != 'false' && v != '0';
      case 'falsy':
        return _isEmptyVal(v) || v == 'false' || v == '0';
      default:
        _logOnce('unknown op "${c['op']}"');
        return false;
    }
  } catch (_) {
    return false;
  }
}

/// Every variable name a condition reads (for dependency tracking, e.g. whether it needs the 30 s time tick).
Iterable<String> conditionVars(Object? c) sync* {
  if (c is! Map) return;
  for (final k in const ['all', 'any']) {
    final l = c[k];
    if (l is List) {
      for (final x in l) {
        yield* conditionVars(x);
      }
    }
  }
  if (c.containsKey('not')) yield* conditionVars(c['not']);
  if (c['var'] is String) yield c['var'] as String;
}
