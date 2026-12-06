// Small persisted engine state loaded once at boot so the first frame is already correct: dismissed announcement bars
// and A/B experiment assignments (docs/ENGINE.md §10: stable per device, persisted).
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/json.dart';
import 'prefs.dart';

const _kDismissed = 'dismissed';
const _kExperiments = 'experiments';
const _kWelcomeShown = 'welcomeShown';

class EngineState {
  const EngineState({this.dismissed = const {}, this.experiments = const {}, this.welcomeShown = false});
  final Set<String> dismissed;
  /// experiment key → variant label
  final Map<String, String> experiments;
  /// the welcome screen (Features > Welcome screens) was shown on this device: it opens once, on the first launch
  final bool welcomeShown;

  EngineState copyWith({Set<String>? dismissed, Map<String, String>? experiments, bool? welcomeShown}) =>
      EngineState(dismissed: dismissed ?? this.dismissed, experiments: experiments ?? this.experiments, welcomeShown: welcomeShown ?? this.welcomeShown);

  static Future<EngineState> load(EnginePrefs prefs) async {
    try {
      final d = await prefs.get(_kDismissed);
      final e = await prefs.get(_kExperiments);
      final w = await prefs.get(_kWelcomeShown);
      return EngineState(
        dismissed: d == null ? const {} : asList<String>(jsonDecode(d)).toSet(),
        experiments: e == null ? const {} : strMap(jsonDecode(e)),
        welcomeShown: w == '1',
      );
    } catch (_) {
      return const EngineState();
    }
  }
}

/// Preloaded in main() (override); empty by default.
final initialEngineStateProvider = Provider<EngineState>((ref) => const EngineState());

class EngineStateController extends Notifier<EngineState> {
  @override
  EngineState build() => ref.read(initialEngineStateProvider);

  EnginePrefs get _prefs => ref.read(enginePrefsProvider);

  void dismiss(String id) {
    if (state.dismissed.contains(id)) return;
    state = state.copyWith(dismissed: {...state.dismissed, id});
    _prefs.set(_kDismissed, jsonEncode(state.dismissed.toList()));
  }

  /// The welcome screen has been shown: it does not open again on this device.
  void markWelcomeShown() {
    if (state.welcomeShown) return;
    state = state.copyWith(welcomeShown: true);
    _prefs.set(_kWelcomeShown, '1');
  }

  void assign(String key, String variant) {
    if (state.experiments[key] == variant) return;
    state = state.copyWith(experiments: {...state.experiments, key: variant});
    _prefs.set(_kExperiments, jsonEncode(state.experiments));
  }
}

final engineStateProvider = NotifierProvider<EngineStateController, EngineState>(EngineStateController.new);

/// FNV-1a 32-bit hash (docs/ENGINE.md §10 bucket function).
int fnv1a32(String s) {
  var h = 0x811c9dc5;
  for (final b in utf8.encode(s)) {
    h ^= b;
    h = (h * 0x01000193) & 0xffffffff;
  }
  return h;
}

/// Picks a variant index: bucket = fnv1a32("$deviceId:$key") % 100, walked over cumulative weights normalised to 100.
int pickVariant(String deviceId, String key, List<num> weights) {
  if (weights.isEmpty) return -1;
  final total = weights.fold<num>(0, (a, w) => a + (w > 0 ? w : 0));
  final bucket = fnv1a32('$deviceId:$key') % 100;
  if (total <= 0) return bucket * weights.length ~/ 100;
  var acc = 0.0;
  for (var i = 0; i < weights.length; i++) {
    acc += (weights[i] > 0 ? weights[i] : 0) / total * 100;
    if (bucket < acc) return i;
  }
  return weights.length - 1;
}
