import 'dart:convert';
import 'dart:io';

import 'package:appcanvas_app/engine/expr/conditions.dart';
import 'package:appcanvas_app/engine/expr/expr.dart';
import 'package:appcanvas_app/engine/expr/l10n.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object?> _m(Object? v) => (v as Map).cast<String, Object?>();

void main() {
  group('expression fixture parity (designer/tests/fixtures/expr.json)', () {
    final file = File('test/fixtures/expr.json');
    final cases = (jsonDecode(file.readAsStringSync()) as Map)['cases'] as List;

    test('fixture has the shared cases', () => expect(cases.length, greaterThanOrEqualTo(66)));

    for (var i = 0; i < cases.length; i++) {
      final c = _m(cases[i]);
      test('#$i ${c['template']}', () {
        final scope = _m(c['scope']);
        final opts = ExprOptions(now: (c['now'] as num?)?.toInt());
        final out = c['raw'] == true ? resolveBinding(c['template'], scope, opts) : interpolate(c['template'] as String, scope, opts);
        expect(out, c['expect']);
      });
    }
  });

  group('expressions', () {
    test('raw single expression keeps the type', () {
      expect(resolveBinding('{{item.id}}', {'item': {'id': 7}}), 7);
      expect(resolveBinding(' {{ flag }} ', {'flag': true}), true);
      expect(resolveBinding('plain', {}), 'plain');
      expect(resolveBinding(12, {}), 12);
    });
    test('never throws on garbage', () {
      expect(interpolate('{{ ) ( }}', {}), '');
      expect(interpolate('{{a|||}}', {'a': 1}), '1');
      expect(interpolate('{{a.b.c.d}}', {'a': 'x'}), '');
      expect(interpolate('{{a[-1]}}', {'a': [1, 2]}), '');
    });
    test('money uses the option currency first', () {
      expect(interpolate('{{p | money}}', {'p': 1500}, const ExprOptions(currency: CurrencyFormat(symbol: 'SAR', position: 'right_space'))), '15.00\u00A0SAR');
    });
    test('referencedRoots', () => expect(referencedRoots('{{time.hour}} {{ user.name | upper }}').toList(), ['time', 'user']));
  });

  group('l10n', () {
    test('active → default → first', () {
      expect(resolveL10n({'en': 'Hi', 'ar': 'أهلاً'}, 'ar'), 'أهلاً');
      expect(resolveL10n({'en': 'Hi', 'fr': 'Salut'}, 'de'), 'Hi');
      expect(resolveL10n({'fr': 'Salut'}, 'de'), 'Salut');
      expect(resolveL10n('plain', 'ar'), 'plain');
      expect(resolveL10n(null, 'ar'), '');
      expect(isL10nMap({'url': 'x', 'w': 3}), isFalse);
    });
  });

  group('conditions', () {
    final ctx = <String, Object?>{
      'user': {'loggedIn': true, 'role': 'customer', 'ordersCount': 3},
      'cart': {'count': 0, 'total': 2500},
      'app': {'version': '1.10.2'},
      'locale': 'ar',
      'rtl': true,
      'time': {'now': '2026-12-03T12:00:00Z', 'hour': 12},
      'tags': ['a', 'b'],
      'name': 'Summer Sale',
      'flags': {'beta': 'false'},
    };
    bool ev(Object c) => evaluateCondition(c, ctx);

    test('comparison ops', () {
      expect(ev({'var': 'user.loggedIn', 'op': 'eq', 'value': true}), isTrue);
      expect(ev({'var': 'user.loggedIn', 'op': 'eq', 'value': 'true'}), isTrue);
      expect(ev({'var': 'user.role', 'op': 'neq', 'value': 'admin'}), isTrue);
      expect(ev({'var': 'user.ordersCount', 'op': 'gt', 'value': 2}), isTrue);
      expect(ev({'var': 'user.ordersCount', 'op': 'gte', 'value': '3'}), isTrue);
      expect(ev({'var': 'user.ordersCount', 'op': 'lt', 'value': 3}), isFalse);
      expect(ev({'var': 'user.ordersCount', 'op': 'lte', 'value': 3}), isTrue);
      expect(ev({'var': 'locale', 'op': 'in', 'value': ['en', 'ar']}), isTrue);
      expect(ev({'var': 'locale', 'op': 'in', 'value': 'en, ar'}), isTrue);
      expect(ev({'var': 'locale', 'op': 'nin', 'value': ['en']}), isTrue);
      expect(ev({'var': 'tags', 'op': 'contains', 'value': 'b'}), isTrue);
      expect(ev({'var': 'name', 'op': 'contains', 'value': 'sale'}), isTrue);
      expect(ev({'var': 'cart.count', 'op': 'empty'}), isTrue);
      expect(ev({'var': 'cart.total', 'op': 'notEmpty'}), isTrue);
      expect(ev({'var': 'rtl', 'op': 'truthy'}), isTrue);
      expect(ev({'var': 'flags.beta', 'op': 'falsy'}), isTrue);
    });

    test('between on numbers and ISO datetimes, inclusive and open-ended', () {
      expect(ev({'var': 'time.hour', 'op': 'between', 'value': [9, 12]}), isTrue);
      expect(ev({'var': 'time.hour', 'op': 'between', 'value': [13, 20]}), isFalse);
      expect(ev({'var': 'time.now', 'op': 'between', 'value': ['2026-12-01T00:00:00Z', '2026-12-31T23:59:59Z']}), isTrue);
      expect(ev({'var': 'time.now', 'op': 'between', 'value': ['2026-12-03T12:00:00Z', '2026-12-03T12:00:00Z']}), isTrue);
      expect(ev({'var': 'time.now', 'op': 'between', 'value': ['2027-01-01', null]}), isFalse);
      expect(ev({'var': 'time.now', 'op': 'between', 'value': ['', '2027-01-01']}), isTrue);
      expect(ev({'var': 'time.now', 'op': 'lt', 'value': '2027-06-30T23:59:00Z'}), isTrue);
      expect(ev({'var': 'time.now', 'op': 'between', 'value': [1]}), isFalse);
    });

    test('missing variables are falsy except empty/falsy/neq/nin', () {
      for (final op in ['eq', 'gt', 'gte', 'lt', 'lte', 'in', 'contains', 'notEmpty', 'truthy']) {
        expect(ev({'var': 'nope.x', 'op': op, 'value': 1}), isFalse, reason: op);
      }
      for (final op in ['empty', 'falsy', 'neq', 'nin']) {
        expect(ev({'var': 'nope.x', 'op': op, 'value': 1}), isTrue, reason: op);
      }
      expect(ev({'var': 'nope', 'op': 'between', 'value': [1, 2]}), isFalse);
    });

    test('versions compare numerically', () {
      expect(ev({'var': 'app.version', 'op': 'gt', 'value': '1.9.9'}), isTrue);
      expect(ev({'var': 'app.version', 'op': 'lt', 'value': '1.10.10'}), isTrue);
      expect(ev({'var': 'app.version', 'op': 'eq', 'value': '1.10.2'}), isTrue);
    });

    test('groups, unknown ops and garbage', () {
      expect(ev({'all': [{'var': 'rtl', 'op': 'truthy'}, {'var': 'locale', 'op': 'eq', 'value': 'ar'}]}), isTrue);
      expect(ev({'any': [{'var': 'rtl', 'op': 'falsy'}, {'var': 'locale', 'op': 'eq', 'value': 'ar'}]}), isTrue);
      expect(ev({'any': []}), isTrue);
      expect(ev({'not': {'var': 'rtl', 'op': 'truthy'}}), isFalse);
      expect(ev({'var': 'rtl', 'op': 'matches', 'value': 1}), isFalse);
      expect(ev({'op': 'eq'}), isFalse);
      expect(evaluateCondition(null, ctx), isTrue);
      expect(conditionVars({'all': [{'var': 'a', 'op': 'eq'}, {'not': {'var': 'time.now', 'op': 'empty'}}]}).toList(), ['a', 'time.now']);
    });

    test('flat dotted keys win over paths', () {
      expect(evaluateCondition({'var': 'user.loggedIn', 'op': 'eq', 'value': false}, {'user.loggedIn': false}), isTrue);
    });
  });
}
