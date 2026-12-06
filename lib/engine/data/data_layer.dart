// Data layer (docs/ENGINE.md §8). Every data source requested while a screen builds is coalesced into ONE
// `POST /data/batch` (chunks of 25, wire keys q0..qN), cached in memory by sha1(kind+query+page+lang+currency) for
// `cacheSeconds` (default 60, min 30) and served stale-while-revalidate. Pagination loads the next page of one key only.
// `recent:true` / guest `wishlist:true` resolve locally into `ids`.
import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../../core/json.dart';
import '../../core/repositories.dart';
import '../expr/expr.dart';
import 'data_disk.dart';

const int kBatchLimit = 25;

/// In-memory data results kept app-wide (LRU).
const int kDataCacheMaxEntries = 300;

/// Substitutes `{{bindings}}` in every string of a JSON value (query values of data sources).
Object? resolveDeep(Object? v, Map<String, Object?> scope, [ExprOptions opts = const ExprOptions()]) {
  if (v is String) return resolveBinding(v, scope, opts);
  if (v is List) return [for (final e in v) resolveDeep(e, scope, opts)];
  if (v is Map) return {for (final e in v.entries) '${e.key}': resolveDeep(e.value, scope, opts)};
  return v;
}

String _canonical(Object? v) {
  if (v is Map) {
    final keys = v.keys.map((k) => '$k').toList()..sort();
    return '{${keys.map((k) => '${jsonEncode(k)}:${_canonical(v[k])}').join(',')}}';
  }
  if (v is List) return '[${v.map(_canonical).join(',')}]';
  return jsonEncode(v);
}

/// Page size a data block requests (shared by the blocks and the screen prefetch so both produce the same key).
int? perPageFor(String type, JsonMap props) {
  final source = asMap(props['source']);
  final limit = intOrNull(asMap(source['query'])['limit']);
  switch (type) {
    case 'product.list':
      final max = intOf(props['maxItems'], 6).clamp(1, 48);
      final loadMore = str(props['loadMore'], 'none');
      if (loadMore != 'none') return max;
      return limit != null && limit < max ? limit : max;
    case 'category.list':
      return limit ?? 12;
    case 'review.list':
      return intOf(props['maxItems'], 5).clamp(1, 30);
    case 'post.list':
      return limit ?? 4;
    case 'data.scope':
      return str(source['kind']) == 'single' ? null : 1;
    case 'category.groups':
    case 'category.panes':
      return limit ?? kCategoryLayoutPerPage;
    default:
      return limit;
  }
}

/// Blocks that ask a `terms` source for the children of every term (docs/CATEGORY_LAYOUTS.md §1-2): the request query gets
/// `withChildren: true` (+ `childLimit`), see [categoryLayoutSource].
const Set<String> kChildTermBlocks = {'category.groups', 'category.panes'};

/// Largest `childLimit` of a `terms` query (the server clamps to the same range).
const int kChildLimitMax = 40;

/// Page size of the two category layout blocks when their source has no `limit` (the server clamps to 60).
const int kCategoryLayoutPerPage = 20;

/// Source of a block without one: the top-level categories, empty ones hidden, in the store's order.
const Map<String, dynamic> kTopLevelCategoriesSource = {
  'kind': 'terms',
  'query': {'taxonomy': 'product_cat', 'parent': 0, 'hideEmpty': true},
};

/// A number-ish value as an int (`null` for anything else, NaN and infinity included).
int? _finiteInt(Object? v) {
  final d = v is num ? v.toDouble() : (v is String ? double.tryParse(v.trim()) : null);
  return d == null || !d.isFinite ? null : d.round();
}

/// The effective `terms` source of [type] (after expression substitution): for `category.groups` / `category.panes` the
/// query gets `withChildren: true` and `childLimit` (the block's `childLimit` prop when > 0, else the query's own value,
/// clamped to 0..[kChildLimitMax]; 0 = no key, the server returns all children); a missing source falls back to
/// [kTopLevelCategoriesSource]. Other types and non-`terms` sources come back unchanged. The blocks and the screen
/// prefetch both go through this, so they produce the same cache key.
Object? categoryLayoutSource(String type, JsonMap props, Object? source) {
  if (!kChildTermBlocks.contains(type)) return source;
  final src = source is Map && source.isNotEmpty ? asMap(source) : asMap(kTopLevelCategoriesSource);
  if (str(src['kind']) != 'terms') return source;
  final query = asMap(src['query']);
  var limit = type == 'category.groups' ? (_finiteInt(props['childLimit']) ?? 0) : 0;
  if (limit <= 0) limit = _finiteInt(query['childLimit']) ?? 0;
  limit = limit.clamp(0, kChildLimitMax);
  return {
    ...src,
    'query': {...query, 'withChildren': true, 'childLimit': limit > 0 ? limit : null}..removeWhere((_, v) => v == null),
  };
}

/// A resolved data request of one list/block.
class DataSpec {
  DataSpec({required this.kind, required JsonMap query, this.cacheSeconds, this.perPage, this.productId, this.productIds = const [], this.noCache = false, this.localIds})
      : query = Map.unmodifiable(query);

  final String kind;
  final JsonMap query;
  final int? cacheSeconds;
  final int? perPage;
  final int? productId;
  final List<int> productIds;
  /// never cached across screens (signed-in wishlist)
  final bool noCache;
  /// resolved locally (recent / guest wishlist): the order to keep; empty → no request at all
  final List<int>? localIds;

  int get ttlSeconds {
    if (noCache) return 0;
    final c = cacheSeconds ?? 60;
    return c < 30 ? 30 : c;
  }

  String get scopeKey => '${productId ?? ''}|${productIds.join(',')}';

  /// Stable identity without the page.
  String baseKey(String lang, String currency) =>
      sha1.convert(utf8.encode('$kind|${_canonical(query)}|$lang|$currency|${perPage ?? ''}|$scopeKey')).toString();

  String pageKey(String lang, String currency, int page) => sha1.convert(utf8.encode('${baseKey(lang, currency)}|$page')).toString();

  JsonMap get source => {'kind': kind, 'query': query, 'cacheSeconds': ?cacheSeconds};
}

/// Builds a [DataSpec] from a node's `source` prop (already expression-substituted).
DataSpec? specFromSource(
  Object? source, {
  int? perPage,
  int? productId,
  List<int> cartProductIds = const [],
  List<int> recentIds = const [],
  Set<int> wishlistIds = const {},
  bool loggedIn = false,
}) {
  if (source is! Map) return null;
  final kind = str(source['kind']);
  if (kind.isEmpty) return null;
  final q = asMap(source['query']);
  final query = <String, dynamic>{
    for (final e in q.entries)
      if (e.value != null && !(e.value is String && hasBinding(e.value))) e.key: e.value,
  };
  final cache = intOrNull(source['cacheSeconds']);
  List<int>? local;
  var noCache = false;
  if (kind == 'products') {
    if (boolOf(query.remove('recent'))) {
      local = recentIds.take(20).toList();
      query['ids'] = local;
    }
    if (boolOf(query['wishlist'])) {
      if (loggedIn) {
        noCache = true;
      } else {
        query.remove('wishlist');
        local = wishlistIds.toList();
        query['ids'] = local;
      }
    } else {
      query.remove('wishlist');
    }
  }
  final needsProduct = boolOf(query['related']) || boolOf(query['upsells']);
  final crossSells = boolOf(query['crossSells']);
  // Cross-sells are the cross-sells of the CART: the server answers from its own cart when a request carries no product ids, so a
  // request made before the app's cart has loaded (or for an empty cart) would cache the server cart's answer under the empty-scope key.
  // Callers pass the ids once the cart is loaded (an empty list = nothing loaded / nothing in the cart): no ids, no request.
  if (crossSells && cartProductIds.isEmpty) return null;
  return DataSpec(
    kind: kind,
    query: query,
    cacheSeconds: cache,
    perPage: perPage,
    productId: needsProduct || kind == 'reviews' ? productId : null,
    productIds: crossSells ? cartProductIds : const [],
    noCache: noCache,
    localIds: local,
  );
}

class CachedResult {
  CachedResult(this.result, this.at, {this.fromDisk = false});
  final DataResult result;
  final DateTime at;
  /// read back from the disk cache: always revalidated once in this app session
  final bool fromDisk;
}

/// App-wide result cache (survives screens; cleared on language/currency change by key design).
///
/// With a [DataDisk] the last good result of every public key is also kept on disk (LRU, [maxBytes] in total) so a
/// cold start without network renders the previous lists (stale, with an offline pill) instead of a retry row.
class DataCache {
  DataCache({DataDisk? disk, this.maxBytes = kDataDiskMaxBytes, this.maxEntries = kDataCacheMaxEntries}) : _disk = disk {
    ready = disk == null ? Future<void>.value() : _load();
  }

  final DataDisk? _disk;
  final int maxBytes;
  /// in-memory results kept (least recently used evicted first): every product page adds related/reviews keys
  final int maxEntries;
  /// in memory, least → most recently used
  final Map<String, CachedResult> _m = {};
  /// persisted entries, least → most recently used
  final Map<String, DiskEntry> _persisted = {};
  int _bytes = 0;
  bool _saveScheduled = false;
  bool _saving = false;
  bool _dirty = false;

  /// Completes once the disk entries are readable (immediately without a disk).
  late final Future<void> ready;

  Future<void> _load() async {
    try {
      final entries = await _disk!.read();
      for (final e in entries) {
        if (_m.containsKey(e.key)) continue; // a fresh network result arrived first
        _persisted[e.key] = e;
        _bytes += e.size;
      }
      _evict();
    } catch (_) {
      // empty offline cache
    }
  }

  CachedResult? operator [](String k) {
    final hit = _m.remove(k);
    if (hit != null) return _m[k] = hit; // most recently used
    final e = _persisted[k];
    if (e == null) return null;
    try {
      final r = CachedResult(decodeResult(jsonDecode(e.body)), e.at, fromDisk: true);
      _store(k, r);
      return r;
    } catch (_) {
      _remove(k);
      return null;
    }
  }

  void operator []=(String k, CachedResult v) => _store(k, v);

  void _store(String k, CachedResult v) {
    _m.remove(k);
    _m[k] = v;
    while (_m.length > maxEntries && _m.isNotEmpty) {
      _m.remove(_m.keys.first);
    }
  }

  /// Marks [keys] expired (kept visible, refetched on next read): pull-to-refresh of one screen.
  void expire(Iterable<String> keys) {
    for (final k in keys) {
      final c = _m[k] ?? this[k];
      if (c != null) _m[k] = CachedResult(c.result, DateTime.fromMillisecondsSinceEpoch(0), fromDisk: c.fromDisk);
    }
  }

  /// Keys in memory (diagnostics/tests).
  Iterable<String> get keys => _m.keys;

  /// Stores a fresh network result; [persist] also keeps it on disk (not for per-user data).
  void put(String k, CachedResult v, {bool persist = true}) {
    _store(k, v);
    if (_disk == null || !persist) return;
    final body = jsonEncode(encodeResult(v.result));
    _remove(k);
    final e = DiskEntry(k, v.at, body);
    if (e.size > maxBytes) return;
    _persisted[k] = e;
    _bytes += e.size;
    _evict();
    _scheduleSave();
  }

  void _remove(String k) {
    final old = _persisted.remove(k);
    if (old != null) _bytes -= old.size;
  }

  void _evict() {
    while (_bytes > maxBytes && _persisted.isNotEmpty) {
      _remove(_persisted.keys.first);
    }
  }

  /// Bytes currently persisted (diagnostics/tests).
  int get persistedBytes => _bytes;
  Iterable<String> get persistedKeys => _persisted.keys;

  void _scheduleSave() {
    _dirty = true;
    if (_saveScheduled || _saving) return;
    _saveScheduled = true;
    scheduleMicrotask(_save);
  }

  Future<void> _save() async {
    _saveScheduled = false;
    if (_saving || !_dirty) return;
    _saving = true;
    _dirty = false;
    try {
      await _disk!.write(_persisted.values.toList());
    } catch (_) {
      // best effort
    } finally {
      _saving = false;
    }
    if (_dirty) _scheduleSave();
  }

  /// Waits for pending disk writes (tests).
  Future<void> flushed() async {
    while (_saveScheduled || _saving) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  /// Forgets every result, in memory AND on disk (sign-out cleaner: results fetched with the user's bearer — wishlist,
  /// related-for-me, order-dependent lists — must not survive on a shared device).
  Future<void> clear() async {
    _m.clear();
    await ready; // a late disk load must not bring entries back
    _m.clear();
    _persisted.clear();
    _bytes = 0;
    if (_disk == null) return;
    _scheduleSave();
    await flushed();
  }

  int get length => _m.length;
}

class DataState {
  const DataState({this.items = const [], this.total = 0, this.loading = false, this.loadingMore = false, this.error, this.hasMore = false, this.stale = false, this.offline = false});
  final List<JsonMap> items;
  final int total;
  /// first page not available yet (show skeletons)
  final bool loading;
  final bool loadingMore;
  final Object? error;
  final bool hasMore;
  /// rendering an expired cache entry while revalidating
  final bool stale;
  /// the refresh failed: showing the last cached result
  final bool offline;
  static const empty = DataState();
}

class _Pending {
  _Pending(this.spec, this.page, this.key);
  final DataSpec spec;
  final int page;
  final String key;
}

/// Per-screen loader. Lists call [stateOf] while building; requests made in the same frame share one batch.
class DataController extends ChangeNotifier {
  DataController({required this.repository, required this.cache, required this.lang, required this.currency, DateTime Function()? clock}) : _clock = clock ?? DateTime.now {
    // persisted results become readable a moment after start: render them (stale) while the network answers
    cache.ready.then((_) {
      if (!_disposed) notifyListeners();
    });
  }

  final CatalogRepository Function() repository;
  final DataCache cache;
  final String lang;
  final String currency;
  final DateTime Function() _clock;

  final Map<String, int> _pagesWanted = {};
  final Set<String> _inflight = {};
  final Set<String> _fetchedHere = {};
  /// every cache key this screen has read or requested (pull-to-refresh expires only these)
  final Set<String> _usedKeys = {};
  final Map<String, Object> _errors = {};
  final List<_Pending> _queue = [];
  bool _scheduled = false;
  bool _disposed = false;

  /// number of POST /data/batch calls (diagnostics/tests)
  int batches = 0;

  bool _fresh(DataSpec spec, String key) {
    final c = cache[key];
    if (c == null || c.fromDisk) return false;
    if (spec.ttlSeconds == 0) return _fetchedHere.contains(key);
    return _clock().difference(c.at).inSeconds < spec.ttlSeconds;
  }

  void _ensure(DataSpec spec, int page) {
    if (spec.localIds != null && spec.localIds!.isEmpty) return;
    final key = spec.pageKey(lang, currency, page);
    _usedKeys.add(key);
    if (_inflight.contains(key) || _errors.containsKey(key) || _fresh(spec, key)) return;
    _inflight.add(key);
    _queue.add(_Pending(spec, page, key));
    if (!_scheduled) {
      _scheduled = true;
      scheduleMicrotask(_flush);
    }
  }

  /// Requests a source without reading it (screen prefetch: every top-level source in one batch).
  void prefetch(DataSpec spec) => _ensure(spec, 1);

  DataState stateOf(DataSpec spec) {
    if (spec.localIds != null && spec.localIds!.isEmpty) return DataState.empty;
    final base = spec.baseKey(lang, currency);
    final pages = _pagesWanted[base] ?? 1;
    final items = <JsonMap>[];
    var total = 0, totalPages = 1;
    var loading = false, loadingMore = false, stale = false, offline = false;
    Object? error;
    for (var p = 1; p <= pages; p++) {
      _ensure(spec, p);
      final key = spec.pageKey(lang, currency, p);
      final c = cache[key];
      if (c == null) {
        if (p == 1) {
          loading = _inflight.contains(key);
          error = _errors[key];
          if (!loading && error == null) loading = true;
        } else {
          loadingMore = _inflight.contains(key);
        }
        break;
      }
      if (_inflight.contains(key)) stale = true;
      if (_errors.containsKey(key)) offline = true;
      items.addAll(c.result.items);
      total = c.result.total;
      totalPages = c.result.totalPages;
    }
    final ordered = spec.localIds == null ? items : _ordered(items, spec.localIds!);
    return DataState(items: ordered, total: total, loading: loading, loadingMore: loadingMore, error: error, hasMore: pages < totalPages, stale: stale, offline: offline);
  }

  List<JsonMap> _ordered(List<JsonMap> items, List<int> ids) {
    final byId = {for (final i in items) intOf(i['id']): i};
    return [for (final id in ids) ?byId[id]];
  }

  /// Next page of one list.
  void loadMore(DataSpec spec) {
    final base = spec.baseKey(lang, currency);
    final st = stateOf(spec);
    if (st.loading || st.loadingMore || !st.hasMore) return;
    _pagesWanted[base] = (_pagesWanted[base] ?? 1) + 1;
    _ensure(spec, _pagesWanted[base]!);
    notifyListeners();
  }

  /// Retries failed requests.
  void retry() {
    _errors.clear();
    notifyListeners();
  }

  /// Pull-to-refresh: everything this screen shows is refetched (cache entries stay visible meanwhile).
  Future<void> refresh() async {
    _errors.clear();
    _fetchedHere.clear();
    // only this screen's keys: other screens' lists stay fresh
    cache.expire(_usedKeys);
    notifyListeners();
    await Future<void>.delayed(Duration.zero);
    while (_inflight.isNotEmpty && !_disposed) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  Future<void> _flush() async {
    _scheduled = false;
    final batch = List<_Pending>.of(_queue);
    _queue.clear();
    if (batch.isEmpty) return;
    final groups = <String, List<_Pending>>{};
    for (final p in batch) {
      (groups[p.spec.scopeKey] ??= []).add(p);
    }
    for (final group in groups.values) {
      for (var i = 0; i < group.length; i += kBatchLimit) {
        final chunk = group.sublist(i, i + kBatchLimit > group.length ? group.length : i + kBatchLimit);
        final first = chunk.first.spec;
        final scope = <String, dynamic>{
          'productId': ?first.productId,
          if (first.productIds.isNotEmpty) 'productIds': first.productIds,
        };
        batches++;
        try {
          final res = await repository().batch([
            for (final (n, p) in chunk.indexed) DataRequest(key: 'q$n', source: p.spec.source, page: p.page, perPage: p.spec.perPage),
          ], scope: scope);
          final now = _clock();
          for (final (n, p) in chunk.indexed) {
            cache.put(p.key, CachedResult(res['q$n'] ?? const DataResult(), now), persist: !p.spec.noCache);
            _fetchedHere.add(p.key);
            _errors.remove(p.key);
          }
        } catch (e) {
          if (kDebugMode) debugPrint('[appcanvas] data batch failed: $e');
          // the last good result from disk (if any) renders as offline instead of an error row
          await cache.ready;
          // remembered until retry()/refresh(): a failing source is not refetched on every rebuild; a stale cache
          // entry keeps rendering (offline)
          for (final p in chunk) {
            _errors[p.key] = e;
          }
        } finally {
          for (final p in chunk) {
            _inflight.remove(p.key);
          }
        }
      }
    }
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
