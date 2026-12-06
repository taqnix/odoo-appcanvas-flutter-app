// Shared purchase state of one product on screen: chosen attribute options, the resolved variation and the quantity.
// Every product detail block (gallery, price, stock, options, quantity, add to cart) watches the same instance.
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/catalog.dart';
import '../../../core/models/common.dart';
import '../../../core/providers.dart';

/// Variations of a variable product, loaded once per product id and cached for the session.
final productVariationsProvider = FutureProvider.family<List<Variation>, int>((ref, id) => ref.watch(catalogRepositoryProvider).variations(id));

/// Full product (used when a detail block sits in a list item that only holds the summary).
final productDetailProvider = FutureProvider.autoDispose.family<ProductDetail, int>((ref, id) => ref.watch(catalogRepositoryProvider).product(id));

/// Family key of [productSelectionProvider]: compares by product id, carries the detail used to seed the state.
class ProductKey {
  const ProductKey(this.product);
  final ProductDetail product;
  int get id => product.id;
  @override
  bool operator ==(Object other) => other is ProductKey && other.id == id;
  @override
  int get hashCode => id.hashCode;
}

// Attribute and option slugs are OPAQUE strings (`a12`, `v34`, docs/ODOO_CONTRACT.md §4): they are only ever compared for
// exact equality. Nothing is parsed, trimmed, case-folded or guessed from a prefix or from the display name.

/// Value a variation stores for [attr] (`Variation.attributes[attr.slug]`): null = attribute not listed, '' = "any".
String? variationValue(Variation v, ProductAttribute attr) => v.attributes[attr.slug];

bool _valueMatches(String? value, String optionSlug) => value == null || value.isEmpty || value == optionSlug;

/// The option slug of [attr] that equals [raw], else null.
String? _optionSlug(ProductAttribute attr, String raw) {
  for (final o in attr.options) {
    if (o.slug == raw) return o.slug;
  }
  return null;
}

class ProductSelection {
  const ProductSelection({required this.product, this.selected = const {}, this.variations, this.variationsError, this.rawQuantity = 1, this.showMissing = false, this.groupedQty = const {}});

  /// Initial state: default attributes (and attributes with a single option) preselected, minimum quantity.
  factory ProductSelection.initial(ProductDetail p) {
    final sel = <String, String>{};
    if (p.isVariable) {
      for (final a in p.attributes.where((a) => a.variation)) {
        String? pick;
        final dflt = p.defaultAttributes[a.slug];
        if (dflt != null) pick = _optionSlug(a, dflt);
        if (pick == null && a.options.length == 1) pick = a.options.first.slug;
        if (pick != null) sel[a.slug] = pick;
      }
    }
    final s = ProductSelection(product: p, selected: sel);
    return s.copyWith(rawQuantity: s.minQty);
  }

  final ProductDetail product;
  /// attribute slug → option slug
  final Map<String, String> selected;
  /// null while loading (variable products only)
  final List<Variation>? variations;
  final Object? variationsError;
  final int rawQuantity;
  /// true after an add-to-cart attempt with missing options → the options block highlights them
  final bool showMissing;
  /// grouped product: child id → quantity
  final Map<int, int> groupedQty;

  ProductSelection copyWith({Map<String, String>? selected, List<Variation>? variations, Object? variationsError, bool clearError = false, int? rawQuantity, bool? showMissing, Map<int, int>? groupedQty}) => ProductSelection(
        product: product,
        selected: selected ?? this.selected,
        variations: variations ?? this.variations,
        variationsError: clearError ? null : (variationsError ?? this.variationsError),
        rawQuantity: rawQuantity ?? this.rawQuantity,
        showMissing: showMissing ?? this.showMissing,
        groupedQty: groupedQty ?? this.groupedQty,
      );

  bool get isVariable => product.isVariable;
  bool get variationsLoading => isVariable && variations == null && variationsError == null;

  List<ProductAttribute> get variationAttributes => isVariable ? product.attributes.where((a) => a.variation && a.options.isNotEmpty).toList() : const [];

  List<ProductAttribute> get missing => [for (final a in variationAttributes) if ((selected[a.slug] ?? '').isEmpty) a];
  bool get complete => missing.isEmpty;

  bool _matchesSelection(Variation v, {String? except}) {
    for (final a in variationAttributes) {
      if (a.slug == except) continue;
      final pick = selected[a.slug];
      if (pick == null || pick.isEmpty) continue;
      if (!_valueMatches(variationValue(v, a), pick)) return false;
    }
    return true;
  }

  /// The variation matching every chosen option (exact values win over "any"); null until all options are chosen.
  Variation? get variation {
    final list = variations;
    if (!isVariable || list == null || !complete) return null;
    Variation? best;
    var bestScore = -1;
    for (final v in list) {
      if (!_matchesSelection(v)) continue;
      var score = 0;
      for (final a in variationAttributes) {
        if ((variationValue(v, a) ?? '').isNotEmpty) score++;
      }
      if (score > bestScore) {
        best = v;
        bestScore = score;
      }
    }
    return best;
  }

  /// All options chosen but no purchasable, in-stock variation matches.
  bool get combinationUnavailable {
    if (!isVariable || variations == null || !complete) return false;
    final v = variation;
    return v == null || !v.purchasable || !v.inStock;
  }

  /// Whether [option] of [attr] can lead to a purchasable, in-stock variation given the other choices.
  bool isOptionAvailable(ProductAttribute attr, String optionSlug) {
    final list = variations;
    if (list == null) return true;
    return list.any((v) => v.purchasable && v.inStock && _valueMatches(variationValue(v, attr), optionSlug) && _matchesSelection(v, except: attr.slug));
  }

  /// The purchasable variations that use [optionSlug] of [attr] and agree with what is chosen for the OTHER attributes (the price and
  /// the picture of an option card); empty while the variations load. In-stock ones come first when there are any.
  List<Variation> variationsFor(ProductAttribute attr, String optionSlug) {
    final list = variations;
    if (list == null) return const [];
    final fit = [for (final v in list) if (v.purchasable && _valueMatches(variationValue(v, attr), optionSlug) && _matchesSelection(v, except: attr.slug)) v];
    final inStock = [for (final v in fit) if (v.inStock) v];
    return inStock.isEmpty ? fit : inStock;
  }

  /// Attributes for `POST /cart/items` (attribute slug → option slug).
  Map<String, String> get cartAttributes => {for (final a in variationAttributes) if ((selected[a.slug] ?? '').isNotEmpty) a.slug: selected[a.slug]!};

  /// The chosen variation's status; before a full choice, the loaded variations win over the parent's stored status
  /// (a variable parent can report `outofstock` while some variations are in stock, e.g. after a bulk import).
  String get stockStatus {
    final v = variation;
    if (v != null) return v.stockStatus;
    final list = variations;
    if (isVariable && list != null && list.isNotEmpty) {
      if (list.any((x) => x.purchasable && x.stockStatus == 'instock')) return 'instock';
      if (list.any((x) => x.purchasable && x.stockStatus == 'onbackorder')) return 'onbackorder';
      return 'outofstock';
    }
    return product.stockStatus;
  }
  int? get stockQuantity => variation != null ? variation!.stockQuantity : product.stockQuantity;
  bool get inStock => stockStatus != 'outofstock';
  bool get onBackorder => stockStatus == 'onbackorder';
  bool get purchasable => variation?.purchasable ?? product.purchasable;
  Money get price => variation?.price ?? product.price;
  Img? get image => variation?.image;
  String get sku => (variation?.sku.isNotEmpty ?? false) ? variation!.sku : product.sku;

  int get minQty => math.max(1, variation?.minQty ?? product.minQty);
  int get step => math.max(1, product.stepQty);
  int? get maxQty {
    int? m = variation?.maxQty ?? product.maxQty;
    if (m != null && m <= 0) m = null;
    if (product.soldIndividually) m = 1;
    final q = stockQuantity;
    if (stockStatus == 'instock' && q != null && q > 0) m = m == null ? q : math.min(m, q);
    return m;
  }

  /// [q] clamped to min/max and snapped to `min + k·step`.
  int clampQty(int q) {
    final mn = minQty;
    var v = q < mn ? mn : q;
    final mx = maxQty;
    if (mx != null && v > mx) v = mx;
    v = mn + ((v - mn) ~/ step) * step;
    return v < mn ? mn : v;
  }

  int get quantity => clampQty(rawQuantity);
}

class ProductSelectionController extends AutoDisposeFamilyNotifier<ProductSelection, ProductKey> {
  bool _disposed = false;

  @override
  ProductSelection build(ProductKey arg) {
    _disposed = false;
    ref.onDispose(() => _disposed = true);
    final s = ProductSelection.initial(arg.product);
    if (arg.product.isVariable) Future.microtask(_loadVariations);
    return s;
  }

  Future<void> _loadVariations() async {
    try {
      final list = await ref.read(productVariationsProvider(arg.id).future);
      if (_disposed) return;
      state = state.copyWith(variations: list, clearError: true);
      state = state.copyWith(rawQuantity: state.quantity);
    } catch (e) {
      if (_disposed) return;
      state = state.copyWith(variationsError: e);
    }
  }

  Future<void> retryVariations() {
    ref.invalidate(productVariationsProvider(arg.id));
    state = state.copyWith(clearError: true);
    return _loadVariations();
  }

  /// Chooses [optionSlug] for [attributeSlug]; choosing the selected option again clears it.
  void select(String attributeSlug, String optionSlug) {
    final next = Map<String, String>.from(state.selected);
    if (next[attributeSlug] == optionSlug) {
      next.remove(attributeSlug);
    } else {
      next[attributeSlug] = optionSlug;
    }
    final s = state.copyWith(selected: next);
    state = s.copyWith(rawQuantity: s.clampQty(state.rawQuantity));
  }

  void setQuantity(int q) => state = state.copyWith(rawQuantity: state.clampQty(q));

  /// Highlights options that still need a choice.
  void revealMissing() => state = state.copyWith(showMissing: true);

  void setGroupedQuantity(int childId, int q) => state = state.copyWith(groupedQty: {...state.groupedQty, childId: q < 0 ? 0 : q});
}

final productSelectionProvider = NotifierProvider.autoDispose.family<ProductSelectionController, ProductSelection, ProductKey>(ProductSelectionController.new);
