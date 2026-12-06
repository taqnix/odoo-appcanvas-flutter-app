// docs/ENGINE.md §7: bound URLs are re-checked after expression substitution. Links may only use the SPEC §5 schemes;
// media (images, video, lottie, webview) only http(s). Anything else is dropped (and logged once).
import 'package:flutter/foundation.dart';

const Set<String> kLinkSchemes = {'https', 'http', 'tel', 'mailto', 'sms', 'whatsapp'};
const Set<String> kMediaSchemes = {'https', 'http'};

final Set<String> _logged = {};

Uri? _parse(String? url, Set<String> schemes) {
  if (url == null) return null;
  final s = url.trim();
  if (s.isEmpty) return null;
  final u = Uri.tryParse(s);
  if (u == null || !schemes.contains(u.scheme.toLowerCase())) {
    if (_logged.add(s) && kDebugMode) debugPrint('[appcanvas] blocked url "$s"');
    return null;
  }
  if ((u.scheme == 'http' || u.scheme == 'https') && u.host.isEmpty) return null;
  return u;
}

/// A link allowed for openUrl / share / social links, or null.
Uri? safeLinkUri(String? url) => _parse(url, kLinkSchemes);

/// An http(s) media URL, or null.
String? safeMediaUrl(String? url) => _parse(url, kMediaSchemes)?.toString();

/// https only (webview).
String? safeHttpsUrl(String? url) {
  final u = _parse(url, const {'https'});
  return u?.toString();
}
