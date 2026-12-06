import 'dart:io';

import 'package:appcanvas_app/core/models/account.dart';
import 'package:appcanvas_app/core/models/catalog.dart';
import 'package:appcanvas_app/core/providers.dart';
import 'package:appcanvas_app/core/repositories.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('catalog: products query, suggest (queries → terms), page slug encoding', () async {
    final adapter = FakeAdapter((r) => switch (r.path) {
          '/products' => Reply(200, fixture('products')),
          '/search/suggest' => Reply(200, fixture('suggest')),
          _ => const Reply(200, {'slug': 'about us', 'title': 'About', 'html': '<p>Hi</p>'}),
        });
    final c = makeContainer(adapter);
    addTearDown(c.dispose);
    final repo = c.read(catalogRepositoryProvider);
    final page = await repo.products(const ProductQuery(search: 'mug', category: [3, 4], attributes: {'a2': ['v32']}, onSale: true, perPage: 4));
    expect(page.items, isNotEmpty);
    expect(adapter.requests.first.uri.queryParameters, {'search': 'mug', 'category': '3,4', 'attributes[a2]': 'v32', 'on_sale': '1', 'page': '1', 'per_page': '4'});
    final s = await repo.suggest('dress');
    expect(s.products, isNotEmpty);
    expect(await repo.suggest('  '), isA<SearchSuggestions>().having((x) => x.isEmpty, 'empty', true));
    final p = await repo.page('about us');
    expect(adapter.requests.last.uri.path, endsWith('/pages/about%20us'));
    expect(p.html, '<p>Hi</p>');
  });

  test('data batch: chunks of 25, keys preserved, per-item errors degrade to empty', () async {
    final adapter = FakeAdapter((r) {
      final reqs = (r.body as Map)['requests'] as List;
      return Reply(200, {
        'results': {
          for (final q in reqs)
            (q as Map)['key']: q['key'] == 'k3' ? {'error': {'code': 'x', 'message': 'bad kind'}} : {'items': [{'id': 1}], 'total': 1, 'totalPages': 1, 'kind': 'products'},
        },
      });
    });
    final c = makeContainer(adapter);
    addTearDown(c.dispose);
    final out = await c.read(catalogRepositoryProvider).batch([
      for (var i = 0; i < 30; i++) DataRequest(key: 'k$i', source: const {'kind': 'products', 'query': {}}, page: 1),
    ], scope: const {'productId': 5});
    expect(adapter.requests, hasLength(2));
    expect(((adapter.requests.first.body as Map)['requests'] as List), hasLength(25));
    expect((adapter.requests.first.body as Map)['scope'], {'productId': 5});
    expect(out, hasLength(30));
    expect(out['k0']!.items.single['id'], 1);
    expect(out['k3']!.items, isEmpty);
  });

  test('review with photos is sent as multipart, without as JSON', () async {
    final adapter = FakeAdapter((r) => const Reply(201, {'review': {'id': 3, 'rating': 5, 'content': 'Great'}, 'pending': true}));
    final c = makeContainer(adapter);
    addTearDown(c.dispose);
    final dir = Directory.systemTemp.createTempSync('ac_review');
    addTearDown(() => dir.deleteSync(recursive: true));
    final photo = File('${dir.path}/p.jpg')..writeAsBytesSync([0xff, 0xd8, 0xff, 0xd9]);
    final repo = c.read(catalogRepositoryProvider);
    final r1 = await repo.submitReview(48, rating: 5, content: 'Great', photoPaths: [photo.path]);
    expect(r1.pending, isTrue);
    expect(adapter.requests.last.contentType, contains('multipart/form-data'));
    expect('${adapter.requests.last.body}', contains('name="photos[]"'));
    await repo.submitReview(48, rating: 4, content: 'Ok');
    expect(adapter.requests.last.body, {'rating': 4, 'content': 'Ok'});
  });

  test('account: update with a new password stores the fresh token pair; addresses save → list', () async {
    final adapter = FakeAdapter((r) => switch ((r.method, r.path)) {
          ('PUT', '/me') => Reply(200, {'user': userJson(), 'tokens': {'accessToken': 'a2', 'refreshToken': 'r2'}}),
          ('POST', '/me/addresses') => const Reply(201, {'id': 'adr_aaaaaaaa'}),
          ('PUT', '/me/addresses/adr_aaaaaaaa') => const Reply(200, {'id': 'adr_aaaaaaaa'}),
          ('GET', '/me/addresses') => Reply(200, fixture('addresses')),
          ('DELETE', '/me/addresses/adr_aaaaaaaa') => const Reply(200, {'items': []}),
          ('POST', '/me/notifications/read') => const Reply(200, {'unread': 0}),
          _ => const Reply(404, {'code': 'nf', 'message': 'nf'}),
        });
    final c = makeContainer(adapter);
    addTearDown(c.dispose);
    final repo = c.read(accountRepositoryProvider);
    await repo.update(firstName: 'Ann', newPassword: 'newpass123', currentPassword: 'oldpass123');
    expect(adapter.requests.last.body, {'firstName': 'Ann', 'newPassword': 'newpass123', 'currentPassword': 'oldpass123'});
    expect(c.read(clientSessionProvider).accessToken, 'a2');
    final list = await repo.saveAddress(const Address(firstName: 'A', country: 'US'));
    expect(list.single.id, startsWith('adr_'));
    expect((adapter.to('POST', '/me/addresses').single.body as Map).containsKey('id'), isFalse);
    await repo.saveAddress(const Address(id: 'adr_aaaaaaaa', firstName: 'B'));
    expect(adapter.to('PUT', '/me/addresses/adr_aaaaaaaa'), hasLength(1));
    expect(await repo.deleteAddress('adr_aaaaaaaa'), isEmpty);
    expect(await repo.markNotificationsRead(all: true), 0);
    expect(adapter.requests.last.body, {'all': true});
  });
}
