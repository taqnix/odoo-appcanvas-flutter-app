// address.book — saved addresses: list, add / edit / delete, default billing & shipping, country → state pickers
// (countries and states from GET /checkout; the release's store.countries is the offline fallback).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/json.dart';
import '../../core/models/account.dart';
import '../../core/models/checkout.dart';
import '../../core/models/common.dart';
import '../../core/providers.dart';
import '../../engine/contracts.dart';
import 'account_strings.dart';
import 'widgets.dart';
import '../../engine/app_icons.dart';

Widget buildAddressBook(BuildContext context, NodeContext n) => n.styled(const AddressBook());

/// Countries (+ states) for the pickers.
final addressCountriesProvider = FutureProvider.autoDispose<List<CountryInfo>>((ref) async {
  try {
    final info = await ref.watch(checkoutRepositoryProvider).info();
    if (info.countries.isNotEmpty) return info.countries;
  } catch (_) {
    // fall back to the release list below
  }
  final store = asMap(ref.read(releaseConfigProvider)['store']);
  return [for (final c in asMapList(store['countries'])) CountryInfo(code: str(c['code']), name: str(c['name']))];
});

class AddressBook extends ConsumerStatefulWidget {
  const AddressBook({super.key});
  @override
  ConsumerState<AddressBook> createState() => _AddressBookState();
}

class _AddressBookState extends ConsumerState<AddressBook> {
  List<Address>? _items;
  Object? _error;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!ref.read(authProvider).isLoggedIn) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final items = await ref.read(accountRepositoryProvider).addresses();
      if (mounted) setState(() => _items = items);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _edit([Address? address]) async {
    final saved = await Navigator.of(context).push<List<Address>>(MaterialPageRoute(fullscreenDialog: true, builder: (_) => AddressEditor(address: address)));
    if (saved != null && mounted) setState(() => _items = saved);
  }

  Future<void> _delete(Address a) async {
    final ok = await confirmDialog(context, title: at(context, 'addr.deleteTitle'), body: a.oneLine, confirm: at(context, 'delete'), danger: true);
    if (!ok || !mounted) return;
    try {
      final items = await ref.read(accountRepositoryProvider).deleteAddress(a.id ?? '');
      if (!mounted) return;
      setState(() => _items = items);
      showToast(context, at(context, 'addr.deleted'));
    } catch (e) {
      if (mounted) showToast(context, errorText(context, e), tone: 'error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authProvider);
    ref.listen(authProvider, (prev, next) {
      if (next.isLoggedIn && !(prev?.isLoggedIn ?? false)) _load();
    });
    if (auth.status == AuthStatus.unknown) return const LoadingBox();
    if (!auth.isLoggedIn) return const SignInRequired();
    final t = context.tokens;
    final items = _items;
    if (items == null) {
      if (_error != null) return ErrorRetry(error: _error!, onRetry: _load);
      return const LoadingBox();
    }
    return Padding(
      padding: const EdgeInsetsDirectional.symmetric(vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (items.isEmpty) EmptyState(icon: AppIcons.locationOffOutlined, message: at(context, 'addr.empty')),
          for (final a in items) ...[_AddressCard(address: a, onEdit: () => _edit(a), onDelete: () => _delete(a)), const SizedBox(height: 12)],
          if (_loading) LinearProgressIndicator(color: t.primary, backgroundColor: t.surfaceAlt),
          const SizedBox(height: 4),
          if (items.length < 20)
            OutlinedButton.icon(
              key: const ValueKey('address.add'),
              style: OutlinedButton.styleFrom(minimumSize: const Size(44, 48), foregroundColor: t.primary, side: BorderSide(color: t.border), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(t.buttonRadius))),
              onPressed: () => _edit(),
              icon: const AppIcon(AppIcons.addLocationAltOutlined),
              label: Text(at(context, 'addr.add')),
            ),
        ],
      ),
    );
  }
}

class _AddressCard extends StatelessWidget {
  const _AddressCard({required this.address, required this.onEdit, required this.onDelete});
  final Address address;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final a = address;
    Widget badge(String key) => Container(
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(color: t.primary.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(99)),
          child: Text(at(context, key), style: t.text('caption').copyWith(color: t.primary)),
        );
    return Material(
      color: t.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(t.cardRadius), side: BorderSide(color: t.border)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onEdit,
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 4, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                      Text((a.label ?? '').isNotEmpty ? a.label! : a.fullName, style: t.text('subtitle').copyWith(color: t.textColor)),
                      if (a.isDefaultBilling) badge('addr.billingBadge'),
                      if (a.isDefaultShipping) badge('addr.shippingBadge'),
                    ]),
                    const SizedBox(height: 4),
                    if ((a.label ?? '').isNotEmpty && a.fullName.isNotEmpty) Text(a.fullName, style: t.text('bodySmall').copyWith(color: t.textColor)),
                    Text(a.oneLine, style: t.text('bodySmall').copyWith(color: t.textMuted)),
                    if (a.phone.isNotEmpty) Text(a.phone, style: t.text('bodySmall').copyWith(color: t.textMuted)),
                  ],
                ),
              ),
              IconButton(tooltip: at(context, 'edit'), constraints: const BoxConstraints(minWidth: 44, minHeight: 44), onPressed: onEdit, icon: AppIcon(AppIcons.editOutlined, color: t.textMuted)),
              IconButton(tooltip: at(context, 'delete'), constraints: const BoxConstraints(minWidth: 44, minHeight: 44), onPressed: onDelete, icon: AppIcon(AppIcons.deleteOutline, color: t.error)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Full-screen add / edit form. Pops the updated address list after a successful save.
class AddressEditor extends ConsumerStatefulWidget {
  const AddressEditor({super.key, this.address});
  final Address? address;
  @override
  ConsumerState<AddressEditor> createState() => _AddressEditorState();
}

class _AddressEditorState extends ConsumerState<AddressEditor> {
  final _form = GlobalKey<FormState>();
  late final Address _a = widget.address ?? Address(country: str(asMap(ref.read(releaseConfigProvider)['store'])['defaultCountry']));
  late final _label = TextEditingController(text: _a.label ?? '');
  late final _first = TextEditingController(text: _a.firstName);
  late final _last = TextEditingController(text: _a.lastName);
  late final _company = TextEditingController(text: _a.company);
  late final _address1 = TextEditingController(text: _a.address1);
  late final _address2 = TextEditingController(text: _a.address2);
  late final _city = TextEditingController(text: _a.city);
  late final _stateText = TextEditingController(text: _a.state);
  late final _postcode = TextEditingController(text: _a.postcode);
  late final _phone = TextEditingController(text: _a.phone);
  late String _country = _a.country;
  late String _state = _a.state;
  late bool _defaultBilling = _a.isDefaultBilling;
  late bool _defaultShipping = _a.isDefaultShipping;
  bool _busy = false;
  String? _error;
  Map<String, String> _fieldErrors = const {};

  @override
  void dispose() {
    for (final c in [_label, _first, _last, _company, _address1, _address2, _city, _stateText, _postcode, _phone]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save(List<CountryInfo> countries) async {
    if (!(_form.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();
    final states = countries.where((c) => c.code == _country).firstOrNull?.states ?? const <StateInfo>[];
    final address = Address(
      id: widget.address?.id,
      label: _label.text.trim(),
      firstName: _first.text.trim(),
      lastName: _last.text.trim(),
      company: _company.text.trim(),
      address1: _address1.text.trim(),
      address2: _address2.text.trim(),
      city: _city.text.trim(),
      state: states.isNotEmpty ? _state : _stateText.text.trim(),
      postcode: _postcode.text.trim(),
      country: _country,
      phone: _phone.text.trim(),
      isDefaultBilling: _defaultBilling,
      isDefaultShipping: _defaultShipping,
    );
    setState(() {
      _busy = true;
      _error = null;
      _fieldErrors = const {};
    });
    try {
      final list = await ref.read(accountRepositoryProvider).saveAddress(address);
      if (mounted) Navigator.of(context).pop(list);
    } on ApiException catch (e) {
      if (!mounted) return;
      final field = str(e.data['field']);
      setState(() {
        _error = errorText(context, e);
        _fieldErrors = {...e.fields, if (field.isNotEmpty) field: e.message};
      });
    } catch (e) {
      if (mounted) setState(() => _error = errorText(context, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final countriesAsync = ref.watch(addressCountriesProvider);
    final countries = countriesAsync.valueOrNull ?? const <CountryInfo>[];
    final states = countries.where((c) => c.code == _country).firstOrNull?.states ?? const <StateInfo>[];
    final fe = _fieldErrors;
    Widget gap() => const SizedBox(height: 12);
    return Scaffold(
      backgroundColor: t.background,
      appBar: AppBar(
        backgroundColor: t.surface,
        foregroundColor: t.textColor,
        title: Text(at(context, widget.address == null ? 'addr.new' : 'addr.edit')),
      ),
      body: SafeArea(
        child: Form(
          key: _form,
          child: AutofillGroup(
            child: ListView(
              padding: const EdgeInsetsDirectional.all(16),
              children: [
                AccountField(fieldKey: const ValueKey('addr.label'), controller: _label, label: at(context, 'addr.label'), textCapitalization: TextCapitalization.words, enabled: !_busy),
                gap(),
                AccountField(fieldKey: const ValueKey('addr.firstName'), controller: _first, label: at(context, 'firstName'), autofillHints: const [AutofillHints.givenName], validator: (v) => validateRequired(context, v), textCapitalization: TextCapitalization.words, enabled: !_busy, error: fe['firstName']),
                gap(),
                AccountField(fieldKey: const ValueKey('addr.lastName'), controller: _last, label: at(context, 'lastName'), autofillHints: const [AutofillHints.familyName], validator: (v) => validateRequired(context, v), textCapitalization: TextCapitalization.words, enabled: !_busy, error: fe['lastName']),
                gap(),
                AccountField(controller: _company, label: at(context, 'addr.company'), autofillHints: const [AutofillHints.organizationName], enabled: !_busy),
                gap(),
                DropdownButtonFormField<String>(
                  key: const ValueKey('addr.country'),
                  initialValue: countries.any((c) => c.code == _country) ? _country : null,
                  isExpanded: true,
                  decoration: accountInput(context, at(context, 'addr.country'), error: fe['country']),
                  items: [for (final c in countries) DropdownMenuItem(value: c.code, child: Text(c.name, overflow: TextOverflow.ellipsis))],
                  validator: (v) => (v ?? '').isEmpty ? at(context, 'v.required') : null,
                  onChanged: _busy
                      ? null
                      : (v) => setState(() {
                            _country = v ?? '';
                            _state = '';
                          }),
                ),
                gap(),
                AccountField(fieldKey: const ValueKey('addr.address1'), controller: _address1, label: at(context, 'addr.address1'), autofillHints: const [AutofillHints.streetAddressLine1], validator: (v) => validateRequired(context, v), enabled: !_busy, error: fe['address1']),
                gap(),
                AccountField(controller: _address2, label: at(context, 'addr.address2'), autofillHints: const [AutofillHints.streetAddressLine2], enabled: !_busy),
                gap(),
                AccountField(fieldKey: const ValueKey('addr.city'), controller: _city, label: at(context, 'addr.city'), autofillHints: const [AutofillHints.addressCity], validator: (v) => validateRequired(context, v), textCapitalization: TextCapitalization.words, enabled: !_busy, error: fe['city']),
                gap(),
                if (states.isNotEmpty)
                  DropdownButtonFormField<String>(
                    key: ValueKey('addr.state.$_country'),
                    initialValue: states.any((s) => s.code == _state) ? _state : null,
                    isExpanded: true,
                    decoration: accountInput(context, at(context, 'addr.state'), error: fe['state']),
                    items: [for (final s in states) DropdownMenuItem(value: s.code, child: Text(s.name, overflow: TextOverflow.ellipsis))],
                    validator: (v) => (v ?? '').isEmpty ? at(context, 'v.required') : null,
                    onChanged: _busy ? null : (v) => setState(() => _state = v ?? ''),
                  )
                else
                  AccountField(controller: _stateText, label: at(context, 'addr.state'), autofillHints: const [AutofillHints.addressState], enabled: !_busy, error: fe['state']),
                gap(),
                AccountField(fieldKey: const ValueKey('addr.postcode'), controller: _postcode, label: at(context, 'addr.postcode'), autofillHints: const [AutofillHints.postalCode], enabled: !_busy, error: fe['postcode']),
                gap(),
                AccountField(
                  fieldKey: const ValueKey('addr.phone'),
                  controller: _phone,
                  label: at(context, 'phone'),
                  keyboardType: TextInputType.phone,
                  autofillHints: const [AutofillHints.telephoneNumber],
                  validator: (v) => validatePhone(context, v),
                  textInputAction: TextInputAction.done,
                  enabled: !_busy,
                  error: fe['phone'],
                ),
                const SizedBox(height: 8),
                SwitchListTile.adaptive(
                  key: const ValueKey('addr.defaultBilling'),
                  contentPadding: EdgeInsetsDirectional.zero,
                  activeTrackColor: t.primary,
                  title: Text(at(context, 'addr.defaultBilling'), style: t.text('body').copyWith(color: t.textColor)),
                  value: _defaultBilling,
                  onChanged: _busy ? null : (v) => setState(() => _defaultBilling = v),
                ),
                SwitchListTile.adaptive(
                  key: const ValueKey('addr.defaultShipping'),
                  contentPadding: EdgeInsetsDirectional.zero,
                  activeTrackColor: t.primary,
                  title: Text(at(context, 'addr.defaultShipping'), style: t.text('body').copyWith(color: t.textColor)),
                  value: _defaultShipping,
                  onChanged: _busy ? null : (v) => setState(() => _defaultShipping = v),
                ),
                if (countriesAsync.isLoading) LinearProgressIndicator(color: t.primary, backgroundColor: t.surfaceAlt),
                if (_error != null) ...[gap(), ErrorBanner(_error!)],
                const SizedBox(height: 16),
                PrimaryButton(buttonKey: const ValueKey('addr.save'), label: at(context, 'save'), loading: _busy, onPressed: () => _save(countries)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
