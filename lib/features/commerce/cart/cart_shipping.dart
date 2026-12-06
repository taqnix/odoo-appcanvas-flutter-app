// cart.shipping — shipping rates of every package (radio selection) and an optional address estimator.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/account.dart';
import '../../../core/models/cart.dart';
import '../../../core/models/checkout.dart';
import '../../../core/models/common.dart';
import '../../../core/providers.dart';
import '../../../engine/contracts.dart';
import '../commerce_providers.dart';
import '../common/inputs.dart';
import '../common/ui.dart';
import '../strings.dart';
import '../../../engine/app_icons.dart';

Widget buildCartShipping(BuildContext context, NodeContext n) => n.styled(CartShippingView(showEstimator: n.flag('showEstimator', fallback: true)));

class CartShippingView extends ConsumerStatefulWidget {
  const CartShippingView({super.key, this.showEstimator = true});
  final bool showEstimator;
  @override
  ConsumerState<CartShippingView> createState() => _CartShippingViewState();
}

class _CartShippingViewState extends ConsumerState<CartShippingView> {
  bool _editing = false;

  @override
  Widget build(BuildContext context) {
    final cart = ref.watch(cartProvider).valueOrNull;
    if (cart == null || cart.isEmpty || !cart.needsShipping) return const SizedBox.shrink();
    final t = context.tokens;
    final address = cart.shippingAddress;
    final where = [address.city, address.state, address.postcode, address.country].where((s) => s.isNotEmpty).join(', ');
    return Padding(
      padding: const EdgeInsetsDirectional.symmetric(vertical: 8),
      child: SectionCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionTitle(ct(context, 'ship.title'), icon: AppIcons.localShippingOutlined),
            const SizedBox(height: 10),
            const ShippingRatesView(),
            if (widget.showEstimator) ...[
              const SizedBox(height: 6),
              if (_editing)
                ShippingEstimator(initial: address, onDone: () => setState(() => _editing = false))
              else
                InkWell(
                  onTap: () => setState(() => _editing = true),
                  borderRadius: BorderRadius.circular(8),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: kTap),
                    child: Row(
                      children: [
                        AppIcon(AppIcons.placeOutlined, size: 18, color: t.primary),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            where.isEmpty ? ct(context, 'ship.calculate') : ct(context, 'ship.to', {'address': where}),
                            style: textOf(context, 'label', color: t.primary),
                          ),
                        ),
                        if (where.isNotEmpty) Text(ct(context, 'ship.change'), style: textOf(context, 'label', color: t.primary, weight: FontWeight.w600)),
                      ],
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Rates of every package as a radio list; selecting calls `selectShipping` (server-confirmed, line disabled meanwhile).
class ShippingRatesView extends ConsumerStatefulWidget {
  const ShippingRatesView({super.key});
  @override
  ConsumerState<ShippingRatesView> createState() => _ShippingRatesViewState();
}

class _ShippingRatesViewState extends ConsumerState<ShippingRatesView> {
  String? _pending;

  Future<void> _select(ShippingPackage p, ShippingRate r) async {
    if (_pending != null || r.selected) return;
    setState(() => _pending = '${p.id}:${r.id}');
    try {
      await ref.read(cartProvider.notifier).selectShipping(packageId: p.id, rateId: r.id);
    } catch (e) {
      if (mounted) showToast(context, errorText(context, e), tone: 'error');
    } finally {
      if (mounted) setState(() => _pending = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cart = ref.watch(cartProvider).valueOrNull ?? Cart.empty;
    final packages = cart.packages.where((p) => p.rates.isNotEmpty).toList();
    if (packages.isEmpty) {
      return Text(ct(context, 'ship.enterAddress'), style: textOf(context, 'bodySmall', color: context.tokens.textMuted));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < packages.length; i++) ...[
          if (packages.length > 1)
            Padding(
              padding: const EdgeInsetsDirectional.only(top: 4, bottom: 6),
              child: Text(packages[i].name.isNotEmpty ? packages[i].name : ct(context, 'ship.package', {'n': i + 1}), style: textOf(context, 'label', color: context.tokens.textMuted)),
            ),
          for (final r in packages[i].rates)
            Padding(
              padding: const EdgeInsetsDirectional.only(bottom: 8),
              child: ChoiceTile(
                selected: _pending == null ? r.selected : _pending == '${packages[i].id}:${r.id}',
                title: r.label,
                trailing: r.formatted,
                enabled: _pending == null,
                onTap: () => _select(packages[i], r),
              ),
            ),
        ],
      ],
    );
  }
}

/// Country / state / postcode / city → `cartProvider.setCustomer` (re-prices shipping server-side).
class ShippingEstimator extends ConsumerStatefulWidget {
  const ShippingEstimator({super.key, required this.initial, required this.onDone});
  final Address initial;
  final VoidCallback onDone;
  @override
  ConsumerState<ShippingEstimator> createState() => _ShippingEstimatorState();
}

class _ShippingEstimatorState extends ConsumerState<ShippingEstimator> {
  late String _country = widget.initial.country;
  late String _state = widget.initial.state;
  late final _postcode = TextEditingController(text: widget.initial.postcode);
  late final _city = TextEditingController(text: widget.initial.city);
  bool _busy = false;
  String? _error;
  Map<String, String> _fieldErrors = const {};

  @override
  void dispose() {
    _postcode.dispose();
    _city.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _fieldErrors = const {};
    });
    final address = Address(country: _country, state: _state, postcode: _postcode.text.trim(), city: _city.text.trim());
    try {
      await ref.read(cartProvider.notifier).setCustomer(shipping: address);
      if (mounted) widget.onDone();
    } on ApiException catch (e) {
      if (mounted) {
        _fieldErrors = {for (final f in e.fields.entries) f.key.replaceFirst(RegExp(r'^(billing|shipping)_'), ''): f.value};
        if (_fieldErrors.isEmpty) _error = errorText(context, e);
      }
    } catch (e) {
      if (mounted) _error = errorText(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final info = ref.watch(checkoutInfoProvider).valueOrNull;
    final countries = (info?.countries ?? const <CountryInfo>[]).where((c) => c.shipping).toList();
    CountryInfo? country;
    for (final c in countries) {
      if (c.code == _country) country = c;
    }
    final states = country?.states ?? const <StateInfo>[];
    final stateHidden = boolOfLocale(country, 'state', 'hidden');
    final postcodeHidden = boolOfLocale(country, 'postcode', 'hidden');
    const gap = SizedBox(height: 10);
    return AutofillGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          gap,
          if (countries.isNotEmpty)
            PickerField(
              label: ct(context, 'ship.country'),
              options: [for (final c in countries) FieldOption(c.code, c.name)],
              value: _country,
              error: _fieldErrors['country'],
              onSelected: (v) => setState(() {
                _country = v;
                _state = '';
              }),
            )
          else
            TextFormField(
              initialValue: _country,
              autofillHints: const [AutofillHints.countryCode],
              maxLength: 2,
              textCapitalization: TextCapitalization.characters,
              onChanged: (v) => _country = v.trim().toUpperCase(),
              decoration: commerceInputDecoration(context, label: ct(context, 'ship.country'), error: _fieldErrors['country']),
            ),
          if (!stateHidden) ...[
            gap,
            if (states.isNotEmpty)
              PickerField(
                label: ct(context, 'ship.state'),
                options: [for (final s in states) FieldOption(s.code, s.name)],
                value: _state,
                error: _fieldErrors['state'],
                onSelected: (v) => setState(() => _state = v),
              )
            else
              TextFormField(
                initialValue: _state,
                key: ValueKey('est-state-$_country'),
                autofillHints: const [AutofillHints.addressState],
                textInputAction: TextInputAction.next,
                onChanged: (v) => _state = v.trim(),
                decoration: commerceInputDecoration(context, label: ct(context, 'ship.state'), error: _fieldErrors['state']),
              ),
          ],
          gap,
          TextField(
            controller: _city,
            autofillHints: const [AutofillHints.addressCity],
            textInputAction: TextInputAction.next,
            decoration: commerceInputDecoration(context, label: ct(context, 'ship.city'), error: _fieldErrors['city']),
          ),
          if (!postcodeHidden) ...[
            gap,
            TextField(
              controller: _postcode,
              autofillHints: const [AutofillHints.postalCode],
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _submit(),
              decoration: commerceInputDecoration(context, label: ct(context, 'ship.postcode'), error: _fieldErrors['postcode']),
            ),
          ],
          if (_error != null) ...[gap, InlineBanner(text: _error!)],
          gap,
          SecondaryButton(label: ct(context, 'ship.update'), icon: AppIcons.refresh, busy: _busy, onPressed: _submit, expand: true),
        ],
      ),
    );
  }
}

/// Reads a boolean from a country's locale overrides (`{state:{hidden:true}}`).
bool boolOfLocale(CountryInfo? country, String field, String key) {
  final entry = country?.locale[field];
  return entry is Map && entry[key] == true;
}
