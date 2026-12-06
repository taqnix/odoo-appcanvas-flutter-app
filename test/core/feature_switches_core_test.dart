// Release `features` switches in the core layer: "Recently viewed" and "Search history" record and show nothing while they are off,
// and erase what an earlier release stored on the device.
import 'package:appcanvas_app/core/api/storage.dart';
import 'package:appcanvas_app/core/providers.dart';
import 'package:appcanvas_app/features/catalog/state/browser_query.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support.dart';

Future<void> settle() async {
  for (var i = 0; i < 6; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  group('Recently viewed switch', () {
    late CoreStorage storage;
    ProviderContainer containerFor(Map<String, Object?>? features) {
      final c = makeContainer(FakeAdapter(), storage: storage, release: features == null ? const {} : {'features': features});
      addTearDown(c.dispose);
      return c;
    }

    setUp(() async {
      storage = CoreStorage.memory();
      await storage.init();
    });

    test('a release without the key records and shows what was browsed (today\'s behaviour)', () async {
      for (final f in <Map<String, Object?>?>[null, {}, {'recentlyViewed': true}]) {
        final c = containerFor(f);
        c.read(recentlyViewedProvider.notifier).add(7);
        await settle();
        expect(c.read(recentlyViewedProvider), contains(7), reason: '$f');
      }
    });

    test('off: nothing is recorded, in memory or on the device', () async {
      final c = containerFor({'recentlyViewed': false});
      final rv = c.read(recentlyViewedProvider.notifier);
      rv.add(1);
      rv.add(2);
      await settle();
      expect(c.read(recentlyViewedProvider), isEmpty);
      expect(storage.prefs.getStringList(StorageKeys.recentlyViewed), isNull);
    });

    test('off: what an earlier release stored is erased and never shown', () async {
      await storage.prefs.setStringList(StorageKeys.recentlyViewed, ['5', '6']);
      final c = containerFor({'recentlyViewed': false});
      expect(c.read(recentlyViewedProvider), isEmpty);
      await settle();
      expect(storage.prefs.getStringList(StorageKeys.recentlyViewed), isNull);
    });

    test('switched on again later: it records again (the list starts empty)', () async {
      await storage.prefs.setStringList(StorageKeys.recentlyViewed, ['5']);
      containerFor({'recentlyViewed': false}).read(recentlyViewedProvider);
      await settle();
      final c = containerFor({'recentlyViewed': true});
      expect(c.read(recentlyViewedProvider), isEmpty);
      c.read(recentlyViewedProvider.notifier).add(9);
      await settle();
      expect(c.read(recentlyViewedProvider), [9]);
    });
  });

  group('Search history switch', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    Future<RecentSearches> searches(Map<String, Object?>? features) async {
      final c = ProviderContainer(overrides: [
        recentSearchesProvider.overrideWith((ref) => RecentSearches(enabled: () => features == null || features['searchHistory'] != false)),
      ]);
      addTearDown(c.dispose);
      return c.read(recentSearchesProvider);
    }

    test('on (or not in the release): searches are stored and listed', () async {
      for (final f in <Map<String, Object?>?>[null, {'searchHistory': true}]) {
        SharedPreferences.setMockInitialValues({});
        final r = await searches(f);
        expect(await r.add('shoes'), ['shoes']);
        expect(await r.load(), ['shoes']);
      }
    });

    test('off: add stores nothing and returns nothing', () async {
      final r = await searches({'searchHistory': false});
      expect(await r.add('shoes'), isEmpty);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList(RecentSearches.prefsKey), isNull);
      expect(await r.load(), isEmpty);
    });

    test('off: what an earlier release stored is not shown and is erased', () async {
      SharedPreferences.setMockInitialValues({RecentSearches.prefsKey: ['shoes', 'bags']});
      final r = await searches({'searchHistory': false});
      expect(await r.load(), isEmpty);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey(RecentSearches.prefsKey), isFalse);
    });

    test('the provider reads the release features (ProviderContainer with a release config)', () async {
      SharedPreferences.setMockInitialValues({RecentSearches.prefsKey: ['shoes']});
      final off = makeContainer(FakeAdapter(), release: {'features': {'searchHistory': false}});
      addTearDown(off.dispose);
      expect(await off.read(recentSearchesProvider).load(), isEmpty);
      SharedPreferences.setMockInitialValues({RecentSearches.prefsKey: ['shoes']});
      final on = makeContainer(FakeAdapter());
      addTearDown(on.dispose);
      expect(await on.read(recentSearchesProvider).load(), ['shoes']);
    });
  });
}
