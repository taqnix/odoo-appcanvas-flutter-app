// Offline cold start on a simulator:
//   tool/e2e/capture.sh <udid> build/polish_shots/offline integration_test/offline_qa_test.dart
// `flutter test` uninstalls the app after each run, so the "relaunch" happens in-process: the app first runs online
// (filling the release + data disk caches), then a FRESH ProviderScope (new release store, new data cache read from
// disk) is started whose HTTP adapter fails every request like a phone without network. The lists must show their
// last good result with the offline pill (docs/ENGINE.md §8) instead of a retry row.
import 'package:appcanvas_app/app/app.dart';
import 'package:appcanvas_app/core/providers.dart';
import 'package:appcanvas_app/engine/blocks/lists.dart';
import 'package:appcanvas_app/engine/screen/screen_host.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'support/e2e.dart';

class _NoNetwork implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<List<int>>? requestStream, Future<void>? cancelFuture) =>
      Future.error(DioException.connectionError(requestOptions: options, reason: 'offline (test)'));
  @override
  void close({bool force = false}) {}
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('offline cold start renders the persisted lists', (tester) async {
    final e = E2E(tester);
    final errorBuilder = ErrorWidget.builder;
    // 1. online: fill the caches
    await e.boot();
    await e.wait(3000);
    await e.scroll(800);
    await e.wait(2000);
    e.nav.open('categories');
    await e.wait(3000);
    e.nav.open('home');
    await e.wait(2000);
    await e.c.read(dataCacheProvider).flushed();
    await e.shot('off-00-online-home');

    // 2. "relaunch" without network: fresh providers, everything read from disk
    await tester.pumpWidget(const SizedBox());
    await e.wait(500);
    await tester.pumpWidget(ProviderScope(
      overrides: [...engineOverrides(const BootValues()), apiAdapterProvider.overrideWithValue(_NoNetwork())],
      child: const AppCanvasApp(),
    ));
    await e.until(find.text('Home'), seconds: 30);
    await e.wait(4000);
    await e.shot('off-01-home');
    debugPrint('E2E-OFFLINE-PILLS-HOME:${find.byType(OfflinePill).evaluate().length}');
    debugPrint('E2E-RETRY-ROWS-HOME:${find.byType(DataErrorRow).evaluate().length}');
    await e.scroll(800);
    await e.shot('off-02-home-lists');
    debugPrint('E2E-OFFLINE-PILLS-HOME2:${find.byType(OfflinePill).evaluate().length}');
    e.nav.open('categories');
    await e.wait(3000);
    await e.shot('off-03-categories');
    debugPrint('E2E-OFFLINE-PILLS-CATEGORIES:${find.byType(OfflinePill).evaluate().length}');
    debugPrint('E2E-RETRY-ROWS-CATEGORIES:${find.byType(DataErrorRow).evaluate().length}');
    e.nav.openProduct(68);
    await e.wait(3000);
    await e.shot('off-04-product');
    e.report();
    ErrorWidget.builder = errorBuilder;
  });
}
