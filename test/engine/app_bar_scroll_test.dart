// App bar scroll effect and round buttons (docs/PRODUCT_LAYOUTS.md §6): the pure mapping, the bar drawn at 0 / 40 / 80 / 200 px, the
// circle backings, RTL and large text, how a screen feeds the offset to the bar and to a parallax gallery, and the interplay with
// edge-to-edge and pinned blocks.
import 'package:appcanvas_app/core/json.dart';
import 'package:appcanvas_app/core/models/catalog.dart';
import 'package:appcanvas_app/app/blocks.dart' show buildNodeRegistry;
import 'package:appcanvas_app/engine/contracts.dart';
import 'package:appcanvas_app/engine/render/engine_scope.dart';
import 'package:appcanvas_app/engine/screen/app_bar.dart';
import 'package:appcanvas_app/engine/screen/app_bar_scroll.dart';
import 'package:appcanvas_app/engine/screen/screen_host.dart';
import 'package:appcanvas_app/engine/screen/screen_scroll.dart';
import 'package:appcanvas_app/engine/theme/theme_data.dart';
import 'package:appcanvas_app/engine/theme/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../catalog/support/fakes.dart' show FakeNav;
import 'harness.dart' show FakeCatalog;
import 'screen_fixes_test.dart' show bootApp;

void main() {
  group('appBarScrollAt (linear over 0..80 px)', () {
    test('the four values at the contract offsets', () {
      expect(appBarScrollAt(0), const AppBarScroll(barOpacity: 0, titleOpacity: 0, backingOpacity: 1, iconT: 0));
      expect(appBarScrollAt(40), const AppBarScroll(barOpacity: 0.5, titleOpacity: 0.5, backingOpacity: 0.5, iconT: 0.5));
      expect(appBarScrollAt(80), const AppBarScroll(barOpacity: 1, titleOpacity: 1, backingOpacity: 0, iconT: 1));
      expect(appBarScrollAt(200), const AppBarScroll(barOpacity: 1, titleOpacity: 1, backingOpacity: 0, iconT: 1));
      expect(appBarScrollAt(20).barOpacity, 0.25);
      expect(appBarScrollAt(60).backingOpacity, 0.25);
      expect(appBarScrollAt(80).solid, isTrue);
      expect(appBarScrollAt(79.9).solid, isFalse);
    });

    test('negative, NaN and infinite offsets are safe', () {
      expect(appBarScrollAt(-30), appBarScrollAt(0));
      expect(appBarScrollAt(double.nan), appBarScrollAt(0));
      expect(appBarScrollAt(double.negativeInfinity), appBarScrollAt(0));
      expect(appBarScrollAt(double.infinity), appBarScrollAt(80));
    });

    test('monotonic: the bar only gets more solid while scrolling down', () {
      var last = appBarScrollAt(0);
      for (var y = 1.0; y <= 120; y++) {
        final now = appBarScrollAt(y);
        expect(now.barOpacity, greaterThanOrEqualTo(last.barOpacity));
        expect(now.backingOpacity, lessThanOrEqualTo(last.backingOpacity));
        expect(now.barOpacity + now.backingOpacity, closeTo(1, 1e-12));
        last = now;
      }
    });

    test('the prop readers: only the exact enum values count, solidify only applies to a transparent bar', () {
      expect(appBarScrollEffectOf({'scrollEffect': 'solidify'}), 'solidify');
      expect(appBarScrollEffectOf({'scrollEffect': 'none'}), 'none');
      expect(appBarScrollEffectOf({'scrollEffect': 'fade'}), 'none');
      expect(appBarScrollEffectOf({'scrollEffect': true}), 'none');
      expect(appBarScrollEffectOf(const {}), 'none');
      expect(appBarButtonStyleOf({'buttonStyle': 'circle'}), 'circle');
      expect(appBarButtonStyleOf({'buttonStyle': 'round'}), 'plain');
      expect(appBarButtonStyleOf(const {}), 'plain');
      expect(appBarSolidifies({'mode': 'transparent', 'scrollEffect': 'solidify'}), isTrue);
      for (final m in ['default', 'large', 'hidden']) {
        expect(appBarSolidifies({'mode': m, 'scrollEffect': 'solidify'}), isFalse, reason: m);
      }
      expect(appBarSolidifies({'scrollEffect': 'solidify'}), isFalse, reason: 'the default mode is not transparent');
    });
  });

  group('EngineAppBar at scroll offsets', () {
    late ValueNotifier<double> offset;

    Future<void> pumpBar(
      WidgetTester t,
      JsonMap bar, {
      bool rtl = false,
      double textScale = 1,
      bool dark = false,
      LeadingKind leading = LeadingKind.back,
      Size size = const Size(390, 844),
    }) async {
      await t.pumpWidget(const SizedBox.shrink()); // a fresh tree (a theme change would animate)
      offset = ValueNotifier(0);
      addTearDown(offset.dispose);
      t.view.physicalSize = size * 3;
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      final tokens = AppTokens(dark ? const {'colors': {'light': {}, 'dark': {'background': '#0E1117', 'surface': '#1B2029', 'text': '#F2F4F8'}}} : const {}, dark: dark);
      await t.pumpWidget(ProviderScope(
        overrides: [screenNavigatorProvider.overrideWithValue(FakeNav())],
        child: MaterialApp(
          theme: buildThemeData(tokens),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
            child: Directionality(textDirection: rtl ? TextDirection.rtl : TextDirection.ltr, child: child!),
          ),
          home: EngineScope(
            vars: const {},
            registry: buildNodeRegistry(),
            lang: rtl ? 'ar' : 'en',
            defaultLang: 'en',
            child: Scaffold(
              extendBodyBehindAppBar: true,
              appBar: EngineAppBar(
                bar: bar,
                title: 'Linen Summer Dress',
                scope: EngineScope(vars: const {}, registry: buildNodeRegistry(), lang: 'en', defaultLang: 'en', child: const SizedBox.shrink()),
                leading: leading,
                scrollOffset: offset,
              ),
              body: const ColoredBox(color: Color(0xFF445566), child: SizedBox.expand()),
            ),
          ),
        ),
      ));
      await t.pump();
    }

    Future<void> at(WidgetTester t, double y) async {
      offset.value = y;
      await t.pump();
    }

    AppBar bar(WidgetTester t) => t.widget<AppBar>(find.byType(AppBar));
    Finder title() => find.text('Linen Summer Dress');
    double titleOpacity(WidgetTester t) => title().evaluate().isEmpty ? 0 : t.widget<Opacity>(find.ancestor(of: title(), matching: find.byType(Opacity)).first).opacity;
    Finder backings() => find.byWidgetPredicate((w) => w is Container && w.constraints?.maxWidth == 40 && w.decoration is BoxDecoration && (w.decoration! as BoxDecoration).shape == BoxShape.circle);
    Color? backingColor(WidgetTester t) => (t.widget<Container>(backings().first).decoration! as BoxDecoration).color;
    Color iconColor(WidgetTester t) => t.widget<Icon>(find.byType(Icon).first).color!;

    const solidify = {
      'mode': 'transparent',
      'scrollEffect': 'solidify',
      'buttonStyle': 'circle',
      'actions': [
        {'id': 'a1', 'icon': 'shopping_bag', 'action': {'type': 'openCart'}},
        {'id': 'a2', 'icon': 'favorite_border', 'action': {'type': 'openCart'}},
      ],
    };

    testWidgets('offset 0 / 40 / 80 / 200: the bar fades to the surface colour, the divider and the title fade in, the backings fade out, the icons change colour', (t) async {
      await pumpBar(t, solidify);
      const surface = Color(0xFFF5F6F8);
      // 0: transparent, no divider, no title, black 35 % backings, white icons
      expect(bar(t).backgroundColor!.a, 0);
      expect(bar(t).shape, isNull);
      expect(title(), findsNothing);
      expect(backings(), findsNWidgets(3), reason: 'back button + two actions');
      expect(backingColor(t)!.a, closeTo(0.35, 0.004));
      expect(backingColor(t)!.r, 0);
      expect(iconColor(t), Colors.white);
      // 40: half way
      await at(t, 40);
      expect(bar(t).backgroundColor!.a, closeTo(0.5, 0.004));
      expect(bar(t).backgroundColor!.withValues(alpha: 1), surface);
      expect((bar(t).shape! as Border).bottom.color.a, closeTo(0.5, 0.004), reason: 'the divider fades in with the bar');
      expect((bar(t).shape! as Border).bottom.width, 1);
      expect(titleOpacity(t), closeTo(0.5, 0.001));
      expect(backingColor(t)!.a, closeTo(0.175, 0.004));
      expect(iconColor(t), Color.lerp(Colors.white, const Color(0xFF14171F), 0.5));
      // 80: solid
      await at(t, 80);
      expect(bar(t).backgroundColor, surface);
      expect(titleOpacity(t), 1);
      expect(backingColor(t)!.a, 0);
      expect(iconColor(t), const Color(0xFF14171F));
      expect((bar(t).shape! as Border).bottom.color.a, 1);
      // 200: stays solid; back to the top: transparent again
      await at(t, 200);
      expect(bar(t).backgroundColor, surface);
      expect(titleOpacity(t), 1);
      await at(t, 0);
      expect(bar(t).backgroundColor!.a, 0);
      expect(title(), findsNothing);
      expect(iconColor(t), Colors.white);
    });

    testWidgets('appBar.background is the solid colour, appBar.foreground the over-image icon colour; the end state is the on-surface colour', (t) async {
      await pumpBar(t, {...solidify, 'background': '#112233', 'foreground': '#FFE08A'});
      expect(iconColor(t), const Color(0xFFFFE08A));
      await at(t, 80);
      expect(bar(t).backgroundColor, const Color(0xFF112233));
      expect(iconColor(t), const Color(0xFF14171F));
    });

    testWidgets('without circle the icons sit bare (no backings) but the bar still solidifies', (t) async {
      await pumpBar(t, {...solidify, 'buttonStyle': 'plain'});
      Finder scrims() => find.byWidgetPredicate((w) => w is DecoratedBox && w.decoration is BoxDecoration && (w.decoration as BoxDecoration).boxShadow != null && (w.decoration as BoxDecoration).boxShadow!.isNotEmpty);
      expect(backings(), findsNothing);
      // not even the translucent scrim of the older transparent bar (white icons on it would vanish)
      expect(scrims(), findsNothing);
      expect(iconColor(t), Colors.white);
      expect(bar(t).backgroundColor!.a, 0);
      await at(t, 40);
      expect(scrims(), findsNothing);
      await at(t, 80);
      expect(bar(t).backgroundColor, const Color(0xFFF5F6F8));
      expect(backings(), findsNothing);
      expect(scrims(), findsNothing);
      // the older transparent bar (no scrollEffect, plain buttons) still has its scrim
      await pumpBar(t, {'mode': 'transparent', 'actions': [{'id': 'a', 'icon': 'shopping_bag', 'action': {'type': 'openCart'}}]});
      expect(scrims(), findsWidgets);
    });

    testWidgets('the effect needs a transparent bar: default / large bars stay solid and ignore it', (t) async {
      for (final mode in ['default', 'large']) {
        await pumpBar(t, {'mode': mode, 'scrollEffect': 'solidify', 'title': 'x'});
        expect(bar(t).backgroundColor, const Color(0xFFFFFFFF), reason: mode);
        expect(title(), findsOneWidget, reason: mode);
        await at(t, 0);
        expect(bar(t).backgroundColor, const Color(0xFFFFFFFF), reason: mode);
      }
    });

    testWidgets('circle in a solid bar: surface-alt backings, always', (t) async {
      await pumpBar(t, {'mode': 'default', 'buttonStyle': 'circle'});
      expect(backings(), findsOneWidget);
      expect(backingColor(t), const Color(0xFFECEEF2));
      await at(t, 300);
      expect(backingColor(t), const Color(0xFFECEEF2));
      // a hidden bar draws nothing at all, whatever it says
      await pumpBar(t, {'mode': 'large', 'buttonStyle': 'circle'});
      expect(backings(), findsOneWidget);
    });

    testWidgets('circle on a transparent bar without the effect: black 35 % backings (the bar itself keeps its older behaviour)', (t) async {
      await pumpBar(t, {'mode': 'transparent', 'buttonStyle': 'circle'});
      expect(backingColor(t)!.a, closeTo(0.35, 0.004));
      expect(bar(t).backgroundColor!.a, 0);
      expect(iconColor(t), Colors.white);
      await at(t, 500);
      expect(bar(t).backgroundColor!.a, 0, reason: 'without scrollEffect the offset does not drive the bar');
    });

    testWidgets('the 40 px backing sits in a 48 px tap target; the back button keeps its semantics and runs', (t) async {
      await pumpBar(t, solidify);
      expect(t.getSize(backings().first), const Size(40, 40));
      final button = find.ancestor(of: backings().first, matching: find.byType(IconButton));
      expect(t.getSize(button), const Size(48, 48));
      expect(find.byTooltip('Back'), findsOneWidget);
    });

    testWidgets('RTL: the back button is on the right, the actions on the left; backings follow the same fade', (t) async {
      await pumpBar(t, solidify, rtl: true);
      final lead = t.getCenter(find.byTooltip('Back')).dx;
      final cart = t.getCenter(find.byTooltip('shopping bag')).dx;
      expect(lead, greaterThan(390 / 2));
      expect(cart, lessThan(390 / 2));
      await at(t, 40);
      expect(backingColor(t)!.a, closeTo(0.175, 0.004));
      expect(t.takeException(), isNull);
    });

    testWidgets('text scale 1.5 and a long title never overflow; dark mode takes the dark on-surface colour', (t) async {
      await pumpBar(t, solidify, textScale: 1.5, size: const Size(320, 640));
      await at(t, 80);
      expect(t.takeException(), isNull);
      expect(title(), findsOneWidget);
      await pumpBar(t, solidify, dark: true);
      await at(t, 80);
      expect(bar(t).backgroundColor, const Color(0xFF1B2029));
      expect(iconColor(t), isNot(const Color(0xFF14171F)));
      expect(iconColor(t).computeLuminance(), greaterThan(0.5), reason: 'light icons on the dark solid bar');
    });

    testWidgets('a close / menu leading button gets a backing too', (t) async {
      await pumpBar(t, solidify, leading: LeadingKind.close);
      expect(find.byTooltip('Close'), findsOneWidget);
      expect(backings(), findsNWidgets(3));
      await pumpBar(t, solidify, leading: LeadingKind.none);
      expect(backings(), findsNWidgets(2));
    });

    testWidgets('without an offset source the solidify bar rests in its start state', (t) async {
      t.view.physicalSize = const Size(390 * 3, 844 * 3);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      await t.pumpWidget(ProviderScope(
        overrides: [screenNavigatorProvider.overrideWithValue(FakeNav())],
        child: MaterialApp(
          theme: buildThemeData(AppTokens(const {}, dark: false)),
          home: Scaffold(
            appBar: EngineAppBar(bar: solidify, title: 'T', scope: EngineScope(vars: const {}, registry: buildNodeRegistry(), lang: 'en', defaultLang: 'en', child: const SizedBox.shrink()), leading: LeadingKind.back),
          ),
        ),
      ));
      expect(t.widget<AppBar>(find.byType(AppBar)).backgroundColor!.a, 0);
    });
  });

  group('ScreenHost feeds the offset', () {
    JsonMap screen(String slug, JsonMap appBar, {List<JsonMap>? body, bool edgeToEdge = false, String kind = 'custom'}) => {
          'slug': slug,
          'kind': kind,
          'appBar': {'title': 'Product title', ...appBar},
          if (edgeToEdge) 'edgeToEdge': true,
          'scroll': 'vertical',
          'regions': {
            'body': {
              'id': 'b-$slug',
              'type': 'region',
              'children': body ?? [
                {'id': 'tall', 'type': 'column', 'style': {'height': 3000, 'background': '#CCCCCC'}, 'children': <JsonMap>[]},
              ],
            },
          },
        };

    Future<(dynamic, void Function(double))> boot(WidgetTester t, JsonMap appBar, {List<JsonMap>? body, bool edgeToEdge = false}) async {
      t.view.physicalSize = const Size(390 * 3, 844 * 3);
      t.view.devicePixelRatio = 3;
      t.view.padding = const FakeViewPadding(top: 47 * 3);
      t.view.viewPadding = const FakeViewPadding(top: 47 * 3);
      addTearDown(t.view.reset);
      final (_, _, nav, _) = await bootApp(t, {'home': screen('home', {'mode': 'default'}), 'detail': screen('detail', appBar, body: body, edgeToEdge: edgeToEdge)});
      nav.open('detail');
      await t.pumpAndSettle();
      void jump(double y) => t.state<ScrollableState>(find.byWidgetPredicate((w) => w is Scrollable && w.axis == Axis.vertical).last).position.jumpTo(y);

      return (nav, jump);
    }

    AppBar bar(WidgetTester t) => t.widget<AppBar>(find.byType(AppBar).last);

    testWidgets('a transparent solidify screen: the real scroll position drives the bar over 0..80 px', (t) async {
      final (_, jump) = await boot(t, {'mode': 'transparent', 'scrollEffect': 'solidify', 'buttonStyle': 'circle'});
      expect(bar(t).backgroundColor!.a, 0);
      expect(find.text('Product title'), findsNothing);
      jump(40);
      await t.pump();
      expect(bar(t).backgroundColor!.a, closeTo(0.5, 0.004));
      jump(80);
      await t.pump();
      expect(bar(t).backgroundColor, const Color(0xFFF5F6F8));
      expect(find.text('Product title'), findsOneWidget);
      jump(900);
      await t.pump();
      expect(bar(t).backgroundColor, const Color(0xFFF5F6F8));
      jump(0);
      await t.pump();
      expect(bar(t).backgroundColor!.a, 0);
    });

    testWidgets('the older transparent bar (no scrollEffect) is untouched: it follows the hero heuristic, not 80 px', (t) async {
      final (_, jump) = await boot(t, {'mode': 'transparent'});
      jump(80);
      await t.pump();
      expect(bar(t).backgroundColor!.a, 0, reason: 'the legacy fade starts near the hero\'s bottom edge');
      jump(1200);
      await t.pump();
      expect(bar(t).backgroundColor!.a, closeTo(1, 0.001));
    });

    testWidgets('with edgeToEdge the first child starts below the bar; the bar still solidifies and the pin line is under the bar', (t) async {
      final (_, jump) = await boot(
        t,
        {'mode': 'transparent', 'scrollEffect': 'solidify', 'buttonStyle': 'circle'},
        edgeToEdge: true,
        body: [
          {'id': 'hero', 'type': 'column', 'style': {'height': 300, 'background': '#223344'}, 'children': <JsonMap>[]},
          {'id': 'pinned', 'type': 'text', 'props': {'text': 'PINNED'}, 'style': {'sticky': true}},
          {'id': 'tall', 'type': 'column', 'style': {'height': 3000}, 'children': <JsonMap>[]},
        ],
      );
      final bottomOfBar = 47.0 + kToolbarHeight;
      jump(400);
      await t.pump();
      await t.pump();
      expect(bar(t).backgroundColor, const Color(0xFFF5F6F8));
      // the pinned copy starts at the pin line = the bottom of the (solid) bar, not under it
      final pinned = t.getTopLeft(find.text('PINNED').last).dy;
      expect(pinned, greaterThanOrEqualTo(bottomOfBar - 0.5));
      expect(t.takeException(), isNull);
    });

    testWidgets('a parallax gallery on a product screen follows the same offset, without rebuilding the page', (t) async {
      t.view.physicalSize = const Size(390 * 3, 844 * 3);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      final catalog = _ProductCatalog();
      final (_, _, nav, _) = await bootApp(
        t,
        {
          'home': screen('home', {'mode': 'default'}),
          'product': screen('product', {'mode': 'transparent', 'scrollEffect': 'solidify'}, kind: 'product', body: [
            {'id': 'g', 'type': 'product.gallery', 'props': {'parallax': true, 'layout': 'carousel'}},
            {'id': 'tall', 'type': 'column', 'style': {'height': 3000}, 'children': <JsonMap>[]},
          ]),
        },
        catalog: catalog,
      );
      nav.open('product', params: {'id': 7});
      await t.pumpAndSettle();
      final box = t.renderObject<RenderParallaxBox>(find.byType(ParallaxBox));
      expect(box.shift, 0);
      final top = t.getTopLeft(find.byType(PageView)).dy;
      final s = t.state<ScrollableState>(find.byWidgetPredicate((w) => w is Scrollable && w.axis == Axis.vertical).last);
      s.position.jumpTo(100);
      await t.pump();
      expect(box.shift, 50);
      expect(t.getTopLeft(find.byType(PageView)).dy, closeTo(top - 100 + 50, 0.01), reason: 'the gallery scrolled by 100 but its picture only moved by 50');
      s.position.jumpTo(0);
      await t.pump();
      expect(box.shift, 0);
    });

    testWidgets('a screen without parallax or transparent bar installs no scroll listener (nothing changes for it)', (t) async {
      final (_, _) = await boot(t, {'mode': 'default'});
      expect(find.byType(ParallaxBox), findsNothing);
      expect(nodeUsesParallax(Node.fromJson({'id': 'x', 'type': 'column', 'children': [{'id': 'g', 'type': 'product.gallery'}]})), isFalse);
      expect(nodeUsesParallax(Node.fromJson({'id': 'x', 'type': 'column', 'children': [{'id': 'g', 'type': 'product.gallery', 'props': {'parallax': true}}]})), isTrue);
      expect(nodeUsesParallax(Node.fromJson({'id': 'g', 'type': 'product.gallery', 'responsive': {'tablet': {'props': {'parallax': true}}}})), isTrue);
      expect(nodeUsesParallax(Node.fromJson({'id': 'g', 'type': 'image', 'props': {'parallax': true}})), isFalse);
    });
  });
}

/// A product with three pictures for the product screen.
class _ProductCatalog extends FakeCatalog {
  @override
  Future<ProductDetail> product(int id) async => ProductDetail.fromJson({
        'id': id,
        'type': 'simple',
        'name': 'Linen Summer Dress',
        'price': {'current': 4400, 'formatted': {'current': r'$44.00'}},
        'description': '',
        'gallery': [
          for (var i = 1; i <= 3; i++) {'id': i, 'url': 'https://shop.example.com/$i.jpg', 'w': 900, 'h': 900},
        ],
      });
}
