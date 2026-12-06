// The FCM surface the push service needs, behind an interface so the service is testable and Firebase stays optional.
import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

class PushMessage {
  const PushMessage({this.title = '', this.body = '', this.data = const {}});
  final String title;
  final String body;
  final Map<String, String> data;
  String? get link => data['link'] ?? data['deepLink'];

  factory PushMessage.fromRemote(RemoteMessage m) => PushMessage(
        title: m.notification?.title ?? m.data['title']?.toString() ?? '',
        body: m.notification?.body ?? m.data['body']?.toString() ?? '',
        data: {for (final e in m.data.entries) e.key: e.value?.toString() ?? ''},
      );
}

abstract class PushGateway {
  /// false when Firebase is not configured (no GoogleService-Info.plist / google-services.json) or fails to start.
  Future<bool> init();
  /// Shows the OS permission prompt (iOS / Android 13+). true = notifications allowed.
  Future<bool> requestPermission();
  Future<String?> token();
  Future<void> deleteToken();
  Stream<String> get tokenRefresh;
  Future<void> subscribe(String topic);
  Future<void> unsubscribe(String topic);
  /// Messages received while the app is in the foreground.
  Stream<PushMessage> get foreground;
  /// Notification taps that opened the app from the background.
  Stream<PushMessage> get opened;
  /// The notification that cold-started the app (once).
  Future<PushMessage?> initialMessage();
}

/// Real FCM. Every call is guarded: missing native config or a platform error never crashes the app.
class FirebasePushGateway implements PushGateway {
  bool _ready = false;

  @override
  Future<bool> init() async {
    try {
      if (Firebase.apps.isEmpty) await Firebase.initializeApp();
      await FirebaseMessaging.instance.setAutoInitEnabled(true);
      // iOS: show nothing while in the foreground — the app shows its own in-app banner.
      await FirebaseMessaging.instance.setForegroundNotificationPresentationOptions(alert: false, badge: true, sound: false);
      _ready = true;
    } catch (_) {
      _ready = false;
    }
    return _ready;
  }

  @override
  Future<bool> requestPermission() async {
    if (!_ready) return false;
    try {
      final s = await FirebaseMessaging.instance.requestPermission();
      return s.authorizationStatus == AuthorizationStatus.authorized || s.authorizationStatus == AuthorizationStatus.provisional;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<String?> token() async {
    if (!_ready) return null;
    try {
      // The backend sends with FCM HTTP v1 `message.token`, i.e. the classic registration token (not the FID of register()).
      // ignore: deprecated_member_use
      return await FirebaseMessaging.instance.getToken();
    } catch (_) {
      // iOS without an APNs token yet (simulator / no entitlement): try again on the next refresh
      return null;
    }
  }

  @override
  Future<void> deleteToken() async {
    if (!_ready) return;
    try {
      // ignore: deprecated_member_use
      await FirebaseMessaging.instance.deleteToken();
    } catch (_) {
      // nothing to delete
    }
  }

  @override
  Stream<String> get tokenRefresh =>
      // ignore: deprecated_member_use
      _ready ? FirebaseMessaging.instance.onTokenRefresh.handleError((Object _) {}) : const Stream.empty();

  @override
  Future<void> subscribe(String topic) async {
    if (!_ready) return;
    try {
      await FirebaseMessaging.instance.subscribeToTopic(topic);
    } catch (_) {
      // retried at the next start
    }
  }

  @override
  Future<void> unsubscribe(String topic) async {
    if (!_ready) return;
    try {
      await FirebaseMessaging.instance.unsubscribeFromTopic(topic);
    } catch (_) {
      // ignored
    }
  }

  @override
  Stream<PushMessage> get foreground => _ready ? FirebaseMessaging.onMessage.map(PushMessage.fromRemote).handleError((Object _) {}) : const Stream.empty();

  @override
  Stream<PushMessage> get opened => _ready ? FirebaseMessaging.onMessageOpenedApp.map(PushMessage.fromRemote).handleError((Object _) {}) : const Stream.empty();

  @override
  Future<PushMessage?> initialMessage() async {
    if (!_ready) return null;
    try {
      final m = await FirebaseMessaging.instance.getInitialMessage();
      return m == null ? null : PushMessage.fromRemote(m);
    } catch (_) {
      return null;
    }
  }
}
