// The release's `theme.iconSet` reaches every place that draws an icon: designed `icon` nodes, the navigation bar, the app
// bar, the app's own native screens (docs/ICONS.md). Default = material = unchanged.
import 'package:appcanvas_app/engine/app_icons.dart';
import 'package:appcanvas_app/engine/icons.dart';
import 'package:appcanvas_app/engine/icons.fluent.g.dart';
import 'package:appcanvas_app/features/commerce/cart/cart_items.dart';
import 'package:appcanvas_app/features/commerce/common/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';

import '../account/harness.dart';
import '../app/navigation_test.dart' show boot;
import '../commerce/support/harness.dart';
import 'harness.dart';

Finder _icon(IconData d) => find.byIcon(d);

/// The Fluent twin of a curated Material name per the real schema/icon-map.json.
IconData _twin(String material) {
  final f = fluentOfMaterial(material);
  expect(f, isNotNull, reason: 'schema/icon-map.json has no entry for $material: run `dart run tool/build_fluent_icons.dart`');
  return f!;
}

void main() {
  group('icon node', () {
    testWidgets('material (default): a Material name draws the Material glyph', (tester) async {
      await pumpNodes(tester, [
        {'id': 'i1', 'type': 'icon', 'props': {'name': 'shopping_bag'}},
      ]);
      expect(_icon(Icons.shopping_bag), findsOneWidget);
      expect(_icon(_twin('shopping_bag')), findsNothing);
    });

    testWidgets('fluent: a Material name draws its Fluent twin', (tester) async {
      await pumpNodes(tester, [
        {'id': 'i1', 'type': 'icon', 'props': {'name': 'shopping_bag'}},
        {'id': 'i2', 'type': 'icon', 'props': {'name': 'favorite_border'}},
      ], iconSet: 'fluent');
      expect(_icon(Icons.shopping_bag), findsNothing);
      expect(_icon(_twin('shopping_bag')), findsOneWidget);
      expect(_icon(_twin('favorite_border')), findsOneWidget);
    });

    testWidgets('fluent_* names draw Fluent in either set; filled style; unknown -> help of the set', (tester) async {
      for (final set in ['material', 'fluent']) {
        await pumpNodes(tester, [
          {'id': 'i1', 'type': 'icon', 'props': {'name': 'fluent_cart'}},
          {'id': 'i2', 'type': 'icon', 'props': {'name': 'fluent_heart_filled'}},
          {'id': 'i3', 'type': 'icon', 'props': {'name': 'fluent_not_an_icon'}},
        ], iconSet: set);
        await tester.pumpAndSettle(); // MaterialApp animates theme changes between the two sets
        expect(_icon(FluentIcons.cart_24_regular), findsOneWidget, reason: set);
        expect(_icon(FluentIcons.heart_24_filled), findsOneWidget, reason: set);
        expect(_icon(set == 'fluent' ? FluentIcons.question_circle_24_regular : Icons.help_outline), findsOneWidget, reason: set);
      }
    });

    testWidgets('a missing name draws the default star of the set; a bogus iconSet is material', (tester) async {
      await pumpNodes(tester, [
        {'id': 'i1', 'type': 'icon', 'props': <String, Object?>{}},
      ], iconSet: 'bogus');
      expect(_icon(Icons.star), findsOneWidget);
      await pumpNodes(tester, [
        {'id': 'i1', 'type': 'icon', 'props': <String, Object?>{}},
      ], iconSet: 'fluent');
      await tester.pumpAndSettle();
      expect(_icon(Icons.star), findsNothing);
      expect(_icon(resolveNamedIcon(AppIcons.star, 'fluent')), findsOneWidget);
    });
  });

  group('navigation', () {
    testWidgets('material: the tab bar draws Material glyphs', (tester) async {
      await boot(tester);
      expect(_icon(Icons.home), findsOneWidget);
      expect(_icon(Icons.shopping_bag), findsOneWidget);
    });

    testWidgets('fluent: the tab bar draws the Fluent twins', (tester) async {
      await boot(tester, iconSet: 'fluent');
      expect(_icon(Icons.home), findsNothing);
      expect(_icon(Icons.shopping_bag), findsNothing);
      // the selected tab (Home) draws the filled twin, the others the regular one
      expect(_icon(_twin('home')), findsNothing);
      expect(_icon(FluentIcons.home_24_filled), findsOneWidget);
      expect(_icon(_twin('shopping_bag')), findsOneWidget);
    });
  });

  group('native screens', () {
    testWidgets('settings.list rows: Material by default, Fluent when the release asks', (tester) async {
      const release = {
        'languages': {
          'default': 'en',
          'supported': [
            {'code': 'en', 'label': 'English'},
            {'code': 'ar', 'label': 'العربية', 'rtl': true},
          ],
        },
        'features': {'darkMode': 'user'},
      };
      await Harness(release: release).pump(tester, 'settings.list');
      expect(find.descendant(of: find.byKey(const ValueKey('settings.language')), matching: _icon(Icons.language)), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('settings.theme')), matching: _icon(Icons.dark_mode_outlined)), findsOneWidget);

      await Harness(release: release).pump(tester, 'settings.list', iconSet: 'fluent');
      await tester.pumpAndSettle();
      final language = resolveNamedIcon(AppIcons.language, 'fluent');
      final theme = resolveNamedIcon(AppIcons.darkModeOutlined, 'fluent');
      expect(language.fontFamily, startsWith('FluentSystemIcons'));
      expect(find.descendant(of: find.byKey(const ValueKey('settings.language')), matching: _icon(language)), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('settings.theme')), matching: _icon(theme)), findsOneWidget);
      expect(_icon(Icons.language), findsNothing);
      expect(_icon(Icons.dark_mode_outlined), findsNothing);
    });

    testWidgets('cart: empty state, line remove button and quantity stepper follow the set', (tester) async {
      final lines = AppIcons.remove;
      for (final set in ['material', 'fluent']) {
        final env = CommerceEnv(cart: AsyncData(cartFixture(items: [itemJson(qty: 2)])));
        await pumpCommerce(tester, env, block(buildCartItems), iconSet: set);
        await tester.pumpAndSettle();
        expect(_icon(resolveNamedIcon(AppIcons.close, set)), findsOneWidget, reason: set);
        expect(_icon(resolveNamedIcon(lines, set)), findsOneWidget, reason: set);
        expect(_icon(resolveNamedIcon(AppIcons.add, set)), findsOneWidget, reason: set);
        if (set == 'fluent') {
          expect(_icon(Icons.close), findsNothing);
          expect(_icon(Icons.add), findsNothing);
          expect(_icon(Icons.remove), findsNothing);
        } else {
          expect(_icon(Icons.close), findsOneWidget);
          expect(_icon(Icons.add), findsOneWidget);
        }
      }
    });

    testWidgets('EmptyState / buttons / banners: icons are named, not hard-coded', (tester) async {
      for (final set in ['material', 'fluent']) {
        await pumpCommerce(
          tester,
          CommerceEnv(),
          (context) => Column(children: [
            const EmptyState(icon: AppIcons.shoppingBagOutlined, title: 'Empty'),
            PrimaryButton(label: 'Pay', icon: AppIcons.lockOutline, onPressed: () {}),
            const InlineBanner(text: 'Careful', tone: 'warning'),
          ]),
          iconSet: set,
        );
        await tester.pumpAndSettle();
        for (final i in [AppIcons.shoppingBagOutlined, AppIcons.lockOutline, AppIcons.warningAmberRounded]) {
          expect(_icon(resolveNamedIcon(i, set)), findsOneWidget, reason: '$set ${i.name}');
        }
        expect(_icon(Icons.lock_outline), set == 'fluent' ? findsNothing : findsOneWidget);
      }
    });
  });

  test('every release icon name of the sample screens resolves in both sets', () {
    for (final name in ['home', 'shopping_bag', 'favorite_border', 'person_outline', 'search', 'menu', 'notifications_none', 'fluent_home', 'fluent_home_filled']) {
      for (final set in ['material', 'fluent']) {
        expect(iconOf(name, iconSet: set), isNotNull, reason: '$name / $set');
      }
    }
    expect(kFluentIconMap.containsKey('fluent_home_filled'), isTrue);
  });
}
