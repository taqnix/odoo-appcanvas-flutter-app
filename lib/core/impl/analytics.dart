// Batched anonymous analytics (docs/ENGINE.md §11, SPEC §6.1 Events). `track` only enqueues: the queue is flushed every
// 20 s, when 20 events are waiting and when the app goes to the background, in POST /events batches of ≤ 50.
// A batch that fails 3 times is dropped. Nothing here ever throws or blocks the UI.
import 'dart:async';

import 'package:flutter/widgets.dart';

import '../json.dart';
import '../repositories.dart';

typedef EventSender = Future<void> Function(List<JsonMap> events);

class QueuedAnalytics with WidgetsBindingObserver implements Analytics {
  QueuedAnalytics({
    required this.send,
    this.interval = const Duration(seconds: 20),
    this.flushAt = 20,
    this.batchSize = 50,
    this.maxTries = 3,
    this.maxQueue = 500,
    DateTime Function()? clock,
    bool observeLifecycle = true,
  }) : _clock = clock ?? DateTime.now {
    _timer = Timer.periodic(interval, (_) => flush());
    if (observeLifecycle) {
      try {
        WidgetsBinding.instance.addObserver(this);
        _observing = true;
      } catch (_) {
        _observing = false;
      }
    }
  }

  /// Names accepted by the server; anything else is sent as `custom` with `props.event`.
  static const allowedNames = {
    'screen_view', 'tap', 'add_to_cart', 'remove_from_cart', 'begin_checkout', 'purchase', 'search', 'share', 'wishlist_add',
    'experiment_exposure', 'login', 'signup', 'push_open', 'app_open', 'custom',
  };

  final EventSender send;
  final Duration interval;
  final int flushAt;
  final int batchSize;
  final int maxTries;
  final int maxQueue;
  final DateTime Function() _clock;
  final List<JsonMap> _queue = [];
  Timer? _timer;
  bool _observing = false;
  Future<void>? _flushing;
  int _failures = 0;

  /// Events waiting to be sent (tests / diagnostics).
  int get pending => _queue.length;

  @override
  void track(String name, {String? screen, String? node, JsonMap props = const {}, JsonMap? experiment}) {
    try {
      final known = allowedNames.contains(name);
      final p = known ? Map<String, dynamic>.from(props) : {...props, 'event': name};
      _queue.add({
        'name': known ? name : 'custom',
        'ts': _clock().toUtc().toIso8601String(),
        if (screen != null && screen.isNotEmpty) 'screen': screen,
        if (node != null && node.isNotEmpty) 'node': node,
        if (p.isNotEmpty) 'props': p,
        if (experiment != null && experiment.isNotEmpty) 'exp': {'key': str(experiment['key']), 'variant': str(experiment['variant'])},
      });
      if (_queue.length > maxQueue) _queue.removeRange(0, _queue.length - maxQueue);
      if (_queue.length >= flushAt) unawaited(flush());
    } catch (_) {
      // analytics must never break the caller
    }
  }

  /// Drops everything queued (sign-out: events of the previous user are never sent under another identity).
  void clear() {
    _queue.clear();
    _failures = 0;
  }

  /// Sends everything queued (one batch at a time). Concurrent calls share the running flush.
  Future<void> flush() => _flushing ??= _drain().whenComplete(() => _flushing = null);

  Future<void> _drain() async {
    while (_queue.isNotEmpty) {
      final batch = _queue.take(batchSize).toList();
      try {
        await send(batch);
        _remove(batch);
        _failures = 0;
      } catch (_) {
        _failures++;
        if (_failures >= maxTries) {
          _remove(batch);
          _failures = 0;
          continue;
        }
        return; // retry on the next tick
      }
    }
  }

  void _remove(List<JsonMap> batch) {
    final sent = batch.toSet();
    _queue.removeWhere(sent.contains);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden || state == AppLifecycleState.detached) {
      unawaited(flush());
    }
  }

  void dispose() {
    _timer?.cancel();
    _timer = null;
    if (_observing) WidgetsBinding.instance.removeObserver(this);
    _observing = false;
  }
}
