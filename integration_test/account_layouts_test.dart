// Visual QA of the account page layouts (docs/ACCOUNT_LAYOUTS.md) on a simulator: four account screens built from the new blocks —
// classic profile (card header + divided stats + grouped menu + settings), dashboard hero (hero header + order tracker card + 4-column
// icon tiles + settings), centered minimal (centered header + plain rows with values + destructive sign-out) and marketplace (compact
// header + stats cards + tracker + tiles) — as a guest (the classic one with its tap-to-sign-in row, the others with the two guest
// buttons), signed in, in Arabic (RTL), dark mode, with a failing summary / an old server, and the tracker opening the orders screen.
//
//   tool/e2e/capture.sh <udid> build/acc_shots integration_test/account_layouts_test.dart
//
// The release is the Odoo dev site's bootstrap document with four screens swapped in (rewritten in the HTTP adapter); `/me` and
// `/me/summary` are answered here with a fake customer (no avatar), the login response carries that same user — nothing is changed on
// the site (the shopper account only signs in). Needs the Odoo dev site (docs/FLUTTER_BUILD.md). Places no orders.
import 'dart:convert';
import 'dart:typed_data';

import 'package:appcanvas_app/app/app.dart';
import 'package:appcanvas_app/core/providers.dart';
import 'package:appcanvas_app/engine/release/release_disk.dart';
import 'package:appcanvas_app/engine/release/release_store.dart';
import 'package:appcanvas_app/features/account/account_summary.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/widgets.dart' show ValueKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'support/e2e.dart';

Map<String, Object?> _l(String en, String ar) => {'en': en, 'ar': ar};

Map<String, Object?> _fakeUser() => {
      'id': 4242,
      'email': 'ann.lee@example.com',
      'firstName': 'Ann',
      'lastName': 'Lee',
      'displayName': 'Ann Lee',
      'phone': '',
      'avatar': null,
      'role': 'customer',
      'ordersCount': 12,
      'wishlistCount': 5,
      'notificationsUnread': 4,
      'loggedIn': true,
    };

Map<String, Object?> _fakeSummary() => {
      'orders': {
        'total': 12,
        'byStatus': {'pending': 1, 'processing': 3, 'on-hold': 0, 'completed': 7, 'cancelled': 1, 'refunded': 128, 'failed': 0},
      },
      'wishlist': 5,
      'addresses': 2,
      'notifications': {'unread': 4},
      'memberSince': '2024-03-14',
    };

// ---------------------------------------------------------------------------------------------------------------- screen parts
Map<String, Object?> _header(Map<String, Object?> props, {Map<String, Object?> style = const {}}) => {
      'id': 'hdr',
      'type': 'account.header',
      'props': {
        'loginPrompt': _l('Sign in to see your orders, offers and saved items', 'سجّل الدخول لعرض طلباتك وعروضك ومحفوظاتك'),
        'greeting': _l('Welcome back, {name}', 'أهلاً بعودتك، {name}'),
        'showMemberSince': true,
        'showEditButton': true,
        ...props,
      },
      if (style.isNotEmpty) 'style': style,
    };

Map<String, Object?> _stats(String id, String variant, {bool icons = false, List<String> kinds = const ['orders', 'wishlist', 'addresses']}) => {
      'id': id,
      'type': 'account.stats',
      'props': {
        'variant': variant,
        'showIcons': icons,
        'items': [
          for (final k in kinds) {'id': 'st-$k', 'kind': k},
        ],
      },
    };

Map<String, Object?> _tracker(String id, {String variant = 'card'}) => {
      'id': id,
      'type': 'account.orderTracker',
      'props': {
        'variant': variant,
        'title': _l('My orders', 'طلباتي'),
        'viewAllLabel': _l('View all', 'عرض الكل'),
        'steps': [
          {'id': 'p', 'status': 'pending', 'label': _l('To pay', 'للدفع'), 'icon': 'payments'},
          {'id': 'pr', 'status': 'processing', 'label': _l('Processing', 'قيد التجهيز'), 'icon': 'inventory_2'},
          {'id': 'c', 'status': 'completed', 'label': _l('Delivered', 'تم التسليم'), 'icon': 'verified'},
          {'id': 'r', 'status': 'refunded', 'label': _l('Returns', 'المرتجعات'), 'icon': 'assignment_return'},
        ],
      },
    };

Map<String, Object?> _row(String id, String icon, String en, String ar, {Object? value, String? badge, String? badgeText, String? tint, bool destructive = false, bool auth = false, Map<String, Object?>? action, String? screen}) => {
      'id': id,
      'icon': icon,
      'label': _l(en, ar),
      'value': ?value,
      'badge': ?badge,
      'badgeText': ?badgeText,
      'tint': ?tint,
      if (destructive) 'destructive': true,
      if (auth) 'requiresAuth': true,
      'action': action ?? {'type': 'navigate', 'screen': screen ?? 'orders'},
    };

Map<String, Object?> _menu(String id, String variant, List<Map<String, Object?>> rows, {Map<String, Object?> props = const {}}) => {
      'id': id,
      'type': 'menu.list',
      'props': {'variant': variant, 'items': rows, ...props},
    };

Map<String, Object?> _settings(String id) => {'id': id, 'type': 'settings.list', 'props': {'rateApp': false}};

Map<String, Object?> _column(String id, List<Map<String, Object?>> children, {double gap = 12, Map<String, Object?> style = const {}}) => {
      'id': id,
      'type': 'column',
      'props': {'gap': gap},
      'style': {
        'padding': {'start': 16, 'end': 16, 'top': 12, 'bottom': 28},
        ...style,
      },
      'children': children,
    };

Map<String, Object?> _screen(String slug, String kind, List<Map<String, Object?>> children, {Map<String, Object?> appBar = const {'mode': 'default'}, bool edgeToEdge = false}) => {
      'slug': slug,
      'kind': kind,
      'etag': 'acc-walk-1',
      'title': _l('Account', 'حسابي'),
      'engine': 1,
      'appBar': {...appBar, 'title': _l('Account', 'حسابي')},
      if (edgeToEdge) 'edgeToEdge': true,
      'scroll': 'vertical',
      'pullToRefresh': true,
      'params': <Object?>[],
      'meta': <String, Object?>{},
      'regions': {
        'body': {'id': 'body', 'type': 'region', 'children': children},
      },
    };

/// 1. Classic profile: card header, divided stats, grouped menu, settings.
Map<String, Object?> _classic() => _screen('account', 'account', [
      _column('c1', [
        _header({'variant': 'card'}),
        _stats('c-stats', 'divided'),
        _menu('c-menu', 'grouped', [
          _row('m1', 'receipt_long', 'My orders', 'طلباتي', badge: 'orders', auth: true, screen: 'orders'),
          _row('m2', 'favorite_border', 'Wishlist', 'المفضلة', badge: 'wishlist', screen: 'wishlist'),
          _row('m3', 'location_on', 'Addresses', 'العناوين', auth: true, screen: 'addresses'),
          _row('m4', 'notifications', 'Notifications', 'الإشعارات', badge: 'notifications', auth: true, screen: 'notifications'),
        ]),
        _settings('c-settings'),
      ]),
    ]);

/// 2. Dashboard hero: hero header (edge to edge), order tracker card, four-column icon tiles, settings.
Map<String, Object?> _dashboard() => _screen(
      'acc-dashboard',
      'custom',
      [
        _header({'variant': 'hero', 'guestButtons': true}, style: {'radius': 28}),
        _column('d1', [
          _tracker('d-tracker'),
          _menu(
            'd-tiles',
            'tiles',
            [
              _row('t1', 'receipt_long', 'Orders', 'الطلبات', screen: 'orders'),
              _row('t2', 'favorite_border', 'Wishlist', 'المفضلة', screen: 'wishlist'),
              _row('t3', 'location_on', 'Addresses', 'العناوين', screen: 'addresses'),
              _row('t4', 'local_offer', 'Coupons', 'القسائم', badgeText: 'New', screen: 'orders'),
              _row('t5', 'notifications', 'Alerts', 'التنبيهات', badge: 'notifications', screen: 'notifications'),
              _row('t6', 'credit_card', 'Payments', 'الدفع', auth: true, screen: 'orders'),
              _row('t7', 'support_agent', 'Help', 'مساعدة', tint: r'$secondary', screen: 'orders'),
              _row('t8', 'person', 'Profile', 'الملف', auth: true, screen: 'profile'),
            ],
            props: {'columns': 4, 'iconStyle': 'circle'},
          ),
          _settings('d-settings'),
        ], gap: 16),
      ],
      appBar: const {'mode': 'hidden'},
      edgeToEdge: true,
    );

/// 3. Centered minimal: centered header, plain rows with values, destructive sign-out.
Map<String, Object?> _minimal() => _screen('acc-minimal', 'custom', [
      _column('m-col', [
        _header({'variant': 'centered', 'showMemberSince': false}),
        _menu(
          'mn-menu',
          'plain',
          [
            _row('r1', 'receipt_long', 'My orders', 'طلباتي', value: _l('12', '12'), screen: 'orders'),
            _row('r2', 'location_on', 'Addresses', 'العناوين', value: _l('2 saved', '٢ محفوظ'), screen: 'addresses'),
            _row('r3', 'language', 'Language', 'اللغة', value: _l('English', 'العربية'), screen: 'orders'),
            _row('r4', 'credit_card', 'Currency', 'العملة', value: 'USD', screen: 'orders'),
            _row('r5', 'notifications', 'Notifications', 'الإشعارات', value: _l('On', 'مفعّلة'), screen: 'notifications'),
            _row('r6', 'logout', 'Sign out', 'تسجيل الخروج', destructive: true, action: {'type': 'logout'}),
          ],
          props: {'iconStyle': 'plain'},
        ),
      ]),
    ]);

/// 4. Marketplace: compact header, stats cards, tracker, icon tiles, help rows.
Map<String, Object?> _market() => _screen('acc-market', 'custom', [
      _column('k-col', [
        _header({'variant': 'compact', 'guestButtons': true, 'showMemberSince': false}),
        _stats('k-stats', 'cards', icons: true, kinds: const ['orders', 'wishlist', 'notifications', 'cart']),
        _tracker('k-tracker'),
        _menu(
          'k-tiles',
          'tiles',
          [
            _row('q1', 'redeem', 'Coupons', 'القسائم', screen: 'orders'),
            _row('q2', 'card_giftcard', 'Gifts', 'الهدايا', badgeText: '3', screen: 'orders'),
            _row('q3', 'account_balance_wallet', 'Wallet', 'المحفظة', tint: r'$success', screen: 'orders'),
          ],
          props: {'columns': 3, 'iconStyle': 'rounded'},
        ),
        _menu(
          'k-help',
          'card',
          [
            _row('h1', 'support_agent', 'Help center', 'مركز المساعدة', value: _l('24/7', '٢٤/٧'), screen: 'orders'),
            _row('h2', 'info_outline', 'About the store', 'عن المتجر', screen: 'orders'),
          ],
          props: {'iconStyle': 'circle'},
        ),
      ], gap: 14),
    ]);

/// Real HTTP, with the four screens added to the bootstrap document, `/me` + `/me/summary` faked, the login answer carrying the fake customer.
class _AccountAdapter implements HttpClientAdapter {
  final HttpClientAdapter _inner = IOHttpClientAdapter();

  /// what `/me/summary` answers: ok | fail (HTTP 500) | old (404, a server without the endpoint)
  String summaryMode = 'ok';
  int summaryRequests = 0;

  ResponseBody _json(Object body, [int status = 200]) => ResponseBody.fromString(jsonEncode(body), status, headers: {
        Headers.contentTypeHeader: ['application/json; charset=utf-8'],
      });

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    final path = options.uri.path;
    if (options.method == 'GET' && path.endsWith('/appcanvas/v1/me/summary')) {
      summaryRequests++;
      await Future<void>.delayed(const Duration(milliseconds: 350));
      return switch (summaryMode) {
        'fail' => _json({'code': 'appcanvas_error', 'message': 'Something went wrong', 'data': {'status': 500}}, 500),
        'old' => _json({'code': 'rest_no_route', 'message': 'No route was found matching the URL and request method.', 'data': {'status': 404}}, 404),
        _ => _json(_fakeSummary()),
      };
    }
    if (options.method == 'GET' && path.endsWith('/appcanvas/v1/me')) return _json(_fakeUser());
    final boot = path.endsWith('/bootstrap');
    final login = options.method == 'POST' && path.endsWith('/auth/login');
    if (boot) options.headers.remove('If-None-Match');
    final res = await _inner.fetch(options, requestStream, cancelFuture);
    if ((!boot && !login) || res.statusCode != 200) return res;
    final bytes = <int>[];
    await for (final c in res.stream) {
      bytes.addAll(c);
    }
    final json = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    if (login) {
      json['user'] = _fakeUser();
    } else {
      final screens = json['screens'] as Map<String, dynamic>;
      final inline = json['inline'] as Map<String, dynamic>;
      void put(Map<String, Object?> def) {
        screens[def['slug'] as String] = {'etag': 'acc-walk-1', 'kind': def['kind']};
        inline[def['slug'] as String] = def;
      }

      put(_classic());
      put(_dashboard());
      put(_minimal());
      put(_market());
    }
    final headers = {...res.headers}..remove('content-length')..remove('content-encoding');
    return ResponseBody.fromString(jsonEncode(json), 200, headers: headers);
  }

  @override
  void close({bool force = false}) => _inner.close(force: force);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('account layouts walkthrough', (tester) async {
    final e = E2E(tester);
    final adapter = _AccountAdapter();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        ...engineOverrides(const BootValues()),
        apiAdapterProvider.overrideWithValue(adapter),
        releaseDiskProvider.overrideWithValue(MemoryReleaseDisk()), // never reuse a release cached by an earlier walk
      ],
      child: const AppCanvasApp(),
    ));
    await e.until(find.text('Home'), seconds: 40);
    await e.wait(1500);

    Future<void> open(String slug, {int wait = 2500}) async {
      e.nav.open(slug);
      await e.wait(wait);
    }

    // ---- guests ----------------------------------------------------------------------------------------------------
    await open('account');
    await e.until(find.text('Welcome'), seconds: 20);
    await e.shot('acc-01-classic-guest');
    await open('acc-market');
    await e.shot('acc-02-market-guest-buttons');
    await e.back();
    await open('acc-dashboard');
    await e.shot('acc-03-dashboard-guest-buttons');
    await e.back();
    e.c.read(languageProvider.notifier).state = 'ar';
    await e.wait(2500);
    await open('acc-dashboard');
    await e.shot('acc-04-dashboard-guest-rtl');
    await e.back();
    e.c.read(languageProvider.notifier).state = 'en';
    await e.wait(2000);
    debugPrint('E2E-NOTE:summary requests as a guest = ${adapter.summaryRequests}');

    // ---- sign in (the shopper account of the dev site, answered as Ann Lee) --------------------------------------------
    await e.c.read(authProvider.notifier).login('shopper@example.com', 'Shopper#123');
    await e.wait(3500);

    // ---- classic ---------------------------------------------------------------------------------------------------
    await open('account', wait: 3000);
    await e.until(find.text('Ann Lee'), seconds: 20);
    await e.scrollToTop();
    await e.shot('acc-10-classic-member');
    await e.scroll(500);
    await e.shot('acc-11-classic-scrolled');
    await e.scrollToTop();

    // ---- dashboard hero ----------------------------------------------------------------------------------------------
    await open('acc-dashboard', wait: 3000);
    await e.shot('acc-12-dashboard-top');
    await e.scroll(520);
    await e.shot('acc-13-dashboard-tiles-settings');
    await e.scrollToTop();
    // a tracker step opens the orders screen with that status preselected
    await e.tapText('Processing');
    await e.wait(3000);
    await e.shot('acc-14-orders-status-preselected');
    await e.back();
    await e.back();

    // ---- centered minimal ----------------------------------------------------------------------------------------------
    await open('acc-minimal', wait: 3000);
    await e.shot('acc-15-minimal');
    await e.back();

    // ---- marketplace -----------------------------------------------------------------------------------------------------
    await open('acc-market', wait: 3000);
    await e.shot('acc-16-market-top');
    await e.scroll(520);
    await e.shot('acc-17-market-scrolled');
    await e.scrollToTop();

    // ---- the summary fails / the server is old: dashes, no banner ---------------------------------------------------
    adapter.summaryMode = 'fail';
    await e.c.read(accountSummaryProvider.notifier).refresh();
    await e.wait(800);
    await e.shot('acc-18-market-summary-failed-keeps-numbers');
    adapter.summaryMode = 'old';
    await e.c.read(accountSummaryProvider.notifier).refresh();
    await e.wait(800);
    await e.shot('acc-19-market-old-server-dashes');
    adapter.summaryMode = 'ok';
    await e.c.read(accountSummaryProvider.notifier).refresh();
    await e.wait(800);
    await e.back();

    // ---- Arabic (RTL) -------------------------------------------------------------------------------------------------------
    e.c.read(languageProvider.notifier).state = 'ar';
    await e.wait(3000);
    await open('account', wait: 2500);
    await e.shot('acc-20-classic-rtl');
    await open('acc-dashboard', wait: 3000);
    await e.shot('acc-21-dashboard-rtl');
    await e.scroll(520);
    await e.shot('acc-22-dashboard-rtl-scrolled');
    await e.back();
    await open('acc-minimal', wait: 2500);
    await e.shot('acc-23-minimal-rtl');
    await e.back();
    await open('acc-market', wait: 3000);
    await e.shot('acc-24-market-rtl');
    await e.scroll(520);
    await e.shot('acc-25-market-rtl-scrolled');
    await e.back();
    e.c.read(languageProvider.notifier).state = 'en';
    await e.wait(3000);

    // ---- dark mode ---------------------------------------------------------------------------------------------------------
    await e.appearance('dark');
    await open('account', wait: 2500);
    await e.shot('acc-30-classic-dark');
    await open('acc-dashboard', wait: 3000);
    await e.shot('acc-31-dashboard-dark');
    await e.scroll(520);
    await e.shot('acc-32-dashboard-dark-scrolled');
    await e.back();
    await open('acc-minimal', wait: 2500);
    await e.shot('acc-33-minimal-dark');
    await e.back();
    await open('acc-market', wait: 3000);
    await e.shot('acc-34-market-dark');
    await e.back();
    await e.appearance('light');

    // ---- large text ----------------------------------------------------------------------------------------------------------
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await e.wait(1500);
    await open('acc-dashboard', wait: 3000);
    await e.shot('acc-40-dashboard-text-1_5');
    await e.scroll(560);
    await e.shot('acc-41-dashboard-text-1_5-scrolled');
    await e.back();
    await open('acc-market', wait: 3000);
    await e.shot('acc-42-market-text-1_5');
    await e.back();
    tester.platformDispatcher.clearTextScaleFactorTestValue();

    // ---- the destructive row signs out -----------------------------------------------------------------------------------
    await open('acc-minimal', wait: 2500);
    await e.tapText('Sign out');
    await e.wait(3500);
    await e.shot('acc-50-minimal-after-sign-out');
    debugPrint('E2E-NOTE:summary requests in total = ${adapter.summaryRequests}');
    e.report();
    expect(find.byKey(const ValueKey('account.header.signIn')), findsWidgets);
  });
}
