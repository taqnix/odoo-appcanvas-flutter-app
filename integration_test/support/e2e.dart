// Shared driver for the simulator walkthroughs (integration_test/*_test.dart, run through tool/e2e/capture.sh).
//
// `shot(name)` prints `E2E-SHOT:<name>` and holds the frame so capture.sh can save a simulator screenshot.
// `appearance('dark'|'light')` prints `E2E-APPEARANCE:<mode>`; capture.sh switches the phone (the starter release
// follows the system appearance). Missing targets are logged as `E2E-MISSING:<what>` instead of failing, so one run
// screenshots every reachable state; the log is checked afterwards.
import 'package:appcanvas_app/app/navigation.dart';
import 'package:appcanvas_app/main.dart' as app;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class E2E {
  E2E(this.tester);
  final WidgetTester tester;
  final List<String> missing = [];

  Future<void> wait(int ms) async {
    final end = DateTime.now().add(Duration(milliseconds: ms));
    while (DateTime.now().isBefore(end)) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> shot(String name) async {
    await wait(1500);
    debugPrint('E2E-SHOT:$name');
    await wait(2200);
  }

  Future<void> appearance(String mode) async {
    debugPrint('E2E-APPEARANCE:$mode');
    await wait(2500);
  }

  Future<bool> until(Finder f, {int seconds = 20}) async {
    for (var i = 0; i < seconds * 10; i++) {
      if (f.evaluate().isNotEmpty) return true;
      await tester.pump(const Duration(milliseconds: 100));
    }
    return false;
  }

  void miss(String what) {
    missing.add(what);
    debugPrint('E2E-MISSING:$what');
  }

  ProviderContainer get c => ProviderScope.containerOf(tester.element(find.byType(MaterialApp).first));
  EngineNavigator get nav => c.read(engineNavigatorProvider);

  /// Starts the real app (main.dart) and waits for the home tab.
  Future<void> boot() async {
    app.main();
    await until(find.text('Home'), seconds: 40);
    await wait(1500);
  }

  Future<void> show(Finder f, {double alignment = 0.5}) async {
    if (f.evaluate().isEmpty) return;
    try {
      await Scrollable.ensureVisible(tester.element(f.first), alignment: alignment);
    } catch (_) {
      // not inside a scrollable
    }
    await wait(300);
  }

  /// Taps the first widget showing [text] (exact, then substring). Returns false (and logs) when missing.
  Future<bool> tapText(String text, {int seconds = 8, bool last = false}) async {
    var f = find.text(text);
    await until(f, seconds: seconds);
    if (f.evaluate().isEmpty) f = find.textContaining(text);
    if (f.evaluate().isEmpty) {
      miss(text);
      return false;
    }
    return tap(last ? f.last : f.first, what: text);
  }

  Future<bool> tap(Finder f, {String what = '', int seconds = 8}) async {
    await until(f, seconds: seconds);
    if (f.evaluate().isEmpty) {
      miss(what.isEmpty ? f.toString() : what);
      return false;
    }
    await show(f);
    await tester.tap(f.first, warnIfMissed: false);
    await wait(800);
    return true;
  }

  Future<bool> tapTooltip(String tooltip) => tap(find.byTooltip(tooltip), what: 'tooltip:$tooltip');

  Future<bool> tapSemantics(String label) => tap(find.bySemanticsLabel(label), what: 'semantics:$label');

  /// Types into the TextField whose decoration/label contains [label] (scrolls the top-most scrollable to find it).
  Future<bool> enter(String label, String value) async {
    Finder f() => find.ancestor(of: find.textContaining(label), matching: find.byType(TextField));
    await until(f(), seconds: 6);
    for (var i = 0; i < 8 && f().evaluate().isEmpty; i++) {
      unfocus();
      await scroll(i < 4 ? 250 : -250);
    }
    if (f().evaluate().isEmpty) {
      miss('field:$label');
      return false;
    }
    await show(f());
    await tester.enterText(f().first, value);
    await wait(300);
    return true;
  }

  void unfocus() => FocusManager.instance.primaryFocus?.unfocus();

  /// Scrolls the main vertical scrollable by [dy] logical pixels.
  Future<void> scroll(double dy) async {
    final s = find.byType(Scrollable);
    if (s.evaluate().isEmpty) return;
    // the top-most (last in the tree: sheets and pushed routes come later) vertical scrollable of a useful size
    Element? best;
    final sizes = <Element, double>{};
    for (final e in s.evaluate()) {
      final st = (e as StatefulElement).state as ScrollableState;
      if (st.position.axis != Axis.vertical) continue;
      final box = e.renderObject as RenderBox?;
      if (box == null || !box.hasSize || !box.attached) continue;
      sizes[e] = box.size.width * box.size.height;
    }
    if (sizes.isEmpty) return;
    final maxArea = sizes.values.reduce((a, b) => a > b ? a : b);
    for (final e in sizes.keys) {
      if (sizes[e]! >= maxArea * 0.3) best = e;
    }
    if (best == null) return;
    final pos = ((best as StatefulElement).state as ScrollableState).position;
    final target = (pos.pixels + dy).clamp(pos.minScrollExtent, pos.maxScrollExtent);
    pos.jumpTo(target);
    await wait(600);
  }

  Future<void> scrollToEnd() async {
    for (var i = 0; i < 6; i++) {
      await scroll(4000);
    }
  }

  Future<void> scrollToTop() => scroll(-100000);

  Future<void> back() async {
    nav.back();
    await wait(1200);
  }

  /// Signs in through the login screen.
  Future<void> login(String email, String password) async {
    nav.open('login');
    await wait(2500);
    await enter('Email or username', email);
    await enter('Password', password);
    unfocus();
    await wait(400);
    final btn = find.widgetWithText(FilledButton, 'Sign in');
    await tap(btn.evaluate().isNotEmpty ? btn.last : find.text('Sign in').last, what: 'Sign in button');
    await wait(5000);
  }

  void report() {
    debugPrint('E2E-MISSING-COUNT:${missing.length}${missing.isEmpty ? '' : ' (${missing.join(' | ')})'}');
  }
}
