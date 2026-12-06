// Smoke test of the industry app templates (addons/taqnix_appcanvas/static/templates/apps/*.json) on the real Flutter engine.
//
// Every screen of every app template is compiled like the server does (template_apps_compile.dart: asset URLs, relative dates, symbols,
// image sizes, the /bootstrap payload) and rendered the way the app renders it (template_apps_support.dart: the app's MaterialApp theme /
// locale / RTL set-up, the real go_router with the tab shell, the real ScreenHost, fake store data, the page scrolled end to end) at
//
//     width 360 and 412 (height 800, safe areas 47 / 34)  x  light and dark  x  English and Arabic (RTL)         text scale 1.0
//     the same 8 combinations at text scale 1.3  for home / category / categories / product / cart
//     a guest with an empty cart in an empty store (empty states)  at 360 light en and 412 dark ar
//
// A render fails on: any FlutterError (RenderFlex overflow, unbounded constraints, "RenderBox was not laid out", ParentDataWidget, build
// errors...), any `engine_*` report (unknown block, a builder that threw, a layout the error boundary swallowed), an ErrorWidget, a
// text block whose JSON has words but that draws none, a screen that draws nothing, and a top-level block the scroll never reached.
// Besides rendering, every app is checked statically (blocks / props / style keys / actions / data sources / icons the engine does not
// know, navigation entries that point nowhere) and against the engine version.
//
// Limits (see the report that came with this file): the fonts are Roboto from the Flutter SDK (Arabic falls back to whatever the test
// engine has), images never load (placeholders are drawn in their boxes), nothing is rasterised or compared pixel by pixel.
//
//   flutter test test/engine/template_apps_smoke_test.dart                       the whole matrix (~4 min)
//   flutter test test/engine/template_apps_smoke_test.dart --plain-name sweets   one app
//   SMOKE_VERBOSE=1 prints every FlutterError in full, SMOKE_STATS=1 the number of renders / checks at the end.
import 'dart:io';

import 'package:appcanvas_app/app/config.dart';
import 'package:appcanvas_app/app/blocks.dart' show buildNodeRegistry;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'template_apps_compile.dart';
import 'template_apps_support.dart';

/// Known failures of the OLDER templates (the 17 apps that predate the six new ones): `'<app>/<screen>'` -> (pattern of the problem,
/// why it is tolerated). A new app is never listed here. An entry that no longer matches anything fails the test (remove it).
const Map<String, List<(String, String)>> kKnownBaseline = {};

/// Screens that are also rendered at text scale 1.3.
const Set<String> kScaleScreens = {'home', 'category', 'categories', 'product', 'cart'};

/// The 8 combinations of width x theme x language at [scale].
List<SmokeCase> matrixCases({double scale = 1}) => [
      for (final w in const [360.0, 412.0])
        for (final dark in const [false, true])
          for (final lang in const ['en', 'ar']) SmokeCase(width: w, dark: dark, lang: lang, scale: scale),
    ];

const List<SmokeCase> kGuestCases = [SmokeCase(width: 360, member: false), SmokeCase(width: 412, dark: true, lang: 'ar', member: false)];

/// Renders [cases] and fails with one readable message: every distinct problem once, with the combinations it happened in.
Future<void> expectCleanRenders(WidgetTester t, TemplateApp app, ScreenInfo screen, List<SmokeCase> cases, {String? tolerateKey}) async {
  final byProblem = <String, List<String>>{};
  for (final c in cases) {
    final problems = await renderScreenCase(t, app, screen, c);
    for (final p in problems) {
      (byProblem['$p'] ??= []).add(c.label);
    }
  }
  final allowed = kKnownBaseline[tolerateKey ?? '${app.id}/${screen.slug}'] ?? const [];
  final used = <int>{};
  final failures = <String>[];
  byProblem.forEach((problem, labels) {
    // overflow numbers are measured with the Flutter SDK's Roboto; with the Ahem fallback every text is twice as wide: not comparable
    if (!realFontLoaded && problem.contains('overflowed by')) return;
    final idx = allowed.indexWhere((a) => RegExp(a.$1).hasMatch(problem));
    if (idx >= 0) {
      used.add(idx);
      return;
    }
    failures.add('  $problem\n      in ${labels.length == cases.length ? 'all ${cases.length} combinations' : labels.join(', ')}');
  });
  for (var i = 0; i < allowed.length; i++) {
    if (!used.contains(i)) failures.add('  stale baseline entry (it no longer matches anything, remove it): ${allowed[i].$1}');
  }
  expect(failures, isEmpty, reason: '${app.id}/${screen.slug} (${screen.kind}):\n${failures.join('\n')}');
}

void main() {
  if (!templatesAvailable()) {
    test('industry app templates render', () {}, skip: 'This test renders every screen of the app templates of the Odoo addon. It needs addons/taqnix_appcanvas/static/templates/apps (at least the 5 shipped apps) and schema/registry.json next to the app folder.');
    return;
  }
  final apps = loadTemplateApps();
  final registry = readJsonFile(kRegistryFile);

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await loadTestFonts();
  });
  tearDownAll(() {
    if (Platform.environment['SMOKE_STATS'] != null) {
      // ignore: avoid_print
      print('template apps smoke: ${SmokeStats.summary()} (real font: $realFontLoaded)');
    }
  });

  test('the template set is what the test was written for', () {
    expect(apps.length, greaterThanOrEqualTo(kMinTemplates), reason: 'app templates found: ${apps.map((a) => a.id).join(', ')}');
    for (final id in kShippedApps) {
      expect(apps.any((a) => a.id == id), isTrue, reason: 'shipped app $id is missing');
    }
    for (final a in apps) {
      expect(a.screens.length, greaterThanOrEqualTo(17), reason: '${a.id} screens');
    }
  });

  // -------------------------------------------------------------------------------------------------- positive controls
  group('the checks catch what they are meant to catch', () {
    testWidgets('a row wider than the screen and a column shorter than its content: overflow', (t) async {
      if (!realFontLoaded) {
        markTestSkipped('needs a real font (Roboto from FLUTTER_ROOT): with Ahem overflow reports are ignored');
        return;
      }
      final app = controlApp([
        {
          'id': 'c_row',
          'type': 'row',
          'children': [
            {'id': 'c_a', 'type': 'column', 'style': {'width': 250, 'height': 40}, 'children': <Object?>[]},
            {'id': 'c_b', 'type': 'column', 'style': {'width': 250, 'height': 40}, 'children': <Object?>[]},
          ],
        },
        {
          'id': 'c_tall',
          'type': 'column',
          'style': {'height': 30},
          'children': [
            {'id': 'c_t1', 'type': 'column', 'style': {'height': 200}, 'children': <Object?>[]},
          ],
        },
      ]);
      final problems = await renderScreenCase(t, app, app.screens.firstWhere((s) => s.slug == 'home'), const SmokeCase(width: 360));
      final msgs = problems.map((p) => '$p').toList();
      expect(msgs.where((m) => m.contains('overflowed by') && m.contains('row#c_row')), isNotEmpty, reason: msgs.join('\n'));
      expect(msgs.where((m) => m.contains('overflowed by') && m.contains('column#c_tall')), isNotEmpty, reason: msgs.join('\n'));
    });

    testWidgets('panels that are not shown at first (second tab, collapsed accordion item) are opened and rendered too', (t) async {
      if (!realFontLoaded) {
        markTestSkipped('needs a real font (Roboto from FLUTTER_ROOT): with Ahem overflow reports are ignored');
        return;
      }
      Map<String, dynamic> wideRow(String id) => {
            'id': id,
            'type': 'row',
            'children': [
              {'id': '$id-a', 'type': 'column', 'style': {'width': 250, 'height': 20}, 'children': <Object?>[]},
              {'id': '$id-b', 'type': 'column', 'style': {'width': 250, 'height': 20}, 'children': <Object?>[]},
            ],
          };
      final app = controlApp([
        {
          'id': 'c_tabs',
          'type': 'tabs',
          'children': [
            {'id': 'c_p1', 'type': 'tab.panel', 'props': {'label': 'First tab'}, 'children': <Object?>[]},
            {'id': 'c_p2', 'type': 'tab.panel', 'props': {'label': 'Second tab'}, 'children': [wideRow('tab_row')]},
          ],
        },
        {
          'id': 'c_acc',
          'type': 'accordion',
          'children': [
            {'id': 'c_i1', 'type': 'accordion.item', 'props': {'title': 'Closed item'}, 'children': [wideRow('acc_row')]},
          ],
        },
      ]);
      final problems = await renderScreenCase(t, app, app.screens.firstWhere((s) => s.slug == 'home'), const SmokeCase(width: 360));
      final msgs = problems.map((p) => '$p').toList();
      expect(msgs.where((m) => m.contains('row#tab_row')), isNotEmpty, reason: msgs.join('\n'));
      expect(msgs.where((m) => m.contains('row#acc_row')), isNotEmpty, reason: msgs.join('\n'));
    });

    testWidgets('an unknown block and a builder that throws', (t) async {
      final app = controlApp([
        {'id': 'c_unknown', 'type': 'hologram.deluxe'},
        {'id': 'c_ok', 'type': 'text', 'props': {'text': 'fine'}},
      ]);
      final problems = await renderScreenCase(t, app, app.screens.firstWhere((s) => s.slug == 'home'), const SmokeCase(width: 360));
      expect(problems.map((p) => '$p'), contains(predicate<String>((m) => m.contains('engine_unknown_type') && m.contains('hologram.deluxe'))));
    });

    testWidgets('a clean screen reports nothing and the scroll reaches every block', (t) async {
      final app = controlApp([
        for (var i = 0; i < 30; i++) {'id': 'c_$i', 'type': 'text', 'props': {'text': 'Line number $i'}, 'style': {'padding': 20}},
      ]);
      final problems = await renderScreenCase(t, app, app.screens.firstWhere((s) => s.slug == 'home'), const SmokeCase(width: 360));
      expect(problems, isEmpty, reason: problems.join('\n'));
    });
  });

  // -------------------------------------------------------------------------------------------------- the apps
  final builders = buildNodeRegistry();

  test('the static check reports unknown blocks, props, style keys, icons, actions and data sources', () {
    final app = controlApp([
      {'id': 's1', 'type': 'hologram'},
      {
        'id': 's2',
        'type': 'text',
        'props': {'text': 'x', 'bogus': 1},
        'style': {'wobble': 3},
      },
      {
        'id': 's3',
        'type': 'icon',
        'props': {'name': 'fluent_no_such_icon_xyz'},
      },
      {
        'id': 's4',
        'type': 'button',
        'props': {
          'label': 'x',
          'action': {'type': 'teleport'},
        },
      },
      {
        'id': 's5',
        'type': 'product.list',
        'props': {
          'source': {'kind': 'comets', 'query': <String, dynamic>{}},
        },
      },
    ]);
    final issues = templateStaticIssues(app, registry, builders).where((i) => i.startsWith('home ')).join('\n');
    for (final expected in ['unknown block type "hologram"', 'unknown prop "text.bogus"', 'unknown style key "wobble"', 'unknown icon "fluent_no_such_icon_xyz"', 'unknown action type "teleport"', 'unknown data source kind "comets"']) {
      expect(issues, contains(expected));
    }
  });
  for (final app in apps) {
    group(app.id, () {
      test('release: engine version, navigation, icons, blocks and props are known to the engine', () {
        expect(app.rel.minEngine, lessThanOrEqualTo(AppConfig.engineVersion), reason: 'the release needs engine ${app.rel.minEngine}, this build has ${AppConfig.engineVersion}');
        expect(app.langs, containsAll(['en', 'ar']));
        expect(app.rel.language('ar').rtl, isTrue);
        expect(app.nav.tabs, isTrue);
        final issues = templateStaticIssues(app, registry, builders);
        expect(issues, isEmpty, reason: issues.join('\n'));
      });

      for (final screen in app.screens) {
        testWidgets('${screen.slug} (${screen.kind}${screen.isTab ? ', tab' : ''})', (t) async {
          await expectCleanRenders(t, app, screen, [...matrixCases(), ...kGuestCases]);
        }, timeout: const Timeout(Duration(minutes: 3)));

        if (kScaleScreens.contains(screen.slug)) {
          testWidgets('${screen.slug} at text scale 1.3', (t) async {
            await expectCleanRenders(t, app, screen, matrixCases(scale: 1.3), tolerateKey: '${app.id}/${screen.slug}@1.3');
          }, timeout: const Timeout(Duration(minutes: 3)));
        }
      }
    });
  }
}
