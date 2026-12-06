import 'package:appcanvas_app/app/app.dart';
import 'package:appcanvas_app/core/providers.dart';
import 'package:appcanvas_app/core/repositories.dart';
import 'package:appcanvas_app/engine/data/data_disk.dart';
import 'package:appcanvas_app/engine/data/data_layer.dart';
import 'package:appcanvas_app/engine/screen/screen_host.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('sign-out cleaners empty the on-disk data cache too', () async {
    SharedPreferences.setMockInitialValues({});
    final disk = MemoryDataDisk();
    final c = ProviderContainer(overrides: [...engineOverrides(const BootValues()), dataDiskProvider.overrideWithValue(disk)]);
    addTearDown(c.dispose);
    final cache = c.read(dataCacheProvider);
    cache.put('wishlist-ish', CachedResult(const DataResult(items: [{'id': 1}], total: 1), DateTime(2026)));
    await cache.flushed();
    expect(disk.entries, hasLength(1));
    for (final clean in c.read(signOutCleanersProvider)) {
      await clean();
    }
    expect(disk.entries, isEmpty);
    expect(cache.length, 0);
  });
}
