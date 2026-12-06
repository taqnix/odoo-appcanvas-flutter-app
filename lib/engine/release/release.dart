// Compiled release (docs/SPEC.md §3 "Public delivery"): the bootstrap document plus the screens fetched so far.
import '../../core/json.dart';
import '../contracts.dart';
import '../expr/expr.dart';
import '../registry.g.dart';

class Language {
  const Language({required this.code, this.label = '', this.rtl = false});
  final String code;
  final String label;
  final bool rtl;
}

/// Index entry of `bootstrap.screens`.
class ScreenRef {
  const ScreenRef({required this.slug, required this.etag, required this.kind});
  final String slug;
  final String etag;
  final String kind;
}

/// One compiled screen.
class ScreenDef {
  ScreenDef._({
    required this.raw, required this.slug, required this.kind, required this.etag, required this.title, required this.appBar, required this.background,
    required this.scroll, required this.pullToRefresh, required this.body, required this.bottom, required this.floating, required this.params,
    required this.meta, required this.engine, required this.usesTime, required this.edgeToEdge,
  });

  final JsonMap raw;
  final String slug;
  final String kind;
  final String etag;
  /// L10n
  final Object? title;
  final JsonMap appBar;
  /// Fill (colour / gradient / image) or null
  final Object? background;
  /// vertical | none
  final String scroll;
  final bool pullToRefresh;
  final Node body;
  final Node? bottom;
  final Node? floating;
  /// declared params [{name,type,required}]
  final List<JsonMap> params;
  final JsonMap meta;
  final int engine;
  /// true when a binding or condition reads `time.*` (the screen then re-evaluates every 30 s)
  final bool usesTime;
  /// `screen.edgeToEdge` (docs/QUICKCOMMERCE.md §7): the body is not inset by the status bar; the first body child paints under it
  final bool edgeToEdge;

  /// Kind whose scope this screen provides (variants keep their system kind).
  String? get provides => kKindProvides[kind] as String?;

  static final RegExp _timeRe = RegExp(r'var: time\.|\{\{\s*time\.');

  factory ScreenDef.fromJson(JsonMap j, {String? slug, String etag = ''}) {
    final regions = asMap(j['regions']);
    final kind = str(j['kind'], 'custom');
    var body = Node.fromJson(asMap(regions['body']).isEmpty ? {'id': 'body', 'type': 'region'} : asMap(regions['body']));
    body = injectRequiredBlocks(body, kind, [regions['bottom'], regions['floating']]);
    Node? region(Object? v) => v is Map && v.isNotEmpty ? Node.fromJson(asMap(v)) : null;
    final encoded = j.toString();
    return ScreenDef._(
      raw: j,
      slug: slug ?? str(j['slug']),
      kind: kind,
      etag: strOrNull(j['etag']) ?? etag,
      title: j['title'],
      appBar: asMap(j['appBar']),
      background: j['background'],
      scroll: str(j['scroll'], 'vertical'),
      pullToRefresh: boolOf(j['pullToRefresh'], false),
      body: body,
      bottom: region(regions['bottom']),
      floating: region(regions['floating']),
      params: asMapList(j['params']),
      meta: asMap(j['meta']),
      engine: intOf(j['engine'], 1),
      usesTime: _timeRe.hasMatch(encoded),
      edgeToEdge: j['edgeToEdge'] == true,
    );
  }
}

bool _containsType(Object? n, String type) {
  if (n is Node) {
    if (n.type == type) return true;
    if (n.children.any((c) => _containsType(c, type))) return true;
    return n.slots.values.any((l) => l.any((c) => _containsType(c, type)));
  }
  if (n is Map) {
    if (n['type'] == type) return true;
    for (final c in asMapList(n['children'])) {
      if (_containsType(c, type)) return true;
    }
    for (final l in asMap(n['slots']).values) {
      for (final c in asMapList(l)) {
        if (_containsType(c, type)) return true;
      }
    }
  }
  return false;
}

/// docs/ENGINE.md §9: a screen kind's `requiredOn` components are guaranteed present; an older release that lacks one
/// gets the registry seed appended to the end of the body so core flows never break.
Node injectRequiredBlocks(Node body, String kind, [List<Object?> otherRegions = const []]) {
  final required = kRequiredOn[kind];
  if (required == null) return body;
  final missing = required.where((t) => !_containsType(body, t) && !otherRegions.any((r) => _containsType(r, t))).toList();
  if (missing.isEmpty) return body;
  final added = [
    for (final t in missing)
      Node.fromJson({
        ...asMap(kRequiredSeeds[t]),
        'id': 'sys_${t.replaceAll('.', '_')}',
        'type': t,
        'slots': {
          for (final e in asMap(asMap(kRequiredSeeds[t])['slots']).entries)
            e.key: [for (final (i, c) in asMapList(e.value).indexed) {...c, 'id': 'sys_${t.replaceAll('.', '_')}_${e.key}_$i'}],
        },
      }),
  ];
  return Node(id: body.id, type: body.type, props: body.props, style: body.style, children: [...body.children, ...added], slots: body.slots, visible: body.visible, action: body.action, responsive: body.responsive);
}

/// The bootstrap document (+ inline screens).
class Release {
  Release._(this.raw);

  factory Release.fromJson(JsonMap j) => Release._(j);

  final JsonMap raw;

  JsonMap get _release => asMap(raw['release']);
  int get id => intOf(_release['id']);
  int get number => intOf(_release['number']);
  String get etag => str(_release['etag']);
  bool get isPreview => boolOf(_release['preview']);
  int get draftRev => intOf(_release['draftRev']);
  int get minEngine => intOf(raw['minEngine'], 1);

  JsonMap get app => asMap(raw['app']);
  JsonMap get theme => asMap(raw['theme']);
  JsonMap get navigation => asMap(raw['navigation']);
  JsonMap get features => asMap(raw['features']);
  JsonMap get i18n => asMap(raw['i18n']);
  JsonMap get store => asMap(raw['store']);
  JsonMap get maintenance => asMap(raw['maintenance']);
  JsonMap get update => asMap(raw['update']);
  JsonMap get flags => asMap(features['flags']);
  String get appName => str(app['name'], str(store['name'], 'Store'));

  late final CurrencyFormat currency = CurrencyFormat.fromJson(store['currency']) ?? const CurrencyFormat();

  JsonMap get _languages => asMap(raw['languages']);
  String get defaultLanguage => str(_languages['default'], 'en');
  late final List<Language> languages = [
    for (final l in asMapList(_languages['supported'])) Language(code: str(l['code']), label: str(l['label']), rtl: boolOf(l['rtl'])),
  ];
  Language language(String code) => languages.where((l) => l.code == code).firstOrNull ?? Language(code: code, rtl: const {'ar', 'he', 'fa', 'ur'}.contains(code));

  late final Map<String, ScreenRef> screens = {
    for (final e in asMap(raw['screens']).entries) e.key: ScreenRef(slug: e.key, etag: str(asMap(e.value)['etag']), kind: str(asMap(e.value)['kind'])),
  };

  JsonMap? inlineScreen(String slug) {
    final s = asMap(raw['inline'])[slug];
    return s is Map ? asMap(s) : null;
  }

  /// Slug of the routed system screen of [kind] (`slug == kind`), else the first screen with that kind.
  String? slugOfKind(String kind) {
    if (screens[kind]?.kind == kind) return kind;
    return screens.values.where((s) => s.kind == kind).firstOrNull?.slug;
  }

  bool hasScreen(String slug) => screens.containsKey(slug);
}
