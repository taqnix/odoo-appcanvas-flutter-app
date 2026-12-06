// Small persisted engine settings (language, theme mode, dismissed announcements, experiment buckets).
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

abstract class EnginePrefs {
  Future<String?> get(String key);
  Future<void> set(String key, String? value);
}

class SharedEnginePrefs implements EnginePrefs {
  static const _prefix = 'appcanvas.engine.';
  Future<SharedPreferences>? _p;
  Future<SharedPreferences> get _prefs => _p ??= SharedPreferences.getInstance();

  @override
  Future<String?> get(String key) async {
    try {
      return (await _prefs).getString('$_prefix$key');
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> set(String key, String? value) async {
    try {
      final p = await _prefs;
      if (value == null) {
        await p.remove('$_prefix$key');
      } else {
        await p.setString('$_prefix$key', value);
      }
    } catch (_) {
      // best effort
    }
  }
}

class MemoryEnginePrefs implements EnginePrefs {
  final Map<String, String> values = {};
  @override
  Future<String?> get(String key) async => values[key];
  @override
  Future<void> set(String key, String? value) async => value == null ? values.remove(key) : values[key] = value;
}

final enginePrefsProvider = Provider<EnginePrefs>((ref) => SharedEnginePrefs());

const kPrefLanguage = 'language';
const kPrefTheme = 'themeMode';
