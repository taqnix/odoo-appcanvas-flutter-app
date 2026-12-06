// Test doubles for the catalog blocks: tokens, node context, navigator, repository and Riverpod controllers.
import 'dart:async';

import 'package:appcanvas_app/core/json.dart';
import 'package:appcanvas_app/core/models/account.dart';
import 'package:appcanvas_app/core/models/cart.dart';
import 'package:appcanvas_app/core/models/catalog.dart';
import 'package:appcanvas_app/core/models/common.dart';
import 'package:appcanvas_app/core/providers.dart';
import 'package:appcanvas_app/core/repositories.dart';
import 'package:appcanvas_app/engine/contracts.dart';
import 'package:appcanvas_app/features/catalog/blocks/product_info.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeTokens implements TokenSet {
  const FakeTokens();
  @override
  Color color(Object? tokenOrHex, {Color? fallback}) {
    final s = tokenOrHex?.toString() ?? '';
    if (s.startsWith('#') && s.length == 7) return Color(int.parse('FF${s.substring(1)}', radix: 16));
    return fallback ?? primary;
  }

  @override
  double space(Object? value) => value is num ? value.toDouble() : 8;
  @override
  double radius(Object? value) => value is num ? value.toDouble() : 8;
  @override
  TextStyle text(String variant) => const TextStyle(fontSize: 14);
  @override
  List<BoxShadow> shadow(String name) => const [];
  @override
  Color get primary => const Color(0xFF2255EE);
  @override
  Color get onPrimary => const Color(0xFFFFFFFF);
  @override
  Color get secondary => const Color(0xFF7733AA);
  @override
  Color get background => const Color(0xFFFFFFFF);
  @override
  Color get surface => const Color(0xFFF5F5F5);
  @override
  Color get surfaceAlt => const Color(0xFFEEEEEE);
  @override
  Color get textColor => const Color(0xFF111111);
  @override
  Color get textMuted => const Color(0xFF777777);
  @override
  Color get border => const Color(0xFFDDDDDD);
  @override
  Color get success => const Color(0xFF119944);
  @override
  Color get warning => const Color(0xFFEEAA00);
  @override
  Color get error => const Color(0xFFDD2222);
  @override
  Color get price => const Color(0xFF111111);
  @override
  Color get sale => const Color(0xFFE11D48);
  @override
  Color get rating => const Color(0xFFFFB400);
  @override
  double get buttonHeight => 48;
  @override
  double get buttonRadius => 12;
  @override
  double get inputRadius => 10;
  @override
  double get cardRadius => 12;
}

/// Marks `n.styled(...)` output in tests.
class StyledMarker extends StatelessWidget {
  const StyledMarker({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => child;
}

class TrackedEvent {
  const TrackedEvent(this.name, this.props);
  final String name;
  final JsonMap props;
}

/// NodeContext over a plain props map: no expressions, `$tokens` resolved by [FakeTokens].
class FakeNodeContext implements NodeContext {
  FakeNodeContext({
    this.type = 'test',
    this.props = const {},
    this.product,
    this.category,
    Map<String, Object?> scope = const {},
    this.screenKind = 'product',
    this.isTablet = false,
    this.lang = 'en',
    this.slots = const {},
    this.slotBuilder,
  }) : _scope = scope;

  final String type;
  final JsonMap props;
  final Product? product;
  final Term? category;
  final Map<String, Object?> _scope;
  @override
  final String screenKind;
  @override
  final bool isTablet;
  @override
  final String lang;
  final Map<String, List<Node>> slots;
  final Widget Function(JsonMap scope)? slotBuilder;

  final List<JsonMap?> ran = [];
  final List<TrackedEvent> tracked = [];
  BuildContext? _context;

  @override
  Node get node => Node(id: 'n1', type: type, props: props, slots: slots);
  @override
  BuildContext get context => _context!;
  set context(BuildContext c) => _context = c;

  @override
  Object? raw(String name) => props[name];
  @override
  Object? value(String name) => props[name];
  @override
  String text(String name, {String fallback = ''}) {
    final v = props[name];
    return v == null || v.toString().isEmpty ? fallback : v.toString();
  }

  @override
  String tr(Object? l10nOrString) => l10nOrString?.toString() ?? '';
  @override
  String interpolate(String template) => template;
  @override
  bool flag(String name, {bool fallback = false}) => props[name] is bool ? props[name] as bool : fallback;
  @override
  num number(String name, {num fallback = 0}) => props[name] is num ? props[name] as num : fallback;
  @override
  String option(String name, {String fallback = ''}) => props[name]?.toString() ?? fallback;
  @override
  Color? color(String name) => props[name] == null ? null : const FakeTokens().color(props[name]);
  @override
  Color? colorOf(Object? value) => value == null ? null : const FakeTokens().color(value);
  @override
  Img? image(String name) => Img.fromJsonOrNull(props[name]);
  @override
  Img? imageOf(Object? value) => Img.fromJsonOrNull(value);
  @override
  IconData? icon(String name) => null;
  @override
  IconData? iconOf(Object? name) => null;
  @override
  JsonMap? action(String name) => props[name] is Map ? asMap(props[name]) : null;
  @override
  List<JsonMap> list(String name) => asMapList(props[name]);
  @override
  List<Widget> children() => const [];
  @override
  List<Widget> slot(String name, {JsonMap scope = const {}}) => slotBuilder == null ? const [] : [slotBuilder!(scope)];
  @override
  Widget styled(Widget child) => StyledMarker(child: child);
  @override
  Object? scope(String path) => _scope[path];
  @override
  Product? get productScope => product;
  @override
  Term? get categoryScope => category;
  @override
  String get screenSlug => screenKind;
  @override
  bool get isDark => false;
  @override
  bool get isRtl => false;
  @override
  Future<void> run(JsonMap? action, {JsonMap scope = const {}}) async => ran.add(action);
  @override
  void track(String event, {JsonMap props = const {}}) => tracked.add(TrackedEvent(event, props));
}

class NavCall {
  const NavCall(this.method, [this.arg, this.params = const {}]);
  final String method;
  final Object? arg;
  final Map<String, Object?> params;
  @override
  String toString() => '$method($arg)';
}

class FakeNav implements ScreenNavigator {
  FakeNav({this.onModal});
  final List<NavCall> calls = [];
  /// Called for `modal(slug)` (e.g. to sign the user in).
  final FutureOr<void> Function(String slug)? onModal;
  @override
  void open(String slug, {Map<String, Object?> params = const {}}) => calls.add(NavCall('open', slug, params));
  @override
  void replace(String slug, {Map<String, Object?> params = const {}}) => calls.add(NavCall('replace', slug, params));
  @override
  Future<T?> modal<T>(String slug, {Map<String, Object?> params = const {}}) async {
    calls.add(NavCall('modal', slug, params));
    await onModal?.call(slug);
    return null;
  }

  @override
  void back() => calls.add(const NavCall('back'));
  @override
  Future<void> openUrl(String url, {bool inApp = true}) async => calls.add(NavCall('openUrl', url));
  @override
  void openProduct(int id) => calls.add(NavCall('openProduct', id));
  @override
  void openCategory(int id) => calls.add(NavCall('openCategory', id));
  @override
  void openSearch([String? query]) => calls.add(NavCall('openSearch', query));
  @override
  void openCart() => calls.add(const NavCall('openCart'));
}

class FakeCatalogRepo implements CatalogRepository {
  /// products(query) → result; default returns [productPages] by page.
  Future<PageResult<Product>> Function(ProductQuery q)? onProducts;
  final List<ProductQuery> productQueries = [];
  Map<int, ProductDetail> details = {};
  Map<int, List<Variation>> variationsById = {};
  Object? variationsError;
  int variationsCalls = 0;
  final List<String> suggestQueries = [];
  SearchSuggestions suggestions = const SearchSuggestions();
  Future<PageResult<Review>> Function(int productId, int page, int perPage)? onReviews;
  Future<ReviewSubmitResult> Function(int productId, int rating, String content)? onSubmitReview;
  Future<PageResult<Term>> Function(int? parent)? onTerms;

  @override
  Future<PageResult<Product>> products(ProductQuery query) {
    productQueries.add(query);
    return onProducts?.call(query) ?? Future.value(const PageResult(items: []));
  }

  @override
  Future<ProductDetail> product(int id) async => details[id] ?? (throw ApiException(code: 'not_found', message: 'Not found', status: 404));
  @override
  Future<List<Variation>> variations(int productId) async {
    variationsCalls++;
    if (variationsError != null) throw variationsError!;
    return variationsById[productId] ?? const [];
  }

  @override
  Future<PageResult<Term>> terms({String taxonomy = 'product_cat', int? parent, bool hideEmpty = true, int page = 1, int perPage = 50}) => onTerms?.call(parent) ?? Future.value(const PageResult(items: []));
  @override
  Future<Term> term(int id) async => Term(id: id, name: 'Term $id');
  @override
  Future<SearchSuggestions> suggest(String query) async {
    suggestQueries.add(query);
    return suggestions;
  }

  @override
  Future<PageResult<Review>> reviews(int productId, {int page = 1, int perPage = 10}) => onReviews?.call(productId, page, perPage) ?? Future.value(const PageResult(items: []));
  @override
  Future<ReviewSubmitResult> submitReview(int productId, {required int rating, required String content, List<String> photoPaths = const []}) =>
      onSubmitReview?.call(productId, rating, content) ?? Future.value(ReviewSubmitResult(review: Review(id: 99, rating: rating, content: content, author: 'Me')));
  @override
  Future<PageContent> page(String slug) async => PageContent(slug: slug);
  @override
  Future<PageResult<PostSummary>> posts({int page = 1, int perPage = 10, String? category, String? search}) async => const PageResult(items: []);
  @override
  Future<Map<String, DataResult>> batch(List<DataRequest> requests, {JsonMap scope = const {}}) async => const {};
}

class CartAdd {
  const CartAdd(this.productId, this.variationId, this.quantity, this.attributes);
  final int productId;
  final int variationId;
  final int quantity;
  final Map<String, String> attributes;
}

class FakeCart extends CartController {
  FakeCart({this.error});
  final Object? error;
  final List<CartAdd> adds = [];
  @override
  AsyncValue<Cart> build() => const AsyncData(Cart.empty);
  @override
  Future<String?> add({required int productId, int variationId = 0, int quantity = 1, Map<String, String> attributes = const {}}) async {
    adds.add(CartAdd(productId, variationId, quantity, attributes));
    if (error != null) throw error!;
    return 'key$productId';
  }
}

class FakeWishlist extends WishlistController {
  FakeWishlist({this.initial = const {}, this.fail = false});
  final Set<int> initial;
  final bool fail;
  @override
  WishlistState build() => WishlistState(ids: initial, loaded: true);
  @override
  Future<bool> toggle(int productId) async {
    final before = state;
    final on = !state.has(productId);
    state = WishlistState(ids: on ? {...state.ids, productId} : ({...state.ids}..remove(productId)), loaded: true);
    if (fail) {
      state = before;
      throw ApiException(code: 'x', message: 'Wishlist failed', status: 500);
    }
    return on;
  }
}

class FakeAuth extends AuthController {
  FakeAuth({this.loggedIn = false});
  final bool loggedIn;
  @override
  AuthState build() => loggedIn ? const AuthState(status: AuthStatus.authenticated, user: User(id: 1, email: 'a@example.com')) : const AuthState(status: AuthStatus.guest);
  void signIn() => state = const AuthState(status: AuthStatus.authenticated, user: User(id: 1, email: 'a@example.com'));
}

class FakeRecentlyViewed extends RecentlyViewedController {
  @override
  List<int> build() => const [];
  @override
  void add(int productId) => state = [productId, ...state.where((e) => e != productId)];
}

class FakeAnalytics implements Analytics {
  final List<String> events = [];
  @override
  void track(String name, {String? screen, String? node, JsonMap props = const {}, JsonMap? experiment}) => events.add(name);
}

/// Everything a catalog widget test needs, wired as ProviderScope overrides.
class CatalogHarness {
  CatalogHarness({FakeCatalogRepo? repo, FakeNav? nav, FakeCart? cart, FakeWishlist? wishlist, FakeAuth? auth})
      : repo = repo ?? FakeCatalogRepo(),
        nav = nav ?? FakeNav(),
        cart = cart ?? FakeCart(),
        wishlist = wishlist ?? FakeWishlist(),
        auth = auth ?? FakeAuth();
  final FakeCatalogRepo repo;
  final FakeNav nav;
  final FakeCart cart;
  final FakeWishlist wishlist;
  final FakeAuth auth;
  final List<String> shared = [];
  /// extra provider overrides of one test (the release's `features`, …)
  final List<Override> extra = [];

  List<Override> get overrides => [
        catalogRepositoryProvider.overrideWithValue(repo),
        screenNavigatorProvider.overrideWithValue(nav),
        cartProvider.overrideWith(() => cart),
        wishlistProvider.overrideWith(() => wishlist),
        authProvider.overrideWith(() => auth),
        recentlyViewedProvider.overrideWith(FakeRecentlyViewed.new),
        analyticsProvider.overrideWithValue(FakeAnalytics()),
        catalogShareProvider.overrideWithValue((text, subject) async => shared.add(text)),
        ...extra,
      ];

  /// Pumps [builder] for [n] inside MaterialApp + tokens (+ RTL / text scale / size options).
  Future<void> pump(WidgetTester tester, NodeBuilder builder, FakeNodeContext n, {bool rtl = false, double textScale = 1, Size size = const Size(400, 900), bool scroll = true, bool disableAnimations = true, Widget Function(Widget body)? wrap}) async {
    tester.view.physicalSize = size * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    Widget body = Builder(builder: (context) {
      n.context = context;
      return builder(context, n);
    });
    if (scroll) body = SingleChildScrollView(padding: const EdgeInsetsDirectional.all(16), child: body);
    if (wrap != null) body = wrap(body);
    await tester.pumpWidget(ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        theme: ThemeData(extensions: const [TokenExtension(FakeTokens())]),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale), disableAnimations: disableAnimations),
          child: Directionality(textDirection: rtl ? TextDirection.rtl : TextDirection.ltr, child: child!),
        ),
        home: Scaffold(body: body),
      ),
    ));
  }
}
