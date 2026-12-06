// Which language the app starts in: the customer's own choice when it is still offered, else the phone's language when the release
// lists it, else the release's default language.
import 'dart:ui' show Locale, PlatformDispatcher;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'release.dart';

/// The phone's preferred languages, most preferred first (tests override it).
final deviceLocalesProvider = Provider<List<Locale>>((ref) => PlatformDispatcher.instance.locales);

String _norm(String code) => code.trim().toLowerCase().replaceAll('_', '-');

/// The release language that matches one of [device] (in the phone's order of preference): the exact code (`pt-BR`), else the same
/// primary language (`ar-SA` → `ar`, `en` → `en-GB`). null when the release offers none of them.
String? deviceLanguageIn(Release rel, List<Locale> device) {
  final codes = [for (final l in rel.languages) l.code];
  if (codes.isEmpty) return null;
  String? exact(String wanted) {
    for (final c in codes) {
      if (_norm(c) == wanted) return c;
    }
    return null;
  }

  String? sameLanguage(String primary) {
    for (final c in codes) {
      if (_norm(c).split('-').first == primary) return c;
    }
    return null;
  }

  for (final locale in device) {
    final tag = _norm(locale.toLanguageTag());
    final primary = _norm(locale.languageCode);
    final hit = exact(tag) ?? exact(primary) ?? sameLanguage(primary);
    if (hit != null) return hit;
  }
  return null;
}

/// The language to show now. [current] is the active language, [userPicked] true when the customer chose one earlier (stored on the
/// device). A customer's choice is kept while the release still offers it; otherwise the phone's language, then the release default.
String startLanguage(Release rel, {required String current, required bool userPicked, required List<Locale> device}) {
  if (rel.languages.isEmpty) return current;
  final offered = rel.languages.any((l) => l.code == current);
  if (userPicked && offered) return current;
  return deviceLanguageIn(rel, device) ?? rel.defaultLanguage;
}
