import 'dart:async';
import 'dart:convert';

import 'package:appcanvas_app/core/json.dart';
import 'package:appcanvas_app/core/models/common.dart';
import 'package:appcanvas_app/core/providers.dart';
import 'package:appcanvas_app/core/repositories.dart';
import 'package:appcanvas_app/engine/release/release.dart';
import 'package:appcanvas_app/engine/release/release_disk.dart';
import 'package:appcanvas_app/engine/release/release_store.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

JsonMap bootstrap({int number = 1, String etag = 'e1', int minEngine = 1, JsonMap extra = const {}}) => {
      'engine': 1,
      'minEngine': minEngine,
      'release': {'id': number, 'number': number, 'etag': etag, 'preview': false},
      'app': {'name': 'Shop'},
      'theme': {},
      'navigation': {'type': 'bottomTabs', 'items': []},
      'features': {},
      'languages': {'default': 'en', 'supported': [{'code': 'en', 'rtl': false}, {'code': 'ar', 'rtl': true}]},
      'i18n': {},
      'store': {'currency': {'symbol': r'$'}},
      'maintenance': {'enabled': false, 'message': ''},
      'update': {'min': {'ios': '', 'android': ''}, 'storeUrls': {}},
      'screens': {
        'home': {'etag': 'h$number', 'kind': 'home'},
        'cart': {'etag': 'c$number', 'kind': 'cart'},
      },
      'inline': {
        'home': {'slug': 'home', 'kind': 'home', 'regions': {'body': {'id': 'b', 'type': 'region', 'children': []}}},
      },
      ...extra,
    };

class FakeApi implements ApiClient {
  JsonMap boot = bootstrap();
  String etag = '"e1"';
  bool offline = false;
  int unauthorized = 0;
  final List<String> calls = [];
  final StreamController<int> releases = StreamController<int>.broadcast();
  final Map<String, JsonMap> screens = {
    'cart': {'slug': 'cart', 'kind': 'cart', 'etag': 'c1', 'regions': {'body': {'id': 'b', 'type': 'region', 'children': []}}},
  };

  @override
  Future<ApiResponse> get(String path, {Map<String, dynamic>? query, Map<String, String>? headers}) async {
    calls.add('$path ${headers?['If-None-Match'] ?? ''}'.trim());
    if (offline) throw ApiException(code: 'network', message: 'offline');
    if (unauthorized > 0) {
      unauthorized--;
      throw ApiException(code: 'appcanvas_token_device_mismatch', message: 'device', status: 401);
    }
    if (path == '/bootstrap') {
      if (headers?['If-None-Match'] == etag) return const ApiResponse(status: 304);
      return ApiResponse(status: 200, json: jsonDecode(jsonEncode(boot)), headers: {'etag': etag});
    }
    final slug = path.split('/').last;
    if (headers?['If-None-Match'] == '"s-$slug"') return const ApiResponse(status: 304);
    return ApiResponse(status: 200, json: screens[slug], headers: {'etag': '"s-$slug"'});
  }

  @override
  Stream<int> get releaseNumbers => releases.stream;
  @override
  String get deviceId => 'dev-1';
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

ProviderContainer make(FakeApi api, MemoryReleaseDisk disk, {String version = '1.0.0'}) {
  final c = ProviderContainer(overrides: [
    apiClientProvider.overrideWithValue(api),
    releaseDiskProvider.overrideWithValue(disk),
    appVersionProvider.overrideWithValue(version),
  ]);
  addTearDown(c.dispose);
  return c;
}

Future<void> settle() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  test('first launch fetches /bootstrap and writes the disk cache', () async {
    final api = FakeApi();
    final disk = MemoryReleaseDisk();
    final c = make(api, disk);
    await c.read(releaseProvider.notifier).start();
    final st = c.read(releaseProvider);
    expect(st.release!.number, 1);
    expect(st.fromCache, isFalse);
    expect(disk.release!.etag, '"e1"');
    expect(api.calls, ['/bootstrap']);
  });

  test('cache hit renders immediately and revalidates with If-None-Match (304 → unchanged)', () async {
    final api = FakeApi();
    final disk = MemoryReleaseDisk()..release = CachedDoc(jsonEncode(bootstrap()), '"e1"');
    final c = make(api, disk);
    await c.read(releaseProvider.notifier).start();
    expect(c.read(releaseProvider).fromCache, isTrue);
    await settle();
    expect(api.calls, ['/bootstrap "e1"']);
    expect(c.read(releaseProvider).pending, isNull);
  });

  test('a newer release is held as pending and swapped on the next navigation', () async {
    final api = FakeApi()
      ..boot = bootstrap(number: 2, etag: 'e2')
      ..etag = '"e2"';
    final disk = MemoryReleaseDisk()..release = CachedDoc(jsonEncode(bootstrap()), '"e1"');
    final c = make(api, disk);
    await c.read(releaseProvider.notifier).start();
    await settle();
    expect(c.read(releaseProvider).release!.number, 1);
    expect(c.read(releaseProvider).pending!.number, 2);
    expect(disk.release!.etag, '"e2"');
    final rev = c.read(releaseProvider).revision;
    expect(c.read(releaseProvider.notifier).applyPending(), isTrue);
    expect(c.read(releaseProvider).release!.number, 2);
    expect(c.read(releaseProvider).revision, rev + 1);
  });

  test('X-AC-Release newer than the cached number triggers a refetch', () async {
    final api = FakeApi();
    final c = make(api, MemoryReleaseDisk());
    await c.read(releaseProvider.notifier).start();
    api
      ..boot = bootstrap(number: 3, etag: 'e3')
      ..etag = '"e3"';
    api.releases.add(1);
    await settle();
    expect(api.calls.length, 1);
    api.releases.add(3);
    await settle();
    expect(c.read(releaseProvider).pending!.number, 3);
  });

  test('a stale bearer (401) on /bootstrap is retried once as a guest', () async {
    final api = FakeApi()..unauthorized = 1;
    final c = make(api, MemoryReleaseDisk());
    await c.read(releaseProvider.notifier).start();
    expect(c.read(releaseProvider).release, isNotNull);
    expect(api.calls, ['/bootstrap', '/bootstrap']);
  });

  test('offline first launch → error; retry recovers', () async {
    final api = FakeApi()..offline = true;
    final c = make(api, MemoryReleaseDisk());
    await c.read(releaseProvider.notifier).start();
    expect(c.read(releaseProvider).error, isNotNull);
    api.offline = false;
    await c.read(releaseProvider.notifier).retry();
    expect(c.read(releaseProvider).release, isNotNull);
  });

  test('offline second launch renders from the disk cache, screens included', () async {
    final api = FakeApi();
    final disk = MemoryReleaseDisk();
    final c1 = make(api, disk);
    await c1.read(releaseProvider.notifier).start();
    await c1.read(releaseProvider.notifier).screen('cart');
    final offline = FakeApi()..offline = true;
    final c2 = make(offline, disk);
    await c2.read(releaseProvider.notifier).start();
    expect(c2.read(releaseProvider).release!.number, 1);
    final cart = await c2.read(releaseProvider.notifier).screen('cart');
    expect(cart.kind, 'cart');
    expect(c2.read(releaseProvider.notifier).screenNow('home'), isNotNull);
  });

  test('screens: inline first, then GET with ETag cache (same etag → no network)', () async {
    final api = FakeApi();
    final disk = MemoryReleaseDisk();
    final c = make(api, disk);
    await c.read(releaseProvider.notifier).start();
    expect(c.read(releaseProvider.notifier).screenNow('home')!.slug, 'home');
    await c.read(releaseProvider.notifier).screen('cart');
    expect(api.calls.last, '/screens/cart');
    final c2 = make(api, disk);
    await c2.read(releaseProvider.notifier).start();
    api.calls.clear();
    disk.screens['cart'] = CachedDoc(disk.screens['cart']!.body, 'c1');
    await c2.read(releaseProvider.notifier).screen('cart');
    expect(api.calls.where((x) => x.startsWith('/screens')), isEmpty);
  });

  test('engine gate: minEngine above this build → banner only; min version → forced update; maintenance', () async {
    final api = FakeApi()..boot = bootstrap(minEngine: 99);
    final c = make(api, MemoryReleaseDisk());
    await c.read(releaseProvider.notifier).start();
    var g = c.read(releaseGateProvider);
    expect(g.kind, GateKind.none);
    expect(g.engineOutdated, isTrue);

    final api2 = FakeApi()..boot = bootstrap(extra: {'update': {'min': {'ios': '2.0.0', 'android': '2.0.0'}, 'storeUrls': {}}});
    final c2 = make(api2, MemoryReleaseDisk(), version: '1.9.9');
    await c2.read(releaseProvider.notifier).start();
    expect(c2.read(releaseGateProvider).kind, GateKind.forcedUpdate);

    final api3 = FakeApi()..boot = bootstrap(extra: {'maintenance': {'enabled': true, 'message': 'Back at 5'}});
    final c3 = make(api3, MemoryReleaseDisk());
    await c3.read(releaseProvider.notifier).start();
    g = c3.read(releaseGateProvider);
    expect(g.kind, GateKind.maintenance);
    expect(g.message, 'Back at 5');
  });

  test('preview: polls and live-reloads; leaving restores the live release', () async {
    final api = FakeApi();
    final c = ProviderContainer(overrides: [
      apiClientProvider.overrideWithValue(api),
      releaseDiskProvider.overrideWithValue(MemoryReleaseDisk()),
      previewPollIntervalProvider.overrideWithValue(const Duration(milliseconds: 10)),
    ]);
    addTearDown(c.dispose);
    await c.read(releaseProvider.notifier).start();
    api.boot = bootstrap(number: 0, etag: 'draft', extra: {'release': {'id': 0, 'number': 0, 'preview': true, 'draftRev': 4}});
    c.read(previewSessionProvider.notifier).state = const PreviewSession(site: 's', token: 't');
    await settle();
    expect(c.read(releaseProvider).release!.isPreview, isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(api.calls.any((x) => x.startsWith('/preview/poll')), isTrue);
    api.boot = bootstrap(number: 1);
    c.read(previewSessionProvider.notifier).state = null;
    await settle();
    expect(c.read(releaseProvider).release!.isPreview, isFalse);
  });

  test('required blocks are injected into old releases', () {
    final def = ScreenDef.fromJson({'slug': 'cart', 'kind': 'cart', 'regions': {'body': {'id': 'b', 'type': 'region', 'children': []}}});
    expect(def.body.children.map((n) => n.type), ['cart.items']);
    final ok = ScreenDef.fromJson({'slug': 'cart', 'kind': 'cart', 'regions': {'body': {'id': 'b', 'type': 'region', 'children': [{'id': 'x', 'type': 'cart.items'}]}}});
    expect(ok.body.children.length, 1);
    final cat = ScreenDef.fromJson({'slug': 'category', 'kind': 'category', 'regions': {'body': {'id': 'b', 'type': 'region', 'children': []}}});
    expect(cat.body.children.single.slots['item']!.single.type, 'product.card');
    expect(ScreenDef.fromJson({'kind': 'home', 'regions': {'body': {'id': 'b', 'type': 'region', 'visible': {'var': 'time.now', 'op': 'lt', 'value': 'x'}}}}).usesTime, isTrue);
  });
}
