// Category page layouts (docs/CATEGORY_LAYOUTS.md): `category.groups` (grouped grid) and `category.panes` (two-pane browser), their
// `terms` request (withChildren / childLimit), tile rules, selection, extra rows, top slot, fill height, degradation without
// `children`, RTL, dark mode and text scale.
import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:appcanvas_app/core/json.dart';
import 'package:appcanvas_app/core/models/catalog.dart';
import 'package:appcanvas_app/core/providers.dart';
import 'package:appcanvas_app/core/repositories.dart' show DataResult;
import 'package:appcanvas_app/engine/blocks/category_layouts.dart';
import 'package:appcanvas_app/engine/blocks/kit.dart' show Skeleton;
import 'package:appcanvas_app/engine/blocks/layout.dart' show ListContentReporter;
import 'package:appcanvas_app/engine/blocks/lists.dart' show DataErrorRow;
import 'package:appcanvas_app/engine/data/data_disk.dart';
import 'package:appcanvas_app/engine/data/data_layer.dart';
import 'package:appcanvas_app/engine/icons.dart';
import 'package:appcanvas_app/engine/render/node_view.dart' show ActionGuard;
import 'package:appcanvas_app/engine/theme/tokens.dart';
import 'package:appcanvas_app/engine/contracts.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'actions_test.dart' show FakeAnalytics, FakeNav;
import 'harness.dart';
import 'screen_fixes_test.dart' show bootApp, screenJson;

final _light = AppTokens(kTheme, dark: false);
final _dark = AppTokens(kTheme, dark: true);

JsonMap _img(int id) => {'url': 'https://example.test/$id.png', 'w': 100, 'h': 100};

/// A term the way the server sends a child: {id,name,slug,image,count}.
JsonMap kid(int id, String name, {bool image = true, int count = 3}) => {'id': id, 'name': name, 'slug': name.toLowerCase(), 'count': count, 'image': image ? _img(id) : null};

JsonMap parent(int id, String name, {Object? children = const [], bool image = true}) => {
      'id': id,
      'name': name,
      'slug': name.toLowerCase(),
      'taxonomy': 'product_cat',
      'parent': 0,
      'count': 5,
      'image': image ? _img(id) : null,
      'children': ?children,
    };

List<JsonMap> sample() => [
      parent(10, 'Dairy', children: [kid(11, 'Milk'), kid(12, 'Eggs'), kid(13, 'Butter', image: false)]),
      parent(20, 'Bakery', children: [kid(21, 'Bread'), kid(22, 'Cakes')]),
      parent(30, 'Pantry', children: [kid(31, 'Oil', image: false)]),
    ];

JsonMap source([JsonMap query = const {}]) => {
      'kind': 'terms',
      'query': {'taxonomy': 'product_cat', 'parent': 0, ...query},
    };

JsonMap groups({JsonMap props = const {}, JsonMap? style, List<JsonMap> item = const [], String id = 'g'}) => {
      'id': id,
      'type': 'category.groups',
      'props': {'source': source(), ...props},
      'style': ?style,
      if (item.isNotEmpty) 'slots': {'item': item},
    };

JsonMap panes({JsonMap props = const {}, JsonMap? style, List<JsonMap> top = const [], String id = 'p'}) => {
      'id': id,
      'type': 'category.panes',
      'props': {'source': source(), ...props},
      'style': ?style,
      if (top.isNotEmpty) 'slots': {'top': top},
    };

/// A Container (or ColoredBox) painted with [c].
bool hasFill(Widget w, Color c) => (w is Container && w.decoration is BoxDecoration && (w.decoration as BoxDecoration).color == c) || (w is ColoredBox && w.color == c);

JsonMap text(String id, String t) => {'id': id, 'type': 'text', 'props': {'text': t}};

Future<(FakeNav, FakeCatalog)> pumpCats(
  WidgetTester t,
  List<JsonMap> nodes, {
  List<JsonMap>? terms,
  FakeCatalog? catalog,
  bool rtl = false,
  double textScale = 1,
  Size size = const Size(390, 844),
  bool dark = false,
  bool fixed = false,
  Locale? locale,
  String iconSet = 'material',
  bool settle = true,
}) async {
  final nav = FakeNav();
  ActionGuard.reset();
  final cat = catalog ?? FakeCatalog(items: {'terms': terms ?? sample()});
  await t.pumpWidget(const SizedBox.shrink()); // a fresh tree: no state of an earlier pump
  await pumpNodes(t, nodes,
      catalog: cat, rtl: rtl, textScale: textScale, size: size, dark: dark, fixed: fixed, locale: locale, iconSet: iconSet, overrides: [screenNavigatorProvider.overrideWithValue(nav), analyticsProvider.overrideWithValue(FakeAnalytics())]);
  if (settle) await t.pumpAndSettle();
  return (nav, cat);
}

Finder tile(String label) => find.widgetWithText(CategoryTile, label);
Rect rectOf(WidgetTester t, Finder f) => t.getRect(f.first);

/// How many tiles share the top row of the first section.
int perRow(WidgetTester t) {
  final tops = [for (final e in find.byType(CategoryTile).evaluate()) t.getTopLeft(find.byWidget(e.widget)).dy];
  return tops.where((y) => (y - tops.first).abs() < 1).length;
}

/// Source of the single request a block sent.
JsonMap requestSource(FakeCatalog c) => asMap(c.batches.single.single.source);
JsonMap requestQuery(FakeCatalog c) => asMap(requestSource(c)['query']);

void main() {
  group('terms request and data layer', () {
    test('Term reads `children`: absent or malformed means none, bad entries are skipped', () {
      expect(Term.fromJson({'id': 1, 'name': 'A'}).children, isEmpty);
      expect(Term.fromJson({'id': 1, 'name': 'A', 'children': 'x'}).children, isEmpty);
      expect(Term.fromJson({'id': 1, 'name': 'A', 'children': {'a': 1}}).children, isEmpty);
      final t = Term.fromJson({
        'id': 1,
        'name': 'A',
        'children': [1, null, 'x', kid(2, 'B', count: 4)],
      });
      expect(t.children.single.id, 2);
      expect(t.children.single.count, 4);
      expect(t.children.single.image!.url, 'https://example.test/2.png');
    });

    test('categoryLayoutSource: withChildren is forced, childLimit is the block prop else the query value, clamped 0..40', () {
      Object? run(String type, JsonMap props, Object? src) => categoryLayoutSource(type, props, src);
      JsonMap q(Object? s) => asMap(asMap(s)['query']);
      expect(q(run('category.groups', {}, source())), {'taxonomy': 'product_cat', 'parent': 0, 'withChildren': true});
      expect(q(run('category.groups', {'childLimit': 6}, source())), containsPair('childLimit', 6));
      expect(q(run('category.groups', {'childLimit': 0}, source({'childLimit': 8}))), containsPair('childLimit', 8), reason: 'prop 0 = the query decides');
      expect(q(run('category.groups', {'childLimit': 5}, source({'childLimit': 8}))), containsPair('childLimit', 5), reason: 'the block prop wins');
      expect(q(run('category.groups', {'childLimit': 99}, source())), containsPair('childLimit', 40));
      expect(q(run('category.groups', {'childLimit': -3}, source())).containsKey('childLimit'), isFalse);
      expect(q(run('category.groups', {'childLimit': 'x'}, source())).containsKey('childLimit'), isFalse);
      expect(q(run('category.groups', {}, source({'childLimit': 500}))), containsPair('childLimit', 40));
      expect(q(run('category.groups', {}, source({'childLimit': double.nan}))).containsKey('childLimit'), isFalse);
      // panes: the query's own childLimit only (the `childLimit` prop belongs to groups)
      expect(q(run('category.panes', {'childLimit': 6}, source())).containsKey('childLimit'), isFalse);
      expect(q(run('category.panes', {}, source({'childLimit': 24}))), containsPair('childLimit', 24));
      // a missing / garbage source falls back to the top-level categories
      for (final bad in [null, 'x', 5, <String, Object?>{}]) {
        expect(asMap(run('category.panes', {}, bad)), {
          'kind': 'terms',
          'query': {'taxonomy': 'product_cat', 'parent': 0, 'hideEmpty': true, 'withChildren': true},
        });
      }
      // other block types and other kinds are untouched
      expect(run('category.list', {}, source()), source());
      final products = {'kind': 'products', 'query': {'limit': 3}};
      expect(run('category.groups', {}, products), products);
    });

    test('the cache keys include withChildren / childLimit (memory and disk)', () async {
      DataSpec spec(JsonMap query) => specFromSource({'kind': 'terms', 'query': query})!;
      final a = spec({'parent': 0});
      final b = spec({'parent': 0, 'withChildren': true});
      final c = spec({'parent': 0, 'withChildren': true, 'childLimit': 8});
      final keys = {for (final s in [a, b, c]) s.pageKey('en', r'$', 1)};
      expect(keys.length, 3);
      final disk = MemoryDataDisk();
      final cache = DataCache(disk: disk);
      await cache.ready;
      for (final s in [a, b, c]) {
        cache.put(s.pageKey('en', r'$', 1), CachedResult(const DataResult(), DateTime.now()));
      }
      await cache.flushed();
      expect(cache.persistedKeys.toSet(), keys);
    });

    test('page size: the source limit, else 20', () {
      expect(perPageFor('category.groups', {'source': source({'limit': 6})}), 6);
      expect(perPageFor('category.panes', {'source': source()}), kCategoryLayoutPerPage);
      expect(perPageFor('category.panes', const {}), 20);
    });

    testWidgets('groups: the request carries withChildren and the childLimit rules', (t) async {
      var (_, cat) = await pumpCats(t, [groups()]);
      expect(requestQuery(cat), {'taxonomy': 'product_cat', 'parent': 0, 'withChildren': true});
      (_, cat) = await pumpCats(t, [groups(props: {'childLimit': 6})]);
      expect(requestQuery(cat)['childLimit'], 6);
      (_, cat) = await pumpCats(t, [groups(props: {'source': source({'childLimit': 8, 'limit': 5})})]);
      expect(requestQuery(cat)['childLimit'], 8);
      expect(cat.batches.single.single.perPage, 5);
      (_, cat) = await pumpCats(t, [groups(props: {'childLimit': 99})]);
      expect(requestQuery(cat)['childLimit'], 40);
    });

    testWidgets('a block without `source` loads the top-level categories; a non-terms source loads nothing', (t) async {
      var (_, cat) = await pumpCats(t, [
        {'id': 'g', 'type': 'category.groups'},
      ]);
      expect(requestQuery(cat), {'taxonomy': 'product_cat', 'parent': 0, 'hideEmpty': true, 'withChildren': true});
      expect(find.text('Dairy'), findsOneWidget);
      (_, cat) = await pumpCats(t, [
        groups(props: {'source': {'kind': 'products', 'query': {}}}),
        panes(id: 'p2', props: {'source': {'kind': 'products', 'query': {}}}),
      ]);
      expect(cat.batches, isEmpty);
      expect(find.byType(CategoryTile), findsNothing);
      expect(t.takeException(), isNull);
    });

    testWidgets('the screen prefetch and the block share ONE request (same key)', (t) async {
      final cat = FakeCatalog(items: {'terms': sample()});
      await bootApp(t, {
        'home': screenJson('home', [groups(props: {'childLimit': 4})]),
      }, catalog: cat);
      expect(cat.batches.length, 1);
      expect(cat.batches.single.length, 1);
      expect(requestQuery(cat), containsPair('withChildren', true));
      expect(requestQuery(cat), containsPair('childLimit', 4));
      expect(find.text('Dairy'), findsOneWidget);
      expect(find.text('Milk'), findsOneWidget);
    });
  });

  group('category.groups', () {
    testWidgets('a section per category with its heading and tiles; sections without children are hidden', (t) async {
      await pumpCats(t, [groups()], terms: [
        ...sample(),
        parent(40, 'Frozen'), // no children key at all (old server)
        parent(50, 'Empty', children: []),
        parent(60, 'Weird', children: 'oops'),
        parent(70, 'Mixed', children: [
          {'id': 0, 'name': 'No id'},
          'str',
          7,
          {'id': 5, 'name': ''},
          {'id': 6, 'name': '   '},
          kid(71, 'Ice cream'),
        ]),
      ]);
      for (final h in ['Dairy', 'Bakery', 'Pantry', 'Mixed']) {
        expect(find.text(h), findsOneWidget, reason: h);
      }
      for (final h in ['Frozen', 'Empty', 'Weird']) {
        expect(find.text(h), findsNothing, reason: h);
      }
      expect(find.byType(CategoryTile), findsNWidgets(3 + 2 + 1 + 1));
      expect(find.text('Ice cream'), findsOneWidget);
      expect(find.text('No id'), findsNothing);
      expect(t.takeException(), isNull);
    });

    testWidgets('hideEmptyGroups: false keeps the heading and shows an empty line', (t) async {
      await pumpCats(t, [groups(props: {'hideEmptyGroups': false})], terms: [...sample(), parent(40, 'Frozen'), parent(50, 'Empty', children: [])]);
      expect(find.text('Frozen'), findsOneWidget);
      expect(find.text('Empty'), findsOneWidget);
      expect(find.text('Nothing here yet'), findsNWidgets(2));
    });

    testWidgets('an old server (no `children` anywhere): everything hidden by default, empty lines when asked', (t) async {
      final old = [parent(10, 'Dairy', children: null), parent(20, 'Bakery', children: null)];
      await pumpCats(t, [groups()], terms: old);
      expect(find.byType(CategoryTile), findsNothing);
      expect(find.text('Dairy'), findsNothing);
      expect(find.byType(ListContentReporter), findsOneWidget, reason: 'a section around it can hide itself');
      expect(t.takeException(), isNull);
      await pumpCats(t, [groups(props: {'hideEmptyGroups': false})], terms: old);
      expect(find.text('Dairy'), findsOneWidget);
      expect(find.text('Nothing here yet'), findsNWidgets(2));
    });

    testWidgets('childLimit trims the tiles of a section (also when the server sends more)', (t) async {
      await pumpCats(t, [groups(props: {'childLimit': 2})], terms: [
        parent(10, 'Dairy', children: [for (var i = 1; i <= 6; i++) kid(10 + i, 'K$i')]),
      ]);
      expect(find.byType(CategoryTile), findsNWidgets(2));
      expect(find.text('K1'), findsOneWidget);
      expect(find.text('K3'), findsNothing);
      await pumpCats(t, [groups(props: {'source': source({'childLimit': 3})})], terms: [
        parent(10, 'Dairy', children: [for (var i = 1; i <= 6; i++) kid(10 + i, 'K$i')]),
      ]);
      expect(find.byType(CategoryTile), findsNWidgets(3));
    });

    testWidgets('columns are clamped to 3..5 (default 4), a numeric string counts', (t) async {
      final many = [parent(10, 'Dairy', children: [for (var i = 1; i <= 12; i++) kid(10 + i, 'K$i')])];
      for (final (value, expected) in <(Object?, int)>[(null, 4), (3, 3), (5, 5), (9, 5), (1, 3), (0, 3), (-2, 3), ('4', 4), ('x', 4), (4.6, 5)]) {
        await pumpCats(t, [groups(props: {'columns': ?value})], terms: many);
        expect(perRow(t), expected, reason: 'columns: $value');
      }
    });

    testWidgets('gap and rowGap (clamped 0..48) space the tiles', (t) async {
      final names = [parent(10, 'Dairy', children: [for (var i = 1; i <= 8; i++) kid(10 + i, 'K$i')])];
      for (final (gap, rowGap, ge, re) in <(num, num, double, double)>[(12, 12, 12, 12), (20, 4, 20, 4), (99, 99, 48, 48), (-5, 0, 0, 0)]) {
        await pumpCats(t, [groups(props: {'gap': gap, 'rowGap': rowGap})], terms: names);
        final a = rectOf(t, tile('K1')), b = rectOf(t, tile('K2'));
        expect(b.left - a.right, closeTo(ge, 0.01), reason: 'gap $gap');
        final next = rectOf(t, tile('K5'));
        expect(next.top - a.bottom, closeTo(re, 0.01), reason: 'rowGap $rowGap');
      }
    });

    testWidgets('tile shapes: rounded (radius 16, clamped 0..48), circle, square; unknown falls back to rounded; the image area is 1:1', (t) async {
      Finder inTile(Finder f) => find.descendant(of: tile('Milk'), matching: f);
      await pumpCats(t, [groups()]);
      expect(t.widget<ClipRRect>(inTile(find.byType(ClipRRect)).first).borderRadius, BorderRadius.circular(16));
      final area = t.getSize(inTile(find.byType(AspectRatio)).first);
      expect(area.width, area.height);
      for (final (radius, expected) in <(num, double)>[(30, 30), (99, 48), (-4, 0)]) {
        await pumpCats(t, [groups(props: {'tileRadius': radius})]);
        expect(t.widget<ClipRRect>(inTile(find.byType(ClipRRect)).first).borderRadius, BorderRadius.circular(expected), reason: 'tileRadius $radius');
      }
      await pumpCats(t, [groups(props: {'tileShape': 'circle'})]);
      expect(inTile(find.byType(ClipOval)), findsOneWidget);
      expect(inTile(find.byType(ClipRRect)), findsNothing);
      await pumpCats(t, [groups(props: {'tileShape': 'square'})]);
      expect(inTile(find.byType(ClipOval)), findsNothing);
      expect(inTile(find.byType(ClipRRect)), findsNothing);
      await pumpCats(t, [groups(props: {'tileShape': 'hexagon'})]);
      expect(t.widget<ClipRRect>(inTile(find.byType(ClipRRect)).first).borderRadius, BorderRadius.circular(16));
    });

    testWidgets('tile background: the theme surface-alt (light and dark) or tileBackground; imageFit / imagePadding', (t) async {
      Finder fill(Color c) => find.descendant(of: tile('Milk'), matching: find.byWidgetPredicate((w) => hasFill(w, c)));
      await pumpCats(t, [groups()]);
      expect(fill(_light.surfaceAlt), findsOneWidget);
      await pumpCats(t, [groups()], dark: true);
      expect(fill(_dark.surfaceAlt), findsOneWidget);
      await pumpCats(t, [groups(props: {'tileBackground': '#FFF1C9'})]);
      expect(fill(const Color(0xFFFFF1C9)), findsOneWidget);
      // contain + padding 8 by default; cover + padding clamped
      CachedNetworkImage img() => t.widget<CachedNetworkImage>(find.descendant(of: tile('Milk'), matching: find.byType(CachedNetworkImage)));
      Padding pad() => t.widget<Padding>(find.descendant(of: tile('Milk'), matching: find.byWidgetPredicate((w) => w is Padding && w.child is ExcludeSemantics)));
      await pumpCats(t, [groups()]);
      expect(img().fit, BoxFit.contain);
      expect(pad().padding, const EdgeInsets.all(8));
      await pumpCats(t, [groups(props: {'imageFit': 'cover', 'imagePadding': 99})]);
      expect(img().fit, BoxFit.cover);
      expect(pad().padding, const EdgeInsets.all(24));
      await pumpCats(t, [groups(props: {'imageFit': 'stretch', 'imagePadding': -1})]);
      expect(img().fit, BoxFit.contain);
      expect(pad().padding, EdgeInsets.zero);
    });

    testWidgets('a category without an image: first letter (title, text colour at 70 %), or the category icon at 40 % of the tile', (t) async {
      await pumpCats(t, [groups()]);
      final inTile = find.descendant(of: tile('Butter'), matching: find.byType(Text));
      final letter = t.widget<Text>(inTile.first);
      expect(letter.data, 'B');
      expect(letter.style!.fontSize, 18);
      expect(letter.style!.color!.a, closeTo(0.7, 0.01));
      expect(find.descendant(of: tile('Butter'), matching: find.byType(CachedNetworkImage)), findsNothing);
      expect(find.descendant(of: tile('Milk'), matching: find.byType(CachedNetworkImage)), findsOneWidget);
      await pumpCats(t, [groups(props: {'placeholder': 'icon'})]);
      expect(find.descendant(of: tile('Butter'), matching: find.byIcon(Icons.category)), findsOneWidget);
      final frac = find.descendant(of: tile('Butter'), matching: find.byType(FractionallySizedBox));
      final aspect = find.descendant(of: tile('Butter'), matching: find.byType(AspectRatio)).first;
      expect(t.getSize(frac).width / t.getSize(aspect).width, closeTo(0.4, 0.001));
      await pumpCats(t, [groups(props: {'placeholder': 'icon'})], iconSet: 'fluent');
      expect(t.widget<Icon>(find.descendant(of: tile('Butter'), matching: find.byType(Icon))).icon, iconOf('category', iconSet: 'fluent'));
      await pumpCats(t, [groups(props: {'placeholder': 'sparkle'})]);
      expect(t.widget<Text>(find.descendant(of: tile('Butter'), matching: find.byType(Text)).first).data, 'B', reason: 'unknown value = initial');
    });

    testWidgets('the placeholder letter is the first character (emoji and Arabic included), uppercased', (t) async {
      await pumpCats(t, [groups()], terms: [
        parent(10, 'Dairy', children: [kid(11, 'apples', image: false), kid(12, '🍎 Fruits', image: false), kid(13, 'خضروات', image: false)]),
      ]);
      String letter(String name) => t.widget<Text>(find.descendant(of: tile(name), matching: find.byType(Text)).first).data!;
      expect(letter('apples'), 'A');
      expect(letter('🍎 Fruits'), '🍎');
      expect(letter('خضروات'), 'خ');
    });

    testWidgets('a broken image falls back to the placeholder', (t) async {
      await pumpCats(t, [groups()]);
      final img = t.widget<CachedNetworkImage>(find.descendant(of: tile('Milk'), matching: find.byType(CachedNetworkImage)));
      final holder = Builder(builder: (c) => img.errorWidget!(c, img.imageUrl, Exception('404')));
      await t.pumpWidget(MaterialApp(theme: ThemeData(extensions: [TokenExtension(_light)]), home: Scaffold(body: SizedBox(width: 100, height: 100, child: holder))));
      expect(find.byType(Text), findsOneWidget, reason: 'the letter of the category');
    });

    testWidgets('labels: 1..3 lines (default 2) with ellipsis, centred or start-aligned', (t) async {
      const long = 'A very long category name that needs a lot of room to be shown in full';
      final terms = [parent(10, 'Dairy', children: [kid(11, long), kid(12, 'Eggs')])];
      Text label() => t.widget<Text>(find.descendant(of: tile(long), matching: find.byType(Text)).last);
      await pumpCats(t, [groups()], terms: terms);
      expect(label().maxLines, 2);
      expect(label().overflow, TextOverflow.ellipsis);
      expect(label().textAlign, TextAlign.center);
      final h2 = t.getSize(tile(long)).height;
      await pumpCats(t, [groups(props: {'labelLines': 1, 'labelAlign': 'start'})], terms: terms);
      expect(label().maxLines, 1);
      expect(label().textAlign, TextAlign.start);
      expect(t.getSize(tile(long)).height, lessThan(h2));
      await pumpCats(t, [groups(props: {'labelLines': 3})], terms: terms);
      expect(label().maxLines, 3);
      expect(t.getSize(tile(long)).height, greaterThan(h2));
      for (final (v, expected) in <(Object?, int)>[(0, 1), (9, 3), ('x', 2)]) {
        await pumpCats(t, [groups(props: {'labelLines': v})], terms: terms);
        expect(label().maxLines, expected, reason: 'labelLines $v');
      }
      await pumpCats(t, [groups(props: {'labelAlign': 'end'})], terms: terms);
      expect(label().textAlign, TextAlign.center, reason: 'unknown value = center');
    });

    testWidgets('section heading styles: headline (default) / title / subtitle (the theme text styles)', (t) async {
      double size(String h) => t.widget<Text>(find.text(h)).style!.fontSize!;
      await pumpCats(t, [groups()]);
      expect(size('Dairy'), _light.text('headline').fontSize);
      for (final (v, variant) in <(String, String)>[('title', 'title'), ('subtitle', 'subtitle'), ('headline', 'headline'), ('banner', 'headline'), ('', 'headline')]) {
        await pumpCats(t, [groups(props: {'sectionTitle': v})]);
        expect(size('Dairy'), _light.text(variant).fontSize, reason: 'sectionTitle "$v"');
      }
      expect(_light.text('title').fontSize, isNot(_light.text('headline').fontSize), reason: 'the test theme tells title from headline');
      await pumpCats(t, [groups(props: {'sectionTitle': 'title'})]);
      expect(size('Dairy'), 18);
    });

    testWidgets('See all: off by default, opens the section category, custom / localized label', (t) async {
      var (nav, _) = await pumpCats(t, [groups()]);
      expect(find.text('See all'), findsNothing);
      (nav, _) = await pumpCats(t, [groups(props: {'showViewAll': true})]);
      expect(find.text('See all'), findsNWidgets(3));
      await t.tap(find.text('See all').at(1));
      expect(nav.calls, ['category 20']);
      await pumpCats(t, [groups(props: {'showViewAll': true, 'viewAllLabel': 'More'})]);
      expect(find.text('More'), findsNWidgets(3));
      await pumpCats(t, [groups(props: {'showViewAll': true, 'viewAllLabel': {'en': 'More', 'ar': 'المزيد'}})]);
      expect(find.text('More'), findsNWidgets(3));
      await pumpCats(t, [groups(props: {'showViewAll': true})], locale: const Locale('ar'));
      expect(find.text('عرض الكل'), findsNWidgets(3), reason: 'no designer label: the app string');
      await pumpCats(t, [groups(props: {'showViewAll': true, 'viewAllLabel': ''})]);
      expect(find.text('See all'), findsNWidgets(3), reason: 'empty label = the app string');
    });

    testWidgets('includeParentTile: a first tile "All <name>" with the parent image opens the parent', (t) async {
      var (nav, _) = await pumpCats(t, [groups()]);
      expect(find.text('All Dairy'), findsNothing);
      (nav, _) = await pumpCats(t, [groups(props: {'includeParentTile': true})]);
      expect(find.text('All Dairy'), findsOneWidget);
      expect(find.byType(CategoryTile), findsNWidgets(3 + 1 + 2 + 1 + 1 + 1));
      final all = rectOf(t, tile('All Dairy')), first = rectOf(t, tile('Milk'));
      expect(all.left, lessThan(first.left));
      expect(all.top, first.top);
      expect(find.descendant(of: tile('All Dairy'), matching: find.byType(CachedNetworkImage)), findsOneWidget);
      await t.tap(find.text('All Dairy'));
      expect(nav.calls, ['category 10']);
      await pumpCats(t, [groups(props: {'includeParentTile': true})], locale: const Locale('ar'));
      expect(find.text('كل Dairy'), findsOneWidget);
    });

    testWidgets('the All tile of a category without an image shows the letter of the category name, not "A"', (t) async {
      await pumpCats(t, [groups(props: {'includeParentTile': true})], terms: [parent(10, 'Dairy', image: false, children: [kid(11, 'Milk')])]);
      expect(t.widget<Text>(find.descendant(of: tile('All Dairy'), matching: find.byType(Text)).first).data, 'D');
    });

    testWidgets('tapping a tile opens its category (analytics tap, double taps are debounced)', (t) async {
      final (nav, _) = await pumpCats(t, [groups()]);
      await t.tap(find.text('Milk'));
      await t.tap(find.text('Milk'));
      expect(nav.calls, ['category 11'], reason: 'the second tap within the debounce window is ignored');
      ActionGuard.reset();
      await t.tap(find.text('Bread'));
      expect(nav.calls.last, 'category 21');
    });

    testWidgets('custom `item` slot: a template with the category in scope replaces the tile; tap opens the category', (t) async {
      final (nav, _) = await pumpCats(t, [
        groups(item: [
          {
            'id': 'tpl',
            'type': 'column',
            'children': [text('t1', '{{item.name}} ({{item.count}})')],
          },
        ]),
      ]);
      expect(find.byType(CategoryTile), findsNothing);
      expect(find.text('Milk (3)'), findsOneWidget);
      expect(find.text('Cakes (3)'), findsOneWidget);
      await t.tap(find.text('Bread (3)'));
      expect(nav.calls, ['category 21']);
      // category.tile inside the template uses the same scope
      await pumpCats(t, [
        groups(item: [
          {'id': 'ct', 'type': 'category.tile', 'props': {'variant': 'chip'}},
        ]),
      ]);
      expect(find.text('Milk'), findsOneWidget);
      expect(find.byType(CategoryTile), findsNothing);
      // a template without a visible node falls back to the built-in tile
      await pumpCats(t, [
        groups(item: [
          {'id': 'hidden', 'type': 'text', 'props': {'text': 'x'}, 'visible': {'var': 'vars.never', 'op': 'eq', 'value': true}},
        ]),
      ]);
      expect(find.byType(CategoryTile), findsNWidgets(3 + 2 + 1));
    });

    testWidgets('loading: skeletons, then the sections; a failed request shows a retry row', (t) async {
      final cat = FakeCatalog(items: {'terms': sample()});
      cat.gate = Completer<void>();
      await pumpCats(t, [groups()], catalog: cat, settle: false);
      await t.pump();
      expect(find.byType(Skeleton), findsWidgets);
      expect(find.byType(CategoryTile), findsNothing);
      cat.gate!.complete();
      await t.pumpAndSettle();
      expect(find.byType(Skeleton), findsNothing);
      expect(find.byType(CategoryTile), findsNWidgets(6));
      await pumpCats(t, [groups()], catalog: FakeCatalog(fail: true));
      expect(find.byType(DataErrorRow), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
    });

    testWidgets('RTL: headings and the first tile start at the right edge; dark mode and text scale 1.5 do not overflow', (t) async {
      await pumpCats(t, [groups(props: {'showViewAll': true})], rtl: true);
      expect(t.getTopRight(find.text('Dairy')).dx, closeTo(390, 0.01));
      expect(rectOf(t, tile('Milk')).right, closeTo(390, 0.01));
      expect(rectOf(t, tile('Eggs')).right, lessThan(rectOf(t, tile('Milk')).left + 0.01));
      expect(t.getTopLeft(find.text('See all').first).dx, lessThan(100));
      expect(t.takeException(), isNull);
      const long = 'Cream & Whitener Products for Tea and Coffee, Chilled and Fresh';
      final terms = [
        parent(10, 'Dairy, Bread, Eggs and everything else you need at home', children: [kid(11, long), kid(12, 'Eggs'), kid(13, 'Butter', image: false), kid(14, 'Paneer & Tofu')]),
      ];
      for (final dark in [false, true]) {
        for (final rtl in [false, true]) {
          await pumpCats(t, [groups(props: {'showViewAll': true, 'includeParentTile': true, 'labelLines': 3, 'columns': 3})], terms: terms, textScale: 1.5, size: const Size(320, 700), dark: dark, rtl: rtl);
          expect(t.takeException(), isNull, reason: 'dark=$dark rtl=$rtl');
          expect(find.byType(CategoryTile), findsNWidgets(5));
        }
      }
    });

    testWidgets('bad prop values never throw', (t) async {
      await pumpCats(t, [
        groups(props: {
          'columns': 'many',
          'gap': {'x': 1},
          'rowGap': null,
          'tileShape': 3,
          'tileBackground': 'not-a-colour',
          'tileRadius': 'big',
          'imageFit': [],
          'imagePadding': true,
          'labelLines': {},
          'labelAlign': 7,
          'sectionTitle': null,
          'showViewAll': 'yes',
          'viewAllLabel': 12,
          'includeParentTile': 'true',
          'placeholder': false,
          'childLimit': 'lots',
          'hideEmptyGroups': 'nope',
        }),
      ]);
      expect(t.takeException(), isNull);
      expect(find.text('Dairy'), findsOneWidget);
    });
  });

  group('category.panes', () {
    JsonMap row(String label, {Object? action}) => {'id': label, 'label': label, 'icon': 'bolt', 'action': ?action};

    Finder railRow(String label) => find.widgetWithText(CategoryRailRow, label);
    CategoryRailRow rowWidget(WidgetTester t, String label) => t.widget<CategoryRailRow>(railRow(label));
    Finder paneTile(String label) => tile(label);
    Finder bar(Color c) => find.byWidgetPredicate((w) => w is DecoratedBox && w.decoration is BoxDecoration && (w.decoration as BoxDecoration).color == c && (w.decoration as BoxDecoration).borderRadius is BorderRadiusDirectional);

    testWidgets('the request asks for the children; the first category is selected: bold row with an accent bar, its heading and tiles', (t) async {
      final (_, cat) = await pumpCats(t, [panes(props: {'source': source({'childLimit': 24, 'limit': 20})})], fixed: true);
      expect(requestQuery(cat), containsPair('withChildren', true));
      expect(requestQuery(cat), containsPair('childLimit', 24));
      expect(rowWidget(t, 'Dairy').selected, isTrue);
      expect(rowWidget(t, 'Bakery').selected, isFalse);
      expect(find.text('Dairy'), findsNWidgets(2), reason: 'rail row + pane heading');
      expect(t.widget<Text>(find.descendant(of: railRow('Dairy'), matching: find.byType(Text))).style!.fontWeight, FontWeight.w700);
      expect(t.widget<Text>(find.descendant(of: railRow('Bakery'), matching: find.byType(Text))).style!.fontWeight, FontWeight.w500);
      expect(find.descendant(of: railRow('Dairy'), matching: bar(_light.primary)), findsOneWidget);
      expect(find.descendant(of: railRow('Bakery'), matching: bar(_light.primary)), findsNothing);
      for (final l in ['All Dairy', 'Milk', 'Eggs', 'Butter']) {
        expect(paneTile(l), findsOneWidget, reason: l);
      }
      expect(find.text('Bread'), findsNothing);
      // selected row background = the page colour
      expect(find.descendant(of: railRow('Dairy'), matching: find.byWidgetPredicate((w) => hasFill(w, _light.background))), findsOneWidget);
    });

    testWidgets('tapping a row selects it: 160 ms cross-fade of the pane, the other row is released', (t) async {
      await pumpCats(t, [panes()], fixed: true);
      await t.tap(railRow('Bakery'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 60));
      expect(paneTile('Milk'), findsOneWidget, reason: 'the old pane is still fading out');
      expect(paneTile('Bread'), findsOneWidget);
      double fade(Finder f) => [for (final e in find.ancestor(of: f, matching: find.byType(FadeTransition)).evaluate()) (e.widget as FadeTransition).opacity.value].reduce((a, b) => a < b ? a : b);
      expect(fade(paneTile('Milk')), allOf(greaterThan(0), lessThan(1)), reason: 'fading out');
      expect(fade(paneTile('Bread')), allOf(greaterThan(0), lessThan(1)), reason: 'fading in');
      await t.pumpAndSettle();
      expect(paneTile('Milk'), findsNothing);
      expect(paneTile('Bread'), findsOneWidget);
      expect(rowWidget(t, 'Bakery').selected, isTrue);
      expect(rowWidget(t, 'Dairy').selected, isFalse);
      expect(find.text('Bakery'), findsNWidgets(2));
    });

    testWidgets('a tile, and the All tile, open their category', (t) async {
      final (nav, _) = await pumpCats(t, [panes()], fixed: true);
      await t.tap(find.text('Milk'));
      expect(nav.calls, ['category 11']);
      ActionGuard.reset();
      await t.tap(find.text('All Dairy'));
      expect(nav.calls.last, 'category 10');
    });

    testWidgets('the selection survives a rebuild of the block', (t) async {
      await pumpCats(t, [panes()], fixed: true);
      await t.tap(railRow('Pantry'));
      await t.pumpAndSettle();
      expect(rowWidget(t, 'Pantry').selected, isTrue);
      // same nodes again: new runtime / data, the same element -> the State keeps the selection
      await pumpNodes(t, [panes()], catalog: FakeCatalog(items: {'terms': sample()}), fixed: true, overrides: [screenNavigatorProvider.overrideWithValue(FakeNav()), analyticsProvider.overrideWithValue(FakeAnalytics())]);
      await t.pumpAndSettle();
      expect(rowWidget(t, 'Pantry').selected, isTrue);
      expect(paneTile('Oil'), findsOneWidget);
    });

    testWidgets('the selection is kept in the page storage: it survives the block being disposed (tabs), and the rail shows the row', (t) async {
      final many = [for (var i = 0; i < 30; i++) parent(100 + i, 'Cat $i', children: [kid(1000 + i, 'Kid $i')])];
      await pumpCats(t, [
        {
          'id': 'tabs',
          'type': 'tabs',
          'children': [
            {'id': 'a', 'type': 'tab.panel', 'props': {'label': 'Browse'}, 'children': [panes(style: {'height': 400})]},
            {'id': 'b', 'type': 'tab.panel', 'props': {'label': 'Other'}, 'children': [text('o', 'Other panel')]},
          ],
        },
      ], terms: many);
      final railTop = t.getTopLeft(find.byType(SingleChildScrollView).at(1)).dy;
      // select a row far down the rail (scroll to it first)
      await t.drag(find.byType(SingleChildScrollView).at(1), const Offset(0, -1800));
      await t.pumpAndSettle();
      await t.tap(find.text('Cat 25'));
      await t.pumpAndSettle();
      expect(rowWidget(t, 'Cat 25').selected, isTrue);
      await t.tap(find.text('Other'));
      await t.pumpAndSettle();
      expect(find.text('Other panel'), findsOneWidget);
      expect(find.byType(CategoryRailRow), findsNothing, reason: 'the pane block was disposed');
      await t.tap(find.text('Browse'));
      await t.pumpAndSettle();
      expect(rowWidget(t, 'Cat 25').selected, isTrue, reason: 'restored from the page storage');
      expect(paneTile('Kid 25'), findsOneWidget);
      final r = rectOf(t, railRow('Cat 25'));
      expect(r.top, greaterThanOrEqualTo(railTop - 0.01), reason: 'the rail scrolled the selected row into view');
      expect(r.bottom, lessThanOrEqualTo(railTop + 400 + 0.01));
    });

    testWidgets('the rail scrolls the selected row into view (a partly hidden row is revealed), without moving the pane or the page', (t) async {
      final many = [for (var i = 0; i < 30; i++) parent(100 + i, 'Cat $i', children: [for (var j = 0; j < 30; j++) kid(1000 + i * 40 + j, 'Kid $i-$j')])];
      await pumpCats(t, [panes()], terms: many, fixed: true, size: const Size(390, 860));
      final rail = t.state<ScrollableState>(find.byType(Scrollable).at(0));
      final pane = t.state<ScrollableState>(find.byType(Scrollable).at(1));
      final railBox = t.getRect(find.byType(SingleChildScrollView).first);
      // a row cut by the bottom edge of the rail
      Rect? cut;
      String? cutLabel;
      for (var i = 0; i < 30; i++) {
        final r = rectOf(t, railRow('Cat $i'));
        if (r.bottom > railBox.bottom && r.top < railBox.bottom - 12) {
          cut = r;
          cutLabel = 'Cat $i';
          break;
        }
      }
      expect(cut, isNotNull);
      await t.tapAt(Offset(cut!.center.dx, cut.top + 4));
      await t.pumpAndSettle();
      expect(rowWidget(t, cutLabel!).selected, isTrue);
      final after = rectOf(t, railRow(cutLabel));
      expect(after.bottom, lessThanOrEqualTo(railBox.bottom + 0.01));
      expect(after.top, greaterThanOrEqualTo(railBox.top - 0.01));
      expect(rail.position.pixels, greaterThan(0));
      expect(pane.position.pixels, 0);

      // independent scrolling: the pane scrolls on its own
      final railBefore = rail.position.pixels;
      await t.drag(find.text('${cutLabel.replaceFirst('Cat', 'Kid')}-0').first, const Offset(0, -300));
      await t.pumpAndSettle();
      expect(pane.position.pixels, greaterThan(0));
      expect(rail.position.pixels, railBefore);
      // and the rail on its own
      final paneBefore = pane.position.pixels;
      await t.drag(find.byType(SingleChildScrollView).first, const Offset(0, 3000));
      await t.pumpAndSettle();
      expect(rail.position.pixels, 0);
      expect(pane.position.pixels, paneBefore);
      // selecting another category starts the new pane at the top
      expect(pane.position.pixels, greaterThan(0));
      await t.tap(railRow('Cat 0'));
      await t.pumpAndSettle();
      expect(pane.position.pixels, 0);
      expect(t.takeException(), isNull);
    });

    testWidgets('extra rows: at the start (default) or the end, they run their action and never select', (t) async {
      final extras = [
        row('Deals', action: {'type': 'openCategory', 'id': 99}),
        row('Featured', action: {'type': 'openProduct', 'id': 7}),
      ];
      var (nav, _) = await pumpCats(t, [panes(props: {'extraEntries': extras})], fixed: true);
      expect(t.getTopLeft(railRow('Deals')).dy, lessThan(t.getTopLeft(railRow('Featured')).dy));
      expect(t.getTopLeft(railRow('Featured')).dy, lessThan(t.getTopLeft(railRow('Dairy')).dy));
      await t.tap(railRow('Deals'));
      await t.pumpAndSettle();
      expect(nav.calls, ['category 99']);
      expect(rowWidget(t, 'Dairy').selected, isTrue, reason: 'the extra row did not take the selection');
      expect(rowWidget(t, 'Deals').selected, isFalse);
      expect(find.byIcon(Icons.bolt), findsNWidgets(2));
      ActionGuard.reset();
      await t.tap(railRow('Featured'));
      expect(nav.calls.last, 'product 7');
      (nav, _) = await pumpCats(t, [panes(props: {'extraEntries': extras, 'extraPosition': 'end'})], fixed: true);
      expect(t.getTopLeft(railRow('Pantry')).dy, lessThan(t.getTopLeft(railRow('Deals')).dy));
      expect(t.getTopLeft(railRow('Deals')).dy, lessThan(t.getTopLeft(railRow('Featured')).dy));
      await pumpCats(t, [panes(props: {'extraEntries': extras, 'extraPosition': 'middle'})], fixed: true);
      expect(t.getTopLeft(railRow('Deals')).dy, lessThan(t.getTopLeft(railRow('Dairy')).dy), reason: 'unknown position = start');
    });

    testWidgets('extra rows: at most 4, malformed entries are skipped, an entry without an action does nothing', (t) async {
      final (nav, _) = await pumpCats(t, [
        panes(props: {
          'extraEntries': [
            row('One', action: {'type': 'openCategory', 'id': 1}),
            'oops',
            7,
            {'id': 'empty'},
            {'id': 'icon-only', 'icon': 'star'},
            row('Two'),
            row('Three'),
            row('Four'),
            row('Five'),
          ],
        }),
      ], fixed: true);
      for (final l in ['One', 'Two', 'Three']) {
        expect(railRow(l), findsOneWidget, reason: l);
      }
      expect(railRow('Four'), findsNothing, reason: 'valid entries: One, icon-only, Two, Three; at most 4');
      expect(railRow('Five'), findsNothing);
      expect(find.byIcon(Icons.star), findsOneWidget);
      await t.tap(railRow('Two'));
      await t.pumpAndSettle();
      expect(nav.calls, isEmpty);
      expect(t.takeException(), isNull);
    });

    testWidgets('initial: none shows only the top slot until a row is tapped', (t) async {
      await pumpCats(t, [panes(props: {'initial': 'none'}, top: [text('banner', 'BANNER')])], fixed: true);
      expect(find.text('BANNER'), findsOneWidget);
      expect(find.byType(CategoryTile), findsNothing);
      expect(rowWidget(t, 'Dairy').selected, isFalse);
      expect(find.text('Dairy'), findsOneWidget, reason: 'the rail row only: no heading');
      await t.tap(railRow('Bakery'));
      await t.pumpAndSettle();
      expect(find.text('Bakery'), findsNWidgets(2));
      expect(paneTile('Bread'), findsOneWidget);
      expect(find.text('BANNER'), findsOneWidget);
      await pumpCats(t, [panes(props: {'initial': 'sometimes'})], fixed: true);
      expect(rowWidget(t, 'Dairy').selected, isTrue, reason: 'unknown value = first');
    });

    testWidgets('top slot: above the heading, the same for every category, scrolls with the pane', (t) async {
      await pumpCats(t, [panes(top: [text('banner', 'BANNER')])], fixed: true);
      expect(t.getTopLeft(find.text('BANNER')).dy, lessThan(t.getTopLeft(find.text('Dairy').last).dy));
      expect(t.getTopLeft(find.text('BANNER')).dx, greaterThan(rectOf(t, railRow('Dairy')).right - 1), reason: 'in the pane, beside the rail');
      await t.tap(railRow('Bakery'));
      await t.pumpAndSettle();
      expect(find.text('BANNER'), findsOneWidget);
      expect(t.getTopLeft(find.text('BANNER')).dy, lessThan(t.getTopLeft(find.text('Bakery').last).dy));
    });

    testWidgets('a category without children: only the All tile, or the empty line when showAllTile is off', (t) async {
      final terms = [parent(10, 'Dairy', children: [kid(11, 'Milk')]), parent(40, 'Frozen'), parent(50, 'Empty', children: [])];
      await pumpCats(t, [panes()], terms: terms, fixed: true);
      await t.tap(railRow('Frozen'));
      await t.pumpAndSettle();
      expect(find.byType(CategoryTile), findsOneWidget);
      expect(paneTile('All Frozen'), findsOneWidget);
      await t.tap(railRow('Empty'));
      await t.pumpAndSettle();
      expect(paneTile('All Empty'), findsOneWidget);
      await pumpCats(t, [panes(props: {'showAllTile': false})], terms: terms, fixed: true);
      expect(paneTile('All Dairy'), findsNothing);
      expect(paneTile('Milk'), findsOneWidget);
      await t.tap(railRow('Frozen'));
      await t.pumpAndSettle();
      expect(find.byType(CategoryTile), findsNothing);
      expect(find.text('Nothing here yet'), findsOneWidget);
      expect(find.text('Frozen'), findsNWidgets(2), reason: 'the heading stays');
    });

    testWidgets('an old server (no `children`): the rail works, every pane shows only the All tile', (t) async {
      await pumpCats(t, [panes()], terms: [parent(10, 'Dairy', children: null), parent(20, 'Bakery', children: null)], fixed: true);
      expect(railRow('Dairy'), findsOneWidget);
      expect(railRow('Bakery'), findsOneWidget);
      expect(find.byType(CategoryTile), findsOneWidget);
      expect(paneTile('All Dairy'), findsOneWidget);
      await t.tap(railRow('Bakery'));
      await t.pumpAndSettle();
      expect(find.byType(CategoryTile), findsOneWidget);
      expect(paneTile('All Bakery'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('malformed categories are skipped; no categories at all renders nothing', (t) async {
      await pumpCats(t, [panes()], terms: [
        {'id': 0, 'name': 'No id'},
        {'id': 3, 'name': ''},
        parent(10, 'Dairy', children: [kid(11, 'Milk')]),
      ], fixed: true);
      expect(find.byType(CategoryRailRow), findsOneWidget);
      await pumpCats(t, [panes()], terms: [], fixed: true);
      expect(find.byType(CategoryRailRow), findsNothing);
      expect(find.byType(ListContentReporter), findsOneWidget);
      await pumpCats(t, [panes(props: {'extraEntries': [row('Deals')]})], terms: [], fixed: true);
      expect(railRow('Deals'), findsOneWidget, reason: 'extra rows alone still render');
      expect(t.takeException(), isNull);
    });

    testWidgets('heading: the category name, or fixed text (designer text, else the localized default)', (t) async {
      await pumpCats(t, [panes(props: {'headingFrom': 'fixed', 'headingText': 'Picks for you'})], fixed: true);
      expect(find.text('Picks for you'), findsOneWidget);
      expect(find.text('Dairy'), findsOneWidget, reason: 'the rail row only');
      await pumpCats(t, [panes(props: {'headingFrom': 'fixed'})], fixed: true);
      expect(find.text('Recommendations'), findsOneWidget);
      await pumpCats(t, [panes(props: {'headingFrom': 'fixed'})], locale: const Locale('ar'), fixed: true);
      expect(find.text('مقترحات لك'), findsOneWidget);
      await pumpCats(t, [panes(props: {'headingFrom': 'weird'})], fixed: true);
      expect(find.text('Dairy'), findsNWidgets(2));
    });

    testWidgets('rail styles: bar (accent bar + bold), pill (tinted pill, accent text), fill (full accent row); unknown = bar', (t) async {
      final accent = _light.primary;
      await pumpCats(t, [panes(props: {'railStyle': 'pill'})], fixed: true);
      expect(find.descendant(of: railRow('Dairy'), matching: bar(accent)), findsNothing);
      final pill = find.descendant(of: railRow('Dairy'), matching: find.byWidgetPredicate((w) => w is Container && w.decoration is BoxDecoration && (w.decoration as BoxDecoration).borderRadius == BorderRadius.circular(22)));
      expect(pill, findsOneWidget);
      expect(((t.widget<Container>(pill).decoration as BoxDecoration).color)!.a, closeTo(0.14, 0.01));
      expect(t.widget<Text>(find.descendant(of: railRow('Dairy'), matching: find.byType(Text))).style!.color, accent);
      expect(find.descendant(of: railRow('Bakery'), matching: find.byWidgetPredicate((w) => w is Container && w.decoration is BoxDecoration && (w.decoration as BoxDecoration).color != null)), findsNothing);
      await pumpCats(t, [panes(props: {'railStyle': 'fill'})], fixed: true);
      expect(find.descendant(of: railRow('Dairy'), matching: find.byWidgetPredicate((w) => hasFill(w, accent))), findsOneWidget);
      expect(t.widget<Text>(find.descendant(of: railRow('Dairy'), matching: find.byType(Text))).style!.color, onColor(accent));
      expect(find.descendant(of: railRow('Dairy'), matching: bar(accent)), findsNothing);
      await pumpCats(t, [panes(props: {'railStyle': 'stripes'})], fixed: true);
      expect(find.descendant(of: railRow('Dairy'), matching: bar(accent)), findsOneWidget);
    });

    testWidgets('rail colours: railBackground, selectedBackground, accent', (t) async {
      await pumpCats(t, [panes(props: {'railBackground': '#112233', 'selectedBackground': '#FFEEDD', 'accent': '#FF0000'})], fixed: true);
      expect(find.byWidgetPredicate((w) => w is ColoredBox && w.color == const Color(0xFF112233)), findsOneWidget);
      expect(find.descendant(of: railRow('Dairy'), matching: find.byWidgetPredicate((w) => hasFill(w, const Color(0xFFFFEEDD)))), findsOneWidget);
      expect(find.descendant(of: railRow('Dairy'), matching: bar(const Color(0xFFFF0000))), findsOneWidget);
      await pumpCats(t, [panes(props: {'railStyle': 'fill', 'selectedBackground': '#FFEEDD'})], fixed: true);
      expect(find.descendant(of: railRow('Dairy'), matching: find.byWidgetPredicate((w) => hasFill(w, const Color(0xFFFFEEDD)))), findsOneWidget);
      // the page colour of a screen with its own background
      await pumpCats(t, [panes()], fixed: true, dark: true);
      expect(find.descendant(of: railRow('Dairy'), matching: find.byWidgetPredicate((w) => hasFill(w, _dark.background))), findsOneWidget);
    });

    testWidgets('railWidth is clamped to 72..140 (default 96); railLabelLines 1..3', (t) async {
      for (final (v, expected) in <(Object?, double)>[(null, 96), (120, 120), (20, 72), (400, 140), ('x', 96)]) {
        await pumpCats(t, [panes(props: {'railWidth': ?v})], fixed: true);
        expect(t.getSize(railRow('Dairy')).width, expected, reason: 'railWidth $v');
      }
      const long = 'Dairy, Bread & Eggs and Everything Else in the Store Today';
      final terms = [parent(10, long, children: [kid(11, 'Milk')])];
      for (final (v, expected) in <(Object?, int)>[(null, 3), (1, 1), (9, 3), (0, 1)]) {
        await pumpCats(t, [panes(props: {'railLabelLines': ?v})], terms: terms, fixed: true);
        expect(t.widget<Text>(find.descendant(of: railRow(long), matching: find.byType(Text))).maxLines, expected, reason: 'railLabelLines $v');
      }
    });

    testWidgets('pane tiles: columns 2..4 (default 3), circle by default, cover without padding; shape / fit / labels / gap props', (t) async {
      final many = [parent(10, 'Dairy', children: [for (var i = 1; i <= 12; i++) kid(10 + i, 'K$i')])];
      for (final (v, expected) in <(Object?, int)>[(null, 3), (2, 2), (4, 4), (9, 4), (1, 2), ('3', 3)]) {
        await pumpCats(t, [panes(props: {'columns': ?v})], terms: many, fixed: true);
        expect(perRow(t), expected, reason: 'columns $v');
      }
      await pumpCats(t, [panes()], fixed: true);
      expect(find.descendant(of: paneTile('Milk'), matching: find.byType(ClipOval)), findsOneWidget);
      expect(t.widget<CachedNetworkImage>(find.descendant(of: paneTile('Milk'), matching: find.byType(CachedNetworkImage))).fit, BoxFit.cover);
      expect(t.widget<Text>(find.descendant(of: paneTile('Milk'), matching: find.byType(Text))).maxLines, 2);
      await pumpCats(t, [panes(props: {'tileShape': 'rounded', 'imageFit': 'contain', 'labelLines': 3, 'tileBackground': '#FFF1C9', 'gap': 20})], fixed: true);
      expect(find.descendant(of: paneTile('Milk'), matching: find.byType(ClipRRect)), findsOneWidget);
      expect(t.widget<CachedNetworkImage>(find.descendant(of: paneTile('Milk'), matching: find.byType(CachedNetworkImage))).fit, BoxFit.contain);
      expect(t.widget<Text>(find.descendant(of: paneTile('Milk'), matching: find.byType(Text))).maxLines, 3);
      expect(find.descendant(of: paneTile('Milk'), matching: find.byWidgetPredicate((w) => w is ColoredBox && w.color == const Color(0xFFFFF1C9))), findsOneWidget);
      expect(rectOf(t, paneTile('Eggs')).left - rectOf(t, paneTile('Milk')).right, closeTo(20, 0.01));
      await pumpCats(t, [panes(props: {'tileShape': 'square'})], fixed: true);
      expect(find.descendant(of: paneTile('Milk'), matching: find.byType(ClipOval)), findsNothing);
      expect(find.descendant(of: paneTile('Milk'), matching: find.byType(ClipRRect)), findsNothing);
    });

    testWidgets('pane placeholders: letter, and the first letter of the category name for the All tile', (t) async {
      await pumpCats(t, [panes()], terms: [parent(10, 'Dairy', image: false, children: [kid(11, 'Milk', image: false)])], fixed: true);
      expect(t.widget<Text>(find.descendant(of: paneTile('Milk'), matching: find.byType(Text)).first).data, 'M');
      expect(t.widget<Text>(find.descendant(of: paneTile('All Dairy'), matching: find.byType(Text)).first).data, 'D');
    });

    testWidgets('height: the whole body on a screen without scrolling', (t) async {
      await pumpCats(t, [panes()], fixed: true);
      expect(t.getSize(find.byKey(const ValueKey('panes-p'))).height, 844);
      await pumpCats(t, [panes()], fixed: true, size: const Size(390, 500));
      expect(t.getSize(find.byKey(const ValueKey('panes-p'))).height, 500);
      // an own height wins
      await pumpCats(t, [panes(style: {'height': 300})], fixed: true);
      expect(t.getSize(find.byKey(const ValueKey('panes-p'))).height, 300);
    });

    testWidgets('height: inside a scrolling screen max(520, 70 % of the viewport) unless style.height is set', (t) async {
      await pumpCats(t, [panes()]);
      expect(t.getSize(find.byKey(const ValueKey('panes-p'))).height, closeTo(844 * 0.7, 0.01));
      await pumpCats(t, [panes()], size: const Size(390, 600));
      expect(t.getSize(find.byKey(const ValueKey('panes-p'))).height, 520);
      await pumpCats(t, [panes(style: {'height': 333})]);
      expect(t.getSize(find.byKey(const ValueKey('panes-p'))).height, 333);
      expect(panesFallbackHeight(1000), 700);
      expect(panesFallbackHeight(400), 520);
    });

    testWidgets('a pane block below other body children of a fixed screen fills the rest; several blocks still render', (t) async {
      await pumpCats(t, [
        {'id': 'hdr', 'type': 'column', 'style': {'height': 100}, 'children': [text('h', 'Header')]},
        panes(),
      ], fixed: true);
      expect(t.getSize(find.byKey(const ValueKey('panes-p'))).height, 744);
      await pumpCats(t, [panes(id: 'p1'), panes(id: 'p2')], fixed: true);
      expect(find.byType(CategoryRailRow), findsNWidgets(6), reason: 'both render (at most one is supported per screen)');
    });

    testWidgets('loading: skeletons, then the browser; a failed request shows a retry row', (t) async {
      final cat = FakeCatalog(items: {'terms': sample()});
      cat.gate = Completer<void>();
      await pumpCats(t, [panes()], catalog: cat, fixed: true, settle: false);
      await t.pump();
      expect(find.byType(Skeleton), findsWidgets);
      expect(find.byType(CategoryRailRow), findsNothing);
      cat.gate!.complete();
      await t.pumpAndSettle();
      expect(find.byType(Skeleton), findsNothing);
      expect(find.byType(CategoryRailRow), findsNWidgets(3));
      await pumpCats(t, [panes()], catalog: FakeCatalog(fail: true), fixed: true);
      expect(find.byType(DataErrorRow), findsOneWidget);
    });

    testWidgets('RTL: the rail is on the right, the accent bar on its right edge; Arabic strings; dark mode and text scale 1.5 do not overflow', (t) async {
      await pumpCats(t, [panes(top: [text('banner', 'BANNER')])], fixed: true, rtl: true);
      expect(rectOf(t, railRow('Dairy')).right, closeTo(390, 0.01));
      final b = t.getRect(find.descendant(of: railRow('Dairy'), matching: bar(_light.primary)));
      expect(b.right, closeTo(390, 0.01));
      expect(t.getRect(find.byType(CategoryTile).first).right, lessThan(rectOf(t, railRow('Dairy')).left));
      expect(rectOf(t, paneTile('Milk')).right, greaterThan(rectOf(t, paneTile('Eggs')).right));
      await pumpCats(t, [panes()], fixed: true, locale: const Locale('ar'));
      expect(find.text('كل Dairy'), findsOneWidget);
      const long = 'Cream & Whitener Products for Tea and Coffee, Chilled and Fresh';
      final terms = [for (var i = 0; i < 4; i++) parent(10 + i, 'Dairy, Bread, Eggs and everything else $i', children: [kid(100 + i, long), kid(200 + i, 'Eggs'), kid(300 + i, 'Butter', image: false)])];
      for (final dark in [false, true]) {
        for (final rtl in [false, true]) {
          await pumpCats(t, [panes(props: {'extraEntries': [row('Deals and promotions of the day')], 'railLabelLines': 3, 'labelLines': 3})], terms: terms, textScale: 1.5, size: const Size(320, 700), dark: dark, rtl: rtl, fixed: true);
          expect(t.takeException(), isNull, reason: 'dark=$dark rtl=$rtl');
          expect(find.byType(CategoryTile), findsNWidgets(4));
        }
      }
    });

    testWidgets('semantics: rail rows are buttons, the selected one is marked', (t) async {
      final handle = t.ensureSemantics();
      await pumpCats(t, [panes()], fixed: true);
      final selected = t.getSemantics(railRow('Dairy'));
      final other = t.getSemantics(railRow('Bakery'));
      expect(selected.flagsCollection.isSelected, Tristate.isTrue);
      expect(selected.flagsCollection.isButton, isTrue);
      expect(selected.label, 'Dairy');
      expect(other.flagsCollection.isSelected, isNot(Tristate.isTrue));
      handle.dispose();
    });

    testWidgets('bad prop values never throw', (t) async {
      await pumpCats(t, [
        panes(props: {
          'railWidth': 'wide',
          'railStyle': 5,
          'railBackground': 'nope',
          'selectedBackground': [],
          'accent': {},
          'railLabelLines': 'x',
          'columns': null,
          'gap': 'x',
          'tileShape': [],
          'tileBackground': 4,
          'imageFit': true,
          'labelLines': {},
          'headingFrom': 3,
          'headingText': 9,
          'showAllTile': 'maybe',
          'initial': 7,
          'extraPosition': {},
          'extraEntries': 'not a list',
          'childLimit': 'lots',
        }),
      ], fixed: true);
      expect(t.takeException(), isNull);
      expect(find.byType(CategoryRailRow), findsNWidgets(3));
    });
  });

  test('the tile look: unknown names never produce a null placeholder', () {
    expect(const TileLook().shape, 'rounded');
    expect(const TileLook().labelLines, 2);
  });
}
