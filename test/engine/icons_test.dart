// Icon resolution (docs/ICONS.md): Material default, Fluent names, Material->Fluent map, theme.iconSet, the app's own named icons.
import 'dart:io';

import 'package:appcanvas_app/engine/app_icons.dart';
import 'package:appcanvas_app/engine/icons.dart';
import 'package:appcanvas_app/engine/icons.fluent.g.dart';
import 'package:appcanvas_app/engine/icons.g.dart';
import 'package:appcanvas_app/engine/theme/theme_data.dart';
import 'package:appcanvas_app/engine/theme/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';

/// A tiny hand-written map, so the table tests do not depend on the contents of schema/icon-map.json.
const _tiny = {
  'shopping_cart': 'fluent_cart',
  'favorite': 'fluent_heart_filled',
  'favorite_border': 'fluent_heart',
};

bool _isFluent(IconData d) => d.fontFamily?.startsWith('FluentSystemIcons-') ?? false;

void main() {
  group('iconOf: Material (default) is unchanged', () {
    test('curated names, style suffixes, unknown -> help_outline, null/empty -> null', () {
      expect(iconOf('shopping_bag'), Icons.shopping_bag);
      expect(iconOf('favorite_outlined'), Icons.favorite);
      expect(iconOf('  home  '), Icons.home);
      expect(iconOf('definitely_not_an_icon'), Icons.help_outline);
      expect(iconOf(''), isNull);
      expect(iconOf('   '), isNull);
      expect(iconOf(null), isNull);
      expect(iconOf(42), isNull);
    });

    test('an explicit material set equals the default; a bogus set means material', () {
      expect(iconOf('shopping_bag', iconSet: 'material', materialToFluent: _tiny), Icons.shopping_bag);
      expect(iconOf('shopping_cart', iconSet: 'material', materialToFluent: _tiny), Icons.shopping_cart);
      expect(iconOf('shopping_cart', iconSet: 'Fluent', materialToFluent: _tiny), Icons.shopping_cart);
      expect(iconOf('shopping_cart', iconSet: 'bogus', materialToFluent: _tiny), Icons.shopping_cart);
    });
  });

  group('iconOf: fluent_* names', () {
    test('regular and filled, in both sets', () {
      for (final set in ['material', 'fluent']) {
        expect(iconOf('fluent_cart', iconSet: set), FluentIcons.cart_24_regular, reason: set);
        expect(iconOf('fluent_heart_filled', iconSet: set), FluentIcons.heart_24_filled, reason: set);
        expect(iconOf('fluent_heart', iconSet: set), FluentIcons.heart_24_regular, reason: set);
      }
      expect(iconOf('fluent_cart')!.fontFamily, 'FluentSystemIcons-Regular');
      expect(iconOf('fluent_cart_filled')!.fontFamily, 'FluentSystemIcons-Filled');
      expect(iconOf('fluent_cart')!.fontPackage, 'fluentui_system_icons');
    });

    test('unknown Fluent names draw the help icon of the active set', () {
      expect(iconOf('fluent_no_such_icon'), Icons.help_outline);
      expect(iconOf('fluent_no_such_icon', iconSet: 'material'), Icons.help_outline);
      expect(iconOf('fluent_no_such_icon', iconSet: 'fluent'), FluentIcons.question_circle_24_regular);
      expect(iconOf('fluent_'), Icons.help_outline);
      expect(iconOf('fluent_cart_filled_filled', iconSet: 'fluent'), FluentIcons.question_circle_24_regular);
    });

    test('a style an icon does not have is unknown (never silently the other style)', () {
      final regularOnly = kFluentIconMap.keys.where((k) => k.endsWith('_filled') ? false : !kFluentIconMap.containsKey('${k}_filled')).toList();
      // Fluent has a few single-style icons (flags, accent glyphs): their missing style is not drawn
      expect(regularOnly, isNotEmpty);
      expect(iconOf('${regularOnly.first}_filled', iconSet: 'fluent'), FluentIcons.question_circle_24_regular);
    });
  });

  group('iconOf: Material names under the fluent set', () {
    test('mapped names draw their Fluent twin, suffixes ignored', () {
      expect(iconOf('shopping_cart', iconSet: 'fluent', materialToFluent: _tiny), FluentIcons.cart_24_regular);
      expect(iconOf('favorite', iconSet: 'fluent', materialToFluent: _tiny), FluentIcons.heart_24_filled);
      expect(iconOf('favorite_border', iconSet: 'fluent', materialToFluent: _tiny), FluentIcons.heart_24_regular);
      expect(iconOf('favorite_outlined', iconSet: 'fluent', materialToFluent: _tiny), FluentIcons.heart_24_filled);
      expect(iconOf('shopping_cart_rounded', iconSet: 'fluent', materialToFluent: _tiny), FluentIcons.cart_24_regular);
    });

    test('a Material name without a map entry stays Material', () {
      expect(iconOf('wifi_off', iconSet: 'fluent', materialToFluent: _tiny), Icons.wifi_off);
      expect(iconOf('wifi_off', iconSet: 'fluent', materialToFluent: const {}), Icons.wifi_off);
    });

    test('a map entry whose target is not a Fluent icon is ignored', () {
      expect(iconOf('home', iconSet: 'fluent', materialToFluent: const {'home': 'fluent_nope'}), Icons.home);
    });

    test('unknown names draw the Fluent help icon, null/empty stay null', () {
      expect(iconOf('definitely_not_an_icon', iconSet: 'fluent', materialToFluent: _tiny), FluentIcons.question_circle_24_regular);
      expect(iconOf('', iconSet: 'fluent'), isNull);
      expect(iconOf(null, iconSet: 'fluent'), isNull);
    });

    test('with the real icon-map: every curated Material name draws a Fluent glyph', () {
      for (final name in kIconMap.keys) {
        expect(_isFluent(iconOf(name, iconSet: 'fluent')!), isTrue, reason: name);
      }
    }, skip: kMaterialToFluent.isEmpty ? 'schema/icon-map.json not generated' : false);
  });

  group('RTL', () {
    test('the Fluent twins of direction-dependent Material icons carry matchTextDirection (Flutter mirrors them like Material\'s own)', () {
      for (final material in ['arrow_back', 'arrow_forward', 'arrow_back_ios', 'arrow_forward_ios', 'chevron_left', 'chevron_right']) {
        expect(kIconMap[material]!.matchTextDirection, isTrue, reason: 'Material $material');
        final twin = fluentOfMaterial(material);
        expect(twin, isNotNull, reason: material);
        expect(twin!.matchTextDirection, isTrue, reason: '$material -> ${kMaterialToFluent[material]} must mirror in RTL');
      }
      expect(kFluentIconMap['fluent_chevron_left']!.matchTextDirection, isTrue);
      expect(kFluentIconMap['fluent_arrow_right']!.matchTextDirection, isTrue);
      expect(kFluentIconMap['fluent_dismiss']!.matchTextDirection, isFalse);
    }, skip: kMaterialToFluent.isEmpty ? 'schema/icon-map.json not generated' : false);

    test('the app\'s own back arrow / chevron entries resolve to mirroring Fluent glyphs', () {
      for (final i in [AppIcons.arrowBack, AppIcons.arrowBackIosNew, AppIcons.chevronLeft, AppIcons.chevronRight]) {
        expect(i.material.matchTextDirection, isTrue, reason: i.name);
        expect(resolveNamedIcon(i, 'fluent').matchTextDirection, isTrue, reason: i.name);
      }
    });

    testWidgets('AppIcon flips a directional glyph in RTL and not in LTR (once, in both sets)', (tester) async {
      for (final set in ['material', 'fluent']) {
        for (final dir in [TextDirection.ltr, TextDirection.rtl]) {
          await tester.pumpWidget(MaterialApp(
            key: UniqueKey(),
            theme: buildThemeData(AppTokens({'iconSet': set}, dark: false)),
            home: Directionality(textDirection: dir, child: const AppIcon(AppIcons.chevronRight)),
          ));
          final flips = find.descendant(of: find.byType(AppIcon), matching: find.byType(Transform));
          expect(flips, dir == TextDirection.rtl ? findsOneWidget : findsNothing, reason: '$set $dir');
        }
      }
    });
  });

  group('generated tables', () {
    test('every kMaterialToFluent target exists in kFluentIconMap, every source is a curated Material name', () {
      for (final e in kMaterialToFluent.entries) {
        expect(kFluentIconMap.containsKey(e.value), isTrue, reason: '${e.key} -> ${e.value}');
        expect(kIconMap.containsKey(e.key), isTrue, reason: '${e.key} is not a curated Material name');
      }
    });

    test('one icon-map entry per curated Material name (docs/ICONS.md)', () {
      final missing = kIconMap.keys.where((k) => !kMaterialToFluent.containsKey(k)).toList();
      expect(missing, isEmpty);
    }, skip: kMaterialToFluent.isEmpty ? 'schema/icon-map.json not generated' : false);

    test('kFluentIconMap: names, fonts and styles agree', () {
      final name = RegExp(r'^fluent_[a-z0-9_]{1,57}$');
      expect(kFluentIconMap.length, greaterThan(5000));
      for (final e in kFluentIconMap.entries) {
        expect(name.hasMatch(e.key), isTrue, reason: e.key);
        expect(e.key.length, lessThanOrEqualTo(64), reason: e.key);
        expect(e.value.fontFamily, e.key.endsWith('_filled') ? 'FluentSystemIcons-Filled' : 'FluentSystemIcons-Regular', reason: e.key);
        expect(e.value.fontPackage, 'fluentui_system_icons');
      }
    });

    test('Fluent names resolve like the designer list', () {
      expect(kFluentIconMap['fluent_cart'], FluentIcons.cart_24_regular);
      expect(kFluentIconMap['fluent_cart_filled'], FluentIcons.cart_24_filled);
      expect(kFluentIconMap[kFluentHelpIcon], isNotNull);
    });
  });

  group('theme.iconSet', () {
    test('absent, null, wrong type and unknown values mean material', () {
      expect(AppTokens(const {}, dark: false).iconSet, 'material');
      expect(AppTokens(const {'iconSet': null}, dark: false).iconSet, 'material');
      expect(AppTokens(const {'iconSet': 3}, dark: false).iconSet, 'material');
      expect(AppTokens(const {'iconSet': 'bogus'}, dark: false).iconSet, 'material');
      expect(AppTokens(const {'iconSet': 'Fluent'}, dark: false).iconSet, 'material');
      expect(AppTokens(const {'iconSet': ''}, dark: false).iconSet, 'material');
    });

    test('material and fluent are accepted', () {
      expect(AppTokens(const {'iconSet': 'material'}, dark: false).iconSet, 'material');
      expect(AppTokens(const {'iconSet': 'fluent'}, dark: true).iconSet, 'fluent');
      expect(normalizeIconSet('fluent'), 'fluent');
      expect(normalizeIconSet(null), 'material');
    });

    testWidgets('the theme carries the set; a theme change redraws the icon (hot swap)', (tester) async {
      Widget app(String set) => MaterialApp(
            theme: buildThemeData(AppTokens({'iconSet': set}, dark: false)),
            home: Builder(builder: (context) => Column(children: [Text(iconSetOf(context)), const AppIcon(AppIcons.language)])),
          );
      await tester.pumpWidget(app('material'));
      expect(find.text('material'), findsOneWidget);
      expect(find.byIcon(Icons.language), findsOneWidget);
      await tester.pumpWidget(app('fluent'));
      await tester.pumpAndSettle(); // MaterialApp animates theme changes
      expect(find.text('fluent'), findsOneWidget);
      expect(find.byIcon(Icons.language), findsNothing);
      expect(find.byIcon(resolveNamedIcon(AppIcons.language, 'fluent')), findsOneWidget);
      await tester.pumpWidget(app('bogus'));
      await tester.pumpAndSettle();
      expect(find.text('material'), findsOneWidget);
      expect(find.byIcon(Icons.language), findsOneWidget);
    });

    testWidgets('a theme without the extension is material', (tester) async {
      await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) => Text(iconSetOf(context)))));
      expect(find.text('material'), findsOneWidget);
    });
  });

  group('AppIcons (the app\'s own screens)', () {
    test('every entry is listed in AppIcons.all', () {
      final declared = RegExp(r'static const \w+ = NamedIcon\(').allMatches(File('lib/engine/app_icons.dart').readAsStringSync()).length;
      expect(AppIcons.all.length, declared);
      expect(AppIcons.all.toSet().length, declared, reason: 'duplicate entries');
    });

    test('material set draws the exact Material glyph; names agree with the curated list', () {
      for (final i in AppIcons.all) {
        expect(resolveNamedIcon(i, 'material'), i.material, reason: i.name);
        expect(_isFluent(i.material), isFalse, reason: i.name);
        if (kIconMap.containsKey(i.name)) expect(kIconMap[i.name], i.material, reason: '${i.name} must be the glyph the designer shows');
      }
    });

    test('fluent set draws a Fluent glyph for every entry that has a Fluent twin; own choices exist', () {
      for (final i in AppIcons.all) {
        if (i.fluent != null) expect(kFluentIconMap.containsKey(i.fluent), isTrue, reason: '${i.name} -> ${i.fluent}');
        final d = resolveNamedIcon(i, 'fluent');
        if (i.fluent == null) {
          expect(d, i.material, reason: '${i.name}: brand marks have no Fluent twin and stay Material');
        } else {
          expect(_isFluent(d), isTrue, reason: i.name);
        }
      }
    });

    test('the icon-map wins over the own choice, the own choice is the fallback', () {
      const icon = NamedIcon('favorite_rounded', Icons.favorite_rounded, 'fluent_cart');
      expect(resolveNamedIcon(icon, 'fluent', materialToFluent: const {'favorite': 'fluent_heart_filled'}), FluentIcons.heart_24_filled);
      expect(resolveNamedIcon(icon, 'fluent', materialToFluent: const {}), FluentIcons.cart_24_regular);
      expect(resolveNamedIcon(const NamedIcon('apple', Icons.apple, null), 'fluent', materialToFluent: const {}), Icons.apple);
      expect(resolveNamedIcon(const NamedIcon('x', Icons.add, 'fluent_missing'), 'fluent', materialToFluent: const {}), Icons.add);
    });

    test('selected tab icon: Fluent draws the filled twin, Material is unchanged', () {
      // Fluent set: a mapped Material name -> the filled glyph of its Fluent equivalent.
      expect(iconOfSelected('shopping_cart', iconSet: 'fluent', materialToFluent: _tiny), FluentIcons.cart_24_filled);
      expect(iconOfSelected('favorite_border', iconSet: 'fluent', materialToFluent: _tiny), FluentIcons.heart_24_filled);
      // already filled target, unmapped name and the Material set: same as iconOf
      expect(iconOfSelected('favorite', iconSet: 'fluent', materialToFluent: _tiny), iconOf('favorite', iconSet: 'fluent', materialToFluent: _tiny));
      expect(iconOfSelected('home', iconSet: 'fluent', materialToFluent: _tiny), iconOf('home', iconSet: 'fluent', materialToFluent: _tiny));
      expect(iconOfSelected('shopping_cart', iconSet: 'material', materialToFluent: _tiny), Icons.shopping_cart);
      expect(iconOfSelected('shopping_cart', materialToFluent: _tiny), Icons.shopping_cart);
      // an explicit Fluent name counts as Fluent whatever the set; null/empty stay null
      expect(iconOfSelected('fluent_cart'), FluentIcons.cart_24_filled);
      expect(iconOfSelected('fluent_cart_filled'), FluentIcons.cart_24_filled);
      expect(iconOfSelected(''), isNull);
      expect(iconOfSelected(null), isNull);
    });

    test('no screen draws `Icons.x` directly: everything goes through the resolution', () {
      const allowed = {'lib/engine/icons.g.dart', 'lib/engine/app_icons.dart', 'lib/engine/icons.dart'};
      final offenders = <String>[];
      for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
        final path = f.path.replaceAll(r'\', '/');
        if (!path.endsWith('.dart') || allowed.contains(path) || path.endsWith('icons.fluent.g.dart')) continue;
        final src = f.readAsStringSync();
        if (RegExp(r'\bIcons\.[a-z]').hasMatch(src)) offenders.add(path);
      }
      expect(offenders, isEmpty);
    });
  });
}
