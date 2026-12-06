// Repository + service INTERFACES used by the UI. The CORE workstream implements them (lib/core/impl/**) and wires
// the real implementations in providers.dart; UI code only depends on these signatures. Methods throw [ApiException]
// (lib/core/models/common.dart) for any server/network failure — UI shows `e.message` and, for 422, `e.fields`.
import 'json.dart';
import 'models/account.dart';
import 'models/catalog.dart';
import 'models/checkout.dart';
import 'models/common.dart';
import 'models/order.dart';
import 'models/summary.dart';

class DataRequest {
  const DataRequest({required this.key, required this.source, this.page, this.perPage});
  /// wire key: [A-Za-z0-9_.:~-]{1,96}, unique inside one batch
  final String key;
  /// {kind: products|terms|reviews|posts|single, query: {...}, cacheSeconds?}
  final JsonMap source;
  final int? page;
  final int? perPage;
}

class DataResult {
  const DataResult({this.items = const [], this.total = 0, this.totalPages = 1, this.kind = ''});
  final List<JsonMap> items;
  final int total;
  final int totalPages;
  final String kind;
}

class SearchSuggestions {
  const SearchSuggestions({this.products = const [], this.categories = const [], this.terms = const []});
  final List<Product> products;
  final List<Term> categories;
  final List<String> terms;
  bool get isEmpty => products.isEmpty && categories.isEmpty && terms.isEmpty;
}

class PageContent {
  const PageContent({required this.slug, this.title = '', this.html = '', this.image, this.updatedAt});
  final String slug;
  final String title;
  final String html;
  final Img? image;
  final DateTime? updatedAt;
}

class PostSummary {
  const PostSummary({required this.id, this.slug = '', this.title = '', this.excerpt = '', this.date, this.image, this.link = '', this.html = ''});
  final int id;
  final String slug;
  final String title;
  final String excerpt;
  final DateTime? date;
  final Img? image;
  final String link;
  final String html;
}

class ReviewSubmitResult {
  const ReviewSubmitResult({required this.review, this.pending = false});
  final Review review;
  /// true → waiting for moderation
  final bool pending;
}

/// Public catalog + content (works for guests; sends the language/currency headers).
abstract class CatalogRepository {
  Future<PageResult<Product>> products(ProductQuery query);
  Future<ProductDetail> product(int id);
  Future<List<Variation>> variations(int productId);
  Future<PageResult<Term>> terms({String taxonomy = 'product_cat', int? parent, bool hideEmpty = true, int page = 1, int perPage = 50});
  Future<Term> term(int id);
  Future<SearchSuggestions> suggest(String query);
  Future<PageResult<Review>> reviews(int productId, {int page = 1, int perPage = 10});
  /// Needs a signed-in user. [photoPaths] = local image files (max 3).
  Future<ReviewSubmitResult> submitReview(int productId, {required int rating, required String content, List<String> photoPaths = const []});
  Future<PageContent> page(String slug);
  Future<PageResult<PostSummary>> posts({int page = 1, int perPage = 10, String? category, String? search});
  /// POST /data/batch (engine data layer). Result keys equal request keys.
  Future<Map<String, DataResult>> batch(List<DataRequest> requests, {JsonMap scope = const {}});
}

abstract class CheckoutRepository {
  Future<CheckoutInfo> info();
  /// [idempotencyKey]: 8–128 chars, reuse the SAME key when retrying the same attempt.
  Future<CheckoutResult> place(CheckoutRequest request, {required String idempotencyKey});
  Future<PayStatus> payStatus(String statusUrl);
}

abstract class OrdersRepository {
  Future<PageResult<Order>> list({int page = 1, int perPage = 10, String? status});
  Future<Order> get(int id);
  Future<Order> cancel(int id);
  /// Adds the order's available items to the cart. Returns skipped lines with reasons.
  Future<List<String>> reorder(int id);
}

abstract class AccountRepository {
  Future<User> me();
  Future<User> update({String? firstName, String? lastName, String? displayName, String? phone, String? email, String? newPassword, String? currentPassword});
  Future<List<Address>> addresses();
  Future<List<Address>> saveAddress(Address address);
  Future<List<Address>> deleteAddress(String id);
  Future<PageResult<AppNotification>> notifications({int page = 1, int perPage = 20});
  Future<int> markNotificationsRead({List<int>? ids, bool all = false});
  Future<List<JsonMap>> downloads();
  /// `GET /me/summary` (docs/ACCOUNT_LAYOUTS.md §5). Throws [ApiException] (a 404 from an older server included) or [FormatException]
  /// when the answer is not a summary; the account blocks treat every failure as "unavailable".
  Future<AccountSummary> summary();
}

/// Anonymous analytics (batched, flushed in the background). Never throws.
abstract class Analytics {
  void track(String name, {String? screen, String? node, JsonMap props = const {}, JsonMap? experiment});
}

// ---------------------------------------------------------------------------------------------------------------------
// Low-level HTTP client (implemented by CORE in lib/core/api; used by the ENGINE for /bootstrap, /screens, /preview/poll
// and by every repository). It attaches Authorization (and refreshes it once on 401), X-AC-Cart (and stores the rotated
// one), X-AC-Device, X-AC-App, X-AC-Platform, X-AC-Lang, X-AC-Preview; maps non-2xx to [ApiException]; 304 is NOT an error.
// ---------------------------------------------------------------------------------------------------------------------
class ApiResponse {
  const ApiResponse({required this.status, this.json, this.headers = const {}, this.origin, this.previewed = false});
  final int status;
  /// `scheme://host:port` of the server that answered (null when unknown, e.g. test fakes).
  final String? origin;
  /// true when the request carried a preview token (draft content — never cache it as the live release).
  final bool previewed;
  /// decoded body (Map/List/null)
  final Object? json;
  /// lower-cased header names
  final Map<String, String> headers;
  bool get notModified => status == 304;
  String? get etag => headers['etag'];
  JsonMap get map => asMap(json);
}

abstract class ApiClient {
  /// [path] is relative to the REST base (`/bootstrap`, `/products?…` or `/products` + [query]).
  Future<ApiResponse> get(String path, {Map<String, dynamic>? query, Map<String, String>? headers});
  Future<ApiResponse> post(String path, {Object? body, Map<String, String>? headers});
  Future<ApiResponse> put(String path, {Object? body, Map<String, String>? headers});
  Future<ApiResponse> delete(String path, {Object? body, Map<String, String>? headers});
  /// Emits the release number of every `X-AC-Release` response header (the engine refetches when it is newer).
  Stream<int> get releaseNumbers;
  /// Stable per-install id sent as X-AC-Device.
  String get deviceId;
}
