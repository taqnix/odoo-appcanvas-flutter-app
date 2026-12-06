// `particles` (docs/QUICKCOMMERCE.md §2): falling snow, confetti, sparkles, hearts, bubbles over a banner or header.
//
// * Deterministic: the layout of every particle comes from a seeded generator, `seed = fnv1a32(node id)` and
//   mulberry32 (both 32-bit, trivially portable: the designer canvas uses the same functions, so both look alike).
//   Per particle the generator is drawn in this fixed order: x0, phase, speed, size, sway amplitude, sway frequency, rotation
//   phase, rotation speed, colour index. The order does not depend on the effect.
// * At most `density` particles (5..80), size 2..24 px, speed 0.3..3, simple shapes only (no assets).
// * One Ticker drives a ValueNotifier the painter listens to (no widget rebuilds); the painter allocates nothing per frame
//   except what the canvas calls need. The ticker belongs to the widget's TickerMode, so it stops on tabs / routes that are
//   not visible; with the OS "reduce motion" setting nothing animates and a static scatter is drawn.
import 'dart:convert' show utf8;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

enum ParticleEffect { snow, confetti, sparkle, hearts, bubbles }

ParticleEffect particleEffectOf(Object? v) => switch (v) {
      'confetti' => ParticleEffect.confetti,
      'sparkle' => ParticleEffect.sparkle,
      'hearts' => ParticleEffect.hearts,
      'bubbles' => ParticleEffect.bubbles,
      _ => ParticleEffect.snow,
    };

/// FNV-1a, 32 bit, over the UTF-8 bytes of [s].
int fnv1a32(String s) {
  var h = 0x811C9DC5;
  for (final b in utf8.encode(s)) {
    h ^= b;
    h = (h * 0x01000193) & 0xFFFFFFFF;
  }
  return h;
}

/// mulberry32: `next()` is in [0, 1).
class Mulberry32 {
  Mulberry32(int seed) : _a = seed & 0xFFFFFFFF;
  int _a;

  double next() {
    _a = (_a + 0x6D2B79F5) & 0xFFFFFFFF;
    var t = _a;
    t = _imul(t ^ (t >> 15), t | 1);
    t = ((t + _imul(t ^ (t >> 7), t | 61)) & 0xFFFFFFFF) ^ t;
    return ((t ^ (t >> 14)) & 0xFFFFFFFF) / 4294967296.0;
  }

  static int _imul(int a, int b) => (a * b) & 0xFFFFFFFF;
}

const List<Color> _confettiPalette = [Color(0xFFFF5A5F), Color(0xFFFFB400), Color(0xFF00C48C), Color(0xFF2F80ED), Color(0xFFBB6BD9)];

/// Immutable particle layout of one node (value-equal, so repaints only happen when a prop really changed).
class ParticleSet {
  ParticleSet({required this.seed, required this.effect, required int density, required double size, required double speed, required this.color})
      : count = density.clamp(5, 80),
        baseSize = size.clamp(2.0, 24.0).toDouble(),
        speed = speed.clamp(0.3, 3.0).toDouble() {
    final r = Mulberry32(fnv1a32(seed));
    x0 = Float64List(count);
    phase = Float64List(count);
    spd = Float64List(count);
    sz = Float64List(count);
    sway = Float64List(count);
    swayF = Float64List(count);
    rotP = Float64List(count);
    rotS = Float64List(count);
    colors = List<Color>.filled(count, color);
    final hsl = HSLColor.fromColor(color);
    // confetti: a palette when the colour is (near) white, hue steps around the chosen colour otherwise
    final neutral = hsl.saturation < 0.15 && hsl.lightness > 0.85;
    for (var i = 0; i < count; i++) {
      x0[i] = r.next();
      phase[i] = r.next();
      spd[i] = 0.6 + 0.8 * r.next();
      sz[i] = (baseSize * (0.6 + 0.8 * r.next())).clamp(1.0, 40.0).toDouble();
      sway[i] = 4 + 10 * r.next();
      swayF[i] = 0.5 + r.next();
      rotP[i] = r.next() * math.pi * 2;
      rotS[i] = 1.5 + 3 * r.next();
      final ci = (r.next() * 5).floor().clamp(0, 4);
      if (effect == ParticleEffect.confetti) {
        colors[i] = neutral ? _confettiPalette[ci] : hsl.withHue((hsl.hue + (ci - 2) * 28) % 360).toColor();
      }
    }
  }

  final String seed;
  final ParticleEffect effect;
  final int count;
  final double baseSize;
  final double speed;
  final Color color;
  late final Float64List x0, phase, spd, sz, sway, swayF, rotP, rotS;
  late final List<Color> colors;

  @override
  bool operator ==(Object other) =>
      other is ParticleSet && other.seed == seed && other.effect == effect && other.count == count && other.baseSize == baseSize && other.speed == speed && other.color == color;

  @override
  int get hashCode => Object.hash(seed, effect, count, baseSize, speed, color);
}

Path _unitHeart() {
  // a heart in the unit square centred on the origin
  return Path()
    ..moveTo(0, 0.42)
    ..cubicTo(-0.62, 0.0, -0.5, -0.5, -0.25, -0.5)
    ..cubicTo(-0.1, -0.5, 0, -0.4, 0, -0.28)
    ..cubicTo(0, -0.4, 0.1, -0.5, 0.25, -0.5)
    ..cubicTo(0.5, -0.5, 0.62, 0.0, 0, 0.42)
    ..close();
}

Path _unitSparkle() {
  // four-pointed star with concave sides in the unit square centred on the origin
  return Path()
    ..moveTo(0, -0.5)
    ..quadraticBezierTo(0.04, -0.04, 0.5, 0)
    ..quadraticBezierTo(0.04, 0.04, 0, 0.5)
    ..quadraticBezierTo(-0.04, 0.04, -0.5, 0)
    ..quadraticBezierTo(-0.04, -0.04, 0, -0.5)
    ..close();
}

final Path _heart = _unitHeart();
final Path _sparkle = _unitSparkle();
const Rect _unitRect = Rect.fromLTRB(-0.5, -0.5, 0.5, 0.5);

/// Mutable result of [particleAt] (reused by the painter: nothing is allocated per particle per frame).
class ParticlePose {
  double x = 0, y = 0, rot = 0, alpha = 1, size = 0;
}

/// Pose of particle [i] at time [t] seconds in a [w] × [h] box, written into [out]. The same function paints and is unit tested.
void particleAt(ParticleSet s, int i, double t, double w, double h, ParticlePose out) {
  final sp = s.speed * s.spd[i];
  final size = s.sz[i];
  double travel(double seconds, {bool up = false}) {
    final p = (s.phase[i] + t * sp / seconds) % 1.0;
    final y = p * (h + 2 * size) - size;
    return up ? h - y : y;
  }

  final sway = math.sin(t * s.swayF[i] * s.speed + s.rotP[i]) * s.sway[i];
  out.rot = 0;
  switch (s.effect) {
    case ParticleEffect.snow:
      out
        ..x = s.x0[i] * w + sway
        ..y = travel(12)
        ..alpha = 0.55 + 0.45 * (size / (s.baseSize * 1.4)).clamp(0.0, 1.0)
        ..size = size;
    case ParticleEffect.confetti:
      out
        ..x = s.x0[i] * w + sway * 0.6
        ..y = travel(6)
        ..rot = s.rotP[i] + t * s.rotS[i] * s.speed
        ..alpha = 0.95
        ..size = size;
    case ParticleEffect.sparkle:
      final a = 0.5 + 0.5 * math.sin(t * s.speed * (1.2 + 2 * s.swayF[i]) + s.rotP[i]);
      out
        ..x = s.x0[i] * w
        ..y = s.phase[i] * h
        ..alpha = a
        ..size = size * (0.55 + 0.6 * a) * 1.6;
    case ParticleEffect.hearts:
      out
        ..x = s.x0[i] * w + sway
        ..y = travel(9, up: true)
        ..rot = math.sin(t * s.swayF[i] + s.rotP[i]) * 0.35
        ..alpha = 0.85
        ..size = size * 1.5;
    case ParticleEffect.bubbles:
      out
        ..x = s.x0[i] * w + sway * 0.8
        ..y = travel(14, up: true)
        ..alpha = 0.9
        ..size = size * 1.6;
  }
}

/// One confetti piece: a rotating, foreshortened rectangle (shared by the looping field and the one-shot burst of `order.success`).
void paintConfettiPiece(Canvas canvas, Paint paint, Color color, double alpha, ParticlePose q) {
  paint
    ..style = PaintingStyle.fill
    ..color = color.withValues(alpha: color.a * alpha);
  canvas
    ..save()
    ..translate(q.x, q.y)
    ..rotate(q.rot)
    ..scale(q.size, q.size * 0.55 * (0.35 + 0.65 * math.cos(q.rot * 1.3).abs()))
    ..drawRect(_unitRect, paint)
    ..restore();
}

class ParticlePainter extends CustomPainter {
  ParticlePainter({required this.set, required this.time}) : super(repaint: time);

  final ParticleSet set;
  final ValueListenable<double> time;
  final Paint _paint = Paint()..isAntiAlias = true;
  final ParticlePose _pose = ParticlePose();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    if (!(w > 0) || !(h > 0)) return;
    final t = time.value;
    final p = _paint;
    for (var i = 0; i < set.count; i++) {
      particleAt(set, i, t, w, h, _pose);
      final q = _pose;
      final c = set.colors[i];
      final a = q.alpha.clamp(0.0, 1.0);
      switch (set.effect) {
        case ParticleEffect.snow:
          p
            ..style = PaintingStyle.fill
            ..color = c.withValues(alpha: c.a * a);
          canvas.drawCircle(Offset(q.x, q.y), q.size / 2, p);
        case ParticleEffect.confetti:
          paintConfettiPiece(canvas, p, c, a, q);
        case ParticleEffect.sparkle:
          p
            ..style = PaintingStyle.fill
            ..color = c.withValues(alpha: c.a * a);
          canvas
            ..save()
            ..translate(q.x, q.y)
            ..scale(q.size, q.size)
            ..drawPath(_sparkle, p)
            ..restore();
        case ParticleEffect.hearts:
          p
            ..style = PaintingStyle.fill
            ..color = c.withValues(alpha: c.a * a);
          canvas
            ..save()
            ..translate(q.x, q.y)
            ..rotate(q.rot)
            ..scale(q.size, q.size)
            ..drawPath(_heart, p)
            ..restore();
        case ParticleEffect.bubbles:
          final r = q.size / 2;
          p
            ..style = PaintingStyle.fill
            ..color = c.withValues(alpha: c.a * 0.14);
          canvas.drawCircle(Offset(q.x, q.y), r, p);
          p
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(1.0, r * 0.12)
            ..color = c.withValues(alpha: c.a * 0.7);
          canvas.drawCircle(Offset(q.x, q.y), r, p);
          p
            ..style = PaintingStyle.fill
            ..color = c.withValues(alpha: c.a * 0.8);
          canvas.drawCircle(Offset(q.x - r * 0.38, q.y - r * 0.38), math.max(0.8, r * 0.14), p);
      }
    }
  }

  @override
  bool shouldRepaint(ParticlePainter old) => old.set != set || old.time != time;
}

/// Fills its parent (a Stack child positioned to fill, or any box with a bounded size); a bounded-less axis falls back to
/// 160 × 120 so it can never fail with unbounded constraints.
class ParticleField extends StatefulWidget {
  const ParticleField({super.key, required this.set});
  final ParticleSet set;

  @override
  State<ParticleField> createState() => _ParticleFieldState();
}

class _ParticleFieldState extends State<ParticleField> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker((d) => _time.value = d.inMicroseconds / Duration.microsecondsPerSecond);
  final ValueNotifier<double> _time = ValueNotifier(0);
  bool _reduceMotion = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    _sync();
  }

  void _sync() {
    if (_reduceMotion) {
      if (_ticker.isActive) _ticker.stop();
      _time.value = 0;
    } else if (!_ticker.isActive) {
      _ticker.start();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: IgnorePointer(
        child: RepaintBoundary(
          child: LayoutBuilder(
            // particles enter and leave through the edges: nothing is painted outside the box
            builder: (context, c) => SizedBox(
              width: c.hasBoundedWidth ? c.maxWidth : 160,
              height: c.hasBoundedHeight ? c.maxHeight : 120,
              child: ClipRect(child: CustomPaint(painter: ParticlePainter(set: widget.set, time: _time))),
            ),
          ),
        ),
      ),
    );
  }
}


// ---------------------------------------------------------------------------------------------------- one-shot confetti burst
//
// `order.success` (variant celebration, docs/CART_CHECKOUT_LAYOUTS.md §8): the same `ParticleSet` (confetti effect, same seeding and drawing as
// the `particles` block, 40 pieces) played ONCE instead of looping, like the designer canvas does: every piece starts above the box at its x,
// after a short stagger drawn from its phase, falls to the bottom (ease-in) while it drifts sideways and turns, and is gone. No loop. Under
// "reduce motion" the pieces are drawn once as a static scatter (the same scatter the looping field shows at t = 0).

/// How long one burst lasts: the last stagger (0.5 s) + the slowest fall.
const Duration kConfettiBurstDuration = Duration(milliseconds: 5000);

/// Seconds a piece waits before it starts to fall (its phase x 0.5 s).
double confettiBurstDelay(ParticleSet s, int i) => s.phase[i] * 0.5;

/// Seconds a piece takes to fall through the box (2.2 .. 4.4 s: the slow pieces are the ones with the small speed factor).
double confettiBurstFall(ParticleSet s, int i) => (2.2 + 2.2 * ((1.4 - s.spd[i]) / 0.8).clamp(0.0, 1.0)) / s.speed;

/// Pose of piece [i] [t] seconds after the burst started in a [w] x [h] box; false when the piece is not on stage (it has not
/// started yet or it has left the box at the bottom). Pure.
bool confettiBurstAt(ParticleSet s, int i, double t, double w, double h, ParticlePose out) {
  final u = (t - confettiBurstDelay(s, i)) / confettiBurstFall(s, i);
  if (!(u > 0) || u >= 1) return false;
  final side = s.swayF[i] > 1.0 ? 1.0 : -1.0;
  out
    ..x = s.x0[i] * w + side * s.sway[i] * 2 * u
    ..y = -24 + (h + 48) * u * u
    ..rot = s.rotP[i] + 3 * math.pi * u
    ..size = s.sz[i]
    ..alpha = 0.95;
  return true;
}

/// The static scatter (reduced motion): every piece at its resting spot inside the box.
void confettiScatterAt(ParticleSet s, int i, double w, double h, ParticlePose out) {
  out
    ..x = s.x0[i] * w
    ..y = s.phase[i] * (h + 48) - 24
    ..rot = s.rotP[i]
    ..size = s.sz[i]
    ..alpha = 0.95;
}

class ConfettiBurstPainter extends CustomPainter {
  ConfettiBurstPainter({required this.set, required this.progress, this.staticScatter = false}) : super(repaint: progress);

  final ParticleSet set;

  /// 0 -> 1 over [kConfettiBurstDuration]
  final ValueListenable<double> progress;

  /// reduced motion: draw the scatter, ignore [progress]
  final bool staticScatter;
  final Paint _paint = Paint()..isAntiAlias = true;
  final ParticlePose _pose = ParticlePose();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    if (!(w > 0) || !(h > 0)) return;
    final seconds = progress.value * (kConfettiBurstDuration.inMicroseconds / Duration.microsecondsPerSecond);
    for (var i = 0; i < set.count; i++) {
      if (staticScatter) {
        confettiScatterAt(set, i, w, h, _pose);
      } else if (!confettiBurstAt(set, i, seconds, w, h, _pose)) {
        continue;
      }
      paintConfettiPiece(canvas, _paint, set.colors[i], _pose.alpha, _pose);
    }
  }

  @override
  bool shouldRepaint(ConfettiBurstPainter old) => old.set != set || old.progress != progress || old.staticScatter != staticScatter;
}

/// A confetti burst that fills its box: runs when built, once, never loops; with the OS "reduce motion" setting nothing animates and
/// the scatter is drawn static. Clipped to its box (pieces enter and leave through the edges). Owned by the widget's TickerMode.
class ConfettiBurst extends StatefulWidget {
  const ConfettiBurst({super.key, required this.set});
  final ParticleSet set;

  @override
  State<ConfettiBurst> createState() => _ConfettiBurstState();
}

class _ConfettiBurstState extends State<ConfettiBurst> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: kConfettiBurstDuration);
  bool _reduceMotion = false;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (!_reduceMotion && !_started) {
      _started = true;
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: IgnorePointer(
        child: RepaintBoundary(
          child: LayoutBuilder(
            builder: (context, c) => SizedBox(
              width: c.hasBoundedWidth ? c.maxWidth : 160,
              height: c.hasBoundedHeight ? c.maxHeight : 120,
              child: ClipRect(child: CustomPaint(painter: ConfettiBurstPainter(set: widget.set, progress: _c, staticScatter: _reduceMotion))),
            ),
          ),
        ),
      ),
    );
  }
}
