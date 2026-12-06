// Fakes for the commerce widget tests: tokens, NodeContext, navigator, cart/auth controllers and repositories.
import 'dart:async';

import 'package:appcanvas_app/core/json.dart';
import 'package:appcanvas_app/core/models/account.dart';
import 'package:appcanvas_app/core/models/cart.dart';
import 'package:appcanvas_app/core/models/catalog.dart';
import 'package:appcanvas_app/core/models/checkout.dart';
import 'package:appcanvas_app/core/models/common.dart';
import 'package:appcanvas_app/core/models/order.dart';
import 'package:appcanvas_app/core/models/summary.dart';
import 'package:appcanvas_app/core/providers.dart';
import 'package:appcanvas_app/core/repositories.dart';
import 'package:appcanvas_app/engine/contracts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class FakeTokens implements TokenSet {
  const FakeTokens();
  @override
  Color color(Object? tokenOrHex, {Color? fallback}) => fallback ?? primary;
  @override
  double space(Object? value) => value is num ? value.toDouble() : 8;
  @override
  double radius(Object? value) => value is num ? value.toDouble() : 8;
  @override
  TextStyle text(String variant) => TextStyle(fontSize: switch (variant) { 'headline' => 24, 'title' => 20, 'subtitle' => 16, 'caption' || 'label' => 12, _ => 14 });
  @override
  List<BoxShadow> shadow(String name) => const [];
  @override
  Color get primary => const Color(0xFF2255FF);
  @override
  Color get onPrimary => const Color(0xFFFFFFFF);
  @override
  Color get secondary => const Color(0xFF7744FF);
  @override
  Color get background => const Color(0xFFFFFFFF);
  @override
  Color get surface => const Color(0xFFF5F5F7);
  @override
  Color get surfaceAlt => const Color(0xFFEAEAEE);
  @override
  Color get textColor => const Color(0xFF111111);
  @override
  Color get textMuted => const Color(0xFF666670);
  @override
  Color get border => const Color(0xFFDDDDE2);
  @override
  Color get success => const Color(0xFF16A34A);
  @override
  Color get warning => const Color(0xFFD97706);
  @override
  Color get error => const Color(0xFFDC2626);
  @override
  Color get price => const Color(0xFF111111);
  @override
  Color get sale => const Color(0xFFDC2626);
  @override
  Color get rating => const Color(0xFFF59E0B);
  @override
  double get buttonHeight => 48;
  @override
  double get buttonRadius => 12;
  @override
  double get inputRadius => 10;
  @override
  double get cardRadius => 12;
}

class FakeNodeContext implements NodeContext {
  FakeNodeContext(this.context, {this.type = 'x', JsonMap props = const {}, JsonMap scopeValues = const {}})
      : node = Node(id: 'n1', type: type, props: props),
        _scope = scopeValues;
  @override
  final BuildContext context;
  final String type;
  @override
  final Node node;
  final JsonMap _scope;
  final List<String> tracked = [];
  final List<JsonMap> trackedProps = [];
  final List<JsonMap?> ran = [];

  JsonMap get _p => node.props;
  @override
  Object? raw(String name) => _p[name];
  @override
  Object? value(String name) => _p[name];
  @override
  String text(String name, {String fallback = ''}) => _p[name] is String ? _p[name] as String : fallback;
  @override
  String tr(Object? l10nOrString) => str(l10nOrString);
  @override
  String interpolate(String template) => template;
  @override
  bool flag(String name, {bool fallback = false}) => _p[name] is bool ? _p[name] as bool : fallback;
  @override
  num number(String name, {num fallback = 0}) => _p[name] is num ? _p[name] as num : fallback;
  @override
  String option(String name, {String fallback = ''}) => _p[name] is String ? _p[name] as String : fallback;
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
  List<JsonMap> list(String name) => const [];
  @override
  List<Widget> children() => const [];
  @override
  List<Widget> slot(String name, {JsonMap scope = const {}}) => const [];
  @override
  Widget styled(Widget child) => child;
  @override
  Object? scope(String path) => _scope[path];
  @override
  Product? get productScope => null;
  @override
  Term? get categoryScope => null;
  @override
  String get screenSlug => 'test';
  @override
  String get screenKind => 'custom';
  @override
  bool get isTablet => false;
  @override
  bool get isDark => false;
  @override
  bool get isRtl => Directionality.of(context) == TextDirection.rtl;
  @override
  String get lang => 'en';
  @override
  Future<void> run(JsonMap? action, {JsonMap scope = const {}}) async => ran.add(action);
  @override
  void track(String event, {JsonMap props = const {}}) {
    tracked.add(event);
    trackedProps.add(props);
  }
}

class FakeNavigator implements ScreenNavigator {
  final List<String> calls = [];
  final List<Map<String, Object?>> params = [];
  /// Runs when a modal opens (e.g. sign the user in).
  FutureOr<void> Function(String slug)? onModal;

  @override
  void open(String slug, {Map<String, Object?> params = const {}}) {
    calls.add('open:$slug');
    this.params.add(params);
  }

  @override
  void replace(String slug, {Map<String, Object?> params = const {}}) {
    calls.add('replace:$slug');
    this.params.add(params);
  }

  @override
  Future<T?> modal<T>(String slug, {Map<String, Object?> params = const {}}) async {
    calls.add('modal:$slug');
    this.params.add(params);
    await onModal?.call(slug);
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
  void openSearch([String? query]) => calls.add('search');
  @override
  void openCart() => calls.add('cart');
}

/// Server-like cart: every mutation goes through an overridable handler (default: succeed) and records the call.
class FakeCartController extends CartController {
  FakeCartController(this.initial);
  final AsyncValue<Cart> initial;
  final List<String> calls = [];
  Future<Cart?> Function(String call, List<Object?> args)? handler;
  Address? lastBilling;
  Address? lastShipping;

  @override
  AsyncValue<Cart> build() => initial;

  Future<void> _do(String call, List<Object?> args) async {
    calls.add('$call(${args.join(',')})');
    final h = handler;
    final next = h == null ? null : await h(call, args);
    if (next != null) state = AsyncData(next);
  }

  @override
  Future<void> refresh() => _do('refresh', const []);
  @override
  Future<String?> add({required int productId, int variationId = 0, int quantity = 1, Map<String, String> attributes = const {}}) async {
    await _do('add', [productId, variationId, quantity]);
    return 'new';
  }

  @override
  Future<void> setQuantity(String itemKey, int quantity) => _do('setQuantity', [itemKey, quantity]);
  @override
  Future<void> remove(String itemKey) => _do('remove', [itemKey]);
  @override
  Future<void> clear() => _do('clear', const []);
  @override
  Future<void> applyCoupon(String code) => _do('applyCoupon', [code]);
  @override
  Future<void> removeCoupon(String code) => _do('removeCoupon', [code]);
  @override
  Future<void> setCustomer({Address? billing, Address? shipping, bool shipToDifferent = false}) {
    lastBilling = billing;
    lastShipping = shipping;
    return _do('setCustomer', [billing?.country, shipping?.country, shipToDifferent]);
  }

  @override
  Future<void> selectShipping({required String packageId, required String rateId}) => _do('selectShipping', [packageId, rateId]);
  @override
  Future<void> mergeGuestCart() => _do('merge', const []);
}

class FakeAuthController extends AuthController {
  FakeAuthController([this.user]);
  final User? user;
  int refreshUserCalls = 0;

  @override
  AuthState build() => user == null ? const AuthState(status: AuthStatus.guest) : AuthState(status: AuthStatus.authenticated, user: user);

  void signIn(User u) => state = AuthState(status: AuthStatus.authenticated, user: u);

  @override
  Future<void> refreshUser() async => refreshUserCalls++;
}

/// Wishlist without storage or network: `toggle` records the product id and flips it (or throws [failWith]).
class FakeWishlistController extends WishlistController {
  FakeWishlistController([this.initial = const {}]);
  final Set<int> initial;
  final List<int> toggled = [];
  Object? failWith;

  @override
  WishlistState build() => WishlistState(ids: initial, loaded: true);

  @override
  Future<bool> toggle(int productId) async {
    toggled.add(productId);
    if (failWith != null) throw failWith!;
    final adding = !state.has(productId);
    state = WishlistState(ids: adding ? {...state.ids, productId} : ({...state.ids}..remove(productId)), loaded: true);
    return adding;
  }
}

class FakeCheckoutRepository implements CheckoutRepository {
  FakeCheckoutRepository({required this.infoValue});
  CheckoutInfo infoValue;
  Object? infoError;
  int infoCalls = 0;
  final List<String> keys = [];
  final List<CheckoutRequest> requests = [];
  Future<CheckoutResult> Function(CheckoutRequest request, String key, int attempt)? onPlace;
  Future<PayStatus> Function(String url)? onPayStatus;

  @override
  Future<CheckoutInfo> info() async {
    infoCalls++;
    if (infoError != null) throw infoError!;
    return infoValue;
  }

  @override
  Future<CheckoutResult> place(CheckoutRequest request, {required String idempotencyKey}) {
    keys.add(idempotencyKey);
    requests.add(request);
    final h = onPlace;
    if (h == null) return Future.value(CheckoutResult(order: Order(id: 77, number: '77', status: 'processing')));
    return h(request, idempotencyKey, keys.length);
  }

  @override
  Future<PayStatus> payStatus(String statusUrl) => onPayStatus?.call(statusUrl) ?? Future.value(const PayStatus(id: 77, status: 'pending', needsPayment: true));
}

class FakeOrdersRepository implements OrdersRepository {
  FakeOrdersRepository({this.orders = const []});
  List<Order> orders;
  final List<String> calls = [];
  Object? error;
  int perPageServer = 2;
  List<String> skipped = const [];

  /// `get` waits for this before answering (an order that is still loading)
  Future<void>? gate;

  @override
  Future<PageResult<Order>> list({int page = 1, int perPage = 10, String? status}) async {
    calls.add('list:$page:${status ?? ''}');
    if (error != null) throw error!;
    final all = status == null ? orders : orders.where((o) => o.status == status).toList();
    final start = (page - 1) * perPageServer;
    final items = all.skip(start).take(perPageServer).toList();
    final pages = (all.length / perPageServer).ceil();
    return PageResult(items: items, total: all.length, totalPages: pages < 1 ? 1 : pages, page: page);
  }

  @override
  Future<Order> get(int id) async {
    calls.add('get:$id');
    if (gate != null) await gate;
    if (error != null) throw error!;
    return orders.firstWhere((o) => o.id == id, orElse: () => throw ApiException(code: 'appcanvas_not_found', message: 'Not found.', status: 404));
  }

  @override
  Future<Order> cancel(int id) async {
    calls.add('cancel:$id');
    final o = await get(id);
    return Order.fromJson({...o.raw, 'status': 'cancelled', 'statusLabel': 'Cancelled', 'canCancel': false});
  }

  @override
  Future<List<String>> reorder(int id) async {
    calls.add('reorder:$id');
    return skipped;
  }
}

class FakeAccountRepository implements AccountRepository {
  FakeAccountRepository({this.saved = const []});
  List<Address> saved;
  @override
  Future<List<Address>> addresses() async => saved;
  @override
  Future<User> me() => throw UnimplementedError();
  @override
  Future<User> update({String? firstName, String? lastName, String? displayName, String? phone, String? email, String? newPassword, String? currentPassword}) => throw UnimplementedError();
  @override
  Future<List<Address>> saveAddress(Address address) => throw UnimplementedError();
  @override
  Future<List<Address>> deleteAddress(String id) => throw UnimplementedError();
  @override
  Future<PageResult<AppNotification>> notifications({int page = 1, int perPage = 20}) => throw UnimplementedError();
  @override
  Future<int> markNotificationsRead({List<int>? ids, bool all = false}) => throw UnimplementedError();
  @override
  Future<List<JsonMap>> downloads() => throw UnimplementedError();
  @override
  Future<AccountSummary> summary() => throw UnimplementedError();
}

class FakeAnalytics implements Analytics {
  final List<String> events = [];
  @override
  void track(String name, {String? screen, String? node, JsonMap props = const {}, JsonMap? experiment}) => events.add(name);
}

const shopper = User(id: 5, email: 'shopper@example.com', firstName: 'Sam', lastName: 'Shopper');
