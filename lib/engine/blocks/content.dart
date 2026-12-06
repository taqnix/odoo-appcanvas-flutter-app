// Content blocks (designer/src/canvas/renderer/content.tsx semantics): text, richtext, image, icon, button, chip, badge,
// video, lottie, webview, countdown, progress, rating.stars.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:lottie/lottie.dart';
import 'package:video_player/video_player.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/json.dart';
import '../../core/models/common.dart';
import '../../core/strings.dart';
import '../contracts.dart';
import '../expr/expr.dart';
import '../expr/l10n.dart';
import '../render/html_sanitize.dart';
import '../render/layout_parent.dart';
import '../render/node_view.dart';
import '../render/safe_url.dart';
import '../strings.dart';
import '../theme/tokens.dart';
import 'info_rows.dart';
import 'kit.dart';
import '../app_icons.dart';

const Map<String, TextAlign> _textAlign = {'start': TextAlign.start, 'center': TextAlign.center, 'end': TextAlign.end, 'justify': TextAlign.justify};

final _arabicScript = RegExp('[\u0600-\u06FF\u0750-\u077F\u08A0-\u08FF\uFB50-\uFDFF\uFE70-\uFEFF]');

/// True when [s] contains Arabic script (letters that join, so they must not be spaced out).
bool hasArabicScript(String s) => _arabicScript.hasMatch(s);

String applyTransform(String s, String transform) => switch (transform) {
      'upper' => s.toUpperCase(),
      'lower' => s.toLowerCase(),
      // CSS text-transform: capitalize → first letter of every word
      'capitalize' => s.replaceAllMapped(RegExp(r'(^|[\s\-])(\p{L})', unicode: true), (m) => '${m.group(1)}${m.group(2)!.toUpperCase()}'),
      _ => s,
    };

/// Blocks that size to their content instead of stretching across a column (CSS `align-self: flex-start`).
Widget startAligned(NodeContextImpl n, Widget child) {
  if ((n.parent.axis != LayoutAxis.v && n.parent.axis != LayoutAxis.list) || (n.style['alignSelf'] != null && n.style['alignSelf'] != 'auto') || n.style['width'] != null) return child;
  // a column with crossAlign center/end places its intrinsic-width children there (CSS align-items); otherwise start
  final x = switch (n.parent.columnCrossAlign) { 'center' => 0.0, 'end' => 1.0, _ => -1.0 };
  return Align(alignment: AlignmentDirectional(x, 0), child: child);
}

Widget _text(BuildContext context, NodeContext n0) {
  final n = impl(n0);
  final t = context.tokens;
  final variant = n.option('variant', fallback: 'body');
  final weight = n.option('weight', fallback: 'inherit');
  final decorations = [if (n.flag('underline')) TextDecoration.underline, if (n.flag('strike')) TextDecoration.lineThrough];
  final text = applyTransform(n.text('text'), n.option('transform', fallback: 'none'));
  // Arabic letters join: spacing them out breaks the words, so a text with Arabic script ignores letterSpacing (the designer canvas does the same).
  final ls = hasArabicScript(text) ? 0.0 : n.number('letterSpacing').toDouble();
  var style = t.text(variant).copyWith(
        color: n.color('color') ?? t.textColor,
        fontWeight: weight != 'inherit' && int.tryParse(weight) != null ? fontWeightOf(int.parse(weight)) : null,
        fontStyle: n.flag('italic') ? FontStyle.italic : null,
        decoration: decorations.isEmpty ? null : TextDecoration.combine(decorations),
        decorationColor: n.color('color') ?? t.textColor,
        letterSpacing: ls != 0 ? ls : null,
      );
  final lines = n.number('maxLines').toInt();
  final align = _textAlign[n.option('align', fallback: 'start')] ?? TextAlign.start;
  final action = n.tapAction;
  style = style.copyWith(overflow: lines > 0 ? TextOverflow.ellipsis : null);
  final Widget w = n.flag('selectable') && action == null
      ? SelectableText(text, style: style, textAlign: align, maxLines: lines > 0 ? lines : null)
      : Text(text, style: style, textAlign: align, maxLines: lines > 0 ? lines : null, overflow: lines > 0 ? TextOverflow.ellipsis : null, softWrap: true);
  return n.styled(Tappable(n: n, action: action, label: action == null ? null : text, child: w));
}

Widget _richtext(BuildContext context, NodeContext n0) {
  final n = impl(n0);
  final t = context.tokens;
  final link = n.color('linkColor') ?? t.primary;
  final base = t.text('body').copyWith(color: n.color('color') ?? t.textColor);
  // bound values are data: escaped BEFORE substitution, then the whole result goes through the allow-list
  final raw = n.raw('html');
  final template = isL10nMap(raw) ? resolveL10n(raw, n.lang, n.engine.defaultLang) : raw;
  final html = sanitizeHtml(template is String ? interpolateHtml(template, n.vars, n.engine.options) : toText(template));
  return n.styled(
    HtmlWidget(
      html,
      textStyle: base,
      renderMode: RenderMode.column,
      customStylesBuilder: (e) => switch (e.localName) {
        'a' => {'color': '#${link.toARGB32().toRadixString(16).padLeft(8, '0').substring(2)}', 'text-decoration': 'underline'},
        'p' => {'margin': '0 0 8px 0'},
        'img' || 'iframe' || 'script' || 'style' || 'video' || 'audio' || 'object' || 'embed' => {'display': 'none'},
        _ => null,
      },
      customWidgetBuilder: (e) => const {'script', 'style', 'iframe', 'object', 'embed'}.contains(e.localName) ? const SizedBox.shrink() : null,
      onTapUrl: (url) {
        final uri = safeLinkUri(url);
        if (uri != null) n.run({'type': 'openUrl', 'url': uri.toString(), 'mode': 'inapp'});
        return true;
      },
    ),
  );
}

Widget _image(BuildContext context, NodeContext n0) {
  final n = impl(n0);
  final img = n.image('src');
  final circle = n.option('shape') == 'circle';
  final hasSize = n.style['height'] != null || n.style['aspectRatio'] != null || n.style['flex'] != null;
  final arProp = n.numberOrNull('aspectRatio');
  final double? ar = arProp != null && arProp > 0 ? arProp : (circle ? 1.0 : (hasSize ? null : (img?.aspect(16 / 9) ?? 16 / 9)));
  final fit = switch (n.option('fit', fallback: 'cover')) { 'contain' => BoxFit.contain, 'fill' => BoxFit.fill, _ => BoxFit.cover };
  final alt = n.text('alt');
  final width = n.style['width'] is num ? (n.style['width'] as num).toDouble() : null;
  Widget w = NetImage(image: img, fit: fit, alt: alt.isEmpty ? null : alt, widthHint: width, iconSize: 32);
  w = ar != null ? EngineAspectRatio(aspectRatio: ar, child: w) : FractionBox(widthFactor: 1, heightFactor: 1, child: w);
  if (circle) w = ClipOval(child: w);
  var action = n.tapAction;
  if (action == null && n.flag('zoomable') && img != null) {
    w = GestureDetector(onTap: () => _zoom(context, img, alt), child: Semantics(button: true, label: alt.isEmpty ? null : alt, child: w));
  } else {
    w = Tappable(n: n, action: action, label: alt.isEmpty ? null : alt, child: w);
  }
  return n.styled(w);
}

void _zoom(BuildContext context, Img img, String alt) {
  Navigator.of(context, rootNavigator: true).push(
    PageRouteBuilder<void>(
      opaque: false,
      barrierColor: Colors.black,
      pageBuilder: (ctx, _, _) => Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Stack(
            children: [
              Positioned.fill(
                child: InteractiveViewer(maxScale: 5, child: Center(child: NetImage(image: img, fit: BoxFit.contain, alt: alt, widthHint: MediaQuery.sizeOf(ctx).width * 2))),
              ),
              PositionedDirectional(
                top: 8,
                end: 8,
                child: IconButton(
                  tooltip: tr(ctx, kEngineStrings, 'close'),
                  onPressed: () => Navigator.of(ctx).pop(),
                  icon: const AppIcon(AppIcons.close, color: Colors.white),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

Widget _icon(BuildContext context, NodeContext n0) {
  final n = impl(n0);
  final icon = n.icon('name') ?? context.appIcon(AppIcons.star);
  final size = n.number('size', fallback: 24).toDouble();
  final action = n.tapAction;
  final name = str(n.value('name')).replaceAll('_', ' ');
  return n.styled(Tappable(n: n, action: action, label: name, child: Icon(icon, size: size, color: n.color('color') ?? context.tokens.textColor, semanticLabel: action == null ? null : name)));
}

Widget _button(BuildContext context, NodeContext n0) {
  final n = impl(n0);
  final full = n.flag('fullWidth');
  final color = n.color('color');
  final action = n.tapAction;
  Widget w = ThemedButton(
    label: n.text('label'),
    icon: n.icon('icon'),
    iconEnd: n.option('iconPosition') == 'end',
    variant: n.option('variant', fallback: 'filled'),
    size: n.option('size', fallback: 'md'),
    shape: n.option('shape', fallback: 'default'),
    color: color,
    fullWidth: full,
    onPressed: () => n.run(action),
  );
  w = full ? FractionBox(widthFactor: 1, child: w) : startAligned(n, w);
  return n.styled(w);
}

Widget _chip(BuildContext context, NodeContext n0) {
  final n = impl(n0);
  final t = context.tokens;
  final c = n.color('color') ?? t.primary;
  final filled = n.option('variant') == 'filled';
  final label = n.text('label');
  final icon = n.icon('icon');
  final fg = filled ? onColor(c) : c;
  Widget w = Container(
    height: 32,
    padding: const EdgeInsets.symmetric(horizontal: 12),
    decoration: BoxDecoration(
      color: filled ? c : withAlpha(c, 0.06),
      borderRadius: BorderRadius.circular(999),
      border: filled ? null : Border.all(color: withAlpha(c, 0.45)),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        if (icon != null) Icon(icon, size: 16, color: fg),
        Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.text('label').copyWith(color: fg))),
      ],
    ),
  );
  w = Tappable(n: n, action: n.tapAction, label: label, child: w);
  return n.styled(startAligned(n, w));
}

Widget _badge(BuildContext context, NodeContext n0) {
  final n = impl(n0);
  final t = context.tokens;
  final bg = n.color('background') ?? t.sale;
  final shape = n.option('shape', fallback: 'rounded');
  final r = shape == 'pill' ? 999.0 : (shape == 'square' ? 2.0 : (appTokens(context)?.tryRadius('sm') ?? 6));
  final w = DecoratedBox(
    decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(r)),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      child: Text(n.text('text'), maxLines: 1, style: t.text('caption').copyWith(fontWeight: FontWeight.w700, letterSpacing: 0.4, color: n.color('color') ?? onColor(bg))),
    ),
  );
  return n.styled(startAligned(n, w));
}

Widget _video(BuildContext context, NodeContext n0) {
  final n = impl(n0);
  final url = safeMediaUrl(n.text('url'));
  return n.styled(
    VideoBlock(
      key: ValueKey('video-${n.node.id}-$url'),
      url: url,
      poster: n.image('poster'),
      aspectRatio: n.number('aspectRatio', fallback: 16 / 9).toDouble(),
      autoplay: n.flag('autoplay'),
      loop: n.flag('loop'),
      controls: n.flag('controls', fallback: true),
    ),
  );
}

/// Network video with poster, muted autoplay, loop and tap-to-play controls.
class VideoBlock extends StatefulWidget {
  const VideoBlock({super.key, required this.url, this.poster, this.aspectRatio = 16 / 9, this.autoplay = false, this.loop = false, this.controls = true});
  final String? url;
  final Img? poster;
  final double aspectRatio;
  final bool autoplay;
  final bool loop;
  final bool controls;

  @override
  State<VideoBlock> createState() => _VideoBlockState();
}

class _VideoBlockState extends State<VideoBlock> {
  VideoPlayerController? _c;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    if (widget.autoplay) _start();
  }

  Future<void> _start() async {
    final url = widget.url;
    if (url == null || _c != null) return;
    final c = VideoPlayerController.networkUrl(Uri.parse(url), videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true));
    _c = c;
    try {
      await c.initialize();
      await c.setLooping(widget.loop);
      if (widget.autoplay) await c.setVolume(0);
      await c.play();
      if (mounted) setState(() {});
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  void _toggle() {
    final c = _c;
    if (c == null) {
      _start();
      setState(() {});
      return;
    }
    if (!c.value.isInitialized) return;
    c.value.isPlaying ? c.pause() : c.play();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    final ready = c != null && c.value.isInitialized;
    final ar = ready && c.value.aspectRatio > 0 ? c.value.aspectRatio : widget.aspectRatio;
    final playing = ready && c.value.isPlaying;
    // the media's own ratio once known (the prop is the placeholder ratio until then), like the designer's <video>
    return EngineAspectRatio(
      aspectRatio: ar > 0 ? ar : 16 / 9,
      child: ColoredBox(
        color: const Color(0xFF0B0D12),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (ready) FittedBox(fit: BoxFit.cover, clipBehavior: Clip.hardEdge, child: SizedBox(width: c.value.size.width, height: c.value.size.height, child: VideoPlayer(c))),
            if (!ready && widget.poster != null) Opacity(opacity: 0.85, child: NetImage(image: widget.poster)),
            if (widget.controls || !ready)
              Semantics(
                button: true,
                label: playing ? 'Pause' : 'Play',
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: widget.url == null || _failed ? null : _toggle,
                  child: AnimatedOpacity(
                    opacity: playing ? 0 : 1,
                    duration: const Duration(milliseconds: 200),
                    child: Center(
                      child: Container(
                        width: 56,
                        height: 56,
                        decoration: const BoxDecoration(color: Color(0xEBFFFFFF), shape: BoxShape.circle),
                        child: AppIcon(_failed ? AppIcons.errorOutline : AppIcons.playArrow, size: 34, color: const Color(0xFF111111)),
                      ),
                    ),
                  ),
                ),
              ),
            if (ready && widget.controls) Positioned(left: 0, right: 0, bottom: 0, child: VideoProgressIndicator(c, allowScrubbing: true)),
          ],
        ),
      ),
    );
  }
}

Widget _lottie(BuildContext context, NodeContext n0) {
  final n = impl(n0);
  final url = safeMediaUrl(str(n.value('url')));
  final size = n.number('size', fallback: 160).toDouble();
  final t = context.tokens;
  final ph = SizedBox(height: size, child: Center(child: AppIcon(AppIcons.animation, size: 32, color: t.textMuted)));
  return n.styled(
    url == null
        ? ph
        : SizedBox(
            height: size,
            child: Lottie.network(url, repeat: n.flag('loop', fallback: true), animate: n.flag('autoplay', fallback: true), fit: BoxFit.contain, errorBuilder: (_, _, _) => ph),
          ),
  );
}

Widget _webview(BuildContext context, NodeContext n0) {
  final n = impl(n0);
  final url = safeHttpsUrl(n.text('url'));
  return n.styled(
    SizedBox(
      height: n.number('height', fallback: 320).toDouble(),
      child: url == null ? const SizedBox.shrink() : WebBlock(key: ValueKey('web-$url'), url: url, javascript: n.flag('javascript', fallback: true)),
    ),
  );
}

/// Embedded https page; navigation stays on https.
class WebBlock extends StatefulWidget {
  const WebBlock({super.key, required this.url, this.javascript = true});
  final String url;
  final bool javascript;
  @override
  State<WebBlock> createState() => _WebBlockState();
}

class _WebBlockState extends State<WebBlock> {
  WebViewController? _c;

  @override
  void initState() {
    super.initState();
    try {
      _c = WebViewController()
        ..setJavaScriptMode(widget.javascript ? JavaScriptMode.unrestricted : JavaScriptMode.disabled)
        ..setNavigationDelegate(NavigationDelegate(onNavigationRequest: (r) => r.url.startsWith('https://') ? NavigationDecision.navigate : NavigationDecision.prevent))
        ..loadRequest(Uri.parse(widget.url));
    } catch (e) {
      // no platform implementation (tests / unsupported platform)
      if (kDebugMode) debugPrint('[appcanvas] webview unavailable: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    if (c == null) return ColoredBox(color: context.tokens.surface);
    return WebViewWidget(controller: c, gestureRecognizers: {Factory<OneSequenceGestureRecognizer>(EagerGestureRecognizer.new)});
  }
}

Widget _countdown(BuildContext context, NodeContext n0) {
  final n = impl(n0);
  return n.styled(
    startAligned(
      n,
      CountdownBlock(
        key: ValueKey('cd-${n.node.id}'),
        endAt: toDate(n.value('endAt')),
        format: n.option('format', fallback: 'dhms'),
        variant: n.option('variant', fallback: 'boxes'),
        color: n.color('color') ?? Colors.white,
        background: n.color('background') ?? context.tokens.sale,
        endedText: n.text('endedText'),
        onEnd: n.action('onEnd') == null ? null : () => n.run(n.action('onEnd')),
      ),
    ),
  );
}

class CountdownBlock extends StatefulWidget {
  const CountdownBlock({super.key, required this.endAt, this.format = 'dhms', this.variant = 'boxes', required this.color, required this.background, this.endedText = '', this.onEnd, this.clock});
  final DateTime? endAt;
  final String format;
  final String variant;
  final Color color;
  final Color background;
  final String endedText;
  final VoidCallback? onEnd;
  /// test hook
  final DateTime Function()? clock;
  @override
  State<CountdownBlock> createState() => _CountdownBlockState();
}

class _CountdownBlockState extends State<CountdownBlock> {
  Timer? _timer;
  bool _ended = false;

  DateTime get _now => (widget.clock ?? DateTime.now)();

  int get _left {
    final e = widget.endAt;
    if (e == null) return -1;
    final s = e.difference(_now).inSeconds;
    return s < 0 ? 0 : s;
  }

  @override
  void initState() {
    super.initState();
    _ended = _left == 0;
    if (!_ended) {
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        final left = _left;
        setState(() {});
        if (left == 0 && !_ended) {
          _ended = true;
          _timer?.cancel();
          widget.onEnd?.call();
        }
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final left = _left;
    if (left == 0) return Text(widget.endedText, style: t.text('label').copyWith(color: t.textMuted));
    final s = left < 0 ? 0 : left;
    final d = s ~/ 86400, h = (s % 86400) ~/ 3600, m = (s % 3600) ~/ 60, sec = s % 60;
    String pad(int v) => v.toString().padLeft(2, '0');
    final plain = widget.variant == 'plain';
    final label = tr(context, kEngineStrings, 'countdown');
    if (widget.format == 'compact') {
      final txt = d > 0 ? '${d}d ${h}h' : '${h}h ${m}m';
      return Semantics(
        label: '$label $txt',
        excludeSemantics: true,
        child: Container(
          padding: plain ? EdgeInsets.zero : const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: plain ? null : BoxDecoration(color: widget.background, borderRadius: BorderRadius.circular(999)),
          child: Text(txt, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.text('label').copyWith(color: plain ? widget.background : widget.color)),
        ),
      );
    }
    final parts = widget.format == 'hms' ? [(d * 24 + h, 'h'), (m, 'm'), (sec, 's')] : [(d, 'd'), (h, 'h'), (m, 'm'), (sec, 's')];
    final tabular = [const FontFeature.tabularFigures()];
    final children = <Widget>[];
    for (var i = 0; i < parts.length; i++) {
      final (v, u) = parts[i];
      if (plain) {
        children.add(Text.rich(
          TextSpan(children: [
            TextSpan(text: pad(v), style: t.text('title').copyWith(color: widget.background, fontFeatures: tabular)),
            TextSpan(text: u, style: t.text('caption').copyWith(color: widget.background)),
          ]),
        ));
      } else {
        children.add(Container(
          constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
          padding: const EdgeInsets.symmetric(horizontal: 4),
          alignment: Alignment.center,
          decoration: BoxDecoration(color: widget.background, borderRadius: BorderRadius.circular(8)),
          child: Text(pad(v), style: t.text('subtitle').copyWith(color: widget.color, fontFeatures: tabular)),
        ));
        if (i < parts.length - 1) children.add(Text(':', style: t.text('subtitle').copyWith(color: widget.background, fontWeight: FontWeight.w700)));
      }
    }
    return Semantics(
      label: '$label ${parts.map((p) => '${p.$1}${p.$2}').join(' ')}',
      excludeSemantics: true,
      // large text scales: shrink to the available width instead of overflowing
      child: FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerStart, child: Row(mainAxisSize: MainAxisSize.min, spacing: 4, children: children)),
    );
  }
}

Widget _progress(BuildContext context, NodeContext n0) {
  final n = impl(n0);
  final t = context.tokens;
  final v = n.number('value', fallback: 0).toDouble().clamp(0.0, 100.0);
  final c = n.color('color') ?? t.primary;
  final h = n.number('height', fallback: 6).toDouble();
  final label = n.text('label');
  final bar = Semantics(
    value: '${v.round()}%',
    child: ClipRRect(
      borderRadius: BorderRadius.circular(h),
      child: SizedBox(
        height: h,
        child: LinearProgressIndicator(value: v / 100, color: c, backgroundColor: withAlpha(c, 0.18), minHeight: h),
      ),
    ),
  );
  return n.styled(
    label.isEmpty
        ? bar
        : Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 6,
            children: [
              Row(children: [
                Expanded(child: Text(label, style: t.text('bodySmall').copyWith(color: t.textColor))),
                Text('${v.round()}%', style: t.text('bodySmall').copyWith(color: t.textMuted)),
              ]),
              bar,
            ],
          ),
  );
}

Widget _ratingStars(BuildContext context, NodeContext n0) {
  final n = impl(n0);
  return n.styled(startAligned(n, StarRating(value: n.number('value', fallback: 4.5).toDouble(), size: n.number('size', fallback: 16).toDouble(), color: n.color('color'))));
}

void registerContentBlocks(NodeRegistry r) {
  r
    ..register('text', _text)
    ..register('richtext', _richtext)
    ..register('image', _image)
    ..register('icon', _icon)
    ..register('button', _button)
    ..register('chip', _chip)
    ..register('badge', _badge)
    ..register('video', _video)
    ..register('lottie', _lottie)
    ..register('webview', _webview)
    ..register('countdown', _countdown)
    ..register('progress', _progress)
    ..register('rating.stars', _ratingStars)
    ..register('info.rows', buildInfoRows);
}
