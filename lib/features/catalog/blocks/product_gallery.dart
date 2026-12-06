import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/catalog.dart';
import '../../../core/models/common.dart';
import '../../../engine/contracts.dart';
import '../../../engine/screen/screen_scroll.dart';
import '../catalog_strings.dart';
import '../state/selection.dart';
import '../widgets/kit.dart';
import '../widgets/product_scope.dart';
import '../../../engine/app_icons.dart';

/// Layouts of `product.gallery` (docs/PRODUCT_LAYOUTS.md §1); any other value is the default `carousel`.
const _galleryLayouts = {'carousel', 'thumbs', 'grid', 'peek', 'rail', 'mosaic'};

/// Share of the width an active `peek` page takes (the next one shows in the rest).
const double _peekFraction = 0.88;

/// Edge of a thumbnail of the vertical rail.
const double _railThumb = 64;

Widget buildProductGallery(BuildContext context, NodeContext n) {
  final p = n.productScope;
  if (p == null) return const SizedBox.shrink();
  final rawLayout = n.option('layout', fallback: 'carousel');
  final layout = _galleryLayouts.contains(rawLayout) ? rawLayout : 'carousel';
  // `gap` 0..24 [8]; a node that does not carry it keeps the look it always had (the grid's 4 px)
  final gapProp = n.number('gap', fallback: 8).toDouble();
  final gap = (propGiven(n, 'gap') && gapProp.isFinite ? gapProp : (layout == 'grid' ? 4.0 : 8.0)).clamp(0.0, 24.0).toDouble();
  final aspect = n.number('aspectRatio', fallback: 1).toDouble();
  return n.styled(ProductGalleryView(
    product: p,
    n: n,
    layout: layout,
    aspect: (aspect.isFinite ? aspect : 1).clamp(0.5, 2).toDouble(),
    indicator: n.option('indicator', fallback: 'dots'),
    zoom: n.flag('zoom', fallback: true),
    fit: n.option('fit', fallback: 'cover') == 'contain' ? BoxFit.contain : BoxFit.cover,
    gap: gap,
    thumbsEnd: n.option('thumbsPosition', fallback: 'bottom') == 'end',
    parallax: n.flag('parallax'),
  ));
}

List<Img> _baseImages(Product p) {
  final list = p is ProductDetail && p.gallery.isNotEmpty ? p.gallery : (p.images.isNotEmpty ? p.images : [?p.image]);
  final seen = <String>{};
  return [for (final i in list) if (seen.add(i.url)) i];
}

class ProductGalleryView extends ConsumerStatefulWidget {
  const ProductGalleryView({
    super.key,
    required this.product,
    required this.n,
    this.layout = 'carousel',
    this.aspect = 1,
    this.indicator = 'dots',
    this.zoom = true,
    this.fit = BoxFit.cover,
    this.gap = 8,
    this.thumbsEnd = false,
    this.parallax = false,
  });
  final Product product;
  final NodeContext n;
  final String layout;
  final double aspect;
  final String indicator;
  final bool zoom;
  /// cover | contain (letterboxed on the theme's surface-alt colour)
  final BoxFit fit;
  /// space between thumbnails / grid cells / peek pages / mosaic tiles (0..24)
  final double gap;
  /// `thumbs` layout: the strip stands on the end side instead of below
  final bool thumbsEnd;
  /// the main picture moves at half the page's scroll speed (needs the screen's scroll offset; ignored without it)
  final bool parallax;
  @override
  ConsumerState<ProductGalleryView> createState() => _ProductGalleryViewState();
}

class _ProductGalleryViewState extends ConsumerState<ProductGalleryView> {
  late PageController _page = PageController(viewportFraction: _fractionOf(widget.layout));
  final ScrollController _rail = ScrollController();
  int _index = 0;

  static double _fractionOf(String layout) => layout == 'peek' ? _peekFraction : 1;

  @override
  void didUpdateWidget(ProductGalleryView old) {
    super.didUpdateWidget(old);
    if (_fractionOf(old.layout) != _fractionOf(widget.layout)) {
      _page.dispose();
      _page = PageController(viewportFraction: _fractionOf(widget.layout), initialPage: _index);
    }
  }

  @override
  void dispose() {
    _page.dispose();
    _rail.dispose();
    super.dispose();
  }

  bool get _reduceMotion => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  void _goTo(int i) {
    if (!_page.hasClients) return;
    if (_reduceMotion) {
      _page.jumpToPage(i);
    } else {
      _page.animateToPage(i, duration: const Duration(milliseconds: 320), curve: Curves.easeOutCubic);
    }
  }

  /// Keeps the selected thumbnail of the vertical rail in view.
  void _railFollow(int i) {
    if (!_rail.hasClients) return;
    final pos = _rail.position;
    final top = i * (_railThumb + widget.gap);
    final double? target = top < pos.pixels ? top : (top + _railThumb > pos.pixels + pos.viewportDimension ? top + _railThumb - pos.viewportDimension : null);
    if (target == null) return;
    final to = target.clamp(pos.minScrollExtent, pos.maxScrollExtent).toDouble();
    if (_reduceMotion) {
      _rail.jumpTo(to);
    } else {
      _rail.animateTo(to, duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
    }
  }

  void _onPage(int i) {
    setState(() => _index = i);
    _railFollow(i);
  }

  void _openViewer(List<Img> imgs, int i) {
    if (!widget.zoom || imgs.isEmpty) return;
    Navigator.of(context).push(PageRouteBuilder<void>(
      opaque: false,
      barrierDismissible: true,
      pageBuilder: (_, _, _) => GalleryViewer(images: imgs, initial: i),
      transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
    ));
  }

  /// `parallax`: [media] translates down by half the page's scroll offset inside a clip (see `ParallaxBox`).
  Widget _parallax(Widget media) {
    final offset = widget.parallax ? ScreenScroll.maybeOf(context) : null;
    if (offset == null) return media;
    return ClipRect(child: ParallaxBox(offset: offset, topTolerance: MediaQuery.maybePaddingOf(context)?.top ?? 0, child: RepaintBoundary(child: media)));
  }

  /// One picture, filling its box (parents give it the size); `contain` letterboxes on surface-alt.
  Widget _picture(Img img, {double? aspect, double radius = 0, double iconSize = 28}) =>
      CatalogImage(img: img, aspect: aspect, radius: radius, fit: widget.fit, iconSize: iconSize, semanticLabel: img.alt.isNotEmpty ? img.alt : widget.product.name, letterbox: widget.fit == BoxFit.contain ? context.tokens.surfaceAlt : null);

  @override
  Widget build(BuildContext context) {
    final p = widget.product;
    final sel = p is ProductDetail ? watchSelection(ref, p) : null;
    final base = _baseImages(p);
    final varImg = sel?.image;
    var imgs = base;
    if (varImg != null && !base.any((i) => i.url == varImg.url || (i.id != null && i.id == varImg.id))) imgs = [varImg, ...base];
    if (p is ProductDetail) {
      ref.listen<Img?>(productSelectionProvider(ProductKey(p)).select((s) => s.image), (prev, next) {
        if (next == null || next.url == prev?.url) return;
        final at = imgs.indexWhere((i) => i.url == next.url || (i.id != null && i.id == next.id));
        if (at >= 0) WidgetsBinding.instance.addPostFrameCallback((_) => _goTo(at));
      });
    }
    if (imgs.isEmpty) return CatalogImage(img: null, aspect: widget.aspect, semanticLabel: p.name, iconSize: 48);
    final video = p is ProductDetail && isSafeUrl(p.videoUrl, webOnly: true) ? p.videoUrl : null;
    final current = _index.clamp(0, imgs.length - 1);

    // a single picture is just that picture, whatever the layout (no rail, indicator or peek)
    final layout = imgs.length < 2 && widget.layout != 'grid' ? 'carousel' : widget.layout;
    switch (layout) {
      case 'grid':
        return _grid(imgs, video);
      case 'peek':
        return _peek(imgs, video, current);
      case 'rail':
        return _railLayout(imgs, video, current, railAtStart: true);
      case 'mosaic':
        return _mosaic(imgs, video);
      case 'thumbs':
        return widget.thumbsEnd ? _railLayout(imgs, video, current, railAtStart: false) : _thumbsBelow(imgs, video, current);
      default:
        return _pager(imgs, video, current, indicators: true);
    }
  }

  // ------------------------------------------------------------------------------------------------ grid
  Widget _grid(List<Img> imgs, String? video) {
    final shown = imgs.take(5).toList();
    final g = widget.gap;
    return _parallax(Column(mainAxisSize: MainAxisSize.min, children: [
      _tile(imgs, 0, aspect: widget.aspect),
      if (shown.length > 1) SizedBox(height: g),
      for (var r = 1; r < shown.length; r += 2)
        Padding(
          padding: EdgeInsetsDirectional.only(bottom: g),
          child: Row(children: [
            Expanded(child: _tile(imgs, r, aspect: widget.aspect)),
            SizedBox(width: g),
            Expanded(child: r + 1 < shown.length ? _tile(imgs, r + 1, aspect: widget.aspect) : const SizedBox.shrink()),
          ]),
        ),
      if (video != null) Align(alignment: AlignmentDirectional.centerStart, child: _VideoChip(url: video)),
    ]));
  }

  Widget _tile(List<Img> imgs, int i, {required double aspect}) => Semantics(
        button: widget.zoom,
        label: ct(context, 'imageN', args: {'n': i + 1, 'total': imgs.length}),
        child: GestureDetector(onTap: () => _openViewer(imgs, i), child: _picture(imgs[i], aspect: aspect)),
      );

  // ------------------------------------------------------------------------------------------------ carousel (and its thumbs variants)
  /// A pager of the full width its parent gives, with the page indicator ([indicators]) and the zoom button.
  Widget _pager(List<Img> imgs, String? video, int current, {required bool indicators, bool zoomButton = true}) {
    final t = context.tokens;
    final showIndicator = indicators && imgs.length > 1 && widget.indicator != 'none';
    return AspectRatio(
      aspectRatio: widget.aspect,
      child: Stack(children: [
        Positioned.fill(
          child: _parallax(
            ColoredBox(
              color: widget.fit == BoxFit.contain ? t.surfaceAlt : t.surface,
              child: PageView.builder(
                controller: _page,
                itemCount: imgs.length,
                onPageChanged: _onPage,
                itemBuilder: (context, i) => Semantics(
                  label: ct(context, 'imageN', args: {'n': i + 1, 'total': imgs.length}),
                  button: widget.zoom,
                  child: GestureDetector(
                    onTap: () => _openViewer(imgs, i),
                    child: _picture(imgs[i]),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (showIndicator)
          PositionedDirectional(
            start: widget.indicator == 'number' ? null : 0,
            end: 0,
            bottom: 0,
            child: Padding(padding: const EdgeInsetsDirectional.all(10), child: _Indicator(kind: widget.indicator, count: imgs.length, index: current)),
          ),
        if (widget.zoom && zoomButton)
          // bottom corner: the top of a full-bleed gallery sits under the status bar and the transparent app bar's icons
          PositionedDirectional(
            bottom: 4,
            end: widget.indicator == 'number' ? null : 4,
            start: widget.indicator == 'number' ? 4 : null,
            child: RoundIconButton(icon: AppIcons.zoomOutMapRounded, size: 18, label: ct(context, 'zoom'), background: t.background.withValues(alpha: 0.85), onTap: () => _openViewer(imgs, current)),
          ),
        if (video != null) PositionedDirectional(start: 8, bottom: showIndicator ? 36 : 8, child: _VideoChip(url: video)),
      ]),
    );
  }

  Widget _thumbsBelow(List<Img> imgs, String? video, int current) {
    final t = context.tokens;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      _pager(imgs, video, current, indicators: false),
      SizedBox(height: widget.gap),
      SizedBox(
        height: 60,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 12),
          itemCount: imgs.length,
          separatorBuilder: (_, _) => SizedBox(width: widget.gap),
          itemBuilder: (context, i) {
            final on = i == current;
            return Semantics(
              button: true,
              onTap: () => _goTo(i),
              selected: on,
              label: ct(context, 'imageN', args: {'n': i + 1, 'total': imgs.length}),
              excludeSemantics: true,
              child: GestureDetector(
                onTap: () => _goTo(i),
                child: Container(
                  width: 60,
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: on ? t.primary : t.border, width: on ? 2 : 1)),
                  padding: const EdgeInsetsDirectional.all(2),
                  child: _picture(imgs[i], aspect: 1, radius: 8, iconSize: 16),
                ),
              ),
            );
          },
        ),
      ),
    ]);
  }

  // ------------------------------------------------------------------------------------------------ peek
  Widget _peek(List<Img> imgs, String? video, int current) {
    final t = context.tokens;
    final gap = widget.gap;
    return LayoutBuilder(builder: (context, c) {
      final w = c.hasBoundedWidth ? c.maxWidth : MediaQuery.sizeOf(context).width;
      // each page is `aspectRatio` shaped; the next one shows in the 12 % to its end side
      final h = math.max(1.0, (w * _peekFraction - gap) / widget.aspect);
      final showIndicator = widget.indicator != 'none';
      return SizedBox(
        height: h,
        child: Stack(children: [
          Positioned.fill(
            child: _parallax(
              PageView.builder(
                controller: _page,
                padEnds: false,
                itemCount: imgs.length,
                onPageChanged: _onPage,
                itemBuilder: (context, i) => Semantics(
                  label: ct(context, 'imageN', args: {'n': i + 1, 'total': imgs.length}),
                  button: widget.zoom,
                  child: GestureDetector(
                    onTap: () => _openViewer(imgs, i),
                    child: Padding(
                      padding: EdgeInsetsDirectional.only(end: gap),
                      child: ColoredBox(color: t.surface, child: _picture(imgs[i], radius: 0)),
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (showIndicator)
            PositionedDirectional(
              start: 0,
              end: widget.indicator == 'number' ? null : w * (1 - _peekFraction),
              bottom: 0,
              child: Padding(padding: const EdgeInsetsDirectional.all(10), child: _Indicator(kind: widget.indicator, count: imgs.length, index: current)),
            ),
          if (video != null) PositionedDirectional(start: 8, bottom: showIndicator ? 36 : 8, child: _VideoChip(url: video)),
        ]),
      );
    });
  }

  // ------------------------------------------------------------------------------------------------ rail (thumbs at the start / end side)
  Widget _railLayout(List<Img> imgs, String? video, int current, {required bool railAtStart}) {
    final gap = widget.gap;
    return LayoutBuilder(builder: (context, c) {
      final w = c.hasBoundedWidth ? c.maxWidth : MediaQuery.sizeOf(context).width;
      final bigW = math.max(80.0, w - _railThumb - gap);
      final bigH = bigW / widget.aspect;
      // up to five thumbnails are in view; the rail scrolls when the pictures are more (or the big picture is shorter)
      final fit = math.min(imgs.length, 5);
      final railH = math.min(bigH, fit * _railThumb + (fit - 1) * gap);
      final rail = SizedBox(
        width: _railThumb,
        height: railH,
        child: ListView.separated(
          controller: _rail,
          primary: false,
          padding: EdgeInsets.zero,
          physics: const ClampingScrollPhysics(),
          itemCount: imgs.length,
          separatorBuilder: (_, _) => SizedBox(height: gap),
          itemBuilder: (context, i) => _railItem(imgs, i, i == current),
        ),
      );
      final big = Expanded(child: _pager(imgs, video, current, indicators: false));
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: railAtStart ? [rail, SizedBox(width: gap), big] : [big, SizedBox(width: gap), rail],
      );
    });
  }

  Widget _railItem(List<Img> imgs, int i, bool on) {
    final t = context.tokens;
    return Semantics(
      button: true,
      onTap: () => _goTo(i),
      selected: on,
      label: ct(context, 'imageN', args: {'n': i + 1, 'total': imgs.length}),
      excludeSemantics: true,
      child: GestureDetector(
        onTap: () => _goTo(i),
        child: Container(
          key: ValueKey('gallery.thumb.$i'),
          width: _railThumb,
          height: _railThumb,
          // the box keeps its size: the selected 2 px accent border takes one pixel of the padding
          padding: EdgeInsetsDirectional.all(on ? 1 : 2),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: on ? t.primary : t.border, width: on ? 2 : 1)),
          child: _picture(imgs[i], aspect: 1, radius: 7, iconSize: 16),
        ),
      ),
    );
  }

  // ------------------------------------------------------------------------------------------------ mosaic
  Widget _mosaic(List<Img> imgs, String? video) {
    final gap = widget.gap;
    final t = context.tokens;
    final more = imgs.length - 3;
    Widget tile(int i, {Widget? overlay}) => Semantics(
          button: widget.zoom,
          label: ct(context, 'imageN', args: {'n': i + 1, 'total': imgs.length}),
          child: GestureDetector(
            onTap: () => _openViewer(imgs, i),
            child: Stack(fit: StackFit.expand, children: [
              ColoredBox(color: t.surface, child: _picture(imgs[i], radius: 0)),
              ?overlay,
            ]),
          ),
        );
    return LayoutBuilder(builder: (context, c) {
      final w = c.hasBoundedWidth ? c.maxWidth : MediaQuery.sizeOf(context).width;
      final h = math.max(1.0, w / widget.aspect);
      final plus = more > 0
          ? ExcludeSemantics(
              child: ColoredBox(
                color: const Color(0x8C000000),
                child: Center(child: Text('+$more', textDirection: TextDirection.ltr, style: t.text('headline').copyWith(color: const Color(0xFFFFFFFF), fontWeight: FontWeight.w700))),
              ),
            )
          : null;
      final mosaic = SizedBox(
        height: h,
        child: Row(children: [
          Expanded(flex: 2, child: tile(0)),
          SizedBox(width: gap),
          Expanded(
            child: Column(children: [
              Expanded(child: tile(1)),
              if (imgs.length > 2) ...[SizedBox(height: gap), Expanded(child: tile(2, overlay: plus))],
            ]),
          ),
        ]),
      );
      return Column(mainAxisSize: MainAxisSize.min, children: [
        _parallax(mosaic),
        if (video != null) Align(alignment: AlignmentDirectional.centerStart, child: _VideoChip(url: video)),
      ]);
    });
  }
}

class _Indicator extends StatelessWidget {
  const _Indicator({required this.kind, required this.count, required this.index});
  final String kind;
  final int count;
  final int index;
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    if (kind == 'number') {
      return DecoratedBox(
        decoration: BoxDecoration(color: const Color(0xFF000000).withValues(alpha: 0.55), borderRadius: BorderRadius.circular(999)),
        child: Padding(padding: const EdgeInsetsDirectional.symmetric(horizontal: 10, vertical: 4), child: Text('${index + 1}/$count', style: t.text('caption').copyWith(color: const Color(0xFFFFFFFF)))),
      );
    }
    return ExcludeSemantics(
      child: Row(mainAxisAlignment: MainAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
        for (var i = 0; i < count; i++)
          AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            margin: const EdgeInsetsDirectional.symmetric(horizontal: 3),
            width: i == index ? 18 : 7,
            height: 7,
            decoration: BoxDecoration(color: i == index ? t.primary : t.textMuted.withValues(alpha: 0.45), borderRadius: BorderRadius.circular(4)),
          ),
      ]),
    );
  }
}

class _VideoChip extends StatelessWidget {
  const _VideoChip({required this.url});
  final String url;
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Semantics(
      button: true,
      onTap: () => context.nav.openUrl(url, inApp: false),
      label: ct(context, 'playVideo'),
      excludeSemantics: true,
      child: SizedBox(
        height: kTap,
        child: Center(
          child: Material(
            color: t.background.withValues(alpha: 0.9),
            shape: const StadiumBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => context.nav.openUrl(url, inApp: false),
              child: Padding(
                padding: const EdgeInsetsDirectional.symmetric(horizontal: 12, vertical: 6),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  AppIcon(AppIcons.playCircleFillRounded, size: 20, color: t.primary),
                  const SizedBox(width: 6),
                  Text(ct(context, 'playVideo'), style: t.text('label').copyWith(color: t.textColor)),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Fullscreen pinch-zoom viewer.
class GalleryViewer extends StatefulWidget {
  const GalleryViewer({super.key, required this.images, this.initial = 0});
  final List<Img> images;
  final int initial;
  @override
  State<GalleryViewer> createState() => _GalleryViewerState();
}

class _GalleryViewerState extends State<GalleryViewer> {
  late final PageController _page = PageController(initialPage: widget.initial);
  late int _index = widget.initial;
  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Material(
      color: t.background,
      child: SafeArea(
        child: Stack(children: [
          PageView.builder(
            controller: _page,
            itemCount: widget.images.length,
            onPageChanged: (i) => setState(() => _index = i),
            itemBuilder: (context, i) => InteractiveViewer(
              minScale: 1,
              maxScale: 4,
              child: Center(child: CatalogImage(img: widget.images[i], aspect: widget.images[i].aspect(1), fit: BoxFit.contain)),
            ),
          ),
          PositionedDirectional(top: 4, end: 4, child: RoundIconButton(icon: AppIcons.closeRounded, label: ct(context, 'close'), onTap: () => Navigator.of(context).maybePop())),
          if (widget.images.length > 1)
            PositionedDirectional(
              bottom: 16,
              start: 0,
              end: 0,
              child: Center(child: Text('${_index + 1} / ${widget.images.length}', style: t.text('label').copyWith(color: t.textMuted))),
            ),
        ]),
      ),
    );
  }
}
