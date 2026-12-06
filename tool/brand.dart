// Brands the app in ONE command: name, package id, deep-link scheme, launcher icon, splash screen and colours.
//
//   dart run tool/brand.dart --name "My Shop" --id com.mystore.app --site-url https://shop.example.com \
//       --icon logo_1024.png --icon-foreground logo_foreground.png --splash logo_white.png --color '#1e88e5'
//   dart run tool/brand.dart --help
//
// What it does (nothing is touched when a check fails; --dry-run only reports):
//   1. validates every value and every image (PNG signature, structure, size, colours, package id, https site url);
//   2. copies the images into assets/branding/ (icon.png, icon_foreground.png, splash.png, splash_dark.png);
//   3. rewrites the colour lines of flutter_launcher_icons.yaml and flutter_native_splash.yaml (comments are kept);
//   4. writes ios/Flutter/AppBrand.xcconfig (and AppScheme.xcconfig with --scheme);
//   5. runs `dart run flutter_launcher_icons` and `dart run flutter_native_splash:create` (unless --skip-generate);
//   6. prints the exact release build commands for this brand.
//
// Pure Dart (dart:io only, no packages), macOS and Linux. It never reads or prints secrets (no keystore, no environment),
// writes only inside the project folder and refuses symbolic links that point out of it. Running it twice with the same
// arguments changes nothing the second time. Guide: README.md, "Branding your app: name, package id, icon and splash".
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

// ------------------------------------------------------------------------------------------------ constants

/// Files of the project this tool owns (paths relative to the project root, always with '/').
const kIconsYaml = 'flutter_launcher_icons.yaml';
const kSplashYaml = 'flutter_native_splash.yaml';
const kBrandXcconfig = 'ios/Flutter/AppBrand.xcconfig';
const kSchemeXcconfig = 'ios/Flutter/AppScheme.xcconfig';
const kPbxproj = 'ios/Runner.xcodeproj/project.pbxproj';
const kBrandingDir = 'assets/branding';
const kIconFile = '$kBrandingDir/icon.png';
const kForegroundFile = '$kBrandingDir/icon_foreground.png';
const kSplashFile = '$kBrandingDir/splash.png';
const kSplashDarkFile = '$kBrandingDir/splash_dark.png';

const int kMaxNameLength = 30;
const int kMaxIdLength = 150;
const int kMinIconSide = 512;
const int kRecommendedIconSide = 1024;
const int kMinForegroundSide = 432;
const int kMinSplashSide = 96;
const int kMaxPngSide = 8192;
const int kMaxPngBytes = 10 * 1024 * 1024;

/// Inset (percent) the adaptive icon uses when the foreground is DERIVED from --icon (a full-bleed picture shrunk into the
/// safe zone); a real --icon-foreground already respects the safe zone and uses 0.
const int kDerivedForegroundInset = 16;

/// Words Java (and so every Android package) cannot use as a package segment: the Java reserved words, as in the Android build tooling.
const Set<String> kJavaReserved = {
  'abstract', 'assert', 'boolean', 'break', 'byte', 'case', 'catch', 'char', 'class', 'const', 'continue', 'default', 'do', 'double',
  'else', 'enum', 'extends', 'final', 'finally', 'float', 'for', 'goto', 'if', 'implements', 'import', 'instanceof', 'int', 'interface',
  'long', 'native', 'new', 'package', 'private', 'protected', 'public', 'return', 'short', 'static', 'strictfp', 'super', 'switch',
  'synchronized', 'this', 'throw', 'throws', 'transient', 'try', 'void', 'volatile', 'while', 'true', 'false', 'null',
};

// ------------------------------------------------------------------------------------------------ errors and findings

/// A problem the user can fix (bad value, bad file, unsafe path). The message is shown as it is.
class BrandException implements Exception {
  BrandException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Everything validation found: errors stop the run before anything is written, warnings are printed.
class Findings {
  final List<String> errors = [];
  final List<String> warnings = [];
  bool get ok => errors.isEmpty;
}

// ------------------------------------------------------------------------------------------------ arguments

/// The arguments as typed (nothing validated yet).
class BrandOptions {
  String? name;
  String? id;
  String? iosId;
  String? scheme;
  String? siteUrl;
  String? icon;
  String? iconForeground;
  String? splash;
  String? splashDark;
  String? color;
  String? colorDark;
  String? project;
  bool dryRun = false;
  bool skipGenerate = false;
  bool help = false;
}

const Set<String> _flagNames = {'dry-run', 'skip-generate', 'help'};
const Set<String> _valueNames = {
  'name', 'id', 'ios-id', 'scheme', 'site-url', 'icon', 'icon-foreground', 'splash', 'splash-dark', 'color', 'color-dark', 'project',
};

/// Parses `--key value`, `--key=value` and the flags; unknown options, repeated options, missing values and stray words are errors.
BrandOptions parseArgs(List<String> args) {
  final o = BrandOptions();
  final seen = <String>{};
  for (var i = 0; i < args.length; i++) {
    var arg = args[i];
    if (arg == '-h') arg = '--help';
    if (!arg.startsWith('--') || arg.length < 3) {
      final shown = arg.length > 40 ? '${arg.substring(0, 40)}...' : arg;
      throw BrandException('Unexpected argument "$shown". Options start with -- (see --help); put values with spaces in quotes.');
    }
    var key = arg.substring(2);
    String? value;
    final eq = key.indexOf('=');
    if (eq >= 0) {
      value = key.substring(eq + 1);
      key = key.substring(0, eq);
    }
    if (!_flagNames.contains(key) && !_valueNames.contains(key)) {
      throw BrandException('Unknown option --$key (see --help).');
    }
    if (!seen.add(key)) throw BrandException('--$key was given twice.');
    if (_flagNames.contains(key)) {
      if (value != null) throw BrandException('--$key does not take a value.');
      switch (key) {
        case 'dry-run':
          o.dryRun = true;
        case 'skip-generate':
          o.skipGenerate = true;
        case 'help':
          o.help = true;
      }
      continue;
    }
    if (value == null) {
      if (i + 1 >= args.length || args[i + 1].startsWith('--')) {
        final hint = key.startsWith('color') ? ' Quote colours: --$key \'#1e88e5\' or --$key=#1e88e5 (an unquoted # starts a shell comment).' : '';
        throw BrandException('--$key needs a value.$hint');
      }
      value = args[++i];
    }
    switch (key) {
      case 'name':
        o.name = value;
      case 'id':
        o.id = value;
      case 'ios-id':
        o.iosId = value;
      case 'scheme':
        o.scheme = value;
      case 'site-url':
        o.siteUrl = value;
      case 'icon':
        o.icon = value;
      case 'icon-foreground':
        o.iconForeground = value;
      case 'splash':
        o.splash = value;
      case 'splash-dark':
        o.splashDark = value;
      case 'color':
        o.color = value;
      case 'color-dark':
        o.colorDark = value;
      case 'project':
        o.project = value;
    }
  }
  return o;
}

const String kUsage = '''
Brand the app in one command (name, package id, icon, splash, colours) and print the release build commands.

Usage: dart run tool/brand.dart [options]

Names and ids
  --name <text>            App name under the icon (1-30 characters; no < > " ' & ` \$ \\ // or control characters).
  --id <package id>        Android applicationId, like com.mystore.app (lower-case letters, digits, underscores; at least two
                           parts; every part starts with a letter). Also the iOS bundle id (underscores become hyphens).
  --ios-id <bundle id>     iOS bundle id when it must differ from --id (letters, digits, hyphens, dots).
  --scheme <scheme>        Deep-link scheme (default appcanvas): lower-case letters, digits, + . - ; must match the app scheme set in AppCanvas > Settings in Odoo.
  --site-url <https url>   Your store address (printed in the build commands). http is accepted with a warning.

Images (PNG only; convert JPG / WebP first)
  --icon <png>             App icon: square, at least 512 px, 1024 px recommended, no transparency for the App Store.
  --icon-foreground <png>  Android adaptive icon foreground: square, at least 432 px, transparent background, artwork inside
                           the centre circle of about 61 %. Without it the foreground is derived from --icon (a warning explains the result).
  --splash <png>           Logo of the native splash: transparent PNG, square (1152 px recommended), artwork in the centre.
  --splash-dark <png>      Logo for dark mode. Without it --splash is used in dark mode too.

Colours (#rrggbb, quote them)
  --color <#rrggbb>        Splash background and Android adaptive icon background (and the iOS icon flatten colour).
  --color-dark <#rrggbb>   Splash background in dark mode. Without it --color is used in dark mode too.

Other
  --dry-run                Validate and show what would change; write nothing, run nothing.
  --skip-generate          Do not run flutter_launcher_icons / flutter_native_splash.
  --project <folder>       (advanced) the app folder; default: the app this script belongs to.
  -h, --help               This text.

Every option is optional: only what you pass is changed. Without options the generators run on the current files.
''';

// ------------------------------------------------------------------------------------------------ value validation

final RegExp _badNameChars = RegExp(r'[\p{Cc}\p{Cf}\p{Zl}\p{Zp}<>"' "'" r'&`$\\]', unicode: true);

/// The launcher label: same rule as android/app/build.gradle.kts (APP_NAME) and ios/Flutter/AppBrand.xcconfig.
String? nameError(String raw) {
  final v = raw.trim();
  if (v.isEmpty) return 'The app name is empty.';
  final length = v.runes.length;
  if (length > kMaxNameLength) return 'The app name has $length characters; at most $kMaxNameLength are allowed.';
  if (_badNameChars.hasMatch(v)) {
    return 'The app name contains a character that is not allowed: control or invisible characters, < > " \' & ` \$ and \\ '
        '(use a typographic apostrophe, as in Ali\u2019s, instead of \').';
  }
  if (v.contains('//')) return 'The app name must not contain "//" (it would start a comment in the iOS xcconfig file).';
  if (v.startsWith('@') || v.startsWith('?')) return 'The app name must not start with @ or ? (Android reads them as resource references).';
  return null;
}

String normalizeName(String raw) => raw.trim();

final RegExp _androidId = RegExp(r'^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+$');

/// The Android applicationId: the same regex as android/app/build.gradle.kts, plus extra rules (length, Java reserved words).
String? packageIdError(String id) {
  if (id.isEmpty) return 'The package id is empty.';
  if (id.length > kMaxIdLength) return 'The package id is longer than $kMaxIdLength characters.';
  if (!_androidId.hasMatch(id)) {
    return 'The package id must look like com.mystore.app: lower-case letters, digits and underscores, at least two parts '
        'separated by dots, every part starting with a letter.';
  }
  for (final part in id.split('.')) {
    if (kJavaReserved.contains(part)) return 'The part "$part" of the package id is a reserved programming word (such as new, default or class). Choose another one.';
  }
  return null;
}

final RegExp _iosId = RegExp(r'^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$');

/// Apple bundle identifiers allow letters, digits, hyphens and dots only.
String? iosBundleIdError(String id) {
  if (id.isEmpty) return 'The iOS bundle id is empty.';
  if (id.length > kMaxIdLength) return 'The iOS bundle id is longer than $kMaxIdLength characters.';
  if (!_iosId.hasMatch(id)) return 'The iOS bundle id must look like com.mystore.app: letters, digits and hyphens, at least two parts separated by dots.';
  return null;
}

/// The iOS bundle id that goes with an Android package id (underscores are not allowed on iOS).
String deriveIosBundleId(String androidId) => androidId.replaceAll('_', '-');

final RegExp _scheme = RegExp(r'^[a-z][a-z0-9+.-]*$');

String? schemeError(String s) {
  if (!_scheme.hasMatch(s)) return 'The deep-link scheme must be lower-case letters, digits, + . - and start with a letter, for example myshop.';
  if (s.length > 40) return 'The deep-link scheme is longer than 40 characters.';
  return null;
}

/// `#rgb`, `#rrggbb`, `rgb` or `rrggbb` (any case) -> `#rrggbb` lower-case; null when it is not a colour.
String? normalizeColor(String raw) {
  var v = raw.trim();
  if (v.startsWith('#')) v = v.substring(1);
  if (!RegExp(r'^([0-9a-fA-F]{3}|[0-9a-fA-F]{6})$').hasMatch(v)) return null;
  v = v.toLowerCase();
  if (v.length == 3) v = '${v[0]}${v[0]}${v[1]}${v[1]}${v[2]}${v[2]}';
  return '#$v';
}

/// A validated, normalised store address and what to tell the user about it.
class SiteUrl {
  SiteUrl(this.url, this.warnings);
  final String url;
  final List<String> warnings;
}

/// http(s) only, a real host, no user name / password / query / fragment (they could hold secrets), no trailing slash.
SiteUrl normalizeSiteUrl(String raw) {
  final v = raw.trim();
  if (v.isEmpty) throw BrandException('The site url is empty.');
  if (RegExp("[\\s\\x00-\\x1F\\x7F\"'<>\\\\^`{|}]").hasMatch(v)) {
    throw BrandException('The site url contains spaces or characters that are not allowed in an address.');
  }
  final Uri uri;
  try {
    uri = Uri.parse(v);
  } on FormatException {
    throw BrandException('The site url is not a valid address.');
  }
  if (uri.scheme != 'https' && uri.scheme != 'http') throw BrandException('The site url must start with https:// (or http:// for a local test).');
  if (uri.host.isEmpty) throw BrandException('The site url has no host name.');
  // Never echo the address in these two messages: it may contain credentials or a token.
  if (uri.userInfo.isNotEmpty) throw BrandException('The site url must not contain a user name or password.');
  if (uri.hasQuery || uri.hasFragment) throw BrandException('The site url must not contain a ? query or a # fragment: give the store root, for example https://shop.example.com');
  var path = uri.path;
  while (path.endsWith('/')) {
    path = path.substring(0, path.length - 1);
  }
  final url = Uri(scheme: uri.scheme, host: uri.host, port: uri.hasPort ? uri.port : null, path: path.isEmpty ? null : path).toString();
  final warnings = <String>[];
  if (uri.scheme == 'http') {
    warnings.add('The site url uses http. A release build refuses a site that is not https (the app shows an "Insecure configuration" '
        'screen and Android blocks plain-http traffic); use https for anything you publish.');
  }
  final host = uri.host.toLowerCase();
  if (host == 'localhost' || host.startsWith('127.') || host == '10.0.2.2' || host.endsWith('.local') || host.endsWith('.test')) {
    warnings.add('"$host" is only reachable from your own computer or emulator; a phone cannot open it.');
  }
  return SiteUrl(url, warnings);
}

// ------------------------------------------------------------------------------------------------ PNG

/// What the tool needs to know about a PNG.
class PngInfo {
  PngInfo({required this.width, required this.height, required this.bitDepth, required this.colorType, required this.hasAlpha});
  final int width;
  final int height;
  final int bitDepth;
  final int colorType;

  /// An alpha channel, or a palette / colour-key transparency (tRNS).
  final bool hasAlpha;
  bool get isSquare => width == height;
}

const List<int> _pngSignature = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];

final List<int> _crcTable = List<int>.generate(256, (n) {
  var c = n;
  for (var k = 0; k < 8; k++) {
    c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
  }
  return c;
});

/// CRC-32 as PNG chunks use it.
int crc32(List<int> bytes, [int start = 0, int? end]) {
  var c = 0xFFFFFFFF;
  for (var i = start; i < (end ?? bytes.length); i++) {
    c = _crcTable[(c ^ bytes[i]) & 0xFF] ^ (c >> 8);
  }
  return (c ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}

class _CountingSink implements Sink<List<int>> {
  int count = 0;
  @override
  void add(List<int> data) => count += data.length;
  @override
  void close() {}
}

/// Checks the signature and the chunk structure of a PNG (IHDR checksum, IDAT data that inflates to the right size, IEND) and
/// returns its header. Throws BrandException with a plain sentence when the file is not a usable PNG.
PngInfo parsePng(Uint8List b) {
  if (b.length < 8 + 25 + 12) throw BrandException('is not a PNG image (too small).');
  for (var i = 0; i < 8; i++) {
    if (b[i] != _pngSignature[i]) throw BrandException('is not a PNG image (wrong file signature). Export it as PNG; renaming a JPG or WebP file does not convert it.');
  }
  final data = ByteData.sublistView(b);
  if (data.getUint32(8) != 13 || b[12] != 0x49 || b[13] != 0x48 || b[14] != 0x44 || b[15] != 0x52) {
    throw BrandException('is not a valid PNG (the header chunk is missing).');
  }
  if (crc32(b, 12, 29) != data.getUint32(29)) throw BrandException('is a damaged PNG (header checksum mismatch).');
  final width = data.getUint32(16);
  final height = data.getUint32(20);
  final bitDepth = b[24];
  final colorType = b[25];
  final interlace = b[28];
  if (width == 0 || height == 0) throw BrandException('is not a valid PNG (empty size).');
  if (width > kMaxPngSide || height > kMaxPngSide) throw BrandException('is too large: ${width}x$height px (at most $kMaxPngSide px per side).');
  final channels = switch (colorType) { 0 => 1, 2 => 3, 3 => 1, 4 => 2, 6 => 4, _ => 0 };
  const validDepths = {0: [1, 2, 4, 8, 16], 2: [8, 16], 3: [1, 2, 4, 8], 4: [8, 16], 6: [8, 16]};
  if (channels == 0 || !(validDepths[colorType]!.contains(bitDepth)) || b[26] != 0 || b[27] != 0 || interlace > 1) {
    throw BrandException('is not a valid PNG (unsupported header values).');
  }

  final idat = BytesBuilder(copy: false);
  var pos = 33;
  var sawEnd = false;
  var sawPalette = false;
  var hasTrns = false;
  while (pos + 12 <= b.length) {
    final length = data.getUint32(pos);
    if (length > b.length - pos - 12) throw BrandException('is a truncated PNG.');
    final type = String.fromCharCodes(b.sublist(pos + 4, pos + 8));
    final start = pos + 8;
    switch (type) {
      case 'IDAT':
        idat.add(Uint8List.sublistView(b, start, start + length));
      case 'PLTE':
        sawPalette = true;
      case 'tRNS':
        hasTrns = true;
    }
    pos = start + length + 4;
    if (type == 'IEND') {
      sawEnd = true;
      break;
    }
  }
  if (!sawEnd) throw BrandException('is a truncated PNG (no end marker).');
  if (colorType == 3 && !sawPalette) throw BrandException('is not a valid PNG (palette missing).');
  final compressed = idat.takeBytes();
  if (compressed.isEmpty) throw BrandException('is not a valid PNG (no image data).');
  final counter = _CountingSink();
  try {
    final conversion = zlib.decoder.startChunkedConversion(counter);
    conversion.add(compressed);
    conversion.close();
  } catch (_) {
    throw BrandException('is a damaged PNG (the image data cannot be decompressed).');
  }
  if (interlace == 0) {
    final expected = height * (1 + ((width * channels * bitDepth + 7) ~/ 8));
    if (counter.count != expected) throw BrandException('is a damaged PNG (the image data has the wrong length).');
  }
  return PngInfo(width: width, height: height, bitDepth: bitDepth, colorType: colorType, hasAlpha: colorType == 4 || colorType == 6 || hasTrns);
}

/// A PNG file read from disk, ready to be copied.
class BrandImage {
  BrandImage({required this.option, required this.source, required this.bytes, required this.info});
  final String option;
  final String source;
  final Uint8List bytes;
  final PngInfo info;
}

/// Reads and validates an image option. Problems go to [f]; returns null when the file is unusable.
BrandImage? readBrandImage(String option, String path, Findings f) {
  if (path.contains('\u0000')) {
    f.errors.add('--$option: the path contains a NUL character.');
    return null;
  }
  final type = FileSystemEntity.typeSync(path);
  if (type == FileSystemEntityType.notFound) {
    f.errors.add('--$option: the file "$path" does not exist.');
    return null;
  }
  if (type != FileSystemEntityType.file) {
    f.errors.add('--$option: "$path" is not a regular file.');
    return null;
  }
  final file = File(path);
  final size = file.lengthSync();
  if (size > kMaxPngBytes) {
    f.errors.add('--$option: "$path" is larger than ${kMaxPngBytes ~/ (1024 * 1024)} MB.');
    return null;
  }
  final bytes = file.readAsBytesSync();
  try {
    final info = parsePng(bytes);
    return BrandImage(option: option, source: path, bytes: bytes, info: info);
  } on BrandException catch (e) {
    f.errors.add('--$option: "${_baseName(path)}" ${e.message}');
    return null;
  }
}

String _baseName(String path) {
  final i = path.lastIndexOf(RegExp(r'[/\\]'));
  return i < 0 ? path : path.substring(i + 1);
}

/// Size and transparency rules of each picture.
void checkImage(BrandImage img, Findings f) {
  final i = img.info;
  final label = '--${img.option} (${_baseName(img.source)}, ${i.width}x${i.height} px)';
  switch (img.option) {
    case 'icon':
      if (!i.isSquare) f.errors.add('$label must be square.');
      if (i.isSquare && i.width < kMinIconSide) f.errors.add('$label is too small: the icon must be at least $kMinIconSide x $kMinIconSide px.');
      if (i.isSquare && i.width >= kMinIconSide && i.width != kRecommendedIconSide) {
        f.warnings.add('$label: $kRecommendedIconSide x $kRecommendedIconSide px is recommended (the App Store needs it).');
      }
      if (i.hasAlpha) {
        f.warnings.add('$label has transparency. The App Store refuses icons with an alpha channel: transparent areas are flattened onto the background colour (--color).');
      }
    case 'icon-foreground':
      if (!i.isSquare) f.errors.add('$label must be square.');
      if (i.isSquare && i.width < kMinForegroundSide) f.errors.add('$label is too small: the foreground must be at least $kMinForegroundSide x $kMinForegroundSide px.');
      if (!i.hasAlpha) {
        f.warnings.add('$label has no transparency: it will cover the whole adaptive icon and hide the background colour. Use a PNG with a transparent background.');
      }
    case 'splash' || 'splash-dark':
      if (i.width < kMinSplashSide || i.height < kMinSplashSide) f.errors.add('$label is too small: at least $kMinSplashSide px per side.');
      if (!i.isSquare) {
        f.warnings.add('$label is not square. Android 12+ shows the splash logo inside a circle and crops everything outside it: use a square picture with the logo in the centre.');
      }
      if (!i.hasAlpha) f.warnings.add('$label has no transparency: it will show as a box on the splash background. Use a PNG with a transparent background.');
  }
}

// ------------------------------------------------------------------------------------------------ text file rewriting

class RewriteResult {
  RewriteResult(this.text, this.keys);

  /// The new file text.
  final String text;

  /// The keys of which at least one line was rewritten.
  final Set<String> keys;
}

final RegExp _colorLine = RegExp('^(\\s*)([A-Za-z0-9_]+)(\\s*:\\s*)(["\'])#[0-9a-fA-F]{3,8}\\4(.*)\$');

/// Rewrites `key: "#rrggbb"` lines of a YAML file whose key is in [colors] (value `#rrggbb`), in any section. Indentation, the
/// quote character, trailing comments and every other line stay as they are; commented-out lines are never touched.
RewriteResult rewriteYamlColors(String yaml, Map<String, String> colors) {
  final keys = <String>{};
  final lines = yaml.split('\n').map((line) {
    final m = _colorLine.firstMatch(line);
    if (m == null) return line;
    final key = m.group(2)!;
    final colour = colors[key];
    if (colour == null) return line;
    keys.add(key);
    final q = m.group(4)!;
    return '${m.group(1)}$key${m.group(3)}$q$colour$q${m.group(5)}';
  });
  return RewriteResult(lines.join('\n'), keys);
}

/// Rewrites the value of `key: <value>` (a plain scalar such as a number), keeping indentation and a trailing comment.
RewriteResult rewriteYamlScalar(String yaml, String key, String value) {
  final re = RegExp('^(\\s*${RegExp.escape(key)}\\s*:\\s*)([^\\s#]+)(.*)\$');
  var hit = false;
  final lines = yaml.split('\n').map((line) {
    final m = re.firstMatch(line);
    if (m == null) return line;
    hit = true;
    return '${m.group(1)}$value${m.group(3)}';
  });
  return RewriteResult(lines.join('\n'), hit ? {key} : <String>{});
}

/// Reads `key: value` (a plain scalar) from a YAML file; null when absent.
String? readYamlScalar(String yaml, String key) {
  final m = RegExp('^\\s*${RegExp.escape(key)}\\s*:\\s*([^\\s#]+)', multiLine: true).firstMatch(yaml);
  return m?.group(1);
}

/// Sets `KEY = value` in an xcconfig file: the existing line keeps its position and any `//` comment, a missing key is appended.
String setXcconfigValue(String text, String key, String value) {
  final re = RegExp('^(\\s*${RegExp.escape(key)}\\s*=\\s*)(.*)\$');
  var hit = false;
  final lines = text.split('\n').map((line) {
    final m = re.firstMatch(line);
    if (m == null) return line;
    hit = true;
    final rest = m.group(2)!;
    final c = rest.indexOf('//');
    return '${m.group(1)}$value${c >= 0 ? ' ${rest.substring(c)}' : ''}';
  }).toList();
  if (hit) return lines.join('\n');
  final body = text.endsWith('\n') || text.isEmpty ? text : '$text\n';
  return '$body$key = $value\n';
}

/// Reads `KEY = value` of an xcconfig file (without a trailing `//` comment); null when absent.
String? readXcconfigValue(String text, String key) {
  final m = RegExp('^\\s*${RegExp.escape(key)}\\s*=\\s*(.*)\$', multiLine: true).firstMatch(text);
  if (m == null) return null;
  var v = m.group(1)!;
  final c = v.indexOf('//');
  if (c >= 0) v = v.substring(0, c);
  return v.trim();
}

/// flutter_launcher_icons 0.14 rewrites EVERY `ASSETCATALOG...` line of project.pbxproj to `= AppIcon;`, which also breaks
/// `ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOL_EXTENSIONS = YES;`. This puts such lines back: a line that differs from
/// [before] and is not `ASSETCATALOG_COMPILER_APPICON_NAME` is restored. Returns the repaired text and how many lines were restored.
({String text, int restored}) restorePbxprojLines(String before, String after) {
  final b = before.split('\n');
  final a = after.split('\n');
  if (b.length != a.length) return (text: after, restored: 0);
  var restored = 0;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i] && !a[i].contains('ASSETCATALOG_COMPILER_APPICON_NAME') && b[i].contains('ASSETCATALOG')) {
      a[i] = b[i];
      restored++;
    }
  }
  return (text: a.join('\n'), restored: restored);
}

// ------------------------------------------------------------------------------------------------ build commands

/// Quotes a value for a POSIX shell only when it needs it.
String shellQuote(String v) {
  if (v.isNotEmpty && RegExp(r'^[A-Za-z0-9_@%+=:,./-]+$').hasMatch(v)) return v;
  return "'${v.replaceAll("'", "'\\''")}'";
}

/// The text printed at the end: the release build commands for this brand, ready to copy.
String formatBuildCommands({String? siteUrl, String? name, String? id, required String scheme, required bool hasKeyProperties}) {
  final b = StringBuffer();
  final defines = <String>[
    '--dart-define=SITE_URL=${shellQuote(siteUrl ?? 'https://YOUR-STORE.example.com')}',
    if (name != null) '--dart-define=APP_NAME=${shellQuote(name)}',
    if (id != null) '--dart-define=APP_ID=${shellQuote(id)}',
    '--dart-define=APP_SCHEME=${shellQuote(scheme)}',
  ];
  String command(String head) => '  $head \\\n${defines.map((d) => '    $d').join(' \\\n')}';
  b.writeln('Release build commands for this brand (run them in the app folder):');
  b.writeln();
  b.writeln('  # Google Play: Android App Bundle (build/app/outputs/bundle/release/app-release.aab)');
  b.writeln(command('flutter build appbundle --release'));
  b.writeln();
  b.writeln('  # Android APK (add --split-per-abi for one smaller file per CPU)');
  b.writeln(command('flutter build apk --release'));
  b.writeln();
  b.writeln('  # iOS (then archive and sign in Xcode; the name and bundle id come from ios/Flutter/AppBrand.xcconfig)');
  b.writeln(command('flutter build ios --release'));
  b.writeln();
  if (siteUrl == null) b.writeln('Note: no --site-url given, the commands show a placeholder: replace SITE_URL with your store address.');
  if (name == null) b.writeln('Note: no --name given: the Android label stays at its default (APP_NAME is not in the commands).');
  if (id == null) b.writeln('Note: no --id given: the Android application id stays at its default (APP_ID is not in the commands).');
  if (!hasKeyProperties) {
    b.writeln('Note: android/key.properties does not exist, so a release build is signed with the DEBUG key. Never upload such a build:');
    b.writeln('      copy android/key.properties.example to android/key.properties and fill in your upload key first.');
  }
  return b.toString().trimRight();
}

// ------------------------------------------------------------------------------------------------ paths

/// True when [candidate] is [root] or inside it (both already resolved, no symbolic links, no `..`).
bool isInside(String root, String candidate) {
  final sep = Platform.pathSeparator;
  final r = root.endsWith(sep) ? root.substring(0, root.length - 1) : root;
  return candidate == r || candidate.startsWith('$r$sep');
}

String _collapse(String path) {
  final sep = Platform.pathSeparator;
  final out = <String>[];
  for (final part in path.split(sep)) {
    if (part == '..') {
      if (out.length > 1) out.removeLast();
    } else if (part != '.' && part.isNotEmpty) {
      out.add(part);
    }
  }
  return '$sep${out.join(sep)}';
}

/// The file [relative] (with '/') inside [root], after checking that no symbolic link leads out of the project and that the
/// file itself is not a link. Creates nothing. Throws BrandException otherwise.
File safeDestination(Directory root, String relative) {
  final sep = Platform.pathSeparator;
  final realRoot = root.resolveSymbolicLinksSync();
  final target = _collapse('$realRoot$sep${relative.replaceAll('/', sep)}');
  if (!isInside(realRoot, target)) throw BrandException('Refusing to write outside the project: $relative.');
  // Resolve the deepest folder that already exists: a linked assets/ or assets/branding/ must still be inside the project.
  var probe = Directory(target).parent;
  while (!probe.existsSync()) {
    probe = probe.parent;
  }
  final realProbe = probe.resolveSymbolicLinksSync();
  if (!isInside(realRoot, realProbe)) throw BrandException('Refusing to write $relative: a folder on its path is a link that leads outside the project.');
  if (FileSystemEntity.isLinkSync(target)) throw BrandException('Refusing to overwrite $relative: it is a symbolic link.');
  return File(target);
}

// ------------------------------------------------------------------------------------------------ plan

/// The validated request: normalised values, images to copy and the notes about what will be derived.
class BrandPlan {
  String? name;
  String? id;
  String? iosId;
  String? scheme;
  String? siteUrl;
  String? color;

  /// Effective dark colour (the light colour when only --color was given).
  String? colorDark;
  final Map<String, BrandImage> images = {};

  /// New value of `adaptive_icon_foreground_inset` (0 or [kDerivedForegroundInset]), null = leave as it is.
  int? foregroundInset;
  final List<String> notes = [];
}

/// Validates [o] against the project in [root] and builds the plan. Everything that is wrong is added to [f].
BrandPlan planBrand(BrandOptions o, Directory root, Findings f) {
  final p = BrandPlan();

  if (o.name != null) {
    final e = nameError(o.name!);
    if (e != null) {
      f.errors.add('--name: $e');
    } else {
      p.name = normalizeName(o.name!);
    }
  }
  if (o.id != null) {
    final e = packageIdError(o.id!.trim());
    if (e != null) {
      f.errors.add('--id: $e');
    } else {
      p.id = o.id!.trim();
      if (p.id!.startsWith('com.example.') || p.id == 'com.example') {
        f.warnings.add('Google Play does not accept package ids that start with com.example. Use your own domain.');
      }
    }
  }
  if (o.iosId != null) {
    final e = iosBundleIdError(o.iosId!.trim());
    if (e != null) {
      f.errors.add('--ios-id: $e');
    } else {
      p.iosId = o.iosId!.trim();
    }
  } else if (p.id != null) {
    p.iosId = deriveIosBundleId(p.id!);
    if (p.iosId != p.id) p.notes.add('iOS bundle id: ${p.iosId} (underscores are not allowed on iOS; pass --ios-id to choose another).');
  }
  if (o.scheme != null) {
    final e = schemeError(o.scheme!.trim());
    if (e != null) {
      f.errors.add('--scheme: $e');
    } else {
      p.scheme = o.scheme!.trim();
    }
  }
  if (o.siteUrl != null) {
    try {
      final s = normalizeSiteUrl(o.siteUrl!);
      p.siteUrl = s.url;
      f.warnings.addAll(s.warnings);
    } on BrandException catch (e) {
      f.errors.add('--site-url: ${e.message}');
    }
  }
  if (o.color != null) {
    p.color = normalizeColor(o.color!);
    if (p.color == null) f.errors.add('--color: "${_clip(o.color!)}" is not a colour. Use #rrggbb, for example #1e88e5.');
  }
  if (o.colorDark != null) {
    p.colorDark = normalizeColor(o.colorDark!);
    if (p.colorDark == null) f.errors.add('--color-dark: "${_clip(o.colorDark!)}" is not a colour. Use #rrggbb, for example #0f2744.');
  } else if (p.color != null) {
    p.colorDark = p.color;
    p.notes.add('No --color-dark: dark mode uses ${p.color} too.');
  }

  BrandImage? read(String option, String? path) {
    if (path == null) return null;
    final img = readBrandImage(option, path, f);
    if (img != null) checkImage(img, f);
    return img;
  }

  final icon = read('icon', o.icon);
  final foreground = read('icon-foreground', o.iconForeground);
  final splash = read('splash', o.splash);
  final splashDark = read('splash-dark', o.splashDark);
  if (icon != null) p.images[kIconFile] = icon;
  if (foreground != null) {
    p.images[kForegroundFile] = foreground;
    p.foregroundInset = 0;
  } else if (icon != null) {
    // No separate foreground: derive it from the icon so the placeholder artwork never survives on Android 8+.
    p.images[kForegroundFile] = icon;
    p.foregroundInset = kDerivedForegroundInset;
    f.warnings.add('No --icon-foreground: the Android adaptive icon (Android 8+) uses your icon, shrunk by $kDerivedForegroundInset % inside the '
        'circle. For the best result pass --icon-foreground (transparent PNG, artwork inside the centre circle of about 61 %).');
  }
  if (splash != null) p.images[kSplashFile] = splash;
  if (splashDark != null) {
    p.images[kSplashDarkFile] = splashDark;
  } else if (splash != null) {
    p.images[kSplashDarkFile] = splash;
    p.notes.add('No --splash-dark: dark mode shows the same logo.');
  }

  // Destinations must be safe before anything is written.
  if (f.ok) {
    for (final rel in p.images.keys) {
      try {
        safeDestination(root, rel);
      } on BrandException catch (e) {
        f.errors.add(e.message);
      }
    }
  }
  return p;
}

String _clip(String s) => s.length > 30 ? '${s.substring(0, 30)}...' : s;

// ------------------------------------------------------------------------------------------------ run

/// Runs a command in a folder and returns its exit code (the generators inherit the terminal; tests pass a fake).
typedef CommandRunner = Future<int> Function(String executable, List<String> arguments, String workingDirectory);

Future<int> _inheritRunner(String exe, List<String> args, String cwd) async {
  final p = await Process.start(exe, args, workingDirectory: cwd, mode: ProcessStartMode.inheritStdio);
  return p.exitCode;
}

String _readText(Directory root, String rel) => File('${root.path}/$rel').readAsStringSync();

bool _sameBytes(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// A file the run will write: its path inside the project and its new content.
class _Write {
  _Write(this.rel, this.bytes);
  final String rel;
  final List<int> bytes;
}

/// 'created', 'updated' or 'unchanged' (nothing is written).
String _status(Directory root, String rel, List<int> bytes) {
  final dest = safeDestination(root, rel);
  if (!dest.existsSync()) return 'created';
  return _sameBytes(dest.readAsBytesSync(), bytes) ? 'unchanged' : 'updated';
}

/// Writes a file atomically (temp file in the same folder, then rename); skips it when the content is identical.
String _write(Directory root, _Write w) {
  final status = _status(root, w.rel, w.bytes);
  if (status == 'unchanged') return status;
  final dest = safeDestination(root, w.rel);
  dest.parent.createSync(recursive: true);
  final tmp = File('${dest.path}.brand-tmp');
  try {
    tmp.writeAsBytesSync(w.bytes, flush: true);
    tmp.renameSync(dest.path);
  } finally {
    if (tmp.existsSync()) tmp.deleteSync();
  }
  return status;
}

/// The folder this script belongs to (tool/brand.dart -> its parent).
Directory defaultProjectRoot() => File.fromUri(Platform.script).parent.parent;

/// Runs the tool. Returns the exit code: 0 done, 1 a generator or a file operation failed, 2 the request or the project is not valid.
Future<int> runBrand(
  List<String> args, {
  Directory? root,
  StringSink? out,
  StringSink? err,
  CommandRunner? runner,
  String? dartExecutable,
}) async {
  final stdoutSink = out ?? stdout;
  final stderrSink = err ?? stderr;
  void say(String s) => stdoutSink.writeln(s);
  void fail(String s) => stderrSink.writeln(s);

  final BrandOptions o;
  try {
    o = parseArgs(args);
  } on BrandException catch (e) {
    fail('Error: ${e.message}');
    return 2;
  }
  if (o.help) {
    say(kUsage);
    return 0;
  }

  final projectRoot = root ?? (o.project != null ? Directory(o.project!) : defaultProjectRoot());
  if (!projectRoot.existsSync()) {
    fail('Error: the project folder does not exist.');
    return 2;
  }
  final missing = [kIconsYaml, kSplashYaml, 'pubspec.yaml', 'ios/Flutter']
      .where((rel) => !File('${projectRoot.path}/$rel').existsSync() && !Directory('${projectRoot.path}/$rel').existsSync())
      .toList();
  if (missing.isNotEmpty) {
    fail('Error: ${projectRoot.path} does not look like the AppCanvas app folder (missing ${missing.join(', ')}). '
        'Run the tool from the app folder or pass --project.');
    return 2;
  }

  try {
    final f = Findings();
    final plan = planBrand(o, projectRoot, f);
    if (!f.ok) {
      for (final e in f.errors) {
        fail('Error: $e');
      }
      fail('Nothing was changed.');
      return 2;
    }

    // Compute every file first; nothing is written until all of them are known and every destination is safe.
    final writes = <_Write>[for (final e in plan.images.entries) _Write(e.key, e.value.bytes)];

    var iconsYaml = _readText(projectRoot, kIconsYaml);
    var splashYaml = _readText(projectRoot, kSplashYaml);
    if (plan.color != null) {
      const keys = ['adaptive_icon_background', 'background_color_ios'];
      final r = rewriteYamlColors(iconsYaml, {for (final k in keys) k: plan.color!});
      iconsYaml = r.text;
      for (final k in keys.where((k) => !r.keys.contains(k))) {
        f.warnings.add('$kIconsYaml has no "$k" line with a quoted #rrggbb colour: the colour was not applied there.');
      }
    }
    final splashColors = <String, String>{if (plan.color != null) 'color': plan.color!, if (plan.colorDark != null) 'color_dark': plan.colorDark!};
    if (splashColors.isNotEmpty) {
      final r = rewriteYamlColors(splashYaml, splashColors);
      splashYaml = r.text;
      for (final k in splashColors.keys.where((k) => !r.keys.contains(k))) {
        f.warnings.add('$kSplashYaml has no "$k" line with a quoted #rrggbb colour: the colour was not applied there.');
      }
    }
    if (plan.foregroundInset != null) {
      final r = rewriteYamlScalar(iconsYaml, 'adaptive_icon_foreground_inset', '${plan.foregroundInset}');
      iconsYaml = r.text;
      if (r.keys.isEmpty) f.warnings.add('$kIconsYaml has no "adaptive_icon_foreground_inset" line: the foreground inset was not set.');
    }
    writes.add(_Write(kIconsYaml, utf8.encode(iconsYaml)));
    writes.add(_Write(kSplashYaml, utf8.encode(splashYaml)));

    if (plan.name != null || plan.iosId != null) {
      var brand = File('${projectRoot.path}/$kBrandXcconfig').existsSync() ? _readText(projectRoot, kBrandXcconfig) : '';
      if (plan.name != null) brand = setXcconfigValue(brand, 'APP_DISPLAY_NAME', plan.name!);
      if (plan.iosId != null) brand = setXcconfigValue(brand, 'APP_BUNDLE_ID', plan.iosId!);
      writes.add(_Write(kBrandXcconfig, utf8.encode(brand)));
    }
    var currentScheme = 'appcanvas';
    if (File('${projectRoot.path}/$kSchemeXcconfig').existsSync()) {
      final text = _readText(projectRoot, kSchemeXcconfig);
      currentScheme = readXcconfigValue(text, 'APP_SCHEME') ?? currentScheme;
      if (plan.scheme != null) writes.add(_Write(kSchemeXcconfig, utf8.encode(setXcconfigValue(text, 'APP_SCHEME', plan.scheme!))));
    } else if (plan.scheme != null) {
      f.warnings.add('$kSchemeXcconfig does not exist: the iOS deep-link scheme was not written.');
    }
    final scheme = plan.scheme ?? currentScheme;

    final dry = o.dryRun;
    say(dry ? 'Dry run: nothing is written and nothing is run.' : 'Branding the app in ${projectRoot.path}');
    say('');
    say(dry ? 'Files (what would happen):' : 'Files:');
    for (final w in writes) {
      final status = dry ? 'would be ${_status(projectRoot, w.rel, w.bytes)}' : _write(projectRoot, w);
      final from = plan.images[w.rel];
      say('  - ${w.rel}: $status${from == null ? '' : ' (from ${_baseName(from.source)}, ${from.info.width}x${from.info.height} px)'}');
    }
    for (final n in plan.notes) {
      say('Note: $n');
    }
    for (final w in f.warnings) {
      say('Warning: $w');
    }

    // Generators.
    var status = 0;
    final dartExe = dartExecutable ?? Platform.resolvedExecutable;
    final run = runner ?? _inheritRunner;
    const steps = [
      ['run', 'flutter_launcher_icons'],
      ['run', 'flutter_native_splash:create'],
    ];
    say('');
    if (o.skipGenerate) {
      say('Skipped the generators (--skip-generate). Run them later:  dart run flutter_launcher_icons  and  dart run flutter_native_splash:create');
    } else if (dry) {
      for (final step in steps) {
        say('Would run: dart ${step.join(' ')}');
      }
    } else {
      final pbxproj = File('${projectRoot.path}/$kPbxproj');
      final pbxBefore = pbxproj.existsSync() ? pbxproj.readAsStringSync() : null;
      for (final step in steps) {
        say('> dart ${step.join(' ')}');
        final code = await run(dartExe, step, projectRoot.path);
        if (step.last == 'flutter_launcher_icons' && pbxBefore != null && pbxproj.existsSync()) {
          final fixed = restorePbxprojLines(pbxBefore, pbxproj.readAsStringSync());
          if (fixed.restored > 0) {
            pbxproj.writeAsStringSync(fixed.text);
            say('Restored ${fixed.restored} line(s) of $kPbxproj that flutter_launcher_icons had rewritten by mistake.');
          }
        }
        if (code != 0) {
          fail('Error: "dart ${step.join(' ')}" failed (exit code $code). If the packages are missing, run "flutter pub get" first. '
              'The branding files above are already updated; run the tool again after fixing the problem.');
          status = 1;
          break;
        }
      }
    }

    // Build commands.
    say('');
    say(formatBuildCommands(
      siteUrl: plan.siteUrl,
      name: plan.name,
      id: plan.id,
      scheme: scheme,
      hasKeyProperties: File('${projectRoot.path}/android/key.properties').existsSync(),
    ));
    return status;
  } on BrandException catch (e) {
    fail('Error: ${e.message}');
    return 2;
  } on FileSystemException catch (e) {
    fail('Error: ${e.message}${e.path == null ? '' : ' (${e.path})'}');
    return 1;
  }
}

Future<void> main(List<String> args) async {
  exitCode = await runBrand(args);
}
