// REST implementations of the repository interfaces (lib/core/repositories.dart). Shapes: docs/SPEC.md §6/§6.1.
import 'package:dio/dio.dart' show FormData, MultipartFile;

import '../../app/config.dart';
import '../api/errors.dart';
import '../api/session.dart';
import '../json.dart';
import '../models/account.dart';
import '../models/cart.dart';
import '../models/catalog.dart';
import '../models/checkout.dart';
import '../models/common.dart';
import '../models/order.dart';
import '../models/summary.dart';
import '../repositories.dart';

String _seg(Object v) => Uri.encodeComponent(v.toString());

PostSummary _post(JsonMap j) => PostSummary(
      id: intOf(j['id']),
      slug: str(j['slug']),
      title: str(j['title']),
      excerpt: str(j['excerpt']),
      date: dateOf(j['date']),
      image: Img.fromJsonOrNull(j['image']),
      link: str(j['link']),
      html: str(j['html']),
    );

class RestCatalogRepository implements CatalogRepository {
  RestCatalogRepository(this.api);
  final ApiClient api;

  @override
  Future<PageResult<Product>> products(ProductQuery query) async =>
      PageResult.parse((await api.get('/products', query: query.toQuery())).json, Product.fromJson);

  @override
  Future<ProductDetail> product(int id) async => ProductDetail.fromJson((await api.get('/products/$id')).map);

  @override
  Future<List<Variation>> variations(int productId) async =>
      [for (final v in asMapList((await api.get('/products/$productId/variations')).map['items'])) Variation.fromJson(v)];

  @override
  Future<PageResult<Term>> terms({String taxonomy = 'product_cat', int? parent, bool hideEmpty = true, int page = 1, int perPage = 50}) async {
    final res = await api.get('/categories', query: {
      'taxonomy': taxonomy,
      'parent': ?parent,
      'hide_empty': hideEmpty ? 1 : 0,
      'page': page,
      'per_page': perPage,
    });
    return PageResult.parse(res.json, Term.fromJson);
  }

  @override
  Future<Term> term(int id) async => Term.fromJson((await api.get('/categories/$id')).map);

  @override
  Future<SearchSuggestions> suggest(String query) async {
    final q = query.trim();
    if (q.isEmpty) return const SearchSuggestions();
    final j = (await api.get('/search/suggest', query: {'q': q})).map;
    return SearchSuggestions(
      products: [for (final p in asMapList(j['products'])) Product.fromJson(p)],
      categories: [for (final c in asMapList(j['categories'])) Term.fromJson(c)],
      terms: [for (final t in asList<Object?>(j['queries'] ?? j['terms'])) if (t != null) t.toString()],
    );
  }

  @override
  Future<PageResult<Review>> reviews(int productId, {int page = 1, int perPage = 10}) async =>
      PageResult.parse((await api.get('/products/$productId/reviews', query: {'page': page, 'per_page': perPage})).json, Review.fromJson);

  @override
  Future<ReviewSubmitResult> submitReview(int productId, {required int rating, required String content, List<String> photoPaths = const []}) async {
    final Object body;
    if (photoPaths.isEmpty) {
      body = {'rating': rating, 'content': content};
    } else {
      body = FormData.fromMap({
        'rating': '$rating',
        'content': content,
        'photos[]': [for (final p in photoPaths.take(3)) await MultipartFile.fromFile(p, filename: p.split(RegExp(r'[/\\]')).last)],
      });
    }
    final j = (await api.post('/products/$productId/reviews', body: body)).map;
    return ReviewSubmitResult(review: Review.fromJson(asMap(j['review'])), pending: boolOf(j['pending']));
  }

  @override
  Future<PageContent> page(String slug) async {
    final j = (await api.get('/pages/${_seg(slug)}')).map;
    return PageContent(slug: str(j['slug'], slug), title: str(j['title']), html: str(j['html']), image: Img.fromJsonOrNull(j['image']), updatedAt: dateOf(j['updatedAt']));
  }

  @override
  Future<PageResult<PostSummary>> posts({int page = 1, int perPage = 10, String? category, String? search}) async {
    final res = await api.get('/posts', query: {
      'page': page,
      'perPage': perPage,
      if (category != null && category.isNotEmpty) 'category': category,
      if (search != null && search.isNotEmpty) 'search': search,
    });
    return PageResult.parse(res.json, _post);
  }

  /// `GET /posts/{id}` (adds `html`). Not part of the interface; used by content blocks through the concrete type.
  Future<PostSummary> post(int id) async => _post((await api.get('/posts/$id')).map);

  @override
  Future<Map<String, DataResult>> batch(List<DataRequest> requests, {JsonMap scope = const {}}) async {
    final out = <String, DataResult>{};
    for (var i = 0; i < requests.length; i += 25) {
      final chunk = requests.sublist(i, i + 25 > requests.length ? requests.length : i + 25);
      final res = await api.post('/data/batch', body: {
        'requests': [
          for (final r in chunk) {'key': r.key, 'source': r.source, 'page': ?r.page, 'perPage': ?r.perPage},
        ],
        if (scope.isNotEmpty) 'scope': scope,
      });
      final results = asMap(res.map['results']);
      for (final r in chunk) {
        final j = asMap(results[r.key]);
        final items = asMapList(j['items']);
        out[r.key] = DataResult(items: items, total: intOf(j['total'], items.length), totalPages: intOf(j['totalPages'], 1), kind: str(j['kind'], str(r.source['kind'])));
      }
    }
    return out;
  }
}

/// Side effects of a checkout response: the order emptied the cart, and `auth` (account created / signed in at
/// checkout) signs the user in. Wired to the controllers in providers.dart.
typedef CheckoutAuthHook = Future<void> Function(JsonMap auth);
typedef CartHook = void Function(Cart cart);

class RestCheckoutRepository implements CheckoutRepository {
  RestCheckoutRepository(this.api, {this.onAuth, this.onCart});
  final ApiClient api;
  final CheckoutAuthHook? onAuth;
  final CartHook? onCart;

  @override
  Future<CheckoutInfo> info() async => CheckoutInfo.fromJson((await api.get('/checkout')).map);

  @override
  Future<CheckoutResult> place(CheckoutRequest request, {required String idempotencyKey}) async {
    final res = await api.post('/checkout', body: request.toJson(), headers: {'Idempotency-Key': idempotencyKey});
    final j = res.map;
    final result = CheckoutResult.fromJson(j, replayed: (res.headers['idempotent-replayed'] ?? '').toLowerCase() == 'true');
    if (j['cart'] is Map) onCart?.call(Cart.fromJson(asMap(j['cart'])));
    final auth = result.auth;
    if (auth != null && onAuth != null) await onAuth!(auth);
    return result;
  }

  @override
  Future<PayStatus> payStatus(String statusUrl) async {
    final path = relativeApiPath(statusUrl);
    if (path == null) throw ApiException(code: ApiErrorCodes.badResponse, message: 'Invalid payment status address.');
    return PayStatus.fromJson((await api.get(path)).map);
  }
}

/// Absolute URL of this store's REST API → path for [ApiClient] (`null` for any other host, so the bearer never leaks).
String? relativeApiPath(String url, {String apiBase = AppConfig.apiBase}) {
  if (url.startsWith('/')) return url;
  if (url.startsWith(apiBase)) return url.substring(apiBase.length);
  final u = Uri.tryParse(url);
  final base = Uri.tryParse(apiBase);
  if (u == null || base == null || u.origin != base.origin) return null;
  const marker = '/appcanvas/v1';
  final full = url.substring(u.origin.length);
  final i = full.indexOf(marker);
  if (i < 0) return null;
  final rest = full.substring(i + marker.length);
  return rest.startsWith('/') ? rest : null;
}

class RestOrdersRepository implements OrdersRepository {
  RestOrdersRepository(this.api, {this.onCart});
  final ApiClient api;
  final CartHook? onCart;

  @override
  Future<PageResult<Order>> list({int page = 1, int perPage = 10, String? status}) async {
    final res = await api.get('/me/orders', query: {'page': page, 'perPage': perPage, if (status != null && status.isNotEmpty) 'status': status});
    return PageResult.parse(res.json, Order.fromJson);
  }

  @override
  Future<Order> get(int id) async => Order.fromJson((await api.get('/me/orders/$id')).map);

  @override
  Future<Order> cancel(int id) async => Order.fromJson((await api.post('/me/orders/$id/cancel')).map);

  @override
  Future<List<String>> reorder(int id) async {
    final j = (await api.post('/me/orders/$id/reorder')).map;
    onCart?.call(Cart.fromJson(j));
    return [
      for (final s in asMapList(asMap(j['reorder'])['skipped'])) [str(s['name']), str(s['reason'])].where((e) => e.isNotEmpty).join(': '),
    ];
  }
}

class RestAccountRepository implements AccountRepository {
  RestAccountRepository(this.api, this.session);
  final ApiClient api;
  final ClientSession session;

  @override
  Future<User> me() async => User.fromJson((await api.get('/me')).map);

  @override
  Future<User> update({String? firstName, String? lastName, String? displayName, String? phone, String? email, String? newPassword, String? currentPassword}) async {
    final j = (await api.put('/me', body: {
      'firstName': ?firstName,
      'lastName': ?lastName,
      'displayName': ?displayName,
      'phone': ?phone,
      'email': ?email,
      if (newPassword != null && newPassword.isNotEmpty) 'newPassword': newPassword,
      if (currentPassword != null && currentPassword.isNotEmpty) 'currentPassword': currentPassword,
    }))
        .map;
    // A password change signs out other devices and returns a fresh pair for this one.
    if (j['tokens'] is Map) await session.saveTokens(AuthTokens.fromJson(asMap(j['tokens'])));
    return User.fromJson(asMap(j['user']));
  }

  @override
  Future<List<Address>> addresses() async => [for (final a in asMapList((await api.get('/me/addresses')).map['items'])) Address.fromJson(a)];

  @override
  Future<List<Address>> saveAddress(Address address) async {
    final body = address.toJson()..remove('id');
    final id = address.id;
    if (id == null || id.isEmpty) {
      await api.post('/me/addresses', body: body);
    } else {
      await api.put('/me/addresses/${_seg(id)}', body: body);
    }
    return addresses();
  }

  @override
  Future<List<Address>> deleteAddress(String id) async => [for (final a in asMapList((await api.delete('/me/addresses/${_seg(id)}')).map['items'])) Address.fromJson(a)];

  @override
  Future<PageResult<AppNotification>> notifications({int page = 1, int perPage = 20}) async =>
      PageResult.parse((await api.get('/me/notifications', query: {'page': page, 'perPage': perPage})).json, AppNotification.fromJson);

  @override
  Future<int> markNotificationsRead({List<int>? ids, bool all = false}) async =>
      intOf((await api.post('/me/notifications/read', body: {'ids': ?ids, if (all) 'all': true})).map['unread']);

  @override
  Future<List<JsonMap>> downloads() async => asMapList((await api.get('/me/downloads')).map['items']);

  @override
  Future<AccountSummary> summary() async {
    final s = AccountSummary.tryParse((await api.get('/me/summary')).json);
    if (s == null) throw const FormatException('not a summary');
    return s;
  }
}
