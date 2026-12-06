import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';

final Set<String> _reported = {};

/// Logs an engine problem once per [key] (debugPrint in debug builds) and reports it to analytics as a `custom`
/// event (the /events endpoint accepts a fixed name list, docs/ENGINE.md §13).
void reportEngineIssue(String event, String key, {BuildContext? context, Map<String, Object?> props = const {}}) {
  if (!_reported.add('$event:$key')) return;
  if (kDebugMode) debugPrint('[appcanvas] $event: $key ${props.isEmpty ? '' : props}');
  if (context == null) return;
  try {
    ProviderScope.containerOf(context, listen: false).read(analyticsProvider).track('custom', props: {'event': event, 'detail': key, ...props});
  } catch (_) {
    // analytics unavailable (tests / early boot)
  }
}

@visibleForTesting
void resetEngineIssues() => _reported.clear();

/// Issues reported so far (`event:key`), for tests.
@visibleForTesting
Set<String> get debugReportedEngineIssues => Set.unmodifiable(_reported);
