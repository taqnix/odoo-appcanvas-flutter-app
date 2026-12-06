// Generates lib/engine/icons.fluent.g.dart from ../schema/icons.fluent.json (+ ../schema/icon-map.json when present).
//
//   dart run tool/build_fluent_icons.dart [--map path/to/icon-map.json]
//
// Output (docs/ICONS.md):
//   kFluentIconMap     'fluent_<name>' / 'fluent_<name>_filled'  ->  FluentIcons.<name>_<size>_regular / _filled
//   kMaterialToFluent  Material curated name -> Fluent icon name (icon-map.json), entries whose target is not in
//                      kFluentIconMap are dropped and listed on stdout; no icon-map.json -> an empty map
//
// The output is Dart CODE referencing the package's `FluentIcons.*` constants (never raw codepoints), so Flutter's icon
// tree shaking keeps working. Every constant is verified against the package source (found through
// .dart_tool/package_config.json, else the newest fluentui_system_icons in ~/.pub-cache): it must exist, and its
// codepoint must equal the one in icons.fluent.json (so the app draws exactly the glyph the designer shows).
// `FluentIcons` is imported by the generated file only: the class has ~17,000 constants, keep it out of everything else.
import 'dart:convert';
import 'dart:io';

/// Source file of the package's `FluentIcons` class.
String? _packageSource(String root) {
  final cfg = File('$root/.dart_tool/package_config.json');
  if (cfg.existsSync()) {
    final json = jsonDecode(cfg.readAsStringSync()) as Map<String, dynamic>;
    for (final p in (json['packages'] as List).cast<Map<String, dynamic>>()) {
      if (p['name'] != 'fluentui_system_icons') continue;
      final uri = cfg.parent.uri.resolve(p['rootUri'] as String);
      final f = File.fromUri(uri.resolve('${p['packageUri'] ?? 'lib/'}src/fluent_icons.dart'));
      if (f.existsSync()) return f.path;
    }
  }
  final home = Platform.environment['HOME'];
  if (home == null) return null;
  final hosted = Directory('$home/.pub-cache/hosted/pub.dev');
  if (!hosted.existsSync()) return null;
  final dirs = hosted.listSync().whereType<Directory>().where((d) => RegExp(r'fluentui_system_icons-\d').hasMatch(d.path)).toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  return dirs.isEmpty ? null : '${dirs.last.path}/lib/src/fluent_icons.dart';
}

void main(List<String> args) {
  final root = File.fromUri(Platform.script).parent.parent.path;
  final mapArg = args.indexOf('--map');
  final mapPath = mapArg >= 0 && mapArg + 1 < args.length ? args[mapArg + 1] : '$root/../schema/icon-map.json';

  final src = _packageSource(root);
  if (src == null) {
    stderr.writeln('fluentui_system_icons is not available: run `flutter pub get` in app/ first.');
    exit(1);
  }
  // identifier -> (codepoint, font family)
  final known = <String, (int, String)>{};
  final re = RegExp(r"static const IconData (\w+) = IconData\((\d+), fontFamily: '(FluentSystemIcons-\w+)'");
  for (final m in re.allMatches(File(src).readAsStringSync())) {
    known[m.group(1)!] = (int.parse(m.group(2)!), m.group(3)!);
  }

  final json = jsonDecode(File('$root/../schema/icons.fluent.json').readAsStringSync()) as Map<String, dynamic>;
  final entries = <String, String>{}; // 'fluent_x' -> 'FluentIcons.x_24_regular'
  final problems = <String>[];
  void add(String key, String name, Object? size, Object? hex, String style, String family) {
    if (hex == null || size == null) return; // this icon has no such style
    final ident = '${name}_${size}_$style';
    final c = known[ident];
    if (c == null) {
      problems.add('$key: FluentIcons.$ident does not exist in the package');
    } else if (c.$2 != family) {
      problems.add('$key: FluentIcons.$ident is in ${c.$2}, expected $family');
    } else if (c.$1 != int.parse(hex as String, radix: 16)) {
      problems.add('$key: FluentIcons.$ident has codepoint ${c.$1.toRadixString(16)}, icons.fluent.json says $hex');
    } else {
      entries[key] = 'FluentIcons.$ident';
    }
  }

  var icons = 0;
  for (final c in (json['categories'] as List).cast<Map<String, dynamic>>()) {
    for (final i in (c['icons'] as List).cast<Map<String, dynamic>>()) {
      icons++;
      final name = i['name'] as String;
      add('fluent_$name', name, i['rs'], i['regular'], 'regular', 'FluentSystemIcons-Regular');
      add('fluent_${name}_filled', name, i['fs'], i['filled'], 'filled', 'FluentSystemIcons-Filled');
    }
  }

  // Material -> Fluent (icon-map.json: flat {"<material name>": "<fluent name>"}; a wrapping {"map": {...}} is accepted too)
  final toFluent = <String, String>{};
  final dropped = <String>[];
  final mapFile = File(mapPath);
  if (mapFile.existsSync()) {
    var m = jsonDecode(mapFile.readAsStringSync());
    if (m is Map && m['map'] is Map) m = m['map'];
    if (m is Map) {
      for (final e in m.entries) {
        final k = e.key as String;
        if (k.startsWith('_') || k.startsWith(r'$')) continue;
        final v = e.value;
        if (v is String && entries.containsKey(v)) {
          toFluent[k] = v;
        } else {
          dropped.add('$k -> $v');
        }
      }
    }
  }

  final keys = entries.keys.toList()..sort();
  final mapKeys = toFluent.keys.toList()..sort();
  final b = StringBuffer()
    ..writeln('// GENERATED by tool/build_fluent_icons.dart from schema/icons.fluent.json and schema/icon-map.json — do not edit by hand.')
    ..writeln('// ${entries.length} Fluent glyphs (from $icons icons), ${toFluent.length} Material->Fluent mappings.')
    ..writeln("// ignore_for_file: constant_identifier_names")
    ..writeln("import 'package:fluentui_system_icons/fluentui_system_icons.dart';")
    ..writeln("import 'package:flutter/widgets.dart';")
    ..writeln()
    ..writeln("/// Fluent icon name (`fluent_<name>` = regular, `fluent_<name>_filled` = filled) → glyph of the `fluentui_system_icons` package.")
    ..writeln('const Map<String, IconData> kFluentIconMap = {');
  for (final k in keys) {
    b.writeln("  '$k': ${entries[k]},");
  }
  b
    ..writeln('};')
    ..writeln()
    ..writeln('/// Material curated name → Fluent icon name (a key of [kFluentIconMap]), from schema/icon-map.json.')
    ..writeln('const Map<String, String> kMaterialToFluent = {');
  for (final k in mapKeys) {
    b.writeln("  '$k': '${toFluent[k]}',");
  }
  b.writeln('};');
  File('$root/lib/engine/icons.fluent.g.dart').writeAsStringSync(b.toString());

  stdout.writeln('fluent icons: ${entries.length} glyphs from $icons icons (package: $src)');
  stdout.writeln(mapFile.existsSync() ? 'icon-map: ${toFluent.length} mappings from $mapPath' : 'icon-map: $mapPath not found -> kMaterialToFluent is empty');
  if (dropped.isNotEmpty) stdout.writeln('icon-map: ${dropped.length} entries dropped (target is not a Fluent icon): ${dropped.join(', ')}');
  if (problems.isNotEmpty) {
    stdout.writeln('${problems.length} glyphs skipped:');
    problems.forEach(stdout.writeln);
    exitCode = 2;
  }
}
