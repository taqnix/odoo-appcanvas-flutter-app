// Regression tests found by template_apps_smoke_test.dart (the industry app templates rendered on the real engine):
//  - product.list `carousel` / category.list scrollable cells whose item template is a block that shrinks or flexes in a row (a `column`,
//    or any block with `style.flex`) put a Flexible / Expanded directly under the cell's SizedBox: "Incorrect use of ParentDataWidget"
//    (in a release build the item then does not render at all);
//  - category.list `chips`: the loading skeleton put a FractionallySizedBox in the unbounded scroll row ("BoxConstraints forces an
//    infinite width", the layout error boundary then hid the block).
import 'dart:async';

import 'package:appcanvas_app/engine/render/diagnostics.dart';
import 'package:appcanvas_app/engine/render/layout_parent.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';

Map<String, dynamic> _product(int id, String name) => {
      'id': id,
      'type': 'simple',
      'name': name,
      'price': {
        'current': 1000,
        'formatted': {'current': r'$10.00'},
      },
    };

Map<String, dynamic> _term(int id, String name) => {'id': id, 'name': name, 'slug': name.toLowerCase(), 'taxonomy': 'product_cat', 'parent': 0, 'count': 3};

/// An item template whose root is a block that shrinks in a row (`column`), optionally also flexing.
Map<String, dynamic> _itemColumn(String id, {Map<String, dynamic> style = const {}}) => {
      'id': id,
      'type': 'column',
      'style': {'background': '#EEEEEE', 'padding': 8, ...style},
      'children': [
        {'id': '$id-t', 'type': 'text', 'props': {'text': '{{item.name}}'}},
      ],
    };

void main() {
  setUp(() {
    resetEngineIssues();
    LayoutErrorBoundary.debugForwardErrors = true;
  });
  tearDown(() => LayoutErrorBoundary.debugForwardErrors = false);

  group('product.list carousel with a column item template', () {
    for (final entry in {'a shrinking column': <String, dynamic>{}, 'a column with style.flex': {'flex': 1}}.entries) {
      testWidgets('${entry.key} renders in a SizedBox cell without ParentDataWidget errors', (t) async {
        await pumpNodes(
          t,
          [
            {
              'id': 'pl',
              'type': 'product.list',
              'props': {
                'source': {'kind': 'products', 'query': <String, dynamic>{}},
                'layout': 'carousel',
                'itemWidth': 150,
                'maxItems': 3,
              },
              'slots': {
                'item': [_itemColumn('card', style: entry.value)],
              },
            },
          ],
          catalog: FakeCatalog(items: {
            'products': [_product(1, 'Dates'), _product(2, 'Baklava'), _product(3, 'Truffles')],
          }),
        );
        await t.pump();
        await t.pump();
        expect(t.takeException(), isNull);
        expect(debugReportedEngineIssues.where((i) => i.startsWith('engine_')), isEmpty);
        expect(find.text('Dates'), findsOneWidget);
        expect(find.text('Baklava'), findsOneWidget);
        // each cell is itemWidth wide
        final cell = find.ancestor(of: find.text('Dates'), matching: find.byWidgetPredicate((w) => w is SizedBox && w.width == 150));
        expect(cell, findsWidgets);
      });
    }
  });

  group('category.list', () {
    for (final layout in ['cards', 'circles', 'chips']) {
      testWidgets('$layout (scrollable) with a column item template renders without errors', (t) async {
        await pumpNodes(
          t,
          [
            {
              'id': 'cl',
              'type': 'category.list',
              'props': {
                'source': {'kind': 'terms', 'query': <String, dynamic>{}},
                'layout': layout,
                'scrollable': true,
              },
              'slots': {
                'item': [_itemColumn('cell')],
              },
            },
          ],
          catalog: FakeCatalog(items: {
            'terms': [_term(1, 'Dates'), _term(2, 'Sweets')],
          }),
        );
        await t.pump();
        await t.pump();
        expect(t.takeException(), isNull);
        expect(debugReportedEngineIssues.where((i) => i.startsWith('engine_')), isEmpty);
        expect(find.text('Dates'), findsOneWidget);
      });
    }

    for (final layout in ['chips', 'cards', 'circles']) {
      testWidgets('$layout: the loading skeleton lays out (no unbounded width) and gives way to the items', (t) async {
        final gate = Completer<void>();
        final catalog = FakeCatalog(items: {
          'terms': [_term(1, 'Dates'), _term(2, 'Sweets')],
        })
          ..gate = gate;
        await pumpNodes(
          t,
          [
            {
              'id': 'cl',
              'type': 'category.list',
              'props': {
                'source': {'kind': 'terms', 'query': <String, dynamic>{}},
                'layout': layout,
                'scrollable': true,
              },
            },
          ],
          catalog: catalog,
        );
        await t.pump();
        expect(t.takeException(), isNull, reason: 'skeleton frame');
        expect(debugReportedEngineIssues.where((i) => i.startsWith('engine_')), isEmpty);
        expect(find.text('Dates'), findsNothing);
        gate.complete();
        await t.pump();
        await t.pump();
        expect(t.takeException(), isNull);
        expect(find.text('Dates'), findsOneWidget);
      });
    }
  });
}
