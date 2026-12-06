// Client-side session: device id, auth token pair and guest cart token. Tokens are kept in memory for the request
// path and persisted to the secure store; nothing here is ever logged.
import 'dart:async';

import 'package:uuid/uuid.dart';

import '../models/account.dart';
import 'storage.dart';

enum SessionEvent {
  /// The refresh token was rejected: the user is signed out (AuthController switches to guest).
  expired,
  /// The server bound the token to another device: forced sign-out.
  deviceMismatch,
}

class ClientSession {
  ClientSession(this.storage);
  final CoreStorage storage;

  String _deviceId = '';
  String? _access;
  String? _refresh;
  String? _cart;
  Future<void>? _loaded;
  int _generation = 0;
  final _events = StreamController<SessionEvent>.broadcast();

  /// Signed-out / expired notifications for the auth controller.
  Stream<SessionEvent> get events => _events.stream;

  String get deviceId => _deviceId;
  String? get accessToken => _access;
  String? get refreshToken => _refresh;
  String? get cartToken => _cart;
  bool get hasTokens => (_access ?? '').isNotEmpty || (_refresh ?? '').isNotEmpty;
  bool get isLoaded => _loaded != null && storage.isReady;

  /// Bumped by every sign-out ([clearTokens]). A token refresh started under an older generation must not write its
  /// result (it would bring a signed-out session back).
  int get generation => _generation;

  /// Loads device id, tokens and cart token once (idempotent).
  Future<void> load() => _loaded ??= () async {
        await storage.init();
        var id = storage.prefs.getString(StorageKeys.deviceId) ?? '';
        if (id.isEmpty) {
          id = const Uuid().v4();
          await storage.prefs.setString(StorageKeys.deviceId, id);
        }
        _deviceId = id;
        _cart = storage.prefs.getString(StorageKeys.cartToken);
        _access = await storage.secure.read(StorageKeys.accessToken);
        _refresh = await storage.secure.read(StorageKeys.refreshToken);
      }();

  /// Persists BEFORE returning so a retried request (or an app kill) never reuses a rotated refresh token.
  Future<void> saveTokens(AuthTokens tokens) async {
    _access = tokens.accessToken;
    _refresh = tokens.refreshToken.isNotEmpty ? tokens.refreshToken : _refresh;
    await storage.secure.write(StorageKeys.accessToken, _access);
    await storage.secure.write(StorageKeys.refreshToken, _refresh);
  }

  /// Saves [tokens] only while the session is still in [generation]; false (nothing written) after a sign-out.
  Future<bool> saveTokensIf(AuthTokens tokens, int generation) async {
    if (generation != _generation) return false;
    await saveTokens(tokens);
    if (generation == _generation) return true;
    // signed out while writing: clearTokens already ran (or runs next) and wins
    return false;
  }

  Future<void> clearTokens() async {
    _generation++;
    _access = null;
    _refresh = null;
    await storage.secure.write(StorageKeys.accessToken, null);
    await storage.secure.write(StorageKeys.refreshToken, null);
  }

  Future<void> setCartToken(String? token) async {
    final t = (token ?? '').isEmpty ? null : token;
    if (t == _cart) return;
    _cart = t;
    await storage.prefs.setString(StorageKeys.cartToken, t);
  }

  void emit(SessionEvent event) {
    if (!_events.isClosed) _events.add(event);
  }

  Future<void> dispose() => _events.close();
}
