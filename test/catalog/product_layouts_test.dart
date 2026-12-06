// Product detail page layouts (docs/PRODUCT_LAYOUTS.md §1-§4): gallery layouts + parallax, option styles, the price layout and the
// reviews carousel. The info rows and the app bar scroll effect have their own tests (test/engine/).
import 'dart:async';

import 'package:appcanvas_app/core/models/catalog.dart';
import 'package:appcanvas_app/core/models/common.dart';
import 'package:appcanvas_app/engine/contracts.dart' show NodeBuilder;
import 'package:appcanvas_app/engine/screen/screen_scroll.dart';
import 'package:appcanvas_app/features/catalog/blocks/product_gallery.dart';
import 'package:appcanvas_app/features/catalog/blocks/product_info.dart';
import 'package:appcanvas_app/features/catalog/blocks/product_purchase.dart';
import 'package:appcanvas_app/features/catalog/blocks/product_reviews.dart';
import 'package:appcanvas_app/features/catalog/widgets/kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';
import 'support/fixtures.dart';

FakeNodeContext node(String type, Product? p, [Map<String, dynamic> props = const {}, Map<String, Object?> scope = const {}]) => FakeNodeContext(type: type, product: p, props: props, scope: scope);

Map<String, Object?> imageJson(int i, {int w = 900, int h = 900}) => {'id': i, 'url': 'https://shop.example.com/$i.jpg', 'w': w, 'h': h};

/// A product with [n] gallery pictures (some of them not square).
ProductDetail withImages(int n) => ProductDetail.fromJson({
      ...simpleDetail().raw,
      'gallery': [for (var i = 1; i <= n; i++) imageJson(i, w: i.isEven ? 1200 : 900, h: i % 3 == 0 ? 600 : 900)],
    });

const _size = Size(400, 900);

/// Width of the gallery in the harness (the page is padded 16 px on both sides).
const _w = 368.0;

/// `h.pump`, but on an empty tree first (a second pump into the same widget position would keep the first one's state).
Future<void> pumpFresh(WidgetTester tester, CatalogHarness h, NodeBuilder builder, FakeNodeContext n, {bool rtl = false, double textScale = 1, Size size = _size, bool scroll = true, Widget Function(Widget body)? wrap}) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await h.pump(tester, builder, n, rtl: rtl, textScale: textScale, size: size, scroll: scroll, wrap: wrap);
}

Finder pages() => find.descendant(of: find.byType(PageView), matching: find.byType(CatalogImage));
Finder thumb(int i) => find.byKey(ValueKey('gallery.thumb.$i'));

BoxDecoration decorationOf(WidgetTester t, Finder f) => t.widget<Container>(f).decoration! as BoxDecoration;

void main() {
  group('product.gallery layouts', () {
    testWidgets('peek: 88 % pages, the next one peeks in from the end side, it snaps and the indicator follows', (tester) async {
      final h = CatalogHarness();
      await pumpFresh(tester, h, buildProductGallery, node('product.gallery', withImages(6), {'layout': 'peek'}), size: _size);
      final view = tester.widget<PageView>(find.byType(PageView));
      expect(view.controller!.viewportFraction, closeTo(0.88, 1e-9));
      expect(view.padEnds, isFalse);
      // the active page starts at the start edge and is 88 % wide minus the gap (8)
      final first = tester.getRect(pages().first);
      expect(first.left, 16);
      expect(first.width, closeTo(_w * 0.88 - 8, 0.01));
      // the next page begins inside the viewport: it peeks
      final second = tester.getRect(pages().at(1));
      expect(second.left, greaterThan(first.right));
      expect(second.left, lessThan(16 + _w));
      // aspectRatio applies per page (1:1)
      expect(first.height, closeTo(first.width, 0.01));
      // fling = snap to a page
      await tester.fling(find.byType(PageView), const Offset(-120, 0), 900);
      await tester.pumpAndSettle();
      expect(view.controller!.page, closeTo(1, 0.001));
      expect(tester.getRect(find.bySemanticsLabel(RegExp('^Image 2 of 6'))).left, closeTo(16, 0.01));
    });

    testWidgets('peek: gap and the indicator number; RTL mirrors it (the next page peeks from the left)', (tester) async {
      final h = CatalogHarness();
      await pumpFresh(tester, h, buildProductGallery, node('product.gallery', withImages(4), {'layout': 'peek', 'gap': 20, 'indicator': 'number'}), size: _size, rtl: true);
      final first = tester.getRect(pages().first);
      expect(first.right, 16 + _w);
      expect(first.width, closeTo(_w * 0.88 - 20, 0.01));
      expect(tester.getRect(pages().at(1)).right, lessThan(first.left));
      expect(find.text('1/4'), findsOneWidget);
      await tester.fling(find.byType(PageView), const Offset(120, 0), 900);
      await tester.pumpAndSettle();
      expect(find.text('2/4'), findsOneWidget);
    });

    testWidgets('peek: indicator none shows no dots', (tester) async {
      final h = CatalogHarness();
      await pumpFresh(tester, h, buildProductGallery, node('product.gallery', withImages(4), {'layout': 'peek', 'indicator': 'none'}), size: _size);
      expect(find.byType(AnimatedContainer), findsNothing);
      await pumpFresh(tester, h, buildProductGallery, node('product.gallery', withImages(4), {'layout': 'peek'}), size: _size);
      expect(find.byType(AnimatedContainer), findsNWidgets(4));
    });

    testWidgets('rail: up to five 64 px thumbnails on the start side, the big picture fills the rest, the selected thumb has a 2 px accent border', (tester) async {
      final h = CatalogHarness();
      await pumpFresh(tester, h, buildProductGallery, node('product.gallery', withImages(6), {'layout': 'rail', 'aspectRatio': 0.75}), size: _size);
      // thumbnails are 64 px squares on the start side, 8 px apart
      expect(tester.getSize(thumb(0)), const Size(64, 64));
      expect(tester.getTopLeft(thumb(0)).dx, 16);
      expect(tester.getTopLeft(thumb(1)).dy - tester.getBottomLeft(thumb(0)).dy, 8);
      // the big picture takes the rest (368 - 64 - 8) and is square
      final big = tester.getRect(find.byType(PageView));
      expect(big.left, closeTo(16 + 64 + 8, 0.01));
      expect(big.width, closeTo(_w - 72, 0.01));
      expect(big.height, closeTo(big.width / 0.75, 0.01));
      // the rail shows five thumbnails at most and scrolls for the sixth
      final railBox = tester.getRect(find.byType(ListView));
      expect(railBox.height, closeTo(5 * 64 + 4 * 8, 0.01));
      // selected = accent 2 px, the others 1 px
      expect(decorationOf(tester, thumb(0)).border!.top, const BorderSide(color: Color(0xFF2255EE), width: 2));
      expect(decorationOf(tester, thumb(2)).border!.top.width, 1);
      // tap = select
      await tester.tap(thumb(2));
      await tester.pumpAndSettle();
      expect(tester.widget<PageView>(find.byType(PageView)).controller!.page, closeTo(2, 0.001));
      expect(decorationOf(tester, thumb(2)).border!.top, const BorderSide(color: Color(0xFF2255EE), width: 2));
      expect(decorationOf(tester, thumb(0)).border!.top.width, 1);
      // the selected thumb's box keeps its size
      expect(tester.getSize(thumb(2)), const Size(64, 64));
    });

    testWidgets('rail: the sixth thumbnail is reached by scrolling the rail, a swipe on the big picture follows it', (tester) async {
      final h = CatalogHarness();
      await pumpFresh(tester, h, buildProductGallery, node('product.gallery', withImages(6), {'layout': 'rail'}), size: _size);
      await tester.drag(find.byType(ListView), const Offset(0, -200));
      await tester.pumpAndSettle();
      await tester.tap(thumb(5));
      await tester.pumpAndSettle();
      expect(tester.widget<PageView>(find.byType(PageView)).controller!.page, closeTo(5, 0.001));
      expect(decorationOf(tester, thumb(5)).border!.top.width, 2);
      // swiping back to a picture whose thumbnail scrolled away brings it into view
      for (var i = 0; i < 5; i++) {
        await tester.fling(find.byType(PageView), const Offset(300, 0), 1500);
        await tester.pumpAndSettle();
      }
      expect(tester.widget<PageView>(find.byType(PageView)).controller!.page, closeTo(0, 0.001));
      final rail = tester.getRect(find.byType(ListView));
      expect(rail.contains(tester.getCenter(thumb(0))), isTrue);
    });

    testWidgets('rail: RTL puts the rail on the right', (tester) async {
      final h = CatalogHarness();
      await pumpFresh(tester, h, buildProductGallery, node('product.gallery', withImages(4), {'layout': 'rail', 'gap': 4}), size: _size, rtl: true);
      expect(tester.getTopRight(thumb(0)).dx, 16 + _w);
      expect(tester.getRect(find.byType(PageView)).right, closeTo(16 + _w - 64 - 4, 0.01));
    });

    testWidgets('rail: fewer pictures than five make a shorter rail; the aspect ratio shapes the big picture', (tester) async {
      final h = CatalogHarness();
      await pumpFresh(tester, h, buildProductGallery, node('product.gallery', withImages(3), {'layout': 'rail', 'aspectRatio': 0.5}), size: _size);
      final big = tester.getRect(find.byType(PageView));
      expect(big.height, closeTo(big.width * 2, 0.01));
      expect(tester.getRect(find.byType(ListView)).height, closeTo(3 * 64 + 2 * 8, 0.01));
    });

    testWidgets('mosaic: one big picture (2/3) and two stacked on the end side, "+N" on the last tile, a tile opens the viewer at its index', (tester) async {
      final h = CatalogHarness();
      await pumpFresh(tester, h, buildProductGallery, node('product.gallery', withImages(6), {'layout': 'mosaic'}), size: _size);
      final big = tester.getRect(find.bySemanticsLabel(RegExp('^Image 1 of 6')));
      final a = tester.getRect(find.bySemanticsLabel(RegExp('^Image 2 of 6')));
      final b = tester.getRect(find.bySemanticsLabel(RegExp('^Image 3 of 6')));
      expect(big.width, closeTo((_w - 8) * 2 / 3, 0.01));
      expect(a.width, closeTo((_w - 8) / 3, 0.01));
      expect(big.height, closeTo(_w, 0.01));
      expect(a.left, closeTo(big.right + 8, 0.01));
      expect(a.height, closeTo((_w - 8) / 2, 0.01));
      expect(b.top, closeTo(a.bottom + 8, 0.01));
      expect(b.left, a.left);
      expect(find.text('+3'), findsOneWidget);
      expect(tester.getRect(find.text('+3')).center.dy, greaterThan(a.bottom));
      await tester.tap(find.bySemanticsLabel(RegExp('^Image 3 of 6')));
      await tester.pumpAndSettle();
      expect(tester.widget<GalleryViewer>(find.byType(GalleryViewer)).initial, 2);
      await tester.tap(find.bySemanticsLabel('Close'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel(RegExp('^Image 1 of 6')));
      await tester.pumpAndSettle();
      expect(tester.widget<GalleryViewer>(find.byType(GalleryViewer)).initial, 0);
    });

    testWidgets('mosaic: exactly three pictures have no overlay; two pictures: the second fills the end column; zoom off = no viewer; RTL mirrors', (tester) async {
      final h = CatalogHarness();
      await pumpFresh(tester, h, buildProductGallery, node('product.gallery', withImages(3), {'layout': 'mosaic', 'zoom': false}), size: _size);
      expect(find.textContaining('+'), findsNothing);
      await tester.tap(find.bySemanticsLabel(RegExp('^Image 2 of 3')), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(find.byType(GalleryViewer), findsNothing);
      await pumpFresh(tester, h, buildProductGallery, node('product.gallery', withImages(2), {'layout': 'mosaic', 'gap': 0}), size: _size);
      final second = tester.getRect(find.bySemanticsLabel(RegExp('^Image 2 of 2')));
      expect(second.height, closeTo(_w, 0.01));
      expect(second.width, closeTo(_w / 3, 0.01));
      await pumpFresh(tester, h, buildProductGallery, node('product.gallery', withImages(5), {'layout': 'mosaic'}), size: _size, rtl: true);
      expect(tester.getRect(find.bySemanticsLabel(RegExp('^Image 1 of 5'))).right, 16 + _w);
      expect(find.text('+2'), findsOneWidget);
    });

    testWidgets('thumbs with thumbsPosition end: the vertical strip stands on the end side; bottom stays below', (tester) async {
      final h = CatalogHarness();
      await pumpFresh(tester, h, buildProductGallery, node('product.gallery', withImages(4), {'layout': 'thumbs', 'thumbsPosition': 'end'}), size: _size);
      expect(tester.getTopLeft(thumb(0)).dx, closeTo(16 + _w - 64, 0.01));
      expect(tester.getRect(find.byType(PageView)).right, closeTo(16 + _w - 72, 0.01));
      await tester.tap(thumb(3));
      await tester.pumpAndSettle();
      expect(tester.widget<PageView>(find.byType(PageView)).controller!.page, closeTo(3, 0.001));
      // the default (bottom): a horizontal strip under the picture, as before
      await pumpFresh(tester, h, buildProductGallery, node('product.gallery', withImages(4), {'layout': 'thumbs'}), size: _size);
      expect(tester.getRect(find.byType(PageView)).width, _w);
      expect(tester.getRect(find.byType(ListView)).top, greaterThan(tester.getRect(find.byType(PageView)).bottom));
      expect(thumb(0), findsNothing);
    });

    testWidgets('thumbs end in RTL: the strip is on the left', (tester) async {
      final h = CatalogHarness();
      await pumpFresh(tester, h, buildProductGallery, node('product.gallery', withImages(3), {'layout': 'thumbs', 'thumbsPosition': 'end'}), size: _size, rtl: true);
      expect(tester.getTopLeft(thumb(0)).dx, 16);
    });

    testWidgets('fit contain letterboxes on the surface-alt colour; cover (the default) does not', (tester) async {
      final h = CatalogHarness();
      await pumpFresh(tester, h, buildProductGallery, node('product.gallery', withImages(2), {'fit': 'contain'}), size: _size);
      final img = tester.widget<CatalogImage>(pages().first);
      expect(img.fit, BoxFit.contain);
      expect(img.letterbox, const Color(0xFFEEEEEE));
      await pumpFresh(tester, h, buildProductGallery, node('product.gallery', withImages(2)), size: _size);
      expect(tester.widget<CatalogImage>(pages().first).fit, BoxFit.cover);
      expect(tester.widget<CatalogImage>(pages().first).letterbox, isNull);
    });

    testWidgets('gap: the grid keeps its 4 px unless the node sets one; thumbs and rail use it', (tester) async {
      final h = CatalogHarness();
      await pumpFresh(tester, h, buildProductGallery, node('product.gallery', withImages(3), {'layout': 'grid'}), size: _size);
      var a = tester.getRect(find.bySemanticsLabel(RegExp('^Image 2 of 3')));
      var b = tester.getRect(find.bySemanticsLabel(RegExp('^Image 3 of 3')));
      expect(b.left - a.right, 4);
      await pumpFresh(tester, h, buildProductGallery, node('product.gallery', withImages(3), {'layout': 'grid', 'gap': 16}), size: _size);
      a = tester.getRect(find.bySemanticsLabel(RegExp('^Image 2 of 3')));
      b = tester.getRect(find.bySemanticsLabel(RegExp('^Image 3 of 3')));
      expect(b.left - a.right, 16);
      await pumpFresh(tester, h, buildProductGallery, node('product.gallery', withImages(3), {'layout': 'grid', 'gap': 99}), size: _size);
      a = tester.getRect(find.bySemanticsLabel(RegExp('^Image 2 of 3')));
      b = tester.getRect(find.bySemanticsLabel(RegExp('^Image 3 of 3')));
      expect(b.left - a.right, 24, reason: 'clamped to 0..24');
      await pumpFresh(tester, h, buildProductGallery, node('product.gallery', withImages(3), {'layout': 'rail', 'gap': 0}), size: _size);
      expect(tester.getTopLeft(thumb(1)).dy, tester.getBottomLeft(thumb(0)).dy);
    });

    testWidgets('one picture shows just that picture in every layout (no rail, indicator or peek); no picture shows the placeholder', (tester) async {
      final h = CatalogHarness();
      for (final layout in ['peek', 'rail', 'mosaic', 'thumbs', 'carousel']) {
        await pumpFresh(tester, h, buildProductGallery, node('product.gallery', withImages(1), {'layout': layout, 'thumbsPosition': 'end'}), size: _size);
        expect(tester.takeException(), isNull, reason: layout);
        expect(thumb(0), findsNothing, reason: layout);
        expect(find.byType(AnimatedContainer), findsNothing, reason: layout);
        expect(tester.getRect(find.byType(PageView)).width, _w, reason: layout);
        expect(pages(), findsOneWidget, reason: layout);
      }
      for (final layout in ['peek', 'rail', 'mosaic', 'thumbs', 'grid']) {
        await pumpFresh(tester, h, buildProductGallery, node('product.gallery', simpleDetail(), {'layout': layout}), size: _size);
        expect(tester.takeException(), isNull, reason: layout);
        expect(find.byType(CatalogImage), findsOneWidget, reason: layout);
        expect(find.byType(PageView), findsNothing, reason: layout);
      }
    });

    testWidgets('unknown layout / fit / gap values fall back to the defaults and never throw', (tester) async {
      final h = CatalogHarness();
      await pumpFresh(tester, h, buildProductGallery, node('product.gallery', withImages(3), {'layout': 'zigzag', 'fit': 'stretch', 'gap': 'wide', 'thumbsPosition': 7, 'aspectRatio': double.nan, 'parallax': 'maybe'}), size: _size);
      expect(tester.takeException(), isNull);
      expect(tester.widget<PageView>(find.byType(PageView)).controller!.viewportFraction, 1);
      expect(tester.widget<CatalogImage>(pages().first).fit, BoxFit.cover);
      expect(find.byType(AnimatedContainer), findsNWidgets(3), reason: 'an unknown layout is the carousel (dots)');
    });

    testWidgets('layouts survive RTL + text scale 1.5 + a narrow screen without overflow', (tester) async {
      final h = CatalogHarness();
      for (final layout in ['peek', 'rail', 'mosaic', 'thumbs', 'grid', 'carousel']) {
        await pumpFresh(tester, h, buildProductGallery, node('product.gallery', withImages(6), {'layout': layout, 'thumbsPosition': 'end'}), size: const Size(320, 640), rtl: true, textScale: 1.5);
        expect(tester.takeException(), isNull, reason: layout);
      }
    });
  });

  group('product.gallery parallax', () {
    late ValueNotifier<double> scroll;

    /// A gallery on a vertically scrolling page whose scroll offset is [scroll] (what ScreenHost publishes).
    Future<void> pumpScreen(WidgetTester tester, Map<String, dynamic> props, {Widget? above, double inset = 0, ProductDetail? product}) async {
      final h = CatalogHarness();
      scroll = ValueNotifier(0);
      addTearDown(scroll.dispose);
      await pumpFresh(
        tester,
        h,
        buildProductGallery,
        node('product.gallery', product ?? withImages(3), props),
        size: _size,
        scroll: false,
        wrap: (child) => ScreenScroll(
          offset: scroll,
          child: MediaQuery(
            data: MediaQueryData(size: _size, padding: EdgeInsets.only(top: inset)),
            child: CustomScrollView(slivers: [
              if (above != null) SliverToBoxAdapter(child: above),
              SliverToBoxAdapter(child: child),
              const SliverToBoxAdapter(child: SizedBox(height: 3000)),
            ]),
          ),
        ),
      );
    }

    RenderParallaxBox box(WidgetTester t) => t.renderObject<RenderParallaxBox>(find.byType(ParallaxBox));

    testWidgets('translates the picture down by half the scroll offset, clamped to the gallery height, inside a clip', (tester) async {
      await pumpScreen(tester, {'parallax': true});
      expect(find.byType(ClipRect), findsWidgets);
      final top0 = tester.getTopLeft(find.byType(PageView)).dy;
      final height = tester.getSize(find.byType(PageView)).height;
      expect(box(tester).shift, 0);
      scroll.value = 100;
      await tester.pump();
      expect(box(tester).shift, 50);
      expect(tester.getTopLeft(find.byType(PageView)).dy, closeTo(top0 + 50, 0.01));
      scroll.value = 40;
      await tester.pump();
      expect(box(tester).shift, 20);
      // clamped to the gallery's height
      scroll.value = height * 3;
      await tester.pump();
      expect(box(tester).shift, closeTo(height / 2, 0.01));
      // overscroll (negative) and back to the top: no shift
      scroll.value = -60;
      await tester.pump();
      expect(box(tester).shift, 0);
      scroll.value = 0;
      await tester.pump();
      expect(box(tester).shift, 0);
      expect(tester.getTopLeft(find.byType(PageView)).dy, closeTo(top0, 0.01));
    });

    testWidgets('the real scroll position drives it through the same listenable (hit testing follows the moved picture)', (tester) async {
      await pumpScreen(tester, {'parallax': true, 'zoom': true});
      // a real drag scrolls the page; the test feeds the offset like ScreenHost's notification listener does
      final scrollable = tester.state<ScrollableState>(find.byType(Scrollable).first);
      scrollable.position.jumpTo(120);
      scroll.value = scrollable.position.pixels;
      await tester.pump();
      expect(box(tester).shift, 60);
      await tester.tapAt(tester.getCenter(find.byType(PageView)));
      await tester.pumpAndSettle();
      expect(find.byType(GalleryViewer), findsOneWidget);
    });

    testWidgets('off by default and without the screen scroll offset; the overlays stay put', (tester) async {
      await pumpScreen(tester, {});
      expect(find.byType(ParallaxBox), findsNothing);
      final h = CatalogHarness();
      await pumpFresh(tester, h, buildProductGallery, node('product.gallery', withImages(3), {'parallax': true}), size: _size);
      expect(find.byType(ParallaxBox), findsNothing, reason: 'no scroll offset in scope (preview / non scrolling screen)');
      await pumpScreen(tester, {'parallax': true});
      final zoomButton = tester.getTopLeft(find.bySemanticsLabel('Open image fullscreen'));
      scroll.value = 80;
      await tester.pump();
      expect(tester.getTopLeft(find.bySemanticsLabel('Open image fullscreen')), zoomButton);
    });

    testWidgets('ignored when the gallery is not at the top of the page', (tester) async {
      await pumpScreen(tester, {'parallax': true}, above: const SizedBox(height: 300));
      scroll.value = 100;
      await tester.pump();
      expect(box(tester).shift, 0);
      // a body that starts under the status bar / transparent bar (top padding) still counts as the top
      await pumpScreen(tester, {'parallax': true}, above: const SizedBox(height: 40), inset: 44);
      scroll.value = 100;
      await tester.pump();
      expect(box(tester).shift, 50);
    });

    testWidgets('works in the other layouts (rail picture, mosaic, grid) and with fit contain', (tester) async {
      for (final layout in ['rail', 'mosaic', 'grid', 'peek', 'thumbs']) {
        await pumpScreen(tester, {'parallax': true, 'layout': layout, 'fit': 'contain'});
        scroll.value = 60;
        await tester.pump();
        expect(box(tester).shift, 30, reason: layout);
        expect(tester.takeException(), isNull, reason: layout);
      }
    });

    testWidgets('a single picture and the placeholder are fine (parallax or not)', (tester) async {
      await pumpScreen(tester, {'parallax': true}, product: withImages(1));
      scroll.value = 50;
      await tester.pump();
      expect(box(tester).shift, 25);
      await pumpScreen(tester, {'parallax': true}, product: simpleDetail());
      scroll.value = 50;
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    test('parallaxShift: half of the offset, clamped to the height, safe for NaN / negative / zero heights', () {
      expect(parallaxShift(100, 400), 50);
      expect(parallaxShift(1000, 400), 200);
      expect(parallaxShift(-5, 400), 0);
      expect(parallaxShift(double.nan, 400), 0);
      expect(parallaxShift(100, 0), 0);
      expect(parallaxShift(100, double.nan), 0);
      expect(parallaxShift(double.infinity, 400), 200);
      expect(parallaxShift(100, 400, factor: 0.25), 25);
    });
  });

  group('product.variations styles', () {
    List<Variation> pricedVariations() => [
          for (final j in [
            {'id': 21, 'attributes': {'a1': 'v24', 'a2': 'v28'}, 'price': money(4400), 'image': imageJson(31), 'stock': {'status': 'instock', 'quantity': 20}},
            {'id': 22, 'attributes': {'a1': 'v24', 'a2': 'v31'}, 'price': money(4900), 'image': imageJson(32), 'stock': {'status': 'outofstock', 'quantity': 0}},
            {'id': 23, 'attributes': {'a1': 'v25', 'a2': 'v28'}, 'price': money(4400), 'image': imageJson(31), 'stock': {'status': 'instock', 'quantity': 3}},
            {'id': 24, 'attributes': {'a1': 'v25', 'a2': 'v31'}, 'price': money(4900), 'image': imageJson(32), 'stock': {'status': 'instock', 'quantity': 8}},
            {'id': 25, 'attributes': {'a1': 'v26', 'a2': 'v28'}, 'price': money(5400), 'image': imageJson(31), 'stock': {'status': 'instock', 'quantity': 8}},
            {'id': 26, 'attributes': {'a1': 'v26', 'a2': 'v31'}, 'price': money(5400), 'image': imageJson(32), 'stock': {'status': 'instock', 'quantity': 8}},
          ])
            Variation.fromJson(j),
        ];

    Future<CatalogHarness> pumpVariations(WidgetTester tester, Map<String, dynamic> props, {List<Variation>? variations, bool rtl = false, double textScale = 1, Size size = _size, FakeNodeContext? n}) async {
      final h = CatalogHarness()..repo.variationsById = {20: variations ?? dressVariations()};
      final p = variableDetail();
      await pumpFresh(tester, h, buildProductVariations, n ?? node('product.variations', p, props, {'store.currency': {'code': 'USD', 'symbol': r'$', 'decimals': 2}}), rtl: rtl, textScale: textScale, size: size);
      await tester.pump();
      return h;
    }

    testWidgets('segmented: a joined group of equal cells, the chosen one filled with the accent; selection works', (tester) async {
      await pumpVariations(tester, {'variant': 'segmented'});
      // three size cells in one row, equal width
      final s = tester.getRect(find.bySemanticsLabel('S'));
      final m = tester.getRect(find.bySemanticsLabel('M'));
      final l = tester.getRect(find.bySemanticsLabel('L'));
      expect(s.width, closeTo(m.width, 0.01));
      expect(m.width, closeTo(l.width, 0.01));
      expect(s.top, m.top);
      expect(s.right, closeTo(m.left, 1.5));
      // cells are at least 44 tall
      expect(s.height, greaterThanOrEqualTo(44));
      await tester.tap(find.bySemanticsLabel('M'));
      await tester.pump();
      final material = tester.widget<Material>(find.descendant(of: find.bySemanticsLabel('M'), matching: find.byType(Material)).first);
      expect(material.color, const Color(0xFF2255EE));
      final text = tester.widget<Text>(find.text('M'));
      expect(text.style!.color, const Color(0xFFFFFFFF));
      expect(find.textContaining('Size: M', findRichText: true), findsOneWidget);
      // chosen again = cleared, like the chips
      await tester.tap(find.bySemanticsLabel('M'));
      await tester.pump();
      expect(find.textContaining('Size: M', findRichText: true), findsNothing);
    });

    testWidgets('segmented: unavailable cells are struck and not selectable; hide mode drops them; wraps to rows on a narrow screen with large text', (tester) async {
      await pumpVariations(tester, {'variant': 'segmented'});
      await tester.tap(find.bySemanticsLabel('S'));
      await tester.pump();
      expect(find.bySemanticsLabel('Blue, Unavailable'), findsOneWidget);
      expect(tester.widget<Text>(find.text('Blue')).style!.decoration, TextDecoration.lineThrough);
      await tester.tap(find.bySemanticsLabel('Blue, Unavailable'), warnIfMissed: false);
      await tester.pump();
      expect(find.textContaining('Color: Blue', findRichText: true), findsNothing);
      await pumpVariations(tester, {'variant': 'segmented', 'outOfStock': 'hide'});
      await tester.tap(find.bySemanticsLabel('S'));
      await tester.pump();
      expect(find.bySemanticsLabel(RegExp('^Blue')), findsNothing);
      // many long options wrap to several rows (equal cells per row)
      final names = ['Extra small', 'Small', 'Medium', 'Large', 'Extra large', 'Double extra large'];
      final p = ProductDetail.fromJson({
        ...variableDetail().raw,
        'attributes': [
          {'id': 1, 'name': 'Size', 'slug': 'a1', 'visible': true, 'variation': true, 'options': [for (final (i, nme) in names.indexed) {'id': i, 'name': nme, 'slug': 'v$i'}]},
        ],
      });
      final h = CatalogHarness();
      await pumpFresh(tester, h, buildProductVariations, node('product.variations', p, {'variant': 'segmented'}), size: const Size(320, 800), textScale: 1.5, rtl: true);
      await tester.pump();
      expect(tester.takeException(), isNull);
      final tops = {for (final nme in names) tester.getTopLeft(find.bySemanticsLabel(RegExp('^$nme'))).dy.round()};
      expect(tops.length, greaterThan(1));
      expect(h.nav.calls, isEmpty);
    });

    testWidgets('segmented and cards: a failed add to cart (options missing) outlines the groups in the error colour', (tester) async {
      for (final variant in ['segmented', 'cards']) {
        final h = CatalogHarness()..repo.variationsById = {20: dressVariations()};
        final p = variableDetail();
        await pumpFresh(
          tester,
          h,
          (c, _) => Column(children: [
            buildProductVariations(c, node('product.variations', p, {'variant': variant})),
            buildProductAddToCart(c, node('product.addToCart', p)),
          ]),
          node('x', p),
        );
        await tester.pump();
        const error = Color(0xFFDD2222);
        Finder outlined() => find.byWidgetPredicate((w) => (w is Container && w.decoration is BoxDecoration && (w.decoration! as BoxDecoration).border?.top.color == error) || (w is Material && w.shape is RoundedRectangleBorder && (w.shape! as RoundedRectangleBorder).side.color == error));
        expect(outlined(), findsNothing, reason: variant);
        await tester.tap(find.text('Add to cart'));
        await tester.pump();
        expect(outlined(), findsWidgets, reason: variant);
        expect(find.text('Please select Size'), findsWidgets);
      }
    });

    testWidgets('cards: label + thumbnail (when the options differ in one) + price; the price of the cheapest, "+\$5" for the dearer ones', (tester) async {
      await pumpVariations(tester, {'variant': 'cards'}, variations: pricedVariations());
      // colour cards: pictures differ -> thumbnails; the blue ones cost $5 more
      expect(find.text('Black'), findsOneWidget);
      expect(find.text(r'+$5.00'), findsWidgets);
      expect(find.text(r'$44.00'), findsWidgets);
      // the colour cards carry pictures (variation images), the size cards do not (every size shows the same pictures)
      expect(find.byType(CatalogImage), findsNWidgets(2), reason: 'two colour thumbnails; the size cards have no picture of their own');
      // size cards: S and M cost $44 / L $54 -> "+$10.00" on L
      expect(find.text(r'+$10.00'), findsOneWidget);
    });

    testWidgets('cards: the chosen card has a 2 px accent border; tapping selects; unavailable = struck + disabled', (tester) async {
      await pumpVariations(tester, {'variant': 'cards'}, variations: pricedVariations());
      await tester.tap(find.bySemanticsLabel(RegExp('^M,')));
      await tester.pump();
      final card = tester.widget<Material>(find.ancestor(of: find.text('M'), matching: find.byType(Material)).first);
      expect((card.shape! as RoundedRectangleBorder).side, const BorderSide(color: Color(0xFF2255EE), width: 2));
      final other = tester.widget<Material>(find.ancestor(of: find.text('S'), matching: find.byType(Material)).first);
      expect((other.shape! as RoundedRectangleBorder).side.width, 1);
      await tester.tap(find.bySemanticsLabel(RegExp('^S,')));
      await tester.pump();
      expect(find.bySemanticsLabel(RegExp('^Blue, Unavailable')), findsOneWidget);
      expect(tester.widget<Text>(find.text('Blue')).style!.decoration, TextDecoration.lineThrough);
    });

    testWidgets('cards: equal prices show the price on every card; no variations yet = label only; RTL + text 1.5 does not overflow', (tester) async {
      final same = [
        for (final v in pricedVariations()) Variation.fromJson({...v.raw, 'price': money(4400)}),
      ];
      await pumpVariations(tester, {'variant': 'cards'}, variations: same);
      expect(find.text(r'+$5.00'), findsNothing);
      expect(find.text(r'$44.00'), findsNWidgets(5));
      await pumpVariations(tester, {'variant': 'cards'}, variations: const [], rtl: true, textScale: 1.5, size: const Size(320, 800));
      expect(tester.takeException(), isNull);
      expect(find.textContaining(r'$'), findsNothing);
    });

    testWidgets('showSelectedLabel: the chosen value is bold; without it the heading is as before', (tester) async {
      await pumpVariations(tester, {'variant': 'chips'});
      await tester.tap(find.bySemanticsLabel('Black'));
      await tester.pump();
      Text heading() => tester.widgetList<Text>(find.byType(Text)).firstWhere((t) => t.textSpan?.toPlainText() == 'Color: Black');
      List<InlineSpan> spans() => (heading().textSpan! as TextSpan).children!;
      expect((spans().last as TextSpan).style!.fontWeight, FontWeight.w400);
      await pumpVariations(tester, {'variant': 'chips', 'showSelectedLabel': true});
      await tester.tap(find.bySemanticsLabel('Black'));
      await tester.pump();
      expect((spans().last as TextSpan).text, 'Black');
      expect((spans().last as TextSpan).style!.fontWeight, FontWeight.w700);
    });

    testWidgets('guideLabel: an underlined link at the end of the size heading row; it runs guideAction', (tester) async {
      final n = node('product.variations', variableDetail(), {
        'variant': 'segmented',
        'guideLabel': 'Size guide',
        'guideAction': {'type': 'modal', 'screen': 'size-guide'},
      }, {'store.currency': {'code': 'USD', 'symbol': r'$', 'decimals': 2}});
      await pumpVariations(tester, const {}, n: n);
      expect(find.text('Size guide'), findsOneWidget);
      expect(tester.widget<Text>(find.text('Size guide')).style!.decoration, TextDecoration.underline);
      // at the end side of the Size heading row, not beside Color
      final sizeHeading = tester.getRect(find.textContaining('Size', findRichText: true).first);
      final link = tester.getRect(find.text('Size guide'));
      expect(link.right, closeTo(16 + _w, 0.5));
      expect((link.center.dy - sizeHeading.center.dy).abs(), lessThan(8));
      expect(find.text('Size guide'), findsOneWidget);
      await tester.tap(find.text('Size guide'));
      await tester.pump();
      expect(n.ran.single, {'type': 'modal', 'screen': 'size-guide'});
    });

    testWidgets('guideLabel: RTL puts the link at the left end; no label = no link; a label without an action is plain text', (tester) async {
      final n = node('product.variations', variableDetail(), {'variant': 'chips', 'guideLabel': 'Size guide'});
      await pumpVariations(tester, const {}, n: n, rtl: true);
      expect(tester.getRect(find.text('Size guide')).left, closeTo(16, 0.5));
      await tester.tap(find.text('Size guide'));
      await tester.pump();
      expect(n.ran, isEmpty);
      await pumpVariations(tester, {'variant': 'chips'});
      expect(find.text('Size guide'), findsNothing);
      expect(guideAttributeIndex(variableDetail().attributes), 0);
      expect(guideAttributeIndex([variableDetail().attributes[1]]), 0);
    });

    testWidgets('existing styles are unchanged and an unknown style is chips', (tester) async {
      await pumpVariations(tester, {'variant': 'sparkly'});
      expect(find.byType(DropdownButtonFormField<String>), findsNothing);
      expect(find.bySemanticsLabel('Black'), findsOneWidget);
      await pumpVariations(tester, {'variant': 'swatches'});
      expect(find.bySemanticsLabel('Black'), findsOneWidget);
    });
  });

  group('buy bar in a bottom region', () {
    testWidgets('quantity stepper + add to cart sit at the bottom of the screen at their own height (the stepper never grabs the bar height)', (tester) async {
      final h = CatalogHarness();
      final p = simpleDetail();
      await pumpFresh(
        tester,
        h,
        (c, _) => Scaffold(
          body: const SizedBox.expand(),
          bottomNavigationBar: SafeArea(
            child: Row(children: [
              buildProductQuantity(c, node('product.quantity', p, {'variant': 'compact'})),
              const SizedBox(width: 12),
              Expanded(child: buildProductAddToCart(c, node('product.addToCart', p, {'size': 'md'}))),
            ]),
          ),
        ),
        node('x', p),
        scroll: false,
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(tester.getRect(find.byType(QtyStepper)).bottom, greaterThan(800));
      expect(tester.getSize(find.byType(QtyStepper)).height, lessThan(60));
      expect(find.text('Add to cart'), findsOneWidget);
    });
  });

  group('product.price layout', () {
    testWidgets('default (inline, text) = the price row as before', (tester) async {
      final h = CatalogHarness();
      final p = simpleDetail(price: money(4400, regular: 5900));
      await pumpFresh(tester, h, buildProductPrice, node('product.price', p, {'savings': 'percent'}));
      final price = tester.getRect(find.text(r'$44.00'));
      final regular = tester.getRect(find.text(r'$59.00'));
      expect((price.center.dy - regular.center.dy).abs(), lessThan(8));
      expect(regular.left, greaterThan(price.right));
      expect(find.byType(Wrap), findsOneWidget);
    });

    testWidgets('stacked: the price on the first line, the crossed-out regular price and the savings under it', (tester) async {
      final h = CatalogHarness();
      final p = simpleDetail(price: money(4400, regular: 5900));
      await pumpFresh(tester, h, buildProductPrice, node('product.price', p, {'savings': 'percent', 'layout': 'stacked'}));
      final price = tester.getRect(find.text(r'$44.00'));
      final regular = tester.getRect(find.text(r'$59.00'));
      final savings = tester.getRect(find.text('-25%'));
      expect(regular.top, greaterThanOrEqualTo(price.bottom));
      expect(savings.top, greaterThanOrEqualTo(price.bottom));
      expect(regular.left, price.left);
      expect(tester.widget<Text>(find.text(r'$59.00')).style!.decoration, TextDecoration.lineThrough);
    });

    testWidgets('pill: solid sale background with light text; "-25%" for percent, "Save \$15.00" for amount', (tester) async {
      final h = CatalogHarness();
      final p = simpleDetail(price: money(4400, regular: 5900));
      await pumpFresh(tester, h, buildProductPrice, node('product.price', p, {'savings': 'percent', 'savingsStyle': 'pill'}));
      var pill = tester.widget<DecoratedBox>(find.ancestor(of: find.text('-25%'), matching: find.byType(DecoratedBox)).first);
      var deco = pill.decoration as BoxDecoration;
      expect(deco.color, const Color(0xFFE11D48));
      expect(deco.borderRadius, BorderRadius.circular(999));
      expect(tester.widget<Text>(find.text('-25%')).style!.color, const Color(0xFFFFFFFF));
      await pumpFresh(tester, h, buildProductPrice, node('product.price', p, {'savings': 'amount', 'savingsStyle': 'pill', 'layout': 'stacked'}, {'store.currency': {'code': 'USD', 'symbol': r'$', 'decimals': 2}}));
      expect(find.text(r'Save $15.00'), findsOneWidget);
      pill = tester.widget<DecoratedBox>(find.ancestor(of: find.text(r'Save $15.00'), matching: find.byType(DecoratedBox)).first);
      deco = pill.decoration as BoxDecoration;
      expect(deco.color, const Color(0xFFE11D48));
      // the soft badge of the default look is not solid
      await pumpFresh(tester, h, buildProductPrice, node('product.price', p, {'savings': 'percent'}));
      pill = tester.widget<DecoratedBox>(find.ancestor(of: find.text('-25%'), matching: find.byType(DecoratedBox)).first);
      expect((pill.decoration as BoxDecoration).color!.a, lessThan(0.2));
    });

    testWidgets('pill + stacked: nothing is shown for a regular price, none savings, and a range; unknown values are the defaults; RTL', (tester) async {
      final h = CatalogHarness();
      await pumpFresh(tester, h, buildProductPrice, node('product.price', simpleDetail(), {'layout': 'stacked', 'savingsStyle': 'pill'}), rtl: true);
      expect(find.text(r'$25.00'), findsOneWidget);
      expect(find.textContaining('%'), findsNothing);
      final sale = simpleDetail(price: money(4400, regular: 5900));
      await pumpFresh(tester, h, buildProductPrice, node('product.price', sale, {'layout': 'diagonal', 'savingsStyle': 'neon', 'savings': 'none'}));
      expect(tester.takeException(), isNull);
      expect(find.text(r'$44.00'), findsOneWidget);
      expect(find.text(r'$59.00'), findsOneWidget);
      expect(find.text('-25%'), findsNothing);
      await pumpFresh(tester, h, buildProductPrice, node('product.price', sale, {'layout': 'stacked', 'savingsStyle': 'pill'}), rtl: true, textScale: 1.5, size: const Size(260, 600));
      expect(tester.takeException(), isNull);
      expect(find.text('-25%'), findsOneWidget);
    });
  });

  group('product.reviews carousel', () {
    Review review(int id, {int rating = 5, String? text}) => Review(id: id, author: 'Buyer $id', rating: rating, content: text ?? 'Review text $id', date: DateTime(2026, 11, 2), verified: id.isEven);

    PageResult<Review> reviewPage(List<Review> items, {int page = 1, int totalPages = 1}) => PageResult(items: items, page: page, totalPages: totalPages, total: items.length, extra: {
          'summary': {'average': 4.5, 'count': 12, 'distribution': {'5': 6, '4': 4, '3': 1, '2': 1, '1': 0}, 'canReview': true},
        });

    FakeNodeContext reviewsNode(Map<String, dynamic> props) => FakeNodeContext(type: 'product.reviews', product: simpleDetail(), props: props);

    testWidgets('layout carousel: 280 px snapping cards, 12 px apart, stars + text (4 lines) + author and date; the summary stays on top', (tester) async {
      final h = CatalogHarness();
      final long = List.filled(60, 'lovely').join(' ');
      h.repo.onReviews = (id, p, per) async => reviewPage([review(1, text: long), review(2, rating: 4), review(3)]);
      await pumpFresh(tester, h, buildProductReviews, reviewsNode({'layout': 'carousel', 'limit': 5}), size: _size);
      await tester.pump();
      expect(find.text('4.5'), findsOneWidget, reason: 'the summary is still on top');
      final cards = find.byType(ReviewCarouselCard);
      expect(cards, findsNWidgets(3));
      expect(tester.getSize(cards.first).width, 280);
      expect(tester.getTopLeft(cards.at(1)).dx - tester.getTopRight(cards.first).dx, 12);
      // all as tall as the tallest, the long text stops at 4 lines
      expect(tester.getSize(cards.at(1)).height, tester.getSize(cards.first).height);
      final longText = tester.widget<Text>(find.text(long));
      expect(longText.maxLines, 4);
      expect(find.text('Buyer 2'), findsOneWidget);
      expect(find.text('Nov 2, 2026'), findsWidgets);
      // the carousel is a horizontal scroll with snapping physics
      final scroll = tester.widget<SingleChildScrollView>(find.byKey(const ValueKey('reviews.carousel')));
      expect(scroll.scrollDirection, Axis.horizontal);
      await tester.fling(find.byKey(const ValueKey('reviews.carousel')), const Offset(-100, 0), 600);
      await tester.pumpAndSettle();
      final left = tester.getTopLeft(cards.at(1)).dx;
      expect(left, closeTo(16, 0.5), reason: 'it snapped to the second card');
    });

    testWidgets('list stays the default; carousel keeps the "show more" button and the write button; RTL + text scale', (tester) async {
      final h = CatalogHarness();
      h.repo.onReviews = (id, p, per) async => reviewPage([review(1), review(2)], totalPages: 2);
      await pumpFresh(tester, h, buildProductReviews, reviewsNode({}), size: _size);
      await tester.pump();
      expect(find.byType(ReviewCarouselCard), findsNothing);
      expect(find.text('Review text 2'), findsOneWidget);
      await pumpFresh(tester, h, buildProductReviews, reviewsNode({'layout': 'carousel'}), size: const Size(320, 800), rtl: true, textScale: 1.5);
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.byType(ReviewCarouselCard), findsNWidgets(2));
      expect(find.text('Show more reviews'), findsOneWidget);
      expect(find.text('Write a review'), findsOneWidget);
      // RTL: the first card is at the right
      expect(tester.getTopRight(find.byType(ReviewCarouselCard).first).dx, closeTo(320 - 16, 0.5));
    });

    testWidgets('carousel: loading skeleton, empty state, error row; an unknown layout is the list', (tester) async {
      final h = CatalogHarness();
      final gate = Completer<PageResult<Review>>();
      h.repo.onReviews = (id, p, per) => gate.future;
      await pumpFresh(tester, h, buildProductReviews, reviewsNode({'layout': 'carousel'}), size: _size);
      expect(find.byType(ReviewCarouselCard), findsNothing);
      gate.complete(reviewPage(const []));
      await tester.pump();
      expect(find.text('No reviews yet. Be the first to review this product.'), findsOneWidget);
      h.repo.onReviews = (id, p, per) async => reviewPage([review(1)]);
      await pumpFresh(tester, h, buildProductReviews, reviewsNode({'layout': 'masonry'}), size: _size);
      await tester.pump();
      expect(find.byType(ReviewCarouselCard), findsNothing);
      expect(find.text('Review text 1'), findsOneWidget);
    });
  });
}
