// Account area: the wishlist counter of account.stats follows the release's Wishlist switch, the sign-in form does not leave a
// "Sign-in required" shopper on the account screen, and settings.list opens the open-source licences page.
import 'package:appcanvas_app/core/models/summary.dart';
import 'package:appcanvas_app/core/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'harness.dart';

const signedIn = AuthState(status: AuthStatus.authenticated, user: testUser);

Map<String, Object?> items(List<String> kinds) => {
      'items': [for (final (i, k) in kinds.indexed) {'id': 's$i', 'kind': k}],
    };

void main() {
  group('account.stats and the Wishlist switch', () {
    Future<Harness> pumpStats(WidgetTester t, Map<String, Object?> features, List<String> kinds) async {
      final h = Harness(auth: signedIn, release: {'features': features});
      h.repo.summaryResult = const AccountSummary(ordersTotal: 12, wishlist: 5, addresses: 2);
      await h.pump(t, 'account.stats', props: items(kinds));
      return h;
    }

    testWidgets('with no switch in the release the wishlist counter is there', (t) async {
      await pumpStats(t, const {}, ['orders', 'wishlist', 'addresses']);
      expect(find.text('Wishlist'), findsOneWidget);
      expect(find.text('5'), findsOneWidget);
    });

    testWidgets('Wishlist off: the counter is gone and the others share the row', (t) async {
      await pumpStats(t, const {'wishlist': false}, ['orders', 'wishlist', 'addresses']);
      expect(find.text('Wishlist'), findsNothing);
      expect(find.text('5'), findsNothing);
      expect(find.text('Orders'), findsOneWidget);
      expect(find.text('Addresses'), findsOneWidget);
    });

    testWidgets('Wishlist off and nothing else to count: the block draws nothing', (t) async {
      await pumpStats(t, const {'wishlist': false}, ['wishlist']);
      expect(find.text('Wishlist'), findsNothing);
      expect(find.byType(InkWell), findsNothing);
    });

    testWidgets('a counter with its own action to a switched-off screen is not drawn either', (t) async {
      final h = Harness(auth: signedIn, release: {'features': {'wishlist': false}});
      await h.pump(t, 'account.stats', props: {
        'items': [
          {'id': 'a', 'kind': 'orders'},
          {'id': 'b', 'kind': 'addresses', 'label': 'My favourites', 'action': {'type': 'navigate', 'screen': 'wishlist'}},
        ],
      });
      expect(find.text('Orders'), findsOneWidget);
      expect(find.text('My favourites'), findsNothing);
    });
  });

  group('auth.form and "Sign-in required"', () {
    Future<void> signIn(WidgetTester tester, Harness h) async {
      await h.pump(tester, 'auth.form', props: {'mode': 'login'});
      await tester.enterText(find.byKey(const ValueKey('auth.login')), 'ann@example.com');
      await tester.enterText(find.byKey(const ValueKey('auth.password')), 'password1');
      await tester.ensureVisible(find.byKey(const ValueKey('auth.submit')));
      await tester.tap(find.byKey(const ValueKey('auth.submit')));
      await tester.pumpAndSettle();
    }

    testWidgets('usually a sign-in on its own screen ends on the account screen', (tester) async {
      final h = Harness();
      await signIn(tester, h);
      expect(h.fakeAuth.calls, ['login:ann@example.com:password1']);
      expect(h.nav.calls, ['replace:account']);
    });

    testWidgets('with Sign-in required the shopper is not sent to the account screen: the router\'s gate opens the first screen', (tester) async {
      final h = Harness(release: {'features': {'loginRequired': true}});
      await signIn(tester, h);
      expect(h.fakeAuth.calls, ['login:ann@example.com:password1']);
      expect(h.nav.calls, isEmpty);
    });
  });

  group('settings.list: Open source licences', () {
    const release = {
      'app': {'name': 'Tasty Corner'},
      'languages': {'default': 'en', 'supported': [{'code': 'en', 'label': 'English'}]},
    };

    testWidgets('the row is there by default and opens Flutter\'s licence page titled with the app name', (tester) async {
      PackageInfo.setMockInitialValues(appName: 'a', packageName: 'p', version: '1.2.0', buildNumber: '34', buildSignature: '');
      final h = Harness(release: release);
      await h.pump(tester, 'settings.list');
      expect(find.byKey(const ValueKey('settings.licences')), findsOneWidget);
      expect(find.text('Open source licences'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const ValueKey('settings.licences')));
      await tester.tap(find.byKey(const ValueKey('settings.licences')));
      await tester.pumpAndSettle();
      expect(find.byType(LicensePage), findsOneWidget);
      // the page is titled with the app name and shows its version
      expect(find.text('Tasty Corner'), findsWidgets);
      expect(find.textContaining('1.2.0'), findsWidgets);
    });

    testWidgets('the row can be switched off with the block\'s licences prop', (tester) async {
      final h = Harness(release: release);
      await h.pump(tester, 'settings.list', props: {'licences': false});
      expect(find.byKey(const ValueKey('settings.licences')), findsNothing);
      expect(find.text('Open source licences'), findsNothing);
    });

    testWidgets('Arabic: the row is translated', (tester) async {
      final h = Harness(release: release);
      await h.pump(tester, 'settings.list', locale: const Locale('ar'));
      expect(find.text('تراخيص المصدر المفتوح'), findsOneWidget);
    });
  });
}
