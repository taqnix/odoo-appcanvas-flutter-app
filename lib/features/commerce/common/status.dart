// Order status → tone/label mapping (pure; mirrors STATUS_TONE of the designer's system renderer).
import 'package:flutter/widgets.dart';

import '../../../engine/contracts.dart';
import '../strings.dart';

enum StatusTone { primary, success, warning, error, muted }

/// Order status key (a leading `wc-` is tolerated) → pill tone.
StatusTone statusTone(String status) {
  switch (normalizeStatus(status)) {
    case 'processing':
      return StatusTone.primary;
    case 'completed':
      return StatusTone.success;
    case 'on-hold':
      return StatusTone.warning;
    case 'cancelled':
    case 'failed':
      return StatusTone.error;
    default:
      return StatusTone.muted;
  }
}

String normalizeStatus(String status) {
  final s = status.trim().toLowerCase();
  return s.startsWith('wc-') ? s.substring(3) : s;
}

Color statusColor(TokenSet t, StatusTone tone) => switch (tone) {
      StatusTone.primary => t.primary,
      StatusTone.success => t.success,
      StatusTone.warning => t.warning,
      StatusTone.error => t.error,
      StatusTone.muted => t.textMuted,
    };

/// Filter chips shown by order.list (empty string = all).
const orderStatusFilters = ['', 'pending', 'processing', 'on-hold', 'completed', 'cancelled'];

/// Every order status key the `orders` screen's `status` param (and `order.list`) accepts. `refunded` / `failed` have no standing
/// chip: a link that asks for them adds one (docs/ACCOUNT_LAYOUTS.md §6).
const orderStatusParams = ['pending', 'processing', 'on-hold', 'completed', 'cancelled', 'refunded', 'failed'];

/// The screen param `status` (`processing`, `wc-processing`, any case) -> a known status, else '' (= all orders).
String orderStatusParam(Object? v) {
  if (v is! String) return '';
  final s = normalizeStatus(v);
  return orderStatusParams.contains(s) ? s : '';
}

/// Fallback label when the server sent none.
String statusLabel(BuildContext context, String status) {
  final s = normalizeStatus(status);
  if (s.isEmpty) return ct(context, 'orders.all');
  final label = ct(context, 'status.$s');
  return label == 'status.$s' ? s : label;
}
