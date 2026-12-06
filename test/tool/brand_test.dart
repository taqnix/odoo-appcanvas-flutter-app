// Tests of tool/brand.dart: argument parsing, validation, PNG checks, comment-preserving rewrites, build commands, path safety and
// the whole run on a temporary project (with a fake generator runner: no real generator is started here).
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/brand.dart';

// ---------------------------------------------------------------------------------------------- PNG fixtures

Uint8List _chunk(String type, List<int> data) {
  final body = BytesBuilder()
    ..add(ascii.encode(type))
    ..add(data);
  final bytes = body.toBytes();
  final out = ByteData(12 + data.length);
  out.setUint32(0, data.length);
  final all = out.buffer.asUint8List();
  all.setRange(4, 4 + bytes.length, bytes);
  out.setUint32(8 + data.length, crc32(bytes));
  return all;
}

/// A real, valid PNG (zeros as pixels). colorType 6 = RGBA, 2 = RGB, 3 = palette (+ optional tRNS).
Uint8List makePng(int width, int height, {int colorType = 6, bool trns = false}) {
  final channels = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}[colorType]!;
  final header = ByteData(13)
    ..setUint32(0, width)
    ..setUint32(4, height)
    ..setUint8(8, 8)
    ..setUint8(9, colorType);
  final raw = Uint8List(height * (1 + width * channels));
  final b = BytesBuilder()
    ..add([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
    ..add(_chunk('IHDR', header.buffer.asUint8List()));
  if (colorType == 3) b.add(_chunk('PLTE', [0, 0, 0, 255, 255, 255]));
  if (trns) b.add(_chunk('tRNS', [0, 255]));
  b
    ..add(_chunk('IDAT', zlib.encode(raw)))
    ..add(_chunk('IEND', const []));
  return b.toBytes();
}

/// A PNG header (valid) followed by a tiny IDAT: enough for the checks that fail before the image data is read.
Uint8List makeHeaderOnlyPng(int width, int height) {
  final header = ByteData(13)
    ..setUint32(0, width)
    ..setUint32(4, height)
    ..setUint8(8, 8)
    ..setUint8(9, 6);
  return (BytesBuilder()
        ..add([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        ..add(_chunk('IHDR', header.buffer.asUint8List()))
        ..add(_chunk('IDAT', zlib.encode([0])))
        ..add(_chunk('IEND', const [])))
      .toBytes();
}

// ---------------------------------------------------------------------------------------------- temporary project

late Directory sandbox;
late Directory proj;
late Directory outside;

String _real(String rel) => File('${Directory.current.path}/$rel').readAsStringSync();

void _put(String rel, String text) {
  final f = File('${proj.path}/$rel')..parent.createSync(recursive: true);
  f.writeAsStringSync(text);
}

String _read(String rel) => File('${proj.path}/$rel').readAsStringSync();

File _png(String name, Uint8List bytes) => File('${sandbox.path}/$name')..writeAsBytesSync(bytes);

/// Copies the real configuration files into a fresh temporary project.
void _makeProject() {
  _put('pubspec.yaml', 'name: appcanvas_app\n');
  _put(kIconsYaml, _real(kIconsYaml));
  _put(kSplashYaml, _real(kSplashYaml));
  _put(kBrandXcconfig, _real(kBrandXcconfig));
  _put(kSchemeXcconfig, _real(kSchemeXcconfig));
  _put(kPbxproj, _real(kPbxproj));
  for (final f in [kIconFile, kForegroundFile, kSplashFile, kSplashDarkFile]) {
    final dest = File('${proj.path}/$f')..parent.createSync(recursive: true);
    dest.writeAsBytesSync(File('${Directory.current.path}/$f').readAsBytesSync());
  }
}

class Run {
  Run(this.code, this.out, this.err, this.calls);
  final int code;
  final String out;
  final String err;
  final List<List<String>> calls;
}

/// Runs the tool on the temporary project with a fake runner. [onCall] may change files like a generator would.
Future<Run> run(List<String> args, {int exit = 0, void Function(List<String> argv)? onCall}) async {
  final out = StringBuffer();
  final err = StringBuffer();
  final calls = <List<String>>[];
  final code = await runBrand(
    args,
    root: proj,
    out: out,
    err: err,
    dartExecutable: 'dart',
    runner: (exe, argv, cwd) async {
      calls.add(argv);
      expect(cwd, proj.path);
      onCall?.call(argv);
      return exit;
    },
  );
  return Run(code, out.toString(), err.toString(), calls);
}

void main() {
  setUp(() {
    sandbox = Directory.systemTemp.createTempSync('brand_test_');
    proj = Directory('${sandbox.path}/app')..createSync();
    outside = Directory('${sandbox.path}/outside')..createSync();
    _makeProject();
  });
  tearDown(() {
    if (sandbox.existsSync()) sandbox.deleteSync(recursive: true);
  });

  // -------------------------------------------------------------------------------------------- parseArgs
  group('parseArgs', () {
    test('reads --key value, --key=value and the flags', () {
      final o = parseArgs(['--name', 'My Shop', '--id=com.my.shop', '--site-url', 'https://shop.example.com', '--icon=a.png', '--color=#1e88e5', '--dry-run', '--skip-generate']);
      expect(o.name, 'My Shop');
      expect(o.id, 'com.my.shop');
      expect(o.siteUrl, 'https://shop.example.com');
      expect(o.icon, 'a.png');
      expect(o.color, '#1e88e5');
      expect(o.dryRun, isTrue);
      expect(o.skipGenerate, isTrue);
      expect(o.help, isFalse);
    });

    test('knows every documented option', () {
      final o = parseArgs([
        '--name', 'n', '--id', 'a.b', '--ios-id', 'a.b', '--scheme', 's', '--site-url', 'https://x.io', '--icon', 'i', '--icon-foreground', 'f',
        '--splash', 'sp', '--splash-dark', 'sd', '--color', '#fff', '--color-dark', '#000', '--project', '/p',
      ]);
      expect([o.iosId, o.scheme, o.iconForeground, o.splash, o.splashDark, o.colorDark, o.project], ['a.b', 's', 'f', 'sp', 'sd', '#000', '/p']);
    });

    test('-h and --help ask for help', () {
      expect(parseArgs(['-h']).help, isTrue);
      expect(parseArgs(['--help']).help, isTrue);
    });

    test('no arguments is valid (only the generators run)', () {
      final o = parseArgs([]);
      expect([o.name, o.id, o.icon, o.color], [null, null, null, null]);
    });

    test('rejects unknown options, repeated options and stray words', () {
      expect(() => parseArgs(['--nope', 'x']), throwsA(isA<BrandException>().having((e) => e.message, 'message', contains('Unknown option --nope'))));
      expect(() => parseArgs(['--name', 'a', '--name', 'b']), throwsA(isA<BrandException>().having((e) => e.message, 'message', contains('twice'))));
      expect(() => parseArgs(['hello']), throwsA(isA<BrandException>().having((e) => e.message, 'message', contains('Unexpected argument'))));
      expect(() => parseArgs(['--']), throwsA(isA<BrandException>()));
    });

    test('rejects a missing value, with a hint for colours', () {
      expect(() => parseArgs(['--name']), throwsA(isA<BrandException>().having((e) => e.message, 'message', contains('--name needs a value'))));
      expect(() => parseArgs(['--name', '--id', 'a.b']), throwsA(isA<BrandException>().having((e) => e.message, 'message', contains('--name needs a value'))));
      expect(() => parseArgs(['--color']), throwsA(isA<BrandException>().having((e) => e.message, 'message', contains('Quote colours'))));
    });

    test('a flag does not take a value', () {
      expect(() => parseArgs(['--dry-run=yes']), throwsA(isA<BrandException>()));
    });

    test('long garbage is clipped in the error message', () {
      final long = 'x' * 200;
      expect(() => parseArgs([long]), throwsA(isA<BrandException>().having((e) => e.message.length, 'length', lessThan(200))));
    });
  });

  // -------------------------------------------------------------------------------------------- validation
  group('app name', () {
    test('accepts normal names, Arabic and a typographic apostrophe', () {
      for (final n in ['Test Shop', 'متجر الورد', 'Ali\u2019s Store', 'A', 'Shop-24.7 (beta)', 'x' * 30]) {
        expect(nameError(n), isNull, reason: n);
      }
    });
    test('rejects empty, too long, XML-breaking and control characters', () {
      expect(nameError(''), contains('empty'));
      expect(nameError('   '), contains('empty'));
      expect(nameError('x' * 31), contains('at most 30'));
      for (final n in ['a<b', 'a>b', 'a"b', "a'b", 'a&b', 'a`b', r'a$b', r'a\b', 'a\nb', 'a\tb', 'a\u0000b', 'a\u200Bb', 'a\u202Eb', 'a//b', '@x', '?x']) {
        expect(nameError(n), isNotNull, reason: n.runes.toList().toString());
      }
    });
    test('counts characters, not bytes: 30 Arabic letters pass, 31 do not', () {
      expect(nameError('م' * 30), isNull);
      expect(nameError('م' * 31), isNotNull);
    });
    test('is trimmed', () => expect(normalizeName('  My Shop \n'), 'My Shop'));
  });

  group('package id', () {
    test('accepts valid ids', () {
      for (final id in ['com.mystore.app', 'com.taqnix.appcanvas_app', 'io.a1.b_2', 'a.b']) {
        expect(packageIdError(id), isNull, reason: id);
      }
    });
    test('rejects bad ids', () {
      for (final id in ['', 'app', 'Com.Shop.App', 'com.shop-app.x', 'com.1shop.app', 'com..app', 'com.app.', '.com.app', 'com.my shop.app', 'com.shop.app!', '_a.b']) {
        expect(packageIdError(id), isNotNull, reason: id);
      }
    });
    test('rejects Java reserved words and very long ids', () {
      expect(packageIdError('com.shop.new'), contains('reserved'));
      expect(packageIdError('com.class.app'), contains('reserved'));
      expect(packageIdError('com.${'a' * 150}.app'), contains('150'));
    });
    test('the regex is the one the Gradle script uses', () {
      final gradle = _real('android/app/build.gradle.kts');
      expect(gradle, contains(r'^[a-z][a-z0-9_]*(\\.[a-z][a-z0-9_]*)+$'));
    });
    test('iOS bundle id: underscores become hyphens, Apple rules apply', () {
      expect(deriveIosBundleId('com.my_shop.app'), 'com.my-shop.app');
      expect(iosBundleIdError('com.my-shop.App1'), isNull);
      expect(iosBundleIdError('com.my_shop.app'), isNotNull);
      expect(iosBundleIdError('app'), isNotNull);
      expect(iosBundleIdError(''), isNotNull);
    });
  });

  group('scheme and colour', () {
    test('scheme', () {
      expect(schemeError('myshop'), isNull);
      expect(schemeError('my-shop+2.x'), isNull);
      expect(schemeError('MyShop'), isNotNull);
      expect(schemeError('1shop'), isNotNull);
      expect(schemeError(''), isNotNull);
      expect(schemeError('a b'), isNotNull);
    });
    test('normalizeColor accepts #rrggbb, #rgb and the forms without #, in any case', () {
      expect(normalizeColor('#1E88E5'), '#1e88e5');
      expect(normalizeColor('1e88e5'), '#1e88e5');
      expect(normalizeColor('#FA0'), '#ffaa00');
      expect(normalizeColor('  #ffffff '), '#ffffff');
    });
    test('normalizeColor rejects everything else', () {
      for (final c in ['', '#', '#12345', '#1234567', '#12345678', 'blue', '#gggggg', 'rgb(1,2,3)', '#12 456']) {
        expect(normalizeColor(c), isNull, reason: c);
      }
    });
  });

  group('site url', () {
    test('https is normalised: lower-case host, no trailing slash, path and port kept', () {
      final s = normalizeSiteUrl('https://Shop.Example.com/');
      expect(s.url, 'https://shop.example.com');
      expect(s.warnings, isEmpty);
      expect(normalizeSiteUrl('https://shop.example.com/store///').url, 'https://shop.example.com/store');
      expect(normalizeSiteUrl('https://shop.example.com:8443').url, 'https://shop.example.com:8443');
    });
    test('http works but warns', () {
      final s = normalizeSiteUrl('http://shop.example.com');
      expect(s.url, 'http://shop.example.com');
      expect(s.warnings.single, contains('http'));
    });
    test('a local address warns', () {
      expect(normalizeSiteUrl('https://localhost:8071').warnings.any((w) => w.contains('only reachable')), isTrue);
      expect(normalizeSiteUrl('http://10.0.2.2:8071').warnings.length, 2);
    });
    test('rejects other schemes, no host, spaces and shell characters', () {
      for (final u in ['', 'ftp://x.com', 'shop.example.com', 'https://', 'https://a b.com', 'https://x.com/a"b', "https://x.com/a'b", r'https://x.com/a\b', 'https://x.com/<a>']) {
        expect(() => normalizeSiteUrl(u), throwsA(isA<BrandException>()), reason: u);
      }
    });
    test('rejects a user name / password, a query or a fragment WITHOUT echoing them', () {
      for (final u in ['https://admin:hunter2@shop.example.com', 'https://shop.example.com/?token=SECRETVALUE', 'https://shop.example.com/#SECRETVALUE']) {
        try {
          normalizeSiteUrl(u);
          fail('should have thrown: $u');
        } on BrandException catch (e) {
          expect(e.message, isNot(contains('hunter2')));
          expect(e.message, isNot(contains('SECRETVALUE')));
        }
      }
    });
  });

  // -------------------------------------------------------------------------------------------- PNG
  group('PNG checks', () {
    test('reads size and alpha of valid PNGs', () {
      final rgba = parsePng(makePng(64, 32));
      expect([rgba.width, rgba.height, rgba.hasAlpha, rgba.isSquare], [64, 32, true, false]);
      final rgb = parsePng(makePng(40, 40, colorType: 2));
      expect([rgb.width, rgb.hasAlpha, rgb.isSquare], [40, false, true]);
      expect(parsePng(makePng(16, 16, colorType: 3)).hasAlpha, isFalse);
      expect(parsePng(makePng(16, 16, colorType: 3, trns: true)).hasAlpha, isTrue);
    });
    test('reads the real placeholder pictures', () {
      Uint8List load(String f) => File('${Directory.current.path}/$f').readAsBytesSync();
      final icon = parsePng(load(kIconFile));
      expect([icon.width, icon.height, icon.hasAlpha], [1024, 1024, false]);
      final fg = parsePng(load(kForegroundFile));
      expect([fg.width, fg.height, fg.hasAlpha], [1024, 1024, true]);
      expect(parsePng(load(kSplashFile)).width, 1152);
      expect(parsePng(load(kSplashDarkFile)).hasAlpha, isTrue);
    });
    test('refuses things that are not PNGs', () {
      expect(() => parsePng(Uint8List.fromList(List.filled(200, 0))), throwsA(isA<BrandException>().having((e) => e.message, 'm', contains('signature'))));
      expect(() => parsePng(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, ...List.filled(200, 1)])), throwsA(isA<BrandException>()));
      expect(() => parsePng(Uint8List(3)), throwsA(isA<BrandException>()));
    });
    test('refuses truncated and damaged files', () {
      final good = makePng(32, 32);
      expect(() => parsePng(Uint8List.sublistView(good, 0, good.length - 20)), throwsA(isA<BrandException>()));
      final badCrc = Uint8List.fromList(good)..[29] ^= 0xFF;
      expect(() => parsePng(badCrc), throwsA(isA<BrandException>().having((e) => e.message, 'm', contains('checksum'))));
      // IDAT of a 32x32 image that inflates to the wrong length.
      final wrong = (BytesBuilder()
            ..add(Uint8List.sublistView(good, 0, 33))
            ..add(_chunk('IDAT', zlib.encode(Uint8List(100))))
            ..add(_chunk('IEND', const [])))
          .toBytes();
      expect(() => parsePng(wrong), throwsA(isA<BrandException>().having((e) => e.message, 'm', contains('wrong length'))));
      // IDAT that is not zlib data at all.
      final junk = (BytesBuilder()
            ..add(Uint8List.sublistView(good, 0, 33))
            ..add(_chunk('IDAT', List.filled(50, 7)))
            ..add(_chunk('IEND', const [])))
          .toBytes();
      expect(() => parsePng(junk), throwsA(isA<BrandException>()));
    });
    test('refuses absurd sizes before reading the pixels', () {
      expect(() => parsePng(makeHeaderOnlyPng(9000, 9000)), throwsA(isA<BrandException>().having((e) => e.message, 'm', contains('too large'))));
      expect(() => parsePng(makeHeaderOnlyPng(0, 10)), throwsA(isA<BrandException>()));
    });

    BrandImage image(String option, int w, int h, {int colorType = 6}) {
      final bytes = makePng(w, h, colorType: colorType);
      return BrandImage(option: option, source: '/x/$option.png', bytes: bytes, info: parsePng(bytes));
    }

    test('icon: square, at least 512, 1024 recommended, alpha warns', () {
      var f = Findings();
      checkImage(image('icon', 400, 400, colorType: 2), f);
      expect(f.errors.single, contains('too small'));
      f = Findings();
      checkImage(image('icon', 600, 512, colorType: 2), f);
      expect(f.errors.single, contains('square'));
      f = Findings();
      checkImage(image('icon', 512, 512, colorType: 2), f);
      expect(f.errors, isEmpty);
      expect(f.warnings.single, contains('1024'));
      f = Findings();
      checkImage(image('icon', 1024, 1024), f);
      expect(f.errors, isEmpty);
      expect(f.warnings.single, contains('alpha channel'));
      f = Findings();
      checkImage(image('icon', 1024, 1024, colorType: 2), f);
      expect(f.errors, isEmpty);
      expect(f.warnings, isEmpty);
    });
    test('foreground: square, at least 432, transparency expected', () {
      var f = Findings();
      checkImage(image('icon-foreground', 300, 300), f);
      expect(f.errors.single, contains('too small'));
      f = Findings();
      checkImage(image('icon-foreground', 432, 432, colorType: 2), f);
      expect(f.errors, isEmpty);
      expect(f.warnings.single, contains('no transparency'));
    });
    test('splash: not square and opaque pictures warn, tiny ones fail', () {
      var f = Findings();
      checkImage(image('splash', 800, 400), f);
      expect(f.errors, isEmpty);
      expect(f.warnings.single, contains('circle'));
      f = Findings();
      checkImage(image('splash-dark', 500, 500, colorType: 2), f);
      expect(f.warnings.single, contains('no transparency'));
      f = Findings();
      checkImage(image('splash', 50, 50), f);
      expect(f.errors.single, contains('too small'));
    });

    test('readBrandImage: missing file, directory, NUL, oversized, not a PNG', () {
      var f = Findings();
      expect(readBrandImage('icon', '${sandbox.path}/nope.png', f), isNull);
      expect(f.errors.single, contains('does not exist'));
      f = Findings();
      expect(readBrandImage('icon', sandbox.path, f), isNull);
      expect(f.errors.single, contains('not a regular file'));
      f = Findings();
      expect(readBrandImage('icon', 'a\u0000b', f), isNull);
      expect(f.errors.single, contains('NUL'));
      final jpg = File('${sandbox.path}/logo.png')..writeAsBytesSync([0xFF, 0xD8, 0xFF, ...List.filled(100, 3)]);
      f = Findings();
      expect(readBrandImage('icon', jpg.path, f), isNull);
      expect(f.errors.single, contains('logo.png'));
      expect(f.errors.single, contains('signature'));
      final ok = _png('ok.png', makePng(64, 64));
      f = Findings();
      expect(readBrandImage('icon', ok.path, f), isNotNull);
      expect(f.errors, isEmpty);
    });
  });

  // -------------------------------------------------------------------------------------------- text rewriting
  group('YAML colour rewrite', () {
    const sample = '''
# header comment: color: "#111111" stays
flutter_native_splash:
  # light colour, always quoted
  color: "#2b6cb0"   # trailing comment stays
  image: assets/branding/splash.png
  color_dark: '#0f2744'
  # color: "#999999"  (commented out: never touched)
  android_12:
    color: "#2b6cb0"
    color_dark: "#0f2744"
    background_color_ios: "#abcdef"
''';

    test('rewrites only the requested colour lines, in every section, keeping quotes, indentation and comments', () {
      final r = rewriteYamlColors(sample, {'color': '#112233', 'color_dark': '#445566'});
      expect(r.keys, {'color', 'color_dark'});
      expect(r.text, contains('  color: "#112233"   # trailing comment stays'));
      expect(r.text, contains("  color_dark: '#445566'"));
      expect(r.text, contains('    color: "#112233"'));
      expect(r.text, contains('    color_dark: "#445566"'));
      // untouched: comments (also the commented-out colour), other keys, a different key that merely ends in "color"
      expect(r.text, contains('# header comment: color: "#111111" stays'));
      expect(r.text, contains('# color: "#999999"  (commented out: never touched)'));
      expect(r.text, contains('    background_color_ios: "#abcdef"'));
      expect(r.text, contains('  image: assets/branding/splash.png'));
      expect(r.text.split('\n').length, sample.split('\n').length);
    });

    test('rewriting with a key map that matches nothing changes nothing and reports no key', () {
      final r = rewriteYamlColors(sample, {'adaptive_icon_background': '#000000'});
      expect(r.text, sample);
      expect(r.keys, isEmpty);
    });

    test('is idempotent', () {
      final once = rewriteYamlColors(sample, {'color': '#112233'}).text;
      expect(rewriteYamlColors(once, {'color': '#112233'}).text, once);
    });

    test('the shipped files: same colour = identical file; new colour changes only colour lines', () {
      for (final entry in {
        kIconsYaml: {'adaptive_icon_background': '#2b6cb0', 'background_color_ios': '#2b6cb0'},
        kSplashYaml: {'color': '#2b6cb0', 'color_dark': '#0f2744'},
      }.entries) {
        final original = _real(entry.key);
        expect(rewriteYamlColors(original, entry.value).text, original, reason: '${entry.key} must already hold the placeholder colours');
        final changed = rewriteYamlColors(original, {for (final k in entry.value.keys) k: '#ff0000'});
        expect(changed.keys, entry.value.keys.toSet());
        final a = original.split('\n');
        final b = changed.text.split('\n');
        expect(b.length, a.length);
        for (var i = 0; i < a.length; i++) {
          if (a[i] != b[i]) expect(b[i], contains('"#ff0000"'));
        }
        // every comment survives
        expect(b.where((l) => l.trimLeft().startsWith('#')).toList(), a.where((l) => l.trimLeft().startsWith('#')).toList());
      }
    });

    test('rewriteYamlScalar sets a number and keeps comment and indentation', () {
      const y = '  adaptive_icon_foreground_inset: 0 # keep\n  other: 1\n';
      final r = rewriteYamlScalar(y, 'adaptive_icon_foreground_inset', '16');
      expect(r.text, '  adaptive_icon_foreground_inset: 16 # keep\n  other: 1\n');
      expect(r.keys, {'adaptive_icon_foreground_inset'});
      expect(rewriteYamlScalar(y, 'missing', '1').keys, isEmpty);
    });
  });

  group('xcconfig rewrite', () {
    test('sets existing values in place and keeps the comments of the file', () {
      final original = _real(kBrandXcconfig);
      final updated = setXcconfigValue(setXcconfigValue(original, 'APP_DISPLAY_NAME', 'Test Shop'), 'APP_BUNDLE_ID', 'com.example.testshop');
      expect(readXcconfigValue(updated, 'APP_DISPLAY_NAME'), 'Test Shop');
      expect(readXcconfigValue(updated, 'APP_BUNDLE_ID'), 'com.example.testshop');
      final a = original.split('\n');
      final b = updated.split('\n');
      expect(b.length, a.length);
      expect(b.where((l) => l.startsWith('//')).toList(), a.where((l) => l.startsWith('//')).toList());
    });
    test('appends a missing key and creates a file from nothing', () {
      expect(setXcconfigValue('A = 1\n', 'B', '2'), 'A = 1\nB = 2\n');
      expect(setXcconfigValue('', 'B', '2'), 'B = 2\n');
      expect(setXcconfigValue('A = 1', 'B', '2'), 'A = 1\nB = 2\n');
    });
    test('keeps a trailing // comment of the line', () {
      expect(setXcconfigValue('APP_SCHEME = appcanvas // note\n', 'APP_SCHEME', 'myshop'), 'APP_SCHEME = myshop // note\n');
      expect(readXcconfigValue('APP_SCHEME = appcanvas // note\n', 'APP_SCHEME'), 'appcanvas');
      expect(readXcconfigValue('X = 1\n', 'APP_SCHEME'), isNull);
    });
    test('shipped files hold the defaults of the project', () {
      expect(readXcconfigValue(_real(kBrandXcconfig), 'APP_DISPLAY_NAME'), 'Appcanvas App');
      expect(readXcconfigValue(_real(kBrandXcconfig), 'APP_BUNDLE_ID'), 'com.taqnix.appcanvasApp');
      expect(readXcconfigValue(_real(kSchemeXcconfig), 'APP_SCHEME'), 'appcanvas');
    });
  });

  group('project.pbxproj repair after flutter_launcher_icons', () {
    const before = '''
a = 1;
ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;
ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOL_EXTENSIONS = YES;
PRODUCT_BUNDLE_IDENTIFIER = "\$(APP_BUNDLE_ID)";
''';
    test('puts back a line the package rewrote and keeps the app icon line', () {
      final after = before.replaceAll('SYMBOL_EXTENSIONS = YES;', 'SYMBOL_EXTENSIONS = AppIcon;');
      final r = restorePbxprojLines(before, after);
      expect(r.restored, 1);
      expect(r.text, before);
    });
    test('leaves other changes (and a different line count) alone', () {
      final custom = before.replaceAll('APPICON_NAME = AppIcon;', 'APPICON_NAME = MyIcon;');
      expect(restorePbxprojLines(before, custom), (text: custom, restored: 0));
      expect(restorePbxprojLines(before, '$before\nextra;\n').restored, 0);
      expect(restorePbxprojLines(before, before).restored, 0);
    });
    test('the shipped project file contains the lines the guard protects', () {
      expect(_real(kPbxproj), contains('ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOL_EXTENSIONS = YES;'));
      expect(_real(kPbxproj), contains(r'PRODUCT_BUNDLE_IDENTIFIER = "$(APP_BUNDLE_ID)";'));
    });
  });

  // -------------------------------------------------------------------------------------------- build commands
  group('build commands', () {
    test('shellQuote quotes only when needed', () {
      expect(shellQuote('com.example.app'), 'com.example.app');
      expect(shellQuote('https://shop.example.com/a-b_c'), 'https://shop.example.com/a-b_c');
      expect(shellQuote('Test Shop'), "'Test Shop'");
      expect(shellQuote("Ali's"), "'Ali'\\''s'");
      expect(shellQuote(''), "''");
      expect(shellQuote(r'a$b'), r"'a$b'");
      expect(shellQuote('متجر'), "'متجر'");
    });

    test('prints the three release commands with every define, ready to copy', () {
      final text = formatBuildCommands(siteUrl: 'https://shop.example.com', name: 'Test Shop', id: 'com.example.testshop', scheme: 'testshop', hasKeyProperties: true);
      expect(text, contains('flutter build appbundle --release \\\n'));
      expect(text, contains('flutter build apk --release \\\n'));
      expect(text, contains('flutter build ios --release \\\n'));
      expect(RegExp('--dart-define=SITE_URL=https://shop.example.com').allMatches(text).length, 3);
      expect(RegExp("--dart-define=APP_NAME='Test Shop'").allMatches(text).length, 3);
      expect(RegExp('--dart-define=APP_ID=com.example.testshop').allMatches(text).length, 3);
      expect(RegExp('--dart-define=APP_SCHEME=testshop').allMatches(text).length, 3);
      expect(text, isNot(contains('Note:')));
      // the commands are continuation lines: every line but the last of a command ends with a backslash
      final cmdLines = text.split('\n').where((l) => l.startsWith('    --dart-define') || l.startsWith('  flutter build')).toList();
      expect(cmdLines.length, 3 * 5);
      expect(text, contains('flutter build appbundle --release \\\n    --dart-define=SITE_URL=https://shop.example.com \\\n    --dart-define=APP_NAME=\'Test Shop\' \\\n    --dart-define=APP_ID=com.example.testshop \\\n    --dart-define=APP_SCHEME=testshop\n'));
    });

    test('says what is missing: site url, name, id and the signing key', () {
      final text = formatBuildCommands(scheme: 'appcanvas', hasKeyProperties: false);
      expect(text, contains('https://YOUR-STORE.example.com'));
      expect(text, isNot(contains('--dart-define=APP_NAME')));
      expect(text, isNot(contains('--dart-define=APP_ID')));
      expect(text, contains('no --site-url'));
      expect(text, contains('no --name'));
      expect(text, contains('no --id'));
      expect(text, contains('DEBUG key'));
    });

    test('a name with an apostrophe stays one shell word', () {
      final text = formatBuildCommands(siteUrl: 'https://x.io', name: "Joe's", id: 'com.joe.shop', scheme: 'joe', hasKeyProperties: true);
      expect(text, contains("--dart-define=APP_NAME='Joe'\\''s'"));
    });
  });

  // -------------------------------------------------------------------------------------------- paths
  group('path safety', () {
    test('isInside', () {
      expect(isInside('/a/b', '/a/b'), isTrue);
      expect(isInside('/a/b', '/a/b/c'), isTrue);
      expect(isInside('/a/b', '/a/bc'), isFalse);
      expect(isInside('/a/b', '/a'), isFalse);
      expect(isInside('/a/b/', '/a/b/c'), isTrue);
    });

    test('a normal destination is accepted, even when the folder does not exist yet', () {
      Directory('${proj.path}/assets').deleteSync(recursive: true);
      expect(safeDestination(proj, kIconFile).path, endsWith('assets/branding/icon.png'));
    });

    test('a linked assets/branding folder that leaves the project is refused', () {
      Directory('${proj.path}/assets').deleteSync(recursive: true);
      Directory('${proj.path}/assets').createSync();
      Link('${proj.path}/assets/branding').createSync(outside.path);
      expect(() => safeDestination(proj, kIconFile), throwsA(isA<BrandException>().having((e) => e.message, 'm', contains('outside the project'))));
    });

    test('a destination file that is a symbolic link is refused', () {
      final target = File('${outside.path}/victim.txt')..writeAsStringSync('keep me');
      File('${proj.path}/$kIconFile').deleteSync();
      Link('${proj.path}/$kIconFile').createSync(target.path);
      expect(() => safeDestination(proj, kIconFile), throwsA(isA<BrandException>().having((e) => e.message, 'm', contains('symbolic link'))));
      expect(target.readAsStringSync(), 'keep me');
    });
  });

  // -------------------------------------------------------------------------------------------- whole run
  group('runBrand', () {
    test('--help prints the usage and exits 0', () async {
      final r = await run(['--help']);
      expect(r.code, 0);
      expect(r.out, contains('Usage: dart run tool/brand.dart'));
      expect(r.out, contains('--icon-foreground'));
      expect(r.calls, isEmpty);
    });

    test('a bad request exits 2, prints every problem and changes nothing', () async {
      final icon = _png('icon.png', makePng(300, 300, colorType: 2));
      final before = {for (final f in [kIconsYaml, kSplashYaml, kBrandXcconfig]) f: _read(f)};
      final r = await run(['--name', '<b>', '--id', 'Bad Id', '--site-url', 'https://u:p@x.com', '--color', 'nope', '--icon', icon.path]);
      expect(r.code, 2);
      for (final needle in ['--name', '--id', '--site-url', '--color', '--icon']) {
        expect(r.err, contains('Error: $needle'));
      }
      expect(r.err, contains('Nothing was changed'));
      expect(r.err, isNot(contains('u:p')));
      expect(r.calls, isEmpty);
      for (final e in before.entries) {
        expect(_read(e.key), e.value);
      }
    });

    test('unparsable arguments exit 2', () async {
      final r = await run(['--bogus']);
      expect(r.code, 2);
      expect(r.err, contains('Unknown option'));
    });

    test('a folder that is not the app is refused', () async {
      final empty = Directory('${sandbox.path}/empty')..createSync();
      final err = StringBuffer();
      final code = await runBrand([], root: empty, out: StringBuffer(), err: err);
      expect(code, 2);
      expect(err.toString(), contains('does not look like the AppCanvas app folder'));
    });

    test('--dry-run reports everything and writes and runs nothing', () async {
      final icon = _png('icon.png', makePng(1024, 1024, colorType: 2));
      final snapshot = {for (final f in [kIconsYaml, kSplashYaml, kBrandXcconfig, kSchemeXcconfig, kPbxproj]) f: _read(f)};
      final iconBefore = File('${proj.path}/$kIconFile').readAsBytesSync();
      final r = await run(['--dry-run', '--name', 'Test Shop', '--id', 'com.example.testshop', '--site-url', 'https://example.com', '--icon', icon.path, '--color', '#ff0000']);
      expect(r.code, 0);
      expect(r.out, contains('Dry run'));
      expect(r.out, contains('would be updated'));
      expect(r.out, contains('Would run: dart run flutter_launcher_icons'));
      expect(r.out, contains('Would run: dart run flutter_native_splash:create'));
      expect(r.out, contains("--dart-define=APP_NAME='Test Shop'"));
      expect(r.calls, isEmpty);
      for (final e in snapshot.entries) {
        expect(_read(e.key), e.value, reason: e.key);
      }
      expect(File('${proj.path}/$kIconFile').readAsBytesSync(), iconBefore);
      expect(File('${proj.path}/$kIconFile.brand-tmp').existsSync(), isFalse);
    });

    test('a full run: images copied, colours and xcconfig rewritten, generators run in order, commands printed', () async {
      final icon = _png('icon.png', makePng(1024, 1024, colorType: 2));
      final fg = _png('fg.png', makePng(1024, 1024));
      final splash = _png('splash.png', makePng(1152, 1152));
      final splashDark = _png('splash_dark.png', makePng(1152, 1152));
      final r = await run([
        '--name', 'Test Shop', '--id', 'com.example.test_shop', '--scheme', 'testshop', '--site-url', 'https://example.com/',
        '--icon', icon.path, '--icon-foreground', fg.path, '--splash', splash.path, '--splash-dark', splashDark.path,
        '--color', '#FF0000', '--color-dark', '#00ff00',
      ]);
      expect(r.code, 0, reason: r.err);
      expect(r.calls, [
        ['run', 'flutter_launcher_icons'],
        ['run', 'flutter_native_splash:create'],
      ]);
      expect(File('${proj.path}/$kIconFile').readAsBytesSync(), icon.readAsBytesSync());
      expect(File('${proj.path}/$kForegroundFile').readAsBytesSync(), fg.readAsBytesSync());
      expect(File('${proj.path}/$kSplashFile').readAsBytesSync(), splash.readAsBytesSync());
      expect(File('${proj.path}/$kSplashDarkFile').readAsBytesSync(), splashDark.readAsBytesSync());
      final icons = _read(kIconsYaml);
      expect(icons, contains('adaptive_icon_background: "#ff0000"'));
      expect(icons, contains('background_color_ios: "#ff0000"'));
      expect(icons, contains('adaptive_icon_foreground_inset: 0'));
      final splashYaml = _read(kSplashYaml);
      expect(splashYaml, contains('  color: "#ff0000"'));
      expect(splashYaml, contains('    color: "#ff0000"'));
      expect(splashYaml, contains('  color_dark: "#00ff00"'));
      expect(splashYaml, contains('    color_dark: "#00ff00"'));
      expect(splashYaml.split('\n').where((l) => l.trimLeft().startsWith('#')).toList(), _real(kSplashYaml).split('\n').where((l) => l.trimLeft().startsWith('#')).toList());
      expect(readXcconfigValue(_read(kBrandXcconfig), 'APP_DISPLAY_NAME'), 'Test Shop');
      expect(readXcconfigValue(_read(kBrandXcconfig), 'APP_BUNDLE_ID'), 'com.example.test-shop');
      expect(readXcconfigValue(_read(kSchemeXcconfig), 'APP_SCHEME'), 'testshop');
      expect(r.out, contains('flutter build appbundle --release'));
      expect(r.out, contains('--dart-define=SITE_URL=https://example.com '));
      expect(r.out, contains("--dart-define=APP_NAME='Test Shop'"));
      expect(r.out, contains('--dart-define=APP_ID=com.example.test_shop'));
      expect(r.out, contains('--dart-define=APP_SCHEME=testshop'));
      expect(r.out, contains('iOS bundle id: com.example.test-shop'));
      expect(r.out, contains('Warning: Google Play does not accept package ids that start with com.example'));
    });

    test('running it twice changes nothing the second time', () async {
      final icon = _png('icon.png', makePng(1024, 1024, colorType: 2));
      final args = ['--name', 'Test Shop', '--id', 'com.shop.app', '--icon', icon.path, '--color', '#123456'];
      await run(args);
      final snapshot = {for (final f in [kIconsYaml, kSplashYaml, kBrandXcconfig, kSchemeXcconfig, kIconFile, kForegroundFile]) f: File('${proj.path}/$f').readAsBytesSync()};
      final r = await run(args);
      expect(r.code, 0);
      expect(r.out, isNot(contains('updated')));
      expect(r.out, isNot(contains('created')));
      expect(r.out, contains('unchanged'));
      for (final e in snapshot.entries) {
        expect(File('${proj.path}/${e.key}').readAsBytesSync(), e.value, reason: e.key);
      }
    });

    test('--icon alone derives the Android foreground from it (inset 16) and warns', () async {
      final icon = _png('icon.png', makePng(1024, 1024, colorType: 2));
      final r = await run(['--icon', icon.path, '--skip-generate']);
      expect(r.code, 0);
      expect(File('${proj.path}/$kForegroundFile').readAsBytesSync(), icon.readAsBytesSync());
      expect(_read(kIconsYaml), contains('adaptive_icon_foreground_inset: 16'));
      expect(r.out, contains('No --icon-foreground'));
    });

    test('--splash alone is used in dark mode too; --color alone is the dark colour too', () async {
      final splash = _png('splash.png', makePng(1152, 1152));
      final r = await run(['--splash', splash.path, '--color', '#abcdef', '--skip-generate']);
      expect(r.code, 0);
      expect(File('${proj.path}/$kSplashDarkFile').readAsBytesSync(), splash.readAsBytesSync());
      expect(_read(kSplashYaml), contains('color_dark: "#abcdef"'));
      expect(r.out, contains('No --splash-dark'));
      expect(r.out, contains('No --color-dark'));
    });

    test('--color-dark alone leaves the light colour', () async {
      final r = await run(['--color-dark', '#010203', '--skip-generate']);
      expect(r.code, 0);
      expect(_read(kSplashYaml), contains('  color: "#2b6cb0"'));
      expect(_read(kSplashYaml), contains('  color_dark: "#010203"'));
    });

    test('--skip-generate starts no generator', () async {
      final r = await run(['--name', 'Shop', '--skip-generate']);
      expect(r.code, 0);
      expect(r.calls, isEmpty);
      expect(r.out, contains('Skipped the generators'));
    });

    test('a failing generator gives exit 1 and a hint, and stops the second one', () async {
      final r = await run(['--name', 'Shop'], exit: 3);
      expect(r.code, 1);
      expect(r.calls.length, 1);
      expect(r.err, contains('flutter pub get'));
    });

    test('the pbxproj repair runs after flutter_launcher_icons', () async {
      final pbx = '${proj.path}/$kPbxproj';
      final original = File(pbx).readAsStringSync();
      final r = await run([], onCall: (argv) {
        if (argv.last == 'flutter_launcher_icons') {
          File(pbx).writeAsStringSync(original.replaceAll('SYMBOL_EXTENSIONS = YES;', 'SYMBOL_EXTENSIONS = AppIcon;'));
        }
      });
      expect(r.code, 0);
      expect(File(pbx).readAsStringSync(), original);
      expect(r.out, contains('Restored 3 line(s)')); // this fake generator rewrites all three project-level lines
    });

    test('an unreadable --icon never touches the project', () async {
      final jpg = File('${sandbox.path}/icon.png')..writeAsBytesSync([0xFF, 0xD8, 0xFF, ...List.filled(100, 3)]);
      final before = File('${proj.path}/$kIconFile').readAsBytesSync();
      final r = await run(['--icon', jpg.path, '--name', 'Shop']);
      expect(r.code, 2);
      expect(File('${proj.path}/$kIconFile').readAsBytesSync(), before);
      expect(readXcconfigValue(_read(kBrandXcconfig), 'APP_DISPLAY_NAME'), 'Appcanvas App');
    });

    test('a symbolic link in assets/branding that points out of the project is refused and the target is untouched', () async {
      final victim = File('${outside.path}/victim.png')..writeAsStringSync('keep me');
      File('${proj.path}/$kSplashFile').deleteSync();
      Link('${proj.path}/$kSplashFile').createSync(victim.path);
      final splash = _png('splash.png', makePng(1152, 1152));
      final r = await run(['--splash', splash.path, '--skip-generate']);
      expect(r.code, 2);
      expect(r.err, contains('symbolic link'));
      expect(victim.readAsStringSync(), 'keep me');
    });

    test('a source that is the destination itself is accepted (nothing to copy)', () async {
      final r = await run(['--icon', '${proj.path}/$kIconFile', '--skip-generate']);
      expect(r.code, 0, reason: r.err);
      expect(r.out, contains('$kIconFile: unchanged'));
    });

    test('the output never contains the environment or a secret-looking value', () async {
      final r = await run(['--name', 'Shop', '--site-url', 'https://shop.example.com']);
      final all = '${r.out}${r.err}';
      for (final key in Platform.environment.keys.where((k) => k.contains('KEY') || k.contains('TOKEN') || k.contains('SECRET') || k.contains('PASSWORD'))) {
        final value = Platform.environment[key]!;
        if (value.length >= 8) expect(all, isNot(contains(value)), reason: key);
      }
    });
  });
}
