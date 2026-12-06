// Model parsing against JSON captured from the live test site (test/fixtures, see test_live/README in app/README.md).
import 'package:appcanvas_app/core/json.dart';
import 'package:appcanvas_app/core/models/account.dart';
import 'package:appcanvas_app/core/models/cart.dart';
import 'package:appcanvas_app/core/models/catalog.dart';
import 'package:appcanvas_app/core/models/checkout.dart';
import 'package:appcanvas_app/core/models/common.dart';
import 'package:appcanvas_app/core/models/order.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

void main() {
  test('product list', () {
    final page = PageResult.parse(fixture('products'), Product.fromJson);
    expect(page.items, isNotEmpty);
    expect(page.total, greaterThanOrEqualTo(page.items.length));
    final p = page.items.first;
    expect(p.id, greaterThan(0));
    expect(p.name, isNotEmpty);
    expect(p.price.fCurrent, startsWith(r'$'));
    expect(p.image?.url, startsWith('http'));
    expect(p.raw['id'], p.id);
  });

  test('variable product detail + variations', () {
    final d = ProductDetail.fromJson(fixtureMap('product_detail'));
    expect(d.isVariable, isTrue);
    expect(d.attributes.where((a) => a.variation), isNotEmpty);
    expect(d.variationIds, isNotEmpty);
    expect(d.description, isNotEmpty);
    expect(d.price.fRange ?? d.price.fCurrent, isNotEmpty);
    final vars = [for (final v in asMapList(fixtureMap('variations')['items'])) Variation.fromJson(v)];
    expect(vars, isNotEmpty);
    expect(vars.first.attributes, isNotEmpty);
    expect(vars.first.price.current, greaterThan(0));
    expect(d.variationIds.toSet().containsAll(vars.map((v) => v.id)), isTrue);
  });

  test('categories, suggest, reviews, posts', () {
    final terms = PageResult.parse(fixture('categories'), Term.fromJson);
    expect(terms.items.first.name, isNotEmpty);
    final s = fixtureMap('suggest');
    expect([for (final p in asMapList(s['products'])) Product.fromJson(p)], isNotEmpty);
    final reviews = PageResult.parse(fixture('reviews'), Review.fromJson);
    expect(reviews.extra.containsKey('summary'), isTrue);
    expect(PageResult.parse(fixture('posts'), (j) => j).items, isA<List<JsonMap>>());
  });

  test('cart with coupon and shipping rates', () {
    final cart = Cart.fromJson(fixtureMap('cart'));
    expect(cart.items.single.qty, 2);
    expect(cart.items.single.lineTotal.formatted, r'$98.00');
    expect(cart.coupons.single.code, 'save10');
    expect(cart.totals.f('total'), r'$93.20');
    expect(cart.totals.discount, 980);
    expect(cart.packages.single.id, '0');
    expect(cart.packages.single.selected?.id, 'flat_rate:1');
    expect(cart.shippingAddress.country, 'US');
    expect(cart.token, startsWith('t_'));
    expect(cart.currency.code, 'USD');
  });

  test('checkout info', () {
    final info = CheckoutInfo.fromJson(fixtureMap('checkout_info'));
    expect(info.billing.first.key, 'billing_first_name');
    expect(info.billing.map((f) => f.priority), orderedEquals([...info.billing.map((f) => f.priority)]..sort()));
    expect(info.gateways.map((g) => g.id), containsAll(['cod', 'bacs']));
    expect(info.gateways.every((g) => g.native), isTrue);
    final us = info.countries.firstWhere((c) => c.code == 'US');
    expect(us.states, isNotEmpty);
  });

  test('order + order list', () {
    final o = Order.fromJson(fixtureMap('order'));
    expect(o.id, 163);
    expect(o.f('total'), r'$47.00');
    expect(o.items.single.total.formatted, r'$42.00');
    expect(o.billing.city, 'Los Angeles');
    expect(o.paymentMethodTitle, isNotEmpty);
    expect(o.timeline, isNotEmpty);
    final list = PageResult.parse(fixture('orders'), Order.fromJson);
    expect(list.items, isNotEmpty);
  });

  test('user, addresses, notifications, wishlist', () {
    final u = User.fromJson(asMap(fixtureMap('user')['user']));
    expect(u.email, 'shopper@example.com');
    expect(u.name, isNotEmpty);
    expect(User.fromJson(u.toJson()).notificationsUnread, u.notificationsUnread);
    final a = Address.fromJson(asMapList(fixtureMap('addresses')['items']).single);
    expect(a.id, startsWith('adr_'));
    expect(a.isDefaultBilling, isTrue);
    final n = PageResult.parse(fixture('notifications'), AppNotification.fromJson);
    expect(n.items.where((x) => !x.read), isNotEmpty);
    expect(n.items.firstWhere((x) => x.data['link'] != null).data['link'], startsWith('appcanvas://'));
    expect(n.extra['unread'], isA<int>());
    expect(fixtureMap('wishlist')['ids'], isA<List<Object?>>());
  });
}
