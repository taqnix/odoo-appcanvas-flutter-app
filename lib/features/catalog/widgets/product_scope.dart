import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/catalog.dart';
import '../../../core/providers.dart';
import '../../../engine/contracts.dart';
import '../state/selection.dart';
import 'kit.dart';

/// Resolves the product in scope to a [ProductDetail]: the product screen's detail is used directly; a list item's
/// summary loads the detail first (skeleton, then error row with retry). No product in scope → nothing.
class ProductDetailScope extends ConsumerStatefulWidget {
  const ProductDetailScope({super.key, required this.n, required this.builder, this.skeletonHeight = 48});
  final NodeContext n;
  final Widget Function(BuildContext context, ProductDetail product) builder;
  final double skeletonHeight;

  @override
  ConsumerState<ProductDetailScope> createState() => _ProductDetailScopeState();
}

class _ProductDetailScopeState extends ConsumerState<ProductDetailScope> {
  @override
  void initState() {
    super.initState();
    final p = widget.n.productScope;
    if (p is ProductDetail && widget.n.screenKind == 'product') {
      Future.microtask(() {
        try {
          ref.read(recentlyViewedProvider.notifier).add(p.id);
        } catch (_) {
          // recently viewed is best-effort (unavailable in previews)
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.n.productScope;
    if (p == null) return const SizedBox.shrink();
    if (p is ProductDetail) return widget.builder(context, p);
    final async = ref.watch(productDetailProvider(p.id));
    return async.when(
      data: (d) => widget.builder(context, d),
      loading: () => Pulse(child: SkeletonBox(height: widget.skeletonHeight, radius: 8)),
      error: (e, _) => ErrorRow(onRetry: () => ref.invalidate(productDetailProvider(p.id))),
    );
  }
}

/// Selection of [product] (watching it keeps the shared state alive while the block is on screen).
ProductSelection watchSelection(WidgetRef ref, ProductDetail product) => ref.watch(productSelectionProvider(ProductKey(product)));

ProductSelectionController selectionOf(WidgetRef ref, ProductDetail product) => ref.read(productSelectionProvider(ProductKey(product)).notifier);
