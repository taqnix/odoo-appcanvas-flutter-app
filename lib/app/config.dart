/// Build-time configuration. White-label builds override with `--dart-define=SITE_URL=https://shop.example.com`.
class AppConfig {
  const AppConfig._();

  /// Odoo site root WITHOUT trailing slash. The iOS simulator reaches the Mac at localhost; the Android emulator needs
  /// `--dart-define=SITE_URL=http://10.0.2.2:8071`.
  static const siteUrl = String.fromEnvironment('SITE_URL', defaultValue: 'http://localhost:8071');

  /// REST base: a PATH appended to [siteUrl] (the addon serves `<SITE_URL>/appcanvas/v1/...`). Override it with
  /// `--dart-define=REST_BASE=/appcanvas/v1` only when the API is mounted somewhere else (for example behind a proxy prefix).
  static const restBase = String.fromEnvironment('REST_BASE', defaultValue: '/appcanvas/v1');

  /// Deep-link scheme (matches the addon setting `app_scheme`).
  static const scheme = String.fromEnvironment('APP_SCHEME', defaultValue: 'appcanvas');

  static const apiBase = '$siteUrl$restBase';

  /// Release builds refuse a plain-http SITE_URL (error screen at startup) unless `--dart-define=ALLOW_INSECURE_HTTP=true`.
  static const allowInsecureHttp = bool.fromEnvironment('ALLOW_INSECURE_HTTP');

  /// Engine version this build implements (compared with release.minEngine).
  static const engineVersion = 1;
}
