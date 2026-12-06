// Dio implementation of [ApiClient] (docs/SPEC.md §6/§6.1, docs/ENGINE.md §13).
//
// * Headers: X-AC-Device, X-AC-App, X-AC-Platform, X-AC-Engine, X-AC-Lang, X-AC-Preview, Authorization, X-AC-Cart.
// * Cart token: sent on every request, replaced by the rotated `X-AC-Cart` response header (guest requests only).
// * 401 token_expired/token_invalid on non-/auth routes → ONE serialized refresh shared by every concurrent caller
//   (the rotated pair is persisted before any retry), then the original request is retried once.
// * Retries (2×, backoff) only for network failures of GET requests or requests carrying an Idempotency-Key.
// * Every failure becomes an [ApiException]; 304 is a normal [ApiResponse]. Tokens and bodies are never logged.
// * Redirects are never followed (they would forward X-AC-Cart / X-AC-Device to another host): a 3xx is an error.
// * Preview sessions (lib/core/preview_policy.dart): the target is pinned once per call (retries never switch host);
//   a preview of ANOTHER site only receives GET /bootstrap, /screens/*, /preview/poll — everything else goes to this
//   store as normal — and its 401/403 answers never touch this store's session.
import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../app/config.dart';
import '../json.dart';
import '../preview_policy.dart';
import '../models/account.dart';
import '../models/common.dart';
import '../providers.dart' show PreviewSession;
import '../repositories.dart';
import 'errors.dart';
import 'session.dart';

class ApiClientConfig {
  const ApiClientConfig({
    this.connectTimeout = const Duration(seconds: 8),
    this.receiveTimeout = const Duration(seconds: 25),
    this.maxRetries = 2,
    this.backoff = _defaultBackoff,
  });
  final Duration connectTimeout;
  final Duration receiveTimeout;
  final int maxRetries;
  final Duration Function(int attempt) backoff;
  static Duration _defaultBackoff(int attempt) => Duration(milliseconds: 400 * attempt * attempt);
}

enum RefreshOutcome { refreshed, rejected }

class DioApiClient implements ApiClient {
  DioApiClient({
    required this.session,
    String Function()? language,
    PreviewSession? Function()? preview,
    Future<String> Function()? appVersion,
    String? platform,
    HttpClientAdapter? adapter,
    this.config = const ApiClientConfig(),
    String? apiBase,
    bool releaseMode = kReleaseMode,
  })  : _releaseMode = releaseMode,
        _language = language ?? (() => 'en'),
        _preview = preview ?? (() => null),
        _appVersionLoader = appVersion ?? (() async => '1.0.0+1'),
        _platform = platform ?? (defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android'),
        _apiBase = apiBase ?? AppConfig.apiBase,
        dio = Dio(BaseOptions(
          connectTimeout: config.connectTimeout,
          receiveTimeout: config.receiveTimeout,
          sendTimeout: config.receiveTimeout,
          responseType: ResponseType.plain,
          validateStatus: (_) => true,
          followRedirects: false,
          maxRedirects: 0,
        )) {
    if (adapter != null) dio.httpClientAdapter = adapter;
  }

  final ClientSession session;
  final ApiClientConfig config;
  final Dio dio;
  final String Function() _language;
  final PreviewSession? Function() _preview;
  final Future<String> Function() _appVersionLoader;
  final String _platform;
  final String _apiBase;
  final bool _releaseMode;
  final _release = StreamController<int>.broadcast();
  String? _appVersion;
  Future<RefreshOutcome>? _refreshing;

  @override
  Stream<int> get releaseNumbers => _release.stream;

  @override
  String get deviceId => session.deviceId;

  /// Loads the session (device id, tokens, cart token) and the app version once.
  Future<void> ready() async {
    await session.load();
    if (_appVersion == null) {
      try {
        _appVersion = await _appVersionLoader();
      } catch (_) {
        _appVersion = '1.0.0+1';
      }
    }
  }

  @override
  Future<ApiResponse> get(String path, {Map<String, dynamic>? query, Map<String, String>? headers}) => send('GET', path, query: query, headers: headers);
  @override
  Future<ApiResponse> post(String path, {Object? body, Map<String, String>? headers}) => send('POST', path, body: body, headers: headers);
  @override
  Future<ApiResponse> put(String path, {Object? body, Map<String, String>? headers}) => send('PUT', path, body: body, headers: headers);
  @override
  Future<ApiResponse> delete(String path, {Object? body, Map<String, String>? headers}) => send('DELETE', path, body: body, headers: headers);

  bool _isAuthRoute(String path) => path.startsWith('/auth/');

  /// Where ONE call goes (computed once per call, before the first attempt). The preview of ANOTHER site only gets the
  /// public design endpoints, never this site's bearer, cart token, or any auth/cart/checkout/account/event traffic.
  ({String base, bool foreign, String? previewToken}) _target(String method, String path) {
    final p = _preview();
    if (p == null || p.token.isEmpty || !previewSiteAllowed(p.site, isRelease: _releaseMode)) return (base: _apiBase, foreign: false, previewToken: null);
    if (isOwnSite(p.site)) return (base: _apiBase, foreign: false, previewToken: p.token);
    if (!foreignPreviewPathAllowed(method, path)) return (base: _apiBase, foreign: false, previewToken: null);
    var site = p.site.trim();
    if (site.endsWith('/')) site = site.substring(0, site.length - 1);
    return (base: '$site${AppConfig.restBase}', foreign: true, previewToken: p.token);
  }

  Future<ApiResponse> send(String method, String path, {Map<String, dynamic>? query, Object? body, Map<String, String>? headers}) async {
    await ready();
    final idempotent = method == 'GET' || (headers?.keys.any((k) => k.toLowerCase() == 'idempotency-key') ?? false);
    var retriedAuth = false;
    var attempt = 0;
    final target = _target(method, path);
    // a foreign preview host never sees caller-supplied secrets either (only X-AC-Preview / If-None-Match matter there)
    final extra = target.foreign ? {for (final e in (headers ?? const <String, String>{}).entries) if (_foreignSafeHeader(e.key)) e.key: e.value} : headers;
    while (true) {
      final sentAccess = target.foreign ? null : session.accessToken;
      final Response<String> res;
      try {
        res = await dio.request<String>(
          '${target.base}$path',
          data: _encodeBody(body),
          queryParameters: query,
          options: Options(method: method, responseType: ResponseType.plain, followRedirects: false, maxRedirects: 0, headers: _headers(target.foreign, target.previewToken, sentAccess, extra, body)),
        );
      } on DioException catch (e) {
        final err = apiExceptionFromDio(e);
        if (idempotent && err.isNetwork && attempt < config.maxRetries) {
          attempt++;
          await Future<void>.delayed(config.backoff(attempt));
          continue;
        }
        throw err;
      }
      final status = res.statusCode ?? 0;
      if (status >= 300 && status < 400 && status != 304) {
        // never followed, never absorbed (a redirect would carry X-AC-Cart / X-AC-Device to whatever host it names)
        throw ApiException(code: ApiErrorCodes.badResponse, message: 'The server answered with an unexpected redirect.', status: status);
      }
      final hdrs = _lowerHeaders(res.headers);
      final json = _decode(res.data);
      if (!target.foreign) await _absorbHeaders(hdrs, signedIn: sentAccess != null);
      if ((status >= 200 && status < 300) || status == 304) {
        return ApiResponse(status: status, json: json, headers: hdrs, origin: httpOriginOf(target.base), previewed: target.previewToken != null || (extra?.keys.any((k) => k.toLowerCase() == 'x-ac-preview') ?? false));
      }
      final err = apiExceptionFromBody(status, json);
      if (status == 401 && !target.foreign && !_isAuthRoute(path)) {
        if (err.code == ApiErrorCodes.deviceMismatch) {
          await session.clearTokens();
          session.emit(SessionEvent.deviceMismatch);
          throw err;
        }
        if ((err.code == ApiErrorCodes.tokenExpired || err.code == ApiErrorCodes.tokenInvalid) && sentAccess != null && !retriedAuth) {
          retriedAuth = true;
          // Another caller already refreshed while this request was in flight → just retry with the new token.
          if (session.accessToken != null && session.accessToken != sentAccess) continue;
          final outcome = await refreshTokens();
          if (outcome == RefreshOutcome.refreshed) continue;
          throw ApiException(code: ApiErrorCodes.sessionExpired, message: 'Your session has expired. Please sign in again.', status: 401);
        }
      }
      throw err;
    }
  }

  /// One refresh at a time: concurrent callers await the same future. Never runs two refreshes in parallel
  /// (presenting a rotated refresh token twice revokes the whole login family, SPEC §6.1).
  Future<RefreshOutcome> refreshTokens() {
    return _refreshing ??= _doRefresh().whenComplete(() => _refreshing = null);
  }

  /// The refresh currently in flight (sign-out awaits it so a late answer cannot race the logout).
  Future<void> settleRefresh() async {
    final r = _refreshing;
    if (r == null) return;
    try {
      await r;
    } catch (_) {
      // the caller of the refresh handles its error
    }
  }

  Future<RefreshOutcome> _doRefresh() async {
    final generation = session.generation;
    final refresh = session.refreshToken;
    if (refresh == null || refresh.isEmpty) {
      await _expire(generation);
      return RefreshOutcome.rejected;
    }
    final Response<String> res;
    try {
      res = await dio.request<String>(
        '$_apiBase/auth/refresh',
        data: jsonEncode({'refreshToken': refresh}),
        options: Options(method: 'POST', responseType: ResponseType.plain, followRedirects: false, maxRedirects: 0, headers: _headers(false, null, null, null, const {})),
      );
    } on DioException catch (e) {
      // Network trouble: keep the tokens (the refresh token may still be valid) and fail this request only.
      throw apiExceptionFromDio(e);
    }
    final status = res.statusCode ?? 0;
    final json = _decode(res.data);
    if (status >= 200 && status < 300) {
      final tokens = AuthTokens.fromJson(asMap(asMap(json)['tokens']));
      if (tokens.accessToken.isEmpty) {
        await _expire(generation);
        return RefreshOutcome.rejected;
      }
      // signed out (or signed in again) while the refresh was in flight → drop the stale pair
      if (!await session.saveTokensIf(tokens, generation)) return RefreshOutcome.rejected;
      return RefreshOutcome.refreshed;
    }
    if (status == 429 || status >= 500 || (status >= 300 && status < 400)) throw apiExceptionFromBody(status, json);
    await _expire(generation);
    return RefreshOutcome.rejected;
  }

  /// Signs out after a rejected refresh — unless the session already changed since the refresh started.
  Future<void> _expire(int generation) async {
    if (generation != session.generation || !session.hasTokens) return;
    await session.clearTokens();
    session.emit(SessionEvent.expired);
  }

  Map<String, Object?> _headers(bool foreign, String? previewToken, String? access, Map<String, String>? extra, Object? body) {
    final h = <String, Object?>{
      'Accept': 'application/json',
      // the install id is this store's business only (a foreign preview host never learns it)
      if (!foreign) 'X-AC-Device': session.deviceId,
      'X-AC-App': _appVersion ?? '1.0.0+1',
      'X-AC-Platform': _platform,
      'X-AC-Engine': '${AppConfig.engineVersion}',
      'X-AC-Lang': _language(),
      'X-AC-Preview': ?previewToken,
    };
    if (!foreign) {
      if (access != null && access.isNotEmpty) h['Authorization'] = 'Bearer $access';
      final cart = session.cartToken;
      if (cart != null && cart.isNotEmpty) h['X-AC-Cart'] = cart;
    }
    if (body != null && body is! FormData) h['Content-Type'] = 'application/json';
    if (extra != null) h.addAll(extra);
    return h;
  }

  static bool _foreignSafeHeader(String name) {
    final n = name.toLowerCase();
    return n == 'x-ac-preview' || n == 'if-none-match' || n == 'accept';
  }

  Object? _encodeBody(Object? body) {
    if (body == null || body is FormData || body is String) return body;
    return jsonEncode(body);
  }

  Future<void> _absorbHeaders(Map<String, String> headers, {required bool signedIn}) async {
    final rel = int.tryParse(headers['x-ac-release'] ?? '');
    if (rel != null && !_release.isClosed) _release.add(rel);
    final cart = headers['x-ac-cart'];
    if (cart != null && cart.isNotEmpty && !signedIn) await session.setCartToken(cart);
  }

  static Map<String, String> _lowerHeaders(Headers headers) {
    final out = <String, String>{};
    headers.forEach((name, values) => out[name.toLowerCase()] = values.join(', '));
    return out;
  }

  static Object? _decode(Object? data) {
    if (data == null) return null;
    if (data is! String) return data;
    if (data.trim().isEmpty) return null;
    try {
      return jsonDecode(data);
    } catch (_) {
      return null;
    }
  }

  Future<void> dispose() async {
    await _release.close();
    dio.close(force: true);
  }
}
