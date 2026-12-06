// Test harness: renders nodes inside a real EngineScope + ScreenRuntime with fake repositories.
import 'dart:async';

import 'package:appcanvas_app/app/blocks.dart';
import 'package:appcanvas_app/core/json.dart';
import 'package:appcanvas_app/core/models/catalog.dart';
import 'package:appcanvas_app/core/repositories.dart';
import 'package:appcanvas_app/engine/contracts.dart';
import 'package:appcanvas_app/engine/data/data_layer.dart';
import 'package:appcanvas_app/engine/expr/expr.dart';
import 'package:appcanvas_app/engine/release/release.dart';
import 'package:appcanvas_app/engine/render/engine_scope.dart';
import 'package:appcanvas_app/engine/render/layout_parent.dart';
import 'package:appcanvas_app/engine/render/node_view.dart';
import 'package:appcanvas_app/engine/theme/theme_data.dart';
import 'package:appcanvas_app/engine/theme/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const JsonMap kTheme = {
  'colors': {
    'light': {'primary': '#2F6BFF', 'text': '#14171F', 'background': '#FFFFFF', 'surface': '#F5F6F8', 'sale': '#E11D48'},
    'dark': {'primary': '#6B94FF', 'text': '#F2F4F8', 'background': '#0E1117'},
  },
  'spacing': {'xs': 4, 'sm': 8, 'md': 16, 'lg': 24},
  'shape': {
    'radius': {'sm': 6, 'md': 12, 'lg': 20, 'pill': 999},
  },
  'elevation': {
    'sm': {'y': 1, 'blur': 3, 'opacity': 0.1},
    'md': {'y': 4, 'blur': 12, 'opacity': 0.12},
  },
  'typography': {
    'fontFamily': null,
    'scale': {
      'body': {'size': 14, 'weight': 400, 'height': 1.5},
      'title': {'size': 18, 'weight': 600, 'height': 1.35},
    },
  },
  'components': {
    'button': {'height': 48, 'radius': 'md'},
  },
};

/// Records every batch and answers each request with [items] (or per-kind items).
class FakeCatalog implements CatalogRepository {
  FakeCatalog({this.items = const {}, this.fail = false});
  Map<String, List<JsonMap>> items;
  bool fail;
  final List<List<DataRequest>> batches = [];
  final List<JsonMap> scopes = [];
  Completer<void>? gate;

  @override
  Future<Map<String, DataResult>> batch(List<DataRequest> requests, {JsonMap scope = const {}}) async {
    batches.add(requests);
    scopes.add(scope);
    if (gate != null) await gate!.future;
    if (fail) throw Exception('offline');
    return {for (final r in requests) r.key: DataResult(items: items[r.source['kind']] ?? const [], total: 30, totalPages: 3, kind: '${r.source['kind']}')};
  }

  @override
  Future<ProductDetail> product(int id) async => ProductDetail.fromJson({
    'id': id,
    'name': 'P$id',
    'price': {
      'current': 100,
      'formatted': {'current': r'$1.00'},
    },
    'description': '',
  });

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

ScreenDef screenOf(List<JsonMap> children, {String kind = 'custom', String slug = 'test', String scroll = 'vertical'}) => ScreenDef.fromJson({
  'slug': slug,
  'kind': kind,
  'scroll': scroll,
  'regions': {
    'body': {'id': 'body', 'type': 'region', 'children': children},
  },
});

Node node(JsonMap j) => Node.fromJson(j);

/// Pumps [nodes] in a column (screen body semantics) with the full engine registry.
Future<({ScreenRuntime runtime, FakeCatalog catalog})> pumpNodes(
  WidgetTester tester,
  List<JsonMap> nodes, {
  Map<String, Object?> vars = const {},
  bool rtl = false,
  Size size = const Size(390, 844),
  bool dark = false,
  FakeCatalog? catalog,
  List<Override> overrides = const [],
  LayoutAxis axis = LayoutAxis.list,
  double textScale = 1,
  String iconSet = 'material',
  Locale? locale,
  bool fixed = false,
}) async {
  final cat = catalog ?? FakeCatalog();
  // fixed: a screen with `scroll: none` — the body is a bounded vertical flex like the real one (blocks may fill its height)
  final def = screenOf(nodes, scroll: fixed ? 'none' : 'vertical');
  final rt = ScreenRuntime(
    screen: def,
    params: const {},
    data: DataController(repository: () => cat, cache: DataCache(), lang: 'en', currency: r'$'),
  );
  final tokens = AppTokens({...kTheme, 'iconSet': iconSet}, dark: dark);
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [nodeRegistryProvider.overrideWithValue(buildNodeRegistry()), ...overrides],
      child: MaterialApp(
        theme: buildThemeData(tokens),
        locale: locale,
        supportedLocales: locale == null ? const [Locale('en', 'US')] : [const Locale('en'), locale],
        localizationsDelegates: locale == null ? null : GlobalMaterialLocalizations.delegates,
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
            child: Directionality(
              textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
              child: Scaffold(
                body: EngineScope(
                  vars: vars,
                  registry: buildNodeRegistry(),
                  lang: 'en',
                  defaultLang: 'en',
                  options: const ExprOptions(),
                  runtime: rt,
                  child: fixed
                      ? LayoutParent(
                          axis: LayoutAxis.v,
                          child: EngineFlex(direction: Axis.vertical, crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final n in nodes) NodeView(Node.fromJson(n))]),
                        )
                      : SingleChildScrollView(
                          child: LayoutParent(
                            axis: axis,
                            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final n in nodes) NodeView(Node.fromJson(n))]),
                          ),
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  addTearDown(rt.dispose);
  return (runtime: rt, catalog: cat);
}
