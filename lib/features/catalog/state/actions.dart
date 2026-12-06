// Cross-area calls shared by the catalog blocks (cart, wishlist, login gate) with the app's feedback conventions.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/common.dart';
import '../../../core/providers.dart';
import '../../../engine/contracts.dart';
import '../catalog_strings.dart';

String errorText(BuildContext context, Object e) => e is ApiException && e.message.isNotEmpty ? e.message : ct(context, 'genericError');

/// Adds a line to the server cart: haptic + toast + `add_to_cart` analytics. Returns false (after an error toast) on failure.
Future<bool> addToCart(BuildContext context, WidgetRef ref, NodeContext n, {required int productId, int variationId = 0, int quantity = 1, Map<String, String> attributes = const {}, bool toast = true}) async {
  try {
    await ref.read(cartProvider.notifier).add(productId: productId, variationId: variationId, quantity: quantity, attributes: attributes);
    HapticFeedback.lightImpact();
    n.track('add_to_cart', props: {'productId': productId, if (variationId > 0) 'variationId': variationId, 'quantity': quantity});
    if (toast && context.mounted) showToast(context, ct(context, 'added'), tone: 'success');
    return true;
  } catch (e) {
    if (context.mounted) showToast(context, errorText(context, e), tone: 'error');
    return false;
  }
}

/// Optimistic wishlist toggle (guests keep ids on the device). Error → toast; the controller rolls back.
Future<void> toggleWishlist(BuildContext context, WidgetRef ref, NodeContext n, int productId) async {
  HapticFeedback.selectionClick();
  try {
    final now = await ref.read(wishlistProvider.notifier).toggle(productId);
    if (now) n.track('wishlist_add', props: {'productId': productId});
  } catch (e) {
    if (context.mounted) showToast(context, errorText(context, e), tone: 'error');
  }
}

/// Opens the login modal for guests; true when a user is signed in afterwards.
Future<bool> ensureLoggedIn(BuildContext context, WidgetRef ref) async {
  if (ref.read(authProvider).isLoggedIn) return true;
  await context.nav.modal<Object?>('login');
  return ref.read(authProvider).isLoggedIn;
}

/// Runs the node's `action` prop (or node action) when set, else [fallback].
void runOr(NodeContext n, VoidCallback fallback) {
  final a = n.action('action') ?? n.node.action;
  if (a != null && a.isNotEmpty) {
    n.run(a);
  } else {
    fallback();
  }
}
