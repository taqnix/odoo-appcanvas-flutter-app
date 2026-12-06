import 'package:appcanvas_app/engine/contracts.dart';
import 'package:appcanvas_app/engine/icons.dart';
import 'package:appcanvas_app/engine/icons.g.dart';
import 'package:appcanvas_app/engine/runtime/engine_state.dart';
import 'package:appcanvas_app/engine/theme/theme_data.dart';
import 'package:appcanvas_app/engine/theme/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';

void main() {
  final light = AppTokens(kTheme, dark: false);
  final dark = AppTokens(kTheme, dark: true);

  test('colour tokens per mode, with fallbacks', () {
    expect(light.color(r'$primary'), const Color(0xFF2F6BFF));
    expect(dark.color(r'$primary'), const Color(0xFF6B94FF));
    expect(light.color('primary'), const Color(0xFF2F6BFF));
    expect(light.tryColor(r'$nope'), isNull);
    expect(dark.border, const Color(0xFFE3E6EB));
    expect(light.color('#11223344'), const Color(0x44112233));
  });

  test('spacing and radius tokens', () {
    expect(light.space(r'$md'), 16);
    expect(light.space(12), 12);
    expect(light.trySpace(null), isNull);
    expect(light.radius(r'$lg'), 20);
    expect(light.radius('pill'), 999);
    expect(light.buttonRadius, 12);
    expect(light.buttonHeight, 48);
  });

  test('typography scale and shadows (darker in dark mode)', () {
    expect(light.text('title').fontSize, 18);
    expect(light.text('title').fontWeight, FontWeight.w600);
    // missing scale entries fall back to body, like the designer
    expect(light.text('caption').fontSize, 14);
    expect(AppTokens(const {}, dark: false).text('caption').fontSize, 11);
    expect(light.text('body').color, light.textColor);
    expect(light.shadow('sm').single.color.a, closeTo(0.1, 0.01));
    expect(dark.shadow('sm').single.color.a, closeTo(0.25, 0.01));
    expect(light.shadow('none'), isEmpty);
  });

  test('font families go through the resolver; unknown families fall back', () {
    final t = AppTokens({...kTheme, 'typography': {'fontFamily': 'Inter', 'headingFamily': 'Lora', 'scale': {}}}, dark: false, font: (f, s) => s.copyWith(fontFamily: 'gf-$f'));
    expect(t.text('body').fontFamily, 'gf-Inter');
    expect(t.text('headline').fontFamily, 'gf-Lora');
  });

  test('ThemeData carries the token extension and colour scheme', () {
    final th = buildThemeData(dark);
    expect(th.brightness, Brightness.dark);
    expect(th.colorScheme.primary, const Color(0xFF6B94FF));
    expect(th.extension<TokenExtension>()!.set, same(dark));
  });

  test('icons: generated map, style suffixes, fallback', () {
    expect(kIconMap.length, greaterThan(400));
    expect(iconOf('shopping_bag'), Icons.shopping_bag);
    expect(iconOf('favorite_outlined'), Icons.favorite);
    expect(iconOf('definitely_not_an_icon'), Icons.help_outline);
    expect(iconOf(''), isNull);
    expect(kUnmappedIcons, isEmpty);
  });

  test('experiment buckets are stable and follow weights', () {
    expect(fnv1a32(''), 0x811c9dc5);
    expect(fnv1a32('a'), 0xe40c292c);
    final a = pickVariant('device-1', 'hero', [50, 50]);
    expect(pickVariant('device-1', 'hero', [50, 50]), a);
    expect(pickVariant('device-1', 'hero', [100, 0]), 0);
    expect(pickVariant('device-1', 'hero', [0, 100]), 1);
    var b = 0;
    for (var i = 0; i < 1000; i++) {
      b += pickVariant('d$i', 'k', [30, 70]);
    }
    expect(b, inInclusiveRange(600, 800));
  });
}
