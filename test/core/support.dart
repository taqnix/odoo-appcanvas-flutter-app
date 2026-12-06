// Test support for the core layer: a scripted Dio adapter (no network), a ProviderContainer factory wired to it,
// and fakes for push and analytics.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:appcanvas_app/core/api/api_client.dart';
import 'package:appcanvas_app/core/api/storage.dart';
import 'package:appcanvas_app/core/json.dart';
import 'package:appcanvas_app/core/providers.dart';
import 'package:appcanvas_app/core/push/push_gateway.dart';
import 'package:appcanvas_app/core/push/push_service.dart';
import 'package:appcanvas_app/core/repositories.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class Reply {
  const Reply(this.status, [this.json, this.headers = const {}, this.raw]);
  final int status;
  final Object? json;
  final Map<String, String> headers;
  /// raw body (instead of json)
  final String? raw;
}

class Sent {
  Sent(this.method, this.uri, this.headers, this.body, this.contentType);
  final String method;
  final Uri uri;
  final Map<String, String> headers;
  final Object? body;
  final String? contentType;
  String get path {
    final p = uri.path;
    final i = p.indexOf('/appcanvas/v1');
    return i < 0 ? p : p.substring(i + '/appcanvas/v1'.length);
  }

  String? header(String name) => headers[name.toLowerCase()];
}

typedef Handler = FutureOr<Reply> Function(Sent req);

/// Scripted transport. A handler returns a [Reply] or throws a [DioException] (network failures).
class FakeAdapter implements HttpClientAdapter {
  FakeAdapter([Handler? handler]) : handler = handler ?? ((_) => const Reply(200, {}));
  Handler handler;
  final List<Sent> requests = [];

  Iterable<Sent> to(String method, String path) => requests.where((r) => r.method == method && r.path == path);

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    Object? body;
    if (requestStream != null) {
      final bytes = <int>[];
      await for (final chunk in requestStream) {
        bytes.addAll(chunk);
      }
      final text = utf8.decode(bytes, allowMalformed: true);
      try {
        body = jsonDecode(text);
      } catch (_) {
        body = text;
      }
    }
    final headers = <String, String>{for (final e in options.headers.entries) e.key.toLowerCase(): '${e.value}'};
    final sent = Sent(options.method, options.uri, headers, body, options.contentType ?? headers['content-type']);
    requests.add(sent);
    final reply = await handler(sent);
    final text = reply.raw ?? (reply.json == null ? '' : jsonEncode(reply.json));
    return ResponseBody.fromString(text, reply.status, headers: {
      Headers.contentTypeHeader: ['application/json; charset=utf-8'],
      for (final e in reply.headers.entries) e.key: [e.value],
    });
  }

  @override
  void close({bool force = false}) {}
}

DioException networkError(Sent req, [DioExceptionType type = DioExceptionType.connectionError]) =>
    DioException(requestOptions: RequestOptions(path: req.uri.toString()), type: type, error: const SocketException('offline'));

class FakePushGateway implements PushGateway {
  FakePushGateway({this.available = false, this.tokenValue = 'fcm-token-0123456789abcdef'});
  bool available;
  String tokenValue;
  int permissionRequests = 0;
  bool permissionGranted = true;
  final subscribed = <String>{};
  final foregroundCtrl = StreamController<PushMessage>.broadcast();
  final openedCtrl = StreamController<PushMessage>.broadcast();
  final refreshCtrl = StreamController<String>.broadcast();
  PushMessage? initial;

  @override
  Future<bool> init() async => available;
  @override
  Future<bool> requestPermission() async {
    permissionRequests++;
    return permissionGranted;
  }

  @override
  Future<String?> token() async => tokenValue;
  @override
  Future<void> deleteToken() async => tokenValue = '';
  @override
  Stream<String> get tokenRefresh => refreshCtrl.stream;
  @override
  Future<void> subscribe(String topic) async => subscribed.add(topic);
  @override
  Future<void> unsubscribe(String topic) async => subscribed.remove(topic);
  @override
  Stream<PushMessage> get foreground => foregroundCtrl.stream;
  @override
  Stream<PushMessage> get opened => openedCtrl.stream;
  @override
  Future<PushMessage?> initialMessage() async => initial;
}

class RecordingAnalytics implements Analytics {
  final events = <({String name, JsonMap props})>[];
  @override
  void track(String name, {String? screen, String? node, JsonMap props = const {}, JsonMap? experiment}) => events.add((name: name, props: props));
  Iterable<String> get names => events.map((e) => e.name);
}

/// A container whose API client talks to [adapter] and whose storage is in memory.
ProviderContainer makeContainer(
  FakeAdapter adapter, {
  CoreStorage? storage,
  FakePushGateway? gateway,
  RecordingAnalytics? analytics,
  JsonMap release = const {},
  List<Override> overrides = const [],
}) {
  final store = storage ?? CoreStorage.memory();
  final c = ProviderContainer(overrides: [
    coreStorageProvider.overrideWithValue(store),
    apiAdapterProvider.overrideWithValue(adapter),
    apiClientConfigProvider.overrideWithValue(ApiClientConfig(backoff: (_) => Duration.zero)),
    releaseConfigProvider.overrideWithValue(release),
    analyticsProvider.overrideWithValue(analytics ?? RecordingAnalytics()),
    pushServiceProvider.overrideWith((ref) {
      final s = PushService(
        api: ref.watch(apiClientProvider),
        storage: store,
        release: () => ref.read(releaseConfigProvider),
        locale: () => ref.read(languageProvider),
        analytics: () => ref.read(analyticsProvider),
        gateway: gateway ?? FakePushGateway(),
        platform: 'ios',
      );
      ref.onDispose(s.dispose);
      return s;
    }),
    ...overrides,
  ]);
  return c;
}

/// Reads a JSON fixture captured from the live test site.
Object? fixture(String name) => jsonDecode(File('test/fixtures/$name.json').readAsStringSync());
JsonMap fixtureMap(String name) => asMap(fixture(name));

JsonMap userJson({int id = 7, String email = 'ann@example.com', int unread = 0}) =>
    {'id': id, 'email': email, 'firstName': 'Ann', 'lastName': 'Lee', 'displayName': 'Ann Lee', 'phone': '', 'avatar': null, 'role': 'customer', 'ordersCount': 0, 'wishlistCount': 0, 'notificationsUnread': unread, 'loggedIn': true};

JsonMap authJson({int id = 7, String access = 'access-1', String refresh = 'refresh-1'}) =>
    {'user': userJson(id: id), 'tokens': {'accessToken': access, 'refreshToken': refresh, 'tokenType': 'Bearer', 'expiresIn': 900, 'refreshExpiresIn': 7776000}};

JsonMap cartJson({int count = 0, String? token}) => {
      'token': ?token,
      'items': count == 0
          ? <Object>[]
          : [
              {'key': 'k1', 'productId': 96, 'variationId': 0, 'name': 'Aviator Sunglasses', 'qty': count, 'unitPrice': {'current': 4900, 'formatted': {'current': r'$49.00'}}, 'lineTotal': {'current': 4900 * count, 'formatted': r'$98.00'}},
            ],
      'coupons': <Object>[],
      'totals': {'subtotal': 4900 * count, 'total': 4900 * count, 'formatted': {'total': '\$${49 * count}.00'}},
      'count': count,
    };
