// Device storage used by the core layer: a small key/value store (SharedPreferences) for non-secret state (device id,
// cart token, guest wishlist, recently viewed …) and a secure store (Keychain / Android Keystore) for the auth tokens.
// Both have in-memory implementations used by tests and as a fallback when the platform store is unavailable.
import 'dart:async';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Secret values (tokens). Implementations never throw.
abstract class SecureStore {
  Future<String?> read(String key);
  /// `null` deletes the key.
  Future<void> write(String key, String? value);
}

class MemorySecureStore implements SecureStore {
  MemorySecureStore([Map<String, String>? initial]) : values = {...?initial};
  final Map<String, String> values;
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String? value) async => value == null ? values.remove(key) : values[key] = value;
}

/// flutter_secure_storage; switches to memory for the rest of the session when the keychain is unavailable
/// (missing entitlement, locked keystore, unit tests without the plugin).
class KeychainSecureStore implements SecureStore {
  KeychainSecureStore([FlutterSecureStorage? storage])
      : _storage = storage ??
            const FlutterSecureStorage(
              iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device),
            );
  final FlutterSecureStorage _storage;
  MemorySecureStore? _fallback;
  final _fellBack = StreamController<void>.broadcast();

  /// true once the keychain failed and values live in memory only.
  bool get usingFallback => _fallback != null;

  /// Fires once when the store switches to memory-only (the app shows a one-time "sign in again next time" notice).
  Stream<void> get fallbackActivated => _fellBack.stream;

  MemorySecureStore _activateFallback() {
    final fb = _fallback ??= MemorySecureStore();
    if (!_fellBack.isClosed) {
      _fellBack.add(null);
      unawaited(_fellBack.close());
    }
    return fb;
  }

  @override
  Future<String?> read(String key) async {
    final fb = _fallback;
    if (fb != null) return fb.read(key);
    try {
      return await _storage.read(key: key);
    } catch (_) {
      return _activateFallback().read(key);
    }
  }

  @override
  Future<void> write(String key, String? value) async {
    final fb = _fallback;
    if (fb != null) return fb.write(key, value);
    try {
      if (value == null) {
        await _storage.delete(key: key);
      } else {
        await _storage.write(key: key, value: value);
      }
    } catch (_) {
      await _activateFallback().write(key, value);
    }
  }
}

/// Non-secret key/value store with synchronous reads (loaded once).
abstract class KeyValueStore {
  String? getString(String key);
  List<String>? getStringList(String key);
  Future<void> setString(String key, String? value);
  Future<void> setStringList(String key, List<String>? value);
}

class MemoryKeyValueStore implements KeyValueStore {
  MemoryKeyValueStore([Map<String, Object>? initial]) : values = {...?initial};
  final Map<String, Object> values;
  @override
  String? getString(String key) => values[key] is String ? values[key] as String : null;
  @override
  List<String>? getStringList(String key) => values[key] is List ? List<String>.from(values[key] as List) : null;
  @override
  Future<void> setString(String key, String? value) async => value == null ? values.remove(key) : values[key] = value;
  @override
  Future<void> setStringList(String key, List<String>? value) async => value == null ? values.remove(key) : values[key] = List<String>.from(value);
}

class PrefsKeyValueStore implements KeyValueStore {
  PrefsKeyValueStore(this._prefs);
  final SharedPreferences _prefs;
  @override
  String? getString(String key) => _prefs.getString(key);
  @override
  List<String>? getStringList(String key) => _prefs.getStringList(key);
  @override
  Future<void> setString(String key, String? value) async {
    if (value == null) {
      await _prefs.remove(key);
    } else {
      await _prefs.setString(key, value);
    }
  }

  @override
  Future<void> setStringList(String key, List<String>? value) async {
    if (value == null) {
      await _prefs.remove(key);
    } else {
      await _prefs.setStringList(key, value);
    }
  }
}

/// Both stores. [init] is idempotent and must complete before reads; the API client awaits it before every request.
class CoreStorage {
  CoreStorage({Future<KeyValueStore> Function()? openPrefs, SecureStore? secure})
      : _openPrefs = openPrefs ?? _defaultPrefs,
        secure = secure ?? KeychainSecureStore();

  /// Ready-made storage (tests, previews): nothing to load.
  CoreStorage.memory({Map<String, Object>? prefs, Map<String, String>? secrets})
      : _openPrefs = null,
        secure = MemorySecureStore(secrets) {
    _prefs = MemoryKeyValueStore(prefs);
    _ready = Future<void>.value();
  }

  final Future<KeyValueStore> Function()? _openPrefs;
  final SecureStore secure;
  KeyValueStore? _prefs;
  Future<void>? _ready;

  static Future<KeyValueStore> _defaultPrefs() async {
    try {
      return PrefsKeyValueStore(await SharedPreferences.getInstance());
    } catch (_) {
      return MemoryKeyValueStore();
    }
  }

  Future<void> init() => _ready ??= () async {
        _prefs = await _openPrefs!();
      }();

  bool get isReady => _prefs != null;

  /// Synchronous key/value access; before [init] completed it is an empty in-memory store.
  KeyValueStore get prefs => _prefs ??= MemoryKeyValueStore();
}

/// Storage keys (one place so nothing collides).
abstract final class StorageKeys {
  static const deviceId = 'ac.deviceId';
  static const cartToken = 'ac.cartToken';
  static const accessToken = 'ac.accessToken';
  static const refreshToken = 'ac.refreshToken';
  static const guestWishlist = 'ac.wishlist.guest';
  static const recentlyViewed = 'ac.recentlyViewed';
  static const pushEnabled = 'ac.push.enabled';
  static const pushPrompted = 'ac.push.prompted';
}
