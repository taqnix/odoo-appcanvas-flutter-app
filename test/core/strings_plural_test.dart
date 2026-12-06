import 'package:appcanvas_app/core/strings.dart';
import 'package:appcanvas_app/features/catalog/catalog_strings.dart';
import 'package:appcanvas_app/features/commerce/strings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('CLDR categories: English and Arabic', () {
    expect([0, 1, 2, 5].map((n) => pluralCategory('en', n)), ['other', 'one', 'other', 'other']);
    expect(pluralCategory('en', 1.5), 'other');
    expect([0, 1, 2, 3, 10, 11, 99, 100, 101, 102, 103, 111].map((n) => pluralCategory('ar', n)),
        ['zero', 'one', 'two', 'few', 'few', 'many', 'many', 'other', 'other', 'other', 'few', 'many']);
    expect(pluralCategory('fr', 0), 'one');
    expect(pluralCategory('fr', 2), 'other');
  });

  test('trn picks the category key, falls back to .other, English, then the key', () {
    const table = {
      'en': {'p.one': '{count} product', 'p.other': '{count} products', 'only': 'plain {count}'},
      'ar': {'p.zero': 'لا منتجات', 'p.one': 'منتج واحد', 'p.two': 'منتجان', 'p.few': '{count} منتجات', 'p.many': '{count} منتجًا', 'p.other': '{count} منتج'},
      'de': {'p.other': '{count} Produkte'},
    };
    expect(trnFor('en', table, 'p', 1), '1 product');
    expect(trnFor('en', table, 'p', 0), '0 products');
    expect(trnFor('en', table, 'p', 22), '22 products');
    expect(trnFor('ar', table, 'p', 0), 'لا منتجات');
    expect(trnFor('ar', table, 'p', 2), 'منتجان');
    expect(trnFor('ar', table, 'p', 7), '7 منتجات');
    expect(trnFor('ar', table, 'p', 22), '22 منتجًا');
    expect(trnFor('ar', table, 'p', 100), '100 منتج');
    expect(trnFor('de', table, 'p', 1), '1 Produkte'); // only .other present
    expect(trnFor('es', table, 'p', 1), '1 product'); // English fallback
    expect(trnFor('en', table, 'only', 3), 'plain 3');
    expect(trnFor('en', table, 'missing', 3), 'missing');
  });

  test('every plural key of the app tables has .one/.other in English and all six Arabic forms', () {
    for (final table in [catalogStrings, commerceStrings]) {
      final bases = {for (final k in table['en']!.keys) if (k.endsWith('.other')) k.substring(0, k.length - 6)};
      expect(bases, isNotEmpty);
      for (final b in bases) {
        expect(table['en']!['$b.one'], isNotNull, reason: b);
        for (final c in ['zero', 'one', 'two', 'few', 'many', 'other']) {
          expect(table['ar']!['$b.$c'], isNotNull, reason: '$b.$c');
        }
      }
    }
    expect(trnFor('en', catalogStrings, 'productsCount', 1), '1 product');
    expect(trnFor('en', catalogStrings, 'reviewsCount', 1), '1 review');
    expect(trnFor('en', commerceStrings, 'orders.items', 1), '1 item');
    expect(trnFor('en', commerceStrings, 'orders.items', 3), '3 items');
  });
}
