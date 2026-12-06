import 'dart:async';

import 'package:appcanvas_app/app/config.dart';
import 'package:appcanvas_app/core/api/api_client.dart';
import 'package:appcanvas_app/core/api/errors.dart';
import 'package:appcanvas_app/core/api/session.dart';
import 'package:appcanvas_app/core/api/storage.dart';
import 'package:appcanvas_app/core/models/common.dart';
import 'package:appcanvas_app/core/providers.dart' show PreviewSession;
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

({DioApiClient api, ClientSession session, CoreStorage storage, FakeAdapter adapter}) build({
  Handler? handler,
  Map<String, String>? secrets,
  Map<String, Object>? prefs,
  PreviewSession? Function()? preview,
  String lang = 'en',
}) {
  final storage = CoreStorage.memory(prefs: prefs, secrets: secrets);
  final session = ClientSession(storage);
  final adapter = FakeAdapter(handler);
  final api = DioApiClient(
    session: session,
    adapter: adapter,
    language: () => lang,
    preview: preview,
    appVersion: () async => '2.3.4+56',
    platform: 'ios',
    config: ApiClientConfig(backoff: (_) => Duration.zero),
  );
  return (api: api, session: session, storage: storage, adapter: adapter);
}

Future<ApiException> expectApiError(Future<Object?> f) async {
  try {
    await f;
  } on ApiException catch (e) {
    return e;
  }
  fail('expected ApiException');
}

void main() {
  group('headers', () {
    test('every request carries the app headers; device id is generated once and persisted', () async {
      final t = build(lang: 'ar', secrets: {StorageKeys.accessToken: 'acc', StorageKeys.refreshToken: 'ref'}, prefs: {StorageKeys.cartToken: 'cart-1'});
      await t.api.get('/bootstrap', headers: {'If-None-Match': '"abc"'});
      final h = t.adapter.requests.single.headers;
      expect(h['x-ac-device'], matches(RegExp(r'^[0-9a-f-]{36}$')));
      expect(h['x-ac-app'], '2.3.4+56');
      expect(h['x-ac-platform'], 'ios');
      expect(h['x-ac-lang'], 'ar');
      expect(h['x-ac-engine'], '${AppConfig.engineVersion}');
      expect(h['authorization'], 'Bearer acc');
      expect(h['x-ac-cart'], 'cart-1');
      expect(h['if-none-match'], '"abc"');
      expect(h.containsKey('x-ac-preview'), isFalse);
      expect(t.adapter.requests.single.uri.toString(), '${AppConfig.apiBase}/bootstrap');
      expect(t.storage.prefs.getString(StorageKeys.deviceId), h['x-ac-device']);

      final again = ClientSession(t.storage);
      await again.load();
      expect(again.deviceId, h['x-ac-device']);
    });

    test('preview of this site sends X-AC-Preview with the bearer', () async {
      final t = build(preview: () => const PreviewSession(site: AppConfig.siteUrl, token: 'pv1'), secrets: {StorageKeys.accessToken: 'acc'});
      await t.api.get('/screens/home');
      final r = t.adapter.requests.single;
      expect(r.header('x-ac-preview'), 'pv1');
      expect(r.header('authorization'), 'Bearer acc');
      expect(r.uri.toString(), startsWith(AppConfig.apiBase));
    });

    test('preview of another site uses that site and never leaks bearer or cart token', () async {
      final t = build(preview: () => const PreviewSession(site: 'https://other.example.com/', token: 'pv2'), secrets: {StorageKeys.accessToken: 'acc'}, prefs: {StorageKeys.cartToken: 'cart-1'});
      await t.api.get('/bootstrap');
      final r = t.adapter.requests.single;
      expect(r.uri.toString(), 'https://other.example.com${AppConfig.restBase}/bootstrap');
      expect(r.header('x-ac-preview'), 'pv2');
      expect(r.header('authorization'), isNull);
      expect(r.header('x-ac-cart'), isNull);
    });

    test('query maps, JSON bodies and the X-AC-Release stream', () async {
      final t = build(handler: (r) => const Reply(200, {'ok': true}, {'X-AC-Release': '42'}));
      final releases = <int>[];
      final sub = t.api.releaseNumbers.listen(releases.add);
      await t.api.get('/products', query: {'page': 2, 'attributes[a2]': 'v32,v31'});
      final res = await t.api.post('/cart/items', body: {'productId': 5});
      await Future<void>.delayed(Duration.zero);
      expect(t.adapter.requests.first.uri.queryParameters, {'page': '2', 'attributes[a2]': 'v32,v31'});
      expect(t.adapter.requests.last.body, {'productId': 5});
      expect(t.adapter.requests.last.header('content-type'), contains('application/json'));
      expect(res.map['ok'], true);
      expect(releases, [42, 42]);
      await sub.cancel();
    });
  });

  group('cart token', () {
    test('rotated X-AC-Cart response header replaces the stored token (guests)', () async {
      var n = 0;
      final t = build(handler: (r) => Reply(200, {'items': []}, {'X-AC-Cart': 'tok-${++n}'}));
      await t.api.post('/cart/items', body: {'productId': 1});
      await t.api.get('/cart');
      await t.api.get('/cart');
      expect(t.adapter.requests[0].header('x-ac-cart'), isNull);
      expect(t.adapter.requests[1].header('x-ac-cart'), 'tok-1');
      expect(t.adapter.requests[2].header('x-ac-cart'), 'tok-2');
      expect(t.storage.prefs.getString(StorageKeys.cartToken), 'tok-3');
    });

    test('signed-in requests do not adopt a cart token', () async {
      final t = build(secrets: {StorageKeys.accessToken: 'acc'}, handler: (r) => const Reply(200, {}, {'X-AC-Cart': 'tok-x'}));
      await t.api.get('/cart');
      expect(t.session.cartToken, isNull);
    });
  });

  group('refresh', () {
    test('20 parallel 401s trigger exactly ONE refresh; the new pair is persisted before the retries', () async {
      late final ({DioApiClient api, ClientSession session, CoreStorage storage, FakeAdapter adapter}) t;
      var refreshCalls = 0;
      final persistedAtRetry = <String?>[];
      t = build(
        secrets: {StorageKeys.accessToken: 'old', StorageKeys.refreshToken: 'r-old'},
        handler: (r) async {
          if (r.path == '/auth/refresh') {
            refreshCalls++;
            expect(r.body, {'refreshToken': 'r-old'});
            await Future<void>.delayed(const Duration(milliseconds: 20));
            return const Reply(200, {'tokens': {'accessToken': 'new', 'refreshToken': 'r-new', 'expiresIn': 900}});
          }
          if (r.header('authorization') == 'Bearer old') {
            return const Reply(401, {'code': 'appcanvas_token_expired', 'message': 'expired', 'data': {'status': 401}});
          }
          persistedAtRetry.add(await t.storage.secure.read(StorageKeys.refreshToken));
          return const Reply(200, {'id': 1});
        },
      );
      final results = await Future.wait([for (var i = 0; i < 20; i++) t.api.get('/me')]);
      expect(results.every((r) => r.status == 200), isTrue);
      expect(refreshCalls, 1);
      expect(persistedAtRetry, everyElement('r-new'));
      expect(t.session.accessToken, 'new');
      expect(await t.storage.secure.read(StorageKeys.accessToken), 'new');
    });

    test('a request that fails after another caller refreshed just retries with the new token', () async {
      var refreshCalls = 0;
      final gate = Completer<void>();
      final t = build(
        secrets: {StorageKeys.accessToken: 'old', StorageKeys.refreshToken: 'r-old'},
        handler: (r) async {
          if (r.path == '/auth/refresh') {
            refreshCalls++;
            return const Reply(200, {'tokens': {'accessToken': 'new', 'refreshToken': 'r-new'}});
          }
          if (r.path == '/slow' && r.header('authorization') == 'Bearer old') {
            await gate.future;
            return const Reply(401, {'code': 'appcanvas_token_invalid', 'message': 'x'});
          }
          if (r.header('authorization') == 'Bearer old') return const Reply(401, {'code': 'appcanvas_token_expired', 'message': 'x'});
          return const Reply(200, {});
        },
      );
      final slow = t.api.get('/slow');
      await t.api.get('/fast');
      gate.complete();
      await slow;
      expect(refreshCalls, 1);
      expect(t.adapter.requests.where((r) => r.path == '/slow').last.header('authorization'), 'Bearer new');
    });

    test('refresh rejected → tokens cleared, expired event, sessionExpired error, no loop', () async {
      var refreshCalls = 0;
      final t = build(
        secrets: {StorageKeys.accessToken: 'old', StorageKeys.refreshToken: 'r-old'},
        handler: (r) {
          if (r.path == '/auth/refresh') {
            refreshCalls++;
            return const Reply(401, {'code': 'appcanvas_token_reused', 'message': 'reused'});
          }
          return const Reply(401, {'code': 'appcanvas_token_expired', 'message': 'expired'});
        },
      );
      final events = <SessionEvent>[];
      await t.session.load();
      final sub = t.session.events.listen(events.add);
      final errors = await Future.wait([for (var i = 0; i < 5; i++) expectApiError(t.api.get('/me'))]);
      await Future<void>.delayed(Duration.zero);
      expect(refreshCalls, 1);
      expect(errors.map((e) => e.code).toSet(), {ApiErrorCodes.sessionExpired});
      expect(t.session.hasTokens, isFalse);
      expect(await t.storage.secure.read(StorageKeys.refreshToken), isNull);
      expect(events, [SessionEvent.expired]);
      await sub.cancel();
    });

    test('refresh hit by a network error keeps the tokens', () async {
      final t = build(
        secrets: {StorageKeys.accessToken: 'old', StorageKeys.refreshToken: 'r-old'},
        handler: (r) {
          if (r.path == '/auth/refresh') throw networkError(r);
          return const Reply(401, {'code': 'appcanvas_token_expired', 'message': 'expired'});
        },
      );
      final e = await expectApiError(t.api.get('/me'));
      expect(e.isNetwork, isTrue);
      expect(t.session.refreshToken, 'r-old');
    });

    test('device mismatch signs out', () async {
      final t = build(secrets: {StorageKeys.accessToken: 'acc', StorageKeys.refreshToken: 'r'}, handler: (r) => const Reply(401, {'code': 'appcanvas_token_device_mismatch', 'message': 'x'}));
      await t.session.load();
      final events = <SessionEvent>[];
      final sub = t.session.events.listen(events.add);
      final e = await expectApiError(t.api.get('/me'));
      await Future<void>.delayed(Duration.zero);
      expect(e.code, ApiErrorCodes.deviceMismatch);
      expect(t.session.hasTokens, isFalse);
      expect(events, [SessionEvent.deviceMismatch]);
      expect(t.adapter.to('POST', '/auth/refresh'), isEmpty);
      await sub.cancel();
    });

    test('401 on /auth/* routes never refreshes', () async {
      final t = build(secrets: {StorageKeys.accessToken: 'acc', StorageKeys.refreshToken: 'r'}, handler: (r) => const Reply(401, {'code': 'appcanvas_invalid_credentials', 'message': 'Wrong password'}));
      final e = await expectApiError(t.api.post('/auth/login', body: {'login': 'a', 'password': 'b'}));
      expect(e.code, 'appcanvas_invalid_credentials');
      expect(e.message, 'Wrong password');
      expect(t.adapter.requests, hasLength(1));
    });
  });

  group('errors', () {
    test('error body shape → ApiException with code, message, status, data', () async {
      final t = build(handler: (r) => const Reply(409, {'code': 'appcanvas_out_of_stock', 'message': 'Sold out', 'data': {'status': 409, 'available': 0}}));
      final e = await expectApiError(t.api.post('/cart/items', body: {}));
      expect((e.status, e.code, e.message, e.data['available']), (409, 'appcanvas_out_of_stock', 'Sold out', 0));
    });

    test('422 data.fields → fields map (strings and lists)', () async {
      final t = build(handler: (r) => const Reply(422, {
            'code': 'appcanvas_checkout_invalid',
            'message': 'Please check the form',
            'data': {'status': 422, 'fields': {'billing_email': 'Invalid email', 'billing_phone': ['Required', 'x']}},
          }));
      final e = await expectApiError(t.api.post('/checkout', body: {}));
      expect(e.fields, {'billing_email': 'Invalid email', 'billing_phone': 'Required'});
    });

    test('non-JSON error body falls back to a friendly message', () async {
      final t = build(handler: (r) => const Reply(502, null, {}, '<html>Bad gateway</html>'));
      final e = await expectApiError(t.api.get('/cart'));
      expect(e.status, 502, reason: e.toString());
      expect(e.code, 'appcanvas_http_502');
      expect(e.message, isNotEmpty);
    });

    test('network failure and timeout → status 0 with friendly messages', () async {
      final t = build(handler: (r) => throw networkError(r));
      final e = await expectApiError(t.api.post('/events', body: {}));
      expect((e.status, e.code, e.isNetwork), (0, ApiErrorCodes.network, true));
      t.adapter.handler = (r) => throw networkError(r, DioExceptionType.receiveTimeout);
      final e2 = await expectApiError(t.api.post('/events', body: {}));
      expect((e2.status, e2.code), (0, ApiErrorCodes.timeout));
      expect(e2.message, contains('timed out'));
    });

    test('304 is a response, not an error; ETag passthrough', () async {
      final t = build(handler: (r) => const Reply(304, null, {'ETag': '"v2"'}));
      final r = await t.api.get('/bootstrap', headers: {'If-None-Match': '"v2"'});
      expect(r.notModified, isTrue);
      expect(r.etag, '"v2"');
    });
  });

  group('retries', () {
    test('GET network failures are retried twice', () async {
      var calls = 0;
      final t = build(handler: (r) => ++calls < 3 ? throw networkError(r) : const Reply(200, {'ok': 1}));
      final r = await t.api.get('/products');
      expect(r.status, 200);
      expect(calls, 3);
    });

    test('GET gives up after 2 retries', () async {
      final t = build(handler: (r) => throw networkError(r));
      await expectApiError(t.api.get('/products'));
      expect(t.adapter.requests, hasLength(3));
    });

    test('POST without Idempotency-Key is never retried', () async {
      final t = build(handler: (r) => throw networkError(r));
      await expectApiError(t.api.post('/cart/items', body: {'productId': 1}));
      expect(t.adapter.requests, hasLength(1));
    });

    test('POST with Idempotency-Key is retried with the same key', () async {
      var calls = 0;
      final t = build(handler: (r) => ++calls == 1 ? throw networkError(r) : const Reply(201, {'order': {'id': 9}}));
      await t.api.post('/checkout', body: {}, headers: {'Idempotency-Key': 'key-12345678'});
      expect(t.adapter.requests.map((r) => r.header('idempotency-key')), ['key-12345678', 'key-12345678']);
    });

    test('HTTP errors are not retried', () async {
      final t = build(handler: (r) => const Reply(500, {'code': 'x', 'message': 'boom'}));
      await expectApiError(t.api.get('/products'));
      expect(t.adapter.requests, hasLength(1));
    });
  });
}
