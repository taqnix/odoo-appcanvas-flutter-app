import '../json.dart';

/// Image with ready-made size variants (server picks thumb/medium/large). Use [best] for a pixel width.
class Img {
  const Img({required this.url, this.id, this.w = 0, this.h = 0, this.alt = '', this.thumb, this.medium, this.large});
  final String url;
  final int? id;
  final int w;
  final int h;
  final String alt;
  final String? thumb;
  final String? medium;
  final String? large;

  static Img? fromJsonOrNull(Object? v) {
    final j = asMap(v);
    final url = str(j['url']);
    if (url.isEmpty) return null;
    final s = asMap(j['sizes']);
    return Img(url: url, id: intOrNull(j['id']), w: intOf(j['w']), h: intOf(j['h']), alt: str(j['alt']), thumb: strOrNull(s['thumb']), medium: strOrNull(s['medium']), large: strOrNull(s['large']));
  }

  static List<Img> listFrom(Object? v) => [for (final e in asList<Object?>(v)) ?Img.fromJsonOrNull(e)];

  /// width/height, or [fallback] when the server did not know the size.
  double aspect([double fallback = 1]) => (w > 0 && h > 0) ? w / h : fallback;

  /// Smallest variant that is at least [logicalWidth]*[dpr] wide (falls back to the full image).
  String best(double logicalWidth, [double dpr = 2]) {
    final need = logicalWidth * dpr;
    if (need <= 160 && thumb != null) return thumb!;
    if (need <= 400 && medium != null) return medium!;
    if (need <= 900 && large != null) return large!;
    return large ?? medium ?? url;
  }
}

class PriceRange {
  const PriceRange(this.min, this.max);
  final int min;
  final int max;
}

/// Server price: integer minor units plus server-formatted strings (never format money yourself).
class Money {
  const Money({required this.current, this.regular, this.sale, this.onSale = false, this.discountPercent = 0, this.range, this.fCurrent = '', this.fRegular, this.fSale, this.fRange});
  final int current;
  final int? regular;
  final int? sale;
  final bool onSale;
  final int discountPercent;
  final PriceRange? range;
  final String fCurrent;
  final String? fRegular;
  final String? fSale;
  final String? fRange;

  static const zero = Money(current: 0);

  factory Money.fromJson(Object? v) {
    final j = asMap(v);
    final f = asMap(j['formatted']);
    final r = j['range'] is Map ? asMap(j['range']) : null;
    return Money(
      current: intOf(j['current']),
      regular: intOrNull(j['regular']),
      sale: intOrNull(j['sale']),
      onSale: boolOf(j['onSale']),
      discountPercent: intOf(j['discountPercent']),
      range: r == null ? null : PriceRange(intOf(r['min']), intOf(r['max'])),
      fCurrent: str(f['current']),
      fRegular: strOrNull(f['regular']),
      fSale: strOrNull(f['sale']),
      fRange: strOrNull(f['range']),
    );
  }

  /// "$19.99" or "$10.00 – $25.00" for variable products.
  String get display => fRange ?? fCurrent;
}

/// Plain amount (cart line totals, order totals).
class Amount {
  const Amount(this.value, this.formatted);
  final int value;
  final String formatted;
  static const zero = Amount(0, '');
  factory Amount.fromJson(Object? v) {
    final j = asMap(v);
    return Amount(intOf(j['current'] ?? j['value']), str(j['formatted']));
  }
}

class CurrencyInfo {
  const CurrencyInfo({this.code = 'USD', this.symbol = r'$', this.position = 'left', this.decimals = 2, this.thousandSeparator = ',', this.decimalSeparator = '.'});
  final String code;
  final String symbol;
  final String position;
  final int decimals;
  final String thousandSeparator;
  final String decimalSeparator;
  factory CurrencyInfo.fromJson(Object? v) {
    final j = asMap(v);
    return CurrencyInfo(code: str(j['code'], 'USD'), symbol: str(j['symbol'], r'$'), position: str(j['position'], 'left'), decimals: intOf(j['decimals'], 2), thousandSeparator: str(j['thousandSeparator'], ','), decimalSeparator: str(j['decimalSeparator'], '.'));
  }
  /// Formats minor units (only for values without a server `formatted` string).
  String format(int minor) {
    final neg = minor < 0;
    final abs = minor.abs();
    final div = BigInt.from(10).pow(decimals).toInt();
    final whole = (abs ~/ div).toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => thousandSeparator);
    final frac = decimals == 0 ? '' : decimalSeparator + (abs % div).toString().padLeft(decimals, '0');
    final n = '$whole$frac';
    final s = switch (position) { 'right' => '$n$symbol', 'left_space' => '$symbol $n', 'right_space' => '$n $symbol', _ => '$symbol$n' };
    return neg ? '-$s' : s;
  }
}

/// One page of a paginated list response ({items,total,totalPages,page,perPage}).
class PageResult<T> {
  const PageResult({required this.items, this.total = 0, this.totalPages = 1, this.page = 1, this.perPage = 0, this.extra = const {}});
  final List<T> items;
  final int total;
  final int totalPages;
  final int page;
  final int perPage;
  /// Response keys besides the list (e.g. `facets`).
  final JsonMap extra;
  bool get hasMore => page < totalPages;
  static PageResult<T> parse<T>(Object? json, T Function(JsonMap) fromJson) {
    final j = asMap(json);
    final items = [for (final e in asMapList(j['items'])) fromJson(e)];
    return PageResult<T>(items: items, total: intOf(j['total'], items.length), totalPages: intOf(j['totalPages'], 1), page: intOf(j['page'], 1), perPage: intOf(j['perPage']), extra: {for (final e in j.entries) if (!const {'items', 'total', 'totalPages', 'page', 'perPage'}.contains(e.key)) e.key: e.value});
  }
}

/// Thrown by the API layer. `fields` carries per-field messages for HTTP 422 (checkout validation).
class ApiException implements Exception {
  ApiException({required this.code, required this.message, this.status = 0, this.fields = const {}, this.data = const {}});
  final String code;
  final String message;
  final int status;
  final Map<String, String> fields;
  final JsonMap data;
  bool get isNetwork => status == 0;
  bool get isUnauthorized => status == 401;
  @override
  String toString() => 'ApiException($status $code: $message)';
}
