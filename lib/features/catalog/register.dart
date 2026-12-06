import '../../engine/contracts.dart';
import 'blocks/catalog_browser.dart';
import 'blocks/category_blocks.dart';
import 'blocks/product_card.dart';
import 'blocks/product_content.dart';
import 'blocks/product_gallery.dart';
import 'blocks/product_info.dart';
import 'blocks/product_purchase.dart';
import 'blocks/product_reviews.dart';

/// Every component rendered by the CATALOG workstream (docs/FLUTTER_BUILD.md).
const catalogBlockTypes = [
  'product.card', 'category.tile', 'category.header', 'product.gallery', 'product.title', 'product.price', 'product.rating', 'product.badges',
  'product.shortDescription', 'product.variations', 'product.quantity', 'product.addToCart', 'product.wishlist', 'product.share',
  'product.description', 'product.attributes', 'product.reviews', 'product.stock', 'product.meta', 'catalog.browser',
];

/// Registers this workstream's blocks (see the component list in docs/FLUTTER_BUILD.md).
void registerCatalogBlocks(NodeRegistry registry) {
  registry
    ..register('product.card', buildProductCard)
    ..register('category.tile', buildCategoryTile)
    ..register('category.header', buildCategoryHeader)
    ..register('product.gallery', buildProductGallery)
    ..register('product.title', buildProductTitle)
    ..register('product.price', buildProductPrice)
    ..register('product.rating', buildProductRating)
    ..register('product.badges', buildProductBadges)
    ..register('product.shortDescription', buildProductShortDescription)
    ..register('product.variations', buildProductVariations)
    ..register('product.quantity', buildProductQuantity)
    ..register('product.addToCart', buildProductAddToCart)
    ..register('product.wishlist', buildProductWishlist)
    ..register('product.share', buildProductShare)
    ..register('product.description', buildProductDescription)
    ..register('product.attributes', buildProductAttributes)
    ..register('product.reviews', buildProductReviews)
    ..register('product.stock', buildProductStock)
    ..register('product.meta', buildProductMeta)
    ..register('catalog.browser', buildCatalogBrowser);
}
