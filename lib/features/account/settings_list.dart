// settings.list — language, appearance, push toggle, rate the app, app version, delete account (rows hidden per props).
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../core/json.dart';
import '../../core/providers.dart';
import '../../engine/contracts.dart';
import 'account_strings.dart';
import 'profile_form.dart';
import '../../engine/app_icons.dart';

Widget buildSettingsList(BuildContext context, NodeContext n) => n.styled(SettingsList(
      language: n.flag('language', fallback: true),
      theme: n.flag('theme', fallback: true),
      notifications: n.flag('notifications', fallback: true),
      rateApp: n.flag('rateApp'),
      deleteAccount: n.flag('deleteAccount', fallback: true),
      version: n.flag('version', fallback: true),
      licences: n.flag('licences', fallback: true),
      scopeLanguages: n.scope('app.languages'),
    ));

/// "1.2.0 (34)" — empty when the platform cannot tell.
final appVersionLabelProvider = FutureProvider<String>((ref) async {
  try {
    final info = await PackageInfo.fromPlatform();
    return info.buildNumber.isEmpty ? info.version : '${info.version} (${info.buildNumber})';
  } catch (_) {
    return '';
  }
});

class LanguageOption {
  const LanguageOption(this.code, this.label);
  final String code;
  final String label;
}

/// Supported languages from the release (`languages.supported`), else from an `app.languages` scope value.
List<LanguageOption> releaseLanguages(JsonMap release, [Object? scopeValue]) {
  final fromRelease = asMapList(asMap(release['languages'])['supported']);
  final list = fromRelease.isNotEmpty ? fromRelease : asMapList(scopeValue is Map ? scopeValue['supported'] : scopeValue);
  return [for (final l in list) if (str(l['code']).isNotEmpty) LanguageOption(str(l['code']), str(l['label'], str(l['code'])))];
}

class SettingsList extends ConsumerStatefulWidget {
  const SettingsList({super.key, this.language = true, this.theme = true, this.notifications = true, this.rateApp = false, this.deleteAccount = true, this.version = true, this.licences = true, this.scopeLanguages});
  final bool language;
  final bool theme;
  final bool notifications;
  final bool rateApp;
  final bool deleteAccount;
  final bool version;
  /// "Open source licences": Flutter's licence page with every package the app uses (a legal notice)
  final bool licences;
  final Object? scopeLanguages;

  @override
  ConsumerState<SettingsList> createState() => _SettingsListState();
}

class _SettingsListState extends ConsumerState<SettingsList> {
  bool? _push;

  Future<void> _pickLanguage(List<LanguageOption> langs) async {
    final current = ref.read(languageProvider);
    final picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: RadioGroup<String>(
          groupValue: current,
          onChanged: (v) => Navigator.of(c).pop(v),
          child: ListView(
            shrinkWrap: true,
            children: [for (final l in langs) RadioListTile<String>(key: ValueKey('settings.lang.${l.code}'), value: l.code, title: Text(l.label))],
          ),
        ),
      ),
    );
    if (picked != null && picked != current) ref.read(languageProvider.notifier).state = picked;
  }

  Future<void> _pickTheme() async {
    final current = ref.read(themeModeProvider);
    final picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: RadioGroup<String>(
          groupValue: current,
          onChanged: (v) => Navigator.of(c).pop(v),
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final m in const ['system', 'light', 'dark']) RadioListTile<String>(key: ValueKey('settings.theme.$m'), value: m, title: Text(at(c, 'set.theme.$m'))),
            ],
          ),
        ),
      ),
    );
    if (picked != null) ref.read(themeModeProvider.notifier).state = picked;
  }

  Future<void> _togglePush(bool on) async {
    setState(() => _push = on);
    try {
      await ref.read(pushServiceProvider).setEnabled(on);
    } catch (e) {
      if (!mounted) return;
      setState(() => _push = !on);
      showToast(context, errorText(context, e), tone: 'error');
    }
  }

  /// Flutter's licence page (every package's licence from the LicenseRegistry), titled with the app name.
  void _openLicences() {
    final release = ref.read(releaseConfigProvider);
    final name = str(asMap(release['app'])['name'], str(asMap(release['store'])['name']));
    showLicensePage(context: context, applicationName: name.isEmpty ? null : name, applicationVersion: ref.read(appVersionLabelProvider).valueOrNull);
  }

  Future<void> _deleteAccount() async {
    final deleted = await showDialog<bool>(context: context, builder: (_) => const DeleteAccountDialog());
    if (deleted == true && mounted) {
      showToast(context, at(context, 'delete.done'));
      context.nav.replace('account');
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final release = ref.watch(releaseConfigProvider);
    final auth = ref.watch(authProvider);
    final langs = releaseLanguages(release, widget.scopeLanguages);
    final lang = ref.watch(languageProvider);
    final themeMode = ref.watch(themeModeProvider);
    final darkPolicy = str(asMap(release['features'])['darkMode'], 'user');
    final storeUrls = asMap(asMap(release['update'])['storeUrls']);
    final storeUrl = str(storeUrls[defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android']);
    final push = ref.watch(pushServiceProvider);
    final pushOn = _push ?? push.enabled;
    final version = widget.version ? ref.watch(appVersionLabelProvider).valueOrNull ?? '' : '';
    final titleStyle = t.text('body').copyWith(color: t.textColor);
    final valueStyle = t.text('bodySmall').copyWith(color: t.textMuted);
    Widget tile({required Key key, required NamedIcon icon, required String title, String? value, VoidCallback? onTap, Widget? trailing, Color? color}) => ListTile(
          key: key,
          minTileHeight: 52,
          // no side inset of its own: the screen region / node style supplies it
          contentPadding: EdgeInsetsDirectional.zero,
          leading: AppIcon(icon, color: color ?? t.textMuted),
          title: Text(title, style: titleStyle.copyWith(color: color ?? t.textColor)),
          trailing: trailing ?? (value == null ? null : ConstrainedBox(constraints: const BoxConstraints(maxWidth: 160), child: Text(value, style: valueStyle, overflow: TextOverflow.ellipsis, textAlign: TextAlign.end))),
          onTap: onTap,
        );
    final rows = <Widget>[
      if (widget.language && langs.length > 1)
        tile(
          key: const ValueKey('settings.language'),
          icon: AppIcons.language,
          title: at(context, 'set.language'),
          value: langs.where((l) => l.code == lang).firstOrNull?.label ?? lang,
          onTap: () => _pickLanguage(langs),
        ),
      if (widget.theme && darkPolicy != 'light' && darkPolicy != 'dark')
        tile(key: const ValueKey('settings.theme'), icon: AppIcons.darkModeOutlined, title: at(context, 'set.theme'), value: at(context, 'set.theme.$themeMode'), onTap: _pickTheme),
      if (widget.notifications)
        SwitchListTile.adaptive(
          key: const ValueKey('settings.push'),
          contentPadding: EdgeInsetsDirectional.zero,
          secondary: AppIcon(AppIcons.notificationsOutlined, color: t.textMuted),
          activeTrackColor: t.primary,
          title: Text(at(context, 'set.push'), style: titleStyle),
          subtitle: Text(at(context, 'set.pushHint'), style: valueStyle),
          value: pushOn,
          onChanged: _togglePush,
        ),
      if (widget.rateApp && storeUrl.startsWith('https://'))
        tile(key: const ValueKey('settings.rate'), icon: AppIcons.starOutline, title: at(context, 'set.rate'), onTap: () => context.nav.openUrl(storeUrl, inApp: false)),
      if (widget.version && version.isNotEmpty) tile(key: const ValueKey('settings.version'), icon: AppIcons.infoOutline, title: at(context, 'set.version'), value: version),
      if (widget.licences) tile(key: const ValueKey('settings.licences'), icon: AppIcons.descriptionOutlined, title: at(context, 'set.licences'), onTap: _openLicences),
      if (widget.deleteAccount && auth.isLoggedIn)
        tile(key: const ValueKey('settings.delete'), icon: AppIcons.deleteForeverOutlined, title: at(context, 'set.deleteAccount'), color: t.error, onTap: _deleteAccount),
    ];
    if (rows.isEmpty) return const SizedBox.shrink();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < rows.length; i++) ...[rows[i], if (i < rows.length - 1) Divider(height: 1, indent: 40, color: t.border)],
      ],
    );
  }
}
