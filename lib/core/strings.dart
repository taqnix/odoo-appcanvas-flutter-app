import 'package:flutter/widgets.dart';

/// Fixed UI strings of the app itself (errors, buttons that are not designer props …). Labels the designer controls come from
/// node props, NOT from here. Each area keeps its own table next to its code:
///
///   const _s = {'en': {'cart.empty': 'Your cart is empty'}, 'ar': {'cart.empty': 'سلتك فارغة'}};
///   Text(tr(context, _s, 'cart.empty'));
///
/// Lookup: current language → English → the key itself. `{name}` placeholders are replaced from [args].
String tr(BuildContext context, Map<String, Map<String, String>> table, String key, {Map<String, Object?> args = const {}}) {
  final lang = Localizations.maybeLocaleOf(context)?.languageCode ?? 'en';
  var out = table[lang]?[key] ?? table['en']?[key] ?? key;
  args.forEach((k, v) => out = out.replaceAll('{$k}', '$v'));
  return out;
}

/// CLDR plural category of [n] for [lang] (`zero|one|two|few|many|other`). Arabic uses all six; languages that are not
/// listed fall back to the English rule (`one` for 1, else `other`).
String pluralCategory(String lang, num n) {
  final i = n.abs();
  final isInt = i == i.truncate();
  switch (lang) {
    case 'ar':
      if (!isInt) return 'other';
      final v = i.toInt(), m = v % 100;
      if (v == 0) return 'zero';
      if (v == 1) return 'one';
      if (v == 2) return 'two';
      if (m >= 3 && m <= 10) return 'few';
      if (m >= 11 && m <= 99) return 'many';
      return 'other';
    case 'fr':
    case 'pt':
      return i < 2 ? 'one' : 'other'; // integer part 0 or 1
    case 'ja':
    case 'zh':
    case 'ko':
    case 'tr':
    case 'id':
    case 'th':
    case 'vi':
      return 'other';
    default:
      return isInt && i == 1 ? 'one' : 'other';
  }
}

/// Plural-aware [tr]: looks up `<key>.<category>` (CLDR category of [count] in the current language, see
/// [pluralCategory]), then `<key>.other`, then English, then the plain `<key>`. `{count}` (and any [args]) are replaced.
///
///   'en': {'products.one': '{count} product', 'products.other': '{count} products'}
///   'ar': {'products.zero': 'لا منتجات', 'products.one': 'منتج واحد', 'products.two': 'منتجان', 'products.few': '{count} منتجات', …}
String trn(BuildContext context, Map<String, Map<String, String>> table, String key, num count, {Map<String, Object?> args = const {}}) {
  final lang = Localizations.maybeLocaleOf(context)?.languageCode ?? 'en';
  return trnFor(lang, table, key, count, args: args);
}

/// [trn] without a BuildContext (tests, non-widget code).
String trnFor(String lang, Map<String, Map<String, String>> table, String key, num count, {Map<String, Object?> args = const {}}) {
  String? pick(String l) {
    final t = table[l];
    if (t == null) return null;
    return t['$key.${pluralCategory(l, count)}'] ?? t['$key.other'] ?? t[key];
  }

  var out = pick(lang) ?? pick('en') ?? key;
  final countText = count == count.truncate() ? '${count.toInt()}' : '$count';
  out = out.replaceAll('{count}', countText);
  args.forEach((k, v) => out = out.replaceAll('{$k}', '$v'));
  return out;
}

/// Wraps [s] in a left-to-right isolate (U+2066 ... U+2069) so numbers, signs and currency symbols keep their order inside
/// right-to-left text ("-20%" would otherwise show as "20%-", "$143.00" as "143.00$").
String ltrIsolate(String s) => s.isEmpty ? s : '\u2066$s\u2069';

/// Wraps [s] in a first-strong isolate (U+2068 ... U+2069): its direction comes from its own first strong character, so a Latin address
/// ("1 Market St, San Francisco") or a phone number keeps its order inside right-to-left text, and an Arabic one stays right-to-left.
String bidiIsolate(String s) => s.isEmpty ? s : '\u2068$s\u2069';
