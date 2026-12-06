// Widget-test harness for the account blocks: fake NodeContext / TokenSet / ScreenNavigator, fake auth controller and
// fake repositories. No network.
import 'dart:async';

import 'package:appcanvas_app/core/json.dart';
import 'package:appcanvas_app/core/models/account.dart';
import 'package:appcanvas_app/core/models/catalog.dart';
import 'package:appcanvas_app/core/models/checkout.dart';
import 'package:appcanvas_app/core/models/common.dart';
import 'package:appcanvas_app/core/models/summary.dart';
import 'package:appcanvas_app/core/providers.dart';
import 'package:appcanvas_app/core/repositories.dart';
import 'package:appcanvas_app/engine/contracts.dart';
import 'package:appcanvas_app/engine/icons.dart';
import 'package:appcanvas_app/features/account/register.dart';
import 'package:appcanvas_app/features/account/social_sign_in.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../core/support.dart';

class FakeTokens implements TokenSet {
  @override
  Color color(Object? tokenOrHex, {Color? fallback}) => fallback ?? Colors.black;
  @override
  double space(Object? value) => value is num ? value.toDouble() : 8;
  @override
  double radius(Object? value) => value is num ? value.toDouble() : 8;
  @override
  TextStyle text(String variant) => const TextStyle(fontSize: 14);
  @override
  List<BoxShadow> shadow(String name) => const [];
  @override
  Color get primary => Colors.indigo;
  @override
  Color get onPrimary => Colors.white;
  @override
  Color get secondary => Colors.teal;
  @override
  Color get background => Colors.white;
  @override
  Color get surface => Colors.white;
  @override
  Color get surfaceAlt => Colors.grey.shade100;
  @override
  Color get textColor => Colors.black87;
  @override
  Color get textMuted => Colors.black54;
  @override
  Color get border => Colors.black12;
  @override
  Color get success => Colors.green;
  @override
  Color get warning => Colors.orange;
  @override
  Color get error => Colors.red;
  @override
  Color get price => Colors.black;
  @override
  Color get sale => Colors.red;
  @override
  Color get rating => Colors.amber;
  @override
  double get buttonHeight => 48;
  @override
  double get buttonRadius => 10;
  @override
  double get inputRadius => 10;
  @override
  double get cardRadius => 12;
}

class FakeNodeContext implements NodeContext {
  FakeNodeContext(this.context, this.node, {this.scopeValues = const {}, this.slug = 'account', this.kind = 'account'});
  @override
  final BuildContext context;
  @override
  final Node node;
  final JsonMap scopeValues;
  final String slug;
  final String kind;

  @override
  Object? raw(String name) => node.props[name];
  @override
  Object? value(String name) => node.props[name];
  @override
  String text(String name, {String fallback = ''}) => tr(node.props[name] ?? fallback);
  @override
  String tr(Object? l10nOrString) => l10nOrString is Map ? str(l10nOrString[lang] ?? l10nOrString['en'] ?? l10nOrString.values.firstOrNull) : str(l10nOrString);
  @override
  String interpolate(String template) => template;
  @override
  bool flag(String name, {bool fallback = false}) => node.props.containsKey(name) ? boolOf(node.props[name]) : fallback;
  @override
  num number(String name, {num fallback = 0}) => node.props[name] is num ? node.props[name] as num : fallback;
  @override
  String option(String name, {String fallback = ''}) => str(node.props[name], fallback);
  @override
  Color? color(String name) => null;
  @override
  Color? colorOf(Object? value) => null;
  @override
  Img? image(String name) => null;
  @override
  Img? imageOf(Object? value) => null;
  @override
  IconData? icon(String name) => null;
  @override
  IconData? iconOf(Object? name) => null;
  @override
  JsonMap? action(String name) => null;
  @override
  List<JsonMap> list(String name) => asMapList(node.props[name]);
  @override
  List<Widget> children() => const [];
  @override
  List<Widget> slot(String name, {JsonMap scope = const {}}) => const [];
  @override
  Widget styled(Widget child) => child;
  @override
  Object? scope(String path) => scopeValues[path];
  @override
  Product? get productScope => null;
  @override
  Term? get categoryScope => null;
  @override
  String get screenSlug => slug;
  @override
  String get screenKind => kind;
  @override
  bool get isTablet => false;
  @override
  bool get isDark => false;
  @override
  bool get isRtl => Directionality.of(context) == TextDirection.rtl;
  @override
  String get lang => Localizations.maybeLocaleOf(context)?.languageCode ?? 'en';
  @override
  Future<void> run(JsonMap? action, {JsonMap scope = const {}}) async {}
  @override
  void track(String event, {JsonMap props = const {}}) {}
}

class FakeNavigator implements ScreenNavigator {
  final calls = <String>[];
  @override
  void open(String slug, {Map<String, Object?> params = const {}}) => calls.add('open:$slug$params');
  @override
  void replace(String slug, {Map<String, Object?> params = const {}}) => calls.add('replace:$slug');
  @override
  Future<T?> modal<T>(String slug, {Map<String, Object?> params = const {}}) async {
    calls.add('modal:$slug');
    return null;
  }

  @override
  void back() => calls.add('back');
  @override
  Future<void> openUrl(String url, {bool inApp = true}) async => calls.add('url:$url');
  @override
  void openProduct(int id) => calls.add('product:$id');
  @override
  void openCategory(int id) => calls.add('category:$id');
  @override
  void openSearch([String? query]) => calls.add('search:$query');
  @override
  void openCart() => calls.add('cart');
}

const testUser = User(id: 7, email: 'ann@example.com', firstName: 'Ann', lastName: 'Lee', displayName: 'Ann Lee', phone: '5551234', notificationsUnread: 2);

/// Records calls; `failWith` makes the next call throw.
class FakeAuth extends AuthController {
  FakeAuth([this.initial = const AuthState(status: AuthStatus.guest)]);
  final AuthState initial;
  final calls = <String>[];
  Object? failWith;

  @override
  AuthState build() => initial;

  void _maybeFail() {
    final f = failWith;
    if (f != null) {
      failWith = null;
      throw f;
    }
  }

  @override
  Future<User> login(String emailOrUsername, String password) async {
    calls.add('login:$emailOrUsername:$password');
    _maybeFail();
    state = const AuthState(status: AuthStatus.authenticated, user: testUser);
    return testUser;
  }

  @override
  Future<User> register({required String email, required String password, String firstName = '', String lastName = '', String phone = ''}) async {
    calls.add('register:$email:$firstName:$lastName:$phone');
    _maybeFail();
    state = const AuthState(status: AuthStatus.authenticated, user: testUser);
    return testUser;
  }

  @override
  Future<User> social({required String provider, required String idToken, String? firstName, String? lastName, String? nonce}) async {
    calls.add('social:$provider:$idToken');
    _maybeFail();
    state = const AuthState(status: AuthStatus.authenticated, user: testUser);
    return testUser;
  }

  @override
  Future<void> forgotPassword(String email) async {
    calls.add('forgot:$email');
    _maybeFail();
  }

  @override
  Future<void> deleteAccount({String? password}) async {
    calls.add('delete:$password');
    _maybeFail();
    state = const AuthState(status: AuthStatus.guest);
  }

  @override
  Future<void> logout() async => state = const AuthState(status: AuthStatus.guest);

  @override
  void setUser(User user) {
    calls.add('setUser:${user.firstName}');
    state = AuthState(status: AuthStatus.authenticated, user: user);
  }
}

class FakeAccountRepo implements AccountRepository {
  final calls = <String>[];
  List<Address> addressList = [
    const Address(id: 'adr_aaaaaaaa', label: 'Home', firstName: 'Ann', lastName: 'Lee', address1: '1 Main St', city: 'Los Angeles', state: 'CA', postcode: '90210', country: 'US', isDefaultBilling: true, isDefaultShipping: true),
  ];
  List<AppNotification> notes = [
    AppNotification(id: 1, title: 'Order shipped', body: 'On its way', data: const {'link': 'appcanvas://order?id=163'}, createdAt: DateTime.utc(2026, 12, 1)),
    const AppNotification(id: 2, title: 'Welcome', body: 'Hello', read: true),
  ];
  Object? failWith;

  @override
  Future<User> me() async => testUser;
  @override
  Future<User> update({String? firstName, String? lastName, String? displayName, String? phone, String? email, String? newPassword, String? currentPassword}) async {
    calls.add('update:$firstName:$lastName:$phone:$email:$newPassword:$currentPassword');
    final f = failWith;
    if (f != null) {
      failWith = null;
      throw f;
    }
    return testUser.copyWith(firstName: firstName, lastName: lastName, phone: phone, email: email);
  }

  @override
  Future<List<Address>> addresses() async => addressList;
  @override
  Future<List<Address>> saveAddress(Address address) async {
    calls.add('save:${address.id}:${address.firstName}:${address.country}:${address.state}:${address.isDefaultShipping}');
    addressList = [...addressList.where((a) => a.id != address.id), address.copyWith(id: address.id ?? 'adr_bbbbbbbb')];
    return addressList;
  }

  @override
  Future<List<Address>> deleteAddress(String id) async {
    calls.add('delete:$id');
    addressList = addressList.where((a) => a.id != id).toList();
    return addressList;
  }

  @override
  Future<PageResult<AppNotification>> notifications({int page = 1, int perPage = 20}) async => PageResult(items: notes, total: notes.length, page: 1, extra: const {'unread': 1});
  @override
  Future<int> markNotificationsRead({List<int>? ids, bool all = false}) async {
    calls.add('read:$ids:$all');
    return 0;
  }

  @override
  Future<List<JsonMap>> downloads() async => const [];

  /// `GET /me/summary`: the scripted answer ([summaryError] makes it fail); [summaryCalls] counts the requests.
  AccountSummary summaryResult = const AccountSummary();
  Object? summaryError;
  int summaryCalls = 0;
  Completer<void>? summaryGate;
  @override
  Future<AccountSummary> summary() async {
    summaryCalls++;
    await summaryGate?.future;
    final e = summaryError;
    if (e != null) throw e;
    return summaryResult;
  }
}

class FakeCheckoutRepo implements CheckoutRepository {
  @override
  Future<CheckoutInfo> info() async => const CheckoutInfo(countries: [
        CountryInfo(code: 'US', name: 'United States', states: [StateInfo('CA', 'California'), StateInfo('NY', 'New York')]),
        CountryInfo(code: 'GB', name: 'United Kingdom'),
      ]);
  @override
  Future<CheckoutResult> place(CheckoutRequest request, {required String idempotencyKey}) => throw UnimplementedError();
  @override
  Future<PayStatus> payStatus(String statusUrl) => throw UnimplementedError();
}

class FakeSocial implements SocialSignIn {
  FakeSocial({this.appleAvailable = false, this.error});
  final bool appleAvailable;
  final Object? error;
  @override
  bool get appleSupported => appleAvailable;
  @override
  Future<SocialCredential> google() async {
    if (error != null) throw error!;
    return const SocialCredential(provider: 'google', idToken: 'g-token');
  }

  @override
  Future<SocialCredential> apple() async => const SocialCredential(provider: 'apple', idToken: 'a-token', nonce: 'n');
}

class Harness {
  Harness({AuthState auth = const AuthState(status: AuthStatus.guest), JsonMap release = const {}, SocialSignIn? social, FakePushGateway? gateway})
      : fakeAuth = FakeAuth(auth),
        adapter = FakeAdapter((r) => const Reply(201, {})) {
    container = makeContainer(adapter, release: release, gateway: gateway, overrides: [
      authProvider.overrideWith(() => fakeAuth),
      accountRepositoryProvider.overrideWithValue(repo),
      checkoutRepositoryProvider.overrideWithValue(FakeCheckoutRepo()),
      screenNavigatorProvider.overrideWithValue(nav),
      socialSignInProvider.overrideWithValue(social ?? FakeSocial()),
    ]);
  }
  final FakeAuth fakeAuth;
  final FakeAdapter adapter;
  final repo = FakeAccountRepo();
  final nav = FakeNavigator();
  late final ProviderContainer container;

  Future<void> pump(WidgetTester tester, String type, {JsonMap props = const {}, Locale locale = const Locale('en'), double textScale = 1.0, JsonMap scope = const {}, String slug = 'account', String iconSet = 'material'}) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    addTearDown(container.dispose);
    final registry = NodeRegistryForTests.build();
    final node = Node(id: 'n1', type: type, props: props);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        locale: locale,
        supportedLocales: const [Locale('en'), Locale('ar')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: ThemeData(extensions: [TokenExtension(FakeTokens()), IconSetExtension(iconSet)]),
        home: MediaQuery.withClampedTextScaling(
          minScaleFactor: textScale,
          maxScaleFactor: textScale,
          child: Scaffold(
            body: SingleChildScrollView(
              child: Builder(builder: (context) => registry.lookup(type)!(context, FakeNodeContext(context, node, scopeValues: scope, slug: slug))),
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }
}

abstract final class NodeRegistryForTests {
  static NodeRegistry build() {
    final r = NodeRegistry();
    registerAccountBlocks(r);
    return r;
  }
}

ApiException apiError(int status, String code, String message, {Map<String, String> fields = const {}, JsonMap data = const {}}) =>
    ApiException(code: code, message: message, status: status, fields: fields, data: data);
