// Disk cache of the compiled release (docs/ENGINE.md §1): `release.json` + ETag, and each fetched screen + ETag.
import 'dart:io';

import 'package:path_provider/path_provider.dart';

class CachedDoc {
  const CachedDoc(this.body, this.etag);
  final String body;
  final String etag;
}

abstract class ReleaseDisk {
  Future<CachedDoc?> readRelease();
  Future<void> writeRelease(CachedDoc doc);
  Future<CachedDoc?> readScreen(String slug);
  Future<void> writeScreen(String slug, CachedDoc doc);
  Future<void> clear();
}

/// Files under the app-support directory (`appcanvas/release.json`, `appcanvas/screens/<slug>.json`). Every IO error is
/// swallowed: a broken cache only means a network fetch.
class FileReleaseDisk implements ReleaseDisk {
  FileReleaseDisk({Future<Directory> Function()? root}) : _rootLoader = root ?? getApplicationSupportDirectory;

  final Future<Directory> Function() _rootLoader;
  Directory? _dir;

  static final RegExp _safeSlug = RegExp(r'^[a-z0-9][a-z0-9_-]{0,63}$');

  Future<Directory> _root() async {
    final d = _dir ??= Directory('${(await _rootLoader()).path}/appcanvas');
    if (!d.existsSync()) await Directory('${d.path}/screens').create(recursive: true);
    return d;
  }

  Future<CachedDoc?> _read(String path) async {
    try {
      final f = File(path);
      if (!f.existsSync()) return null;
      final meta = File('$path.etag');
      return CachedDoc(await f.readAsString(), meta.existsSync() ? await meta.readAsString() : '');
    } catch (_) {
      return null;
    }
  }

  Future<void> _write(String path, CachedDoc doc) async {
    try {
      // write-then-rename so a crash never leaves a truncated release behind
      final tmp = File('$path.tmp');
      await tmp.writeAsString(doc.body, flush: true);
      await tmp.rename(path);
      await File('$path.etag').writeAsString(doc.etag, flush: true);
    } catch (_) {
      // cache is best effort
    }
  }

  @override
  Future<CachedDoc?> readRelease() async => _read('${(await _root()).path}/release.json');

  @override
  Future<void> writeRelease(CachedDoc doc) async => _write('${(await _root()).path}/release.json', doc);

  @override
  Future<CachedDoc?> readScreen(String slug) async => _safeSlug.hasMatch(slug) ? _read('${(await _root()).path}/screens/$slug.json') : null;

  @override
  Future<void> writeScreen(String slug, CachedDoc doc) async {
    if (_safeSlug.hasMatch(slug)) await _write('${(await _root()).path}/screens/$slug.json', doc);
  }

  @override
  Future<void> clear() async {
    try {
      final d = await _root();
      if (d.existsSync()) await d.delete(recursive: true);
      _dir = null;
    } catch (_) {
      // ignore
    }
  }
}

/// In-memory implementation (tests, preview sessions).
class MemoryReleaseDisk implements ReleaseDisk {
  CachedDoc? release;
  final Map<String, CachedDoc> screens = {};

  @override
  Future<CachedDoc?> readRelease() async => release;
  @override
  Future<void> writeRelease(CachedDoc doc) async => release = doc;
  @override
  Future<CachedDoc?> readScreen(String slug) async => screens[slug];
  @override
  Future<void> writeScreen(String slug, CachedDoc doc) async => screens[slug] = doc;
  @override
  Future<void> clear() async {
    release = null;
    screens.clear();
  }
}
