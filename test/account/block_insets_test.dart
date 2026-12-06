// Geometry guard against "double padding": the screen region / node style supplies the side inset, so an account block
// must not inset its whole content horizontally on its own. The harness pumps each block in a 390-wide screen with no
// region padding: content starts at x = 0 (LTR, English) and ends at x = 390 (RTL, Arabic).
import 'package:appcanvas_app/core/json.dart';
import 'package:appcanvas_app/core/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';

const signedIn = AuthState(status: AuthStatus.authenticated, user: testUser);
const width = 390.0;

Future<void> expectEdgeToEdge(WidgetTester tester, Harness Function() harness, String type, Finder Function() target, {JsonMap props = const {}}) async {
  for (final rtl in [false, true]) {
    await harness().pump(tester, type, props: props, locale: Locale(rtl ? 'ar' : 'en'));
    final rect = tester.getRect(target().first);
    if (rtl) {
      expect(rect.right, moreOrLessEquals(width, epsilon: 0.5), reason: 'RTL: content must end at the block edge');
    } else {
      expect(rect.left, moreOrLessEquals(0, epsilon: 0.5), reason: 'LTR: content must start at the block edge');
    }
  }
}

Finder byKey(String key) => find.byKey(ValueKey(key));

void main() {
  group('no own horizontal outer padding', () {
    testWidgets('account.header has no own horizontal outer padding (guest row and member)', (tester) async {
      await expectEdgeToEdge(tester, Harness.new, 'account.header', () => byKey('account.header.signIn'));
      await expectEdgeToEdge(tester, () => Harness(auth: signedIn), 'account.header', () => byKey('account.header.avatar'));
    });

    testWidgets('auth.form has no own horizontal outer padding', (tester) async {
      await expectEdgeToEdge(tester, Harness.new, 'auth.form', () => byKey('auth.email'), props: const {'mode': 'register'});
    });

    testWidgets('profile.form has no own horizontal outer padding', (tester) async {
      await expectEdgeToEdge(tester, () => Harness(auth: signedIn), 'profile.form', () => byKey('profile.firstName'));
    });

    testWidgets('address.book has no own horizontal outer padding', (tester) async {
      await expectEdgeToEdge(tester, () => Harness(auth: signedIn), 'address.book', () => byKey('address.add'));
    });

    testWidgets('settings.list has no own horizontal outer padding', (tester) async {
      const release = {
        'languages': {
          'default': 'en',
          'supported': [
            {'code': 'en', 'label': 'English'},
            {'code': 'ar', 'label': 'العربية', 'rtl': true},
          ],
        },
      };
      await expectEdgeToEdge(
        tester,
        () => Harness(release: release),
        'settings.list',
        () => find.descendant(of: byKey('settings.language'), matching: find.byIcon(Icons.language)),
      );
    });

    testWidgets('notifications.list has no own horizontal outer padding (rows full-bleed, content at the edge)', (tester) async {
      for (final lang in ['en', 'ar']) {
        await Harness(auth: signedIn).pump(tester, 'notifications.list', locale: Locale(lang));
        final row = tester.getRect(byKey('notification.1'));
        expect(row.left, moreOrLessEquals(0, epsilon: 0.5));
        expect(row.right, moreOrLessEquals(width, epsilon: 0.5));
        final dot = tester.getRect(byKey('notification.dot.1'));
        if (lang == 'en') {
          expect(dot.left, moreOrLessEquals(0, epsilon: 0.5));
        } else {
          expect(dot.right, moreOrLessEquals(width, epsilon: 0.5));
        }
      }
    });
  });
}
