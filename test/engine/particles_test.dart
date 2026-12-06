// `particles` (docs/QUICKCOMMERCE.md §2): deterministic layout, clamping, the Ticker lifecycle, reduce motion, no hit testing.
import 'package:appcanvas_app/engine/render/particles.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';

ParticleSet _set({String seed = 'hero', ParticleEffect effect = ParticleEffect.snow, int density = 30, double size = 6, double speed = 1, Color color = Colors.white}) =>
    ParticleSet(seed: seed, effect: effect, density: density, size: size, speed: speed, color: color);

void main() {
  group('generator (the designer canvas uses the same functions)', () {
    test('fnv1a32 over UTF-8 and mulberry32 match the JS reference vectors', () {
      expect(fnv1a32('snow'), 2223183858);
      expect(fnv1a32('hero-particles'), 2108872967);
      expect(fnv1a32(''), 2166136261);
      final r = Mulberry32(fnv1a32('hero-particles'));
      expect([for (var i = 0; i < 4; i++) r.next()], [closeTo(0.4406357680, 1e-9), closeTo(0.9400820895, 1e-9), closeTo(0.4503959313, 1e-9), closeTo(0.5170138846, 1e-9)]);
      final r2 = Mulberry32(12345);
      expect([for (var i = 0; i < 3; i++) r2.next()], [closeTo(0.9797282678, 1e-9), closeTo(0.3067522645, 1e-9), closeTo(0.4842054215, 1e-9)]);
    });
  });

  group('ParticleSet', () {
    test('at most `density` particles, density 5..80, size 2..24, speed 0.3..3', () {
      expect(_set(density: 30).count, 30);
      expect(_set(density: 1).count, 5);
      expect(_set(density: 5000).count, 80);
      expect(_set(density: -3).count, 5);
      expect(_set(size: 1000).baseSize, 24);
      expect(_set(size: 0).baseSize, 2);
      expect(_set(speed: 99).speed, 3);
      expect(_set(speed: 0).speed, 0.3);
      final big = _set(size: 24);
      expect(big.sz.every((s) => s >= 1 && s <= 24 * 1.4 + 1e-9), isTrue);
    });

    test('deterministic: the same node id gives the same layout, another id another one', () {
      final a = _set(seed: 'n1'), b = _set(seed: 'n1'), c = _set(seed: 'n2');
      expect(a.x0, b.x0);
      expect(a.phase, b.phase);
      expect(a, b);
      expect(a.x0, isNot(c.x0));
      expect(a, isNot(c));
      // the first x position of the first particle is the first generator output
      expect(a.x0[0], closeTo(Mulberry32(fnv1a32('n1')).next(), 1e-12));
    });

    test('the layout does not depend on the effect (same positions, different drawing)', () {
      expect(_set(effect: ParticleEffect.snow).x0, _set(effect: ParticleEffect.hearts).x0);
    });

    test('confetti uses a palette on white and hue steps around a chosen colour', () {
      final white = _set(effect: ParticleEffect.confetti);
      expect(white.colors.toSet().length, greaterThan(2));
      final red = _set(effect: ParticleEffect.confetti, color: const Color(0xFFE11D48));
      expect(red.colors.toSet().length, greaterThan(1));
      expect(_set(effect: ParticleEffect.snow, color: Colors.red).colors.toSet(), {Colors.red});
    });
  });

  group('particleAt', () {
    test('every effect stays near the box and is finite over time', () {
      for (final e in ParticleEffect.values) {
        final s = _set(effect: e, density: 80, size: 24, speed: 3);
        final pose = ParticlePose();
        for (final t in [0.0, 0.5, 3.0, 17.3, 1000.0]) {
          for (var i = 0; i < s.count; i++) {
            particleAt(s, i, t, 300, 120, pose);
            expect(pose.x.isFinite && pose.y.isFinite && pose.size.isFinite && pose.alpha.isFinite, isTrue, reason: '$e $t $i');
            expect(pose.y, inInclusiveRange(-60, 120 + 60), reason: '$e y');
            expect(pose.alpha, inInclusiveRange(0, 1.0001), reason: '$e alpha');
          }
        }
      }
    });

    test('snow falls (y grows), hearts and bubbles rise, sparkles stay in place', () {
      final pose = ParticlePose();
      double y(ParticleSet s, double t) {
        particleAt(s, 0, t, 300, 600, pose);
        return pose.y;
      }

      final snow = _set(effect: ParticleEffect.snow);
      expect(y(snow, 0.2), greaterThan(y(snow, 0.0)));
      for (final e in [ParticleEffect.hearts, ParticleEffect.bubbles]) {
        final s = _set(effect: e);
        expect(y(s, 0.2), lessThan(y(s, 0.0)), reason: '$e');
      }
      final sp = _set(effect: ParticleEffect.sparkle);
      expect(y(sp, 0.0), y(sp, 5.0));
    });
  });

  group('widget', () {
    Widget host(Widget child, {bool disableAnimations = false, bool tickerMode = true}) => MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: disableAnimations),
            child: TickerMode(enabled: tickerMode, child: SizedBox(width: 300, height: 200, child: child)),
          ),
        );

    testWidgets('paints at most `density` shapes and animates', (t) async {
      await t.pumpWidget(host(ParticleField(set: _set(density: 12))));
      final box = t.renderObject(find.descendant(of: find.byType(ParticleField), matching: find.byType(CustomPaint)).last);
      expect(box, paintsExactlyCountTimes(#drawCircle, 12));
      expect(t.binding.transientCallbackCount, greaterThan(0), reason: 'the ticker runs');
      await t.pump(const Duration(milliseconds: 500));
      expect(t.takeException(), isNull);
      for (final e in ParticleEffect.values) {
        await t.pumpWidget(host(ParticleField(key: ValueKey(e), set: _set(effect: e, density: 40))));
        await t.pump(const Duration(milliseconds: 700));
        expect(t.takeException(), isNull, reason: '$e');
      }
    });

    testWidgets('never paints outside its box (particles enter and leave through the edges)', (t) async {
      await t.pumpWidget(host(ParticleField(set: _set(density: 12))));
      expect(find.descendant(of: find.byType(ParticleField), matching: find.byType(ClipRect)), findsOneWidget);
    });

    testWidgets('never takes pointer events or semantics', (t) async {
      var taps = 0;
      await t.pumpWidget(MaterialApp(
        home: Stack(children: [
          Positioned.fill(child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => taps++)),
          Positioned.fill(child: ParticleField(set: _set(seed: 'x', density: 20))),
        ]),
      ));
      await t.tapAt(const Offset(100, 100));
      expect(taps, 1);
      expect(find.byType(IgnorePointer), findsWidgets);
      expect(find.descendant(of: find.byType(ParticleField), matching: find.byType(ExcludeSemantics)), findsOneWidget);
    });

    testWidgets('reduce motion: a static scatter, no ticker', (t) async {
      await t.pumpWidget(host(ParticleField(set: _set(density: 20)), disableAnimations: true));
      expect(t.binding.transientCallbackCount, 0);
      final box = t.renderObject(find.descendant(of: find.byType(ParticleField), matching: find.byType(CustomPaint)).last);
      expect(box, paintsExactlyCountTimes(#drawCircle, 20));
    });

    testWidgets('the ticker stops when its subtree is not visible (TickerMode off) and resumes', (t) async {
      await t.pumpWidget(host(ParticleField(set: _set()), tickerMode: false));
      expect(t.binding.transientCallbackCount, 0);
      await t.pumpWidget(host(ParticleField(set: _set())));
      expect(t.binding.transientCallbackCount, greaterThan(0));
    });

    testWidgets('disposing the field stops the ticker (no leaked frames)', (t) async {
      await t.pumpWidget(host(ParticleField(set: _set())));
      await t.pumpWidget(const MaterialApp(home: SizedBox()));
      expect(t.binding.transientCallbackCount, 0);
    });

    testWidgets('unbounded constraints fall back to a finite box instead of throwing', (t) async {
      await t.pumpWidget(MaterialApp(home: SingleChildScrollView(child: Column(children: [ParticleField(set: _set())]))));
      expect(t.takeException(), isNull);
      expect(t.getSize(find.byType(ParticleField)), const Size(800, 120));
    });
  });

  group('particles node', () {
    final stackNode = {
      'id': 'hdr',
      'type': 'stack',
      'style': {'height': 160, 'background': '#C2185B'},
      'children': [
        {'id': 'snow1', 'type': 'particles', 'props': {'effect': 'snow', 'density': 25}},
        {'id': 'tap', 'type': 'button', 'props': {'label': 'Go', 'action': {'type': 'back'}}, 'style': {'inset': {'top': 20, 'start': 20}}},
      ],
    };

    testWidgets('inside a Stack without a size it fills the stack and sits above the siblings declared before it', (t) async {
      await pumpNodes(t, [stackNode]);
      expect(t.getSize(find.byType(ParticleField)), const Size(390, 160));
      expect(t.takeException(), isNull);
      // 25 particles, drawn as circles
      final box = t.renderObject(find.descendant(of: find.byType(ParticleField), matching: find.byType(CustomPaint)).last);
      expect(box, paintsExactlyCountTimes(#drawCircle, 25));
    });

    testWidgets('props are clamped and bad values fall back; unknown effect = snow', (t) async {
      await pumpNodes(t, [
        {
          'id': 's',
          'type': 'stack',
          'style': {'height': 100},
          'children': [
            {'id': 'p', 'type': 'particles', 'props': {'effect': 'lasers', 'density': 9999, 'size': -4, 'speed': 'fast', 'color': 'not-a-color'}},
          ],
        }
      ]);
      expect(t.takeException(), isNull);
      final box = t.renderObject(find.descendant(of: find.byType(ParticleField), matching: find.byType(CustomPaint)).last);
      expect(box, paintsExactlyCountTimes(#drawCircle, 80));
    });

    testWidgets('outside a stack it still renders with a default 120 px height', (t) async {
      await pumpNodes(t, [
        {'id': 'p', 'type': 'particles'}
      ]);
      expect(t.takeException(), isNull);
      expect(t.getSize(find.byType(ParticleField)).height, 120);
    });

    testWidgets('an explicit size is honoured', (t) async {
      await pumpNodes(t, [
        {
          'id': 's',
          'type': 'stack',
          'children': [
            {'id': 'bg', 'type': 'column', 'style': {'height': 200}},
            {'id': 'p', 'type': 'particles', 'style': {'width': 100, 'height': 50}},
          ],
        }
      ]);
      expect(t.getSize(find.byType(ParticleField)), const Size(100, 50));
    });
  });
}
