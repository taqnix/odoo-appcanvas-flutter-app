// product.description (sanitised HTML with "Read more") and product.attributes (specification table / chips).
import 'package:flutter/material.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';

import '../../../core/models/catalog.dart';
import '../../../engine/contracts.dart';
import '../../../engine/render/html_sanitize.dart';
import '../catalog_strings.dart';
import '../widgets/kit.dart';
import '../widgets/product_scope.dart';

// ------------------------------------------------------------------------------------------------ description
Widget buildProductDescription(BuildContext context, NodeContext n) {
  final p = n.productScope;
  if (p == null) return const SizedBox.shrink();
  final collapsed = n.number('collapsedHeight', fallback: 160).toDouble().clamp(0, 600).toDouble();
  return n.styled(ProductDetailScope(
    n: n,
    skeletonHeight: 80,
    builder: (context, d) {
      final html = d.description.trim().isNotEmpty ? d.description : (d.shortDescriptionHtml.trim().isNotEmpty ? d.shortDescriptionHtml : '');
      if (html.isEmpty) return const SizedBox.shrink();
      return DescriptionView(html: html, collapsedHeight: collapsed);
    },
  ));
}

class DescriptionView extends StatefulWidget {
  const DescriptionView({super.key, required this.html, this.collapsedHeight = 160});
  final String html;
  /// 0 = always expanded
  final double collapsedHeight;
  @override
  State<DescriptionView> createState() => _DescriptionViewState();
}

class _DescriptionViewState extends State<DescriptionView> {
  bool _open = false;
  bool _overflows = false;
  final _key = GlobalKey();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  void _measure() {
    if (!mounted || widget.collapsedHeight <= 0) return;
    final box = _key.currentContext?.findRenderObject();
    if (box is RenderBox && box.hasSize) {
      final over = box.size.height > widget.collapsedHeight + 8;
      if (over != _overflows) setState(() => _overflows = over);
    }
  }

  Widget _html(BuildContext context) {
    final t = context.tokens;
    return HtmlWidget(
      // server descriptions are kses-sanitised already; the engine's allow-list still applies (designer parity)
      sanitizeHtml(widget.html),
      buildAsync: false,
      textStyle: t.text('body').copyWith(color: t.textColor),
      onTapUrl: (url) {
        if (isSafeUrl(url)) context.nav.openUrl(url);
        return true;
      },
      onErrorBuilder: (context, element, error) => const SizedBox.shrink(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final html = NotificationListener<SizeChangedLayoutNotification>(
      onNotification: (_) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
        return true;
      },
      child: SizeChangedLayoutNotifier(key: _key, child: _html(context)),
    );
    final limit = widget.collapsedHeight;
    if (limit <= 0) return html;
    final collapsed = !_open;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      AnimatedSize(
        duration: const Duration(milliseconds: 220),
        alignment: AlignmentDirectional.topStart,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: collapsed ? limit : double.infinity),
          child: Stack(children: [
            SingleChildScrollView(physics: const NeverScrollableScrollPhysics(), primary: false, child: html),
            if (collapsed && _overflows)
              PositionedDirectional(
                start: 0,
                end: 0,
                bottom: 0,
                height: 48,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [t.background.withValues(alpha: 0), t.background])),
                  ),
                ),
              ),
          ]),
        ),
      ),
      if (_overflows)
        TextButton(
          onPressed: () => setState(() => _open = !_open),
          style: TextButton.styleFrom(minimumSize: const Size(kTap, kTap), padding: EdgeInsetsDirectional.zero, foregroundColor: t.primary),
          child: Text(ct(context, _open ? 'showLess' : 'readMore'), style: t.text('label').copyWith(color: t.primary)),
        ),
    ]);
  }
}

// ------------------------------------------------------------------------------------------------ attributes
Widget buildProductAttributes(BuildContext context, NodeContext n) {
  final p = n.productScope;
  if (p == null) return const SizedBox.shrink();
  final chips = n.option('variant', fallback: 'table') == 'chips';
  return n.styled(ProductDetailScope(
    n: n,
    skeletonHeight: 80,
    builder: (context, d) {
      final attrs = [for (final a in d.attributes) if (a.visible && a.options.isNotEmpty) a];
      if (attrs.isEmpty) return const SizedBox.shrink();
      return AttributesView(attributes: attrs, chips: chips);
    },
  ));
}

class AttributesView extends StatelessWidget {
  const AttributesView({super.key, required this.attributes, this.chips = false});
  final List<ProductAttribute> attributes;
  final bool chips;
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final small = t.text('bodySmall');
    String values(ProductAttribute a) => a.options.map((o) => o.name).join(', ');
    if (chips) {
      return Wrap(spacing: 6, runSpacing: 6, children: [
        for (final a in attributes)
          DecoratedBox(
            decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(999)),
            child: Padding(
              padding: const EdgeInsetsDirectional.symmetric(horizontal: 10, vertical: 6),
              child: Text('${a.name}: ${values(a)}', style: small.copyWith(color: t.textColor, fontWeight: FontWeight.w500)),
            ),
          ),
      ]);
    }
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(t.cardRadius), border: Border.all(color: t.border)),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        for (var i = 0; i < attributes.length; i++)
          ColoredBox(
            color: i.isEven ? t.surface : t.background,
            child: Padding(
              padding: const EdgeInsetsDirectional.symmetric(horizontal: 12, vertical: 10),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(flex: 38, child: Text(attributes[i].name, style: small.copyWith(color: t.textMuted))),
                const SizedBox(width: 12),
                Expanded(flex: 62, child: Text(values(attributes[i]), style: small.copyWith(color: t.textColor))),
              ]),
            ),
          ),
      ]),
    );
  }
}
