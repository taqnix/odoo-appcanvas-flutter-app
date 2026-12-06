// Visual QA walk of the catalog screens (guest) on a simulator:
//   tool/e2e/capture.sh <udid> build/polish_shots/catalog integration_test/catalog_qa_test.dart
// Needs the Odoo dev site (docs/FLUTTER_BUILD.md). Shots are named cat-NN-<state>.
import 'package:appcanvas_app/core/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'support/e2e.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('catalog visual QA', (tester) async {
    final e = E2E(tester);
    final errorBuilder = ErrorWidget.builder;
    await e.boot();
    await e.shot('cat-01-home');
    await e.scroll(700);
    await e.shot('cat-02-home-mid');
    await e.scrollToEnd();
    await e.shot('cat-03-home-bottom');

    // Categories tab → category listing
    e.nav.open('categories');
    await e.wait(3000);
    await e.shot('cat-04-categories-tab');
    await e.tapText('Electronics');
    await e.wait(4000);
    await e.shot('cat-05-category-electronics');

    // quick-add from a card: toast + cart badge
    final quick = find.bySemanticsLabel(RegExp(r'^Add .* to cart$'));
    if (await e.tap(quick, what: 'quick add')) {
      await e.wait(1200);
      await e.shot('cat-06-quick-add-toast');
    }
    debugPrint('E2E-CART:${e.c.read(cartCountProvider)}');

    // variable product: top, zoom viewer, options, unavailable combination
    e.nav.openProduct(68);
    await e.until(find.text('Cloud Runner Sneakers'));
    await e.wait(2500);
    await e.shot('cat-07-product-top');
    if (await e.tapSemantics('Open image fullscreen')) {
      await e.wait(1500);
      await e.shot('cat-08-zoom-viewer');
      if (!await e.tapTooltip('Close')) await e.back();
      await e.wait(800);
    }
    await e.tapText('M');
    await e.tapText('Black');
    await e.shot('cat-09-options-selected');
    await e.scroll(420);
    await e.shot('cat-10-product-scrolled-bar');
    await e.scrollToTop();
    await e.tapText('M'); // deselect M
    await e.tapText('L');
    await e.tapText('Blue');
    await e.shot('cat-11-combination-unavailable');

    // wishlist on the product page (guest)
    if (await e.tapSemantics('Add to wishlist')) await e.shot('cat-12-wishlist-added');

    // bottom: description / specs / reviews / related
    await e.scroll(900);
    await e.shot('cat-13-product-middle');
    await e.scrollToEnd();
    await e.shot('cat-14-product-bottom');
    if (await e.tapText('Write a review')) {
      await e.wait(1500);
      await e.shot('cat-15-write-review-guest');
      await tester.tapAt(const Offset(20, 100));
      await e.wait(800);
      e.nav.back();
      await e.wait(800);
    }

    // simple product
    e.nav.openProduct(108);
    await e.until(find.text('Wireless Earbuds'));
    await e.wait(2500);
    await e.shot('cat-16-simple-product');

    // wishlist screen (guest) and removal
    e.nav.open('wishlist');
    await e.wait(4000);
    await e.shot('cat-17-wishlist-guest');
    if (await e.tapSemantics('Remove from wishlist')) {
      await e.wait(1500);
      await e.shot('cat-18-wishlist-removed');
    }

    // search: recent searches, suggestions overlay, results, empty
    e.nav.openSearch();
    await e.wait(2500);
    final field = find.byType(TextField);
    await e.until(field);
    await e.tap(field.first, what: 'search field');
    await e.shot('cat-19-search-focused-recent');
    await tester.enterText(field.first, 'ear');
    await e.wait(2500);
    await e.shot('cat-20-search-suggestions');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await e.wait(3500);
    await e.shot('cat-21-search-results');
    await e.tap(field.first, what: 'search field again');
    await tester.enterText(field.first, '');
    await e.wait(1200);
    await e.shot('cat-22-search-recent');
    await tester.enterText(field.first, 'zzqxw');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await e.wait(3500);
    await e.shot('cat-23-search-empty');

    // the whole catalog: filter / sort / list toggle / infinite scroll on a category with attributes
    e.nav.openCategory(16); // Women
    await e.wait(4000);
    await e.shot('cat-24-category-women');
    if (await e.tapText('Filter')) {
      await e.wait(1500);
      await e.shot('cat-25-filter-sheet');
      await e.tapText('Black');
      await e.tapText('On sale');
      await e.wait(500);
      await e.shot('cat-26-filter-sheet-picked');
      await e.tapText('Show results');
      await e.wait(3500);
      await e.shot('cat-27-filter-applied');
      await e.tapText('Clear all');
      await e.wait(3000);
      await e.shot('cat-28-filter-cleared');
    }
    if (await e.tapText('Sort')) {
      await e.wait(1200);
      await e.shot('cat-29-sort-sheet');
      await e.tapText('Price: high to low');
      await e.wait(3000);
      await e.shot('cat-30-sorted');
    }
    if (await e.tapSemantics('Show as list')) {
      await e.wait(1500);
      await e.shot('cat-31-list-view');
      await e.tapSemantics('Show as grid');
    }
    // infinite scroll over all 22 products (20 per page)
    e.nav.openSearch('a');
    await e.wait(4000);
    await e.scrollToEnd();
    await e.wait(3000);
    await e.scrollToEnd();
    await e.shot('cat-32-infinite-end');

    e.report();
    ErrorWidget.builder = errorBuilder;
  });
}
