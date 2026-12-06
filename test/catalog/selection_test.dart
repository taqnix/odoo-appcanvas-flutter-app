import 'package:appcanvas_app/core/models/catalog.dart';
import 'package:appcanvas_app/core/models/common.dart';
import 'package:appcanvas_app/core/providers.dart';
import 'package:appcanvas_app/features/catalog/state/selection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';
import 'support/fixtures.dart';

void main() {
  group('ProductSelection (pure)', () {
    test('resolves a variation only when every option is chosen', () {
      final s = ProductSelection.initial(variableDetail()).copyWith(variations: dressVariations());
      expect(s.complete, isFalse);
      expect(s.missing.map((a) => a.slug), ['a1', 'a2']);
      expect(s.variation, isNull);
      final s2 = s.copyWith(selected: {'a1': 'v25', 'a2': 'v31'});
      expect(s2.variation?.id, 24);
      expect(s2.price.fCurrent, r'$46.00');
      expect(s2.cartAttributes, {'a1': 'v25', 'a2': 'v31'});
    });

    test('"any" attribute values (empty) match every option', () {
      final s = ProductSelection.initial(variableDetail()).copyWith(variations: dressVariations(), selected: {'a1': 'v26', 'a2': 'v28'});
      expect(s.variation?.id, 25);
      expect(s.onBackorder, isTrue);
      expect(s.combinationUnavailable, isFalse);
      expect(s.copyWith(selected: {'a1': 'v26', 'a2': 'v31'}).variation?.id, 25);
    });

    test('exact values win over "any"', () {
      final vars = [
        ...dressVariations(),
        Variation(id: 30, attributes: const {'a1': 'v25', 'a2': ''}, price: Money.zero),
      ];
      final s = ProductSelection.initial(variableDetail()).copyWith(variations: vars, selected: {'a1': 'v25', 'a2': 'v28'});
      expect(s.variation?.id, 23);
    });

    test('unavailable options depend on the other choices', () {
      final d = variableDetail();
      final size = d.attributes.first;
      final color = d.attributes.last;
      final base = ProductSelection.initial(d).copyWith(variations: dressVariations());
      expect(base.isOptionAvailable(color, 'v31'), isTrue);
      final small = base.copyWith(selected: {'a1': 'v24'});
      expect(small.isOptionAvailable(color, 'v31'), isFalse);
      expect(small.isOptionAvailable(color, 'v28'), isTrue);
      final blue = base.copyWith(selected: {'a2': 'v31'});
      expect(blue.isOptionAvailable(size, 'v24'), isFalse);
      expect(blue.isOptionAvailable(size, 'v26'), isTrue);
      expect(base.copyWith(selected: {'a1': 'v24', 'a2': 'v31'}).combinationUnavailable, isTrue);
    });

    test('before a full choice the loaded variations decide the stock line, not a stale parent status', () {
      final vars = [
        Variation(id: 40, attributes: const {'a1': 'v24', 'a2': 'v28'}, price: Money.zero, stockStatus: 'instock'),
        Variation(id: 41, attributes: const {'a1': 'v25', 'a2': 'v31'}, price: Money.zero, stockStatus: 'outofstock'),
      ];
      final s = ProductSelection.initial(variableDetail()).copyWith(variations: vars);
      expect(s.stockStatus, 'instock');
      expect(s.inStock, isTrue);
      final none = ProductSelection.initial(variableDetail()).copyWith(variations: [
        Variation(id: 41, attributes: const {'a1': 'v25', 'a2': 'v31'}, price: Money.zero, stockStatus: 'outofstock'),
      ]);
      expect(none.inStock, isFalse);
    });

    test('everything is available while variations load', () {
      final d = variableDetail();
      final s = ProductSelection.initial(d).copyWith(selected: {'a1': 'v24'});
      expect(s.variationsLoading, isTrue);
      expect(s.isOptionAvailable(d.attributes.last, 'v31'), isTrue);
    });

    test('default attributes are preselected (exact slugs)', () {
      final s = ProductSelection.initial(variableDetail(defaults: {'a1': 'v25', 'a2': 'v28'}));
      expect(s.selected, {'a1': 'v25', 'a2': 'v28'});
      expect(s.copyWith(variations: dressVariations()).variation?.id, 23);
    });

    test('unknown default values are ignored', () {
      final s = ProductSelection.initial(variableDetail(defaults: {'a1': 'xxl'}));
      expect(s.selected, isEmpty);
    });

    test('slugs are opaque: no prefix stripping, no case folding, no matching by display name', () {
      final d = variableDetail();
      // default attributes keyed by a prefixed slug or by the display name, valued by the option name or in another case: all ignored
      for (final defaults in [
        {'attribute_a1': 'v25'},
        {'pa_a1': 'v25'},
        {'Size': 'v25'},
        {'a1': 'M'},
        {'a1': 'V25'},
        {' a1': 'v25'},
      ]) {
        expect(ProductSelection.initial(variableDetail(defaults: defaults)).selected, isEmpty, reason: '$defaults');
      }
      // a variation that stores the display names (or a prefixed key) is not matched to an option
      final size = d.attributes.first;
      final byName = Variation(id: 90, attributes: const {'Size': 'M'}, price: Money.zero);
      final prefixed = Variation(id: 91, attributes: const {'attribute_a1': 'v25'}, price: Money.zero);
      expect(variationValue(byName, size), isNull);
      expect(variationValue(prefixed, size), isNull);
      expect(variationValue(Variation(id: 92, attributes: const {'a1': 'v25'}, price: Money.zero), size), 'v25');
      // a variation with another option slug never resolves
      final other = ProductSelection.initial(d).copyWith(variations: [Variation(id: 93, attributes: const {'a1': 'v25', 'a2': 'v28'}, price: Money.zero)], selected: {'a1': 'v26', 'a2': 'v28'});
      expect(other.variation, isNull);
      expect(other.combinationUnavailable, isTrue);
    });

    test('quantity is clamped to min/max/stock and snapped to the step', () {
      final s = ProductSelection.initial(simpleDetail(minQty: 2, stepQty: 2, maxQty: 10));
      expect(s.quantity, 2);
      expect(s.clampQty(0), 2);
      expect(s.clampQty(5), 4);
      expect(s.clampQty(99), 10);
      final stock = ProductSelection.initial(simpleDetail(qty: 3));
      expect(stock.clampQty(10), 3);
      final single = ProductSelection.initial(simpleDetail(soldIndividually: true));
      expect(single.maxQty, 1);
      expect(single.clampQty(4), 1);
      final backorder = ProductSelection.initial(simpleDetail(stock: 'onbackorder', qty: 0));
      expect(backorder.maxQty, isNull);
      expect(backorder.clampQty(40), 40);
    });

    test('variation stock caps the quantity', () {
      final s = ProductSelection.initial(variableDetail()).copyWith(variations: dressVariations(), selected: {'a1': 'v25', 'a2': 'v28'}, rawQuantity: 9);
      expect(s.maxQty, 3);
      expect(s.quantity, 3);
    });
  });

  group('productSelectionProvider', () {
    late FakeCatalogRepo repo;
    late ProviderContainer c;
    setUp(() {
      repo = FakeCatalogRepo()..variationsById = {20: dressVariations()};
      c = ProviderContainer(overrides: [catalogRepositoryProvider.overrideWithValue(repo)]);
      addTearDown(c.dispose);
    });

    test('loads variations lazily once per product and resolves selections', () async {
      final key = ProductKey(variableDetail());
      final sub = c.listen(productSelectionProvider(key), (_, _) {});
      addTearDown(sub.close);
      expect(c.read(productSelectionProvider(key)).variationsLoading, isTrue);
      await pumpEventQueue();
      expect(c.read(productSelectionProvider(key)).variations, hasLength(5));
      final ctl = c.read(productSelectionProvider(key).notifier);
      ctl.select('a1', 'v25');
      ctl.select('a2', 'v28');
      expect(c.read(productSelectionProvider(key)).variation?.id, 23);
      ctl.setQuantity(10);
      expect(c.read(productSelectionProvider(key)).quantity, 3);
      ctl.select('a2', 'v28'); // tapping again clears
      expect(c.read(productSelectionProvider(key)).variation, isNull);
      // a second key with the same id shares the state; variations are not fetched again
      expect(c.read(productSelectionProvider(ProductKey(variableDetail()))).selected, {'a1': 'v25'});
      expect(repo.variationsCalls, 1);
    });

    test('simple products never request variations', () async {
      final key = ProductKey(simpleDetail());
      final sub = c.listen(productSelectionProvider(key), (_, _) {});
      addTearDown(sub.close);
      await pumpEventQueue();
      expect(repo.variationsCalls, 0);
      expect(c.read(productSelectionProvider(key)).variationsLoading, isFalse);
    });

    test('variation load errors are kept and can be retried', () async {
      repo.variationsError = Exception('offline');
      final key = ProductKey(variableDetail());
      final sub = c.listen(productSelectionProvider(key), (_, _) {});
      addTearDown(sub.close);
      await pumpEventQueue();
      expect(c.read(productSelectionProvider(key)).variationsError, isNotNull);
      repo.variationsError = null;
      await c.read(productSelectionProvider(key).notifier).retryVariations();
      expect(c.read(productSelectionProvider(key)).variations, hasLength(5));
      expect(c.read(productSelectionProvider(key)).variationsError, isNull);
    });

    test('revealMissing and grouped quantities', () {
      final key = ProductKey(variableDetail());
      final sub = c.listen(productSelectionProvider(key), (_, _) {});
      addTearDown(sub.close);
      final ctl = c.read(productSelectionProvider(key).notifier);
      ctl.revealMissing();
      ctl.setGroupedQuantity(7, -2);
      final s = c.read(productSelectionProvider(key));
      expect(s.showMissing, isTrue);
      expect(s.groupedQty[7], 0);
    });
  });
}
