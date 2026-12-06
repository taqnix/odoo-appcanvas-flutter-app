import 'package:appcanvas_app/core/models/account.dart';
import 'package:appcanvas_app/core/providers.dart';
import 'package:appcanvas_app/core/repositories.dart';
import 'package:appcanvas_app/engine/actions/action_runner.dart';
import 'package:appcanvas_app/engine/contracts.dart';
import 'package:appcanvas_app/engine/render/safe_url.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';

class FakeNav implements ScreenNavigator {
  final List<String> calls = [];
  Future<void> Function()? onModal;
  @override
  void open(String slug, {Map<String, Object?> params = const {}}) => calls.add('open $slug $params');
  @override
  void replace(String slug, {Map<String, Object?> params = const {}}) => calls.add('replace $slug');
  @override
  Future<T?> modal<T>(String slug, {Map<String, Object?> params = const {}}) async {
    calls.add('modal $slug');
    await onModal?.call();
    return null;
  }

  @override
  void back() => calls.add('back');
  @override
  Future<void> openUrl(String url, {bool inApp = true}) async => calls.add('url $url ${inApp ? 'inapp' : 'external'}');
  @override
  void openProduct(int id) => calls.add('product $id');
  @override
  void openCategory(int id) => calls.add('category $id');
  @override
  void openSearch([String? query]) => calls.add('search $query');
  @override
  void openCart() => calls.add('cart');
}

class FakeAuth extends AuthController {
  @override
  AuthState build() => const AuthState(status: AuthStatus.guest);
  void signIn() => state = const AuthState(status: AuthStatus.authenticated, user: User(id: 1, email: 'a@example.com'));
}

class FakeAnalytics implements Analytics {
  final List<String> events = [];
  @override
  void track(String name, {String? screen, String? node, Map<String, dynamic> props = const {}, Map<String, dynamic>? experiment}) => events.add('$name ${props['action'] ?? props['event'] ?? ''}'.trim());
}

void main() {
  late FakeNav nav;
  late FakeAnalytics analytics;
  late List<Uri> opened;
  late List<String> shared;

  setUp(() {
    nav = FakeNav();
    analytics = FakeAnalytics();
    opened = [];
    shared = [];
  });

  List<Override> overrides() => [
        screenNavigatorProvider.overrideWithValue(nav),
        analyticsProvider.overrideWithValue(analytics),
        urlOpenerProvider.overrideWithValue((uri, {bool external = true}) async {
          opened.add(uri);
          return true;
        }),
        sharerProvider.overrideWithValue((text) async => shared.add(text)),
        authProvider.overrideWith(FakeAuth.new),
      ];

  Future<void> tapButton(WidgetTester t, Map<String, dynamic> action, {Map<String, Object?> vars = const {}}) async {
    await pumpNodes(t, [
      {'id': 'b1', 'type': 'button', 'props': {'label': 'Go', 'action': action}},
    ], vars: vars, overrides: overrides());
    await t.tap(find.text('Go'));
    await t.pumpAndSettle();
  }

  testWidgets('navigate resolves bound params; every action fires tap', (t) async {
    await tapButton(t, {'type': 'navigate', 'screen': 'product', 'params': {'id': '{{item.id}}'}}, vars: {'item': {'id': 9}});
    expect(nav.calls, ['open product {id: 9}']);
    expect(analytics.events, contains('tap navigate'));
  });

  testWidgets('openUrl allows only safe schemes after substitution', (t) async {
    await tapButton(t, {'type': 'openUrl', 'url': '{{item.link}}'}, vars: {'item': {'link': 'javascript:alert(1)'}});
    expect(nav.calls, isEmpty);
    await tapButton(t, {'type': 'openUrl', 'url': '{{item.link}}', 'mode': 'external'}, vars: {'item': {'link': 'https://example.com/x'}});
    expect(nav.calls, ['url https://example.com/x external']);
  });

  test('scheme allow-lists', () {
    for (final ok in ['https://a.b', 'http://a.b', 'tel:+1', 'mailto:a@b.c', 'sms:+1', 'whatsapp://send?phone=1']) {
      expect(safeLinkUri(ok), isNotNull, reason: ok);
    }
    for (final bad in ['javascript:x', 'file:///etc/passwd', 'intent://x', 'data:text/html,x', '', 'ftp://a']) {
      expect(safeLinkUri(bad), isNull, reason: bad);
    }
    expect(safeMediaUrl('tel:1'), isNull);
    expect(safeHttpsUrl('http://a.b'), isNull);
  });

  testWidgets('sequence runs steps in order; when gates', (t) async {
    await tapButton(t, {
      'type': 'sequence',
      'steps': [
        {'type': 'openCart'},
        {'type': 'back', 'when': {'var': 'user.loggedIn', 'op': 'truthy'}},
        {'type': 'search', 'query': 'shoes'},
      ],
    }, vars: {'user': {'loggedIn': false}});
    expect(nav.calls, ['cart', 'search shoes']);
  });

  testWidgets('requireAuth opens login and continues only after sign-in', (t) async {
    late ProviderContainer c;
    nav.onModal = () async => (c.read(authProvider.notifier) as FakeAuth).signIn();
    await pumpNodes(t, [
      {'id': 'b1', 'type': 'button', 'props': {'label': 'Go', 'action': {'type': 'requireAuth', 'then': {'type': 'openProduct', 'id': 3}}}},
    ], overrides: overrides());
    c = ProviderScope.containerOf(t.element(find.text('Go')));
    await t.tap(find.text('Go'));
    await t.pumpAndSettle();
    expect(nav.calls, ['modal login', 'product 3']);
  });

  testWidgets('requireAuth stops when the user does not sign in', (t) async {
    await tapButton(t, {'type': 'requireAuth', 'then': {'type': 'openProduct', 'id': 3}});
    expect(nav.calls, ['modal login']);
  });

  testWidgets('setVar updates the screen vars; track sends custom', (t) async {
    final r = await pumpNodes(t, [
      {'id': 'b1', 'type': 'button', 'props': {'label': 'Go', 'action': {'type': 'sequence', 'steps': [{'type': 'setVar', 'name': 'size', 'value': 'M'}, {'type': 'track', 'event': 'promo_click'}]}}},
    ], overrides: overrides());
    await t.tap(find.text('Go'));
    await t.pumpAndSettle();
    expect(r.runtime.vars.value, {'size': 'M'});
    expect(analytics.events, contains('custom promo_click'));
  });

  testWidgets('share and call use the platform hooks; unknown types are no-ops', (t) async {
    await tapButton(t, {'type': 'sequence', 'steps': [
      {'type': 'share', 'text': 'Look', 'url': 'https://x.y/p'},
      {'type': 'call', 'phone': '+1 (555) 010'},
      {'type': 'teleport'},
    ]});
    expect(shared, ['Look\nhttps://x.y/p']);
    expect(opened.single.toString(), 'tel:+1555010');
  });

  testWidgets('toast shows the resolved text', (t) async {
    await tapButton(t, {'type': 'toast', 'text': 'Hi {{user.firstName}}'}, vars: {'user': {'firstName': 'Sam'}});
    expect(find.text('Hi Sam'), findsOneWidget);
  });
}
