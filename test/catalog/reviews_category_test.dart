import 'dart:async';

import 'package:appcanvas_app/core/models/catalog.dart';
import 'package:appcanvas_app/core/models/common.dart';
import 'package:appcanvas_app/core/repositories.dart';
import 'package:appcanvas_app/features/catalog/blocks/category_blocks.dart';
import 'package:appcanvas_app/features/catalog/blocks/product_reviews.dart';
import 'package:appcanvas_app/features/catalog/catalog_strings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';
import 'support/fixtures.dart';

Review review(int id, {int rating = 5}) => Review(id: id, author: 'Buyer $id', rating: rating, content: 'Review text $id', date: DateTime(2026, 11, 2), verified: id.isEven);

PageResult<Review> page(List<Review> items, {int page = 1, int totalPages = 1, bool canReview = true}) => PageResult(items: items, page: page, totalPages: totalPages, total: items.length, extra: {
      'summary': {'average': 4.5, 'count': 12, 'distribution': {'5': 6, '4': 4, '3': 1, '2': 1, '1': 0}, 'canReview': canReview},
    });

FakeNodeContext reviewsNode([Map<String, dynamic> props = const {}]) => FakeNodeContext(type: 'product.reviews', product: simpleDetail(), props: props);

void main() {
  group('product.reviews', () {
    testWidgets('loading skeleton, then summary + list + paging', (tester) async {
      final h = CatalogHarness();
      final first = Completer<PageResult<Review>>();
      h.repo.onReviews = (id, p, per) => p == 1 ? first.future : Future.value(page([review(3)], page: 2, totalPages: 2));
      await h.pump(tester, buildProductReviews, reviewsNode({'limit': 2}));
      expect(find.text('Review text 1'), findsNothing);
      first.complete(page([review(1), review(2, rating: 4)], totalPages: 2));
      await tester.pump();
      expect(find.text('4.5'), findsOneWidget);
      expect(find.bySemanticsLabel('4.5 of 5 stars, 12 reviews'), findsOneWidget);
      expect(find.text('Review text 2'), findsOneWidget);
      expect(find.bySemanticsLabel('Verified buyer'), findsOneWidget);
      await tester.tap(find.text('Show more reviews'));
      await tester.pump();
      await tester.pump();
      expect(find.text('Review text 3'), findsOneWidget);
      expect(find.text('Show more reviews'), findsNothing);
    });

    testWidgets('empty state and error with retry', (tester) async {
      final h = CatalogHarness();
      var fail = true;
      h.repo.onReviews = (id, p, per) => fail ? Future.error(ApiException(code: 'x', message: 'Network down', status: 0)) : Future.value(page(const []));
      await h.pump(tester, buildProductReviews, reviewsNode());
      await tester.pump();
      expect(find.text('Network down'), findsOneWidget);
      fail = false;
      await tester.tap(find.text('Retry'));
      await tester.pump();
      await tester.pump();
      expect(find.text('No reviews yet. Be the first to review this product.'), findsOneWidget);
    });

    testWidgets('writing a review needs login; submitted review is inserted', (tester) async {
      late CatalogHarness h;
      h = CatalogHarness(nav: FakeNav(onModal: (_) => h.auth.signIn()));
      h.repo.onReviews = (id, p, per) => Future.value(page([review(1)]));
      await h.pump(tester, buildProductReviews, reviewsNode());
      await tester.pump();
      await tester.tap(find.text('Write a review'));
      await tester.pumpAndSettle();
      expect(h.nav.calls.single.toString(), 'modal(login)');
      expect(find.byType(ReviewForm), findsOneWidget);
      await tester.tap(find.text('Submit'));
      await tester.pump();
      expect(find.text('Please choose a rating'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('4 stars'));
      await tester.enterText(find.byType(TextField), 'Lovely bag');
      await tester.tap(find.text('Submit'));
      await tester.pumpAndSettle();
      expect(find.byType(ReviewForm), findsNothing);
      expect(find.text('Lovely bag'), findsOneWidget);
      expect(find.text('Thank you for your review!'), findsOneWidget);
    });

    testWidgets('pending review shows the moderation toast', (tester) async {
      final h = CatalogHarness(auth: FakeAuth(loggedIn: true));
      h.repo
        ..onReviews = ((id, p, per) => Future.value(page(const [])))
        ..onSubmitReview = ((id, r, c) async => ReviewSubmitResult(review: Review(id: 9, rating: r, content: c), pending: true));
      await h.pump(tester, buildProductReviews, reviewsNode());
      await tester.pump();
      await tester.tap(find.text('Write a review'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('5 stars'));
      await tester.enterText(find.byType(TextField), 'Great value');
      await tester.tap(find.text('Submit'));
      await tester.pumpAndSettle();
      expect(find.text('Thanks! Your review will appear after approval.'), findsOneWidget);
      expect(find.text('Great value'), findsNothing);
    });

    for (final c in [(409, 'You have already reviewed this product.'), (403, 'Only verified owners')]) {
      testWidgets('submit error ${c.$1} is shown in the sheet', (tester) async {
        final h = CatalogHarness(auth: FakeAuth(loggedIn: true));
        h.repo
          ..onReviews = ((id, p, per) => Future.value(page(const [])))
          ..onSubmitReview = ((id, r, t) => Future.error(ApiException(code: 'x', message: c.$1 == 403 ? 'Only verified owners' : 'dup', status: c.$1)));
        await h.pump(tester, buildProductReviews, reviewsNode());
        await tester.pump();
        await tester.tap(find.text('Write a review'));
        await tester.pumpAndSettle();
        await tester.tap(find.bySemanticsLabel('3 stars'));
        await tester.enterText(find.byType(TextField), 'Some words');
        await tester.tap(find.text('Submit'));
        await tester.pumpAndSettle();
        expect(find.text(c.$2), findsOneWidget);
        expect(find.byType(ReviewForm), findsOneWidget);
      });
    }

    testWidgets('canReview=false blocks the form', (tester) async {
      final h = CatalogHarness(auth: FakeAuth(loggedIn: true));
      h.repo.onReviews = (id, p, per) => Future.value(page(const [], canReview: false));
      await h.pump(tester, buildProductReviews, reviewsNode());
      await tester.pump();
      await tester.tap(find.text('Write a review'));
      await tester.pumpAndSettle();
      expect(find.byType(ReviewForm), findsNothing);
      expect(find.text('Only customers who bought this product can review it.'), findsOneWidget);
    });

    testWidgets('allowWrite=false hides the button; RTL + text scale', (tester) async {
      final h = CatalogHarness();
      h.repo.onReviews = (id, p, per) => Future.value(page([review(1)]));
      await h.pump(tester, buildProductReviews, reviewsNode({'allowWrite': false}), rtl: true, textScale: 1.3);
      await tester.pump();
      expect(find.text('Write a review'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('category.header', () {
    const term = Term(id: 22, name: 'Dresses', count: 3, description: '<p>Summer &amp; more</p>');
    testWidgets('name, count, description and subcategory chips', (tester) async {
      final h = CatalogHarness();
      h.repo.onTerms = (parent) => Future.value(PageResult(items: [Term(id: 30, name: 'Maxi', parent: parent ?? 0), const Term(id: 31, name: 'Mini', parent: 22)]));
      await h.pump(tester, buildCategoryHeader, FakeNodeContext(type: 'category.header', category: term, screenKind: 'category'));
      expect(find.text('Dresses'), findsOneWidget);
      expect(find.text('3 products'), findsOneWidget);
      expect(find.text('Summer & more'), findsOneWidget);
      await tester.pump();
      await tester.tap(find.text('Maxi'));
      expect(h.nav.calls.single.toString(), 'openCategory(30)');
    });

    testWidgets('banner image variant in RTL', (tester) async {
      final h = CatalogHarness();
      final withImage = Term.fromJson({'id': 22, 'name': 'Dresses', 'count': 3, 'image': {'url': 'https://shop.example.com/c.jpg', 'w': 1200, 'h': 500}});
      await h.pump(tester, buildCategoryHeader, FakeNodeContext(type: 'category.header', category: withImage, props: {'showSubcategories': false}), rtl: true, textScale: 1.3);
      expect(find.byType(AspectRatio), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });

  test('every English catalog string has an Arabic translation', () {
    // plural keys differ by language (en: .one/.other, ar: .zero/.one/.two/.few/.many/.other): compare their base keys
    Set<String> bases(Iterable<String> keys) => {for (final k in keys) k.replaceFirst(RegExp(r'\.(zero|one|two|few|many|other)$'), '')};
    expect(bases(catalogStrings['ar']!.keys), bases(catalogStrings['en']!.keys));
    for (final v in catalogStrings['ar']!.values) {
      expect(v.trim(), isNotEmpty);
    }
  });
}
