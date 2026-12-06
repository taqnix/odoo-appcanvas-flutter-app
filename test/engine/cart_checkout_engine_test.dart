// Cart / checkout layouts at engine level (docs/CART_CHECKOUT_LAYOUTS.md): the real node registry + style box (empty slot, icon / colour
// tokens, icon sets, dark mode), the screen dock inside a real ScreenHost (sticky bar above the bottom region, keyboard, safe area), the
// pure helpers (confetti burst, notch position) and a guard that every registry prop of these blocks is read by a builder.
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:appcanvas_app/app/navigation.dart';
import 'package:appcanvas_app/core/json.dart';
import 'package:appcanvas_app/core/providers.dart';
import 'package:appcanvas_app/engine/contracts.dart';
import 'package:appcanvas_app/engine/data/data_layer.dart' show specFromSource;
import 'package:appcanvas_app/engine/icons.dart';
import 'package:appcanvas_app/engine/registry.g.dart';
import 'package:appcanvas_app/engine/release/release_disk.dart';
import 'package:appcanvas_app/engine/release/release_store.dart';
import 'package:appcanvas_app/engine/render/edge_path.dart';
import 'package:appcanvas_app/engine/render/particles.dart';
import 'package:appcanvas_app/engine/render/style_box.dart';
import 'package:appcanvas_app/engine/screen/dock.dart';
import 'package:appcanvas_app/engine/screen/screen_host.dart';
import 'package:appcanvas_app/engine/theme/theme_data.dart';
import 'package:appcanvas_app/engine/theme/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app/navigation_test.dart' show FakeRecent;
import '../commerce/support/harness.dart' show CommerceEnv, billingUs, cartFixture, itemJson;
import 'harness.dart';
import 'release_store_test.dart' show FakeApi, bootstrap;

const _fsRule = {'threshold': 5000, 'remaining': 4000, 'qualified': false};

JsonMap checkoutScreen({List<JsonMap> bottom = const [], Map<String, Object?> flowProps = const {'variant': 'single', 'stickyPlaceOrder': true}, JsonMap? tablet}) => {
      'slug': 'home',
      'kind': 'checkout',
      'appBar': {'mode': 'default', 'title': 'Checkout'},
      'scroll': 'vertical',
      'regions': {
        'body': {
          'id': 'body',
          'type': 'region',
          'children': [
            {'id': 'flow', 'type': 'checkout.flow', 'props': flowProps, if (tablet != null) 'responsive': {'tablet': tablet}},
          ],
        },
        if (bottom.isNotEmpty) 'bottom': {'id': 'bottom', 'type': 'region', 'children': bottom},
      },
    };

/// Boots the real app on [inline] screens with the commerce fakes of [env].
Future<ProviderContainer> bootWith(WidgetTester t, Map<String, JsonMap> inline, CommerceEnv env) async {
  final api = FakeApi()
    ..boot = bootstrap(extra: {
      'navigation': {'type': 'stack', 'initial': 'home', 'items': []},
      'screens': {for (final s in inline.keys) s: {'etag': 'e-$s', 'kind': inline[s]!['kind']}},
      'inline': inline,
    });
  final c = ProviderContainer(overrides: [
    apiClientProvider.overrideWithValue(api),
    releaseDiskProvider.overrideWithValue(MemoryReleaseDisk()),
    dataDiskProvider.overrideWithValue(null),
    recentlyViewedProvider.overrideWith(FakeRecent.new),
    catalogRepositoryProvider.overrideWithValue(FakeCatalog()),
    ...env.overrides,
  ]);
  addTearDown(c.dispose);
  await t.runAsync(() => c.read(releaseProvider.notifier).start());
  final rel = c.read(currentReleaseProvider)!;
  final nav = c.read(engineNavigatorProvider);
  final cfg = NavConfig.of(rel);
  final router = buildRouter(nav, cfg);
  nav
    ..router = router
    ..config = cfg;
  addTearDown(router.dispose);
  await t.pumpWidget(UncontrolledProviderScope(
    container: c,
    child: MaterialApp.router(theme: buildThemeData(AppTokens(const {}, dark: false)), routerConfig: router),
  ));
  await t.pumpAndSettle();
  return c;
}

void main() {
  // ------------------------------------------------------------------------------------------------ the dock in a real ScreenHost
  group('screen dock (checkout.flow stickyPlaceOrder in a ScreenHost)', () {
    CommerceEnv ready() => CommerceEnv(cart: AsyncData(cartFixture(billing: billingUs)));
    final place = find.byKey(const ValueKey('checkout-place'));

    void phone(WidgetTester t, {double bottomInset = 0}) {
      t.view.physicalSize = const Size(390 * 3, 844 * 3);
      t.view.devicePixelRatio = 3;
      if (bottomInset > 0) {
        t.view.padding = FakeViewPadding(bottom: bottomInset * 3);
        t.view.viewPadding = FakeViewPadding(bottom: bottomInset * 3);
      }
      addTearDown(t.view.reset);
    }

    testWidgets('the bar is fixed to the bottom of the SCREEN (Scaffold bottom slot), the page content is not scrolled under it', (t) async {
      phone(t);
      final env = ready();
      await bootWith(t, {'home': checkoutScreen()}, env);
      expect(place, findsOneWidget);
      expect(find.ancestor(of: place, matching: find.byType(DockedBottom)), findsOneWidget);
      final bar = t.getRect(find.byType(DockedBottom));
      expect(bar.bottom, 844);
      final body = t.getRect(find.byType(CustomScrollView));
      expect(body.bottom, closeTo(bar.top, 0.5), reason: 'the body shrinks by the bar, it is not covered');
      expect(find.text('Total'), findsWidgets);
      // the flow itself no longer draws a place-order button
      expect(find.descendant(of: find.byType(CustomScrollView), matching: place), findsNothing);
    });

    testWidgets('tapping the docked Place order places the order', (t) async {
      phone(t);
      final env = ready();
      await bootWith(t, {'home': checkoutScreen()}, env);
      await t.tap(place);
      await t.pumpAndSettle();
      expect(env.checkout.requests, hasLength(1));
      expect(env.checkout.requests.single.billing['address1'], billingUs['address1']);
      expect(env.nav.calls, contains('replace:order-success'));
    });

    testWidgets('the keyboard takes the bar away (it is back afterwards); the bottom region stays', (t) async {
      phone(t);
      final env = ready();
      await bootWith(t, {'home': checkoutScreen(bottom: [{'id': 'bt', 'type': 'text', 'props': {'text': 'Bottom region'}}])}, env);
      expect(place, findsOneWidget);
      expect(find.text('Bottom region'), findsOneWidget);
      t.view.viewInsets = FakeViewPadding(bottom: 300 * 3);
      await t.pumpAndSettle();
      expect(place, findsNothing, reason: 'keyboard open');
      expect(find.text('Bottom region'), findsOneWidget);
      t.view.resetViewInsets();
      await t.pumpAndSettle();
      expect(place, findsOneWidget);
    });

    testWidgets('above the screen\'s own bottom region, which keeps the safe area; without a bottom region the dock takes the safe area', (t) async {
      phone(t, bottomInset: 34);
      final env = ready();
      await bootWith(t, {'home': checkoutScreen(bottom: [{'id': 'bt', 'type': 'text', 'props': {'text': 'Bottom region'}}])}, env);
      final bar = t.getRect(find.descendant(of: find.byType(DockedBottom), matching: find.byType(FilledButton)));
      final region = t.getRect(find.text('Bottom region'));
      expect(bar.bottom, lessThan(region.top), reason: 'the dock sits on top of the region');
      expect(region.bottom, lessThanOrEqualTo(844 - 34 + 0.5));
    });

    testWidgets('no region: the dock itself respects the bottom safe area', (t) async {
      phone(t, bottomInset: 34);
      await bootWith(t, {'home': checkoutScreen()}, ready());
      final button = t.getRect(find.descendant(of: find.byType(DockedBottom), matching: find.byType(FilledButton)));
      expect(button.bottom, lessThanOrEqualTo(844 - 34));
    });

    testWidgets('a checkout without stickyPlaceOrder is built exactly as before: no dock, the button is in the flow', (t) async {
      phone(t);
      await bootWith(t, {'home': checkoutScreen(flowProps: const {'variant': 'single'})}, ready());
      expect(find.byType(DockedBottom), findsNothing);
      expect(find.byType(ScreenDockScope), findsNothing);
      expect(find.descendant(of: find.byType(CustomScrollView), matching: place), findsOneWidget);
    });

    testWidgets('a tablet-only override on a phone: the screen has a dock, but the flow (phone props) keeps its button in the flow', (t) async {
      phone(t);
      await bootWith(t, {'home': checkoutScreen(flowProps: const {'variant': 'single'}, tablet: {'props': {'stickyPlaceOrder': true}})}, ready());
      expect(find.byType(DockedBottom), findsOneWidget);
      expect(find.descendant(of: find.byType(CustomScrollView), matching: place), findsOneWidget);
      expect(find.descendant(of: find.byType(DockedBottom), matching: place), findsNothing);
      expect(t.getSize(find.byType(DockedBottom)).height, 0);
    });

    test('nodeUsesDock: own prop, tablet override, nested, wrong value', () {
      Node flow(JsonMap props, {JsonMap? responsive}) => Node.fromJson({'id': 'f', 'type': 'checkout.flow', 'props': props, 'responsive': ?responsive});
      expect(nodeUsesDock(flow({'stickyPlaceOrder': true})), isTrue);
      expect(nodeUsesDock(flow({'stickyPlaceOrder': false})), isFalse);
      expect(nodeUsesDock(flow({'stickyPlaceOrder': 'yes'})), isFalse);
      expect(nodeUsesDock(flow(const {})), isFalse);
      expect(nodeUsesDock(flow(const {}, responsive: {'tablet': {'props': {'stickyPlaceOrder': true}}})), isTrue);
      expect(nodeUsesDock(Node.fromJson({'id': 'r', 'type': 'region', 'children': [{'id': 'c', 'type': 'column', 'children': [flowJson()]}]})), isTrue);
      expect(nodeUsesDock(Node.fromJson({'id': 't', 'type': 'text', 'props': {'stickyPlaceOrder': true}})), isFalse, reason: 'only the checkout flow docks');
    });

    test('ScreenDock: put / replace / remove, notifies, ignores calls after dispose', () {
      final dock = ScreenDock();
      var notified = 0;
      dock.addListener(() => notified++);
      final owner = Object();
      dock.put(owner, const SizedBox());
      dock.put(owner, const Text('x', textDirection: TextDirection.ltr));
      expect(dock.entries, hasLength(1), reason: 'one bar per owner');
      dock.remove(Object());
      expect(notified, 2);
      dock.remove(owner);
      expect(dock.isEmpty, isTrue);
      expect(notified, 3);
      dock.dispose();
      dock.put(owner, const SizedBox());
      dock.remove(owner);
      expect(dock.isEmpty, isTrue);
    });
  });

  // ------------------------------------------------------------------------------------------------ real registry + style box
  group('cart / checkout blocks through the engine registry', () {
    Future<void> pump(WidgetTester t, CommerceEnv env, List<JsonMap> nodes, {bool dark = false, bool rtl = false, double textScale = 1, String iconSet = 'material', Size size = const Size(390, 844)}) async {
      // a fresh provider scope per call (pumpNodes does not key it)
      await t.pumpWidget(const SizedBox());
      await pumpNodes(t, nodes, overrides: env.overrides, dark: dark, rtl: rtl, textScale: textScale, iconSet: iconSet, size: size);
    }

    testWidgets('cart.items: the `empty` slot is the designer\'s own empty state', (t) async {
      final node = {
        'id': 'ci',
        'type': 'cart.items',
        'slots': {
          'empty': [
            {'id': 'e1', 'type': 'text', 'props': {'text': 'Your bag is empty, start browsing'}},
            {'id': 'e2', 'type': 'button', 'props': {'label': 'Shop now'}},
          ],
        },
      };
      await pump(t, CommerceEnv(cart: AsyncData(cartFixture(items: const []))), [node]);
      expect(find.text('Your bag is empty, start browsing'), findsOneWidget);
      expect(find.text('Shop now'), findsOneWidget);
      expect(find.text('Your cart is empty'), findsNothing);
      // lines in the cart: the slot is not shown
      await pump(t, CommerceEnv(), [node]);
      expect(find.text('Your bag is empty, start browsing'), findsNothing);
      expect(find.text('Blue Shirt'), findsOneWidget);
      // no slot: the built-in state
      await pump(t, CommerceEnv(cart: AsyncData(cartFixture(items: const []))), [const {'id': 'ci', 'type': 'cart.items'}]);
      expect(find.text('Your cart is empty'), findsOneWidget);
      // a slot whose only node is hidden by its own condition: the built-in state too
      await pump(t, CommerceEnv(cart: AsyncData(cartFixture(items: const []))), [
        {
          'id': 'ci',
          'type': 'cart.items',
          'slots': {
            'empty': [
              {'id': 'e1', 'type': 'text', 'props': {'text': 'Hidden one'}, 'visible': {'var': 'user.loggedIn', 'op': 'eq', 'value': true}},
            ],
          },
        },
      ]);
      expect(find.text('Hidden one'), findsNothing);
      expect(find.text('Your cart is empty'), findsOneWidget);
    });

    testWidgets('cart.freeShipping: tokens for the bar colour, icon names, the node style box, hidden without a rule', (t) async {
      final env = CommerceEnv(cart: AsyncData(cartFixture(extra: {'freeShipping': _fsRule})));
      await pump(t, env, [
        {
          'id': 'fs',
          'type': 'cart.freeShipping',
          'props': {'icon': 'favorite', 'barColor': r'$sale', 'message': 'Only {remaining} to go'},
          'style': {'margin': 10},
        },
      ]);
      expect(find.text('Only \u2066\$40.00\u2069 to go'), findsOneWidget);
      expect(find.byIcon(Icons.favorite), findsOneWidget);
      final fill = find.descendant(of: find.byKey(const ValueKey('free-shipping-fill')), matching: find.byType(ColoredBox));
      expect(t.widget<ColoredBox>(fill).color, const Color(0xFFE11D48), reason: r'$sale of the theme');
      expect(find.byType(StyleBox), findsOneWidget);
      // no rule: not even the style box (a margin would leave a gap)
      await pump(t, CommerceEnv(), [
        {'id': 'fs', 'type': 'cart.freeShipping', 'style': {'margin': 10}},
      ]);
      expect(find.byType(StyleBox), findsNothing);
      expect(find.byKey(const ValueKey('free-shipping-card')), findsNothing);
    });

    testWidgets('cart.freeShipping: the Fluent icon set draws the Fluent twin, a Fluent name works in either set, the default is the truck', (t) async {
      CommerceEnv env() => CommerceEnv(cart: AsyncData(cartFixture(extra: {'freeShipping': _fsRule})));
      await pump(t, env(), [const {'id': 'fs', 'type': 'cart.freeShipping', 'props': {'icon': 'favorite'}}], iconSet: 'fluent');
      expect(find.byIcon(Icons.favorite), findsNothing);
      expect(find.byIcon(iconOf('favorite', iconSet: 'fluent')!), findsOneWidget);
      await pump(t, env(), [const {'id': 'fs', 'type': 'cart.freeShipping', 'props': {'icon': 'fluent_heart'}}]);
      expect(find.byIcon(iconOf('fluent_heart')!), findsOneWidget);
      await pump(t, env(), [const {'id': 'fs', 'type': 'cart.freeShipping'}]);
      expect(find.byIcon(Icons.local_shipping), findsOneWidget, reason: 'the registry default icon');
      await pump(t, env(), [const {'id': 'fs', 'type': 'cart.freeShipping', 'props': {'icon': ''}}]);
      expect(find.byIcon(Icons.local_shipping), findsNothing, reason: 'an explicitly empty icon draws none');
    });

    testWidgets('dark mode, RTL, text scale 1.5, tablet: every new look together, no overflow', (t) async {
      final nodes = <JsonMap>[
        {'id': 'ci', 'type': 'cart.items', 'props': {'layout': 'cards', 'quantityStyle': 'pill', 'showSavings': true, 'moveToWishlist': true}},
        {'id': 'fs', 'type': 'cart.freeShipping', 'props': {'variant': 'card'}},
        {'id': 'fs2', 'type': 'cart.freeShipping', 'props': {'variant': 'bar'}},
        {'id': 'cc', 'type': 'cart.coupon', 'props': {'variant': 'chip'}},
        {'id': 'ct', 'type': 'cart.totals', 'props': {'variant': 'receipt', 'showSavings': true}},
        {'id': 'cs', 'type': 'checkout.summary', 'props': {'variant': 'bar', 'collapsed': false}},
        {'id': 'cb', 'type': 'cart.checkoutButton', 'props': {'variant': 'bar'}},
        {'id': 'os', 'type': 'order.success', 'props': {'variant': 'receipt'}},
      ];
      for (final size in [const Size(390, 844), const Size(834, 1112)]) {
        for (final dark in [false, true]) {
          final env = CommerceEnv(
            cart: AsyncData(cartFixture(
              items: [itemJson(onSale: true, qty: 2, name: 'A rather long product name that must wrap on a narrow screen'), itemJson(key: 'k2', name: 'Hat')],
              coupons: const [{'code': 'save10', 'discount': 100, 'formatted': r'$1.00'}],
              discount: 100,
              extra: {'freeShipping': _fsRule},
            )),
            user: null,
          );
          await pump(t, env, nodes, dark: dark, rtl: true, textScale: 1.5, size: size);
          await t.pumpAndSettle();
          expect(t.takeException(), isNull, reason: 'dark=$dark $size');
        }
      }
    });

    testWidgets('light and dark: the free-shipping card and the cards layout use the theme\'s surface, not a fixed colour', (t) async {
      for (final dark in [false, true]) {
        final env = CommerceEnv(cart: AsyncData(cartFixture(extra: {'freeShipping': _fsRule})));
        await pump(t, env, [
          const {'id': 'fs', 'type': 'cart.freeShipping'},
          const {'id': 'ci', 'type': 'cart.items', 'props': {'layout': 'cards'}},
        ], dark: dark);
        final theme = Theme.of(t.element(find.byKey(const ValueKey('free-shipping-card'))));
        final tokens = theme.extension<TokenExtension>()!.set;
        final card = t.widget<DecoratedBox>(find.byKey(const ValueKey('free-shipping-card'))).decoration as BoxDecoration;
        expect(card.color, tokens.surface);
        final line = t.widget<DecoratedBox>(find.byKey(const ValueKey('cart-card-k1'))).decoration as BoxDecoration;
        expect(line.color, tokens.surface);
        expect((line.borderRadius! as BorderRadius).topLeft.x, tokens.radius('lg'));
      }
    });
  });

  // ------------------------------------------------------------------------------------------------ pure helpers
  group('confetti burst (order.success celebration)', () {
    ParticleSet set({String seed = 'order-success', int density = 40}) => ParticleSet(seed: seed, effect: ParticleEffect.confetti, density: density, size: 10, speed: 1, color: const Color(0xFFFFFFFF));
    final end = kConfettiBurstDuration.inMicroseconds / Duration.microsecondsPerSecond;

    test('the same seed gives the same burst, another seed another one; 40 pieces', () {
      final a = set(), b = set(), c = set(seed: 'other');
      expect(a.count, 40);
      expect(a == b, isTrue);
      final pa = ParticlePose(), pb = ParticlePose(), pc = ParticlePose();
      var different = 0;
      for (var i = 0; i < a.count; i++) {
        final onA = confettiBurstAt(a, i, 1.4, 390, 300, pa);
        final onB = confettiBurstAt(b, i, 1.4, 390, 300, pb);
        confettiBurstAt(c, i, 1.4, 390, 300, pc);
        expect(onA, onB);
        if (onA) expect((pa.x, pa.y, pa.rot, pa.size), (pb.x, pb.y, pb.rot, pb.size));
        if (pa.x != pc.x || pa.y != pc.y) different++;
      }
      expect(different, greaterThan(30));
    });

    test('every piece waits for its stagger (phase x 0.5 s), falls once from above the box to below it, and is gone', () {
      final s = set();
      final p = ParticlePose();
      for (var i = 0; i < s.count; i++) {
        final delay = confettiBurstDelay(s, i);
        final fall = confettiBurstFall(s, i);
        expect(delay, inInclusiveRange(0, 0.5));
        expect(fall, inInclusiveRange(2.2, 4.4));
        expect(confettiBurstAt(s, i, delay - 0.01, 400, 300, p), isFalse, reason: 'not started');
        expect(confettiBurstAt(s, i, delay + fall + 0.01, 400, 300, p), isFalse, reason: 'left the box');
        expect(confettiBurstAt(s, i, delay + fall * 0.01, 400, 300, p), isTrue);
        expect(p.y, closeTo(-24, 8), reason: 'starts just above the box');
        expect(p.x, closeTo(s.x0[i] * 400, 25), reason: 'at its x');
        confettiBurstAt(s, i, delay + fall * 0.5, 400, 300, p);
        expect(p.y, closeTo(-24 + 348 * 0.25, 1e-6), reason: 'ease-in: a quarter of the way at half the time');
        expect(delay + fall, lessThanOrEqualTo(end));
      }
      // nothing left on stage once the burst has run its course
      var onStage = 0;
      for (var i = 0; i < s.count; i++) {
        if (confettiBurstAt(s, i, end, 400, 300, p)) onStage++;
      }
      expect(onStage, 0);
    });

    test('the pieces are spread over the width and fall at different times', () {
      final s = set();
      final p = ParticlePose();
      final xs = <double>[];
      var falling = 0;
      for (var i = 0; i < s.count; i++) {
        if (confettiBurstAt(s, i, 1.5, 400, 300, p)) {
          falling++;
          xs.add(p.x);
        }
      }
      expect(falling, greaterThan(20));
      expect(xs.reduce(math.min), lessThan(120));
      expect(xs.reduce(math.max), greaterThan(280));
    });

    test('the static scatter (reduced motion) keeps every piece inside the box', () {
      final s = set();
      final p = ParticlePose();
      for (var i = 0; i < s.count; i++) {
        confettiScatterAt(s, i, 400, 300, p);
        expect(p.x, inInclusiveRange(0, 400));
        expect(p.y, inInclusiveRange(-24, 324));
      }
    });

    testWidgets('ConfettiBurst paints a recorded canvas without throwing, in a box without bounds too', (t) async {
      await t.pumpWidget(Directionality(textDirection: TextDirection.ltr, child: Column(children: [ConfettiBurst(set: set())])));
      await t.pump(const Duration(milliseconds: 500));
      expect(t.takeException(), isNull);
      for (final staticScatter in [false, true]) {
        final painter = ConfettiBurstPainter(set: set(), progress: ValueNotifier(0.3), staticScatter: staticScatter);
        final recorder = ui.PictureRecorder();
        painter.paint(Canvas(recorder), const Size(390, 300));
        expect(recorder.endRecording(), isNotNull);
        final empty = ui.PictureRecorder();
        painter.paint(Canvas(empty), Size.zero);
        expect(empty.endRecording(), isNotNull);
      }
    });
  });

  group('edge notch (the ticket of order.success)', () {
    test('a notch on start and end is a disc cut out of the MIDDLE of each side; the corners keep the radius', () {
      const size = Size(100, 200);
      const notch = EdgeSpec(EdgeShapeKind.notch, size: 10);
      final clipper = EdgeClipper(edges: const Edges(start: notch, end: notch), textDirection: TextDirection.ltr, radius: BorderRadiusDirectional.circular(20));
      final clip = clipper.getClip(size);
      expect(clip.contains(const Offset(4, 100)), isFalse);
      expect(clip.contains(const Offset(96, 100)), isFalse);
      expect(clip.contains(const Offset(4, 140)), isTrue);
      expect(clip.contains(const Offset(1, 1)), isFalse, reason: 'rounded corner');
      expect(clip.contains(const Offset(50, 100)), isTrue);
      final rtl = EdgeClipper(edges: const Edges(start: notch, end: notch), textDirection: TextDirection.rtl).getClip(size);
      expect(rtl.contains(const Offset(96, 100)), isFalse);
      expect(rtl.contains(const Offset(4, 100)), isFalse);
    });
  });

  // ------------------------------------------------------------------------------------------------ cross-sells wait for the cart
  group('crossSells sources wait for the app\'s own cart', () {
    const node = {
      'id': 'xs',
      'type': 'product.list',
      'props': {
        'source': {
          'kind': 'products',
          'query': {'crossSells': true, 'limit': 4},
        },
      },
    };
    final products = {
      'products': [
        for (final id in [31, 32])
          {'id': id, 'name': 'Extra $id', 'price': {'current': 500, 'formatted': {'current': r'$5.00'}}, 'rating': {'average': 0, 'count': 0}, 'badges': const [], 'stock': {'status': 'instock'}},
      ],
    };

    test('specFromSource: no ids (not loaded, or an empty cart) = no request at all; the ids are part of the cache key', () {
      const src = {'kind': 'products', 'query': {'crossSells': true}};
      expect(specFromSource(src), isNull);
      expect(specFromSource(src, cartProductIds: const []), isNull);
      final a = specFromSource(src, cartProductIds: const [10, 11])!;
      final b = specFromSource(src, cartProductIds: const [10, 12])!;
      expect(a.productIds, [10, 11]);
      expect(a.baseKey('en', r'$'), isNot(b.baseKey('en', r'$')), reason: 'another cart, another key');
      expect(a.baseKey('en', r'$'), specFromSource(src, cartProductIds: const [10, 11])!.baseKey('en', r'$'));
      // everything else is untouched: the same source without the flag, product-scoped related lists
      expect(specFromSource({'kind': 'products', 'query': {'featured': true}}), isNotNull);
      expect(specFromSource({'kind': 'products', 'query': {'related': true}}, productId: 4), isNotNull);
    });

    testWidgets('no request while the cart is loading; one request with the cart\'s product ids as soon as it has loaded; none for an empty cart', (t) async {
      final env = CommerceEnv(cart: const AsyncLoading());
      final cat = FakeCatalog(items: products);
      await pumpNodes(t, [node], catalog: cat, overrides: env.overrides);
      await t.pumpAndSettle();
      expect(cat.batches, isEmpty, reason: 'the cart has not loaded: a request now would be answered from the server cart and cached under the empty key');
      expect(t.takeException(), isNull);

      env.cart.handler = (call, args) async => cartFixture(items: [itemJson(productId: 10), itemJson(key: 'k2', name: 'Hat', productId: 11)]);
      await env.cart.refresh();
      await t.pumpAndSettle();
      expect(cat.batches, hasLength(1));
      expect(cat.scopes.single, {'productIds': [10, 11]});
      expect(cat.batches.single.single.source['query'], containsPair('crossSells', true));

      // the cart changes: another key, another request carrying the new ids
      env.cart.handler = (call, args) async => cartFixture(items: [itemJson(productId: 12)]);
      await env.cart.refresh();
      await t.pumpAndSettle();
      expect(cat.scopes.last, {'productIds': [12]});
      expect(cat.batches, hasLength(2));

      // emptied: nothing to ask
      env.cart.handler = (call, args) async => cartFixture(items: const []);
      await env.cart.refresh();
      await t.pumpAndSettle();
      expect(cat.batches, hasLength(2));
    });

    testWidgets('an empty cart that loaded never asks the server', (t) async {
      final env = CommerceEnv(cart: AsyncData(cartFixture(items: const [])));
      final cat = FakeCatalog(items: products);
      await pumpNodes(t, [node], catalog: cat, overrides: env.overrides);
      await t.pumpAndSettle();
      expect(cat.batches, isEmpty);
    });

    testWidgets('a loaded cart renders the rail from one request', (t) async {
      final env = CommerceEnv(cart: AsyncData(cartFixture(items: [itemJson(productId: 10)])));
      final cat = FakeCatalog(items: products);
      await pumpNodes(t, [node], catalog: cat, overrides: env.overrides);
      await t.pumpAndSettle();
      expect(cat.batches, hasLength(1));
      expect(cat.scopes.single, {'productIds': [10]});
      expect(find.text('Extra 31'), findsOneWidget);
    });
  });

  // ------------------------------------------------------------------------------------------------ registry guard
  group('registry props', () {
    const files = {
      'cart.items': ['lib/features/commerce/cart/cart_items.dart'],
      'cart.coupon': ['lib/features/commerce/cart/cart_coupon.dart'],
      'cart.freeShipping': ['lib/features/commerce/cart/cart_free_shipping.dart'],
      'cart.totals': ['lib/features/commerce/cart/cart_totals.dart'],
      'cart.checkoutButton': ['lib/features/commerce/cart/cart_totals.dart'],
      'checkout.flow': ['lib/features/commerce/checkout/checkout_flow.dart'],
      'checkout.summary': ['lib/features/commerce/checkout/checkout_summary.dart'],
      'order.success': ['lib/features/commerce/orders/order_success.dart'],
    };

    test('every prop of the cart / checkout blocks in schema/registry.json is read by its builder', () {
      for (final e in files.entries) {
        final src = e.value.map((f) => File(f).readAsStringSync()).join('\n');
        for (final prop in kComponentProps[e.key]!.keys) {
          expect(src.contains("'$prop'"), isTrue, reason: '${e.key}.$prop is never read');
        }
      }
    });

    test('the empty slot is declared for cart.items', () {
      expect(File('test/fixtures/registry.json').readAsStringSync(), contains('"empty"'));
      expect(File('lib/features/commerce/cart/cart_items.dart').readAsStringSync(), contains("n.slot('empty')"));
    });

    test('every Arabic string exists for every English one (commerce)', () {
      // the commerce table is the app's own localisation: no key may be English-only
      final src = File('lib/features/commerce/strings.dart').readAsStringSync();
      final en = RegExp(r"^    '([\w.]+)':", multiLine: true);
      final sections = src.split("  'ar': {");
      final enKeys = en.allMatches(sections[0]).map((m) => m.group(1)!).toSet();
      final arKeys = en.allMatches(sections[1]).map((m) => m.group(1)!).toSet();
      final plural = RegExp(r'\.(zero|one|two|few|many|other)$');
      String base(String k) => k.replaceFirst(plural, '');
      expect({for (final k in enKeys) base(k)}.difference({for (final k in arKeys) base(k)}), isEmpty);
      for (final k in ['free.message', 'free.success', 'cart.save', 'cart.saveForLater', 'coupon.promo', 'totals.saved', 'checkout.trust', 'checkout.addAddress', 'summary.bar', 'success.track']) {
        expect(arKeys, contains(k));
      }
      expect(math.min(enKeys.length, arKeys.length), greaterThan(100));
    });
  });
}

JsonMap flowJson() => {'id': 'f', 'type': 'checkout.flow', 'props': {'stickyPlaceOrder': true}};
