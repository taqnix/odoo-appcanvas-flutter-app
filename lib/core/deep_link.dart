import 'json.dart';
import '../app/config.dart';

enum DeepLinkKind { product, category, order, screen, orderComplete, preview, search, cart }

/// Parsed `appcanvas://…` link (scheme from AppConfig.scheme). Pure; the engine routes it, push taps and the payment
/// WebView use it too. Supported: `product?id=`, `category?id=`, `order?id=`, `screen?slug=…&<params>`, `search?q=`, `cart`,
/// `order-complete?order=&status=`, `preview?site=&token=`.
class DeepLink {
  const DeepLink(this.kind, [this.params = const {}]);
  final DeepLinkKind kind;
  final Map<String, String> params;

  int? get id => int.tryParse(params['id'] ?? params['order'] ?? '');

  static DeepLink? parse(Object? input) {
    final uri = input is Uri ? input : Uri.tryParse(str(input));
    if (uri == null || uri.scheme.toLowerCase() != AppConfig.scheme) return null;
    final name = (uri.host.isNotEmpty ? uri.host : uri.pathSegments.firstOrNull ?? '').toLowerCase();
    final q = uri.queryParameters;
    switch (name) {
      case 'product':
        return q['id'] == null ? null : DeepLink(DeepLinkKind.product, q);
      case 'category':
        return q['id'] == null ? null : DeepLink(DeepLinkKind.category, q);
      case 'order':
        return q['id'] == null ? null : DeepLink(DeepLinkKind.order, q);
      case 'screen':
        return q['slug'] == null ? null : DeepLink(DeepLinkKind.screen, q);
      case 'search':
        return DeepLink(DeepLinkKind.search, q);
      case 'cart':
        return const DeepLink(DeepLinkKind.cart);
      case 'order-complete':
        return DeepLink(DeepLinkKind.orderComplete, q);
      case 'preview':
        return (q['site'] == null || q['token'] == null) ? null : DeepLink(DeepLinkKind.preview, q);
    }
    return null;
  }
}
