// order.success — confirmation with a simple animated check, the order summary card and next-step buttons.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/json.dart';
import '../../../core/models/order.dart';
import '../../../core/providers.dart';
import '../../../engine/contracts.dart';
import '../../../engine/render/edge_path.dart';
import '../../../engine/render/particles.dart';
import '../commerce_providers.dart';
import '../common/ui.dart';
import '../strings.dart';
import '../../../engine/app_icons.dart';

/// Order id from the screen params (`params.id`) or the screen's order scope.
int? orderIdOf(NodeContext n) => intOrNull(n.scope('params.id')) ?? intOrNull(n.scope('order.id'));

Widget buildOrderSuccess(BuildContext context, NodeContext n) => n.styled(OrderSuccessView(
      orderId: orderIdOf(n),
      title: n.text('title', fallback: 'Thank you!'),
      message: n.text('message', fallback: 'Your order has been placed.'),
      showDetails: n.flag('showDetails', fallback: true),
      variant: n.option('variant', fallback: 'classic'),
      showTrackButton: n.flag('showTrackButton', fallback: true),
      trackLabel: n.text('trackLabel'),
      showContinueButton: n.flag('showContinueButton', fallback: true),
      continueLabel: n.text('continueLabel'),
      seed: n.node.id,
    ));

class OrderSuccessView extends ConsumerStatefulWidget {
  const OrderSuccessView({
    super.key,
    required this.orderId,
    required this.title,
    required this.message,
    this.showDetails = true,
    this.variant = 'classic',
    this.showTrackButton = true,
    this.trackLabel = '',
    this.showContinueButton = true,
    this.continueLabel = '',
    this.seed = 'order.success',
  });
  final int? orderId;
  final String title;
  final String message;
  final bool showDetails;

  /// classic (today) | celebration (animated check over a confetti burst) | receipt (a ticket card with notches); anything else is classic
  final String variant;

  /// the button that opens the `order` screen with the id (signed-in shoppers only: guests cannot read orders)
  final bool showTrackButton;

  /// empty = the localised default ("View order" in classic, "Track order" otherwise)
  final String trackLabel;

  /// the button that goes home
  final bool showContinueButton;
  final String continueLabel;

  /// seeds the confetti layout (the node id)
  final String seed;
  @override
  ConsumerState<OrderSuccessView> createState() => _OrderSuccessViewState();
}

class _OrderSuccessViewState extends ConsumerState<OrderSuccessView> with SingleTickerProviderStateMixin {
  late final AnimationController _anim = AnimationController(vsync: this, duration: Duration(milliseconds: _classic ? 600 : 400));
  late final ParticleSet _confetti = ParticleSet(seed: widget.seed, effect: ParticleEffect.confetti, density: 40, size: 10, speed: 1, color: const Color(0xFFFFFFFF));
  bool get _classic => widget.variant != 'celebration' && widget.variant != 'receipt';
  Order? _order;
  Object? _error;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    final last = ref.read(lastPlacedOrderProvider);
    if (last != null && (widget.orderId == null || last.id == widget.orderId)) _order = last;
    _loading = widget.showDetails && _order == null && widget.orderId != null && ref.read(authProvider).isLoggedIn;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.showDetails) _fetch();
      if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
        _anim.value = 1;
      } else {
        _anim.forward();
      }
    });
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  /// Signed-in shoppers get the fresh order (status may have moved on); guests keep the order from the checkout response.
  Future<void> _fetch() async {
    final id = widget.orderId ?? _order?.id;
    if (id == null || !ref.read(authProvider).isLoggedIn) return;
    setState(() {
      _loading = _order == null;
      _error = null;
    });
    try {
      final order = await ref.read(ordersRepositoryProvider).get(id);
      if (mounted) _order = order;
    } catch (e) {
      if (mounted && _order == null) _error = e;
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Widget _check(BuildContext context, {required double outer, required double inner}) {
    final t = context.tokens;
    return ScaleTransition(
      key: const ValueKey('order-success-check'),
      scale: CurvedAnimation(parent: _anim, curve: _classic ? Curves.elasticOut : Curves.easeOutBack),
      child: Container(
        width: outer,
        height: outer,
        decoration: BoxDecoration(color: t.success.withValues(alpha: 0.14), shape: BoxShape.circle),
        alignment: Alignment.center,
        child: Container(
          width: inner,
          height: inner,
          decoration: BoxDecoration(color: t.success, shape: BoxShape.circle),
          child: AppIcon(AppIcons.check, size: inner * 0.625, color: t.onPrimary, semanticLabel: widget.title),
        ),
      ),
    );
  }

  Widget _details(BuildContext context, Order? order) {
    if (!widget.showDetails) return const SizedBox.shrink();
    if (order != null) {
      return SectionCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            KeyValueRow(label: ct(context, 'success.number'), value: '#${order.number}'),
            if (order.date != null) KeyValueRow(label: ct(context, 'success.date'), value: formatDate(context, order.date)),
            if (order.paymentMethodTitle.isNotEmpty) KeyValueRow(label: ct(context, 'success.payment'), value: order.paymentMethodTitle),
            if (order.f('total').isNotEmpty) KeyValueRow(label: ct(context, 'success.total'), value: order.f('total'), strong: true),
          ],
        ),
      );
    }
    if (_loading) return const SectionCard(child: Column(children: [SkeletonBox(width: double.infinity), SizedBox(height: 10), SkeletonBox(width: double.infinity), SizedBox(height: 10), SkeletonBox(width: 160)]));
    if (_error != null) return ErrorRetry(message: errorText(context, _error!), onRetry: _fetch);
    return const SizedBox.shrink();
  }

  Widget _buttons(BuildContext context, {required bool loggedIn, required int? id}) {
    final t = context.tokens;
    final receiptOrCelebration = !_classic;
    final trackText = widget.trackLabel.isNotEmpty ? widget.trackLabel : ct(context, receiptOrCelebration ? 'success.track' : 'pay.viewOrder');
    final continueText = widget.continueLabel.isNotEmpty ? widget.continueLabel : ct(context, 'cart.continue');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.showTrackButton && loggedIn && id != null) ...[
          PrimaryButton(label: trackText, onPressed: () => context.nav.open('order', params: {'id': id})),
          const SizedBox(height: 8),
        ],
        if (widget.showContinueButton)
          TextButton(
            onPressed: () => context.nav.open('home'),
            style: TextButton.styleFrom(foregroundColor: t.primary, minimumSize: const Size(kTap, kTap)),
            child: Text(continueText),
          ),
      ],
    );
  }

  /// The ticket: two halves of the same height around a dashed divider, so the notch that `style.edge` cuts out of the middle of each side
  /// sits exactly on the divider. Top half: order number and date; bottom half: payment, item count and the total (bold).
  Widget _ticket(BuildContext context, Order? order) {
    final t = context.tokens;
    if (order == null && !_loading) {
      return _error != null ? ErrorRetry(message: errorText(context, _error!), onRetry: _fetch) : const SizedBox.shrink();
    }
    final Widget top;
    final Widget bottom;
    if (order != null) {
      final count = order.items.fold<int>(0, (s, i) => s + i.qty);
      top = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          KeyValueRow(label: ct(context, 'success.number'), value: '#${order.number}'),
          if (order.date != null) KeyValueRow(label: ct(context, 'success.date'), value: formatDate(context, order.date)),
        ],
      );
      bottom = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (order.paymentMethodTitle.isNotEmpty) KeyValueRow(label: ct(context, 'success.payment'), value: order.paymentMethodTitle),
          if (count > 0) KeyValueRow(label: ct(context, 'success.items'), value: cn(context, 'orders.items', count)),
          if (order.f('total').isNotEmpty) ...[
            Divider(height: 16, color: t.border),
            KeyValueRow(label: ct(context, 'success.total'), value: order.f('total'), strong: true),
          ],
        ],
      );
    } else {
      top = const Column(mainAxisSize: MainAxisSize.min, children: [SkeletonBox(width: double.infinity), SizedBox(height: 10), SkeletonBox(width: 140)]);
      bottom = const Column(mainAxisSize: MainAxisSize.min, children: [SkeletonBox(width: double.infinity), SizedBox(height: 10), SkeletonBox(width: double.infinity), SizedBox(height: 10), SkeletonBox(width: 100)]);
    }
    const notch = EdgeSpec(EdgeShapeKind.notch, size: 10);
    return ClipPath(
      key: const ValueKey('order-success-ticket'),
      clipper: EdgeClipper(edges: const Edges(start: notch, end: notch), textDirection: Directionality.of(context), radius: BorderRadiusDirectional.circular(t.radius('lg'))),
      child: ColoredBox(
        color: t.surface,
        child: EqualHalves(
          top: Padding(padding: const EdgeInsetsDirectional.fromSTEB(20, 18, 20, 14), child: Center(child: top)),
          divider: const Padding(padding: EdgeInsetsDirectional.symmetric(horizontal: 16), child: DashedLine()),
          bottom: Padding(padding: const EdgeInsetsDirectional.fromSTEB(20, 14, 20, 18), child: Center(child: bottom)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final order = _order;
    final loggedIn = ref.watch(authProvider).isLoggedIn;
    final id = widget.orderId ?? order?.id;
    final buttons = _buttons(context, loggedIn: loggedIn, id: id);
    final title = Semantics(header: true, child: Text(widget.title, textAlign: TextAlign.center, style: textOf(context, 'headline')));
    final message = Text(widget.message, textAlign: TextAlign.center, style: textOf(context, 'body', color: t.textMuted));
    if (widget.variant == 'receipt') {
      // check, title and message, then the ticket with the details, then the buttons
      return Padding(
        padding: const EdgeInsetsDirectional.symmetric(vertical: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(child: _check(context, outer: 72, inner: 48)),
            const SizedBox(height: 14),
            title,
            const SizedBox(height: 6),
            message,
            if (widget.showDetails) ...[const SizedBox(height: 20), _ticket(context, order)],
            const SizedBox(height: 20),
            buttons,
          ],
        ),
      );
    }
    final celebration = widget.variant == 'celebration';
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(height: celebration ? 8 : 0),
        Center(child: _check(context, outer: 96, inner: 64)),
        const SizedBox(height: 16),
        title,
        const SizedBox(height: 8),
        message,
        const SizedBox(height: 20),
        _details(context, order),
        const SizedBox(height: 20),
        buttons,
      ],
    );
    return Padding(
      padding: EdgeInsetsDirectional.symmetric(vertical: celebration ? 16 : 32),
      child: celebration
          // the confetti layer (300 px) sits BEHIND the content, from the top of the block; it runs once
          ? Stack(clipBehavior: Clip.none, children: [PositionedDirectional(top: 0, start: 0, end: 0, height: 300, child: ConfettiBurst(set: _confetti)), content])
          : content,
    );
  }
}

/// Three children stacked as `1fr auto 1fr`: [top] and [bottom] are laid out at their natural height, both get the height of the taller one
/// (their content is centred in it) and [divider] sits between them, so the middle of the whole box is the middle of the divider.
class EqualHalves extends MultiChildRenderObjectWidget {
  EqualHalves({super.key, required Widget top, required Widget divider, required Widget bottom}) : super(children: [top, divider, bottom]);

  @override
  RenderObject createRenderObject(BuildContext context) => RenderEqualHalves();
}

class _EqualHalvesData extends ContainerBoxParentData<RenderBox> {}

class RenderEqualHalves extends RenderBox with ContainerRenderObjectMixin<RenderBox, _EqualHalvesData>, RenderBoxContainerDefaultsMixin<RenderBox, _EqualHalvesData> {
  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _EqualHalvesData) child.parentData = _EqualHalvesData();
  }

  List<RenderBox> get _kids {
    final out = <RenderBox>[];
    for (var c = firstChild; c != null; c = childAfter(c)) {
      out.add(c);
    }
    return out;
  }

  BoxConstraints _childConstraints(BoxConstraints c) => BoxConstraints(minWidth: c.hasBoundedWidth ? c.maxWidth : 0, maxWidth: c.maxWidth);

  Size _size(BoxConstraints c, Size Function(RenderBox child, BoxConstraints constraints) layout) {
    final kids = _kids;
    if (kids.length != 3) return c.smallest;
    final cc = _childConstraints(c);
    final top = layout(kids[0], cc), divider = layout(kids[1], cc), bottom = layout(kids[2], cc);
    final half = top.height > bottom.height ? top.height : bottom.height;
    final width = [top.width, divider.width, bottom.width].reduce((a, b) => a > b ? a : b);
    return c.constrain(Size(c.hasBoundedWidth ? c.maxWidth : width, 2 * half + divider.height));
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) => _size(constraints, ChildLayoutHelper.dryLayoutChild);

  @override
  void performLayout() {
    size = _size(constraints, ChildLayoutHelper.layoutChild);
    final kids = _kids;
    if (kids.length != 3) return;
    final half = (size.height - kids[1].size.height) / 2;
    (kids[0].parentData! as _EqualHalvesData).offset = Offset(0, (half - kids[0].size.height) / 2);
    (kids[1].parentData! as _EqualHalvesData).offset = Offset(0, half);
    (kids[2].parentData! as _EqualHalvesData).offset = Offset(0, half + kids[1].size.height + (half - kids[2].size.height) / 2);
  }

  double _height(double Function(RenderBox child) of) {
    final kids = _kids;
    if (kids.length != 3) return 0;
    final t = of(kids[0]), b = of(kids[2]);
    return 2 * (t > b ? t : b) + of(kids[1]);
  }

  double _width(double Function(RenderBox child) of) => _kids.fold<double>(0, (m, c) => of(c) > m ? of(c) : m);

  @override
  double computeMinIntrinsicHeight(double width) => _height((c) => c.getMinIntrinsicHeight(width));
  @override
  double computeMaxIntrinsicHeight(double width) => _height((c) => c.getMaxIntrinsicHeight(width));
  @override
  double computeMinIntrinsicWidth(double height) => _width((c) => c.getMinIntrinsicWidth(height));
  @override
  double computeMaxIntrinsicWidth(double height) => _width((c) => c.getMaxIntrinsicWidth(height));

  @override
  void paint(PaintingContext context, Offset offset) => defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) => defaultHitTestChildren(result, position: position);
}
