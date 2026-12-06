// order.list — the signed-in shopper's orders: status filter chips, paged list (infinite scroll), pull-to-refresh.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/order.dart';
import '../../../core/providers.dart';
import '../../../engine/contracts.dart';
import '../commerce_providers.dart';
import '../common/status.dart';
import '../common/ui.dart';
import '../strings.dart';
import '../../../engine/app_icons.dart';

Widget buildOrderList(BuildContext context, NodeContext n) =>
    n.styled(OrderListView(showStatusFilter: n.flag('showStatusFilter', fallback: true), initialStatus: orderStatusParam(n.scope('params.status'))));

class OrderListView extends ConsumerStatefulWidget {
  const OrderListView({super.key, this.showStatusFilter = true, this.perPage = 10, this.initialStatus = ''});
  final bool showStatusFilter;
  final int perPage;
  /// the `orders` screen's `status` param (docs/ACCOUNT_LAYOUTS.md §6): preselects that filter and shows the filter bar even when
  /// [showStatusFilter] is off; '' = all
  final String initialStatus;
  @override
  ConsumerState<OrderListView> createState() => _OrderListViewState();
}

class _OrderListViewState extends ConsumerState<OrderListView> {
  final List<Order> _items = [];
  late String _status = widget.initialStatus;
  int _page = 0;
  bool _hasMore = true;
  bool _loading = false;
  bool _loadingMore = false;
  Object? _error;
  Object? _moreError;
  int _generation = 0;
  ScrollPosition? _outer;
  final ScrollController _own = ScrollController();

  @override
  void initState() {
    super.initState();
    _own.addListener(() => _maybeLoadMore(_own.position));
    if (ref.read(authProvider).isLoggedIn) {
      _loading = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_reload()));
    }
  }

  @override
  void didUpdateWidget(OrderListView old) {
    super.didUpdateWidget(old);
    if (old.initialStatus != widget.initialStatus) _filter(widget.initialStatus);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final pos = Scrollable.maybeOf(context)?.position;
    if (pos != _outer) {
      _outer?.removeListener(_onOuterScroll);
      _outer = pos?..addListener(_onOuterScroll);
    }
  }

  @override
  void dispose() {
    _outer?.removeListener(_onOuterScroll);
    _own.dispose();
    super.dispose();
  }

  void _onOuterScroll() {
    final pos = _outer;
    if (pos != null) _maybeLoadMore(pos);
  }

  /// Keeps paging while the loaded orders do not fill the screen (no scroll event would ever arrive).
  void _fillViewport() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final pos = _outer ?? (_own.hasClients ? _own.position : null);
      if (pos != null) _maybeLoadMore(pos);
    });
  }

  void _maybeLoadMore(ScrollPosition pos) {
    if (pos.hasContentDimensions && pos.extentAfter < 400) unawaited(_loadMore());
  }

  Future<void> _reload() async {
    final gen = ++_generation;
    setState(() {
      _loading = _items.isEmpty;
      _error = null;
      _moreError = null;
    });
    try {
      final page = await ref.read(ordersRepositoryProvider).list(page: 1, perPage: widget.perPage, status: _status.isEmpty ? null : _status);
      if (!mounted || gen != _generation) return;
      setState(() {
        _items
          ..clear()
          ..addAll(page.items);
        _page = page.page;
        _hasMore = page.hasMore;
        _loading = false;
      });
      _fillViewport();
    } catch (e) {
      if (!mounted || gen != _generation) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loading || _loadingMore || !_hasMore || _error != null || _moreError != null) return;
    final gen = _generation;
    setState(() => _loadingMore = true);
    try {
      final page = await ref.read(ordersRepositoryProvider).list(page: _page + 1, perPage: widget.perPage, status: _status.isEmpty ? null : _status);
      if (!mounted || gen != _generation) return;
      final known = {for (final o in _items) o.id};
      setState(() {
        _items.addAll(page.items.where((o) => !known.contains(o.id)));
        _page = page.page;
        _hasMore = page.hasMore;
      });
      _fillViewport();
    } catch (e) {
      if (mounted && gen == _generation) _moreError = e;
    } finally {
      if (mounted && gen == _generation) setState(() => _loadingMore = false);
    }
  }

  void _filter(String status) {
    if (status == _status) return;
    setState(() {
      _status = status;
      _items.clear();
      _hasMore = true;
      _page = 0;
    });
    unawaited(_reload());
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AuthState>(authProvider, (prev, next) {
      if (next.isLoggedIn && !(prev?.isLoggedIn ?? false)) {
        unawaited(_reload());
      } else if (!next.isLoggedIn) {
        setState(_items.clear);
      }
    });
    final auth = ref.watch(authProvider);
    if (!auth.isLoggedIn) {
      return EmptyState(
        icon: AppIcons.receiptLongOutlined,
        title: ct(context, 'orders.signinTitle'),
        message: ct(context, 'orders.signinText'),
        cta: ct(context, 'orders.signin'),
        onCta: () => unawaited(ensureSignedIn(context, ref)),
      );
    }
    final children = <Widget>[
      if (widget.showStatusFilter || widget.initialStatus.isNotEmpty) ...[_chips(), const SizedBox(height: 12)],
      ..._body(),
    ];
    return LayoutBuilder(builder: (context, constraints) {
      // Inside the screen's scroll view: a plain column (the engine owns pull-to-refresh, we follow its scroll for paging).
      // As the bounded body of a non-scrolling screen: our own list with pull-to-refresh.
      if (_outer != null || !constraints.hasBoundedHeight) {
        return Padding(padding: const EdgeInsetsDirectional.symmetric(vertical: 16), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children));
      }
      return RefreshIndicator(
        color: context.tokens.primary,
        onRefresh: _reload,
        child: ListView(controller: _own, physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsetsDirectional.symmetric(vertical: 16), children: children),
      );
    });
  }

  Widget _chips() {
    final t = context.tokens;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          // the standing filters, plus the one a link asked for when it has no chip of its own (refunded / failed)
          for (final s in [...orderStatusFilters, if (widget.initialStatus.isNotEmpty && !orderStatusFilters.contains(widget.initialStatus)) widget.initialStatus])
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: Semantics(
                selected: s == _status,
                button: true,
                child: InkWell(
                  onTap: () => _filter(s),
                  borderRadius: BorderRadius.circular(999),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: kTap),
                    padding: const EdgeInsetsDirectional.symmetric(horizontal: 14),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: s == _status ? t.primary : t.background,
                      border: Border.all(color: s == _status ? t.primary : t.border),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(statusLabel(context, s), style: textOf(context, 'label', color: s == _status ? t.onPrimary : t.textColor)),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  List<Widget> _body() {
    if (_loading && _items.isEmpty) return const [SkeletonList(rows: 3, thumb: 44)];
    if (_error != null && _items.isEmpty) return [ErrorRetry(message: ct(context, 'orders.loadError'), onRetry: _reload)];
    if (_items.isEmpty) return [EmptyState(icon: AppIcons.receiptLongOutlined, title: ct(context, 'orders.empty'), message: ct(context, 'orders.emptyText'), cta: ct(context, 'cart.continue'), onCta: () => context.nav.open('home'))];
    return [
      for (final o in _items) Padding(padding: const EdgeInsetsDirectional.only(bottom: 10), child: OrderCard(order: o)),
      if (_loadingMore)
        Padding(padding: const EdgeInsetsDirectional.all(12), child: Center(child: CircularProgressIndicator(color: context.tokens.primary)))
      else if (_moreError != null)
        InlineBanner(text: errorText(context, _moreError!), action: ct(context, 'retry'), onAction: () {
          setState(() => _moreError = null);
          unawaited(_loadMore());
        })
      else if (_hasMore)
        Center(child: TextButton(onPressed: _loadMore, style: TextButton.styleFrom(minimumSize: const Size(kTap, kTap)), child: Text(ct(context, 'orders.loadMore')))),
    ];
  }
}

class OrderCard extends StatelessWidget {
  const OrderCard({super.key, required this.order});
  final Order order;
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final thumbs = order.items.take(4).toList();
    final extra = order.items.length - thumbs.length;
    final count = order.items.fold<int>(0, (s, i) => s + i.qty);
    return Material(
      color: t.surface,
      borderRadius: BorderRadius.circular(t.cardRadius),
      child: InkWell(
        borderRadius: BorderRadius.circular(t.cardRadius),
        onTap: () => context.nav.open('order', params: {'id': order.id}),
        child: Padding(
          padding: const EdgeInsetsDirectional.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: Text(ct(context, 'orders.order', {'number': order.number}), style: textOf(context, 'subtitle', weight: FontWeight.w600))),
                  const SizedBox(width: 8),
                  Flexible(child: StatusPill(status: order.status, label: order.statusLabel)),
                ],
              ),
              if (thumbs.isNotEmpty) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final i in thumbs) CommerceImage(image: i.image, size: 44, radius: 8),
                    if (extra > 0)
                      Container(
                        width: 44,
                        height: 44,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: t.surfaceAlt, borderRadius: BorderRadius.circular(8)),
                        child: Text('+$extra', style: textOf(context, 'label', color: t.textMuted)),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      [formatDate(context, order.date), cn(context, 'orders.items', count)].where((s) => s.isNotEmpty).join(' · '),
                      style: textOf(context, 'bodySmall', color: t.textMuted),
                    ),
                  ),
                  Text(order.f('total'), style: textOf(context, 'bodySmall', weight: FontWeight.w700)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
