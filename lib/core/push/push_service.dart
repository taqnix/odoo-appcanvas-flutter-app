// Push notifications (docs/ENGINE.md §11/§13, SPEC §6.1 Push):
// * Firebase is optional — without GoogleService-Info.plist / google-services.json everything is a silent no-op.
// * Every install (guests too) registers with POST /me/devices; re-registered on token refresh and login/logout.
// * Every install subscribes to the FCM topic `all` (broadcast campaigns).
// * Permission prompt policy from release `features.pushPrompt`: launch | afterFirstOrder | never (asked once).
// * Taps (background / cold start / in-app banner) → DeepLink on [links] (the engine routes them).
import 'dart:async';

import 'package:flutter/foundation.dart';

import '../api/storage.dart';
import '../deep_link.dart';
import '../impl/session_api.dart';
import '../json.dart';
import '../models/common.dart';
import '../repositories.dart';
import 'push_gateway.dart';

class PushService {
  PushService({
    required this.api,
    required this.storage,
    required JsonMap Function() release,
    required String Function() locale,
    required Analytics Function() analytics,
    PushGateway? gateway,
    String? platform,
  })  : _release = release,
        _locale = locale,
        _analytics = analytics,
        gateway = gateway ?? FirebasePushGateway(),
        _platform = platform ?? (defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android');

  static const topicAll = 'all';
  static const androidChannelId = 'appcanvas_default';

  final ApiClient api;
  final CoreStorage storage;
  final PushGateway gateway;
  final JsonMap Function() _release;
  final String Function() _locale;
  final Analytics Function() _analytics;
  final String _platform;

  final _links = StreamController<DeepLink>.broadcast();
  final _foreground = StreamController<PushMessage>.broadcast();
  final List<StreamSubscription<Object?>> _subs = [];
  DeepLink? _pending;
  Future<void>? _init;
  Future<void> _registering = Future<void>.value();
  bool _available = false;

  /// true when Firebase started (config present).
  bool get available => _available;

  /// Notification taps as deep links. A link from a cold start is buffered until the first listener.
  Stream<DeepLink> get links async* {
    final pending = _pending;
    _pending = null;
    if (pending != null) yield pending;
    yield* _links.stream;
  }

  /// Messages received in the foreground (shown by [PushBannerHost]).
  Stream<PushMessage> get foreground => _foreground.stream;

  /// User preference from settings.list (default on).
  bool get enabled => storage.prefs.getString(StorageKeys.pushEnabled) != 'false';

  /// Starts FCM (guarded) and registers this device. Idempotent; safe to call before the release is known.
  Future<void> init() => _init ??= _start();

  Future<void> _start() async {
    await storage.init();
    _available = await gateway.init();
    if (_available) {
      if (enabled) await gateway.subscribe(topicAll);
      _subs
        ..add(gateway.tokenRefresh.listen((_) => unawaited(registerDevice())))
        ..add(gateway.foreground.listen((m) {
          if (!_foreground.isClosed) _foreground.add(m);
        }))
        ..add(gateway.opened.listen(openMessage));
      final initial = await gateway.initialMessage();
      if (initial != null) openMessage(initial);
    }
    await registerDevice();
  }

  /// Routes a notification tap: analytics `push_open`, then the deep link (if any).
  void openMessage(PushMessage m) {
    _analytics().track('push_open', props: {
      if ((m.data['type'] ?? '').isNotEmpty) 'type': m.data['type'],
      if ((m.data['campaignId'] ?? '').isNotEmpty) 'campaignId': m.data['campaignId'],
    });
    final link = DeepLink.parse(m.link);
    // A notification can never start a preview session (it would redirect the app's traffic) nor claim a payment
    // result (order-complete is only meaningful inside the payment WebView).
    if (link == null || link.kind == DeepLinkKind.preview || link.kind == DeepLinkKind.orderComplete) return;
    if (_links.hasListener) {
      _links.add(link);
    } else {
      _pending = link;
    }
  }

  /// POST /me/devices with the current FCM token ('' clears it when push is off). Serialised, never throws.
  Future<void> registerDevice() {
    _registering = _registering.then((_) async {
      try {
        String? token;
        if (_available) token = enabled ? await gateway.token() : '';
        await DevicesApi(api).register(fcmToken: token, platform: _platform, locale: _locale(), topics: enabled ? const [topicAll] : const []);
      } on ApiException catch (_) {
        // 403 device_owned (signed-out device row still owned), rate limit, offline: retried on the next trigger
      } catch (_) {
        // never break the caller
      }
    });
    return _registering;
  }

  /// Shows the OS permission prompt when the release policy allows it for [trigger] (`launch` at app start,
  /// `order` after a successful order). Asked at most once per install; returns true when notifications are allowed.
  Future<bool> requestPermissionIfNeeded({String trigger = 'launch'}) async {
    await init();
    final policy = str(asMap(_release()['features'])['pushPrompt'], 'launch');
    final due = switch (policy) {
      'never' => false,
      'afterFirstOrder' => trigger == 'order',
      _ => true,
    };
    if (!due || !_available || !enabled) return false;
    if (storage.prefs.getString(StorageKeys.pushPrompted) == '1') return false;
    await storage.prefs.setString(StorageKeys.pushPrompted, '1');
    final ok = await gateway.requestPermission();
    if (ok) await registerDevice();
    return ok;
  }

  /// settings.list push toggle.
  Future<void> setEnabled(bool on) async {
    await init();
    await storage.prefs.setString(StorageKeys.pushEnabled, on ? 'true' : 'false');
    if (_available) {
      if (on) {
        await gateway.requestPermission();
        await gateway.subscribe(topicAll);
      } else {
        await gateway.unsubscribe(topicAll);
        await gateway.deleteToken();
      }
    }
    await registerDevice();
  }

  Future<void> dispose() async {
    for (final s in _subs) {
      await s.cancel();
    }
    await _links.close();
    await _foreground.close();
  }
}
