import 'dart:convert';
import 'dart:io';

import 'package:appcanvas_app/app/blocks.dart';
import 'package:appcanvas_app/engine/blocks/register.dart';
import 'package:appcanvas_app/engine/contracts.dart';
import 'package:appcanvas_app/engine/registry.g.dart';
import 'package:flutter_test/flutter_test.dart';

/// Registry components the engine does not draw yet (empty: every component is registered).
const Set<String> kPendingComponents = {};

void main() {
  final registry = jsonDecode(File('test/fixtures/registry.json').readAsStringSync()) as Map<String, dynamic>;
  final components = (registry['components'] as Map).cast<String, dynamic>();

  test('the registry has the 87 components of this engine, including the quick-commerce, category layout, account layout and info.rows ones, each with a builder', () {
    expect(components.length, 87);
    expect(kComponentTypes.length, 87);
    final built = buildNodeRegistry();
    for (final t in ['particles', 'location.bar', 'search.bar', 'promo.grid', 'announcement', 'tabs', 'tab.panel', 'category.groups', 'category.panes', 'account.stats', 'account.orderTracker', 'info.rows']) {
      expect(components.containsKey(t), isTrue, reason: t);
      expect(built.has(t) || (components[t] as Map)['internal'] == true, isTrue, reason: 'builder for $t');
    }
    expect(kEngineComponents, containsAll(['particles', 'location.bar', 'category.groups', 'category.panes', 'info.rows']));
  });

  test('every non-internal registry component has a builder', () {
    final built = buildNodeRegistry();
    final missing = [
      for (final e in components.entries)
        if ((e.value as Map)['internal'] != true && !built.has(e.key) && !kPendingComponents.contains(e.key)) e.key,
    ];
    expect(missing, isEmpty, reason: 'no builder for: ${missing.join(', ')}');
  });

  test('the engine registers exactly its own components', () {
    final r = NodeRegistry();
    registerEngineBlocks(r);
    expect(r.types.toSet(), kEngineComponents);
    expect(kEngineComponents.every(components.containsKey), isTrue);
  });

  test('generated registry metadata is in sync with schema/registry.json', () {
    expect(kComponentTypes.toSet(), components.keys.toSet());
    for (final e in components.entries) {
      final props = ((e.value as Map)['props'] as Map? ?? const {}).keys.toSet();
      expect(kComponentProps[e.key]!.keys.toSet(), props, reason: e.key);
    }
    expect(kActionTypes, (registry['actions'] as Map).keys.toSet());
  });
}
