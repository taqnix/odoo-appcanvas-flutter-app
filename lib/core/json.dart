// Tiny JSON access helpers shared by every model. Server JSON is camelCase (docs/SPEC.md §6); parsing never throws on
// missing/odd values — it falls back to a default so one bad field can never crash a screen.
typedef JsonMap = Map<String, dynamic>;

JsonMap asMap(Object? v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
List<JsonMap> asMapList(Object? v) => v is List ? [for (final e in v) if (e is Map) Map<String, dynamic>.from(e)] : const <JsonMap>[];
List<T> asList<T>(Object? v) => v is List ? v.whereType<T>().toList() : <T>[];
String str(Object? v, [String d = '']) => v == null ? d : v.toString();
String? strOrNull(Object? v) => (v == null || v.toString().isEmpty) ? null : v.toString();
int intOf(Object? v, [int d = 0]) => v is num ? v.toInt() : (v is String ? (int.tryParse(v) ?? (double.tryParse(v)?.toInt() ?? d)) : d);
int? intOrNull(Object? v) => v == null ? null : (v is num ? v.toInt() : int.tryParse(v.toString()));
double dblOf(Object? v, [double d = 0]) => v is num ? v.toDouble() : (v is String ? (double.tryParse(v) ?? d) : d);
bool boolOf(Object? v, [bool d = false]) => v is bool ? v : (v is num ? v != 0 : (v is String ? (v == 'true' || v == '1') : d));
DateTime? dateOf(Object? v) => v is String ? DateTime.tryParse(v)?.toLocal() : null;
Map<String, String> strMap(Object? v) => v is Map ? {for (final e in v.entries) e.key.toString(): e.value?.toString() ?? ''} : <String, String>{};
