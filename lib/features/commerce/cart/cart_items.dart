// cart.items — the cart lines (server-confirmed quantity changes, swipe to remove with undo, stock notes).
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/features.dart';
import '../../../core/json.dart';
import '../../../core/models/cart.dart';
import '../../../core/models/common.dart';
import '../../../core/providers.dart';
import '../../../engine/contracts.dart';
import '../../../core/strings.dart' show ltrIsolate;
import '../common/ui.dart';
import '../strings.dart';
import '../../../engine/app_icons.dart';

Widget buildCartItems(BuildContext context, NodeContext n) => n.styled(CartItemsView(
      compact: n.flag('compact'),
      showImage: n.flag('showImage', fallback: true),
      swipeToRemove: n.flag('swipeToRemove', fallback: true),
      layout: n.option('layout', fallback: 'list'),
      quantityStyle: n.option('quantityStyle', fallback: 'stepper'),
      showVariation: n.flag('showVariation', fallback: true),
      showSavings: n.flag('showSavings', fallback: true),
      moveToWishlist: n.flag('moveToWishlist'),
      emptySlot: n.slot('empty'),
    ));

/// Largest quantity a line may have (null = unlimited): the product limit and, unless backorders are allowed, stock.
int? lineMaxQty(CartItem item) {
  int? max = (item.maxQty != null && item.maxQty! > 0) ? item.maxQty : null;
  final stock = item.stockQuantity;
  if (!item.backorder && item.stockStatus != 'onbackorder' && stock != null && stock > 0) {
    max = max == null ? stock : math.min(max, stock);
  }
  return max;
}

class LineError {
  const LineError(this.message, {this.available, this.suggested});
  final String message;
  final int? available;
  final int? suggested;
  /// quantity the shopper can switch to with one tap
  int? get fix => suggested ?? ((available != null && available! > 0) ? available : null);
}

class CartItemsView extends ConsumerStatefulWidget {
  const CartItemsView({
    super.key,
    this.compact = false,
    this.showImage = true,
    this.swipeToRemove = true,
    this.layout = 'list',
    this.quantityStyle = 'stepper',
    this.showVariation = true,
    this.showSavings = true,
    this.moveToWishlist = false,
    this.emptySlot = const [],
  });
  final bool compact;
  final bool showImage;
  final bool swipeToRemove;

  /// list | cards (anything else is list)
  final String layout;

  /// stepper | pill | compact (anything else is stepper)
  final String quantityStyle;
  final bool showVariation;

  /// the crossed-out regular price and the "You save …" caption on sale lines (the unit-price row itself stays either way)
  final bool showSavings;

  /// "Save for later": moves the line to the wishlist
  final bool moveToWishlist;

  /// built nodes of the `empty` slot: shown instead of the built-in empty state when the cart is empty
  final List<Widget> emptySlot;
  @override
  ConsumerState<CartItemsView> createState() => _CartItemsViewState();
}

class _CartItemsViewState extends ConsumerState<CartItemsView> {
  final Set<String> _busy = {};
  final Map<String, LineError> _errors = {};

  Future<void> _refresh() async {
    try {
      await ref.read(cartProvider.notifier).refresh();
    } catch (_) {
      // the error state of the provider is rendered
    }
  }

  Future<void> _setQty(CartItem item, int qty) async {
    if (_busy.contains(item.key)) return;
    setState(() {
      _busy.add(item.key);
      _errors.remove(item.key);
    });
    try {
      await ref.read(cartProvider.notifier).setQuantity(item.key, qty);
    } on ApiException catch (e) {
      if (mounted) _errors[item.key] = LineError(errorText(context, e), available: intOrNull(e.data['available']), suggested: intOrNull(e.data['suggested']));
    } catch (e) {
      if (mounted) _errors[item.key] = LineError(errorText(context, e));
    } finally {
      if (mounted) setState(() => _busy.remove(item.key));
    }
  }

  Future<bool> _remove(CartItem item) async {
    if (_busy.contains(item.key)) return false;
    final notifier = ref.read(cartProvider.notifier);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final removedText = ct(context, 'cart.removed', {'name': item.name});
    final undoText = ct(context, 'cart.undo');
    setState(() {
      _busy.add(item.key);
      _errors.remove(item.key);
    });
    try {
      await notifier.remove(item.key);
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text(removedText),
          behavior: SnackBarBehavior.floating,
          action: SnackBarAction(label: undoText, onPressed: () => unawaited(_undo(notifier, messenger, item))),
        ));
      return true;
    } catch (e) {
      if (mounted) showToast(context, errorText(context, e), tone: 'error');
      return false;
    } finally {
      if (mounted) setState(() => _busy.remove(item.key));
    }
  }

  /// "Save for later": puts the product on the wishlist (guests keep the device list, merged at sign-in; a product that is already
  /// there stays) and then takes the line out of the cart. The line stays when the wishlist call fails.
  Future<bool> _saveForLater(CartItem item) async {
    if (_busy.contains(item.key)) return false;
    final notifier = ref.read(cartProvider.notifier);
    final wishlist = ref.read(wishlistProvider.notifier);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final savedText = ct(context, 'cart.savedForLater', {'name': item.name});
    final undoText = ct(context, 'cart.undo');
    setState(() {
      _busy.add(item.key);
      _errors.remove(item.key);
    });
    try {
      if (!ref.read(wishlistProvider).has(item.productId)) await wishlist.toggle(item.productId);
      await notifier.remove(item.key);
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text(savedText),
          behavior: SnackBarBehavior.floating,
          action: SnackBarAction(label: undoText, onPressed: () => unawaited(_undo(notifier, messenger, item))),
        ));
      return true;
    } catch (e) {
      if (mounted) showToast(context, errorText(context, e), tone: 'error');
      return false;
    } finally {
      if (mounted) setState(() => _busy.remove(item.key));
    }
  }

  static Future<void> _undo(CartController notifier, ScaffoldMessengerState messenger, CartItem item) async {
    try {
      // a line with a variation is re-added by `variationId` alone: its attributes here are display pairs (name → value), not slugs
      await notifier.add(productId: item.productId, variationId: item.variationId, quantity: item.qty, attributes: item.variationId > 0 ? const {} : {for (final a in item.attributes) a.name: a.value});
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message), behavior: SnackBarBehavior.floating));
    } catch (_) {
      // nothing to restore: the cart provider keeps the last good cart
    }
  }

  bool get _cards => widget.layout == 'cards';

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(cartProvider);
    final cart = async.valueOrNull;
    final pad = EdgeInsetsDirectional.symmetric(vertical: widget.compact ? 8 : 12);
    if (cart == null) {
      if (async.hasError) return Padding(padding: pad, child: ErrorRetry(message: ct(context, 'cart.loadError'), onRetry: _refresh));
      return Padding(padding: pad, child: SkeletonList(rows: 2, thumb: widget.compact ? 56 : 84));
    }
    if (cart.isEmpty) {
      // the designer's own empty state (the `empty` slot) wins over the built-in one
      if (widget.emptySlot.isNotEmpty) return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: widget.emptySlot);
      return EmptyState(
        icon: AppIcons.shoppingBagOutlined,
        title: ct(context, 'cart.empty.title'),
        message: ct(context, 'cart.empty.text'),
        cta: ct(context, 'cart.continue'),
        onCta: () => context.nav.open('home'),
      );
    }
    final t = context.tokens;
    return Padding(
      padding: pad,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final notice in cart.notices.where((x) => x.text.isNotEmpty))
            Padding(
              padding: const EdgeInsetsDirectional.only(bottom: 8),
              child: InlineBanner(text: notice.text, tone: switch (notice.type) { 'error' => 'error', 'success' => 'success', _ => 'info' }),
            ),
          for (var i = 0; i < cart.items.length; i++) ...[
            if (i > 0) (_cards ? SizedBox(height: widget.compact ? 8 : 12) : Divider(height: widget.compact ? 16 : 24, color: t.border)),
            _dismissible(cart.items[i], cart.currency),
          ],
        ],
      ),
    );
  }

  Widget _dismissible(CartItem item, CurrencyInfo currency) {
    final busy = _busy.contains(item.key);
    final t = context.tokens;
    // "Save for later" moves the line to the wishlist: not offered when the release switched the wishlist off
    final moveToWishlist = widget.moveToWishlist && ref.watch(appFeaturesProvider).wishlist;
    // list: a second swipe action; cards: a visible text button (swipe keeps removing)
    final swipeSave = moveToWishlist && !_cards;
    final line = CartLine(
      item: item,
      compact: widget.compact,
      showImage: widget.showImage,
      busy: busy,
      error: _errors[item.key],
      onQty: (q) => _setQty(item, q),
      onRemove: () => _remove(item),
      card: _cards,
      quantityStyle: widget.quantityStyle,
      showVariation: widget.showVariation,
      showSavings: widget.showSavings,
      currency: currency,
      onSaveForLater: moveToWishlist ? () => _saveForLater(item) : null,
      saveAsButton: moveToWishlist && _cards,
    );
    if (!widget.swipeToRemove && !swipeSave) return line;
    final radius = BorderRadius.circular(_cards ? t.radius('lg') : 12);
    Widget action(NamedIcon icon, Color color, AlignmentGeometry align) => Container(
          alignment: align,
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 20),
          decoration: BoxDecoration(color: color, borderRadius: radius),
          child: AppIcon(icon, color: t.onPrimary),
        );
    final remove = action(AppIcons.deleteOutline, t.error, AlignmentDirectional.centerEnd);
    final save = action(AppIcons.favoriteBorderRounded, t.primary, AlignmentDirectional.centerStart);
    return Dismissible(
      key: ValueKey('cart-line-${item.key}'),
      direction: busy
          ? DismissDirection.none
          : (widget.swipeToRemove && swipeSave ? DismissDirection.horizontal : (swipeSave ? DismissDirection.startToEnd : DismissDirection.endToStart)),
      confirmDismiss: (dir) => dir == DismissDirection.startToEnd ? _saveForLater(item) : _remove(item),
      // with two actions the primary background belongs to the start-to-end swipe (save), the secondary one to end-to-start (remove)
      background: widget.swipeToRemove && !swipeSave ? remove : save,
      secondaryBackground: widget.swipeToRemove && swipeSave ? remove : null,
      child: line,
    );
  }
}

class CartLine extends StatelessWidget {
  const CartLine({
    super.key,
    required this.item,
    required this.onQty,
    required this.onRemove,
    this.compact = false,
    this.showImage = true,
    this.busy = false,
    this.error,
    this.card = false,
    this.quantityStyle = 'stepper',
    this.showVariation = true,
    this.showSavings = true,
    this.currency = const CurrencyInfo(),
    this.onSaveForLater,
    this.saveAsButton = false,
  });
  final CartItem item;
  final bool compact;
  final bool showImage;
  final bool busy;
  final LineError? error;
  final ValueChanged<int> onQty;
  final VoidCallback onRemove;

  /// `layout: cards`: the line sits in a rounded surface card (radius lg, padding 12, 88 px image)
  final bool card;
  final String quantityStyle;
  final bool showVariation;

  /// the crossed-out regular price and the "You save …" caption (sale lines only)
  final bool showSavings;
  final CurrencyInfo currency;

  /// "Save for later" (moves the line to the wishlist); null = the block does not offer it
  final VoidCallback? onSaveForLater;

  /// draw it as a text button under the price (cards); otherwise it is only a swipe action / accessibility action
  final bool saveAsButton;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final size = compact ? 56.0 : (card ? 88.0 : 84.0);
    final price = item.unitPrice;
    final outOfStock = item.stockStatus == 'outofstock';
    final onBackorder = item.backorder || item.stockStatus == 'onbackorder';
    final err = error;
    final fix = err?.fix;
    final saving = showSavings ? item.saving : 0;
    final regular = price.regular;
    void openProduct() => context.nav.openProduct(item.productId);
    final body = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showImage) ...[
          Semantics(
            button: true,
            label: item.name,
            excludeSemantics: true,
            child: InkWell(onTap: openProduct, borderRadius: BorderRadius.circular(12), child: CommerceImage(image: item.image, size: size, radius: 12)),
          ),
          const SizedBox(width: 12),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: openProduct,
                      child: Padding(
                        padding: const EdgeInsetsDirectional.only(top: 4),
                        child: Text(item.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: textOf(context, 'bodySmall', weight: FontWeight.w600)),
                      ),
                    ),
                  ),
                  Semantics(
                    button: true,
                    label: ct(context, 'cart.remove', {'name': item.name}),
                    excludeSemantics: true,
                    child: InkWell(
                      onTap: busy ? null : onRemove,
                      borderRadius: BorderRadius.circular(999),
                      child: SizedBox(width: kTap, height: kTap, child: AppIcon(AppIcons.close, size: 18, color: t.textMuted)),
                    ),
                  ),
                ],
              ),
              if (showVariation && item.attributes.isNotEmpty)
                Text(item.attributes.map((a) => '${a.name}: ${a.value}').join(' · '), style: textOf(context, 'caption', color: t.textMuted)),
              if (!compact && price.fCurrent.isNotEmpty)
                Padding(
                  padding: const EdgeInsetsDirectional.only(top: 2),
                  child: Wrap(
                    spacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(ct(context, 'cart.each', {'price': price.fCurrent}), style: textOf(context, 'caption', color: t.textMuted)),
                      if (showSavings && price.onSale && (price.fRegular ?? '').isNotEmpty)
                        Text(price.fRegular!, style: textOf(context, 'caption', color: t.textMuted).copyWith(decoration: TextDecoration.lineThrough)),
                    ],
                  ),
                ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: compact && saving > 0 && regular != null
                        // compact has no unit-price row: the crossed-out line price sits beside the price instead
                        ? Wrap(
                            spacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(item.lineTotal.formatted, style: t.text('price').copyWith(color: t.price)),
                              Text(currency.format(regular * item.qty), style: textOf(context, 'caption', color: t.textMuted).copyWith(decoration: TextDecoration.lineThrough)),
                            ],
                          )
                        : Text(item.lineTotal.formatted, style: t.text('price').copyWith(color: t.price)),
                  ),
                  if (item.soldIndividually)
                    Text(ct(context, 'cart.qty', {'qty': item.qty}), style: textOf(context, 'caption', color: t.textMuted))
                  else
                    QtyControl(style: quantityStyle, value: item.qty, min: math.max(1, item.minQty), max: lineMaxQty(item), step: item.stepQty, enabled: !busy, onChanged: onQty),
                ],
              ),
              if (saving > 0)
                Padding(
                  padding: const EdgeInsetsDirectional.only(top: 4),
                  child: Text(ct(context, 'cart.save', {'amount': ltrIsolate(currency.format(saving))}), style: textOf(context, 'caption', color: t.success, weight: FontWeight.w600)),
                ),
              if (saveAsButton && onSaveForLater != null)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    onPressed: busy ? null : onSaveForLater,
                    style: TextButton.styleFrom(foregroundColor: t.primary, minimumSize: const Size(kTap, kTap), padding: const EdgeInsetsDirectional.only(end: 12), alignment: AlignmentDirectional.centerStart),
                    icon: const AppIcon(AppIcons.favoriteBorderRounded, size: 18),
                    label: Text(ct(context, 'cart.saveForLater'), style: textOf(context, 'bodySmall', color: t.primary, weight: FontWeight.w600)),
                  ),
                ),
              if (outOfStock)
                _note(context, AppIcons.errorOutline, ct(context, 'cart.outOfStock'), t.error)
              else if (onBackorder)
                _note(context, AppIcons.schedule, ct(context, 'cart.backorder'), t.warning),
              if (err != null)
                Padding(
                  padding: const EdgeInsetsDirectional.only(top: 6),
                  child: InlineBanner(
                    text: [err.message, if (err.available != null) ct(context, 'cart.available', {'n': err.available})].join(' '),
                    action: (fix != null && fix != item.qty) ? ct(context, 'cart.useQty', {'n': fix}) : null,
                    onAction: (fix != null && fix != item.qty) ? () => onQty(fix) : null,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
    final content = Stack(
      children: [
        IgnorePointer(ignoring: busy, child: AnimatedOpacity(opacity: busy ? 0.55 : 1, duration: const Duration(milliseconds: 150), child: body)),
        if (busy) PositionedDirectional(start: 0, end: 0, bottom: 0, child: LinearProgressIndicator(minHeight: 2, color: t.primary, backgroundColor: t.surfaceAlt)),
      ],
    );
    final actions = <CustomSemanticsAction, VoidCallback>{
      // the swipe action has no other route for a screen reader (cards show a button)
      if (onSaveForLater != null && !saveAsButton && !busy) CustomSemanticsAction(label: ct(context, 'cart.saveForLater')): onSaveForLater!,
    };
    return Semantics(
      container: true,
      customSemanticsActions: actions.isEmpty ? null : actions,
      child: card
          ? DecoratedBox(
              key: ValueKey('cart-card-${item.key}'),
              decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(t.radius('lg'))),
              child: Padding(padding: const EdgeInsetsDirectional.all(12), child: content),
            )
          : content,
    );
  }

  Widget _note(BuildContext context, NamedIcon icon, String text, Color color) => Padding(
        padding: const EdgeInsetsDirectional.only(top: 6),
        child: Row(children: [AppIcon(icon, size: 16, color: color), const SizedBox(width: 6), Expanded(child: Text(text, style: textOf(context, 'caption', color: color)))]),
      );
}
