import 'dart:async';

import 'package:appcanvas_app/core/api/storage.dart';
import 'package:appcanvas_app/core/deep_link.dart';
import 'package:appcanvas_app/core/impl/repositories_impl.dart';
import 'package:appcanvas_app/core/providers.dart';
import 'package:appcanvas_app/core/push/push_gateway.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

void main() {
  group('DeepLink.parse', () {
    test('supported routes', () {
      expect(DeepLink.parse('appcanvas://product?id=12')!.kind, DeepLinkKind.product);
      expect(DeepLink.parse('appcanvas://product?id=12')!.id, 12);
      expect(DeepLink.parse('appcanvas://category?id=3')!.kind, DeepLinkKind.category);
      expect(DeepLink.parse('appcanvas://order?id=163')!.id, 163);
      final s = DeepLink.parse('appcanvas://screen?slug=sale&tab=2')!;
      expect((s.kind, s.params['slug'], s.params['tab']), (DeepLinkKind.screen, 'sale', '2'));
      expect(DeepLink.parse('appcanvas://search?q=shoes')!.params['q'], 'shoes');
      expect(DeepLink.parse('appcanvas://cart')!.kind, DeepLinkKind.cart);
      final oc = DeepLink.parse('appcanvas://order-complete?order=5&status=processing')!;
      expect((oc.kind, oc.id), (DeepLinkKind.orderComplete, 5));
      expect(DeepLink.parse(Uri.parse('appcanvas://preview?site=https://a.example&token=t'))!.kind, DeepLinkKind.preview);
    });

    test('rejects other schemes, unknown routes and missing params', () {
      for (final bad in ['https://shop.example/product?id=1', 'appcanvas://product', 'appcanvas://nope?id=1', 'appcanvas://preview?site=x', '', null, 42, 'javascript:alert(1)']) {
        expect(DeepLink.parse(bad), isNull, reason: '$bad');
      }
    });
  });

  test('relativeApiPath keeps the bearer on this store', () {
    const base = 'http://localhost:8071/appcanvas/v1';
    expect(relativeApiPath('$base/pay/1/status?key=k', apiBase: base), '/pay/1/status?key=k');
    expect(relativeApiPath('/pay/1/status', apiBase: base), '/pay/1/status', reason: 'a path is kept as it is');
    // a REST_BASE override with a proxy prefix: the server's own `<site>/appcanvas/v1/...` address still maps onto this store
    expect(relativeApiPath('http://localhost:8071/appcanvas/v1/pay/1/status', apiBase: 'http://localhost:8071/proxy/appcanvas/v1'), '/pay/1/status');
    expect(relativeApiPath('https://evil.example/appcanvas/v1/pay/1', apiBase: base), isNull);
    expect(relativeApiPath('http://localhost:8071/other/path', apiBase: base), isNull);
  });

  group('push', () {
    test('without Firebase: no crash, device still registered (guest), links empty', () async {
      final adapter = FakeAdapter((r) => const Reply(201, {'deviceId': 'd', 'push': false}));
      final c = makeContainer(adapter, gateway: FakePushGateway(available: false));
      addTearDown(c.dispose);
      await c.read(pushServiceProvider).init();
      final reg = adapter.to('POST', '/me/devices').single;
      expect((reg.body as Map).containsKey('fcmToken'), isFalse);
      expect((reg.body as Map)['topics'], ['all']);
      expect(await c.read(pushServiceProvider).requestPermissionIfNeeded(), isFalse);
    });

    test('with Firebase: topic all, token registered, refresh re-registers, taps become deep links', () async {
      final adapter = FakeAdapter((r) => const Reply(201, {}));
      final gw = FakePushGateway(available: true)..initial = const PushMessage(data: {'link': 'appcanvas://order?id=9', 'type': 'order'});
      final analytics = RecordingAnalytics();
      final c = makeContainer(adapter, gateway: gw, analytics: analytics);
      addTearDown(c.dispose);
      final service = c.read(pushServiceProvider);
      await service.init();
      expect(gw.subscribed, {'all'});
      expect((adapter.to('POST', '/me/devices').single.body as Map)['fcmToken'], 'fcm-token-0123456789abcdef');

      final links = <DeepLink>[];
      final sub = c.read(pushLinkStreamProvider).listen(links.add);
      await Future<void>.delayed(Duration.zero);
      expect(links.single.kind, DeepLinkKind.order); // cold-start link buffered until the engine listened

      gw.openedCtrl.add(const PushMessage(data: {'link': 'appcanvas://product?id=4'}));
      await Future<void>.delayed(Duration.zero);
      expect(links.last.id, 4);
      expect(analytics.names.where((n) => n == 'push_open'), hasLength(2));

      gw.tokenValue = 'fcm-token-rotated-0123456789';
      gw.refreshCtrl.add('x');
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect((adapter.to('POST', '/me/devices').last.body as Map)['fcmToken'], 'fcm-token-rotated-0123456789');

      final fg = <PushMessage>[];
      final fgSub = service.foreground.listen(fg.add);
      gw.foregroundCtrl.add(const PushMessage(title: 'Hi', body: 'there'));
      await Future<void>.delayed(Duration.zero);
      expect(fg.single.title, 'Hi');
      await sub.cancel();
      await fgSub.cancel();
    });

    test('prompt policy: afterFirstOrder waits for an order, asked once; never never asks', () async {
      final adapter = FakeAdapter((r) => const Reply(201, {}));
      final gw = FakePushGateway(available: true);
      final c = makeContainer(adapter, gateway: gw, release: {'features': {'pushPrompt': 'afterFirstOrder'}});
      addTearDown(c.dispose);
      final s = c.read(pushServiceProvider);
      expect(await s.requestPermissionIfNeeded(), isFalse);
      expect(gw.permissionRequests, 0);
      expect(await s.requestPermissionIfNeeded(trigger: 'order'), isTrue);
      expect(await s.requestPermissionIfNeeded(trigger: 'order'), isFalse);
      expect(gw.permissionRequests, 1);

      final gw2 = FakePushGateway(available: true);
      final c2 = makeContainer(adapter, gateway: gw2, release: {'features': {'pushPrompt': 'never'}});
      addTearDown(c2.dispose);
      expect(await c2.read(pushServiceProvider).requestPermissionIfNeeded(trigger: 'order'), isFalse);
      expect(gw2.permissionRequests, 0);
    });

    test('disabling push unsubscribes and clears the server token', () async {
      final adapter = FakeAdapter((r) => const Reply(201, {}));
      final gw = FakePushGateway(available: true);
      final storage = CoreStorage.memory();
      final c = makeContainer(adapter, gateway: gw, storage: storage);
      addTearDown(c.dispose);
      await c.read(pushServiceProvider).setEnabled(false);
      expect(gw.subscribed, isEmpty);
      final body = adapter.to('POST', '/me/devices').last.body as Map;
      expect(body['fcmToken'], '');
      expect(body['topics'], isEmpty);
      expect(c.read(pushServiceProvider).enabled, isFalse);
      expect(storage.prefs.getString(StorageKeys.pushEnabled), 'false');
      unawaited(c.read(pushServiceProvider).setEnabled(true));
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(gw.subscribed, {'all'});
    });
  });
}
