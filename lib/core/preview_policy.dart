// Preview-session safety rules (docs/ENGINE.md §1.4, security fix H1). Pure functions so they are unit-testable with
// an explicit `isRelease`:
// * a release build accepts a preview ONLY for this build's own store origin (scheme + host + port);
// * debug/profile builds also accept another site when it is https or a loopback/dev host;
// * a preview of ANOTHER site may receive only the public, read-only design endpoints — never auth, cart, checkout,
//   account, devices, events or catalog traffic (those keep going to the real store).
import '../app/config.dart';

/// `scheme://host:port` of an http(s) URL, or null when [url] is not an absolute http(s) URL with a host.
String? httpOriginOf(String url) {
  final u = Uri.tryParse(url.trim());
  if (u == null || !u.hasScheme || u.host.isEmpty || u.userInfo.isNotEmpty) return null;
  final scheme = u.scheme.toLowerCase();
  if (scheme != 'http' && scheme != 'https') return null;
  return u.origin;
}

/// Loopback / development hosts (the iOS simulator reaches the Mac at localhost, the Android emulator at 10.0.2.2).
bool isDevHost(String host) {
  final h = host.toLowerCase();
  return h == 'localhost' || h.endsWith('.localhost') || h == '127.0.0.1' || h == '::1' || h == '[::1]' || h == '10.0.2.2';
}

/// Whether a `preview?site=` link may start a preview session at all.
bool previewSiteAllowed(String site, {required bool isRelease, String ownSite = AppConfig.siteUrl}) {
  final origin = httpOriginOf(site);
  if (origin == null) return false;
  if (origin == httpOriginOf(ownSite)) return true;
  if (isRelease) return false;
  final u = Uri.parse(site.trim());
  return u.scheme.toLowerCase() == 'https' || isDevHost(u.host);
}

String _trimSlash(String s) => s.endsWith('/') ? s.substring(0, s.length - 1) : s;

/// true when [site] is exactly this build's store (same origin AND same path prefix).
bool isOwnSite(String site, {String ownSite = AppConfig.siteUrl}) {
  final a = Uri.tryParse(_trimSlash(site.trim()));
  final b = Uri.tryParse(_trimSlash(ownSite.trim()));
  if (a == null || b == null || httpOriginOf(site) == null) return false;
  return a.origin == b.origin && _trimSlash(a.path) == _trimSlash(b.path);
}

/// Requests a preview of ANOTHER site may send there: GET /bootstrap, /screens/{slug} and /preview/poll only.
bool foreignPreviewPathAllowed(String method, String path) {
  if (method.toUpperCase() != 'GET') return false;
  final p = path.split('?').first;
  if (p.contains('..') || p.contains('//')) return false;
  if (p == '/bootstrap' || p == '/preview/poll') return true;
  return RegExp(r'^/screens/[^/]+$').hasMatch(p);
}
