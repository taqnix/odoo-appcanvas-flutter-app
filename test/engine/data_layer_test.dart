import 'package:appcanvas_app/engine/data/data_disk.dart';
import 'package:appcanvas_app/engine/data/data_layer.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';

DataController ctrl(FakeCatalog cat, {DataCache? cache, DateTime Function()? clock, String lang = 'en'}) =>
    DataController(repository: () => cat, cache: cache ?? DataCache(), lang: lang, currency: 'USD', clock: clock);

DataSpec spec(Map<String, dynamic> query, {String kind = 'products', int? perPage = 6, int? cacheSeconds}) =>
    specFromSource({'kind': kind, 'query': query, 'cacheSeconds': ?cacheSeconds}, perPage: perPage)!;

Future<void> settle() => Future<void>.delayed(Duration.zero);

void main() {
  final items = {
    'products': [
      {'id': 1, 'name': 'A'},
      {'id': 2, 'name': 'B'},
      {'id': 3, 'name': 'C'},
    ],
  };

  test('requests made in the same frame share ONE batch with q0..qN keys', () async {
    final cat = FakeCatalog(items: items);
    final c = ctrl(cat);
    c.stateOf(spec({'orderby': 'date'}));
    c.stateOf(spec({'orderby': 'popularity'}));
    c.prefetch(spec({'onSale': true}));
    expect(c.stateOf(spec({'orderby': 'date'})).loading, isTrue);
    await settle();
    expect(cat.batches.length, 1);
    expect(cat.batches.first.map((r) => r.key), ['q0', 'q1', 'q2']);
    expect(cat.batches.first.every((r) => RegExp(r'^[A-Za-z0-9_.:~-]+$').hasMatch(r.key)), isTrue);
    expect(c.stateOf(spec({'orderby': 'date'})).items.length, 3);
  });

  test('more than 25 sources are chunked', () async {
    final cat = FakeCatalog(items: items);
    final c = ctrl(cat);
    for (var i = 0; i < 30; i++) {
      c.prefetch(spec({'search': 'q$i'}));
    }
    await settle();
    await settle();
    expect(cat.batches.map((b) => b.length), [25, 5]);
  });

  test('cache key covers kind, query, page, language and currency; TTL min 30 s', () async {
    final cat = FakeCatalog(items: items);
    final cache = DataCache();
    var now = DateTime(2026, 1, 1, 12);
    final a = ctrl(cat, cache: cache, clock: () => now);
    a.stateOf(spec({'orderby': 'date'}, cacheSeconds: 5));
    await settle();
    expect(cat.batches.length, 1);
    // another screen within the TTL: served from cache, no request
    final b = ctrl(cat, cache: cache, clock: () => now);
    expect(b.stateOf(spec({'orderby': 'date'}, cacheSeconds: 5)).items.length, 3);
    await settle();
    expect(cat.batches.length, 1);
    // other language → other key
    ctrl(cat, cache: cache, lang: 'ar', clock: () => now).stateOf(spec({'orderby': 'date'}));
    await settle();
    expect(cat.batches.length, 2);
    // after 31 s (TTL clamped to 30) the stale entry still renders while revalidating
    now = now.add(const Duration(seconds: 31));
    final c = ctrl(cat, cache: cache, clock: () => now);
    final st = c.stateOf(spec({'orderby': 'date'}, cacheSeconds: 5));
    expect(st.items.length, 3);
    expect(st.stale, isTrue);
    await settle();
    expect(cat.batches.length, 3);
  });

  test('pagination requests the next page of one key only', () async {
    final cat = FakeCatalog(items: items);
    final c = ctrl(cat);
    final s = spec({'orderby': 'date'});
    c.stateOf(s);
    c.stateOf(spec({'featured': true}));
    await settle();
    expect(c.stateOf(s).hasMore, isTrue);
    c.loadMore(s);
    await settle();
    expect(cat.batches.length, 2);
    expect(cat.batches.last.single.page, 2);
    expect(c.stateOf(s).items.length, 6);
  });

  test('recent resolves locally into ordered ids; empty → no request', () async {
    final cat = FakeCatalog(items: items);
    final c = ctrl(cat);
    final empty = specFromSource({'kind': 'products', 'query': {'recent': true}}, recentIds: const [])!;
    expect(c.stateOf(empty).items, isEmpty);
    await settle();
    expect(cat.batches, isEmpty);
    final recent = specFromSource({'kind': 'products', 'query': {'recent': true}}, recentIds: const [3, 1])!;
    expect(recent.query['ids'], [3, 1]);
    expect(recent.query.containsKey('recent'), isFalse);
    c.stateOf(recent);
    await settle();
    expect(c.stateOf(recent).items.map((i) => i['id']), [3, 1]);
  });

  test('guest wishlist resolves locally; signed-in wishlist is never cached', () {
    final guest = specFromSource({'kind': 'products', 'query': {'wishlist': true}}, wishlistIds: const {7, 9})!;
    expect(guest.query['ids'], [7, 9]);
    expect(guest.query.containsKey('wishlist'), isFalse);
    final user = specFromSource({'kind': 'products', 'query': {'wishlist': true}}, loggedIn: true)!;
    expect(user.query['wishlist'], true);
    expect(user.ttlSeconds, 0);
  });

  test('related/upsells carry the product scope; crossSells the cart ids', () async {
    final cat = FakeCatalog(items: items);
    final c = ctrl(cat);
    c.stateOf(specFromSource({'kind': 'products', 'query': {'related': true}}, productId: 42)!);
    c.stateOf(specFromSource({'kind': 'products', 'query': {'crossSells': true}}, cartProductIds: const [5, 6])!);
    await settle();
    expect(cat.scopes, containsAll([
      {'productId': 42},
      {'productIds': [5, 6]},
    ]));
  });

  test('unresolved bindings are dropped; bindings resolve against the scope', () {
    final q = resolveDeep({'kind': 'products', 'query': {'category': '{{params.id}}', 'search': '{{nothing}}'}}, {'params': {'id': 12}});
    final s = specFromSource(q)!;
    expect(s.query['category'], 12);
    expect(s.query['search'], isNull);
    expect(specFromSource({'kind': 'products', 'query': {'search': '{{x}}'}})!.query.containsKey('search'), isFalse);
  });

  test('failures surface as an error once (no retry loop) and retry() refetches', () async {
    final cat = FakeCatalog(items: items, fail: true);
    final c = ctrl(cat);
    final s = spec({'orderby': 'date'});
    c.stateOf(s);
    await settle();
    expect(c.stateOf(s).error, isNotNull);
    await settle();
    expect(cat.batches.length, 1);
    cat.fail = false;
    c.retry();
    c.stateOf(s);
    await settle();
    expect(c.stateOf(s).items.length, 3);
  });

  test('perPage rules match the blocks', () {
    expect(perPageFor('product.list', {'maxItems': 10, 'source': {'query': {'limit': 4}}}), 4);
    expect(perPageFor('product.list', {'maxItems': 10, 'loadMore': 'button'}), 10);
    expect(perPageFor('product.list', const {}), 6);
    expect(perPageFor('category.list', const {}), 12);
    expect(perPageFor('data.scope', {'source': {'kind': 'single'}}), isNull);
  });

  test('last good results persist on disk: a cold start without network renders them as offline', () async {
    final disk = MemoryDataDisk();
    final online = FakeCatalog(items: items);
    final c1 = ctrl(online, cache: DataCache(disk: disk));
    c1.stateOf(spec({'orderby': 'date'}));
    await settle();
    await settle();
    expect(disk.entries, hasLength(1));

    // "relaunch": new cache from the same disk, the network fails
    final offline = FakeCatalog(items: items, fail: true);
    final cache2 = DataCache(disk: disk);
    final c2 = ctrl(offline, cache: cache2);
    await cache2.ready;
    final first = c2.stateOf(spec({'orderby': 'date'}));
    expect(first.items.length, 3, reason: 'the persisted result renders immediately');
    expect(first.stale, isTrue, reason: 'and revalidates');
    for (var i = 0; i < 5; i++) {
      await settle();
    }
    final st = c2.stateOf(spec({'orderby': 'date'}));
    expect(st.items.length, 3);
    expect(st.offline, isTrue);
    expect(st.error, isNull);
    // an unknown key with no disk entry still shows the error state
    c2.stateOf(spec({'orderby': 'price'}));
    for (var i = 0; i < 5; i++) {
      await settle();
    }
    expect(c2.stateOf(spec({'orderby': 'price'})).error, isNotNull);
  });

  test('disk cache is LRU-capped and never stores per-user (noCache) results', () async {
    final disk = MemoryDataDisk();
    final big = {'products': [for (var i = 0; i < 40; i++) {'id': i, 'name': 'x' * 200}]};
    final cache = DataCache(disk: disk, maxBytes: 20000);
    final c = ctrl(FakeCatalog(items: big), cache: cache);
    for (var i = 0; i < 5; i++) {
      c.stateOf(spec({'search': 'q$i'}));
      await settle();
      await settle();
    }
    await cache.flushed();
    expect(cache.persistedBytes, lessThanOrEqualTo(20000));
    expect(disk.entries.length, lessThan(5));
    // the most recent key survives
    expect(cache.persistedKeys.last, spec({'search': 'q4'}).pageKey('en', 'USD', 1));
    final wish = specFromSource({'kind': 'products', 'query': {'wishlist': true}}, perPage: 6, loggedIn: true)!;
    final before = cache.persistedKeys.length;
    c.stateOf(wish);
    await settle();
    await settle();
    expect(cache.persistedKeys.length, before);
  });

  test('clear() forgets memory AND disk entries (sign-out)', () async {
    final disk = MemoryDataDisk();
    final cache = DataCache(disk: disk);
    final c = ctrl(FakeCatalog(items: items), cache: cache);
    c.stateOf(spec({'orderby': 'date'}));
    await settle();
    await settle();
    await cache.flushed();
    expect(disk.entries, isNotEmpty);
    await cache.clear();
    expect(cache.length, 0);
    expect(cache.persistedBytes, 0);
    expect(disk.entries, isEmpty);
    // a later cold start finds nothing
    final again = DataCache(disk: disk);
    await again.ready;
    expect(again.persistedKeys, isEmpty);
  });
}
