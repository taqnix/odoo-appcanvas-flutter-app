// Account page layout blocks (docs/ACCOUNT_LAYOUTS.md, docs/ENGINE.md "Account layout blocks"): account.header variants, account.stats,
// account.orderTracker and the new menu.list options, through the real engine (NodeView + StyleBox + ActionRunner) with fake
// repositories. Variants, guest vs member, summary states, navigation with params, RTL, dark mode, text scale.
import 'dart:async';

import 'package:appcanvas_app/core/json.dart';
import 'package:appcanvas_app/core/models/account.dart';
import 'package:appcanvas_app/core/models/cart.dart';
import 'package:appcanvas_app/core/models/common.dart';
import 'package:appcanvas_app/core/models/summary.dart';
import 'package:appcanvas_app/core/providers.dart';
import 'package:appcanvas_app/engine/contracts.dart';
import 'package:appcanvas_app/engine/render/node_view.dart' show ActionGuard;
import 'package:appcanvas_app/engine/screen/screen_host.dart' show edgeToEdgeBackdrop;
import 'package:appcanvas_app/engine/theme/tokens.dart' show AppTokens;
import 'package:appcanvas_app/features/account/account_header.dart' show resolveGreeting;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../engine/actions_test.dart' show FakeAnalytics, FakeNav;
import '../engine/harness.dart' as eh;
import 'harness.dart' show FakeAccountRepo;

const _ann = User(id: 7, email: 'ann@example.com', firstName: 'Ann', lastName: 'Lee', displayName: 'Ann Lee');
const _bare = User(id: 9, email: 'zed@example.com');

AccountSummary _summary({int orders = 12, Map<String, int> by = const {'pending': 1, 'processing': 3, 'completed': 7}, int wishlist = 5, int addresses = 2, int unread = 4, DateTime? since}) =>
    AccountSummary(
      ordersTotal: orders,
      ordersByStatus: {for (final s in kSummaryStatuses) s: by[s] ?? 0},
      wishlist: wishlist,
      addresses: addresses,
      notificationsUnread: unread,
      memberSince: since ?? DateTime(2024, 3, 14),
    );

class _Auth extends AuthController {
  _Auth(this.start);
  final User? start;
  @override
  AuthState build() => start == null ? const AuthState(status: AuthStatus.guest) : AuthState(status: AuthStatus.authenticated, user: start);
}

class _Cart extends CartController {
  _Cart(this.count);
  final int count;
  @override
  AsyncValue<Cart> build() => AsyncData(Cart(count: count));
}

class _Wish extends WishlistController {
  @override
  WishlistState build() => const WishlistState(loaded: true);
}

/// One scenario: who is signed in, what /me/summary answers, the local cart.
class Env {
  Env({this.user = _ann, AccountSummary? summary, this.cart = 0}) {
    repo.summaryResult = summary ?? _summary();
  }
  final User? user;
  final int cart;
  final repo = FakeAccountRepo();
  final nav = FakeNav();
  List<Override> get overrides => [
        authProvider.overrideWith(() => _Auth(user)),
        cartProvider.overrideWith(() => _Cart(cart)),
        wishlistProvider.overrideWith(_Wish.new),
        accountRepositoryProvider.overrideWithValue(repo),
        screenNavigatorProvider.overrideWithValue(nav),
        analyticsProvider.overrideWithValue(FakeAnalytics()),
      ];
}

Future<Env> pump(
  WidgetTester t,
  List<JsonMap> nodes, {
  Env? env,
  bool rtl = false,
  bool dark = false,
  double textScale = 1,
  Locale? locale,
  String iconSet = 'material',
  Size size = const Size(390, 844),
}) async {
  final e = env ?? Env();
  ActionGuard.reset();
  await t.pumpWidget(const SizedBox.shrink());
  await eh.pumpNodes(t, nodes, overrides: e.overrides, rtl: rtl, dark: dark, textScale: textScale, locale: locale ?? (rtl ? const Locale('ar') : null), iconSet: iconSet, size: size);
  await t.pumpAndSettle();
  return e;
}

JsonMap header(Map<String, Object?> props, {Map<String, Object?> style = const {}}) => {'id': 'h', 'type': 'account.header', 'props': props, if (style.isNotEmpty) 'style': style};
JsonMap stats(Map<String, Object?> props, {Map<String, Object?> style = const {}}) => {'id': 's', 'type': 'account.stats', 'props': props, if (style.isNotEmpty) 'style': style};
JsonMap tracker(Map<String, Object?> props, {Map<String, Object?> style = const {}}) => {'id': 't', 'type': 'account.orderTracker', 'props': props, if (style.isNotEmpty) 'style': style};
JsonMap menu(Map<String, Object?> props) => {'id': 'm', 'type': 'menu.list', 'props': props};

List<Map<String, Object?>> statItems(List<String> kinds) => [for (final (i, k) in kinds.indexed) {'id': 's$i', 'kind': k}];
List<Map<String, Object?>> trackerSteps([List<String> statuses = const ['pending', 'processing', 'completed', 'refunded']]) => [for (final (i, s) in statuses.indexed) {'id': 't$i', 'status': s}];

Finder key(String k) => find.byKey(ValueKey(k));
Color? textColor(WidgetTester t, String text) => t.widget<Text>(find.text(text)).style?.color;
Size sizeOf(WidgetTester t, String k) => t.getSize(key(k));

void main() {
  setUp(ActionGuard.reset);

  // =================================================================================================================
  group('resolveGreeting', () {
    test('{name} is the first name, else the full name', () {
      expect(resolveGreeting('Welcome back, {name}', _ann), 'Welcome back, Ann');
      expect(resolveGreeting('Hi {name}!', const User(id: 1, email: 'a@b.co', displayName: 'Ann Lee')), 'Hi Ann Lee!');
    });
    test('with no name the placeholder goes away together with its separator', () {
      expect(resolveGreeting('Welcome back, {name}', _bare), 'Welcome back');
      expect(resolveGreeting('Welcome back - {name}', _bare), 'Welcome back');
      expect(resolveGreeting('{name}, welcome back', _bare), 'Welcome back');
      expect(resolveGreeting('Hi {name}!', _bare), 'Hi!');
      expect(resolveGreeting('{name}', _bare), '');
      expect(resolveGreeting('   ', _ann), '');
    });
  });

  // =================================================================================================================
  group('account.header', () {
    testWidgets('row (default, also for an unknown variant) is the classic look: avatar 56, name, email, no edit button, no greeting', (t) async {
      await pump(t, [header({})]);
      expect(find.text('Ann Lee'), findsOneWidget);
      expect(find.text('ann@example.com'), findsOneWidget);
      expect(find.text('AL'), findsOneWidget);
      expect(sizeOf(t, 'account.header.avatar'), const Size(56, 56));
      expect(key('account.header.edit'), findsNothing);
      expect(find.text('Member since March 2024'), findsNothing);
      await pump(t, [header({'variant': 'banana'})]);
      expect(sizeOf(t, 'account.header.avatar'), const Size(56, 56));
      expect(t.takeException(), isNull);
    });

    testWidgets('default avatar sizes per variant, avatarSize clamps to 40..120 and garbage is ignored', (t) async {
      for (final (variant, size) in const [('row', 56.0), ('card', 56.0), ('hero', 88.0), ('centered', 96.0), ('compact', 40.0)]) {
        await pump(t, [header({'variant': variant})]);
        expect(sizeOf(t, 'account.header.avatar'), Size(size, size), reason: variant);
      }
      for (final (v, size) in [(300, 120.0), (10, 40.0), (72, 72.0), ('64', 64.0), ('big', 56.0), (double.nan, 56.0), (null, 56.0)]) {
        await pump(t, [header({'avatarSize': v})]);
        expect(sizeOf(t, 'account.header.avatar'), Size(size, size), reason: '$v');
      }
    });

    testWidgets('avatarShape: circle by default, rounded = rounded square, unknown = circle', (t) async {
      BoxDecoration deco() => t.widget<Container>(key('account.header.avatar')).decoration! as BoxDecoration;
      await pump(t, [header({})]);
      expect(deco().shape, BoxShape.circle);
      await pump(t, [header({'avatarShape': 'rounded'})]);
      expect(deco().shape, BoxShape.rectangle);
      expect(deco().borderRadius, BorderRadius.circular(56 * 0.28));
      await pump(t, [header({'avatarShape': 'hexagon'})]);
      expect(deco().shape, BoxShape.circle);
    });

    testWidgets('showAvatar false and showEmail false hide them', (t) async {
      await pump(t, [header({'showAvatar': false, 'showEmail': false})]);
      expect(key('account.header.avatar'), findsNothing);
      expect(find.text('ann@example.com'), findsNothing);
      expect(find.text('Ann Lee'), findsOneWidget);
    });

    testWidgets('card: its own surface (radius lg, padding 16) when the node has no background; none when it has one', (t) async {
      await pump(t, [header({'variant': 'card'})]);
      final deco = t.widgetList<DecoratedBox>(find.ancestor(of: find.text('Ann Lee'), matching: find.byType(DecoratedBox))).map((d) => d.decoration).whereType<BoxDecoration>();
      expect(deco.any((d) => d.color == const Color(0xFFF5F6F8) && d.borderRadius == BorderRadiusDirectional.circular(20)), isTrue);
      expect(t.getRect(key('account.header.avatar')).left, 16, reason: 'padding 16 inside the card');
      await pump(t, [header({'variant': 'card'}, style: {'background': '#FFF1C9', 'padding': 20})]);
      final deco2 = t.widgetList<DecoratedBox>(find.ancestor(of: find.text('Ann Lee'), matching: find.byType(DecoratedBox))).map((d) => d.decoration).whereType<BoxDecoration>();
      expect(deco2.where((d) => d.color == const Color(0xFFF5F6F8)), isEmpty, reason: 'the node paints the background itself');
      expect(deco2.where((d) => d.color == const Color(0xFFFFF1C9)), hasLength(1));
    });

    testWidgets('hero: primary gradient panel with light text, ring avatar 88, name headline; own padding moves inside the panel', (t) async {
      await pump(t, [header({'variant': 'hero', 'showMemberSince': true, 'showEditButton': true, 'greeting': 'Welcome back, {name}'})]);
      final gradient = t.widgetList<DecoratedBox>(find.byType(DecoratedBox)).map((d) => d.decoration).whereType<BoxDecoration>().where((d) => d.gradient != null);
      expect(gradient, hasLength(1));
      expect((gradient.single.gradient! as LinearGradient).colors.first, const Color(0xFF2F6BFF));
      expect(textColor(t, 'Ann Lee'), Colors.white);
      expect(find.text('Welcome back, Ann'), findsOneWidget);
      expect(find.text('Member since March 2024'), findsOneWidget);
      expect(find.text('Edit profile'), findsOneWidget);
      expect(sizeOf(t, 'account.header.avatar'), const Size(88, 88));
      // the panel's default padding: 16 sides
      expect(t.getRect(key('account.header.avatar')).left, 16);
      // a node padding goes inside the panel (the gradient covers it)
      await pump(t, [header({'variant': 'hero'}, style: {'padding': {'start': 30, 'end': 30, 'top': 40, 'bottom': 40}})]);
      expect(t.getRect(key('account.header.avatar')).left, 30);
      expect(t.getRect(key('account.header.avatar')).top, moreOrLessEquals(40, epsilon: 0.5));
      final bg = t.getRect(find.byWidgetPredicate((w) => w is DecoratedBox && w.decoration is BoxDecoration && (w.decoration as BoxDecoration).gradient != null));
      expect(bg.top, 0);
      expect(bg.left, 0);
    });

    testWidgets('hero: a node that sets only the top padding (an edge-to-edge screen adds the status bar) keeps the layout\'s side and bottom padding', (t) async {
      await pump(t, [header({'variant': 'hero'}, style: {'padding': {'top': 50}})]);
      final avatar = t.getRect(key('account.header.avatar'));
      expect(avatar.left, 16);
      expect(avatar.top, moreOrLessEquals(50, epsilon: 0.5));
      final panel = t.getRect(find.byWidgetPredicate((w) => w is DecoratedBox && w.decoration is BoxDecoration && (w.decoration as BoxDecoration).gradient != null));
      expect(panel.height, moreOrLessEquals(50 + 88 + 24, epsilon: 20));
      expect(panel.top, 0);
    });

    testWidgets('hero keeps the node radius on the bottom corners only (the top ones are square)', (t) async {
      await pump(t, [header({'variant': 'hero'}, style: {'radius': 24})]);
      final d = t.widgetList<DecoratedBox>(find.byType(DecoratedBox)).map((d) => d.decoration).whereType<BoxDecoration>().firstWhere((d) => d.gradient != null);
      final r = d.borderRadius! as BorderRadiusDirectional;
      expect(r.topStart, Radius.zero);
      expect(r.topEnd, Radius.zero);
      expect(r.bottomStart, const Radius.circular(24));
      expect(r.bottomEnd, const Radius.circular(24));
    });

    testWidgets('automatic text colour follows the background; textColor wins; theme text on the page', (t) async {
      await pump(t, [header({})]);
      expect(textColor(t, 'Ann Lee'), const Color(0xFF14171F));
      await pump(t, [header({}, style: {'background': '#1B2A49'})]);
      expect(textColor(t, 'Ann Lee'), Colors.white);
      await pump(t, [header({}, style: {'background': '#FFE9A8'})]);
      expect(textColor(t, 'Ann Lee'), isNot(Colors.white));
      await pump(t, [header({'textColor': '#FF0000'}, style: {'background': '#1B2A49'})]);
      expect(textColor(t, 'Ann Lee'), const Color(0xFFFF0000));
      await pump(t, [header({'variant': 'hero', 'textColor': '#112233'})]);
      expect(textColor(t, 'Ann Lee'), const Color(0xFF112233));
    });

    testWidgets('hero: the avatar is drawn in the text colour of the panel (never the primary, which is the panel itself), light and dark', (t) async {
      for (final dark in [false, true]) {
        await pump(t, [header({'variant': 'hero'})], dark: dark);
        expect(textColor(t, 'AL'), textColor(t, 'Ann Lee'), reason: 'dark=$dark');
        await pump(t, [header({'variant': 'hero'})], env: Env(user: null), dark: dark);
        final icon = t.widget<Icon>(find.descendant(of: key('account.header.avatar'), matching: find.byType(Icon)));
        expect(icon.color, textColor(t, 'Welcome'), reason: 'guest dark=$dark');
      }
    });

    test('edge-to-edge status bar: a hero header without a background of its own sits on the primary colour', () {
      final tokens = AppTokens(eh.kTheme, dark: false);
      Node hero(Map<String, Object?> style, [Map<String, Object?> props = const {'variant': 'hero'}]) => Node(id: 'h', type: 'account.header', props: props, style: style);
      expect(edgeToEdgeBackdrop(hero(const {}), tokens), tokens.primary);
      expect(edgeToEdgeBackdrop(hero(const {'background': '#112233'}), tokens), const Color(0xFF112233));
      expect(edgeToEdgeBackdrop(hero(const {}, const {'variant': 'row'}), tokens), isNull);
    });

    testWidgets('centered: avatar 96 above centred name and email; edit button is an outlined pill below', (t) async {
      await pump(t, [header({'variant': 'centered', 'showEditButton': true})]);
      final avatar = t.getCenter(key('account.header.avatar'));
      expect(avatar.dx, 195);
      expect(t.getCenter(find.text('Ann Lee')).dx, moreOrLessEquals(195, epsilon: 0.5));
      expect(t.getCenter(find.text('ann@example.com')).dx, moreOrLessEquals(195, epsilon: 0.5));
      expect(t.getTopLeft(find.text('Ann Lee')).dy, greaterThan(t.getBottomLeft(key('account.header.avatar')).dy));
      expect(t.getTopLeft(find.text('Edit profile')).dy, greaterThan(t.getBottomLeft(find.text('ann@example.com')).dy));
    });

    testWidgets('compact: avatar 40, name (title) and email (caption) on one row, no card', (t) async {
      await pump(t, [header({'variant': 'compact'})]);
      expect(sizeOf(t, 'account.header.avatar'), const Size(40, 40));
      expect(t.getCenter(find.text('Ann Lee')).dy, lessThan(t.getCenter(find.text('ann@example.com')).dy));
      expect(t.getRect(key('account.header.avatar')).left, 0);
      expect(t.widget<Text>(find.text('Ann Lee')).style!.fontSize!, greaterThan(t.widget<Text>(find.text('ann@example.com')).style!.fontSize!));
    });

    testWidgets('greeting: {name} = first name; a user without a name loses the placeholder and its separator; empty greeting is hidden', (t) async {
      await pump(t, [header({'greeting': 'Welcome back, {name}'})]);
      expect(find.text('Welcome back, Ann'), findsOneWidget);
      await pump(t, [header({'greeting': {'en': 'Hello, {name}', 'ar': 'مرحباً {name}'}})], env: Env(user: _bare));
      expect(find.text('Hello'), findsOneWidget);
      await pump(t, [header({'greeting': ''})]);
      expect(find.byType(Text), findsNWidgets(3)); // initials, name, email
    });

    testWidgets('member since: from the summary, localised month + year, hidden when unknown, and only then is the summary asked', (t) async {
      final env = await pump(t, [header({})]);
      expect(env.repo.summaryCalls, 0, reason: 'a header without the line does not need the summary');
      final env2 = await pump(t, [header({'showMemberSince': true})]);
      expect(env2.repo.summaryCalls, 1);
      expect(find.text('Member since March 2024'), findsOneWidget);
      await pump(t, [header({'showMemberSince': true, 'memberSinceLabel': 'Customer since {date}'})]);
      expect(find.text('Customer since March 2024'), findsOneWidget);
      // no date known -> no line
      await pump(t, [header({'showMemberSince': true})], env: Env(summary: const AccountSummary(ordersTotal: 1)));
      expect(find.textContaining('Member since'), findsNothing);
      // the summary failed -> no line, no error
      final failing = Env()..repo.summaryError = ApiException(code: 'x', message: 'x', status: 500);
      await pump(t, [header({'showMemberSince': true})], env: failing);
      expect(find.textContaining('Member since'), findsNothing);
      expect(t.takeException(), isNull);
    });

    testWidgets('member since in Arabic uses the fixed Arabic text and an Arabic month', (t) async {
      await pump(t, [header({'showMemberSince': true})], rtl: true);
      expect(find.textContaining('عضو منذ'), findsOneWidget);
      expect(find.textContaining('مارس'), findsOneWidget);
    });

    testWidgets('the edit button opens the profile screen (icon button on row / card / compact, pill on hero / centered)', (t) async {
      for (final variant in ['row', 'card', 'compact', 'hero', 'centered']) {
        final env = await pump(t, [header({'variant': variant, 'showEditButton': true, 'editLabel': 'Change'})]);
        await t.tap(key('account.header.edit'));
        await t.pump();
        expect(env.nav.calls, ['open profile {}'], reason: variant);
        if (variant == 'hero' || variant == 'centered') {
          expect(find.text('Change'), findsOneWidget, reason: variant);
        } else {
          expect(find.text('Change'), findsNothing, reason: '$variant: text-less');
          expect(find.bySemanticsLabel('Change'), findsOneWidget);
        }
      }
    });

    testWidgets('guest, default: the whole header is one tap target that opens sign-in (no buttons)', (t) async {
      for (final variant in ['row', 'card', 'hero', 'centered', 'compact']) {
        final env = await pump(t, [header({'variant': variant, 'loginPrompt': 'Join us'})], env: Env(user: null));
        expect(find.text('Welcome'), findsOneWidget, reason: variant);
        expect(find.text('Join us'), findsOneWidget, reason: variant);
        expect(key('account.header.signInButton'), findsNothing);
        await t.tap(key('account.header.signIn'));
        await t.pump();
        expect(env.nav.calls, ['modal login'], reason: variant);
        expect(env.repo.summaryCalls, 0);
      }
    });

    testWidgets('guest with guestButtons: two buttons (sign in / create account), the row is no longer one tap target', (t) async {
      for (final variant in ['row', 'card', 'hero', 'centered', 'compact']) {
        final env = await pump(t, [header({'variant': variant, 'guestButtons': true, 'signInLabel': 'Log in'})], env: Env(user: null));
        expect(key('account.header.signIn'), findsNothing, reason: variant);
        expect(find.text('Log in'), findsOneWidget);
        expect(find.text('Create account'), findsOneWidget);
        await t.tap(key('account.header.signInButton'));
        await t.pump();
        await t.tap(key('account.header.registerButton'));
        await t.pump();
        expect(env.nav.calls, ['modal login', 'modal register'], reason: variant);
        // tapping the text does nothing
        await t.tap(find.text('Welcome'));
        await t.pump();
        expect(env.nav.calls, hasLength(2));
      }
    });

    testWidgets('guest hero: light text on the gradient, placeholder avatar, no avatar when showAvatar is false', (t) async {
      await pump(t, [header({'variant': 'hero', 'guestButtons': true})], env: Env(user: null));
      expect(textColor(t, 'Welcome'), Colors.white);
      expect(key('account.header.avatar'), findsOneWidget);
      await pump(t, [header({'variant': 'hero', 'showAvatar': false})], env: Env(user: null));
      expect(key('account.header.avatar'), findsNothing);
    });

    testWidgets('guest buttons use the release language (Arabic) when the labels are not set', (t) async {
      await pump(t, [header({'guestButtons': true})], env: Env(user: null), rtl: true);
      expect(find.text('تسجيل الدخول'), findsOneWidget);
      expect(find.text('إنشاء حساب'), findsOneWidget);
    });

    testWidgets('every variant, member and guest, in LTR / RTL / dark at text scale 1.5, a long name and a tiny screen: no overflow', (t) async {
      const long = User(id: 3, email: 'a.very.long.email.address.for.testing@example-company-name.com', firstName: 'Bartholomew', lastName: 'Featherstonehaugh-Cholmondeley', displayName: 'Bartholomew Featherstonehaugh-Cholmondeley');
      for (final variant in ['row', 'card', 'hero', 'centered', 'compact']) {
        for (final guest in [false, true]) {
          for (final (rtl, dark) in [(false, false), (true, false), (false, true)]) {
            await pump(
              t,
              [header({'variant': variant, 'showEditButton': true, 'showMemberSince': true, 'guestButtons': true, 'greeting': 'Welcome back, {name}', 'avatarSize': 120})],
              env: Env(user: guest ? null : long),
              rtl: rtl,
              dark: dark,
              textScale: 1.5,
              size: const Size(320, 700),
            );
            expect(t.takeException(), isNull, reason: '$variant guest=$guest rtl=$rtl dark=$dark');
          }
        }
      }
    });

    testWidgets('RTL: the avatar sits at the right edge and the edit button at the left', (t) async {
      await pump(t, [header({'variant': 'card', 'showEditButton': true})], rtl: true);
      expect(t.getRect(key('account.header.avatar')).right, 390 - 16);
      expect(t.getRect(key('account.header.edit')).left, 16);
    });

    testWidgets('dark mode: card uses the dark surface and light text', (t) async {
      await pump(t, [header({'variant': 'card'})], dark: true);
      expect(textColor(t, 'Ann Lee'), const Color(0xFFF2F4F8));
    });
  });

  // =================================================================================================================
  group('account.stats', () {
    testWidgets('divided: counts from the summary with the standard labels, one surface row with dividers', (t) async {
      await pump(t, [stats({'items': statItems(['orders', 'wishlist', 'addresses'])})]);
      expect(find.text('12'), findsOneWidget);
      expect(find.text('5'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      expect(find.text('Orders'), findsOneWidget);
      expect(find.text('Wishlist'), findsOneWidget);
      expect(find.text('Addresses'), findsOneWidget);
      expect(find.byType(VerticalDivider), findsNWidgets(2));
      // equal-width cells
      final widths = [for (final k in ['orders', 'wishlist', 'addresses']) t.getSize(key('account.stat.$k')).width];
      expect(widths[0], moreOrLessEquals(widths[1], epsilon: 0.5));
      expect(widths[1], moreOrLessEquals(widths[2], epsilon: 0.5));
      // icons only with showIcons
      expect(find.byIcon(Icons.receipt_long), findsNothing);
    });

    testWidgets('showIcons draws the standard icons per kind, and a custom icon / label overrides them', (t) async {
      await pump(t, [
        stats({
          'showIcons': true,
          'items': [
            {'id': 'a', 'kind': 'orders'},
            {'id': 'b', 'kind': 'wishlist'},
            {'id': 'c', 'kind': 'addresses'},
            {'id': 'd', 'kind': 'notifications', 'icon': 'star', 'label': 'Alerts'},
          ],
        }),
      ]);
      expect(find.byIcon(Icons.receipt_long), findsOneWidget);
      expect(find.byIcon(Icons.favorite_border), findsOneWidget);
      expect(find.byIcon(Icons.location_on), findsOneWidget);
      expect(find.byIcon(Icons.notifications), findsNothing);
      expect(find.byIcon(Icons.star), findsOneWidget);
      expect(find.text('Alerts'), findsOneWidget);
      expect(find.text('Notifications'), findsNothing);
      expect(find.text('4'), findsOneWidget);
    });

    testWidgets('cards: separate tiles on the alt surface with an 8 px gap; plain: no surface', (t) async {
      await pump(t, [stats({'variant': 'cards', 'items': statItems(['orders', 'wishlist'])})]);
      final a = t.getRect(key('account.stat.orders'));
      final b = t.getRect(key('account.stat.wishlist'));
      expect(b.left - a.right, 8);
      expect(find.byType(VerticalDivider), findsNothing);
      final mat = t.widget<Material>(find.descendant(of: key('account.stat.orders'), matching: find.byType(Material)).first);
      expect(mat.color, const Color(0xFFECEEF2));
      await pump(t, [stats({'variant': 'plain', 'items': statItems(['orders', 'wishlist'])})]);
      expect(find.byType(VerticalDivider), findsNothing);
      final plain = t.widget<Material>(find.descendant(of: key('account.stat.orders'), matching: find.byType(Material)).first);
      expect(plain.color, Colors.transparent);
    });

    testWidgets('an unknown variant is divided; an unknown kind is orders; more than four items keep the first four; junk rows are skipped', (t) async {
      await pump(t, [
        stats({
          'variant': 'mosaic',
          'items': [
            {'id': '1', 'kind': 'orders'},
            'junk',
            {'id': '2', 'kind': 'mystery'},
            {'id': '3', 'kind': 'wishlist'},
            {'id': '4', 'kind': 'addresses'},
            {'id': '5', 'kind': 'notifications'},
            {'id': '6', 'kind': 'cart'},
          ],
        }),
      ]);
      expect(find.byType(VerticalDivider), findsNWidgets(3));
      expect(find.text('Orders'), findsNWidgets(2));
      expect(find.text('In cart'), findsNothing);
      expect(t.takeException(), isNull);
    });

    testWidgets('no items, or items that are not a list: nothing is drawn', (t) async {
      await pump(t, [stats({'items': <Object>[]})]);
      expect(find.byType(InkWell), findsNothing);
      await pump(t, [stats({'items': 'nope'})]);
      expect(find.byType(InkWell), findsNothing);
      await pump(t, [stats({})]);
      expect(find.byType(InkWell), findsNothing);
      expect(t.takeException(), isNull);
    });

    testWidgets('counts above 99 show 99+', (t) async {
      await pump(t, [stats({'items': statItems(['orders', 'wishlist'])})], env: Env(summary: _summary(orders: 100, wishlist: 99)));
      expect(find.text('99+'), findsOneWidget);
      expect(find.text('99'), findsOneWidget);
    });

    testWidgets('– while the summary loads, – when it failed, – on an old server (404); never an error banner', (t) async {
      final loading = Env()..repo.summaryGate = Completer<void>();
      await pump(t, [stats({'items': statItems(['orders', 'wishlist', 'cart'])})], env: loading);
      await t.pump();
      expect(find.text('–'), findsNWidgets(2));
      expect(find.text('0'), findsOneWidget, reason: 'the cart is local: never unknown');
      loading.repo.summaryGate!.complete();
      await t.pumpAndSettle();
      expect(find.text('12'), findsOneWidget);
      expect(find.text('–'), findsNothing);

      final failed = Env()..repo.summaryError = ApiException(code: 'x', message: 'Boom', status: 500);
      await pump(t, [stats({'items': statItems(['orders', 'wishlist'])})], env: failed);
      expect(find.text('–'), findsNWidgets(2));
      expect(find.text('Boom'), findsNothing);

      final old = Env()..repo.summaryError = ApiException(code: 'rest_no_route', message: 'No route', status: 404);
      await pump(t, [stats({'items': statItems(['orders', 'notifications'])})], env: old);
      expect(find.text('–'), findsNWidgets(2));
      expect(find.byType(SnackBar), findsNothing);
      expect(t.takeException(), isNull);
    });

    testWidgets('the cart kind is the local cart count, with no request at all', (t) async {
      final env = await pump(t, [stats({'items': statItems(['cart', 'cart'])})], env: Env(cart: 150));
      expect(find.text('99+'), findsNWidgets(2));
      expect(env.repo.summaryCalls, 1, reason: 'a signed-in page still asks once for the numbers it shows elsewhere');
      final guest = await pump(t, [stats({'items': statItems(['cart']), 'hideForGuests': false})], env: Env(user: null, cart: 3));
      expect(find.text('3'), findsOneWidget);
      expect(guest.repo.summaryCalls, 0);
    });

    testWidgets('guests: nothing by default; with hideForGuests off zeros and no request', (t) async {
      final env = await pump(t, [stats({'items': statItems(['orders', 'wishlist'])})], env: Env(user: null));
      expect(find.text('Orders'), findsNothing);
      expect(env.repo.summaryCalls, 0);
      final shown = await pump(t, [stats({'hideForGuests': false, 'items': statItems(['orders', 'wishlist'])})], env: Env(user: null));
      expect(find.text('0'), findsNWidgets(2));
      expect(find.text('Orders'), findsOneWidget);
      expect(shown.repo.summaryCalls, 0);
    });

    testWidgets('a tap opens the matching screen; a custom action replaces it', (t) async {
      final cases = {'orders': 'open orders {}', 'wishlist': 'open wishlist {}', 'addresses': 'open addresses {}', 'notifications': 'open notifications {}', 'cart': 'open cart {}'};
      for (final e in cases.entries) {
        final env = await pump(t, [stats({'items': statItems([e.key])})]);
        await t.tap(key('account.stat.${e.key}'));
        await t.pump();
        expect(env.nav.calls, [e.value], reason: e.key);
      }
      final env = await pump(t, [
        stats({
          'items': [
            {'id': 'x', 'kind': 'orders', 'action': {'type': 'navigate', 'screen': 'my-orders', 'params': {'status': 'processing'}}},
          ],
        }),
      ]);
      await t.tap(key('account.stat.orders'));
      await t.pump();
      expect(env.nav.calls, ['open my-orders {status: processing}']);
    });

    testWidgets('Arabic: standard labels in Arabic, RTL order', (t) async {
      await pump(t, [stats({'items': statItems(['orders', 'wishlist', 'addresses', 'notifications'])})], rtl: true);
      expect(find.text('الطلبات'), findsOneWidget);
      expect(find.text('المفضلة'), findsOneWidget);
      expect(t.getCenter(key('account.stat.orders')).dx, greaterThan(t.getCenter(key('account.stat.notifications')).dx));
    });

    testWidgets('four stats at text scale 1.5 in every variant, RTL and dark: no overflow', (t) async {
      for (final variant in ['divided', 'cards', 'plain']) {
        for (final (rtl, dark) in [(false, false), (true, false), (false, true)]) {
          await pump(t, [stats({'variant': variant, 'showIcons': true, 'items': statItems(['orders', 'wishlist', 'addresses', 'notifications'])})], rtl: rtl, dark: dark, textScale: 1.5, size: const Size(320, 700));
          expect(t.takeException(), isNull, reason: '$variant rtl=$rtl dark=$dark');
        }
      }
    });

    testWidgets('counts keep their order in RTL (99+ is not shown as +99)', (t) async {
      await pump(t, [stats({'items': statItems(['orders'])})], rtl: true, env: Env(summary: _summary(orders: 150)));
      expect(t.widget<Text>(find.text('99+')).textDirection, TextDirection.ltr);
    });

    testWidgets('a label never breaks inside a word: it shrinks instead (4 stats, 4 tracker steps and 4 tiles with a wide test font)', (t) async {
      // the test font (Ahem) is a full em wide per letter: at 14 px, "Addresses" needs 126 px in a 67 px cell
      await pump(t, [
        stats({'variant': 'cards', 'items': statItems(['orders', 'wishlist', 'addresses', 'cart'])}),
        tracker({'steps': trackerSteps(['pending', 'processing', 'completed', 'refunded'])}),
        menu({'variant': 'tiles', 'columns': 4, 'items': [for (final w in ['Wishlist', 'Addresses', 'Payments', 'Coupons']) {'id': w, 'label': w}]}),
      ], size: const Size(390, 900));
      var shrunk = 0;
      for (final word in ['Addresses', 'Processing', 'Completed', 'Refunded', 'Wishlist', 'Payments', 'Coupons']) {
        for (final e in find.text(word).evaluate()) {
          final paragraph = e.renderObject! as RenderParagraph;
          final lines = {for (final b in paragraph.getBoxesForSelection(TextSelection(baseOffset: 0, extentOffset: word.length))) b.top.round()};
          expect(lines, hasLength(1), reason: '$word is on one line');
          if ((e.widget as Text).style!.fontSize! < 14) shrunk++;
        }
      }
      expect(shrunk, greaterThan(4), reason: 'the long ones were scaled down');
      expect(t.takeException(), isNull);
    });

    testWidgets('semantics: every cell is a button labelled "label, value"', (t) async {
      final h = t.ensureSemantics();
      await pump(t, [stats({'items': statItems(['orders'])})]);
      expect(find.bySemanticsLabel('Orders, 12'), findsOneWidget);
      h.dispose();
    });
  });

  // =================================================================================================================
  group('account.orderTracker', () {
    testWidgets('card: title, View all, one 44 px circle per step with its label and the count badge of the status', (t) async {
      await pump(t, [tracker({'steps': trackerSteps()})]);
      expect(find.text('My orders'), findsOneWidget);
      expect(find.text('View all'), findsOneWidget);
      expect(find.text('To pay'), findsOneWidget);
      expect(find.text('Processing'), findsOneWidget);
      expect(find.text('Completed'), findsOneWidget);
      expect(find.text('Refunded'), findsOneWidget);
      expect(find.text('1'), findsOneWidget); // pending
      expect(find.text('3'), findsOneWidget); // processing
      expect(find.text('7'), findsOneWidget); // completed
      // refunded has 0: no badge
      expect(find.text('0'), findsNothing);
      final circle = find.descendant(of: key('account.tracker.processing'), matching: find.byWidgetPredicate((w) => w is Container && w.constraints?.maxWidth == 44));
      expect(t.getSize(circle.first), const Size(44, 44));
      // the card
      final deco = t.widgetList<DecoratedBox>(find.ancestor(of: find.text('My orders'), matching: find.byType(DecoratedBox))).map((d) => d.decoration).whereType<BoxDecoration>();
      expect(deco.any((d) => d.color == const Color(0xFFF5F6F8) && d.borderRadius == BorderRadiusDirectional.circular(20)), isTrue);
    });

    testWidgets('default icons per status; a custom icon and label replace them', (t) async {
      await pump(t, [
        tracker({
          'steps': [
            {'id': 'a', 'status': 'pending'},
            {'id': 'b', 'status': 'processing'},
            {'id': 'c', 'status': 'completed', 'icon': 'star', 'label': 'Delivered'},
            {'id': 'd', 'status': 'refunded'},
          ],
        }),
      ]);
      expect(find.byIcon(Icons.payments), findsOneWidget);
      expect(find.byIcon(Icons.inventory_2), findsOneWidget);
      expect(find.byIcon(Icons.verified), findsNothing);
      expect(find.byIcon(Icons.star), findsOneWidget);
      expect(find.byIcon(Icons.assignment_return), findsOneWidget);
      expect(find.text('Delivered'), findsOneWidget);
      expect(find.text('Completed'), findsNothing);
    });

    testWidgets('a step opens orders filtered by its status; View all opens them unfiltered', (t) async {
      final env = await pump(t, [tracker({'steps': trackerSteps()})]);
      await t.tap(key('account.tracker.processing'));
      await t.pump();
      expect(env.nav.calls, ['open orders {status: processing}']);
      ActionGuard.reset();
      await t.tap(key('account.tracker.refunded'));
      await t.pump();
      expect(env.nav.calls.last, 'open orders {status: refunded}');
      ActionGuard.reset();
      await t.tap(key('account.tracker.viewAll'));
      await t.pump();
      expect(env.nav.calls.last, 'open orders {}');
    });

    testWidgets('badges: 99+ above 99, absent while loading and when the summary failed or the server is old', (t) async {
      await pump(t, [tracker({'steps': trackerSteps(['processing', 'completed'])})], env: Env(summary: _summary(by: {'processing': 150, 'completed': 99})));
      expect(find.text('99+'), findsOneWidget);
      expect(find.text('99'), findsOneWidget);

      final loading = Env()..repo.summaryGate = Completer<void>();
      await pump(t, [tracker({'steps': trackerSteps()})], env: loading);
      await t.pump();
      expect(find.text('3'), findsNothing);
      expect(find.text('Processing'), findsOneWidget, reason: 'the steps themselves never wait');
      loading.repo.summaryGate!.complete();
      await t.pumpAndSettle();
      expect(find.text('3'), findsOneWidget);

      for (final status in [500, 404]) {
        final failed = Env()..repo.summaryError = ApiException(code: 'x', message: 'x', status: status);
        await pump(t, [tracker({'steps': trackerSteps()})], env: failed);
        expect(find.text('3'), findsNothing, reason: '$status');
        expect(find.text('Processing'), findsOneWidget);
      }
      expect(t.takeException(), isNull);
    });

    testWidgets('title and View all can be changed or hidden; plain has no card', (t) async {
      await pump(t, [tracker({'title': 'Orders', 'viewAllLabel': 'See everything', 'steps': trackerSteps(['pending', 'processing'])})]);
      expect(find.text('Orders'), findsOneWidget);
      expect(find.text('See everything'), findsOneWidget);
      await pump(t, [tracker({'showViewAll': false, 'steps': trackerSteps(['pending', 'processing'])})]);
      expect(find.text('View all'), findsNothing);
      expect(find.text('My orders'), findsOneWidget);
      await pump(t, [tracker({'showViewAll': false, 'title': '', 'steps': trackerSteps(['pending', 'processing'])})]);
      expect(find.text('My orders'), findsNothing);
      await pump(t, [tracker({'variant': 'plain', 'steps': trackerSteps()})]);
      final deco = t.widgetList<DecoratedBox>(find.ancestor(of: find.text('My orders'), matching: find.byType(DecoratedBox))).map((d) => d.decoration).whereType<BoxDecoration>();
      expect(deco.where((d) => d.color == const Color(0xFFF5F6F8)), isEmpty);
      await pump(t, [tracker({'variant': 'hologram', 'steps': trackerSteps()})]);
      expect(find.text('My orders'), findsOneWidget);
    });

    testWidgets('steps: at most six, an unknown status is processing, junk rows are skipped, no steps = nothing', (t) async {
      await pump(t, [
        tracker({
          'steps': [
            for (var i = 0; i < 8; i++) {'id': 's$i', 'status': 'pending', 'label': 'S$i'},
          ],
        }),
      ]);
      expect(find.text('S5'), findsOneWidget);
      expect(find.text('S6'), findsNothing);
      final env = await pump(t, [
        tracker({
          'steps': [
            {'id': 'a', 'status': 'teleported'},
            'junk',
            {'id': 'b', 'status': 'wc-completed'},
          ],
        }),
      ]);
      expect(find.text('Processing'), findsOneWidget);
      expect(find.text('Completed'), findsOneWidget);
      await t.tap(key('account.tracker.processing'));
      await t.pump();
      expect(env.nav.calls, ['open orders {status: processing}']);
      await pump(t, [tracker({'steps': <Object>[]})]);
      expect(find.text('My orders'), findsNothing);
      await pump(t, [tracker({'steps': 5})]);
      expect(find.text('My orders'), findsNothing);
      expect(t.takeException(), isNull);
    });

    testWidgets('guests: hidden by default; with hideForGuests off the steps show without badges and without a request', (t) async {
      final env = await pump(t, [tracker({'steps': trackerSteps()})], env: Env(user: null));
      expect(find.text('My orders'), findsNothing);
      expect(env.repo.summaryCalls, 0);
      final shown = await pump(t, [tracker({'hideForGuests': false, 'steps': trackerSteps()})], env: Env(user: null));
      expect(find.text('Processing'), findsOneWidget);
      expect(find.text('3'), findsNothing);
      expect(shown.repo.summaryCalls, 0);
    });

    testWidgets('the badge sits on the top-end corner of the circle (right in LTR, left in RTL)', (t) async {
      await pump(t, [tracker({'steps': trackerSteps(['processing', 'completed'])})]);
      var circle = t.getRect(find.descendant(of: key('account.tracker.processing'), matching: find.byIcon(Icons.inventory_2)));
      var badge = t.getRect(find.text('3'));
      expect(badge.center.dx, greaterThan(circle.center.dx));
      expect(badge.center.dy, lessThan(circle.center.dy));
      await pump(t, [tracker({'steps': trackerSteps(['processing', 'completed'])})], rtl: true);
      circle = t.getRect(find.descendant(of: key('account.tracker.processing'), matching: find.byIcon(Icons.inventory_2)));
      badge = t.getRect(find.text('3'));
      expect(badge.center.dx, lessThan(circle.center.dx));
      expect(find.text('طلباتي'), findsOneWidget);
      expect(find.text('عرض الكل'), findsOneWidget);
    });

    testWidgets('six steps, text scale 1.5, RTL, dark: no overflow', (t) async {
      for (final variant in ['card', 'plain']) {
        for (final (rtl, dark) in [(false, false), (true, false), (false, true)]) {
          await pump(t, [tracker({'variant': variant, 'steps': trackerSteps(['pending', 'processing', 'on-hold', 'completed', 'cancelled', 'refunded'])})], rtl: rtl, dark: dark, textScale: 1.5, size: const Size(320, 700));
          expect(t.takeException(), isNull, reason: '$variant rtl=$rtl dark=$dark');
        }
      }
    });
  });

  // =================================================================================================================
  group('pull-to-refresh of the account screen', () {
    testWidgets('stats / tracker / member-since register a hook with the screen runtime; running it reloads the counts; it goes with the block', (t) async {
      final env = Env();
      ActionGuard.reset();
      await t.pumpWidget(const SizedBox.shrink());
      final r = await eh.pumpNodes(t, [stats({'items': statItems(['orders'])}), tracker({'steps': trackerSteps()})], overrides: env.overrides);
      await t.pumpAndSettle();
      expect(env.repo.summaryCalls, 1, reason: 'both blocks share one request');
      expect(r.runtime.refreshHooks, hasLength(2));
      env.repo.summaryResult = _summary(orders: 40);
      await Future.wait([for (final h in r.runtime.refreshHooks.toList()) h()]);
      await t.pumpAndSettle();
      expect(env.repo.summaryCalls, 2, reason: 'one reload for both hooks');
      expect(find.text('40'), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
      expect(r.runtime.refreshHooks, isEmpty);
    });

    testWidgets('a header without the member-since line and a guest register nothing', (t) async {
      ActionGuard.reset();
      await t.pumpWidget(const SizedBox.shrink());
      final r = await eh.pumpNodes(t, [header({}), stats({'items': statItems(['orders'])})], overrides: Env(user: null).overrides);
      await t.pumpAndSettle();
      expect(r.runtime.refreshHooks, isEmpty);
    });
  });

  // =================================================================================================================
  group('menu.list', () {
    List<Map<String, Object?>> rows() => [
          {'id': 'a', 'icon': 'receipt_long', 'label': 'Orders', 'subtitle': 'Track them', 'value': 'English', 'action': {'type': 'navigate', 'screen': 'orders'}},
          {'id': 'b', 'icon': 'star', 'label': 'Offers', 'badgeText': 'New', 'tint': '#FF8800'},
          {'id': 'c', 'icon': 'logout', 'label': 'Sign out', 'destructive': true, 'action': {'type': 'navigate', 'screen': 'bye'}},
        ];

    Container iconBox(WidgetTester t, IconData icon) => t.widget<Container>(find.ancestor(of: find.byIcon(icon), matching: find.byType(Container)).first);

    testWidgets('a menu without the new options renders as before: tinted 34 px rounded square, dividers, chevrons', (t) async {
      await pump(t, [menu({'items': [{'id': 'a', 'icon': 'receipt_long', 'label': 'Orders'}, {'id': 'b', 'icon': 'star', 'label': 'Offers'}]})]);
      final box = iconBox(t, Icons.receipt_long);
      expect(box.constraints, const BoxConstraints.tightFor(width: 34, height: 34));
      expect((box.decoration! as BoxDecoration).borderRadius, BorderRadius.circular(10));
      expect(((box.decoration! as BoxDecoration).color!).a, moreOrLessEquals(0.10, epsilon: 0.01));
      expect(find.byIcon(Icons.chevron_right), findsNWidgets(2));
    });

    testWidgets('iconStyle: plain = bare icon, circle / rounded = tinted container (tint 14 %, accent 12 %); unknown = plain', (t) async {
      await pump(t, [menu({'iconStyle': 'plain', 'items': rows()})]);
      expect(find.ancestor(of: find.byIcon(Icons.receipt_long), matching: find.byWidgetPredicate((w) => w is Container && w.decoration != null && (w.decoration as BoxDecoration).color != null)), findsNothing);
      expect(t.getSize(find.ancestor(of: find.byIcon(Icons.receipt_long), matching: find.byType(SizedBox)).first).width, 28);
      await pump(t, [menu({'iconStyle': 'circle', 'items': rows()})]);
      var box = iconBox(t, Icons.receipt_long);
      expect((box.decoration! as BoxDecoration).shape, BoxShape.circle);
      expect(box.constraints!.maxWidth, 36);
      expect(((box.decoration! as BoxDecoration).color!).a, moreOrLessEquals(0.12, epsilon: 0.01));
      box = iconBox(t, Icons.star);
      expect(((box.decoration! as BoxDecoration).color!).a, moreOrLessEquals(0.14, epsilon: 0.01), reason: 'the row tint');
      expect(((box.decoration! as BoxDecoration).color!).toARGB32() & 0xFFFFFF, 0xFF8800);
      await pump(t, [menu({'iconStyle': 'rounded', 'items': rows()})]);
      box = iconBox(t, Icons.receipt_long);
      expect((box.decoration! as BoxDecoration).shape, BoxShape.rectangle);
      expect((box.decoration! as BoxDecoration).borderRadius, BorderRadius.circular(10));
      await pump(t, [menu({'iconStyle': 'blob', 'items': rows()})]);
      expect(find.ancestor(of: find.byIcon(Icons.receipt_long), matching: find.byWidgetPredicate((w) => w is Container && w.decoration != null && (w.decoration as BoxDecoration).color != null)), findsNothing);
    });

    testWidgets('value (before the chevron), badgeText pill, tint on the icon, destructive row in the error colour without a chevron', (t) async {
      await pump(t, [menu({'iconStyle': 'plain', 'items': rows()})]);
      expect(find.text('English'), findsOneWidget);
      expect(t.getCenter(find.text('English')).dx, lessThan(t.getCenter(find.byIcon(Icons.chevron_right).first).dx));
      expect(find.text('New'), findsOneWidget);
      expect(t.widget<Icon>(find.byIcon(Icons.star)).color, const Color(0xFFFF8800));
      expect(t.widget<Icon>(find.byIcon(Icons.receipt_long)).color, const Color(0xFF2F6BFF));
      expect(textColor(t, 'Sign out'), const Color(0xFFDC2626));
      expect(t.widget<Icon>(find.byIcon(Icons.logout)).color, const Color(0xFFDC2626));
      expect(find.byIcon(Icons.chevron_right), findsNWidgets(2), reason: 'no chevron on the destructive row');
      await t.tap(find.text('Sign out'));
      await t.pump();
    });

    testWidgets('destructive row runs its action', (t) async {
      final env = await pump(t, [menu({'items': rows()})]);
      await t.tap(find.text('Sign out'));
      await t.pump();
      expect(env.nav.calls, ['open bye {}']);
    });

    testWidgets('dividers: on by default for card / plain, off with dividers=false, never on grouped', (t) async {
      int lines() => t.widgetList<Container>(find.byType(Container)).where((c) => c.decoration is BoxDecoration && (c.decoration as BoxDecoration).border != null).length;
      await pump(t, [menu({'items': rows()})]);
      expect(lines(), 2);
      await pump(t, [menu({'dividers': false, 'items': rows()})]);
      expect(lines(), 0);
      await pump(t, [menu({'variant': 'plain', 'items': rows()})]);
      expect(lines(), 2);
      await pump(t, [menu({'variant': 'grouped', 'items': rows()})]);
      expect(lines(), 0);
    });

    testWidgets('count badges as today (orders / cart / wishlist / notifications), a fixed badgeText wins over a counter', (t) async {
      await pump(t, [
        menu({
          'items': [
            {'id': 'a', 'label': 'Cart', 'badge': 'cart'},
            {'id': 'b', 'label': 'Alerts', 'badge': 'notifications'},
            {'id': 'c', 'label': 'Both', 'badge': 'cart', 'badgeText': 'Hot'},
            {'id': 'd', 'label': 'None', 'badge': 'banana'},
          ],
        }),
      ], env: Env(cart: 4, user: const User(id: 1, email: 'a@b.co', notificationsUnread: 6)));
      expect(find.text('4'), findsOneWidget);
      expect(find.text('6'), findsOneWidget);
      expect(find.text('Hot'), findsOneWidget);
    });

    testWidgets('tiles: 3 columns by default, equal widths, label under the icon, subtitle and value are not shown', (t) async {
      await pump(t, [menu({'variant': 'tiles', 'iconStyle': 'circle', 'items': [for (var i = 0; i < 5; i++) {'id': 'i$i', 'icon': 'star', 'label': 'Tile $i', 'subtitle': 'sub', 'value': 'val'}]})]);
      expect(find.text('sub'), findsNothing);
      expect(find.text('val'), findsNothing);
      final x = [for (var i = 0; i < 3; i++) t.getRect(find.ancestor(of: find.text('Tile $i'), matching: find.byType(InkWell)).first)];
      expect(x[0].width, moreOrLessEquals(x[1].width, epsilon: 0.5));
      expect(x[1].width, moreOrLessEquals(x[2].width, epsilon: 0.5));
      expect(x[1].left - x[0].right, moreOrLessEquals(8, epsilon: 0.01));
      expect(t.getTopLeft(find.text('Tile 3')).dy, greaterThan(t.getBottomLeft(find.text('Tile 0')).dy), reason: 'the fourth tile starts a new row');
      expect(t.getCenter(find.text('Tile 0')).dy, greaterThan(t.getCenter(find.byIcon(Icons.star).first).dy));
      expect(find.byIcon(Icons.chevron_right), findsNothing);
    });

    testWidgets('tiles: columns 2..4, clamped; garbage = 3', (t) async {
      Future<int> perRow(Object? columns) async {
        await pump(t, [menu({'variant': 'tiles', 'columns': columns, 'items': [for (var i = 0; i < 9; i++) {'id': 'i$i', 'label': 'T$i'}]})]);
        final top = t.getTopLeft(find.text('T0')).dy;
        return [for (var i = 0; i < 9; i++) t.getTopLeft(find.text('T$i')).dy].where((y) => (y - top).abs() < 1).length;
      }

      expect(await perRow(2), 2);
      expect(await perRow(4), 4);
      expect(await perRow(9), 4);
      expect(await perRow(1), 2);
      expect(await perRow('x'), 3);
      expect(await perRow(null), 3);
      expect(await perRow(double.infinity), 3);
    });

    testWidgets('tiles: icon styles, badge pill top-end, lock for requiresAuth guests, destructive in red, tap runs the action', (t) async {
      final env = await pump(t, [
        menu({
          'variant': 'tiles',
          'iconStyle': 'rounded',
          'columns': 2,
          'items': [
            {'id': 'a', 'icon': 'star', 'label': 'Offers', 'badgeText': 'New', 'action': {'type': 'navigate', 'screen': 'offers'}},
            {'id': 'b', 'icon': 'logout', 'label': 'Sign out', 'destructive': true, 'action': {'type': 'navigate', 'screen': 'bye'}},
            {'id': 'c', 'icon': 'receipt_long', 'label': 'Orders', 'requiresAuth': true},
          ],
        }),
      ], env: Env(user: null));
      expect(t.getSize(find.ancestor(of: find.byIcon(Icons.star), matching: find.byType(Container)).first), const Size(44, 44));
      expect(textColor(t, 'Sign out'), const Color(0xFFDC2626));
      expect(find.byIcon(Icons.lock_outline), findsOneWidget);
      final tile = t.getRect(find.ancestor(of: find.text('Offers'), matching: find.byType(InkWell)).first);
      final pill = t.getRect(find.text('New'));
      expect(pill.center.dx, greaterThan(tile.center.dx));
      expect(pill.center.dy, lessThan(tile.top + 24));
      await t.tap(find.text('Offers'));
      await t.pump();
      expect(env.nav.calls, ['open offers {}']);
    });

    testWidgets('tiles plain icons are bare (28 px) and in the tile accent', (t) async {
      await pump(t, [menu({'variant': 'tiles', 'iconStyle': 'plain', 'items': [{'id': 'a', 'icon': 'star', 'label': 'Offers', 'tint': '#00AA00'}]})]);
      expect(t.widget<Icon>(find.byIcon(Icons.star)).size, 28);
      expect(t.widget<Icon>(find.byIcon(Icons.star)).color, const Color(0xFF00AA00));
    });

    testWidgets('an unknown variant is the card list; junk rows are skipped; a menu without rows is empty', (t) async {
      await pump(t, [menu({'variant': 'carousel', 'items': ['junk', {'id': 'a', 'label': 'Only one'}]})]);
      expect(find.text('Only one'), findsOneWidget);
      await pump(t, [menu({})]);
      expect(find.byType(InkWell), findsNothing);
      expect(t.takeException(), isNull);
    });

    testWidgets('RTL / dark / text scale 1.5 / Fluent icons: list and tiles render without overflow', (t) async {
      for (final variant in ['card', 'plain', 'grouped', 'tiles']) {
        for (final (rtl, dark) in [(false, false), (true, false), (false, true)]) {
          await pump(t, [menu({'variant': variant, 'iconStyle': 'circle', 'columns': 4, 'items': rows()})], rtl: rtl, dark: dark, textScale: 1.5, size: const Size(320, 700), iconSet: 'fluent');
          expect(t.takeException(), isNull, reason: '$variant rtl=$rtl dark=$dark');
        }
      }
    });
  });
}
