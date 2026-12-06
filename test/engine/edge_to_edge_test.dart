// `screen.edgeToEdge` (docs/QUICKCOMMERCE.md §7): the body runs under the status bar, the first body child's content is pushed
// down by the MediaQuery top padding, status bar icons follow the header behind them.
import 'package:appcanvas_app/core/json.dart';
import 'package:appcanvas_app/engine/contracts.dart';
import 'package:appcanvas_app/engine/release/release.dart';
import 'package:appcanvas_app/engine/screen/screen_host.dart';
import 'package:appcanvas_app/engine/theme/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart' show kTheme;
import 'screen_fixes_test.dart' show bootApp;

const double _status = 47;

JsonMap header({Object? background = '#C2185B', JsonMap style = const {}}) => {
      'id': 'hdr',
      'type': 'column',
      'style': {'background': background, 'padding': 16, ...style},
      'children': [
        {'id': 'ht', 'type': 'text', 'props': {'text': 'Header'}},
      ],
    };

JsonMap screenOf({required String mode, Object? edgeToEdge, Object? screenBackground, Object? background = '#C2185B', JsonMap headerStyle = const {}, String scroll = 'vertical', List<JsonMap>? body}) => {
      'slug': 'home',
      'kind': 'home',
      'appBar': {'mode': mode, 'title': 'Home'},
      'edgeToEdge': ?edgeToEdge,
      'background': ?screenBackground,
      'scroll': scroll,
      'regions': {
        'body': {
          'id': 'body',
          'type': 'region',
          'children': body ??
              [
                header(background: background, style: headerStyle),
                {'id': 'rest', 'type': 'text', 'props': {'text': 'Rest'}},
              ],
        },
      },
    };

Future<void> boot(WidgetTester t, JsonMap screen) async {
  t.view.physicalSize = const Size(390 * 3, 844 * 3);
  t.view.devicePixelRatio = 3;
  t.view.padding = const FakeViewPadding(top: _status * 3);
  t.view.viewPadding = const FakeViewPadding(top: _status * 3);
  addTearDown(t.view.reset);
  await bootApp(t, {'home': screen});
}

Rect headerBox(WidgetTester t) => t.getRect(find.ancestor(of: find.text('Header'), matching: find.byType(DecoratedBox)).first);
double headerText(WidgetTester t) => t.getTopLeft(find.text('Header')).dy;

SystemUiOverlayStyle? overlayOf(WidgetTester t) {
  final regions = t.widgetList<AnnotatedRegion<SystemUiOverlayStyle>>(find.byType(AnnotatedRegion<SystemUiOverlayStyle>));
  return regions.isEmpty ? null : regions.first.value;
}

void main() {
  group('hidden app bar', () {
    testWidgets('without the flag the body stays below the status bar (as before)', (t) async {
      await boot(t, screenOf(mode: 'hidden'));
      expect(headerBox(t).top, _status);
      expect(headerText(t), _status + 16);
    });

    testWidgets('a non-boolean value is not the flag', (t) async {
      await boot(t, screenOf(mode: 'hidden', edgeToEdge: 'yes'));
      expect(headerBox(t).top, _status);
    });

    testWidgets('edgeToEdge: the first child paints to the top edge and its content starts below the status bar', (t) async {
      await boot(t, screenOf(mode: 'hidden', edgeToEdge: true));
      expect(headerBox(t).top, 0);
      expect(headerText(t), _status + 16);
      final before = headerBox(t).height;
      expect(before, closeTo(_status + 16 + 16 + t.getSize(find.text('Header')).height, 0.6));
      // the next child follows the header, nothing else moves
      expect(t.getTopLeft(find.text('Rest')).dy, closeTo(headerBox(t).bottom, 0.6));
    });

    testWidgets('the push adds to the header padding of every side shape (token, sides, none) and keeps start / end', (t) async {
      await boot(t, screenOf(mode: 'hidden', edgeToEdge: true, headerStyle: {'padding': {'start': 24, 'top': 4, 'bottom': 8, 'end': 10}}));
      expect(headerBox(t).top, 0);
      expect(headerText(t), _status + 4);
      expect(t.getTopLeft(find.text('Header')).dx, 24);
      await boot(t, screenOf(mode: 'hidden', edgeToEdge: true, headerStyle: {'padding': null}));
      expect(headerBox(t).top, 0);
      expect(headerText(t), _status);
    });

    testWidgets('a screen that does not scroll behaves the same', (t) async {
      await boot(t, screenOf(mode: 'hidden', edgeToEdge: true, scroll: 'none'));
      expect(headerBox(t).top, 0);
      expect(headerText(t), _status + 16);
    });

    testWidgets('status bar icons follow the header behind them: light on a dark one, dark on a light one, first gradient stop', (t) async {
      await boot(t, screenOf(mode: 'hidden', edgeToEdge: true));
      expect(overlayOf(t)!.statusBarIconBrightness, Brightness.light);
      await boot(t, screenOf(mode: 'hidden', edgeToEdge: true, background: '#FFE08A'));
      expect(overlayOf(t)!.statusBarIconBrightness, Brightness.dark);
      await boot(t, screenOf(mode: 'hidden', edgeToEdge: true, background: {'gradient': {'type': 'linear', 'angle': 180, 'stops': [{'at': 0, 'color': '#0B1D3A'}, {'at': 1, 'color': '#FFFFFF'}]}}));
      expect(overlayOf(t)!.statusBarIconBrightness, Brightness.light);
      // a header without a colour (an image, nothing): the theme background decides (white -> dark icons)
      await boot(t, screenOf(mode: 'hidden', edgeToEdge: true, background: null));
      expect(overlayOf(t)!.statusBarIconBrightness, Brightness.dark);
    });

    testWidgets('once the header has scrolled away the icons follow the page (dark icons on the white page)', (t) async {
      await boot(t, screenOf(mode: 'hidden', edgeToEdge: true, body: [
        header(),
        {'id': 'tall', 'type': 'column', 'style': {'height': 2000}},
      ]));
      expect(overlayOf(t)!.statusBarIconBrightness, Brightness.light);
      await t.drag(find.byType(CustomScrollView), const Offset(0, -45));
      await t.pump();
      expect(overlayOf(t)!.statusBarIconBrightness, Brightness.light, reason: 'the header is still behind the status bar');
      await t.drag(find.byType(CustomScrollView), const Offset(0, -400));
      await t.pump();
      expect(overlayOf(t)!.statusBarIconBrightness, Brightness.dark);
      await t.drag(find.byType(CustomScrollView), const Offset(0, 900));
      await t.pump();
      expect(overlayOf(t)!.statusBarIconBrightness, Brightness.light, reason: 'back at the top');
    });

    group('status strip', () {
      final tall = [header(), {'id': 'tall', 'type': 'column', 'style': {'height': 2000, 'background': '#EEEEEE'}}];
      Finder strip() => find.byKey(const ValueKey('edgeToEdge.statusStrip'));
      double opacity(WidgetTester t) => t.widget<AnimatedOpacity>(strip()).opacity;
      Color stripColor(WidgetTester t) => t.widget<ColoredBox>(find.descendant(of: strip(), matching: find.byType(ColoredBox))).color;

      testWidgets('absent at scroll 0 (the header is still under the status bar), a status-bar-high strip once it scrolled away, gone again at the top', (t) async {
        await boot(t, screenOf(mode: 'hidden', edgeToEdge: true, body: tall));
        expect(strip(), findsOneWidget);
        expect(opacity(t), 0);
        final before = headerBox(t);
        await t.drag(find.byType(CustomScrollView), const Offset(0, -45));
        await t.pump(const Duration(milliseconds: 200));
        expect(opacity(t), 0, reason: 'still behind the header');
        await t.drag(find.byType(CustomScrollView), const Offset(0, -400));
        await t.pump(const Duration(milliseconds: 200));
        expect(opacity(t), 1);
        expect(t.getRect(find.descendant(of: strip(), matching: find.byType(ColoredBox)).first), const Rect.fromLTWH(0, 0, 390, _status));
        expect(stripColor(t), const Color(0xFFFFFFFF), reason: 'the page colour');
        await t.drag(find.byType(CustomScrollView), const Offset(0, 1000));
        await t.pumpAndSettle(); // (the overscroll stretch settles)
        expect(opacity(t), 0);
        expect(headerBox(t), before, reason: 'no layout change');
      });

      testWidgets('cross-fades in about 120 ms and takes no taps', (t) async {
        await boot(t, screenOf(mode: 'hidden', edgeToEdge: true, body: tall));
        await t.drag(find.byType(CustomScrollView), const Offset(0, -500));
        await t.pump();
        await t.pump(const Duration(milliseconds: 60));
        final mid = t.widget<FadeTransition>(find.descendant(of: strip(), matching: find.byType(FadeTransition)).first).opacity.value;
        expect(mid, inExclusiveRange(0, 1));
        await t.pump(const Duration(milliseconds: 100));
        expect(t.widget<FadeTransition>(find.descendant(of: strip(), matching: find.byType(FadeTransition)).first).opacity.value, 1);
        expect(find.descendant(of: strip(), matching: find.byType(IgnorePointer)).evaluate().isNotEmpty || find.ancestor(of: strip(), matching: find.byType(IgnorePointer)).evaluate().isNotEmpty, isTrue);
      });

      testWidgets('uses the screen background colour (dark mode aware) and the icons follow it', (t) async {
        await boot(t, screenOf(mode: 'hidden', edgeToEdge: true, screenBackground: '#101820', body: tall));
        await t.drag(find.byType(CustomScrollView), const Offset(0, -500));
        await t.pump(const Duration(milliseconds: 200));
        expect(stripColor(t), const Color(0xFF101820));
        expect(overlayOf(t)!.statusBarIconBrightness, Brightness.light);
      });

      testWidgets('no strip without the flag, and none with a visible app bar', (t) async {
        for (final screen in [
          screenOf(mode: 'hidden', body: tall),
          screenOf(mode: 'hidden', edgeToEdge: false, body: tall),
          screenOf(mode: 'default', edgeToEdge: true, body: tall),
          screenOf(mode: 'large', edgeToEdge: true, body: tall),
          screenOf(mode: 'transparent', edgeToEdge: true, body: tall),
        ]) {
          await boot(t, screen);
          await t.drag(find.byType(CustomScrollView), const Offset(0, -500));
          await t.pump(const Duration(milliseconds: 200));
          expect(strip(), findsNothing, reason: '${screen['appBar']} ${screen['edgeToEdge']}');
        }
      });

      testWidgets('no status bar inset (nothing to cover): no strip widget', (t) async {
        t.view.physicalSize = const Size(390 * 3, 844 * 3);
        t.view.devicePixelRatio = 3;
        addTearDown(t.view.reset);
        await bootApp(t, {'home': screenOf(mode: 'hidden', edgeToEdge: true, body: tall)});
        expect(strip(), findsNothing);
      });
    });

    testWidgets('an empty body does not break', (t) async {
      await boot(t, screenOf(mode: 'hidden', edgeToEdge: true, body: const []));
      expect(t.takeException(), isNull);
    });
  });

  group('other app bar modes', () {
    testWidgets('an opaque app bar covers the status bar: edgeToEdge changes nothing', (t) async {
      await boot(t, screenOf(mode: 'default'));
      final plain = (headerBox(t).top, headerText(t));
      await boot(t, screenOf(mode: 'default', edgeToEdge: true));
      expect((headerBox(t).top, headerText(t)), plain);
      expect(plain.$1, _status + kToolbarHeight);
    });

    testWidgets('transparent app bar: the header runs under it and its content starts below the bar (status bar + toolbar)', (t) async {
      await boot(t, screenOf(mode: 'transparent', edgeToEdge: true));
      expect(headerBox(t).top, 0);
      expect(headerText(t), _status + kToolbarHeight + 16);
    });

    testWidgets('transparent app bar, no flag: unchanged (the hero already starts at the top)', (t) async {
      await boot(t, screenOf(mode: 'transparent'));
      expect(headerBox(t).top, 0);
      expect(headerText(t), 16);
    });
  });

  group('helpers', () {
    final tokens = AppTokens(kTheme, dark: false);
    final node = Node.fromJson(header(style: {'padding': r'$md'}));

    test('withTopInset adds to the padding (tokens resolved), keeps everything else and is cached per node + inset', () {
      final out = withTopInset(node, 47, tokens);
      expect(out.id, 'hdr');
      expect(out.style['background'], '#C2185B');
      expect(out.style['padding'], {'top': 63.0, 'start': 16.0, 'end': 16.0, 'bottom': 16.0});
      expect(identical(withTopInset(node, 47, tokens), out), isTrue);
      expect(identical(withTopInset(node, 60, tokens), out), isFalse);
      expect(node.style['padding'], r'$md', reason: 'the original node is untouched');
    });

    test('the tablet override of the padding gets the push too', () {
      final n = Node.fromJson({
        ...header(),
        'responsive': {'tablet': {'style': {'padding': 40}}},
      });
      final out = withTopInset(n, 20, tokens);
      expect(asMap(asMap(asMap(out.responsive)['tablet'])['style'])['padding'], {'top': 60.0, 'start': 40.0, 'end': 40.0, 'bottom': 40.0});
    });

    test('edgeToEdgeBackdrop: colour, first gradient stop, tokens; null for images and nothing', () {
      Color? of(Object? bg) => edgeToEdgeBackdrop(Node.fromJson({'id': 'x', 'type': 'column', 'style': {'background': bg}}), tokens);
      expect(of('#112233'), const Color(0xFF112233));
      expect(of(r'$primary'), tokens.primary);
      expect(of({'gradient': {'type': 'linear', 'angle': 90, 'stops': [{'at': 0, 'color': '#FF0000'}, {'at': 1, 'color': '#0000FF'}]}}), const Color(0xFFFF0000));
      expect(of({'image': {'url': 'https://shop.example.com/a.jpg'}}), isNull);
      expect(of(null), isNull);
      expect(edgeToEdgeBackdrop(null, tokens), isNull);
      expect(statusBarStyleOver(const Color(0xFF000000)).statusBarIconBrightness, Brightness.light);
      expect(statusBarStyleOver(const Color(0xFFFFFFFF)).statusBarIconBrightness, Brightness.dark);
    });

    test('ScreenDef.edgeToEdge is true only for the boolean true', () {
      ScreenDef def(Object? v) => ScreenDef.fromJson({'slug': 's', 'kind': 'custom', 'edgeToEdge': v, 'regions': {'body': {'id': 'b', 'type': 'region'}}});
      expect(def(true).edgeToEdge, isTrue);
      for (final v in [false, null, 'true', 1, {}]) {
        expect(def(v).edgeToEdge, isFalse, reason: '$v');
      }
    });
  });
}
