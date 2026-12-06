// Commerce-local state shared between the cart, checkout and order blocks.
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/checkout.dart';
import '../../core/models/order.dart';
import '../../core/providers.dart';
import '../../engine/contracts.dart';

/// `GET /checkout` (fields, countries, gateways …). Auto-disposed so every checkout visit sees fresh settings.
final checkoutInfoProvider = FutureProvider.autoDispose<CheckoutInfo>((ref) => ref.watch(checkoutRepositoryProvider).info());

/// The order the checkout just created (lets order.success render for guests, who cannot read `/me/orders`).
final lastPlacedOrderProvider = StateProvider<Order?>((ref) => null);

/// Opens the `login` screen as a modal when nobody is signed in; true when a user is signed in afterwards.
Future<bool> ensureSignedIn(BuildContext context, WidgetRef ref) async {
  if (ref.read(authProvider).isLoggedIn) return true;
  final nav = context.nav;
  final container = ProviderScope.containerOf(context, listen: false);
  await nav.modal<Object?>('login');
  return container.read(authProvider).isLoggedIn;
}
