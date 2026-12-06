// Release pipeline (docs/ENGINE.md §1): stale-while-revalidate boot from the disk cache, conditional /bootstrap fetch,
// hot-swap on the next navigation, X-AC-Release driven refetch, lazy per-screen fetch with ETags, preview sessions with
// 2 s polling and live reload.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/config.dart';
import '../../core/json.dart';
import '../../core/models/common.dart';
import '../../core/preview_policy.dart';
import '../../core/providers.dart';
import '../../core/repositories.dart';
import 'release.dart';
import 'release_disk.dart';

const int _isolateThreshold = 100 * 1024;

JsonMap _decodeMap(String s) => asMap(jsonDecode(s));
String _encode(Object? v) => jsonEncode(v);

/// Parses JSON off the UI thread when it is big (docs: never block the UI with big JSON).
Future<JsonMap> decodeJsonMap(String s) => s.length > _isolateThreshold ? compute(_decodeMap, s) : Future.value(_decodeMap(s));

Future<String> _encodeJson(JsonMap m, {bool big = false}) => big ? compute(_encode, m) : Future.value(_encode(m));

/// Only the LIVE design of THIS store may enter the disk cache: never a response fetched under a preview session (draft
/// content), nor one answered by another origin.
bool releaseResponseCacheable(ApiResponse res, {required bool previewActive, String ownSite = AppConfig.siteUrl}) =>
    !previewActive && !res.previewed && (res.origin == null || res.origin == httpOriginOf(ownSite));

final releaseDiskProvider = Provider<ReleaseDisk>((ref) => FileReleaseDisk());

/// Installed app version (`1.2.3`), overridden in main() from package_info.
final appVersionProvider = Provider<String>((ref) => '1.0.0');

/// Bootstrap fetch timeout before showing the retry screen (first launch only).
final bootstrapTimeoutProvider = Provider<Duration>((ref) => const Duration(seconds: 8));

/// Preview polling period.
final previewPollIntervalProvider = Provider<Duration>((ref) => const Duration(seconds: 2));

class ReleaseState {
  const ReleaseState({this.release, this.pending, this.booting = true, this.error, this.revision = 0, this.fromCache = false, this.reloadRevision = 0});
  /// release the UI renders
  final Release? release;
  /// newer release downloaded in the background, applied on the next navigation
  final Release? pending;
  /// true until the first release (cache or network) is available
  final bool booting;
  /// first-launch failure (no cache)
  final Object? error;
  /// bumped whenever the rendered release changes (swaps, preview reloads)
  final int revision;
  /// bumped only when the MOUNTED screens must reload their definitions (preview live reload / leaving a preview); a
  /// normal swap applies to newly opened screens only (docs/ENGINE.md §1.2: never rebuild a screen the user is using)
  final int reloadRevision;
  final bool fromCache;

  ReleaseState copyWith({Release? release, Release? pending, bool clearPending = false, bool? booting, Object? error, bool clearError = false, int? revision, bool? fromCache, int? reloadRevision}) => ReleaseState(
        release: release ?? this.release,
        pending: clearPending ? null : (pending ?? this.pending),
        booting: booting ?? this.booting,
        error: clearError ? null : (error ?? this.error),
        revision: revision ?? this.revision,
        fromCache: fromCache ?? this.fromCache,
        reloadRevision: reloadRevision ?? this.reloadRevision,
      );
}

class ReleaseController extends Notifier<ReleaseState> {
  final Map<String, ScreenDef> _screens = {};
  final Map<String, Future<ScreenDef>> _inflight = {};
  StreamSubscription<int>? _releaseSub;
  Timer? _pollTimer;
  bool _started = false;
  bool _revalidating = false;
  String _etag = '';
  int _previewRev = 0;

  ReleaseDisk get _disk => ref.read(releaseDiskProvider);
  ApiClient get _api => ref.read(apiClientProvider);
  bool get _preview => ref.read(previewSessionProvider) != null;

  @override
  ReleaseState build() {
    ref.onDispose(() {
      _releaseSub?.cancel();
      _pollTimer?.cancel();
    });
    ref.listen<PreviewSession?>(previewSessionProvider, (prev, next) => _onPreviewChanged(prev, next));
    try {
      // back from the background: a release downloaded meanwhile is applied (to screens opened from now on — mounted
      // screens keep their definitions until pull-to-refresh)
      final listener = AppLifecycleListener(onResume: () {
        if (_started) unawaited(revalidate().then((_) => applyPending()));
      });
      ref.onDispose(listener.dispose);
    } catch (_) {
      // no widgets binding (pure unit tests)
    }
    return const ReleaseState();
  }

  /// Boots once: renders the disk cache immediately (if any) and revalidates in the background.
  Future<void> start() async {
    if (_started) return;
    _started = true;
    try {
      _releaseSub = _api.releaseNumbers.listen(_onReleaseHeader);
    } catch (e) {
      _log('release header stream unavailable: $e');
    }
    final cached = await _disk.readRelease();
    if (cached != null) {
      try {
        final rel = Release.fromJson(await decodeJsonMap(cached.body));
        _etag = cached.etag;
        state = state.copyWith(release: rel, booting: false, fromCache: true, clearError: true);
        unawaited(revalidate());
        return;
      } catch (e) {
        _log('cached release unreadable: $e');
      }
    }
    await _firstFetch();
  }

  /// First launch / retry screen.
  Future<void> retry() async {
    state = state.copyWith(booting: true, clearError: true);
    await _firstFetch();
  }

  Future<void> _firstFetch() async {
    try {
      final rel = await _fetchBootstrap(conditional: false).timeout(ref.read(bootstrapTimeoutProvider));
      if (rel != null) state = state.copyWith(release: rel, booting: false, fromCache: false, clearError: true);
    } catch (e) {
      _log('bootstrap failed: $e');
      state = state.copyWith(booting: false, error: e);
    }
  }

  /// Conditional GET /bootstrap. A newer release becomes [ReleaseState.pending] (or is applied at once in preview /
  /// when nothing renders yet).
  Future<void> revalidate() async {
    if (_revalidating) return;
    _revalidating = true;
    try {
      final rel = await _fetchBootstrap(conditional: true);
      if (rel == null) return;
      if (state.release == null || _preview) {
        _applyNow(rel, reloadMounted: _preview);
      } else if (_gated(state.release!)) {
        // the maintenance screen is all the user sees: apply at once (no manual retry needed)
        _applyNow(rel);
      } else if (rel.etag != state.release!.etag || rel.number != state.release!.number) {
        state = state.copyWith(pending: rel);
      }
    } catch (e) {
      _log('revalidate failed: $e');
    } finally {
      _revalidating = false;
    }
  }

  Future<Release?> _fetchBootstrap({required bool conditional}) async {
    final preview = ref.read(previewSessionProvider);
    final res = await _get('/bootstrap', headers: {
      if (conditional && _etag.isNotEmpty && preview == null) 'If-None-Match': _etag,
      'X-AC-Preview': ?preview?.token,
    });
    if (res.notModified) return null;
    final map = res.map;
    if (map.isEmpty) throw StateError('empty bootstrap');
    final rel = Release.fromJson(map);
    // re-checked AFTER the await: a preview may have started while this request was in flight
    if (preview == null && releaseResponseCacheable(res, previewActive: ref.read(previewSessionProvider) != null)) {
      _etag = res.etag ?? '';
      final body = await _encodeJson(map, big: map.length > 64);
      await _disk.writeRelease(CachedDoc(body, _etag));
    }
    return rel;
  }

  /// Public GET; a stale bearer (401, e.g. device mismatch after a reinstall) is dropped by the client, so one retry
  /// succeeds as a guest.
  Future<ApiResponse> _get(String path, {Map<String, String>? headers}) async {
    try {
      return await _api.get(path, headers: headers);
    } on ApiException catch (e) {
      if (e.status != 401 || ref.read(previewSessionProvider) != null) rethrow;
      return _api.get(path, headers: headers);
    }
  }

  void _applyNow(Release rel, {bool reloadMounted = false}) {
    final old = state.release;
    if (old != null) _dropChangedScreens(old, rel);
    state = state.copyWith(
      release: rel,
      clearPending: true,
      booting: false,
      revision: state.revision + 1,
      reloadRevision: reloadMounted ? state.reloadRevision + 1 : null,
      clearError: true,
      fromCache: false,
    );
  }

  bool _gated(Release rel) => !rel.isPreview && boolOf(rel.maintenance['enabled']);

  void _dropChangedScreens(Release old, Release next) {
    _screens.removeWhere((slug, def) => next.screens[slug]?.etag != def.etag || next.isPreview);
  }

  /// Applies a downloaded release; the router calls this on every navigation so a screen the user is interacting with
  /// is never rebuilt under them. Returns true when the release changed.
  bool applyPending() {
    final p = state.pending;
    if (p == null) return false;
    _applyNow(p);
    return true;
  }

  void _onReleaseHeader(int number) {
    final cur = state.release;
    if (_preview || cur == null) return;
    final known = state.pending?.number ?? cur.number;
    if (number > known) unawaited(revalidate());
  }

  /// Screen definition: inline → memory → disk (same ETag) → GET /screens/{slug} (If-None-Match) → disk fallback offline.
  Future<ScreenDef> screen(String slug) {
    final rel = state.release;
    if (rel == null) return Future.error(StateError('no release'));
    final mem = _screens[slug];
    final ref0 = rel.screens[slug];
    if (mem != null && (ref0 == null || ref0.etag == mem.etag)) return Future.value(mem);
    // (block body: returning the removed future from whenComplete would make it wait on itself)
    return _inflight[slug] ??= _loadScreen(rel, slug).whenComplete(() {
      _inflight.remove(slug);
    });
  }

  /// Synchronously available definition (inline or already loaded), else null.
  ScreenDef? screenNow(String slug) {
    final rel = state.release;
    if (rel == null) return null;
    final mem = _screens[slug];
    final idx = rel.screens[slug];
    if (mem != null && (idx == null || idx.etag == mem.etag)) return mem;
    final inline = rel.inlineScreen(slug);
    if (inline != null) return _screens[slug] = ScreenDef.fromJson(inline, slug: slug, etag: idx?.etag ?? '');
    return null;
  }

  Future<ScreenDef> _loadScreen(Release rel, String slug) async {
    final now = screenNow(slug);
    if (now != null) return now;
    final idx = rel.screens[slug];
    final preview = ref.read(previewSessionProvider);
    final disk = preview == null ? await _disk.readScreen(slug) : null;
    if (disk != null && idx != null && disk.etag.isNotEmpty && disk.etag.replaceAll('"', '') == idx.etag.replaceAll('"', '')) {
      final def = ScreenDef.fromJson(await decodeJsonMap(disk.body), slug: slug, etag: idx.etag);
      return _screens[slug] = def;
    }
    try {
      final res = await _get('/screens/${Uri.encodeComponent(slug)}', headers: {
        if (disk != null && disk.etag.isNotEmpty) 'If-None-Match': disk.etag,
        'X-AC-Preview': ?preview?.token,
      });
      if (res.notModified && disk != null) {
        return _screens[slug] = ScreenDef.fromJson(await decodeJsonMap(disk.body), slug: slug, etag: idx?.etag ?? disk.etag);
      }
      final map = res.map;
      final def = ScreenDef.fromJson(map, slug: slug, etag: idx?.etag ?? res.etag ?? '');
      if (preview == null && releaseResponseCacheable(res, previewActive: ref.read(previewSessionProvider) != null)) {
        await _disk.writeScreen(slug, CachedDoc(await _encodeJson(map), res.etag ?? str(map['etag'])));
      }
      return _screens[slug] = def;
    } catch (e) {
      // offline: an older copy is better than nothing
      if (disk != null) return _screens[slug] = ScreenDef.fromJson(await decodeJsonMap(disk.body), slug: slug, etag: disk.etag);
      rethrow;
    }
  }

  /// Pull-to-refresh: revalidate and apply right away (the user asked for fresh content).
  Future<void> refreshNow() async {
    await revalidate();
    applyPending();
  }

  // ------------------------------------------------------------------------------------------------ preview
  void _onPreviewChanged(PreviewSession? prev, PreviewSession? next) {
    _pollTimer?.cancel();
    _screens.clear();
    _previewRev = 0;
    if (next != null) {
      _pollTimer = Timer.periodic(ref.read(previewPollIntervalProvider), (_) => unawaited(_poll()));
      unawaited(_reloadPreview());
    } else if (prev != null) {
      // leaving the preview: forget the draft, go back to the live release
      unawaited(_reloadLive());
    }
  }

  Future<void> _reloadPreview() async {
    try {
      final rel = await _fetchBootstrap(conditional: false);
      if (rel != null) {
        _previewRev = rel.draftRev;
        _screens.clear();
        _applyNow(rel, reloadMounted: true);
      }
    } catch (e) {
      _log('preview bootstrap failed: $e');
    }
  }

  Future<void> _reloadLive() async {
    _etag = '';
    try {
      final rel = await _fetchBootstrap(conditional: false);
      if (rel != null) _applyNow(rel, reloadMounted: true);
    } catch (e) {
      _log('live bootstrap failed: $e');
      final cached = await _disk.readRelease();
      if (cached != null) _applyNow(Release.fromJson(await decodeJsonMap(cached.body)), reloadMounted: true);
    }
  }

  Future<void> _poll() async {
    final preview = ref.read(previewSessionProvider);
    if (preview == null) return;
    try {
      final res = await _api.get('/preview/poll', query: {'since': _previewRev}, headers: {'X-AC-Preview': preview.token});
      final rev = intOf(res.map['rev'], _previewRev);
      if (boolOf(res.map['changed']) || rev != _previewRev) {
        _previewRev = rev;
        await _reloadPreview();
      }
    } catch (e) {
      _log('preview poll failed: $e');
    }
  }

  void _log(String m) {
    if (kDebugMode) debugPrint('[appcanvas] release: $m');
  }
}

final releaseProvider = NotifierProvider<ReleaseController, ReleaseState>(ReleaseController.new);

/// Current release (null while booting).
final currentReleaseProvider = Provider<Release?>((ref) => ref.watch(releaseProvider.select((s) => s.release)));

int _cmpSemver(String a, String b) {
  List<int> parts(String s) => s.split('+').first.split('.').map((p) => int.tryParse(p.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0).toList();
  final pa = parts(a), pb = parts(b);
  for (var i = 0; i < 3; i++) {
    final d = (i < pa.length ? pa[i] : 0) - (i < pb.length ? pb[i] : 0);
    if (d != 0) return d.sign;
  }
  return 0;
}

enum GateKind { none, maintenance, forcedUpdate }

class ReleaseGate {
  const ReleaseGate(this.kind, {this.message = '', this.storeUrl = '', this.engineOutdated = false, this.latestVersion = ''});
  final GateKind kind;
  final String message;
  final String storeUrl;
  /// release.minEngine > this build's engine: keep rendering, show a non-blocking "Update the app" banner
  final bool engineOutdated;
  /// Settings > App versions > Latest version of this platform, only when the installed app is older than it (and not below the
  /// minimum, which is the blocking screen): a dismissible "new version" bar. Empty = no newer version to offer.
  final String latestVersion;
  bool get updateAvailable => latestVersion.isNotEmpty;
}

/// docs/ENGINE.md §1.3 gates.
final releaseGateProvider = Provider<ReleaseGate>((ref) {
  final rel = ref.watch(currentReleaseProvider);
  if (rel == null) return const ReleaseGate(GateKind.none);
  final platform = defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android';
  final update = rel.update;
  final storeUrl = str(asMap(update['storeUrls'])[platform]);
  final engineOutdated = rel.minEngine > AppConfig.engineVersion;
  if (!rel.isPreview && boolOf(rel.maintenance['enabled'])) {
    return ReleaseGate(GateKind.maintenance, message: str(rel.maintenance['message']), engineOutdated: engineOutdated);
  }
  final min = str(asMap(update['min'])[platform]);
  final version = ref.watch(appVersionProvider);
  final forced = (boolOf(update['required']) && str(update['reason']) == 'minVersion') || (min.isNotEmpty && _cmpSemver(min, version) > 0);
  if (forced) return ReleaseGate(GateKind.forcedUpdate, storeUrl: storeUrl, engineOutdated: engineOutdated);
  final latest = str(asMap(update['latest'])[platform]);
  return ReleaseGate(
    GateKind.none,
    storeUrl: storeUrl,
    engineOutdated: engineOutdated || (boolOf(update['required']) && str(update['reason']) == 'engine'),
    latestVersion: latest.isNotEmpty && _cmpSemver(latest, version) > 0 ? latest : '',
  );
});
