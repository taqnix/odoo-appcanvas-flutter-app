// letterSpacing spaces Latin capitals out; Arabic letters join, so a text with Arabic script ignores it (the designer canvas does the same).
import 'package:appcanvas_app/engine/blocks/content.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';

Map<String, dynamic> spaced(String id, String text, num spacing) => {
      'id': id,
      'type': 'text',
      'props': {'text': text, 'letterSpacing': spacing},
    };

double? spacingOf(WidgetTester t, String text) => t.widget<Text>(find.text(text)).style?.letterSpacing;

void main() {
  test('hasArabicScript sees Arabic letters, also inside mixed text', () {
    expect(hasArabicScript('NEW ARRIVALS'), isFalse);
    expect(hasArabicScript('وصل حديثاً'), isTrue);
    expect(hasArabicScript('UV400 عدسات'), isTrue);
    expect(hasArabicScript(''), isFalse);
  });

  testWidgets('Latin text keeps its letter spacing, Arabic text and mixed text do not', (t) async {
    await pumpNodes(t, [
      spaced('a', 'NEW ARRIVALS', 2),
      spaced('b', 'وصل حديثاً', 2),
      spaced('c', 'UV400 عدسات', 1.5),
      spaced('d', 'PLAIN', 0),
    ]);
    expect(spacingOf(t, 'NEW ARRIVALS'), 2);
    expect(spacingOf(t, 'وصل حديثاً'), isNull);
    expect(spacingOf(t, 'UV400 عدسات'), isNull);
    expect(spacingOf(t, 'PLAIN'), isNull);
  });
}
