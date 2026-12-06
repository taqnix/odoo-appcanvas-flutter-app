// `GET /me/summary` state for the account page blocks (docs/ACCOUNT_LAYOUTS.md §5, docs/ENGINE.md "Account layout blocks").
//
// * Guests never cause a request. A signed-in user gets one when the first block that needs it appears; the answer is kept in memory for
//   [AccountSummaryController.ttl] (15 s) and shared by every block, so a screen with a header, stats and a tracker asks once.
// * It reloads when the user signs in or out (a different user also drops the old numbers at once), when the cart is emptied or an order
//   was placed, when the wishlist no longer matches the count, when the app comes back to the foreground and on pull-to-refresh of the
//   screen (blocks register with the screen runtime). Events only mark the data dirty while nobody watches it; the next listener reloads.
// * A failure never shows an error: the numbers stay as they were (last good data of the same user) or are unknown, and the blocks print
//   "–". A 404 / 405 (a server without the endpoint) is remembered until the user changes or the user pulls to refresh.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/json.dart';
import '../../core/models/common.dart';
import '../../core/models/summary.dart';
import '../../core/providers.dart';
import '../../engine/render/engine_scope.dart' show EngineScope, ScreenRuntime;
import '../commerce/commerce_providers.dart' show lastPlacedOrderProvider;

class SummaryState {
  const SummaryState({this.data, this.loading = false, this.failed = false});

  /// last good answer for the current user (null = unknown)
  final AccountSummary? data;
  final bool loading;
  /// the last request failed (or the server does not have the endpoint); [data] may still hold older numbers
  final bool failed;

  @override
  bool operator ==(Object other) => other is SummaryState && identical(other.data, data) && other.loading == loading && other.failed == failed;
  @override
  int get hashCode => Object.hash(data, loading, failed);
}

/// Clock of the 15 s cache (tests replace it).
final summaryClockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

class AccountSummaryController extends Notifier<SummaryState> {
  static const Duration ttl = Duration(seconds: 15);
  static const Duration _debounce = Duration(milliseconds: 600);

  DateTime? _settledAt;
  bool _dirty = false;
  bool _active = true;
  bool _unsupported = false;
  bool _disposed = false;
  int _generation = 0;
  Future<void>? _inflight;
  Timer? _timer;

  bool get _signedIn => ref.read(authProvider).isLoggedIn;
  DateTime get _now => ref.read(summaryClockProvider)();

  @override
  SummaryState build() {
    _disposed = false;
    final uid = ref.watch(authProvider.select((a) => a.isLoggedIn ? a.user?.id : null));
    _generation++;
    _inflight = null;
    _settledAt = null;
    _dirty = false;
    _unsupported = false;
    _timer?.cancel();
    ref.onDispose(() {
      _disposed = true;
      _timer?.cancel();
    });
    ref.onCancel(() => _active = false);
    ref.onResume(() {
      _active = true;
      if (_dirty || _expired) unawaited(load());
    });

    ref.listen<Set<int>>(wishlistProvider.select((w) => w.ids), (prev, next) {
      final known = state.data;
      // only a difference with the numbers we show is news (the first sync after sign-in is already part of the answer)
      if (uid != null && known != null && known.wishlist != next.length) _invalidate();
    });
    ref.listen<int>(cartCountProvider, (prev, next) {
      // the cart is emptied by an order (and by "clear cart"): the order count changed
      if (uid != null && (prev ?? 0) > 0 && next == 0) _invalidate();
    });
    ref.listen(lastPlacedOrderProvider, (prev, next) {
      if (uid != null && next != null) _invalidate();
    });
    try {
      final lifecycle = AppLifecycleListener(onResume: () {
        if (uid != null) unawaited(load());
      });
      ref.onDispose(lifecycle.dispose);
    } catch (_) {
      // no widgets binding (pure unit tests)
    }

    if (uid != null) scheduleMicrotask(() => unawaited(load()));
    return const SummaryState();
  }

  bool get _expired => _settledAt == null || _now.difference(_settledAt!) >= ttl;

  void _invalidate() {
    _dirty = true;
    _timer?.cancel();
    if (!_active) return;
    _timer = Timer(_debounce, () {
      if (!_disposed) unawaited(load(force: true));
    });
  }

  /// Loads unless the cached answer is younger than 15 s ([force] ignores the cache and an old server's 404). Never throws.
  Future<void> load({bool force = false}) {
    if (_disposed || !_signedIn) return Future<void>.value();
    final running = _inflight;
    if (running != null) return running;
    if (!force && !_dirty) {
      if (_unsupported || !_expired) return Future<void>.value();
    }
    final f = _fetch();
    _inflight = f;
    unawaited(f.whenComplete(() {
      if (identical(_inflight, f)) _inflight = null;
    }));
    return f;
  }

  /// Pull-to-refresh of the screen.
  Future<void> refresh() => load(force: true);

  Future<void> _fetch() async {
    final gen = _generation;
    _dirty = false;
    _set(SummaryState(data: state.data, loading: true, failed: state.failed));
    try {
      final s = await ref.read(accountRepositoryProvider).summary();
      if (_disposed || gen != _generation) return;
      _unsupported = false;
      _settledAt = _now;
      _set(SummaryState(data: s));
    } catch (e) {
      if (_disposed || gen != _generation) return;
      _unsupported = e is ApiException && (e.status == 404 || e.status == 405 || e.status == 501);
      _settledAt = _now;
      _set(SummaryState(data: _unsupported ? null : state.data, failed: true));
    }
    // something changed while the request was in the air: ask again once
    if (_dirty && !_disposed && gen == _generation) _invalidate();
  }

  void _set(SummaryState next) {
    if (_disposed) return;
    try {
      state = next;
    } catch (_) {
      // the provider was disposed between the check and the write
    }
  }
}

final accountSummaryProvider = NotifierProvider<AccountSummaryController, SummaryState>(AccountSummaryController.new);

/// Slug of the screen of [kind] in the live release (`orders`, `wishlist`, `profile` …): the system slug when the release has it,
/// else the first screen of that kind, else [kind] itself.
String systemScreenSlug(WidgetRef ref, String kind) {
  try {
    final screens = asMap(ref.read(releaseConfigProvider)['screens']);
    if (asMap(screens[kind])['kind'] == kind) return kind;
    for (final e in screens.entries) {
      if (asMap(e.value)['kind'] == kind) return e.key;
    }
  } catch (_) {
    // no release: the default slug
  }
  return kind;
}

/// Registers the summary refresh with the screen's pull-to-refresh while it lives (docs/ENGINE.md: the account screen's pull-to-refresh
/// also reloads the counts). Wrap the block's content in it; without a screen runtime (tests, previews) it does nothing.
class SummaryRefresh extends ConsumerStatefulWidget {
  const SummaryRefresh({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<SummaryRefresh> createState() => _SummaryRefreshState();
}

class _SummaryRefreshState extends ConsumerState<SummaryRefresh> {
  ScreenRuntime? _runtime;
  Future<void> _hook() => ref.read(accountSummaryProvider.notifier).refresh();

  @override
  void initState() {
    super.initState();
    _runtime = EngineScope.peek(context)?.runtime;
    _runtime?.refreshHooks.add(_hook);
  }

  @override
  void dispose() {
    _runtime?.refreshHooks.remove(_hook);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
