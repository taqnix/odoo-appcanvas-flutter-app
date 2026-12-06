// Dart port of what the PHP side does to an industry app template before the app ever sees it:
//
//   Templates::instantiate()   `asset:` image URLs -> the addon's static/templates/assets URL, `@+7d` / `@+36h` -> an ISO-8601 UTC
//                              timestamp that far in the future (the ids are NOT regenerated: the template ids are already unique)
//   Compiler::compile()        hidden nodes dropped, symbol instances inlined (ids `<instance>~<node>`), `name` kept only with
//                              `analyticsName`, image props / fills resolved to `{url, w, h, alt, sizes}`, empty containers keep `children`
//   Delivery::bootstrap()      the `/bootstrap` payload (release, store, screens index, every screen inline)
//
// `Validator::sanitize` is NOT ported (3000 lines of PHP): for the shipped templates it changes nothing but giving every appBar action a
// `badge: null` (done in [AppCompiler._appBar]). The port was diffed against the real PHP pipeline (Templates::instantiate +
// Compiler::compile + Release_Shape::config, Static_Media_Resolver, run with PHP 8.3) for all 24 app templates, twice (templates of two
// different generator runs): identical modulo node ids (PHP regenerates them), the `@+7d` timestamps (the moment of the run) and the
// image sizes (PHP's static resolver has none, the host's media resolver reads them from the artwork files like [imageFileSize] does).
// If the PHP compiler or the validator ever changes what it does to a node, redo that diff before trusting this port.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:appcanvas_app/core/json.dart';

/// Fake site the template artwork is "served" from (the same shape as the addon's static URL).
const String kAssetsUrl = 'https://shop.example.test/taqnix_appcanvas/static/templates/assets/';

/// Relative to the app/ package root (`flutter test` runs there): the Odoo addon's templates.
const String kTemplatesDir = '../addons/taqnix_appcanvas/static/templates/apps';
const String kTemplateAssetsDir = '../addons/taqnix_appcanvas/static/templates/assets';
const String kRegistryFile = '../schema/registry.json';

/// The 24 app templates the Odoo addon ships: the smoke test renders every screen of each of them (more apps may be added, fewer fail the test).
const Set<String> kShippedApps = {
  'starter', 'fashion', 'electronics', 'grocery', 'quick-delivery', 'beauty', 'home-furniture', 'sports-outdoors', 'kids-toys', 'pets',
  'health-wellness', 'jewelry-watches', 'coffee-tea', 'flowers-gifts', 'perfume-oud', 'restaurant', 'plants-garden', 'books-stationery',
  'sweets-dates', 'honey-nuts', 'bakery-cakes', 'eyewear', 'bags-leather', 'modest-fashion',
};
const int kMinTemplates = 24;

bool templatesAvailable() => Directory(kTemplatesDir).existsSync() && File(kRegistryFile).existsSync() && templateFiles().length >= kMinTemplates;

/// Every app template file (id = file name without `.json`), sorted.
List<File> templateFiles() {
  final files = Directory(kTemplatesDir).listSync().whereType<File>().where((f) => f.path.endsWith('.json')).toList()..sort((a, b) => a.path.compareTo(b.path));
  return files;
}

/// The apps of the last work item (docs: the six newest industry apps).
const Set<String> kNewApps = {'sweets-dates', 'honey-nuts', 'bakery-cakes', 'eyewear', 'bags-leather', 'modest-fashion'};

// ---------------------------------------------------------------------------------------------------------------------
// image size of the template artwork (getimagesize())
// ---------------------------------------------------------------------------------------------------------------------
final Map<String, (int, int)?> _sizeCache = {};

(int, int)? imageFileSize(File f) => _sizeCache.putIfAbsent(f.path, () {
      try {
        final raf = f.openSync();
        try {
          final head = raf.readSync(32);
          if (head.length < 30) return null;
          String tag(int from, int len) => String.fromCharCodes(head.sublist(from, from + len));
          // WebP
          if (tag(0, 4) == 'RIFF' && tag(8, 4) == 'WEBP') {
            final kind = tag(12, 4);
            int le24(int o) => head[o] | head[o + 1] << 8 | head[o + 2] << 16;
            if (kind == 'VP8 ') return ((head[26] | head[27] << 8) & 0x3fff, (head[28] | head[29] << 8) & 0x3fff);
            if (kind == 'VP8L') {
              final b = head.sublist(21, 25);
              final bits = b[0] | b[1] << 8 | b[2] << 16 | b[3] << 24;
              return ((bits & 0x3fff) + 1, ((bits >> 14) & 0x3fff) + 1);
            }
            if (kind == 'VP8X') return (le24(24) + 1, le24(27) + 1);
            return null;
          }
          // PNG
          if (head[0] == 0x89 && tag(1, 3) == 'PNG') return (head[16] << 24 | head[17] << 16 | head[18] << 8 | head[19], head[20] << 24 | head[21] << 16 | head[22] << 8 | head[23]);
          // JPEG: walk the segments up to a start-of-frame marker
          if (head[0] == 0xFF && head[1] == 0xD8) {
            var pos = 2;
            while (true) {
              raf.setPositionSync(pos);
              final seg = raf.readSync(9);
              if (seg.length < 4 || seg[0] != 0xFF) return null;
              final marker = seg[1];
              if (marker == 0xFF) {
                pos += 1;
                continue;
              }
              final len = seg[2] << 8 | seg[3];
              final isSof = marker >= 0xC0 && marker <= 0xCF && marker != 0xC4 && marker != 0xC8 && marker != 0xCC;
              if (isSof) return (seg[7] << 8 | seg[8], seg[5] << 8 | seg[6]);
              pos += 2 + len;
            }
          }
        } finally {
          raf.closeSync();
        }
      } catch (_) {
        // unreadable artwork: no size (the app then sizes the image by its box)
      }
      return null;
    });

// ---------------------------------------------------------------------------------------------------------------------
// compiler
// ---------------------------------------------------------------------------------------------------------------------
class AppCompiler {
  AppCompiler({required this.registry, DateTime? now, this.assetsUrl = kAssetsUrl, this.assetsDir = kTemplateAssetsDir}) : now = (now ?? DateTime.now()).toUtc();

  /// schema/registry.json
  final JsonMap registry;
  final DateTime now;
  final String assetsUrl;
  final String assetsDir;

  JsonMap get _components => asMap(registry['components']);
  JsonMap _props(String type) => asMap(asMap(_components[type])['props']);
  bool _isContainer(String type) => asMap(_components[type])['container'] != null;
  int _since(String type) => math.max(1, intOf(asMap(_components[type])['since'], 1));

  final Map<String, JsonMap> _symbols = {};
  int _engine = 1;

  // ---- Templates::instantiate ------------------------------------------------------------------------------------
  Object? _assets(Object? v) {
    if (v is String) {
      if (v.startsWith('asset:')) return _assetUrl(v);
      return _relativeDate(v);
    }
    if (v is List) return [for (final x in v) _assets(x)];
    if (v is Map) return {for (final e in v.entries) '${e.key}': _assets(e.value)};
    return v;
  }

  String _assetUrl(String v) => '${assetsUrl.replaceAll(RegExp(r'/+$'), '')}/${v.substring(6).replaceAll(RegExp(r'^/+'), '')}';

  String _relativeDate(String v) {
    final m = RegExp(r'^@\+(\d{1,3})([dh])$').firstMatch(v);
    if (m == null) return v;
    final t = now.add(m.group(2) == 'd' ? Duration(days: int.parse(m.group(1)!)) : Duration(hours: int.parse(m.group(1)!)));
    String two(int n) => n.toString().padLeft(2, '0');
    return '${t.year.toString().padLeft(4, '0')}-${two(t.month)}-${two(t.day)}T${two(t.hour)}:${two(t.minute)}:${two(t.second)}Z';
  }

  // ---- Compiler::compile -------------------------------------------------------------------------------------------
  /// The compiled release config of an app template file (`{id, kind: app, doc}`), like `Compiler::compile` returns it.
  JsonMap compile(JsonMap template) {
    final doc = asMap(_assets(asMap(template['doc'])));
    _symbols.clear();
    for (final e in asMap(doc['symbols']).entries) {
      final s = asMap(e.value);
      if (s['root'] is Map) _symbols[e.key] = s;
    }
    final screens = <String, JsonMap>{};
    var minEngine = 1;
    for (final s in asMapList(doc['screens'])) {
      if (str(s['slug']).isEmpty) continue;
      final c = _screen(s);
      screens[str(c['slug'])] = c;
      minEngine = math.max(minEngine, intOf(c['engine']));
    }
    return {
      'engine': intOf(registry['engine'], 1),
      'minEngine': minEngine,
      'app': _appMeta(asMap(doc['app'])),
      'theme': asMap(doc['theme']),
      'navigation': _navigation(asMap(doc['navigation'])),
      'features': asMap(doc['features']),
      'languages': asMap(doc['languages']),
      'i18n': asMap(doc['i18n']),
      'screens': screens,
    };
  }

  JsonMap _screen(JsonMap s) {
    _engine = 1;
    final regions = asMap(s['regions']);
    JsonMap? region(String k) => regions[k] is Map ? _node(asMap(regions[k]), const []) : null;
    final out = <String, Object?>{
      'id': s['id'],
      'slug': s['slug'],
      'kind': s['kind'],
      'title': s['title'] ?? '',
      'params': s['params'] is List ? List<Object?>.of(s['params'] as List) : <Object?>[],
      'appBar': _appBar(s['appBar'] is Map ? asMap(s['appBar']) : {'mode': 'default'}),
      'scroll': s['scroll'] ?? 'vertical',
      'pullToRefresh': s['pullToRefresh'] == true,
      'regions': {'body': region('body'), 'bottom': region('bottom'), 'floating': region('floating')},
    };
    if (s['background'] != null) out['background'] = _fill(s['background']);
    if (s['edgeToEdge'] == true) out['edgeToEdge'] = true;
    if (s['visible'] != null) out['visible'] = s['visible'];
    if (asMap(s['meta']).isNotEmpty) out['meta'] = s['meta'];
    out['engine'] = _engine;
    return out;
  }

  JsonMap _appBar(JsonMap bar) {
    final b = {...bar};
    if (b['logo'] != null) b['logo'] = _image(b['logo']);
    // Validator::sanitize gives every action its `badge` key (null when unset)
    if (b['actions'] is List) b['actions'] = [for (final a in asMapList(b['actions'])) {'badge': null, ...a}];
    for (final e in const {'scrollEffect': 'none', 'buttonStyle': 'plain'}.entries) {
      if (b[e.key] == e.value) b.remove(e.key);
    }
    return b;
  }

  JsonMap _appMeta(JsonMap app) {
    final a = {...app};
    for (final k in const ['logo', 'icon']) {
      if (a[k] != null) a[k] = _image(a[k]);
    }
    final splash = asMap(a['splash']);
    if (splash['image'] != null) a['splash'] = {...splash, 'image': _image(splash['image'])};
    return a;
  }

  JsonMap _navigation(JsonMap nav) {
    final n = {...nav};
    JsonMap stripNull(JsonMap item) => {...item}..removeWhere((k, v) => k == 'visible' && v == null);
    final drawer = asMap(n['drawer']);
    if (drawer.isNotEmpty) {
      final d = {...drawer};
      final header = asMap(d['header']);
      if (header['image'] != null) d['header'] = {...header, 'image': _image(header['image'])};
      if (d['items'] is List) d['items'] = [for (final i in asMapList(d['items'])) stripNull(i)];
      n['drawer'] = d;
    }
    if (n['trailingAction'] is Map) {
      final t = stripNull(asMap(n['trailingAction']));
      if (t['image'] != null) t['image'] = _image(t['image']);
      n['trailingAction'] = t;
    }
    if (n['items'] is List) n['items'] = [for (final i in asMapList(n['items'])) stripNull(i)];
    return n;
  }

  JsonMap? _node(JsonMap node, List<String> stack) {
    if (node['hidden'] == true || (node['hidden'] != null && node['hidden'] != false && node['hidden'] != 0 && node['hidden'] != '')) return null;
    final type = str(node['type']);
    if (type == 'symbol') return _inlineSymbol(node, stack);
    _engine = math.max(_engine, _since(type));
    final out = <String, Object?>{'id': str(node['id']), 'type': type};
    final props = asMap(node['props']);
    if (node['name'] != null && props['analyticsName'] != null && props['analyticsName'] != '' && props['analyticsName'] != false) out['name'] = node['name'];
    if (props.isNotEmpty) out['props'] = _propsOf(type, props);
    if (asMap(node['style']).isNotEmpty) out['style'] = _style(asMap(node['style']));
    for (final k in const ['visible', 'action']) {
      if (node[k] != null) out[k] = node[k];
    }
    final tablet = asMap(asMap(node['responsive'])['tablet']);
    if (tablet.isNotEmpty) {
      final over = <String, Object?>{};
      if (asMap(tablet['props']).isNotEmpty) over['props'] = _propsOf(type, asMap(tablet['props']));
      if (asMap(tablet['style']).isNotEmpty) over['style'] = _style(asMap(tablet['style']));
      if (over.isNotEmpty) out['responsive'] = {'tablet': over};
    }
    if (node['children'] is List) {
      final children = <JsonMap>[];
      for (final c in asMapList(node['children'])) {
        final compiled = _node(c, stack);
        if (compiled != null) children.add(compiled);
      }
      if (children.isNotEmpty || _isContainer(type)) out['children'] = children;
    }
    if (node['slots'] is Map) {
      final slots = <String, Object?>{};
      for (final e in asMap(node['slots']).entries) {
        final list = <JsonMap>[];
        for (final c in asMapList(e.value)) {
          final compiled = _node(c, stack);
          if (compiled != null) list.add(compiled);
        }
        slots[e.key] = list;
      }
      if (slots.isNotEmpty) out['slots'] = slots;
    }
    return out;
  }

  JsonMap? _inlineSymbol(JsonMap instance, List<String> stack) {
    final ref = str(asMap(instance['props'])['ref']);
    if (ref.isEmpty || !_symbols.containsKey(ref) || stack.contains(ref) || stack.length >= 8) return null;
    var root = asMap(_symbols[ref]!['root']);
    final overrides = asMap(asMap(instance['props'])['overrides']);
    if (overrides.isNotEmpty) root = _applyOverrides(root, overrides);
    final instanceId = str(instance['id'], ref);
    root = _rename(root, instanceId, true);
    if (asMap(instance['style']).isNotEmpty) root = {...root, 'style': {...asMap(root['style']), ...asMap(instance['style'])}};
    if (instance['visible'] != null) {
      root = {
        ...root,
        'visible': root['visible'] != null
            ? {
                'all': [instance['visible'], root['visible']],
              }
            : instance['visible'],
      };
    }
    if (instance['action'] != null && (root['action'] == null || (root['action'] is Map && (root['action'] as Map).isEmpty))) root = {...root, 'action': instance['action']};
    return _node(root, [...stack, ref]);
  }

  JsonMap _applyOverrides(JsonMap node, JsonMap overrides) {
    var n = {...node};
    final id = str(n['id']);
    final over = asMap(overrides[id]);
    if (over.isNotEmpty) {
      if (asMap(over['props']).isNotEmpty) n['props'] = {...asMap(n['props']), ...asMap(over['props'])};
      if (asMap(over['style']).isNotEmpty) n['style'] = {...asMap(n['style']), ...asMap(over['style'])};
    }
    if (n['children'] is List) n['children'] = [for (final c in asMapList(n['children'])) _applyOverrides(c, overrides)];
    if (n['slots'] is Map) {
      n['slots'] = {
        for (final e in asMap(n['slots']).entries) e.key: [for (final c in asMapList(e.value)) _applyOverrides(c, overrides)],
      };
    }
    return n;
  }

  JsonMap _rename(JsonMap node, String instanceId, bool isRoot) {
    final n = {...node};
    n['id'] = isRoot ? instanceId : '$instanceId~${str(node['id'])}';
    if (n['children'] is List) n['children'] = [for (final c in asMapList(n['children'])) _rename(c, instanceId, false)];
    if (n['slots'] is Map) {
      n['slots'] = {
        for (final e in asMap(n['slots']).entries) e.key: [for (final c in asMapList(e.value)) _rename(c, instanceId, false)],
      };
    }
    return n;
  }

  JsonMap _propsOf(String type, JsonMap props) {
    final defs = _props(type);
    final out = {...props};
    for (final e in props.entries) {
      final def = defs[e.key];
      if (def is Map) out[e.key] = _expand(asMap(def), e.value);
    }
    return out;
  }

  Object? _expand(JsonMap def, Object? value) {
    final type = str(def['type']);
    if (type == 'image') return _image(value);
    if (type == 'list' && value is List && def['item'] is Map) {
      final fields = asMap(def['item']);
      return [
        for (final item in value)
          if (item is Map)
            {
              ...asMap(item),
              for (final f in fields.entries)
                if (asMap(item)[f.key] != null) f.key: _expand(asMap(f.value), asMap(item)[f.key]),
            }
          else
            item,
      ];
    }
    return value;
  }

  JsonMap _style(JsonMap style) {
    final s = {...style};
    for (final k in const ['background', 'stickyBackground']) {
      if (s[k] != null) s[k] = _fill(s[k]);
    }
    return s;
  }

  Object? _fill(Object? fill) {
    if (fill is Map && fill['image'] != null) return {...asMap(fill), 'image': _image(fill['image'])};
    return fill;
  }

  /// Compiler::image() with the host's media resolver (url-only images: Static_Media_Resolver + asset size).
  Object? _image(Object? img) {
    if (img is String) return img.contains('{{') ? img : _resolve({'url': img});
    if (img is! Map) return null;
    final m = asMap(img);
    if (m['url'] is String && (m['url'] as String).contains('{{')) return m;
    return _resolve(m);
  }

  JsonMap _resolve(JsonMap img) {
    final url = img['url'] is String ? img['url'] as String : '';
    final sizes = asMap(img['sizes']);
    var w = img['w'] is num ? (img['w'] as num).toInt() : 0;
    var h = img['h'] is num ? (img['h'] as num).toInt() : 0;
    if ((w <= 0 || h <= 0) && url.startsWith(assetsUrl)) {
      final rel = Uri.decodeComponent(url.substring(assetsUrl.length).split(RegExp(r'[?#]')).first);
      final size = imageFileSize(File('$assetsDir/$rel'));
      if (size != null) {
        w = size.$1;
        h = size.$2;
      }
    }
    final out = <String, Object?>{
      'url': url,
      'w': w,
      'h': h,
      'alt': img['alt'] ?? '',
      'sizes': {
        for (final k in const ['thumb', 'medium', 'large', 'full']) k: str(sizes[k], url),
      },
    };
    if (img['id'] is num && (img['id'] as num) != 0) out['id'] = (img['id'] as num).toInt();
    if (img['missing'] == true) out['missing'] = true;
    return out;
  }

  // ---- Delivery::bootstrap -----------------------------------------------------------------------------------------
  /// The `/bootstrap` payload of [template] with every screen inline (the app would fetch the others one by one from
  /// `/screens/{slug}`; the JSON is the same).
  JsonMap bootstrap(JsonMap template, {String etag = 'test'}) {
    final config = compile(template);
    final screens = asMap(config['screens']);
    return {
      'engine': config['engine'],
      'minEngine': config['minEngine'],
      'release': {'id': 1, 'number': 1, 'etag': etag, 'publishedAt': now.toIso8601String(), 'preview': false},
      'app': config['app'],
      'theme': config['theme'],
      'navigation': config['navigation'],
      'features': config['features'],
      'languages': config['languages'],
      'i18n': config['i18n'],
      'store': {
        'name': str(asMap(config['app'])['name'], 'Shop'),
        'url': 'https://shop.example.test/',
        'currency': {'code': 'USD', 'symbol': r'$', 'position': 'left', 'decimals': 2, 'thousandSeparator': ',', 'decimalSeparator': '.'},
        'priceIncludesTax': false,
        'shipping': true,
        'coupons': true,
        'guestCheckout': true,
        'reviews': true,
        'registration': true,
        'locale': 'en_US',
        'rtl': false,
        'countries': [
          {'code': 'US', 'name': 'United States (US)'},
        ],
        'shippingCountries': ['US'],
        'defaultCountry': 'US',
      },
      'auth': {'providers': ['email'], 'clientIds': <String, Object?>{}},
      'push': {'enabled': false, 'vapid': null},
      'maintenance': {'enabled': false, 'message': ''},
      'update': {'min': {'ios': '', 'android': ''}, 'storeUrls': <String, Object?>{}},
      'screens': {
        for (final e in screens.entries) e.key: {'etag': str(asMap(e.value)['etag'], 'e-${e.key}'), 'kind': str(asMap(e.value)['kind'])},
      },
      'inline': {
        for (final e in screens.entries) e.key: {...asMap(e.value), 'etag': str(asMap(e.value)['etag'], 'e-${e.key}')},
      },
    };
  }
}

JsonMap readJsonFile(String path) => asMap(jsonDecode(File(path).readAsStringSync()));
