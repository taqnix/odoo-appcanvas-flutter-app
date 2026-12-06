// In-app banner for notifications received while the app is open. The ENGINE wraps the app with it
// (`MaterialApp.builder: (context, child) => PushBannerHost(child: child!)`). Tapping it routes the deep link.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../engine/contracts.dart';
import '../providers.dart';
import '../strings.dart';
import 'push_gateway.dart';
import '../../engine/app_icons.dart';

const _s = {
  'en': {'push.dismiss': 'Dismiss notification', 'push.open': 'Open notification'},
  'ar': {'push.dismiss': 'إغلاق الإشعار', 'push.open': 'فتح الإشعار'},
};

class PushBannerHost extends ConsumerStatefulWidget {
  const PushBannerHost({super.key, required this.child, this.duration = const Duration(seconds: 6)});
  final Widget child;
  final Duration duration;

  @override
  ConsumerState<PushBannerHost> createState() => _PushBannerHostState();
}

class _PushBannerHostState extends ConsumerState<PushBannerHost> {
  StreamSubscription<PushMessage>? _sub;
  PushMessage? _message;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _sub = ref.read(pushServiceProvider).foreground.listen(_show);
  }

  void _show(PushMessage m) {
    if (!mounted || (m.title.isEmpty && m.body.isEmpty)) return;
    _timer?.cancel();
    setState(() => _message = m);
    _timer = Timer(widget.duration, _hide);
  }

  void _hide() {
    _timer?.cancel();
    if (mounted) setState(() => _message = null);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final m = _message;
    return Stack(
      children: [
        widget.child,
        if (m != null)
          PositionedDirectional(
            top: 0,
            start: 0,
            end: 0,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 12, 0),
                child: _Banner(
                  message: m,
                  onTap: () {
                    _hide();
                    ref.read(pushServiceProvider).openMessage(m);
                  },
                  onClose: _hide,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.message, required this.onTap, required this.onClose});
  final PushMessage message;
  final VoidCallback onTap;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).extension<TokenExtension>()?.set;
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final fg = t?.textColor ?? scheme.onSurface;
    return Semantics(
      container: true,
      liveRegion: true,
      button: true,
      label: tr(context, _s, 'push.open'),
      child: Material(
        color: t?.surface ?? scheme.surfaceContainerHigh,
        elevation: 6,
        borderRadius: BorderRadius.circular(t?.cardRadius ?? 14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 4, 12),
            child: Row(
              children: [
                AppIcon(AppIcons.notificationsActiveOutlined, color: t?.primary ?? scheme.primary),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (message.title.isNotEmpty) Text(message.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: text.titleSmall?.copyWith(color: fg)),
                      if (message.body.isNotEmpty) Text(message.body, maxLines: 2, overflow: TextOverflow.ellipsis, style: text.bodySmall?.copyWith(color: t?.textMuted ?? fg)),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: tr(context, _s, 'push.dismiss'),
                  constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                  icon: AppIcon(AppIcons.close, color: t?.textMuted ?? fg),
                  onPressed: onClose,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
