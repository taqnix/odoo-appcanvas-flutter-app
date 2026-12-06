// Release `features` switches the designer's App settings > Features tab saves (docs/SPEC.md §3: bootstrap `features`).
// One value class, one provider: every part of the app that honours a switch reads it here. A key the release does not
// carry keeps today's behaviour (every "what customers can do" switch is ON, `loginRequired` and `onboarding` are OFF).
import 'package:flutter/widgets.dart' show BuildContext;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'json.dart';
import 'providers.dart';

class AppFeatures {
  const AppFeatures({
    this.wishlist = true,
    this.reviews = true,
    this.guestCheckout = true,
    this.coupons = true,
    this.recentlyViewed = true,
    this.searchHistory = true,
    this.share = true,
    this.loginRequired = false,
    this.onboarding = false,
  });

  factory AppFeatures.fromJson(Object? features) {
    final f = asMap(features);
    return AppFeatures(
      wishlist: boolOf(f['wishlist'], true),
      reviews: boolOf(f['reviews'], true),
      guestCheckout: boolOf(f['guestCheckout'], true),
      coupons: boolOf(f['coupons'], true),
      recentlyViewed: boolOf(f['recentlyViewed'], true),
      searchHistory: boolOf(f['searchHistory'], true),
      share: boolOf(f['share'], true),
      loginRequired: boolOf(f['loginRequired'], false),
      onboarding: boolOf(f['onboarding'], false),
    );
  }

  final bool wishlist;
  final bool reviews;
  final bool guestCheckout;
  final bool coupons;
  final bool recentlyViewed;
  final bool searchHistory;
  final bool share;
  final bool loginRequired;
  final bool onboarding;

  /// A switch by its release key (`share`, `wishlist` …); an unknown key is on.
  bool isOn(String key) => switch (key) {
        'wishlist' => wishlist,
        'reviews' => reviews,
        'guestCheckout' => guestCheckout,
        'coupons' => coupons,
        'recentlyViewed' => recentlyViewed,
        'searchHistory' => searchHistory,
        'share' => share,
        'loginRequired' => loginRequired,
        'onboarding' => onboarding,
        _ => true,
      };

  List<bool> get _all => [wishlist, reviews, guestCheckout, coupons, recentlyViewed, searchHistory, share, loginRequired, onboarding];

  @override
  bool operator ==(Object other) => other is AppFeatures && _all.indexed.every((e) => other._all[e.$1] == e.$2);

  @override
  int get hashCode => Object.hashAll(_all);
}

/// The live release's switches (changes only when the release does).
final appFeaturesProvider = Provider<AppFeatures>((ref) => AppFeatures.fromJson(asMap(ref.watch(releaseConfigProvider))['features']));

/// A release `features` switch read once (no rebuild when it changes: a release swap reaches screens opened afterwards). On when the
/// release does not carry it, and outside a ProviderScope (previews, plain widget tests).
bool featureOn(BuildContext context, String key) {
  try {
    return ProviderScope.containerOf(context, listen: false).read(appFeaturesProvider).isOn(key);
  } catch (_) {
    return true;
  }
}

/// Blocks that exist only while their switch is on: the engine renders nothing for them otherwise (`NodeView`).
const Map<String, String> kFeatureGatedBlocks = {
  'product.wishlist': 'wishlist',
  'product.share': 'share',
  'product.reviews': 'reviews',
  'product.rating': 'reviews',
  'review.list': 'reviews',
  'cart.coupon': 'coupons',
};

/// Screen kinds that exist only while their switch is on (the screen is not reachable from built-in UI otherwise).
const Map<String, String> kFeatureGatedScreenKinds = {'wishlist': 'wishlist'};
