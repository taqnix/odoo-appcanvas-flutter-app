// Global expression/condition scope (docs/ENGINE.md §5 scope chain, registry.conditions.vars): user, cart, app, store,
// flags, t (i18n), locale, rtl. Screen-level parts (device, time, params, vars, product/category/order) are added by the
// screen host. Shapes follow the designer preview runtime (designer/src/canvas/runtime.ts buildBaseScope).
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/features.dart';
import '../../core/json.dart';
import '../../core/models/cart.dart';
import '../../core/providers.dart';
import '../release/release.dart';
import '../release/release_store.dart';

JsonMap userScope(AuthState auth, {int wishlistCount = 0}) {
  final u = auth.user;
  if (!auth.isLoggedIn || u == null) {
    return {'loggedIn': false, 'name': '', 'firstName': '', 'lastName': '', 'email': '', 'ordersCount': 0, 'wishlistCount': wishlistCount, 'notificationsUnread': 0, 'role': 'guest'};
  }
  return {
    'loggedIn': true, 'id': u.id, 'name': u.name, 'displayName': u.displayName, 'firstName': u.firstName, 'lastName': u.lastName, 'email': u.email, 'phone': u.phone,
    'avatar': u.avatar, 'role': u.role, 'ordersCount': u.ordersCount, 'wishlistCount': u.wishlistCount > 0 ? u.wishlistCount : wishlistCount,
    'notificationsUnread': u.notificationsUnread,
  };
}

JsonMap cartScope(Cart c) => {
      'count': c.count,
      'total': c.totals.total,
      'subtotal': c.totals.subtotal,
      'discount': c.totals.discount,
      'isEmpty': c.isEmpty,
      'formatted': c.totals.formatted,
      'totals': {'subtotal': c.totals.subtotal, 'discount': c.totals.discount, 'shipping': c.totals.shipping, 'tax': c.totals.tax, 'total': c.totals.total, 'formatted': c.totals.formatted},
      'coupons': [for (final k in c.coupons) {'code': k.code, 'discount': k.discount, 'formatted': k.formatted}],
      'items': [for (final i in c.items) {'key': i.key, 'productId': i.productId, 'variationId': i.variationId, 'name': i.name, 'qty': i.qty, 'image': i.image?.url, 'total': i.lineTotal.value, 'formatted': i.lineTotal.formatted}],
      'productIds': [for (final i in c.items) i.productId],
    };

JsonMap releaseScope(Release rel, String lang, String appVersion) {
  final i18n = rel.i18n;
  return {
    'app': {'name': rel.appName, 'version': appVersion, 'release': rel.number, 'store': {'name': str(rel.store['name']), 'currency': str(asMap(rel.store['currency'])['code'], 'USD')}},
    'store': {...rel.store, 'currency': asMap(rel.store['currency'])},
    'flags': rel.flags,
    't': {...asMap(i18n[rel.defaultLanguage]), ...asMap(i18n[lang])},
    'locale': lang,
    'rtl': rel.language(lang).rtl,
  };
}

T _safe<T>(T Function() read, T fallback) {
  try {
    return read();
  } catch (_) {
    return fallback;
  }
}

/// Scope parts that come from app-wide state. Rebuilds when the user, cart, wishlist, language or release changes.
final globalScopeProvider = Provider<JsonMap>((ref) {
  final rel = ref.watch(currentReleaseProvider);
  final lang = ref.watch(languageProvider);
  final version = ref.watch(appVersionProvider);
  final auth = _safe(() => ref.watch(authProvider), const AuthState());
  final cart = _safe(() => ref.watch(cartProvider).valueOrNull ?? Cart.empty, Cart.empty);
  // the wishlist switched off: its count is 0 everywhere (`{{wishlist.count}}`, `{{user.wishlistCount}}`)
  final wish = ref.watch(appFeaturesProvider).wishlist ? _safe(() => ref.watch(wishlistProvider).ids.length, 0) : 0;
  return {
    if (rel != null) ...releaseScope(rel, lang, version),
    'user': userScope(auth, wishlistCount: wish),
    'cart': cartScope(cart),
    'wishlist': {'count': wish},
  };
});
