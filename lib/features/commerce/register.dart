import '../../engine/contracts.dart';
import 'cart/cart_coupon.dart';
import 'cart/cart_free_shipping.dart';
import 'cart/cart_items.dart';
import 'cart/cart_shipping.dart';
import 'cart/cart_totals.dart';
import 'checkout/checkout_flow.dart';
import 'checkout/checkout_summary.dart';
import 'orders/order_detail.dart';
import 'orders/order_list.dart';
import 'orders/order_success.dart';

/// Registers this workstream's blocks (see the component list in docs/FLUTTER_BUILD.md).
void registerCommerceBlocks(NodeRegistry registry) {
  registry
    ..register('cart.items', buildCartItems)
    ..register('cart.coupon', buildCartCoupon)
    ..register('cart.shipping', buildCartShipping)
    ..register('cart.freeShipping', buildCartFreeShipping)
    ..register('cart.totals', buildCartTotals)
    ..register('cart.checkoutButton', buildCheckoutButton)
    ..register('checkout.flow', buildCheckoutFlow)
    ..register('checkout.summary', buildCheckoutSummary)
    ..register('order.success', buildOrderSuccess)
    ..register('order.list', buildOrderList)
    ..register('order.detail', buildOrderDetail);
}

/// Component types rendered by the commerce workstream.
const commerceBlockTypes = [
  'cart.items', 'cart.coupon', 'cart.shipping', 'cart.freeShipping', 'cart.totals', 'cart.checkoutButton',
  'checkout.flow', 'checkout.summary', 'order.success', 'order.list', 'order.detail',
];
