// What a switched-off release feature (App settings > Features) takes out of the built-in UI: screens that are not reachable, taps
// that do nothing, and the menu rows / tiles / tabs / app-bar buttons that would lead to them. Pure functions; the callers decide
// where to apply them (action runner, navigator, menu.list, account.stats, navigation items, app bar, buttons).
import '../../core/features.dart';
import '../../core/json.dart';
import '../release/release.dart';

/// The kind of the screen [slug]: its entry in the release index, else the slug itself (system screens are routed by kind).
String screenKindOf(Release? rel, String slug) {
  final kind = rel?.screens[slug]?.kind ?? '';
  return kind.isEmpty ? slug : kind;
}

/// The feature switch that a screen depends on (`wishlist` for the wishlist screen), or null.
String? featureOfScreen(Release? rel, String slug) => kFeatureGatedScreenKinds[screenKindOf(rel, slug)];

/// true when the screen [slug] must not open because its feature is off.
bool screenBlocked(Release? rel, AppFeatures f, String slug) {
  final gate = featureOfScreen(rel, slug);
  return gate != null && !f.isOn(gate);
}

/// true when running [action] would use a switched-off feature: it opens a gated screen, toggles the wishlist, applies a coupon or
/// opens the share sheet. A `requireAuth` wrapper is judged by the action it wraps.
bool actionBlocked(JsonMap? action, AppFeatures f, Release? rel) {
  if (action == null || action.isEmpty) return false;
  switch (str(action['type'])) {
    case 'navigate' || 'modal':
      final screen = action['screen'];
      return screen is String && screen.isNotEmpty && screenBlocked(rel, f, screen);
    case 'toggleWishlist':
      return !f.wishlist;
    case 'applyCoupon':
      return !f.coupons;
    case 'share':
      return !f.share;
    case 'requireAuth':
      return actionBlocked(action['then'] is Map ? asMap(action['then']) : null, f, rel);
    default:
      return false;
  }
}

/// A live counter that belongs to a switched-off feature (the wishlist badge).
bool badgeBlocked(Object? badge, AppFeatures f) => badge == 'wishlist' && !f.wishlist;

/// The screen Features > Welcome screens opens on the first launch: the first of `app.onboardingScreens` that the release has, else the
/// screen with the slug `welcome` (what the "Welcome / onboarding" screen template creates). null when the switch is off or there is none.
String? welcomeScreenSlug(Release rel) {
  if (!AppFeatures.fromJson(rel.features).onboarding) return null;
  for (final s in asList<Object?>(rel.app['onboardingScreens'])) {
    if (s is String && rel.hasScreen(s)) return s;
  }
  return rel.hasScreen('welcome') ? 'welcome' : null;
}

/// The welcome screen to open now, or null. [shownOnDevice]: it already opened on this device. A preview session (the owner testing a
/// draft) opens it once per session instead, so the switch can be tried without reinstalling the app.
String? pendingWelcome(Release rel, {required bool shownOnDevice, required bool previewActive, required bool shownInThisPreview}) {
  if (previewActive != rel.isPreview) return null; // the release that belongs to this session has not arrived yet
  final slug = welcomeScreenSlug(rel);
  if (slug == null) return null;
  if (previewActive) return shownInThisPreview ? null : slug;
  return shownOnDevice ? null : slug;
}

/// "Sign-in required" (Features): while the shopper is a guest only the sign-in / register screens (and the welcome screen) open.
/// The router asks [redirect] for every location; a signed-in shopper is taken off the sign-in screens to the first screen.
class SignInGate {
  const SignInGate({required this.login, this.register, this.open = const {}});
  final String login;
  final String? register;
  /// slugs a guest may open besides sign-in (the welcome screen)
  final Set<String> open;

  /// null (no gate) unless the release asks for sign-in and has a sign-in screen to show.
  static SignInGate? of(Release rel) {
    if (!AppFeatures.fromJson(rel.features).loginRequired) return null;
    final login = rel.slugOfKind('login');
    if (login == null) return null;
    final welcome = welcomeScreenSlug(rel);
    return SignInGate(login: login, register: rel.slugOfKind('register'), open: {?welcome});
  }

  String get signature => '$login|${register ?? ''}|${open.join(',')}';

  Set<String> get _authSlugs => {login, ?register};

  /// true when a guest may open the screen [slug] (sign-in, register, the welcome screen).
  bool admits(String slug) => _authSlugs.contains(slug) || open.contains(slug);

  /// The slug of a router location (`/s/<slug>?…` or `/t/<slug>`), or null for anything else.
  static String? slugOfLocation(String path) {
    final parts = Uri.parse(path).pathSegments;
    return parts.length == 2 && (parts[0] == 's' || parts[0] == 't') ? parts[1] : null;
  }

  /// The location to go to instead of [path], or null to stay.
  String? redirect({required String path, required bool loggedIn, required String initial}) {
    final slug = slugOfLocation(path);
    if (loggedIn) return slug != null && _authSlugs.contains(slug) ? '/t/$initial' : null;
    if (slug != null && admits(slug)) return null;
    return '/s/$login';
  }
}
