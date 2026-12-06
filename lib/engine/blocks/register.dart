import '../contracts.dart';
import 'category_layouts.dart';
import 'content.dart';
import 'layout.dart';
import 'lists.dart';
import 'marketing.dart';
import 'quick_commerce.dart';

/// Registers this workstream's blocks (see the component list in docs/FLUTTER_BUILD.md).
void registerEngineBlocks(NodeRegistry registry) {
  registerLayoutBlocks(registry);
  registerContentBlocks(registry);
  registerMarketingBlocks(registry);
  registerQuickCommerceBlocks(registry);
  registerListBlocks(registry);
  registerCategoryLayoutBlocks(registry);
}

/// Components the engine renders (docs/FLUTTER_BUILD.md ENGINE row).
const Set<String> kEngineComponents = {
  'region', 'column', 'row', 'stack', 'grid', 'scroller', 'carousel', 'tabs', 'tab.panel', 'accordion', 'accordion.item', 'section', 'spacer', 'divider',
  'data.scope', 'experiment', 'experiment.variant', 'text', 'richtext', 'image', 'icon', 'button', 'chip', 'badge', 'video', 'lottie', 'webview',
  'countdown', 'progress', 'rating.stars', 'banner', 'banner.slider', 'promo.grid', 'announcement', 'search.bar', 'coupon.banner', 'social.links',
  'product.list', 'category.list', 'review.list', 'post.list', 'menu.list', 'location.bar', 'particles',
  'category.groups', 'category.panes', 'info.rows',
};
