// On-disk copy of the last good data results (docs/ENGINE.md §8 "Offline"): one JSON file under the app-support
// directory (`appcanvas/data_cache.json`), entries ordered least → most recently used, capped at [kDataDiskMaxBytes].
// Every IO error is swallowed: a broken file only means an empty offline cache.
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../../core/json.dart';
import '../../core/repositories.dart';

/// Upper bound of the persisted results (sum of the encoded entry sizes).
const int kDataDiskMaxBytes = 2 * 1024 * 1024;

/// One persisted result: cache key, fetch time, encoded [DataResult].
class DiskEntry {
  DiskEntry(this.key, this.at, this.body);
  final String key;
  final DateTime at;
  /// `jsonEncode` of [encodeResult]
  final String body;
  int get size => body.length + key.length + 24;
}

JsonMap encodeResult(DataResult r) => {'items': r.items, 'total': r.total, 'totalPages': r.totalPages, 'kind': r.kind};

DataResult decodeResult(Object? j) {
  final m = asMap(j);
  return DataResult(items: asMapList(m['items']), total: intOf(m['total']), totalPages: intOf(m['totalPages'], 1), kind: str(m['kind']));
}

abstract class DataDisk {
  /// Entries, least recently used first.
  Future<List<DiskEntry>> read();
  Future<void> write(List<DiskEntry> entries);
}

/// In-memory implementation (tests).
class MemoryDataDisk implements DataDisk {
  List<DiskEntry> entries = [];
  int writes = 0;
  @override
  Future<List<DiskEntry>> read() async => List.of(entries);
  @override
  Future<void> write(List<DiskEntry> e) async {
    writes++;
    entries = List.of(e);
  }
}

class FileDataDisk implements DataDisk {
  FileDataDisk({Future<Directory> Function()? root}) : _rootLoader = root ?? getApplicationSupportDirectory;
  final Future<Directory> Function() _rootLoader;

  Future<File> _file() async {
    final d = Directory('${(await _rootLoader()).path}/appcanvas');
    if (!d.existsSync()) await d.create(recursive: true);
    return File('${d.path}/data_cache.json');
  }

  @override
  Future<List<DiskEntry>> read() async {
    try {
      final f = await _file();
      if (!f.existsSync()) return const [];
      final j = asMap(jsonDecode(await f.readAsString()));
      if (intOf(j['v']) != 1) return const [];
      return [
        for (final e in asMapList(j['entries']))
          if (str(e['k']).isNotEmpty && e['r'] is String) DiskEntry(str(e['k']), DateTime.fromMillisecondsSinceEpoch(intOf(e['at'])), e['r'] as String),
      ];
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<void> write(List<DiskEntry> entries) async {
    try {
      final f = await _file();
      final body = jsonEncode({
        'v': 1,
        'entries': [for (final e in entries) {'k': e.key, 'at': e.at.millisecondsSinceEpoch, 'r': e.body}],
      });
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(body, flush: true);
      await tmp.rename(f.path);
    } catch (_) {
      // best effort
    }
  }
}
