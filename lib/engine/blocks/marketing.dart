// Marketing blocks (designer/src/canvas/renderer/marketing.tsx): banner, banner.slider, promo.grid, announcement,
// search.bar, coupon.banner, social.links.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/json.dart';
import '../../core/models/common.dart';
import '../../core/strings.dart';
import '../contracts.dart';
import '../render/layout_parent.dart';
import '../render/node_view.dart';
import '../render/safe_url.dart';
import '../render/style_box.dart';
import '../runtime/engine_state.dart';
import '../strings.dart';
import 'kit.dart';
import 'layout.dart';
import '../app_icons.dart';

const Map<String, (MainAxisAlignment, CrossAxisAlignment, TextAlign)> _pos = {
  'topStart': (MainAxisAlignment.start, CrossAxisAlignment.start, TextAlign.start),
  'topCenter': (MainAxisAlignment.start, CrossAxisAlignment.center, TextAlign.center),
  'topEnd': (MainAxisAlignment.start, CrossAxisAlignment.end, TextAlign.end),
  'centerStart': (MainAxisAlignment.center, CrossAxisAlignment.start, TextAlign.start),
  'center': (MainAxisAlignment.center, CrossAxisAlignment.center, TextAlign.center),
  'centerEnd': (MainAxisAlignment.center, CrossAxisAlignment.end, TextAlign.end),
  'bottomStart': (MainAxisAlignment.end, CrossAxisAlignment.start, TextAlign.start),
  'bottomCenter': (MainAxisAlignment.end, CrossAxisAlignment.center, TextAlign.center),
  'bottomEnd': (MainAxisAlignment.end, CrossAxisAlignment.end, TextAlign.end),
};

/// Image + overlay + text block shared by banner and slider slides.
class HeroTile extends StatelessWidget {
  const HeroTile({super.key, this.image, this.title = '', this.subtitle = '', this.cta = '', this.position = 'centerStart', this.textColor, this.overlay, this.onTap, this.radius = 0});
  final Img? image;
  final String title;
  final String subtitle;
  final String cta;
  final String position;
  final Color? textColor;
  final Color? overlay;
  final VoidCallback? onTap;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final (main, cross, align) = _pos[position] ?? _pos['centerStart']!;
    final fg = textColor ?? Colors.white;
    const shadow = [Shadow(color: Color(0x40000000), blurRadius: 12, offset: Offset(0, 1))];
    double axis(Object a) => switch (a) { MainAxisAlignment.start || CrossAxisAlignment.start => -1.0, MainAxisAlignment.end || CrossAxisAlignment.end => 1.0, _ => 0.0 };
    // the text block keeps its natural size and is placed like the designer's flex box; when it is taller than the
    // tile (large text scale, long copy) it scales down instead of overflowing
    final content = LayoutBuilder(builder: (context, box) {
      final w = box.maxWidth.isFinite ? box.maxWidth : 320.0;
      Widget limited(Widget x) => SizedBox(width: (w - 40) * 0.85, child: x);
      return FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional(axis(cross), axis(main)),
        child: SizedBox(
          width: w,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: cross,
              spacing: 6,
              children: [
                if (title.isNotEmpty) limited(Text(title, textAlign: align, maxLines: 3, overflow: TextOverflow.ellipsis, style: t.text('headline').copyWith(color: fg, shadows: shadow))),
                if (subtitle.isNotEmpty)
                  limited(Opacity(opacity: 0.92, child: Text(subtitle, textAlign: align, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.text('body').copyWith(color: fg)))),
                if (cta.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: ExcludeSemantics(child: IgnorePointer(child: ThemedButton(label: cta, size: 'sm', shape: 'pill', color: Colors.white, foreground: const Color(0xFF111111), onPressed: () {}))),
                  ),
              ],
            ),
          ),
        ),
      );
    });
    final tile = ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Stack(
        fit: StackFit.expand,
        children: [
          NetImage(image: image, iconSize: 40),
          if (overlay != null) ColoredBox(color: overlay!),
          content,
        ],
      ),
    );
    if (onTap == null) return tile;
    return Semantics(button: true, label: [title, subtitle].where((s) => s.isNotEmpty).join('. '), child: GestureDetector(onTap: onTap, child: tile));
  }
}

Widget _banner(BuildContext context, NodeContext n0) {
  final n = impl(n0);
  final t = context.tokens;
  final action = n.tapAction;
  final radius = borderRadiusOf(n.style['radius'], t)?.resolve(Directionality.of(context)).topLeft.x ?? (appTokens(context)?.tryRadius('md') ?? 12);
  return n.styled(
    EngineAspectRatio(
      aspectRatio: n.number('aspectRatio', fallback: 2).toDouble().clamp(0.2, 10),
      child: HeroTile(
        image: n.image('image'),
        title: n.text('title'),
        subtitle: n.text('subtitle'),
        cta: n.text('ctaLabel'),
        position: n.option('textPosition', fallback: 'centerStart'),
        textColor: n.color('textColor'),
        overlay: n.color('overlay'),
        radius: radius,
        onTap: action == null ? null : () => n.run(action),
      ),
    ),
  );
}

Widget _bannerSlider(BuildContext context, NodeContext n0) {
  final n = impl(n0);
  final slides = n.list('slides');
  final frac = n.number('viewportFraction', fallback: 1).toDouble().clamp(0.4, 1.0);
  final r = frac < 1 ? (appTokens(context)?.tryRadius('md') ?? 12) : 0.0;
  final ar = n.number('aspectRatio', fallback: 2).toDouble();
  if (slides.isEmpty) {
    return n.styled(EngineAspectRatio(aspectRatio: ar > 0 ? ar : 2, child: ColoredBox(color: context.tokens.surfaceAlt, child: AppIcon(AppIcons.slideshow, size: 36, color: context.tokens.textMuted))));
  }
  final pages = [
    for (final s in slides)
      HeroTile(
        image: n.imageOf(s['image']),
        title: n.tr(s['title']),
        subtitle: n.tr(s['subtitle']),
        cta: n.tr(s['ctaLabel']),
        textColor: n.color('textColor'),
        overlay: n.color('overlay'),
        radius: r,
        onTap: s['action'] is Map ? () => n.run(asMap(s['action'])) : null,
      ),
  ];
  return n.styled(
    PagedCarousel(
      key: ValueKey('slider-${n.node.id}'),
      pages: pages,
      aspectRatio: ar,
      viewportFraction: frac,
      gap: frac < 1 ? 10 : 0,
      autoplay: n.flag('autoplay', fallback: true),
      interval: Duration(milliseconds: n.number('intervalMs', fallback: 4000).toInt().clamp(1000, 60000)),
      loop: true,
      indicator: n.option('indicator', fallback: 'dots'),
      center: frac < 1,
    ),
  );
}

/// Tile fields that switch a promo tile to the quick-commerce anatomy (docs/QUICKCOMMERCE.md §5). A tile with none of them
/// keeps the classic look: full-bleed image, bottom gradient, title at the bottom.
const List<String> _modernTileFields = ['subtitle', 'badge', 'background', 'textColor', 'titleAlign'];

bool _filled(Object? v) => v != null && v != '' && !(v is Map && v.isEmpty) && !(v is List && v.isEmpty);

/// Mosaic cell. Classic: image, bottom gradient and title. Quick-commerce: tile colour → image (cover) → pill (top, centred,
/// 8 px from the edge) → title + subtitle block under it (aligned by `titleAlign`) → product images along the bottom
/// (contain, 55 % of the tile height, each overlapping its neighbour by 12 % of its width).
class _PromoTile extends StatelessWidget {
  const _PromoTile({required this.n, required this.cell, required this.radius, required this.fg});
  final NodeContextImpl n;
  final JsonMap? cell;
  final double radius;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    final c = cell;
    final t = context.tokens;
    final title = c == null ? '' : n.tr(c['title']);
    final subtitle = c == null ? '' : n.tr(c['subtitle']);
    final pill = c == null ? '' : n.tr(c['badge']);
    final shelf = c == null ? const <JsonMap>[] : asMapList(c['images']).take(3).toList();
    final modern = c != null && (_modernTileFields.any((k) => _filled(c[k])) || shelf.isNotEmpty);
    final action = c != null && c['action'] is Map ? asMap(c['action']) : null;
    final label = [title, subtitle, pill].where((s) => s.isNotEmpty).join('. ');
    final image = c == null ? null : n.imageOf(c['image']);
    final Widget tile;
    if (!modern) {
      tile = ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Stack(
          fit: StackFit.expand,
          children: [
            NetImage(image: image),
            const DecoratedBox(
              decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Color(0x8C000000), Color(0x00000000)], stops: [0, 0.55])),
            ),
            if (title.isNotEmpty)
              PositionedDirectional(start: 12, end: 12, bottom: 10, child: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.text('subtitle').copyWith(color: fg))),
          ],
        ),
      );
    } else {
      final tileFg = n.colorOf(c['textColor']) ?? fg;
      final tileBg = n.colorOf(c['background']);
      final align = switch (str(c['titleAlign'])) { 'center' => CrossAxisAlignment.center, 'end' => CrossAxisAlignment.end, _ => CrossAxisAlignment.start };
      final textAlign = switch (align) { CrossAxisAlignment.center => TextAlign.center, CrossAxisAlignment.end => TextAlign.end, _ => TextAlign.start };
      final pillBg = n.colorOf(c['badgeBackground'] ?? r'$sale') ?? t.sale;
      final pillFg = n.colorOf(c['badgeColor'] ?? '#FFFFFF') ?? Colors.white;
      tile = ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: LayoutBuilder(builder: (context, box) {
          final w = box.maxWidth.isFinite ? box.maxWidth : 160.0;
          final h = box.maxHeight.isFinite ? box.maxHeight : 160.0;
          final shelfH = shelf.isEmpty ? 0.0 : h * 0.55;
          // narrow tiles (the small cells of the 1-4 mosaic) get tighter margins and a smaller title
          final compact = w < 120;
          final hp = compact ? 8.0 : 12.0;
          final titleStyle = compact ? t.text('subtitle').copyWith(fontSize: 14, height: 1.2) : t.text('subtitle');
          // the text block scales down to the room above the product shelf instead of running under the (opaque) photos
          final textBox = math.max(0.0, h - shelfH);
          final count = shelf.length;
          final fit = count == 0 ? 0.0 : w / (count - 0.12 * (count - 1));
          final iw = math.min(fit, shelfH);
          final total = count == 0 ? 0.0 : iw * (count - 0.12 * (count - 1));
          return Stack(
            fit: StackFit.expand,
            children: [
              if (tileBg != null) ColoredBox(color: tileBg) else if (image == null) ColoredBox(color: t.surfaceAlt),
              if (image != null) NetImage(image: image, widthHint: w),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: textBox,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.topCenter,
                  child: SizedBox(
                    width: w,
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(hp, 8, hp, 0),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (pill.isNotEmpty)
                            Center(
                              // a long pill shrinks to the tile instead of being cut with an ellipsis
                              child: ConstrainedBox(
                                constraints: BoxConstraints(maxWidth: math.max(0.0, w - 2 * hp)),
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(color: pillBg, borderRadius: BorderRadius.circular(999)),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                      child: Text(pill, maxLines: 1, softWrap: false, style: t.text('caption').copyWith(color: pillFg, fontWeight: FontWeight.w700)),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          if (title.isNotEmpty || subtitle.isNotEmpty)
                            Padding(
                              padding: EdgeInsets.only(top: pill.isNotEmpty ? (compact ? 4 : 6) : 4),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: align,
                                spacing: compact ? 0 : 2,
                                children: [
                                  if (title.isNotEmpty) Text(title, textAlign: textAlign, maxLines: 2, overflow: TextOverflow.ellipsis, style: titleStyle.copyWith(color: tileFg)),
                                  if (subtitle.isNotEmpty) Text(subtitle, textAlign: textAlign, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.text('caption').copyWith(color: withAlpha(tileFg, 0.9))),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              for (var i = 0; i < count; i++)
                PositionedDirectional(
                  start: (w - total) / 2 + i * iw * 0.88,
                  bottom: 0,
                  width: iw,
                  height: shelfH,
                  child: NetImage(image: n.imageOf(shelf[i]['image']), fit: BoxFit.contain, alignment: Alignment.bottomCenter, widthHint: iw, iconSize: 20),
                ),
            ],
          );
        }),
      );
    }
    return Tappable(n: n, action: action, label: label.isEmpty ? null : label, child: tile);
  }
}

Widget _promoGrid(BuildContext context, NodeContext n0) {
  final n = impl(n0);
  final layout = n.option('layout', fallback: '1-2');
  final cells = n.list('cells');
  final gap = n.space('gap') ?? 8;
  // `cellRadius` (0..48): absent keeps the classic tile radius (the theme's `md`)
  final cr = n.props['cellRadius'];
  final r = cr is num && cr.isFinite ? cr.toDouble().clamp(0.0, 48.0) : (appTokens(context)?.tryRadius('md') ?? 12);
  final fg = n.color('textColor') ?? Colors.white;
  Widget tile(int i) => _PromoTile(n: n, cell: i < cells.length ? cells[i] : null, radius: r, fg: fg);
  Widget cell(int i) => Expanded(child: tile(i));
  Widget row(List<Widget> c) => Expanded(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: gap, children: c));
  Widget col(List<Widget> c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: gap, children: c);
  final (double ratio, Widget body) = switch (layout) {
    '2x1' => (2.0, Row(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: gap, children: [cell(0), cell(1)])),
    '2-1' => (1.25, col([row([cell(0), cell(1)]), cell(2)])),
    '2x2' => (1.0, col([row([cell(0), cell(1)]), row([cell(2), cell(3)])])),
    '1-4' => (
        1.6,
        Row(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: gap, children: [
          Expanded(flex: 2, child: tile(0)),
          Expanded(flex: 2, child: col([row([cell(1), cell(2)]), row([cell(3), cell(4)])])),
        ])
      ),
    _ => (1.25, Row(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: gap, children: [cell(0), Expanded(child: col([cell(1), cell(2)]))])),
  };
  return n.styled(EngineAspectRatio(aspectRatio: ratio, child: body));
}

Widget _announcement(BuildContext context, NodeContext n0) {
  final n = impl(n0);
  return Consumer(builder: (context, ref, _) {
    if (n.flag('dismissible') && ref.watch(engineStateProvider.select((s) => s.dismissed.contains(n.node.id)))) return const SizedBox.shrink();
    final t = context.tokens;
    final fg = n.color('color') ?? Colors.white;
    final icon = n.icon('icon');
    final text = n.text('text');
    final subtitle = n.text('subtitle');
    // `align` center (default, the classic look) | start: a missing or unknown value is centred
    final center = n.option('align', fallback: 'center') != 'start';
    final style = t.text('label').copyWith(color: fg);
    final label = n.flag('marquee')
        ? Marquee(text: text, style: style)
        : Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: center ? TextAlign.center : TextAlign.start, style: style);
    final bar = Container(
      color: n.color('background') ?? t.primary,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      child: Row(
        spacing: 8,
        children: [
          if (icon != null) Icon(icon, size: 18, color: fg),
          Expanded(
            child: subtitle.isEmpty
                ? label
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 1,
                    children: [
                      label,
                      Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: center ? TextAlign.center : TextAlign.start, style: t.text('caption').copyWith(color: withAlpha(fg, 0.9))),
                    ],
                  ),
          ),
          if (n.flag('dismissible'))
            Semantics(
              button: true,
              label: tr(context, kEngineStrings, 'close'),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => ref.read(engineStateProvider.notifier).dismiss(n.node.id),
                child: Padding(padding: const EdgeInsets.all(4), child: AppIcon(AppIcons.close, size: 18, color: fg)),
              ),
            ),
        ],
      ),
    );
    return n.styled(Tappable(n: n, action: n.tapAction, label: [text, subtitle].where((s) => s.isNotEmpty).join('. '), child: bar));
  });
}

/// Endless horizontal ticker (reverses direction in RTL like the designer's CSS animation).
class Marquee extends StatefulWidget {
  const Marquee({super.key, required this.text, required this.style, this.duration = const Duration(seconds: 12)});
  final String text;
  final TextStyle style;
  final Duration duration;
  @override
  State<Marquee> createState() => _MarqueeState();
}

class _MarqueeState extends State<Marquee> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: widget.duration)..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final text = Text(widget.text, maxLines: 1, softWrap: false, style: widget.style);
    if (reduce) return Text(widget.text, maxLines: 1, overflow: TextOverflow.ellipsis, style: widget.style);
    // an invisible one-line copy of the text gives the box its height (the moving copy sits in an OverflowBox, which would
    // otherwise be as tall as possible: an infinite size inside a list); it takes no part in painting or semantics
    return Semantics(
      label: widget.text,
      excludeSemantics: true,
      child: Stack(
        children: [
          Opacity(opacity: 0, child: Text(widget.text, maxLines: 1, overflow: TextOverflow.clip, style: widget.style)),
          Positioned.fill(
            child: ClipRect(
              child: LayoutBuilder(
                builder: (context, c) => AnimatedBuilder(
                  animation: _c,
                  builder: (context, child) {
                    final w = c.maxWidth;
                    final v = rtl ? 1 - _c.value : _c.value;
                    return Transform.translate(offset: Offset(w - v * 2 * w, 0), child: child);
                  },
                  child: OverflowBox(alignment: Alignment.centerLeft, minWidth: 0, maxWidth: double.infinity, child: text),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The search bar's rotating hint: with ≥ 2 [hints] the text cycles every [interval] (the old one slides up out while the
/// new one slides in from below, or they cross-fade; 250 ms). The timer only runs while the bar is on stage (visible tab /
/// top route); with reduce-motion the hints swap without animation.
class RotatingHint extends StatefulWidget {
  const RotatingHint({super.key, required this.hints, required this.style, this.fade = false, this.interval = const Duration(seconds: 3)});
  final List<String> hints;
  final TextStyle style;
  final bool fade;
  final Duration interval;

  @override
  State<RotatingHint> createState() => _RotatingHintState();
}

class _RotatingHintState extends State<RotatingHint> {
  int _i = 0;
  Timer? _timer;
  bool _onStage = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final onStage = TickerMode.valuesOf(context).enabled && (ModalRoute.of(context)?.isCurrent ?? true);
    if (onStage != _onStage || _timer == null) {
      _onStage = onStage;
      _restart();
    }
  }

  @override
  void didUpdateWidget(RotatingHint old) {
    super.didUpdateWidget(old);
    if (old.interval != widget.interval || old.hints.length != widget.hints.length) _restart();
  }

  void _restart() {
    _timer?.cancel();
    _timer = null;
    if (widget.hints.length < 2 || !_onStage) return;
    _timer = Timer.periodic(widget.interval, (_) {
      if (mounted) setState(() => _i = (_i + 1) % widget.hints.length);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hints = widget.hints;
    if (hints.isEmpty) return const SizedBox.shrink();
    final i = _i % hints.length;
    Widget line(int k) => Text(hints[k], key: ValueKey('hint-$k'), maxLines: 1, overflow: TextOverflow.ellipsis, style: widget.style);
    if (hints.length < 2) return line(0);
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final current = ValueKey('hint-$i');
    return ClipRect(
      child: AnimatedSwitcher(
        duration: reduce ? Duration.zero : const Duration(milliseconds: 250),
        layoutBuilder: (cur, prev) => Stack(alignment: AlignmentDirectional.centerStart, children: [...prev, ?cur]),
        transitionBuilder: (child, anim) {
          if (widget.fade) return FadeTransition(opacity: anim, child: child);
          // the incoming line rises from below, the outgoing one leaves upwards (its animation runs backwards)
          final from = child.key == current ? const Offset(0, 0.7) : const Offset(0, -0.7);
          return SlideTransition(position: Tween(begin: from, end: Offset.zero).animate(anim), child: FadeTransition(opacity: anim, child: child));
        },
        child: line(i),
      ),
    );
  }
}

Widget _searchBar(BuildContext context, NodeContext n0) {
  final n = impl(n0);
  final t = context.tokens;
  final variant = n.option('variant', fallback: 'pill');
  final placeholder = n.text('placeholder');
  // `placeholders`: ≥ 2 hints rotate, one is static, none → `placeholder`
  final hints = [for (final h in n.list('placeholders').take(8)) n.tr(h['text'])].where((h) => h.trim().isNotEmpty).toList();
  final rs = n.number('rotateSeconds', fallback: 3).toDouble();
  final interval = Duration(milliseconds: ((rs.isFinite ? rs : 3).clamp(1.0, 10.0) * 1000).round());
  final hintStyle = t.text('body').copyWith(color: t.textMuted);
  final Widget hint = hints.length >= 2
      ? RotatingHint(hints: hints, style: hintStyle, fade: n.option('rotateAnimation', fallback: 'slide') == 'fade', interval: interval)
      : Text(hints.length == 1 ? hints.first : placeholder, maxLines: 1, overflow: TextOverflow.ellipsis, style: hintStyle);
  final box = Container(
    height: 46,
    padding: const EdgeInsets.symmetric(horizontal: 14),
    decoration: BoxDecoration(
      color: variant == 'outlined' ? t.background : t.surfaceAlt,
      borderRadius: BorderRadius.circular(variant == 'pill' ? 999 : (appTokens(context)?.tryRadius('md') ?? 12)),
      border: Border.all(color: variant == 'outlined' ? t.border : Colors.transparent),
    ),
    child: Row(
      spacing: 10,
      children: [
        AppIcon(AppIcons.search, size: 22, color: t.textMuted),
        Expanded(child: hint),
        // `voice` / `scan` props stay valid but are not rendered: this build has no voice search or barcode scanner,
        // and a control that does nothing must not be shown
      ],
    ),
  );
  return n.styled(
    Semantics(
      textField: true,
      button: true,
      label: placeholder.isEmpty ? tr(context, kEngineStrings, 'search') : placeholder,
      excludeSemantics: true,
      child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => n.run({'type': 'search'}), child: box),
    ),
  );
}

Widget _couponBanner(BuildContext context, NodeContext n0) {
  final n = impl(n0);
  final t = context.tokens;
  final accent = n.color('accent') ?? t.primary;
  final ticket = n.option('variant', fallback: 'ticket') == 'ticket';
  final r = appTokens(context)?.tryRadius('md') ?? 12;
  final code = n.text('code');
  final copy = n.text('copyLabel', fallback: 'Copy');
  final content = Padding(
    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
    child: Row(
      spacing: 12,
      children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
          child: AppIcon(AppIcons.confirmationNumber, size: 22, color: onColorOrTokens(accent, t)),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(code, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.text('subtitle').copyWith(color: t.textColor, letterSpacing: 1.5, fontFamily: 'Menlo', fontFamilyFallback: const ['monospace', 'Courier'])),
              Text(n.text('description'), style: t.text('bodySmall').copyWith(color: t.textMuted)),
            ],
          ),
        ),
        ThemedButton(
          label: copy,
          size: 'sm',
          shape: 'pill',
          color: accent,
          onPressed: () => n.run({'type': 'copy', 'text': code, 'toast': tr(context, kEngineStrings, 'copied')}),
        ),
      ],
    ),
  );
  final Widget box = ticket
      ? CustomPaint(
          foregroundPainter: DashedBorderPainter(color: withAlpha(accent, 0.55), width: 1.5, radius: BorderRadiusDirectional.circular(r), textDirection: Directionality.of(context)),
          child: DecoratedBox(
            decoration: BoxDecoration(color: withAlpha(accent, 0.1), borderRadius: BorderRadius.circular(r)),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                content,
                for (final start in [true, false])
                  PositionedDirectional(
                    start: start ? -10 : null,
                    end: start ? null : -10,
                    top: 0,
                    bottom: 0,
                    child: Center(child: Container(width: 18, height: 18, decoration: BoxDecoration(color: t.background, shape: BoxShape.circle))),
                  ),
              ],
            ),
          ),
        )
      : DecoratedBox(decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(r), border: Border.all(color: t.border)), child: content);
  return n.styled(box);
}

Color onColorOrTokens(Color bg, TokenSet t) => bg == t.primary ? t.onPrimary : (bg.computeLuminance() > 0.45 ? const Color(0xFF111111) : Colors.white);

const Map<String, Color> _networkColors = {
  'facebook': Color(0xFF1877F2), 'instagram': Color(0xFFE1306C), 'x': Color(0xFF111111), 'youtube': Color(0xFFFF0000), 'tiktok': Color(0xFF010101),
  'whatsapp': Color(0xFF25D366), 'telegram': Color(0xFF229ED9), 'snapchat': Color(0xFFFFFC00), 'linkedin': Color(0xFF0A66C2), 'pinterest': Color(0xFFE60023),
};

Widget _glyph(String network, double size) {
  final fg = network == 'snapchat' ? const Color(0xFF111111) : Colors.white;
  final s = size * 0.55;
  TextStyle letter([double k = 1]) => TextStyle(color: fg, fontSize: s * k, fontWeight: FontWeight.w800, height: 1);
  return switch (network) {
    'facebook' => Text('f', style: letter(1.25)),
    'x' => Text('X', style: letter()),
    'linkedin' => Text('in', style: letter(0.95)),
    'pinterest' => Text('P', style: letter(1.1)),
    'youtube' => AppIcon(AppIcons.playArrowRounded, size: s * 1.2, color: fg),
    'tiktok' => AppIcon(AppIcons.tiktok, size: s, color: fg),
    'telegram' => AppIcon(AppIcons.telegram, size: s * 1.1, color: fg),
    'snapchat' => AppIcon(AppIcons.snapchat, size: s, color: fg),
    'whatsapp' => AppIcon(AppIcons.phoneRounded, size: s, color: fg),
    'instagram' => CustomPaint(size: Size.square(s), painter: _InstagramGlyph(fg)),
    _ => AppIcon(AppIcons.link, size: s, color: fg),
  };
}

class _InstagramGlyph extends CustomPainter {
  _InstagramGlyph(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * 0.1;
    final r = Offset.zero & size;
    canvas.drawRRect(RRect.fromRectAndRadius(r.deflate(p.strokeWidth / 2), Radius.circular(size.width * 0.28)), p);
    canvas.drawCircle(r.center, size.width * 0.22, p);
    canvas.drawCircle(Offset(size.width * 0.76, size.height * 0.24), size.width * 0.05, p..style = PaintingStyle.fill);
  }

  @override
  bool shouldRepaint(_InstagramGlyph old) => old.color != color;
}

Widget _socialLinks(BuildContext context, NodeContext n0) {
  final n = impl(n0);
  final t = context.tokens;
  final size = n.number('size', fallback: 28).toDouble();
  final items = n.list('items');
  final raw = n.raw('color');
  final mono = raw != null && raw != r'$text' ? n.color('color') : null;
  return n.styled(
    Wrap(
      spacing: (size / 2.5).roundToDouble(),
      runSpacing: (size / 2.5).roundToDouble(),
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final it in items)
          Builder(builder: (context) {
            final network = str(it['network']);
            final url = safeLinkUri(n.interpolate(str(it['url'])));
            return Semantics(
              button: true,
              link: true,
              label: network,
              excludeSemantics: true,
              child: GestureDetector(
                onTap: url == null ? null : () => n.run({'type': 'openUrl', 'url': url.toString(), 'mode': 'external'}),
                child: Container(
                  width: size,
                  height: size,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: mono ?? _networkColors[network] ?? t.textColor, shape: BoxShape.circle),
                  child: _glyph(network, size),
                ),
              ),
            );
          }),
      ],
    ),
  );
}

void registerMarketingBlocks(NodeRegistry r) {
  r
    ..register('banner', _banner)
    ..register('banner.slider', _bannerSlider)
    ..register('promo.grid', _promoGrid)
    ..register('announcement', _announcement)
    ..register('search.bar', _searchBar)
    ..register('coupon.banner', _couponBanner)
    ..register('social.links', _socialLinks);
}
