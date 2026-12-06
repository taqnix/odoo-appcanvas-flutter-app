// App-level security UI: the preview confirmation dialog (H1), the release-build "insecure configuration" screen (L3)
// and the one-time notice when the keychain is unavailable (L5). Strings are local to this file (en + ar).
import 'package:flutter/material.dart';

import '../app/config.dart';
import '../core/preview_policy.dart';
import '../core/strings.dart';
import '../engine/app_icons.dart';

const Map<String, Map<String, String>> kSecurityStrings = {
  'en': {
    'previewTitle': 'Preview unpublished design?',
    'previewBody': 'Preview unpublished design from {host}? Only continue if you opened this link from your own store designer.',
    'previewOpen': 'Preview',
    'previewCancel': 'Cancel',
    'previewBlocked': 'This preview link is not allowed.',
    'insecureTitle': 'Insecure configuration',
    'insecureBody': 'This build connects to its store over plain http, which is not allowed in release builds. Rebuild with an https SITE_URL.',
    'keychainNotice': 'You may need to sign in again next time.',
  },
  'ar': {
    'previewTitle': 'معاينة تصميم غير منشور؟',
    'previewBody': 'هل تريد معاينة تصميم غير منشور من {host}؟ تابع فقط إذا فتحت هذا الرابط من مصمم متجرك.',
    'previewOpen': 'معاينة',
    'previewCancel': 'إلغاء',
    'previewBlocked': 'رابط المعاينة هذا غير مسموح.',
    'insecureTitle': 'إعداد غير آمن',
    'insecureBody': 'هذا الإصدار يتصل بالمتجر عبر http غير المشفّر، وهذا غير مسموح في إصدارات النشر. أعد البناء باستخدام SITE_URL يبدأ بـ https.',
    'keychainNotice': 'قد تحتاج إلى تسجيل الدخول مرة أخرى في المرة القادمة.',
  },
};

/// `host[:port]` shown in the preview dialog.
String previewHostLabel(String site) {
  final u = Uri.tryParse(site.trim());
  if (u == null || u.host.isEmpty) return site;
  return u.hasPort ? '${u.host}:${u.port}' : u.host;
}

/// Asks before a preview link takes over the app. Cancel is the default (focused, and what a dismissal means).
Future<bool> confirmPreview(BuildContext context, String site) async {
  final ok = await showDialog<bool>(
    context: context,
    useRootNavigator: true,
    builder: (dialogContext) => AlertDialog(
      title: Text(tr(dialogContext, kSecurityStrings, 'previewTitle')),
      content: Text(tr(dialogContext, kSecurityStrings, 'previewBody', args: {'host': previewHostLabel(site)})),
      actions: [
        TextButton(
          key: const ValueKey('preview-confirm'),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(tr(dialogContext, kSecurityStrings, 'previewOpen')),
        ),
        FilledButton(
          key: const ValueKey('preview-cancel'),
          autofocus: true,
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(tr(dialogContext, kSecurityStrings, 'previewCancel')),
        ),
      ],
    ),
  );
  return ok == true;
}

/// L3: release builds refuse a plain-http store unless built with `--dart-define=ALLOW_INSECURE_HTTP=true`.
bool insecureSiteBlocked({required bool isRelease, String siteUrl = AppConfig.siteUrl, bool allowInsecure = AppConfig.allowInsecureHttp}) {
  if (!isRelease || allowInsecure) return false;
  final u = Uri.tryParse(siteUrl.trim());
  return u == null || u.scheme.toLowerCase() != 'https' || httpOriginOf(siteUrl) == null;
}

/// Clear error screen shown instead of the app when [insecureSiteBlocked] (never a crash).
class InsecureConfigApp extends StatelessWidget {
  const InsecureConfigApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Builder(
          builder: (context) => Scaffold(
            body: SafeArea(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(mainAxisSize: MainAxisSize.min, spacing: 12, children: [
                    const AppIcon(AppIcons.gppBadOutlined, size: 56),
                    Text(tr(context, kSecurityStrings, 'insecureTitle'), textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge),
                    Text(tr(context, kSecurityStrings, 'insecureBody'), textAlign: TextAlign.center),
                  ]),
                ),
              ),
            ),
          ),
        ),
      );
}
