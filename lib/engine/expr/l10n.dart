// Per-language values (docs/ENGINE.md §4): a prop can be a string or a `{lang: text}` map. Resolution order:
// active language → default language → first entry. Port of designer/src/model/l10n.ts.
import 'expr.dart';

bool isL10nMap(Object? v) => v is Map && v.values.every((x) => x is String);

String resolveL10n(Object? v, String lang, [String fallback = 'en']) {
  if (v is String) return v;
  if (v is Map && isL10nMap(v)) {
    final hit = v[lang] ?? v[fallback] ?? (v.isEmpty ? null : v.values.first);
    return hit is String ? hit : '';
  }
  if (v is num) return jsNumberText(v);
  return '';
}
