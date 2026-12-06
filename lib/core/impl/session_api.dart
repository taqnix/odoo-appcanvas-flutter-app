// Thin REST wrappers for the endpoints the controllers drive (auth, cart, wishlist, devices, events).
// Not part of the UI contract: blocks go through the controllers in providers.dart.
import '../json.dart';
import '../models/account.dart';
import '../models/cart.dart';
import '../repositories.dart';

class AuthResult {
  const AuthResult({required this.user, required this.tokens, this.created = false, this.passwordGenerated = false});
  final User user;
  final AuthTokens tokens;
  /// social: a new account was created
  final bool created;
  final bool passwordGenerated;
  factory AuthResult.fromJson(JsonMap j) => AuthResult(
        user: User.fromJson(asMap(j['user'])),
        tokens: AuthTokens.fromJson(asMap(j['tokens'])),
        created: boolOf(j['created']),
        passwordGenerated: boolOf(j['passwordGenerated']),
      );
}

class AuthApi {
  const AuthApi(this.api);
  final ApiClient api;

  Future<AuthResult> login(String login, String password) async =>
      AuthResult.fromJson((await api.post('/auth/login', body: {'login': login.trim(), 'password': password})).map);

  Future<AuthResult> register({required String email, required String password, String firstName = '', String lastName = '', String phone = ''}) async =>
      AuthResult.fromJson((await api.post('/auth/register', body: {
        'email': email.trim(),
        'password': password,
        if (firstName.isNotEmpty) 'firstName': firstName.trim(),
        if (lastName.isNotEmpty) 'lastName': lastName.trim(),
        if (phone.isNotEmpty) 'phone': phone.trim(),
      }))
          .map);

  Future<AuthResult> social({required String provider, required String idToken, String? firstName, String? lastName, String? nonce}) async =>
      AuthResult.fromJson((await api.post('/auth/social', body: {
        'provider': provider,
        'idToken': idToken,
        if (firstName != null && firstName.isNotEmpty) 'firstName': firstName,
        if (lastName != null && lastName.isNotEmpty) 'lastName': lastName,
        if (nonce != null && nonce.isNotEmpty) 'nonce': nonce,
      }))
          .map);

  Future<void> logout(String? refreshToken) => api.post('/auth/logout', body: {if (refreshToken != null && refreshToken.isNotEmpty) 'refreshToken': refreshToken});

  /// Returns the server's (generic) confirmation message.
  Future<String> forgot(String email) async => str((await api.post('/auth/forgot', body: {'email': email.trim()})).map['message']);

  Future<void> deleteAccount(String? password) => api.delete('/me', body: {if (password != null && password.isNotEmpty) 'password': password});
}

class CartMutation {
  const CartMutation(this.cart, this.json);
  final Cart cart;
  final JsonMap json;
}

class CartApi {
  const CartApi(this.api);
  final ApiClient api;

  Future<CartMutation> _wrap(Future<ApiResponse> call) async {
    final j = (await call).map;
    return CartMutation(Cart.fromJson(j), j);
  }

  Future<CartMutation> get() => _wrap(api.get('/cart'));
  Future<CartMutation> add({required int productId, int variationId = 0, int quantity = 1, Map<String, String> attributes = const {}}) => _wrap(api.post('/cart/items', body: {
        'productId': productId,
        if (variationId > 0) 'variationId': variationId,
        'quantity': quantity,
        if (attributes.isNotEmpty) 'attributes': attributes,
      }));
  Future<CartMutation> update(String key, int quantity) => _wrap(api.put('/cart/items/${Uri.encodeComponent(key)}', body: {'quantity': quantity}));
  Future<CartMutation> remove(String key) => _wrap(api.delete('/cart/items/${Uri.encodeComponent(key)}'));
  Future<CartMutation> clear() => _wrap(api.delete('/cart'));
  Future<CartMutation> applyCoupon(String code) => _wrap(api.post('/cart/coupons', body: {'code': code.trim()}));
  Future<CartMutation> removeCoupon(String code) => _wrap(api.delete('/cart/coupons/${Uri.encodeComponent(code)}'));
  Future<CartMutation> customer({JsonMap? billing, JsonMap? shipping, bool shipToDifferent = false}) =>
      _wrap(api.put('/cart/customer', body: {'billing': ?billing, 'shipping': ?shipping, 'shipToDifferent': shipToDifferent}));
  Future<CartMutation> shipping(String packageId, String rateId) =>
      _wrap(api.put('/cart/shipping', body: {'packageId': int.tryParse(packageId) ?? packageId, 'rateId': rateId}));
  Future<CartMutation> merge() => _wrap(api.post('/cart/merge'));
}

class WishlistApi {
  const WishlistApi(this.api);
  final ApiClient api;
  Set<int> _ids(ApiResponse r) => {for (final e in asList<Object?>(r.map['ids'])) intOf(e)}..remove(0);
  Future<Set<int>> ids() async => _ids(await api.get('/me/wishlist', query: {'page': 1, 'perPage': 1}));
  Future<Set<int>> add(int productId) async => _ids(await api.post('/me/wishlist', body: {'productId': productId}));
  Future<Set<int>> remove(int productId) async => _ids(await api.delete('/me/wishlist/$productId'));
  Future<Set<int>> merge(Iterable<int> ids) async => _ids(await api.post('/me/wishlist/merge', body: {'ids': ids.take(200).toList()}));
}

class DevicesApi {
  const DevicesApi(this.api);
  final ApiClient api;
  Future<JsonMap> register({String? fcmToken, required String platform, String? locale, String? appVersion, List<String> topics = const ['all']}) async =>
      (await api.post('/me/devices', body: {
        'deviceId': api.deviceId,
        // '' clears the token on the server (push switched off); null leaves it unchanged
        'fcmToken': ?fcmToken,
        'platform': platform,
        if (locale != null && locale.isNotEmpty) 'locale': locale,
        if (appVersion != null && appVersion.isNotEmpty) 'appVersion': appVersion,
        'topics': topics,
      }))
          .map;
}
