import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'app/app.dart';
import 'app/security_ui.dart';
import 'engine/runtime/engine_state.dart';
import 'engine/runtime/prefs.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  ErrorWidget.builder = engineErrorWidget;
  if (insecureSiteBlocked(isRelease: kReleaseMode)) {
    runApp(const InsecureConfigApp());
    return;
  }
  final prefs = SharedEnginePrefs();
  final results = await Future.wait<Object?>([
    prefs.get(kPrefLanguage),
    prefs.get(kPrefTheme),
    EngineState.load(prefs),
    PackageInfo.fromPlatform().then<String?>((i) => i.version, onError: (_) => '1.0.0'),
  ]);
  final boot = BootValues(
    language: results[0] as String?,
    themeMode: results[1] as String?,
    engineState: results[2]! as EngineState,
    appVersion: (results[3] as String?) ?? '1.0.0',
  );
  runApp(ProviderScope(overrides: engineOverrides(boot), child: const AppCanvasApp()));
}
