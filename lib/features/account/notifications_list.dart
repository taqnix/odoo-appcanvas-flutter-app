// notifications.list — inbox (paginated), unread dots, mark read (single on tap / all), tap → deep link.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/deep_link.dart';
import '../../core/models/account.dart';
import '../../core/providers.dart';
import '../../engine/contracts.dart';
import 'account_strings.dart';
import 'widgets.dart';
import '../../engine/app_icons.dart';

Widget buildNotificationsList(BuildContext context, NodeContext n) => n.styled(const NotificationsList());

/// Routes an app deep link through the engine navigator.
void openDeepLink(BuildContext context, DeepLink link) {
  final nav = context.nav;
  final id = link.id;
  switch (link.kind) {
    case DeepLinkKind.product:
      if (id != null) nav.openProduct(id);
    case DeepLinkKind.category:
      if (id != null) nav.openCategory(id);
    case DeepLinkKind.order:
      if (id != null) nav.open('order', params: {'id': id});
    case DeepLinkKind.screen:
      final params = Map<String, Object?>.from(link.params)..remove('slug');
      nav.open(link.params['slug'] ?? '', params: params);
    case DeepLinkKind.search:
      nav.openSearch(link.params['q']);
    case DeepLinkKind.cart:
      nav.openCart();
    case DeepLinkKind.orderComplete:
    case DeepLinkKind.preview:
      break;
  }
}

String _formatDate(DateTime d, String? locale) {
  try {
    return DateFormat.yMMMd(locale).add_jm().format(d);
  } catch (_) {
    return DateFormat.yMMMd().add_jm().format(d);
  }
}

class NotificationsList extends ConsumerStatefulWidget {
  const NotificationsList({super.key});
  @override
  ConsumerState<NotificationsList> createState() => _NotificationsListState();
}

class _NotificationsListState extends ConsumerState<NotificationsList> {
  final List<AppNotification> _items = [];
  int _page = 0;
  bool _hasMore = true;
  bool _loading = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _loadMore();
  }

  Future<void> _reload() async {
    setState(() {
      _items.clear();
      _page = 0;
      _hasMore = true;
    });
    await _loadMore();
  }

  Future<void> _loadMore() async {
    if (_loading || !_hasMore || !ref.read(authProvider).isLoggedIn) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await ref.read(accountRepositoryProvider).notifications(page: _page + 1);
      if (!mounted) return;
      setState(() {
        _items.addAll(res.items);
        _page = res.page;
        _hasMore = res.hasMore;
      });
      final unread = res.extra['unread'];
      if (unread is num) _syncUnread(unread.toInt());
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _syncUnread(int unread) {
    final user = ref.read(authProvider).user;
    if (user != null && user.notificationsUnread != unread) ref.read(authProvider.notifier).setUser(user.copyWith(notificationsUnread: unread));
  }

  void _markLocal(bool Function(AppNotification) which) {
    setState(() {
      for (var i = 0; i < _items.length; i++) {
        final n = _items[i];
        if (!n.read && which(n)) _items[i] = AppNotification(id: n.id, title: n.title, body: n.body, data: n.data, read: true, createdAt: n.createdAt);
      }
    });
  }

  Future<void> _markAll() async {
    try {
      final unread = await ref.read(accountRepositoryProvider).markNotificationsRead(all: true);
      if (!mounted) return;
      _markLocal((_) => true);
      _syncUnread(unread);
    } catch (e) {
      if (mounted) showToast(context, errorText(context, e), tone: 'error');
    }
  }

  Future<void> _open(AppNotification n) async {
    if (!n.read) {
      _markLocal((x) => x.id == n.id);
      try {
        _syncUnread(await ref.read(accountRepositoryProvider).markNotificationsRead(ids: [n.id]));
      } catch (_) {
        // the dot is cleared locally; the server catches up on the next load
      }
    }
    final link = DeepLink.parse(n.data['link']);
    if (link != null && mounted) openDeepLink(context, link);
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authProvider);
    ref.listen(authProvider, (prev, next) {
      if (next.isLoggedIn && !(prev?.isLoggedIn ?? false)) _reload();
    });
    if (auth.status == AuthStatus.unknown) return const LoadingBox();
    if (!auth.isLoggedIn) return const SignInRequired();
    final t = context.tokens;
    if (_items.isEmpty) {
      if (_error != null) return ErrorRetry(error: _error!, onRetry: _reload);
      if (_loading) return const LoadingBox();
      return EmptyState(icon: AppIcons.notificationsNone, message: at(context, 'notif.empty'));
    }
    final anyUnread = _items.any((n) => !n.read);
    final locale = Localizations.maybeLocaleOf(context)?.toLanguageTag();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (anyUnread)
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton.icon(
              key: const ValueKey('notifications.markAll'),
              style: TextButton.styleFrom(minimumSize: const Size(44, 44), foregroundColor: t.primary),
              onPressed: _markAll,
              icon: const AppIcon(AppIcons.doneAll),
              label: Text(at(context, 'notif.markAll')),
            ),
          ),
        for (final n in _items)
          Semantics(
            button: true,
            label: n.read ? null : at(context, 'notif.unread'),
            child: InkWell(
              key: ValueKey('notification.${n.id}'),
              onTap: () => _open(n),
              child: Container(
                constraints: const BoxConstraints(minHeight: 56),
                padding: const EdgeInsetsDirectional.symmetric(vertical: 12), // no own side inset: the screen region pads (designer/templates)
                decoration: BoxDecoration(border: Border(bottom: BorderSide(color: t.border))),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsetsDirectional.only(top: 6, end: 12),
                      child: Container(
                        key: n.read ? null : ValueKey('notification.dot.${n.id}'),
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(shape: BoxShape.circle, color: n.read ? Colors.transparent : t.primary),
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (n.title.isNotEmpty) Text(n.title, style: t.text('subtitle').copyWith(color: t.textColor, fontWeight: n.read ? FontWeight.w400 : FontWeight.w600)),
                          if (n.body.isNotEmpty) Text(n.body, style: t.text('bodySmall').copyWith(color: t.textMuted)),
                          if (n.createdAt != null) Text(_formatDate(n.createdAt!, locale), style: t.text('caption').copyWith(color: t.textMuted)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        if (_error != null) ErrorRetry(error: _error!, onRetry: _loadMore),
        if (_hasMore && _error == null)
          Padding(
            padding: const EdgeInsetsDirectional.all(12),
            child: _loading
                ? Center(child: CircularProgressIndicator(color: t.primary))
                : TextButton(style: TextButton.styleFrom(minimumSize: const Size(44, 44), foregroundColor: t.primary), onPressed: _loadMore, child: Text(at(context, 'loadMore'))),
          ),
      ],
    );
  }
}
