// Pinned (sticky) blocks (docs/QUICKCOMMERCE.md §12): `style.sticky` on any node and `tabs.stickyBar`, the pinned layer above the scroll
// view, the shared tab selection, the background fallback, ignored cases and the edge-to-edge status strip.
import 'package:appcanvas_app/core/json.dart';
import 'package:appcanvas_app/engine/blocks/kit.dart' show impl;
import 'package:appcanvas_app/app/blocks.dart' show buildNodeRegistry;
import 'package:appcanvas_app/engine/screen/sticky.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'edge_to_edge_test.dart' show boot, screenOf, header;
import 'screen_fixes_test.dart' show bootApp;

const double _status = 47;

JsonMap text(String id, String s) => {'id': id, 'type': 'text', 'props': {'text': s}};

/// A block with a label; [style] carries the sticky fields.
JsonMap box(String id, String label, {JsonMap style = const {}, List<JsonMap> more = const []}) => {
      'id': id,
      'type': 'column',
      'style': {'padding': 12, ...style},
      'children': [text('$id-t', label), ...more],
    };

JsonMap tall(String id, double h, {Object? background}) => {'id': id, 'type': 'column', 'style': {'height': h, 'background': ?background}};

JsonMap tabsNode({Object? stickyBar = true, JsonMap style = const {}, double first = 900, double second = 300}) => {
      'id': 'tabs',
      'type': 'tabs',
      'props': {'stickyBar': ?stickyBar},
      'style': style,
      'children': [
        {'id': 'p1', 'type': 'tab.panel', 'props': {'label': 'One'}, 'children': [{'id': 'p1c', 'type': 'column', 'style': {'height': first}, 'children': [text('p1t', 'Panel one')]}]},
        {'id': 'p2', 'type': 'tab.panel', 'props': {'label': 'Two'}, 'children': [{'id': 'p2c', 'type': 'column', 'style': {'height': second}, 'children': [text('p2t', 'Panel two')]}]},
      ],
    };

Finder pin(String id) => find.byKey(ValueKey('sticky.pin.$id'));
Finder inPin(String id, Finder f) => find.descendant(of: pin(id), matching: f);

ScrollPosition position(WidgetTester t) => t.state<ScrollableState>(find.descendant(of: find.byType(CustomScrollView), matching: find.byType(Scrollable)).first).position;

Future<void> jump(WidgetTester t, double y, {int settleMs = 250}) async {
  position(t).jumpTo(y);
  await t.pump();
  await t.pump(Duration(milliseconds: settleMs));
}

Color fillOfPin(WidgetTester t, String id) => t.widget<Material>(inPin(id, find.byType(Material)).first).color!;

/// The in-flow box of a sticky node (the anchor's outer render box).
Rect flowRect(WidgetTester t, String id) => t.getRect(find.byWidgetPredicate((w) => w is StickyAnchor && w.node.id == id, skipOffstage: false));

void main() {
  group('style.sticky', () {
    final body = [
      tall('top', 200),
      box('bar', 'Search', style: {'sticky': true}),
      tall('rest', 2400),
    ];

    testWidgets('not pinned at the top; the pinned copy shows up once the node scrolled past the pin line, and goes when it is back', (t) async {
      await boot(t, screenOf(mode: 'hidden', body: body));
      expect(pin('bar'), findsNothing);
      expect(find.text('Search'), findsOneWidget);
      await jump(t, 100);
      expect(pin('bar'), findsNothing, reason: 'still below the pin line');
      await jump(t, 190);
      expect(pin('bar'), findsNothing);
      await jump(t, 215);
      expect(pin('bar'), findsOneWidget);
      expect(inPin('bar', find.text('Search')), findsOneWidget);
      await jump(t, 900);
      expect(pin('bar'), findsOneWidget, reason: 'it stays pinned for the rest of the screen');
      await jump(t, 100);
      await t.pump(const Duration(milliseconds: 300));
      expect(pin('bar'), findsNothing);
      expect(t.takeException(), isNull);
    });

    testWidgets('the copy sits at the pin line (below the status bar), full width, as high as the node, over the scrolling content', (t) async {
      await boot(t, screenOf(mode: 'hidden', body: body));
      final h = flowRect(t, 'bar').height;
      await jump(t, 600);
      final r = t.getRect(pin('bar'));
      expect(r.top, _status);
      expect(r.left, 0);
      expect(r.width, 390);
      expect(r.height, closeTo(h, 0.5));
      // the copy is drawn after (above) the scroll view
      final scroll = t.getRect(find.byType(CustomScrollView));
      expect(scroll.top, _status);
      expect(find.descendant(of: find.byType(CustomScrollView), matching: pin('bar')), findsNothing);
    });

    testWidgets('while pinned the in-flow box is not painted (it keeps its space and its semantics): nothing of it shows above the pin line next to its own copy', (t) async {
      await boot(t, screenOf(mode: 'hidden', body: body));
      Opacity flowOpacity() => t.widget<Opacity>(find.ancestor(of: find.text('Search', skipOffstage: false).first, matching: find.byType(Opacity)).first);
      expect(flowOpacity().opacity, 1);
      await jump(t, 150);
      expect(flowOpacity().opacity, 1, reason: 'not pinned yet');
      await jump(t, 215);
      expect(flowOpacity().opacity, 0);
      expect(flowOpacity().alwaysIncludeSemantics, isTrue);
      expect(t.getSize(find.byWidgetPredicate((w) => w is StickyAnchor, skipOffstage: false)).height, greaterThan(0), reason: 'the layout space stays');
      await jump(t, 0);
      await t.pump(const Duration(milliseconds: 300));
      expect(flowOpacity().opacity, 1);
      expect(pin('bar'), findsNothing);
    });

    testWidgets('the node keeps its layout space: nothing jumps when it pins', (t) async {
      await boot(t, screenOf(mode: 'hidden', body: body));
      final before = flowRect(t, 'bar');
      final restBefore = t.getTopLeft(find.byType(CustomScrollView)).dy;
      await jump(t, 300);
      final after = flowRect(t, 'bar');
      expect(after.height, before.height);
      expect(after.top, closeTo(before.top - 300, 0.5), reason: 'in flow it scrolled out under the pin line, where the copy took over');
      expect(t.getTopLeft(find.byType(CustomScrollView)).dy, restBefore);
    });

    testWidgets('the content of the copy lines up with the in-flow node (same x, same width) even when the node is inset', (t) async {
      await boot(t, screenOf(mode: 'hidden', body: [
        tall('top', 200),
        box('bar', 'Inset', style: {'sticky': true, 'margin': {'start': 24, 'end': 40}}),
        tall('rest', 2400),
      ]));
      final x = t.getTopLeft(find.text('Inset')).dx;
      await jump(t, 500);
      expect(t.getTopLeft(inPin('bar', find.text('Inset'))).dx, x);
      expect(t.getRect(pin('bar')).width, 390, reason: 'the bar itself is full width');
    });

    testWidgets('stacking: pinned nodes stack downwards in document order, each below the previous one', (t) async {
      await boot(t, screenOf(mode: 'hidden', body: [
        tall('top', 100),
        box('a', 'Alpha', style: {'sticky': true}),
        tall('mid', 100),
        box('b', 'Beta', style: {'sticky': true}),
        tall('rest', 2400),
      ]));
      final ha = flowRect(t, 'a').height;
      await jump(t, 160);
      expect(pin('a'), findsOneWidget);
      expect(pin('b'), findsNothing);
      await jump(t, 600);
      expect(pin('a'), findsOneWidget);
      expect(pin('b'), findsOneWidget);
      expect(t.getRect(pin('a')).top, _status);
      expect(t.getRect(pin('b')).top, closeTo(_status + ha, 0.5));
      // z order: the later one is drawn above (it stacks below the first, nothing overlaps)
      expect(t.getRect(pin('a')).bottom, closeTo(t.getRect(pin('b')).top, 0.5));
    });

    testWidgets('only the first three (document order) are pinned', (t) async {
      await boot(t, screenOf(mode: 'hidden', body: [
        for (var i = 0; i < 5; i++) ...[box('s$i', 'Item $i', style: {'sticky': true}), tall('g$i', 60)],
        tall('rest', 2400),
      ]));
      await jump(t, 1500);
      expect(pin('s0'), findsOneWidget);
      expect(pin('s1'), findsOneWidget);
      expect(pin('s2'), findsOneWidget);
      expect(pin('s3'), findsNothing);
      expect(pin('s4'), findsNothing);
      expect(t.takeException(), isNull);
    });

    testWidgets('a node far above the viewport (its sliver item scrolled away) stays pinned and registered', (t) async {
      await boot(t, screenOf(mode: 'hidden', body: [
        box('bar', 'Search', style: {'sticky': true}),
        for (var i = 0; i < 60; i++) tall('row$i', 120),
      ]));
      await jump(t, 6000);
      expect(pin('bar'), findsOneWidget);
      expect(t.getRect(pin('bar')).top, _status);
      await jump(t, 0);
      await t.pump(const Duration(milliseconds: 300));
      expect(pin('bar'), findsNothing);
      expect(t.takeException(), isNull);
    });

    testWidgets('a layout change above the node moves its pin point (re-measured after the frame)', (t) async {
      // the first child grows when tapped: the node starts later
      await boot(t, screenOf(mode: 'hidden', body: [
        {'id': 'acc', 'type': 'accordion', 'children': [
          {'id': 'item', 'type': 'accordion.item', 'props': {'title': 'More'}, 'children': [tall('big', 400)]},
        ]},
        box('bar', 'Search', style: {'sticky': true}),
        tall('rest', 2400),
      ]));
      final startTop = flowRect(t, 'bar').top;
      await jump(t, startTop - _status + 5);
      expect(pin('bar'), findsOneWidget);
      await jump(t, 0);
      await t.pump(const Duration(milliseconds: 300));
      await t.tap(find.text('More'));
      await t.pumpAndSettle();
      await jump(t, startTop - _status + 5);
      expect(pin('bar'), findsNothing, reason: 'the accordion opened: the node is 400 px further down now');
      await jump(t, startTop - _status + 450);
      expect(pin('bar'), findsOneWidget);
    });

    group('look of the copy', () {
      final styled = [
        tall('top', 100),
        box('red', 'Red', style: {'sticky': true, 'stickyBackground': '#FF0000', 'background': '#00FF00'}),
        box('green', 'Green', style: {'sticky': true, 'background': '#00FF00'}),
        box('page', 'Page', style: {'sticky': true}),
        tall('rest', 2400),
      ];

      testWidgets('background: stickyBackground, else the node own solid background, else the page background (screen background, else theme)', (t) async {
        await boot(t, screenOf(mode: 'hidden', screenBackground: '#101820', body: styled));
        await jump(t, 600);
        expect(fillOfPin(t, 'red'), const Color(0xFFFF0000));
        expect(fillOfPin(t, 'green'), const Color(0xFF00FF00));
        expect(fillOfPin(t, 'page'), const Color(0xFF101820));
        await boot(t, screenOf(mode: 'hidden', body: styled));
        await jump(t, 600);
        expect(fillOfPin(t, 'page'), const Color(0xFFFFFFFF), reason: 'no screen background: the theme background');
      });

      testWidgets('a translucent or transparent own background never lets the content show through (page colour underneath)', (t) async {
        await boot(t, screenOf(mode: 'hidden', screenBackground: '#101820', body: [
          tall('top', 100),
          box('clear', 'Clear', style: {'sticky': true, 'background': '#00000000'}),
          box('half', 'Half', style: {'sticky': true, 'stickyBackground': '#FFFFFF80'}),
          tall('rest', 2400),
        ]));
        await jump(t, 600);
        expect(fillOfPin(t, 'clear'), const Color(0xFF101820));
        final half = fillOfPin(t, 'half');
        expect(half.a, 1.0);
        expect(half, Color.alphaBlend(const Color(0x80FFFFFF), const Color(0xFF101820)));
      });

      testWidgets('a gradient stickyBackground is painted; a gradient own background is not (page colour)', (t) async {
        final g = {'gradient': {'type': 'linear', 'angle': 180, 'stops': [{'at': 0, 'color': '#FF0000'}, {'at': 1, 'color': '#0000FF'}]}};
        await boot(t, screenOf(mode: 'hidden', body: [
          tall('top', 100),
          box('grad', 'Grad', style: {'sticky': true, 'stickyBackground': g}),
          box('own', 'Own', style: {'sticky': true, 'background': g}),
          tall('rest', 2400),
        ]));
        await jump(t, 600);
        final decorations = inPin('grad', find.byType(DecoratedBox)).evaluate().map((e) => (e.widget as DecoratedBox).decoration).whereType<BoxDecoration>();
        expect(decorations.any((d) => d.gradient != null), isTrue);
        expect(inPin('own', find.byType(DecoratedBox)).evaluate().map((e) => (e.widget as DecoratedBox).decoration).whereType<BoxDecoration>().any((d) => d.gradient != null), isFalse);
        expect(fillOfPin(t, 'own'), const Color(0xFFFFFFFF));
      });

      testWidgets('no edge, radius, clip, shadow or sticky style on the copy: a flat bar', (t) async {
        await boot(t, screenOf(mode: 'hidden', body: [
          tall('top', 100),
          box('bar', 'Flat', style: {
            'sticky': true,
            'background': '#FFE08A',
            'radius': 20,
            'clip': true,
            'shadow': 'lg',
            'edge': {'bottom': {'shape': 'scallop', 'size': 12}},
          }),
          tall('rest', 2400),
        ]));
        expect(find.byType(ClipPath), findsWidgets, reason: 'the in-flow node keeps its edge');
        await jump(t, 600);
        expect(inPin('bar', find.byType(ClipPath)), findsNothing);
        expect(inPin('bar', find.byType(ClipRRect)), findsNothing);
        final boxes = inPin('bar', find.byType(DecoratedBox)).evaluate().map((e) => (e.widget as DecoratedBox).decoration).whereType<BoxDecoration>();
        expect(boxes.where((d) => d.borderRadius != null), isEmpty);
        // the bar is a flat rectangle painted by the frame
        expect(fillOfPin(t, 'bar'), const Color(0xFFFFE08A));
      });

      testWidgets('divider and shadow fade in over 120 ms when it pins', (t) async {
        await boot(t, screenOf(mode: 'hidden', body: body2()));
        position(t).jumpTo(500);
        await t.pump();
        await t.pump(const Duration(milliseconds: 1));
        double divider() => t.widget<FadeTransition>(inPin('bar', find.byKey(const ValueKey('sticky.divider')))).opacity.value;
        expect(divider(), lessThan(0.2));
        await t.pump(const Duration(milliseconds: 60));
        expect(divider(), inExclusiveRange(0.2, 0.9));
        await t.pump(const Duration(milliseconds: 100));
        expect(divider(), 1);
        expect(inPin('bar', find.byType(CustomPaint)), findsWidgets, reason: 'the shadow painter');
      });

      testWidgets('on release the copy fades out where it was (120 ms) instead of vanishing', (t) async {
        await boot(t, screenOf(mode: 'hidden', body: body2()));
        await jump(t, 500);
        position(t).jumpTo(0);
        await t.pump();
        expect(pin('bar'), findsOneWidget, reason: 'still fading');
        await t.pump(const Duration(milliseconds: 60));
        final fade = t.widget<FadeTransition>(find.descendant(of: pin('bar'), matching: find.byType(FadeTransition)).first).opacity.value;
        expect(fade, inExclusiveRange(0.0, 1.0));
        await t.pump(const Duration(milliseconds: 100));
        expect(pin('bar'), findsNothing);
      });
    });

    testWidgets('semantics: the copy is excluded (one announcement), the in-flow node is the one a screen reader sees', (t) async {
      await boot(t, screenOf(mode: 'hidden', body: body));
      await jump(t, 600);
      final excluded = find.ancestor(of: inPin('bar', find.text('Search')), matching: find.byWidgetPredicate((w) => w is ExcludeSemantics && w.excluding));
      expect(excluded, findsWidgets);
      final inside = find.descendant(of: pin('bar'), matching: find.byType(ExcludeSemantics));
      expect(inside, findsWidgets);
    });

    testWidgets('the copy takes taps (it is the node the shopper sees), the empty rest of the layer lets taps through', (t) async {
      await boot(t, screenOf(mode: 'hidden', body: [
        tall('top', 100),
        text('out', 'Hit: {{vars.hit}}'),
        box('bar', 'Search', style: {'sticky': true}, more: [
          {'id': 'go', 'type': 'button', 'props': {'label': 'Go', 'action': {'type': 'setVar', 'name': 'hit', 'value': 'yes'}}},
        ]),
        tall('rest', 2400),
      ]));
      await jump(t, 300);
      expect(find.text('Hit: ', skipOffstage: false), findsOneWidget);
      await t.tap(inPin('bar', find.text('Go')));
      await t.pumpAndSettle();
      expect(find.text('Hit: yes', skipOffstage: false), findsOneWidget);
    });

    testWidgets('a nested sticky node is ignored: the outermost one is pinned (with everything inside it)', (t) async {
      await boot(t, screenOf(mode: 'hidden', body: [
        tall('top', 100),
        box('outer', 'Outer', style: {'sticky': true}, more: [box('inner', 'Inner', style: {'sticky': true})]),
        tall('rest', 2400),
      ]));
      await jump(t, 800);
      expect(pin('outer'), findsOneWidget);
      expect(pin('inner'), findsNothing);
      expect(inPin('outer', find.text('Inner')), findsOneWidget);
    });

    testWidgets('pull-to-refresh screens pin too, and the status-bar tap (the primary scroll controller) still drives the body', (t) async {
      final s = screenOf(mode: 'hidden', body: body)..['pullToRefresh'] = true;
      await boot(t, s);
      expect(find.byType(RefreshIndicator), findsOneWidget);
      await jump(t, 600);
      expect(pin('bar'), findsOneWidget);
      final primary = PrimaryScrollController.of(t.element(find.byType(Scaffold).first));
      expect(primary.hasClients, isTrue, reason: 'the body scrolls with the controller the Scaffold treats as primary');
      expect(primary.offset, 600);
      final scrolled = primary.animateTo(0, duration: const Duration(milliseconds: 200), curve: Curves.linear);
      await t.pumpAndSettle();
      await scrolled;
      expect(pin('bar'), findsNothing);
      expect(t.takeException(), isNull);
    });

    testWidgets('the GlobalKey of a scrollTo target stays with the in-flow node (no duplicate-key error from the copy)', (t) async {
      await boot(t, screenOf(mode: 'hidden', body: [
        tall('top', 100),
        box('bar', 'Search', style: {'sticky': true}),
        {'id': 'jump', 'type': 'button', 'props': {'label': 'Down', 'action': {'type': 'scrollTo', 'nodeId': 'bar'}}},
        tall('rest', 2400),
      ]));
      await jump(t, 800);
      expect(pin('bar'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  });

  group('ignored cases and absent fields', () {
    testWidgets('a screen without the fields is built as before: no controller on the scroll view, no pinned layer', (t) async {
      await boot(t, screenOf(mode: 'hidden', body: [tall('top', 100), box('bar', 'Search'), tall('rest', 2400)]));
      expect(find.byType(StickyViewport), findsNothing);
      expect(find.byType(StickyAnchor), findsNothing);
      expect(t.widget<CustomScrollView>(find.byType(CustomScrollView)).controller, isNull);
      await t.drag(find.byType(CustomScrollView), const Offset(0, -600));
      await t.pump();
      expect(find.byKey(const ValueKey('sticky.pin.bar')), findsNothing);
    });

    testWidgets('bad values are ignored: style.sticky must be the boolean true; a falsy / unknown tabs.stickyBar pins nothing; garbage backgrounds do not throw', (t) async {
      for (final bad in <Object?>['true', 'yes', 1, 0, null, {'a': 1}, [true], false]) {
        await boot(t, screenOf(mode: 'hidden', body: [tall('top', 100), box('bar', 'Search', style: {'sticky': bad}), tall('rest', 2400)]));
        await t.drag(find.byType(CustomScrollView), const Offset(0, -700));
        await t.pump(const Duration(milliseconds: 250));
        expect(pin('bar'), findsNothing, reason: '$bad');
        expect(t.takeException(), isNull, reason: '$bad');
      }
      for (final bad in <Object?>['yes', '0', 0, null, {'a': 1}, [true], false]) {
        await boot(t, screenOf(mode: 'hidden', body: [tall('top', 100), tabsNode(stickyBar: bad), tall('rest', 2400)]));
        await t.drag(find.byType(CustomScrollView), const Offset(0, -300));
        await t.pump(const Duration(milliseconds: 250));
        expect(pin('tabs'), findsNothing, reason: '$bad');
        expect(t.takeException(), isNull, reason: '$bad');
      }
      await boot(t, screenOf(mode: 'hidden', body: [
        tall('top', 100),
        box('bar', 'Search', style: {'sticky': true, 'stickyBackground': 'not-a-colour'}),
        box('bar2', 'Search 2', style: {'sticky': true, 'stickyBackground': {'gradient': 5}}),
        tall('rest', 2400),
      ]));
      await jump(t, 600);
      expect(pin('bar'), findsOneWidget);
      expect(pin('bar2'), findsOneWidget);
      expect(fillOfPin(t, 'bar'), const Color(0xFFFFFFFF));
      expect(t.takeException(), isNull);
    });

    testWidgets('inside a horizontal scroller or a carousel: ignored', (t) async {
      await boot(t, screenOf(mode: 'hidden', body: [
        tall('top', 100),
        {'id': 'sc', 'type': 'scroller', 'children': [box('inScroller', 'In scroller', style: {'sticky': true})]},
        {'id': 'car', 'type': 'carousel', 'props': {'aspectRatio': 3}, 'children': [box('inCarousel', 'In carousel', style: {'sticky': true})]},
        tall('rest', 2400),
      ]));
      await jump(t, 800);
      expect(pin('inScroller'), findsNothing);
      expect(pin('inCarousel'), findsNothing);
      expect(t.takeException(), isNull);
    });

    testWidgets('inside a repeater / data scope item template (slot content): ignored', (t) async {
      final registry = buildNodeRegistry()
        ..register('t.repeat', (context, n0) {
          final n = impl(n0);
          return Column(children: n.slot('item', scope: {'item': {'id': 1}, 'index': 0}));
        });
      await bootApp(t, {
        'home': {
          ...screenOf(mode: 'hidden', body: [
            tall('top', 100),
            {'id': 'rep', 'type': 't.repeat', 'slots': {'item': [box('inItem', 'In item', style: {'sticky': true})]}},
            tall('rest', 2400),
          ]),
        },
      }, registry: registry);
      await jump(t, 800);
      expect(pin('inItem'), findsNothing);
      expect(t.takeException(), isNull);
    });

    testWidgets('in the bottom region or the floating overlay: nothing to pin', (t) async {
      final s = screenOf(mode: 'hidden', body: [tall('top', 100), tall('rest', 2400)]);
      (s['regions'] as JsonMap)['bottom'] = {'id': 'bottom', 'type': 'region', 'children': [box('inBottom', 'Bottom', style: {'sticky': true})]};
      (s['regions'] as JsonMap)['floating'] = {'id': 'floating', 'type': 'region', 'children': [box('inFloat', 'Float', style: {'sticky': true})]};
      await boot(t, s);
      await t.drag(find.byType(CustomScrollView), const Offset(0, -700));
      await t.pump(const Duration(milliseconds: 250));
      expect(find.byType(StickyViewport), findsNothing);
      expect(find.text('Bottom'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('a screen that does not scroll never pins', (t) async {
      await boot(t, screenOf(mode: 'hidden', scroll: 'none', body: [box('bar', 'Search', style: {'sticky': true}), tall('rest', 300)]));
      expect(find.byType(StickyViewport), findsNothing);
      expect(find.text('Search'), findsOneWidget);
    });
  });

  group('tabs.stickyBar', () {
    final body = [tall('top', 200), tabsNode(), tall('after', 1500)];
    TextStyle? labelStyle(Finder f) => (f.evaluate().single.widget as Text).style;

    testWidgets('only the tab bar is pinned while the tabs scroll under the pin line; the panel stays in flow', (t) async {
      await boot(t, screenOf(mode: 'hidden', body: body));
      expect(pin('tabs'), findsNothing);
      await jump(t, 150);
      expect(pin('tabs'), findsNothing, reason: 'the bar is still below the pin line');
      await jump(t, 400);
      expect(pin('tabs'), findsOneWidget);
      expect(inPin('tabs', find.text('One')), findsOneWidget);
      expect(inPin('tabs', find.text('Two')), findsOneWidget);
      expect(inPin('tabs', find.text('Panel one')), findsNothing, reason: 'the panel is not pinned');
      expect(t.getRect(pin('tabs')).top, _status);
      expect(t.getRect(pin('tabs')).height, closeTo(44, 1));
    });

    testWidgets('one selection: tapping the pinned bar changes the tab; the in-flow bar and the panel follow, and the other way round', (t) async {
      await boot(t, screenOf(mode: 'hidden', body: body));
      await jump(t, 400);
      expect(find.text('Panel one'), findsOneWidget);
      expect(labelStyle(inPin('tabs', find.text('One')))!.fontWeight, FontWeight.w700);
      await t.tap(inPin('tabs', find.text('Two')));
      await t.pumpAndSettle();
      expect(find.text('Panel two'), findsOneWidget);
      expect(find.text('Panel one'), findsNothing);
      expect(labelStyle(inPin('tabs', find.text('Two')))!.fontWeight, FontWeight.w700, reason: 'the pinned bar shows the new selection');
      expect(labelStyle(inPin('tabs', find.text('One')))!.fontWeight, isNot(FontWeight.w700));
      await jump(t, 0);
      await t.pump(const Duration(milliseconds: 300));
      expect(pin('tabs'), findsNothing);
      expect(labelStyle(find.text('Two'))!.fontWeight, FontWeight.w700, reason: 'the in-flow bar shows it too');
      // the in-flow bar changes it back; the pinned bar follows
      await t.tap(find.text('One'));
      await t.pumpAndSettle();
      await jump(t, 400);
      expect(find.text('Panel one'), findsOneWidget);
      expect(labelStyle(inPin('tabs', find.text('One')))!.fontWeight, FontWeight.w700);
    });

    testWidgets('the pinned bar keeps the look of the bar (variant, icons, badge) and its own fill chain', (t) async {
      final n = tabsNode(style: {'stickyBackground': '#FFEEAA'});
      (n['children'] as List)[1]['props']['badge'] = 'New';
      await boot(t, screenOf(mode: 'hidden', body: [tall('top', 200), n, tall('after', 1500)]));
      await jump(t, 400);
      expect(fillOfPin(t, 'tabs'), const Color(0xFFFFEEAA));
      expect(inPin('tabs', find.text('New')), findsOneWidget);
    });

    testWidgets('push-off: as the end of the tabs approaches the bar is pushed up with it, then released', (t) async {
      await boot(t, screenOf(mode: 'hidden', body: body));
      await t.tap(find.text('Two'));
      await t.pumpAndSettle();
      // the tabs: top 200, bar 44, panel 300 -> the end is at content y 544
      await jump(t, 300);
      expect(t.getRect(pin('tabs')).top, _status, reason: 'far from the end: at the pin line');
      await jump(t, 524); // the end is 20 px below the pin line
      final r = t.getRect(pin('tabs'));
      expect(r.bottom, closeTo(_status + 20, 1), reason: 'the bar bottom follows the end of the tabs');
      expect(r.top, lessThan(_status));
      await jump(t, 600);
      await t.pump(const Duration(milliseconds: 300));
      expect(pin('tabs'), findsNothing, reason: 'the tabs ended above the pin line');
    });

    testWidgets('stacks below a pinned node that comes earlier in the document', (t) async {
      await boot(t, screenOf(mode: 'hidden', body: [
        box('search', 'Search', style: {'sticky': true}),
        tall('gap', 100),
        tabsNode(),
        tall('after', 1500),
      ]));
      final hs = flowRect(t, 'search').height;
      await jump(t, 500);
      expect(t.getRect(pin('search')).top, _status);
      expect(t.getRect(pin('tabs')).top, closeTo(_status + hs, 0.5));
    });

    testWidgets('tapping the pinned bar keeps the scroll position (the panel changes under it)', (t) async {
      await boot(t, screenOf(mode: 'hidden', body: [tall('top', 200), tabsNode(first: 3000, second: 2000), tall('after', 1500)]));
      await jump(t, 400);
      await t.tap(inPin('tabs', find.text('Two')));
      await t.pumpAndSettle();
      expect(position(t).pixels, 400);
      expect(pin('tabs'), findsOneWidget);
      expect(find.text('Panel two', skipOffstage: false), findsOneWidget);
    });

    testWidgets('an earlier pinned item is drawn above a later one: a bar that is pushed up slides under it', (t) async {
      await boot(t, screenOf(mode: 'hidden', body: [
        box('search', 'Search', style: {'sticky': true}),
        tall('gap', 100),
        tabsNode(first: 60, second: 60),
        tall('after', 1500),
      ]));
      final hs = flowRect(t, 'search').height;
      // the tabs end (bar 44 + panel 60) at content y hs + 100 + 104; scrolled so that it is 20 px below the bottom of the pinned search bar
      await jump(t, hs + 204 - (hs + 20));
      List<String> paintOrder() => [
            for (final w in t.widgetList(find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key as ValueKey<String>).value.startsWith('sticky.pin.'))))
              (w.key as ValueKey<String>).value,
          ];
      expect(paintOrder(), ['sticky.pin.tabs', 'sticky.pin.search'], reason: 'painted first = below');
      expect(t.getRect(pin('tabs')).top, lessThan(t.getRect(pin('search')).bottom), reason: 'pushed up under the search bar');
    });

    testWidgets('without the prop (or false) the bar is not pinned and the tabs behave as before', (t) async {
      await boot(t, screenOf(mode: 'hidden', body: [tall('top', 200), tabsNode(stickyBar: false), tall('after', 1500)]));
      expect(find.byType(StickyViewport), findsNothing);
      await t.tap(find.text('Two'));
      await t.pumpAndSettle();
      expect(find.text('Panel two'), findsOneWidget);
    });

    testWidgets('tabs inside a sticky node share one selection with the pinned copy of that node', (t) async {
      await boot(t, screenOf(mode: 'hidden', body: [
        tall('top', 100),
        {'id': 'wrap', 'type': 'column', 'style': {'sticky': true}, 'children': [tabsNode(stickyBar: null, first: 40, second: 40)]},
        tall('rest', 2400),
      ]));
      await jump(t, 600);
      expect(inPin('wrap', find.text('Panel one')), findsOneWidget);
      await t.tap(inPin('wrap', find.text('Two')));
      await t.pumpAndSettle();
      expect(inPin('wrap', find.text('Panel two')), findsOneWidget);
      // the in-flow tabs (scrolled away) are on the same tab
      expect(find.text('Panel two', skipOffstage: false), findsWidgets);
      expect(find.text('Panel one'), findsNothing);
    });
  });

  group('edge-to-edge (status bar strip)', () {
    final body = [
      header(),
      box('bar', 'Search', style: {'sticky': true}),
      tall('rest', 2400),
    ];
    Finder strip() => find.byKey(const ValueKey('edgeToEdge.statusStrip'));

    testWidgets('the pin line is below the strip: copies never collide with it, and they start right under it', (t) async {
      await boot(t, screenOf(mode: 'hidden', edgeToEdge: true, body: body));
      await jump(t, 700);
      expect(t.widget<AnimatedOpacity>(strip()).opacity, 1);
      final s = t.getRect(find.descendant(of: strip(), matching: find.byType(ColoredBox)).first);
      final p = t.getRect(pin('bar'));
      expect(s, const Rect.fromLTWH(0, 0, 390, _status));
      expect(p.top, _status);
      expect(p.top, greaterThanOrEqualTo(s.bottom));
      // the strip is drawn above the pinned layer
      expect(t.getRect(find.byType(CustomScrollView)).top, 0);
    });

    testWidgets('a node pins when it passes the strip, not when it passes the top edge of the screen', (t) async {
      await boot(t, screenOf(mode: 'hidden', edgeToEdge: true, body: body));
      final top = flowRect(t, 'bar').top;
      await jump(t, top - _status - 5);
      expect(pin('bar'), findsNothing);
      await jump(t, top - _status + 5);
      expect(pin('bar'), findsOneWidget);
    });

    testWidgets('a transparent app bar: the pin line is below the bar', (t) async {
      await boot(t, screenOf(mode: 'transparent', edgeToEdge: true, body: body));
      await jump(t, 700);
      expect(t.getRect(pin('bar')).top, _status + kToolbarHeight);
    });

    testWidgets('an opaque app bar: the copies start under it', (t) async {
      await boot(t, screenOf(mode: 'default', body: body));
      await jump(t, 700);
      expect(t.getRect(pin('bar')).top, _status + kToolbarHeight);
    });
  });
}

List<JsonMap> body2() => [tall('top', 200), box('bar', 'Search', style: {'sticky': true}), tall('rest', 2400)];
