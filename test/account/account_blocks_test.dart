import 'package:appcanvas_app/core/providers.dart';
import 'package:appcanvas_app/features/account/social_sign_in.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../core/support.dart';
import 'harness.dart';

const signedIn = AuthState(status: AuthStatus.authenticated, user: testUser);

Future<void> enter(WidgetTester tester, String key, String text) async {
  await tester.enterText(find.byKey(ValueKey(key)), text);
  await tester.pump();
}

Future<void> tapKey(WidgetTester tester, String key) async {
  await tester.ensureVisible(find.byKey(ValueKey(key)));
  await tester.tap(find.byKey(ValueKey(key)));
  await tester.pumpAndSettle();
}

void main() {
  group('account.header', () {
    testWidgets('guest: prompt from props + sign-in opens the login modal', (tester) async {
      final h = Harness();
      await h.pump(tester, 'account.header', props: {'loginPrompt': {'en': 'Join us today', 'ar': 'انضم إلينا'}});
      expect(find.text('Join us today'), findsOneWidget);
      await tapKey(tester, 'account.header.signIn');
      expect(h.nav.calls, ['modal:login']);
    });

    testWidgets('member: name, email, initials; showEmail=false hides the email', (tester) async {
      final h = Harness(auth: signedIn);
      await h.pump(tester, 'account.header', props: {'showEmail': false});
      expect(find.text('Ann Lee'), findsOneWidget);
      expect(find.text('AL'), findsOneWidget);
      expect(find.text('ann@example.com'), findsNothing);
    });

    testWidgets('Arabic + text scale 1.3 renders without overflow', (tester) async {
      final h = Harness();
      await h.pump(tester, 'account.header', props: {'loginPrompt': {'en': 'Join', 'ar': 'سجّل الدخول لتجربة أفضل'}}, locale: const Locale('ar'), textScale: 1.3);
      expect(find.text('سجّل الدخول لتجربة أفضل'), findsOneWidget);
      expect(find.text('أهلاً بك'), findsOneWidget);
      // the row itself is the sign-in control: no second "Sign in" button next to the screen's own call to action
      expect(find.byType(FilledButton), findsNothing);
    });
  });

  group('auth.form', () {
    testWidgets('validation: email format, password ≥ 8 on register', (tester) async {
      final h = Harness();
      await h.pump(tester, 'auth.form', props: {'mode': 'register'});
      await enter(tester, 'auth.email', 'not-an-email');
      await enter(tester, 'auth.password', 'short');
      await tapKey(tester, 'auth.submit');
      expect(find.text('Enter a valid email address'), findsOneWidget);
      expect(find.text('Use at least 8 characters'), findsOneWidget);
      expect(h.fakeAuth.calls, isEmpty);
    });

    testWidgets('register with askPhone → AuthController.register, then replace(account)', (tester) async {
      final h = Harness();
      await h.pump(tester, 'auth.form', props: {'mode': 'register', 'askPhone': true});
      await enter(tester, 'auth.firstName', 'Ann');
      await enter(tester, 'auth.lastName', 'Lee');
      await enter(tester, 'auth.email', 'ann@example.com');
      await enter(tester, 'auth.phone', '+1 555 123 4567');
      await enter(tester, 'auth.password', 'password1');
      await tapKey(tester, 'auth.submit');
      expect(h.fakeAuth.calls, ['register:ann@example.com:Ann:Lee:+1 555 123 4567']);
      expect(h.nav.calls, ['replace:account']);
    });

    testWidgets('both: segmented switch; login error and 429 messages are shown', (tester) async {
      final h = Harness();
      await h.pump(tester, 'auth.form', props: {'mode': 'both'});
      expect(find.byKey(const ValueKey('auth.mode')), findsOneWidget);
      expect(find.byKey(const ValueKey('auth.login')), findsOneWidget);
      h.fakeAuth.failWith = apiError(401, 'appcanvas_invalid_credentials', 'The email/username or password is incorrect.');
      await enter(tester, 'auth.login', 'ann@example.com');
      await enter(tester, 'auth.password', 'wrongpass');
      await tapKey(tester, 'auth.submit');
      expect(find.text('The email/username or password is incorrect.'), findsOneWidget);
      h.fakeAuth.failWith = apiError(429, 'appcanvas_too_many_requests', 'Too many');
      await tapKey(tester, 'auth.submit');
      expect(find.text('Too many attempts. Please wait a few minutes and try again.'), findsOneWidget);
      await tapKey(tester, 'auth.submit');
      expect(h.fakeAuth.calls.last, 'login:ann@example.com:wrongpass');
      expect(h.nav.calls, ['replace:account']);
      await tester.tap(find.text('Create account').first);
      await tester.pumpAndSettle();
    });

    testWidgets('show/hide password toggle', (tester) async {
      final h = Harness();
      await h.pump(tester, 'auth.form', props: {'mode': 'login'});
      TextField field() => tester.widget<TextField>(find.descendant(of: find.byKey(const ValueKey('auth.password')), matching: find.byType(TextField)));
      expect(field().obscureText, isTrue);
      await tester.tap(find.byTooltip('Show password'));
      await tester.pump();
      expect(field().obscureText, isFalse);
    });

    testWidgets('login-only and register-only forms link to the other form (switch in place)', (tester) async {
      final h = Harness();
      await h.pump(tester, 'auth.form', props: {'mode': 'login'});
      expect(find.byKey(const ValueKey('auth.firstName')), findsNothing);
      await tester.ensureVisible(find.byKey(const ValueKey('auth.switch')));
      await tester.tap(find.byKey(const ValueKey('auth.switch')));
      await tester.pump();
      expect(find.byKey(const ValueKey('auth.firstName')), findsOneWidget);
      expect(find.text('Already have an account?'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const ValueKey('auth.switch')));
      await tester.tap(find.byKey(const ValueKey('auth.switch')));
      await tester.pump();
      expect(find.byKey(const ValueKey('auth.login')), findsOneWidget);
    });

    testWidgets('forgot password sheet sends the email', (tester) async {
      final h = Harness();
      await h.pump(tester, 'auth.form', props: {'mode': 'login'});
      await tapKey(tester, 'auth.forgot');
      await enter(tester, 'forgot.email', 'ann@example.com');
      await tapKey(tester, 'forgot.send');
      expect(h.fakeAuth.calls, ['forgot:ann@example.com']);
      expect(find.text('If an account exists for that address, a reset link has been sent.'), findsOneWidget);
    });

    testWidgets('social buttons need the prop AND the release; missing native config → friendly error', (tester) async {
      final none = Harness();
      await none.pump(tester, 'auth.form', props: {'providers': ['google', 'apple']});
      expect(find.byKey(const ValueKey('auth.social.google')), findsNothing);

      final release = {
        'auth': {'providers': ['email', 'google', 'apple'], 'clientIds': {'google': ['x.apps.googleusercontent.com']}},
      };
      final h = Harness(release: release, social: FakeSocial(error: const SocialUnavailable()));
      await h.pump(tester, 'auth.form', props: {'providers': ['google', 'apple']});
      expect(find.byKey(const ValueKey('auth.social.google')), findsOneWidget);
      expect(find.byKey(const ValueKey('auth.social.apple')), findsNothing); // Apple: iOS only
      await tapKey(tester, 'auth.social.google');
      expect(find.text('This sign-in method is not available on this device.'), findsOneWidget);
      expect(h.fakeAuth.calls, isEmpty);
    });

    testWidgets('google sign-in sends the id token', (tester) async {
      final h = Harness(release: {
        'auth': {'providers': ['google'], 'clientIds': {'google': ['x']}},
      });
      await h.pump(tester, 'auth.form', props: {'providers': ['google'], 'mode': 'login'});
      await tapKey(tester, 'auth.social.google');
      expect(h.fakeAuth.calls, ['social:google:g-token']);
    });

    testWidgets('Arabic labels, text scale 1.3', (tester) async {
      final h = Harness();
      await h.pump(tester, 'auth.form', props: {'mode': 'both', 'askPhone': true}, locale: const Locale('ar'), textScale: 1.3);
      expect(find.text('كلمة المرور'), findsOneWidget);
    });
  });

  group('profile.form', () {
    testWidgets('guest sees the sign-in prompt', (tester) async {
      final h = Harness();
      await h.pump(tester, 'profile.form');
      expect(find.text('Sign in to see this page.'), findsOneWidget);
    });

    testWidgets('saves names/phone; email change needs the current password', (tester) async {
      final h = Harness(auth: signedIn);
      await h.pump(tester, 'profile.form', textScale: 1.3);
      await enter(tester, 'profile.firstName', 'Anna');
      await tapKey(tester, 'profile.save');
      expect(h.repo.calls.single, 'update:Anna:Lee:5551234:null:null:null');
      expect(h.fakeAuth.calls, ['setUser:Anna']);

      await enter(tester, 'profile.email', 'anna@example.com');
      await tapKey(tester, 'profile.save');
      expect(find.text('Enter your current password to change your email or password'), findsOneWidget);
      await enter(tester, 'profile.currentPassword', 'oldpass123');
      await tapKey(tester, 'profile.save');
      expect(h.repo.calls.last, 'update:Anna:Lee:5551234:anna@example.com:null:oldpass123');
    });

    testWidgets('server field error is shown under the field', (tester) async {
      final h = Harness(auth: signedIn);
      await h.pump(tester, 'profile.form');
      h.repo.failWith = apiError(403, 'appcanvas_invalid_password', 'Your current password is incorrect.', data: {'field': 'currentPassword'});
      await enter(tester, 'profile.newPassword', 'newpass123');
      await enter(tester, 'profile.currentPassword', 'bad-pass');
      await tapKey(tester, 'profile.save');
      expect(find.text('Your current password is incorrect.'), findsNWidgets(2));
    });

    testWidgets('delete account asks for the password', (tester) async {
      final h = Harness(auth: signedIn);
      await h.pump(tester, 'profile.form');
      await tapKey(tester, 'profile.delete');
      expect(find.text('Delete your account?'), findsOneWidget);
      await enter(tester, 'delete.password', 'mypassword');
      await tapKey(tester, 'delete.confirm');
      expect(h.fakeAuth.calls, ['delete:mypassword']);
      expect(h.nav.calls, ['replace:account']);
    });
  });

  group('address.book', () {
    testWidgets('lists, adds with country → state picker, deletes', (tester) async {
      final h = Harness(auth: signedIn, release: {
        'store': {'defaultCountry': 'US'},
      });
      await h.pump(tester, 'address.book');
      expect(find.text('Home'), findsOneWidget);
      expect(find.text('Billing'), findsOneWidget);

      await tapKey(tester, 'address.add');
      await enter(tester, 'addr.firstName', 'Bob');
      await enter(tester, 'addr.lastName', 'Ray');
      await enter(tester, 'addr.address1', '2 Side St');
      await enter(tester, 'addr.city', 'Albany');
      await tapKey(tester, 'addr.state.US');
      await tester.tap(find.text('New York').last);
      await tester.pumpAndSettle();
      await tapKey(tester, 'addr.defaultShipping');
      await tapKey(tester, 'addr.save');
      expect(h.repo.calls.single, 'save:null:Bob:US:NY:true');
      expect(find.text('Bob Ray'), findsOneWidget);

      await tester.tap(find.byTooltip('Delete').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete').last);
      await tester.pumpAndSettle();
      expect(h.repo.calls.last, 'delete:adr_aaaaaaaa');
      expect(find.text('Home'), findsNothing);
    });

    testWidgets('guest sees sign-in prompt', (tester) async {
      final h = Harness();
      await h.pump(tester, 'address.book');
      expect(find.text('Sign in to see this page.'), findsOneWidget);
    });
  });

  group('notifications.list', () {
    testWidgets('unread dot, tap marks read + routes the deep link, mark all', (tester) async {
      final h = Harness(auth: signedIn);
      await h.pump(tester, 'notifications.list', textScale: 1.3);
      expect(find.text('Order shipped'), findsOneWidget);
      expect(find.byKey(const ValueKey('notification.dot.1')), findsOneWidget);
      expect(find.byKey(const ValueKey('notification.dot.2')), findsNothing);
      await tapKey(tester, 'notification.1');
      expect(h.repo.calls, ['read:[1]:false']);
      expect(h.nav.calls, ['open:order{id: 163}']);
      expect(find.byKey(const ValueKey('notification.dot.1')), findsNothing);
      expect(h.container.read(unreadNotificationsProvider), 0);
    });

    testWidgets('mark all as read', (tester) async {
      final h = Harness(auth: signedIn);
      await h.pump(tester, 'notifications.list');
      await tapKey(tester, 'notifications.markAll');
      expect(h.repo.calls, ['read:null:true']);
      expect(find.byKey(const ValueKey('notifications.markAll')), findsNothing);
    });
  });

  group('settings.list', () {
    final release = {
      'languages': {
        'default': 'en',
        'supported': [
          {'code': 'en', 'label': 'English'},
          {'code': 'ar', 'label': 'العربية', 'rtl': true},
        ],
      },
      'features': {'darkMode': 'user'},
      'update': {'storeUrls': {'android': 'https://play.google.com/store/apps/details?id=x'}},
    };

    testWidgets('language, theme, push toggle, rate, version; delete only for members', (tester) async {
      PackageInfo.setMockInitialValues(appName: 'a', packageName: 'p', version: '1.2.0', buildNumber: '34', buildSignature: '');
      final gw = FakePushGateway(available: true);
      final h = Harness(release: release, gateway: gw);
      await h.pump(tester, 'settings.list', props: {'rateApp': true}, textScale: 1.3);
      expect(find.text('1.2.0 (34)'), findsOneWidget);
      expect(find.byKey(const ValueKey('settings.delete')), findsNothing);

      await tapKey(tester, 'settings.language');
      await tapKey(tester, 'settings.lang.ar');
      expect(h.container.read(languageProvider), 'ar');

      await tapKey(tester, 'settings.theme');
      await tapKey(tester, 'settings.theme.dark');
      expect(h.container.read(themeModeProvider), 'dark');

      await tapKey(tester, 'settings.push');
      expect(h.container.read(pushServiceProvider).enabled, isFalse);
      expect(gw.subscribed, isEmpty);

      await tapKey(tester, 'settings.rate');
      expect(h.nav.calls, ['url:https://play.google.com/store/apps/details?id=x']);
    });

    testWidgets('rows hidden per props and forced dark-mode policy', (tester) async {
      final h = Harness(auth: signedIn, release: {
        ...release,
        'features': {'darkMode': 'dark'},
      });
      await h.pump(tester, 'settings.list', props: {'language': false, 'notifications': false, 'version': false});
      expect(find.byKey(const ValueKey('settings.language')), findsNothing);
      expect(find.byKey(const ValueKey('settings.theme')), findsNothing);
      expect(find.byKey(const ValueKey('settings.push')), findsNothing);
      expect(find.byKey(const ValueKey('settings.delete')), findsOneWidget);
    });
  });
}
