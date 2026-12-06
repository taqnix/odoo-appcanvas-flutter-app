// `GET /me/summary` (docs/ACCOUNT_LAYOUTS.md §5): counts only, for the account page blocks (stats, order tracker, member-since).
import '../json.dart';

/// The seven order status keys of `orders.byStatus` (a leading `wc-` is tolerated).
const List<String> kSummaryStatuses = ['pending', 'processing', 'on-hold', 'completed', 'cancelled', 'refunded', 'failed'];

int _count(Object? v) {
  final n = intOf(v);
  return n < 0 ? 0 : n;
}

class AccountSummary {
  const AccountSummary({this.ordersTotal = 0, this.ordersByStatus = const {}, this.wishlist = 0, this.addresses = 0, this.notificationsUnread = 0, this.memberSince});

  final int ordersTotal;
  /// every key of [kSummaryStatuses] (missing = 0)
  final Map<String, int> ordersByStatus;
  final int wishlist;
  final int addresses;
  final int notificationsUnread;
  /// registration date (a calendar date, no time zone) or null when the server does not know it
  final DateTime? memberSince;

  /// Count of orders in [status] (a leading `wc-` and case are ignored; unknown statuses = 0).
  int ordersIn(String status) {
    final s = status.trim().toLowerCase();
    return ordersByStatus[s.startsWith('wc-') ? s.substring(3) : s] ?? 0;
  }

  /// Null when [json] is not a summary at all (not a map, or none of the known keys: an HTML page, a proxy answer, an old server's
  /// error object), so the caller can treat it as "unavailable" instead of showing zeros.
  static AccountSummary? tryParse(Object? json) {
    if (json is! Map) return null;
    final j = asMap(json);
    if (!const ['orders', 'wishlist', 'addresses', 'notifications', 'memberSince'].any(j.containsKey)) return null;
    final orders = asMap(j['orders']);
    final by = asMap(orders['byStatus']);
    final counts = {for (final s in kSummaryStatuses) s: 0};
    for (final e in by.entries) {
      var key = e.key.toString().trim().toLowerCase();
      if (key.startsWith('wc-')) key = key.substring(3);
      if (counts.containsKey(key)) counts[key] = _count(e.value);
    }
    // `notifications` is `{unread}`; a bare number is tolerated
    final notes = j['notifications'];
    final unread = notes is Map ? _count(notes['unread']) : _count(notes);
    final since = j['memberSince'] is String ? DateTime.tryParse((j['memberSince'] as String).trim()) : null;
    return AccountSummary(
      ordersTotal: _count(orders['total']),
      ordersByStatus: Map.unmodifiable(counts),
      wishlist: _count(j['wishlist']),
      addresses: _count(j['addresses']),
      notificationsUnread: unread,
      memberSince: since == null || since.year < 1970 ? null : since,
    );
  }
}
