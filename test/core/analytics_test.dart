import 'package:appcanvas_app/core/impl/analytics.dart';
import 'package:appcanvas_app/core/json.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  QueuedAnalytics make(List<List<JsonMap>> sent, {Future<void> Function(List<JsonMap>)? send, Duration interval = const Duration(hours: 1)}) => QueuedAnalytics(
        send: send ?? (b) async => sent.add(b),
        interval: interval,
        clock: () => DateTime.utc(2026, 12, 3, 10),
      );

  test('stamps ts, keeps screen/node/props/exp; unknown names become custom with props.event', () async {
    final sent = <List<JsonMap>>[];
    final a = make(sent);
    a.track('screen_view', screen: 'home');
    a.track('promo_click', screen: 'home', node: 'n1', props: {'x': 1}, experiment: {'key': 'hero', 'variant': 'b'});
    a.track('custom', props: {'event': 'designer_event'});
    await a.flush();
    expect(sent.single, [
      {'name': 'screen_view', 'ts': '2026-12-03T10:00:00.000Z', 'screen': 'home'},
      {'name': 'custom', 'ts': '2026-12-03T10:00:00.000Z', 'screen': 'home', 'node': 'n1', 'props': {'x': 1, 'event': 'promo_click'}, 'exp': {'key': 'hero', 'variant': 'b'}},
      {'name': 'custom', 'ts': '2026-12-03T10:00:00.000Z', 'props': {'event': 'designer_event'}},
    ]);
    a.dispose();
  });

  test('flushes automatically at 20 queued events', () async {
    final sent = <List<JsonMap>>[];
    final a = make(sent);
    for (var i = 0; i < 19; i++) {
      a.track('tap');
    }
    await Future<void>.delayed(Duration.zero);
    expect(sent, isEmpty);
    a.track('tap');
    await Future<void>.delayed(Duration.zero);
    expect(sent.single, hasLength(20));
    expect(a.pending, 0);
    a.dispose();
  });

  test('sends batches of at most 50', () async {
    final sent = <List<JsonMap>>[];
    final a = make(sent, send: (b) async => sent.add(b));
    a.dispose(); // no timer; flush manually
    for (var i = 0; i < 120; i++) {
      a.track('tap');
    }
    await a.flush();
    await Future<void>.delayed(Duration.zero);
    final all = sent.fold<int>(0, (n, b) => n + b.length);
    expect(all, 120);
    expect(sent.every((b) => b.length <= 50), isTrue);
  });

  test('a failing batch is retried and dropped after 3 tries; track never throws', () async {
    var calls = 0;
    final a = make([], send: (b) async {
      calls++;
      throw Exception('offline');
    });
    a.track('tap');
    await a.flush();
    expect(a.pending, 1);
    await a.flush();
    expect(a.pending, 1);
    await a.flush();
    expect(a.pending, 0);
    expect(calls, 3);
    a.dispose();
  });

  test('flushes on the periodic timer and when the app goes to the background', () async {
    final sent = <List<JsonMap>>[];
    final a = make(sent, interval: const Duration(milliseconds: 30));
    a.track('app_open');
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(sent, hasLength(1));
    a.track('tap');
    a.didChangeAppLifecycleState(AppLifecycleState.paused);
    await Future<void>.delayed(Duration.zero);
    expect(sent, hasLength(2));
    a.dispose();
  });
}
