// checkout.flow — dynamic checkout (steps | accordion | single) with server re-pricing, idempotent order
// placement, 422 field mapping, login-required resume, 409 in-progress waiting and the WebView payment path.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/features.dart';
import '../../../core/json.dart';
import '../../../core/models/account.dart';
import '../../../core/models/cart.dart';
import '../../../core/models/checkout.dart';
import '../../../core/models/common.dart';
import '../../../core/models/order.dart';
import '../../../core/providers.dart';
import '../../../engine/contracts.dart';
import '../../../engine/screen/dock.dart';
import '../cart/cart_coupon.dart';
import '../cart/cart_shipping.dart';
import '../cart/cart_totals.dart';
import '../commerce_providers.dart';
import '../common/inputs.dart';
import '../common/ui.dart';
import '../payment/payment_page.dart';
import '../payment/payment_return.dart';
import '../strings.dart';
import 'checkout_cards.dart';
import 'checkout_form.dart';
import 'checkout_progress.dart';
import 'checkout_summary.dart';
import 'idempotency.dart';
import '../../../engine/app_icons.dart';

typedef TrackEvent = void Function(String event, {JsonMap props});

Widget buildCheckoutFlow(BuildContext context, NodeContext n) => n.styled(
  CheckoutFlowView(
    variant: n.option('variant', fallback: 'steps'),
    guestCheckout: n.flag('guestCheckout', fallback: true),
    orderNotes: n.flag('orderNotes', fallback: true),
    requirePhone: n.flag('requirePhone'),
    termsPage: n.text('termsPage', fallback: 'terms'),
    track: n.track,
    // a node without `progress` keeps the older step header; the options below are off / today's look unless the node carries them
    progress: n.raw('progress') == null ? null : n.option('progress', fallback: 'numbered'),
    paymentStyle: n.option('paymentStyle', fallback: 'list'),
    addressStyle: n.option('addressStyle', fallback: 'form'),
    stickyPlaceOrder: n.flag('stickyPlaceOrder'),
    density: n.option('density', fallback: 'comfortable'),
    showTrustRow: optFlag(n, 'showTrustRow') ?? false,
  ),
);

/// Checkout field `autocomplete` token → Flutter autofill hints.
List<String> autofillHintsFor(String autocomplete) => switch (autocomplete) {
  'given-name' => const [AutofillHints.givenName],
  'family-name' => const [AutofillHints.familyName],
  'organization' => const [AutofillHints.organizationName],
  'address-line1' => const [AutofillHints.streetAddressLine1],
  'address-line2' => const [AutofillHints.streetAddressLine2],
  'address-level2' => const [AutofillHints.addressCity],
  'address-level1' => const [AutofillHints.addressState],
  'postal-code' => const [AutofillHints.postalCode],
  'country' => const [AutofillHints.countryName],
  'tel' => const [AutofillHints.telephoneNumber],
  'email' => const [AutofillHints.email],
  'new-password' => const [AutofillHints.newPassword],
  'username' => const [AutofillHints.username],
  _ => const <String>[],
};

class CheckoutFlowView extends ConsumerStatefulWidget {
  const CheckoutFlowView({
    super.key,
    this.variant = 'steps',
    this.guestCheckout = true,
    this.orderNotes = true,
    this.requirePhone = false,
    this.termsPage = 'terms',
    this.track,
    this.inProgressRetryDelay = const Duration(seconds: 2),
    this.repriceDelay = const Duration(milliseconds: 700),
    this.idempotency,
    this.progress,
    this.paymentStyle = 'list',
    this.addressStyle = 'form',
    this.stickyPlaceOrder = false,
    this.density = 'comfortable',
    this.showTrustRow = false,
  });
  final String variant;
  final bool guestCheckout;
  final bool orderNotes;
  final bool requirePhone;
  final String termsPage;
  final TrackEvent? track;

  /// wait between retries while the server answers 409 `appcanvas_checkout_in_progress`
  final Duration inProgressRetryDelay;

  /// debounce before address changes re-price shipping
  final Duration repriceDelay;
  final IdempotencyKeeper? idempotency;

  /// steps only: numbered | dots | bar | none; null = the older step header (a node that never set `progress`)
  final String? progress;

  /// list | cards
  final String paymentStyle;

  /// form | cards (signed-in shoppers with saved addresses pick from cards; everybody else gets the form)
  final String addressStyle;

  /// a bar with the total and Continue / Place order fixed to the bottom of the screen (the screen dock; in the flow when there is none)
  final bool stickyPlaceOrder;

  /// comfortable | compact
  final String density;

  /// "Payments are encrypted" caption with a lock under the place-order action
  final bool showTrustRow;

  @override
  ConsumerState<CheckoutFlowView> createState() => _CheckoutFlowViewState();
}

class _CheckoutFlowViewState extends ConsumerState<CheckoutFlowView> {
  static const _maxInProgressRetries = 10;
  final GlobalKey _topKey = GlobalKey();
  final Map<String, TextEditingController> _controllers = {};
  final Map<String, GlobalKey> _keys = {};
  late final IdempotencyKeeper _idem = widget.idempotency ?? IdempotencyKeeper();

  CheckoutInfo? _info;
  CheckoutFormModel? _form;
  Object? _loadError;
  bool _loading = true;
  bool _loginRequired = false;
  List<Address> _saved = const [];

  int _step = 0;
  String _open = 'address';
  bool _placing = false;
  bool _waiting = false;
  String? _banner;
  bool _bannerRetry = false;
  List<String> _generalErrors = const [];

  CheckoutResult? _placed;
  PaymentOutcome? _payOutcome;
  bool _paying = false;
  Timer? _reprice;

  /// saved-address cards: per group the key of the chosen card, or `new` while the form is open
  final Map<String, String> _addr = {};

  /// saved-address cards: per group the required fields that were still empty when a card was chosen (they stay visible so they can be completed)
  final Map<String, Set<String>> _extra = {};

  /// `stickyPlaceOrder`: the screen dock this block hands its bar to (null: no dock around it, the bar is drawn in the flow) and what was last handed over
  ScreenDock? _dock;
  PlaceBarData? _barData;

  bool get _steps => widget.variant != 'accordion' && widget.variant != 'single';

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _reprice?.cancel();
    final dock = _dock;
    if (dock != null) {
      // the dock notifies its listeners: never while the tree is being torn down
      final owner = this;
      WidgetsBinding.instance.addPostFrameCallback((_) => dock.remove(owner));
    }
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  // ------------------------------------------------------------------------------------------------ loading / prefill

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
      _loginRequired = false;
    });
    try {
      final info = await ref.read(checkoutRepositoryProvider).info();
      if (!mounted) return;
      final auth = ref.read(authProvider);
      final cart = ref.read(cartProvider).valueOrNull ?? info.cart;
      final form = CheckoutFormModel(info: info, loggedIn: auth.isLoggedIn, requirePhone: widget.requirePhone, orderNotes: widget.orderNotes, needsShipping: cart.needsShipping)
        ..needsPayment = cart.needsPayment;
      form
        ..prefill('billing', cart.billing)
        ..prefill('shipping', cart.shippingCustomer);
      _prefillUser(form, auth.user);
      setState(() {
        _info = info;
        _form = form;
        _loading = false;
      });
      _syncControllers();
      if (auth.isLoggedIn) unawaited(_loadSaved());
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        if (e.code == 'appcanvas_login_required') {
          _loginRequired = true;
        } else {
          _loadError = e;
        }
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadError = e;
        });
      }
    }
  }

  void _prefillUser(CheckoutFormModel form, User? user) {
    if (user == null) return;
    form.prefill('billing', Address(firstName: user.firstName, lastName: user.lastName, phone: user.phone, email: user.email.isEmpty ? null : user.email));
  }

  Future<void> _loadSaved() async {
    try {
      final saved = await ref.read(accountRepositoryProvider).addresses();
      final form = _form;
      if (!mounted || form == null) return;
      Address? billing;
      Address? shipping;
      for (final a in saved) {
        if (a.isDefaultBilling) billing ??= a;
        if (a.isDefaultShipping) shipping ??= a;
      }
      final before = form.fingerprint();
      if (billing != null) form.prefill('billing', billing);
      if (shipping != null) form.prefill('shipping', shipping);
      _saved = saved;
      if (widget.addressStyle == 'cards') _chooseDefaultCards(form);
      setState(() {});
      _syncControllers();
      if (before != form.fingerprint()) _scheduleReprice();
    } catch (_) {
      // saved addresses are a convenience; the form works without them
    }
  }

  String _savedKey(Address a, int index) => a.id ?? '#$index';

  Set<String> _missingRequired(CheckoutFormModel form, String group) => {
        for (final f in form.fieldsFor(group))
          if (f.required && form.value(f.key).isEmpty) f.key,
      };

  /// cards: the default address of each group (else the first one) is chosen and fills the form
  void _chooseDefaultCards(CheckoutFormModel form) {
    if (_saved.isEmpty) return;
    for (final group in const ['billing', 'shipping']) {
      if (_addr.containsKey(group)) continue;
      var index = _saved.indexWhere((a) => group == 'shipping' ? a.isDefaultShipping : a.isDefaultBilling);
      if (index < 0) index = 0;
      _addr[group] = _savedKey(_saved[index], index);
      form.prefill(group, _saved[index], overwrite: true);
      _extra[group] = _missingRequired(form, group);
    }
  }

  void _selectSavedCard(String group, int index) {
    final form = _form;
    if (form == null || index < 0 || index >= _saved.length) return;
    setState(() {
      _addr[group] = _savedKey(_saved[index], index);
      form.prefill(group, _saved[index], overwrite: true);
      _extra[group] = _missingRequired(form, group);
    });
    _syncControllers();
    _scheduleReprice();
  }

  /// "Add new address": reveals the form with the address details emptied (name, phone, email and country stay)
  void _selectNewAddress(String group) {
    final form = _form;
    if (form == null) return;
    setState(() {
      _addr[group] = 'new';
      for (final suffix in const ['company', 'address_1', 'address_2', 'city', 'state', 'postcode']) {
        form.values['${group}_$suffix'] = '';
        form.errors.remove('${group}_$suffix');
      }
    });
    _syncControllers();
    _scheduleReprice();
  }

  void _onAuthChanged(AuthState? previous, AuthState next) {
    final form = _form;
    if (next.isLoggedIn == (previous?.isLoggedIn ?? false)) return;
    if (_loginRequired || form == null) {
      if (next.isLoggedIn) unawaited(_load());
      return;
    }
    setState(() {
      form.loggedIn = next.isLoggedIn;
      form.createAccount = form.mustCreateAccount;
      _prefillUser(form, next.user);
    });
    _syncControllers();
    if (next.isLoggedIn) unawaited(_loadSaved());
  }

  TextEditingController _ctrl(String key) => _controllers.putIfAbsent(key, () => TextEditingController(text: _form?.value(key) ?? ''));

  void _syncControllers() {
    final form = _form;
    if (form == null) return;
    for (final e in _controllers.entries) {
      final v = form.value(e.key);
      if (e.value.text != v) {
        e.value.value = TextEditingValue(text: v, selection: TextSelection.collapsed(offset: v.length));
      }
    }
  }

  GlobalKey _keyFor(String key) => _keys.putIfAbsent(key, GlobalKey.new);

  // ------------------------------------------------------------------------------------------------ editing

  void _onChanged(String key, String v, {bool rebuild = false}) {
    final form = _form;
    if (form == null) return;
    final hadError = form.errors.containsKey(key);
    final reprice = form.set(key, v);
    final structural = key.endsWith('_country');
    if (structural) _syncControllers();
    if (hadError || rebuild || structural) setState(() {});
    if (reprice) _scheduleReprice();
  }

  void _scheduleReprice() {
    _reprice?.cancel();
    _reprice = Timer(widget.repriceDelay, () => unawaited(_repriceNow()));
  }

  Future<void> _repriceNow() async {
    final form = _form;
    if (form == null || !mounted) return;
    try {
      await ref
          .read(cartProvider.notifier)
          .setCustomer(billing: form.addressOf('billing'), shipping: form.usesShippingAddress ? form.addressOf('shipping') : null, shipToDifferent: form.usesShippingAddress);
    } on ApiException catch (e) {
      if (!mounted) return;
      final relevant = {
        for (final f in e.fields.entries)
          if (form.value(f.key).isNotEmpty) f.key: f.value,
      };
      if (relevant.isNotEmpty) setState(() => form.applyServerErrors(relevant));
    } catch (_) {
      // prices refresh on the next change or at order time
    }
  }

  Future<void> _pickAddress(String group) async {
    final picked = await showModalBottomSheet<Address>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: context.tokens.background,
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsetsDirectional.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SectionTitle(ct(sheet, 'checkout.savedAddress'), icon: AppIcons.locationOnOutlined),
              const SizedBox(height: 12),
              for (final a in _saved)
                Padding(
                  padding: const EdgeInsetsDirectional.only(bottom: 8),
                  child: ChoiceTile(selected: false, title: (a.label ?? '').isNotEmpty ? a.label! : a.fullName, subtitle: a.oneLine, onTap: () => Navigator.of(sheet).pop(a)),
                ),
            ],
          ),
        ),
      ),
    );
    final form = _form;
    if (picked == null || form == null || !mounted) return;
    setState(() => form.prefill(group, picked, overwrite: true));
    _syncControllers();
    _scheduleReprice();
  }

  Future<void> _openTerms() async {
    final url = _info?.termsUrl;
    if (url != null && url.isNotEmpty) {
      await context.nav.openUrl(url);
    } else if (widget.termsPage.isNotEmpty) {
      context.nav.open(widget.termsPage);
    }
  }

  // ------------------------------------------------------------------------------------------------ validation / navigation

  List<String> _sections(Cart cart) => ['address', if (cart.needsShipping) 'shipping', 'payment'];

  Set<String> _renderedKeys(CheckoutFormModel form) => {for (final g in form.activeGroups) ...form.fieldsFor(g).map((f) => f.key), 'payment_method', 'terms', 'shipping_method'};

  String _errorMessage(FormError e) => switch (e.kind) {
    FormErrorKind.required => ct(context, 'err.required'),
    FormErrorKind.email => ct(context, 'err.email'),
    FormErrorKind.phone => ct(context, 'err.phone'),
    FormErrorKind.password => ct(context, 'err.password'),
    FormErrorKind.option => ct(context, 'err.option'),
    FormErrorKind.payment => ct(context, 'err.payment'),
    FormErrorKind.terms => ct(context, 'err.terms'),
    FormErrorKind.server => e.message.isEmpty ? ct(context, 'err.required') : e.message,
  };

  String? _err(String key) {
    final e = _form?.errors[key];
    return e == null ? null : _errorMessage(e);
  }

  void _revealFirstError(Cart cart) {
    final form = _form;
    final key = form?.firstErrorKey();
    if (form == null || key == null) return;
    final sections = _sections(cart);
    final section = CheckoutFormModel.sectionOf(key);
    setState(() {
      if (_steps) {
        final i = sections.indexOf(section);
        if (i >= 0) _step = i;
      } else {
        _open = section;
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _keys[key]?.currentContext ?? _topKey.currentContext;
      if (target != null && target.mounted) unawaited(Scrollable.ensureVisible(target, duration: const Duration(milliseconds: 250), alignment: 0.15));
    });
  }

  void _continue(Cart cart) {
    final form = _form;
    if (form == null) return;
    final sections = _sections(cart);
    final current = sections[_step.clamp(0, sections.length - 1)];
    form.validate(sections: {current});
    if (form.errors.keys.any((k) => CheckoutFormModel.sectionOf(k) == current)) {
      _revealFirstError(cart);
      return;
    }
    setState(() => _step = (_step + 1).clamp(0, sections.length - 1));
    _scrollToTop();
  }

  void _scrollToTop() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _topKey.currentContext;
      if (target != null && target.mounted) unawaited(Scrollable.ensureVisible(target, duration: const Duration(milliseconds: 250)));
    });
  }

  // ------------------------------------------------------------------------------------------------ placing the order

  Future<void> _place(Cart cart) async {
    final form = _form;
    if (_placing || form == null) return;
    form.validate();
    if (form.errors.isNotEmpty) {
      setState(() {
        _banner = ct(context, 'checkout.fixErrors');
        _bannerRetry = false;
      });
      _revealFirstError(cart);
      return;
    }
    setState(() {
      _placing = true;
      _banner = null;
      _bannerRetry = false;
      _generalErrors = const [];
    });
    final request = form.toRequest();
    final key = _idem.keyFor(form.fingerprint(userId: ref.read(authProvider).user?.id));
    var signInThenRetry = false;
    try {
      final result = await _submit(request, key);
      if (!mounted) return;
      await _onPlaced(result);
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.code == 'appcanvas_checkout_invalid' || e.status == 422) {
        _applyInvalid(form, e, cart);
      } else if (e.code == 'appcanvas_login_required' || e.isUnauthorized) {
        signInThenRetry = true;
      } else {
        _banner = errorText(context, e);
        _bannerRetry = e.isNetwork || e.status >= 500 || e.code == 'appcanvas_checkout_in_progress';
      }
    } catch (e) {
      if (mounted) {
        _banner = errorText(context, e);
        _bannerRetry = true;
      }
    } finally {
      if (mounted) {
        setState(() {
          _placing = false;
          _waiting = false;
        });
      }
    }
    if (signInThenRetry && mounted) {
      final ok = await ensureSignedIn(context, ref);
      if (ok && mounted) await _place(ref.read(cartProvider).valueOrNull ?? cart);
    }
  }

  Future<CheckoutResult> _submit(CheckoutRequest request, String key) async {
    final repo = ref.read(checkoutRepositoryProvider);
    for (var attempt = 0; ; attempt++) {
      try {
        return await repo.place(request, idempotencyKey: key);
      } on ApiException catch (e) {
        if (e.code != 'appcanvas_checkout_in_progress' || attempt >= _maxInProgressRetries || !mounted) rethrow;
        setState(() => _waiting = true);
        await Future<void>.delayed(widget.inProgressRetryDelay);
      }
    }
  }

  void _applyInvalid(CheckoutFormModel form, ApiException e, Cart cart) {
    form.applyServerErrors(e.fields);
    final rendered = _renderedKeys(form);
    final general = [
      for (final m in asList<Object?>(e.data['errors']))
        if (str(m).isNotEmpty) str(m),
      for (final f in e.fields.entries)
        if (!rendered.contains(f.key) && f.value.isNotEmpty) f.value,
    ];
    for (final k in e.fields.keys) {
      if (!rendered.contains(k)) form.errors.remove(k);
    }
    _generalErrors = general;
    if (general.isEmpty && form.errors.isEmpty) _banner = errorText(context, e);
    if (form.errors.isNotEmpty) _revealFirstError(cart);
  }

  Future<void> _onPlaced(CheckoutResult result) async {
    ref.read(lastPlacedOrderProvider.notifier).state = result.order;
    _idem.reset();
    if (result.auth != null) {
      unawaited(ref.read(authProvider.notifier).refreshUser().catchError((Object _) {}));
    }
    unawaited(ref.read(cartProvider.notifier).refresh().catchError((Object _) {}));
    if (result.paymentType == 'none') {
      _complete(result.order);
      return;
    }
    // webview (or an unknown type): never "completed" without a usable payment page and a server-confirmed payment
    setState(() => _placed = result);
    if (result.paymentType != 'webview' || paymentUriOf(result.paymentUrl) == null) {
      setState(() => _payOutcome = PaymentOutcome(PaymentOutcomeKind.error, orderId: result.order.id));
      return;
    }
    await _pay(result.paymentUrl!);
  }

  void _complete(Order order) {
    widget.track?.call('purchase', props: {'orderId': order.id, 'value': order.total, 'items': order.items.length});
    context.nav.replace('order-success', params: {'id': order.id});
  }

  Future<void> _pay(String url) async {
    final placed = _placed;
    if (placed == null || _paying) return;
    setState(() => _paying = true);
    final outcome = await PaymentPage.open(context, paymentUrl: url, statusUrl: placed.statusUrl, orderId: placed.order.id);
    if (!mounted) return;
    setState(() => _paying = false);
    if (outcome.isPaid) {
      _complete(placed.order);
    } else {
      setState(() => _payOutcome = outcome);
    }
  }

  Future<void> _retryPayment() async {
    final placed = _placed;
    if (placed == null || _paying) return;
    var url = placed.paymentUrl ?? placed.order.payUrl ?? '';
    if (ref.read(authProvider).isLoggedIn) {
      try {
        final order = await ref.read(ordersRepositoryProvider).get(placed.order.id);
        if (!mounted) return;
        if (!order.canPay && outcomeForStatus(order.status) == PaymentOutcomeKind.paid) {
          _complete(order);
          return;
        }
        if ((order.payUrl ?? '').isNotEmpty) url = order.payUrl!;
      } catch (_) {
        // fall back to the URL from the checkout response
      }
    }
    if (url.isNotEmpty && mounted) await _pay(url);
  }

  // ------------------------------------------------------------------------------------------------ build

  bool get _compact => widget.density == 'compact';
  double get _gap => _compact ? 8 : 12;

  /// Hands [data] (or nothing) to the screen dock after this frame; only when it changed.
  void _syncDock(PlaceBarData? data) {
    final dock = _dock;
    if (dock == null || data == _barData) return;
    _barData = data;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final d = _barData;
      if (d == null) {
        dock.remove(this);
      } else {
        dock.put(this, StickyPlaceBar(data: d, onPressed: _primaryPressed));
      }
    });
  }

  /// The primary action of the flow: Continue until the last step, then Place order.
  void _primaryPressed() {
    final form = _form;
    final info = _info;
    if (!mounted || form == null || info == null) return;
    final cart = ref.read(cartProvider).valueOrNull ?? info.cart;
    final sections = _sections(cart);
    final last = !_steps || _step >= sections.length - 1;
    if (last) {
      if (!_placing) unawaited(_place(cart));
    } else {
      _continue(cart);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AuthState>(authProvider, _onAuthChanged);
    final auth = ref.watch(authProvider);
    _dock = widget.stickyPlaceOrder ? ScreenDockScope.maybeOf(context) : null;
    final pad = EdgeInsetsDirectional.symmetric(vertical: _compact ? 8 : 16);
    // every state without the order form takes its bar off the dock
    Widget bare(Widget w) {
      _syncDock(null);
      return w;
    }

    if (_placed != null) return bare(Padding(key: _topKey, padding: pad, child: _paymentState(auth.isLoggedIn)));
    if (_loading) {
      return bare(Padding(
        padding: pad,
        child: const Column(children: [SkeletonBox(height: 28), SizedBox(height: 16), SkeletonBox(height: 52), SizedBox(height: 12), SkeletonBox(height: 52), SizedBox(height: 12), SkeletonBox(height: 52)]),
      ));
    }
    // guest checkout is off in the block, in the release's features, or the server says "sign in" (the store's rule)
    final guestCheckout = widget.guestCheckout && ref.watch(appFeaturesProvider).guestCheckout;
    if (_loginRequired || (!guestCheckout && !auth.isLoggedIn)) {
      return bare(EmptyState(
        icon: AppIcons.lockOutline,
        title: ct(context, 'checkout.signinTitle'),
        message: ct(context, 'checkout.signinText'),
        cta: ct(context, 'checkout.signin'),
        onCta: () => unawaited(ensureSignedIn(context, ref)),
      ));
    }
    final form = _form;
    final info = _info;
    if (_loadError != null || form == null || info == null) {
      return bare(Padding(
        padding: pad,
        child: ErrorRetry(message: _loadError == null ? ct(context, 'checkout.loadError') : errorText(context, _loadError!), onRetry: _load),
      ));
    }
    final cart = ref.watch(cartProvider).valueOrNull ?? info.cart;
    if (cart.isEmpty) {
      return bare(EmptyState(icon: AppIcons.shoppingBagOutlined, title: ct(context, 'checkout.emptyCart'), cta: ct(context, 'cart.continue'), onCta: () => context.nav.open('home')));
    }
    form
      ..needsShipping = cart.needsShipping
      ..needsPayment = cart.needsPayment;
    final sections = _sections(cart);
    if (_step >= sections.length) _step = sections.length - 1;
    final lastStep = !_steps || _step == sections.length - 1;
    final total = cart.totals.f('total');
    final titles = [for (final s in sections) _sectionTitle(s)];
    final progress = widget.progress;

    // the primary action: today's button in the flow, or (stickyPlaceOrder) a bar with the total, docked to the screen when there is a dock
    final barData = PlaceBarData(place: lastStep, total: total, busy: _placing);
    final Widget? primary;
    if (widget.stickyPlaceOrder) {
      if (_dock == null) {
        // no dock around this block (a preview, a test): the bar sits at the end of the flow instead of the button
        _syncDock(null);
        primary = StickyPlaceBar(data: barData, onPressed: _primaryPressed, inFlow: true);
      } else {
        _syncDock(barData);
        primary = null;
      }
    } else if (lastStep) {
      _syncDock(null);
      primary = PrimaryButton(
        key: const ValueKey('checkout-place'),
        label: ct(context, 'checkout.place'),
        trailing: total.isEmpty ? null : total,
        icon: AppIcons.lockOutline,
        busy: _placing,
        onPressed: _placing ? null : () => _place(cart),
      );
    } else {
      _syncDock(null);
      primary = PrimaryButton(key: const ValueKey('checkout-continue'), label: ct(context, 'checkout.continue'), onPressed: () => _continue(cart));
    }

    final children = <Widget>[
      if (_steps && progress == null) ...[
        _StepHeader(titles: titles, current: _step, onTap: (i) => i < _step ? setState(() => _step = i) : null),
        SizedBox(height: _compact ? 12 : 16),
      ] else if (_steps && progress != 'none') ...[
        CheckoutProgress(style: progressStyleOf(progress!), titles: titles, current: _step, onTap: (i) => i < _step ? setState(() => _step = i) : null),
        SizedBox(height: _compact ? 12 : 16),
      ],
      if (_steps) _sectionBody(sections[_step], cart, form, info) else for (final s in sections) ...[_sectionCard(s, cart, form, info), SizedBox(height: _gap)],
      SizedBox(height: _compact ? 12 : 16),
      if (lastStep) ...[const OrderSummaryCard(collapsed: true), SizedBox(height: _gap), const CartTotalsView(), SizedBox(height: _compact ? 12 : 16)],
      if (_waiting) ...[InlineBanner(text: ct(context, 'checkout.processing'), tone: 'info'), SizedBox(height: _gap)],
      for (final m in _generalErrors) ...[InlineBanner(text: m), const SizedBox(height: 8)],
      if (_banner != null) ...[InlineBanner(text: _banner!, action: _bannerRetry ? ct(context, 'retry') : null, onAction: _bannerRetry ? () => _place(cart) : null), SizedBox(height: _gap)],
      ?primary,
      if (lastStep && widget.showTrustRow) Padding(padding: EdgeInsetsDirectional.only(top: primary == null ? 0 : 10), child: const _TrustRow()),
      if (_steps && _step > 0) ...[
        const SizedBox(height: 8),
        Center(
          child: TextButton(
            onPressed: _placing ? null : () => setState(() => _step--),
            style: TextButton.styleFrom(minimumSize: const Size(kTap, kTap)),
            child: Text(ct(context, 'checkout.back')),
          ),
        ),
      ],
    ];
    return Padding(
      key: _topKey,
      padding: pad,
      child: AutofillGroup(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      ),
    );
  }

  String _sectionTitle(String s) => switch (s) {
    'address' => ct(context, 'checkout.address'),
    'shipping' => ct(context, 'checkout.shipping'),
    _ => ct(context, 'checkout.payment'),
  };

  NamedIcon _sectionIcon(String s) => switch (s) {
    'address' => AppIcons.placeOutlined,
    'shipping' => AppIcons.localShippingOutlined,
    _ => AppIcons.creditCard,
  };

  Widget _sectionCard(String s, Cart cart, CheckoutFormModel form, CheckoutInfo info) {
    final accordion = widget.variant == 'accordion';
    final open = !accordion || _open == s;
    final t = context.tokens;
    final hasError = form.errors.keys.any((k) => CheckoutFormModel.sectionOf(k) == s);
    final header = Row(
      children: [
        AppIcon(_sectionIcon(s), size: 20, color: hasError ? t.error : t.primary),
        const SizedBox(width: 8),
        Expanded(
          child: Text(_sectionTitle(s), style: textOf(context, 'subtitle', weight: FontWeight.w600)),
        ),
        if (accordion) AppIcon(open ? AppIcons.expandLess : AppIcons.expandMore, color: t.textMuted),
      ],
    );
    return SectionCard(
      padding: EdgeInsetsDirectional.all(_compact ? 10 : 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (accordion)
            Semantics(
              button: true,
              expanded: open,
              header: true,
              child: InkWell(
                onTap: () => setState(() => _open = open ? '' : s),
                borderRadius: BorderRadius.circular(8),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: kTap),
                  child: header,
                ),
              ),
            )
          else
            Semantics(header: true, child: header),
          if (open) ...[SizedBox(height: _gap), _sectionBody(s, cart, form, info)],
        ],
      ),
    );
  }

  Widget _sectionBody(String s, Cart cart, CheckoutFormModel form, CheckoutInfo info) => switch (s) {
    'address' => _addressSection(form),
    'shipping' => _shippingSection(form),
    _ => _paymentSection(form, info),
  };

  /// `addressStyle: cards` applies to a signed-in shopper who has saved addresses; everybody else gets the form
  bool get _addressCards => widget.addressStyle == 'cards' && ref.read(authProvider).isLoggedIn && _saved.isNotEmpty;

  /// The address of one group: the form (with the saved-address picker button), or saved-address cards + "Add new address".
  List<Widget> _addressGroup(CheckoutFormModel form, String group) {
    if (!_addressCards) {
      final picker = _saved.isEmpty
          ? null
          : TextButton.icon(
              onPressed: () => _pickAddress(group),
              style: TextButton.styleFrom(minimumSize: const Size(kTap, kTap)),
              icon: const AppIcon(AppIcons.bookmarkBorder, size: 18),
              label: Text(ct(context, 'checkout.savedAddress')),
            );
      return [if (picker != null) Align(alignment: AlignmentDirectional.centerStart, child: picker), const SizedBox(height: 10), ..._fields(form, group)];
    }
    final chosen = _addr[group];
    final open = chosen == 'new';
    return [
      SizedBox(height: _compact ? 6 : 10),
      for (var i = 0; i < _saved.length; i++)
        Padding(
          padding: EdgeInsetsDirectional.only(bottom: _compact ? 6 : 8),
          child: AddressCardTile(address: _saved[i], forGroup: group, selected: chosen == _savedKey(_saved[i], i), dense: _compact, enabled: !_placing, onTap: () => _selectSavedCard(group, i)),
        ),
      AddAddressCard(selected: open, dense: _compact, enabled: !_placing, onTap: () => _selectNewAddress(group)),
      SizedBox(height: _compact ? 8 : 12),
      // the form: all of it for a new address; for a saved one only what the saved address did not fill (or the server rejected)
      ..._fields(form, group, only: open ? null : (f) => (_extra[group]?.contains(f.key) ?? false) || form.errors.containsKey(f.key)),
    ];
  }

  Widget _addressSection(CheckoutFormModel form) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(ct(context, 'checkout.billing')),
        ..._addressGroup(form, 'billing'),
        if (form.showShipToDifferent)
          CheckRow(
            value: form.shipToDifferent,
            label: ct(context, 'checkout.shipDifferent'),
            onChanged: (v) {
              setState(() => form.shipToDifferent = v);
              _scheduleReprice();
            },
          ),
        if (form.usesShippingAddress) ...[
          SizedBox(height: _gap),
          SectionTitle(ct(context, 'checkout.shippingAddress')),
          ..._addressGroup(form, 'shipping'),
        ],
        if (form.canCreateAccount) ...[
          CheckRow(value: form.createAccount, enabled: !form.mustCreateAccount, label: ct(context, 'checkout.createAccount'), onChanged: (v) => setState(() => form.createAccount = v)),
          if (form.createAccount) ...[const SizedBox(height: 8), ..._fields(form, 'account')],
        ],
      ],
    );
  }

  Widget _shippingSection(CheckoutFormModel form) {
    final error = _err('shipping_method');
    return KeyedSubtree(
      key: _keyFor('shipping_method'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (form.needsShipping) const ShippingRatesView() else Text(ct(context, 'checkout.noShipping'), style: textOf(context, 'bodySmall', color: context.tokens.textMuted)),
          if (error != null) Text(error, style: textOf(context, 'caption', color: context.tokens.error)),
        ],
      ),
    );
  }

  Widget _paymentSection(CheckoutFormModel form, CheckoutInfo info) {
    final t = context.tokens;
    final paymentError = _err('payment_method');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        KeyedSubtree(
          key: _keyFor('payment_method'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SectionTitle(ct(context, 'checkout.paymentMethod')),
              const SizedBox(height: 10),
              if (!form.needsPayment)
                Text(ct(context, 'checkout.noPayment'), style: textOf(context, 'bodySmall', color: t.textMuted))
              else if (info.gateways.isEmpty)
                InlineBanner(text: ct(context, 'checkout.noGateways'))
              else
                for (final g in info.gateways)
                  Padding(
                    padding: EdgeInsetsDirectional.only(bottom: _compact ? 6 : 8),
                    child: widget.paymentStyle == 'cards'
                        ? PaymentCardTile(
                            gateway: g,
                            selected: form.paymentMethod == g.id,
                            dense: _compact,
                            enabled: !_placing,
                            onTap: () => setState(() {
                              form.paymentMethod = g.id;
                              form.errors.remove('payment_method');
                            }),
                          )
                        : ChoiceTile(
                            selected: form.paymentMethod == g.id,
                            title: g.title,
                            subtitle: form.paymentMethod == g.id ? g.description : null,
                            enabled: !_placing,
                            onTap: () => setState(() {
                              form.paymentMethod = g.id;
                              form.errors.remove('payment_method');
                            }),
                          ),
                  ),
              if (paymentError != null) Text(paymentError, style: textOf(context, 'caption', color: t.error)),
            ],
          ),
        ),
        if (info.couponsEnabled && ref.watch(appFeaturesProvider).coupons) ...[const SizedBox(height: 12), const CouponBox()],
        if (form.showOrderNotes) ...[const SizedBox(height: 12), ..._fields(form, 'order')],
        if (info.termsRequired)
          KeyedSubtree(
            key: _keyFor('terms'),
            child: CheckRow(
              value: form.terms,
              label: ct(context, 'checkout.terms'),
              error: _err('terms'),
              onChanged: (v) => setState(() {
                form.terms = v;
                form.errors.remove('terms');
              }),
              trailing: ((info.termsUrl ?? '').isNotEmpty || widget.termsPage.isNotEmpty)
                  ? Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton(
                        onPressed: _openTerms,
                        style: TextButton.styleFrom(minimumSize: const Size(kTap, kTap)),
                        child: Text(ct(context, 'checkout.termsLink')),
                      ),
                    )
                  : null,
            ),
          ),
        if (info.privacyText.isNotEmpty) ...[const SizedBox(height: 8), Text(info.privacyText, style: textOf(context, 'caption', color: t.textMuted))],
      ],
    );
  }

  List<Widget> _fields(CheckoutFormModel form, String group, {bool Function(ResolvedField f)? only}) => [
    for (final f in form.fieldsFor(group))
      if (only == null || only(f))
        Padding(
          padding: EdgeInsetsDirectional.only(bottom: _gap),
          child: KeyedSubtree(key: _keyFor(f.key), child: _input(form, f)),
        ),
  ];

  Widget _input(CheckoutFormModel form, ResolvedField f) {
    final label = f.label.isNotEmpty ? f.label : (f.key == 'order_comments' ? ct(context, 'checkout.notes') : f.key);
    final error = _err(f.key);
    switch (f.kind) {
      case 'select':
        return PickerField(label: label, options: f.options, value: form.value(f.key), required: f.required, error: error, enabled: !_placing, onSelected: (v) => _onChanged(f.key, v, rebuild: true));
      case 'checkbox':
        return CheckRow(value: form.value(f.key) == '1', label: f.required ? '$label *' : label, error: error, onChanged: (v) => _onChanged(f.key, v ? '1' : '', rebuild: true));
      default:
        final multiline = f.kind == 'textarea';
        return TextField(
          controller: _ctrl(f.key),
          enabled: !_placing,
          keyboardType: switch (f.kind) {
            'email' => TextInputType.emailAddress,
            'tel' => TextInputType.phone,
            'textarea' => TextInputType.multiline,
            _ => f.suffix == 'postcode' ? TextInputType.visiblePassword : TextInputType.text,
          },
          textCapitalization: (f.kind == 'text' && f.suffix != 'postcode') ? TextCapitalization.words : TextCapitalization.none,
          autocorrect: f.kind == 'textarea',
          obscureText: f.kind == 'password',
          autofillHints: autofillHintsFor(f.field.autocomplete),
          textInputAction: multiline ? TextInputAction.newline : TextInputAction.next,
          minLines: multiline ? 3 : 1,
          maxLines: multiline ? 5 : 1,
          style: textOf(context, 'body'),
          onChanged: (v) => _onChanged(f.key, v),
          decoration: commerceInputDecoration(context, label: label, required: f.required, error: error, hint: f.field.placeholder.isEmpty ? null : f.field.placeholder),
        );
    }
  }

  Widget _paymentState(bool loggedIn) {
    final placed = _placed!;
    final outcome = _payOutcome;
    final t = context.tokens;
    if (outcome == null) {
      return Column(
        children: [
          const SizedBox(height: 24),
          CircularProgressIndicator(color: t.primary),
          const SizedBox(height: 16),
          Text(
            ct(context, 'checkout.processing'),
            textAlign: TextAlign.center,
            style: textOf(context, 'body', color: t.textMuted),
          ),
          const SizedBox(height: 16),
          SecondaryButton(label: ct(context, 'pay.payNow'), onPressed: _paying ? null : _retryPayment),
        ],
      );
    }
    final failed = outcome.kind == PaymentOutcomeKind.failed || outcome.kind == PaymentOutcomeKind.error;
    final startError = outcome.kind == PaymentOutcomeKind.error;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        AppIcon(failed ? AppIcons.errorOutline : AppIcons.schedule, size: 56, color: failed ? t.error : t.warning),
        const SizedBox(height: 12),
        Text(ct(context, startError ? 'pay.startError' : (failed ? 'pay.failedTitle' : 'pay.pendingTitle')), textAlign: TextAlign.center, style: textOf(context, 'title')),
        const SizedBox(height: 6),
        Text(
          ct(context, startError ? 'pay.startErrorText' : 'pay.incompleteText', {'number': placed.order.number}),
          textAlign: TextAlign.center,
          style: textOf(context, 'body', color: t.textMuted),
        ),
        const SizedBox(height: 20),
        PrimaryButton(label: ct(context, failed ? 'retry' : 'pay.payNow'), icon: AppIcons.lockOutline, busy: _paying, onPressed: _retryPayment),
        const SizedBox(height: 8),
        if (loggedIn)
          SecondaryButton(
            label: ct(context, 'pay.viewOrder'),
            expand: true,
            onPressed: () => context.nav.open('order', params: {'id': placed.order.id}),
          ),
        TextButton(
          onPressed: () => context.nav.open('home'),
          style: TextButton.styleFrom(minimumSize: const Size(kTap, kTap)),
          child: Text(ct(context, 'cart.continue')),
        ),
      ],
    );
  }
}

class _StepHeader extends StatelessWidget {
  const _StepHeader({required this.titles, required this.current, required this.onTap});
  final List<String> titles;
  final int current;
  final void Function(int index) onTap;
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Semantics(
      label: ct(context, 'checkout.step', {'n': current + 1, 'total': titles.length, 'name': titles[current]}),
      excludeSemantics: true,
      child: LayoutBuilder(
        builder: (context, c) {
          // every label at its natural width when they all fit (connectors take the rest); otherwise only the current
          // step keeps its label, so nothing is cut to "Payme…"
          final scaler = MediaQuery.textScalerOf(context);
          double w(int i) {
            final tp = TextPainter(
              text: TextSpan(text: titles[i], style: textOf(context, 'label')),
              textDirection: Directionality.of(context),
              textScaler: scaler,
              maxLines: 1,
            )..layout();
            return tp.width;
          }

          var need = 0.0;
          for (var i = 0; i < titles.length; i++) {
            need += 28 + 6 + w(i) + (i < titles.length - 1 ? 12 + 16 : 0);
          }
          final all = !c.hasBoundedWidth || need <= c.maxWidth;
          return Row(
            children: [
              for (var i = 0; i < titles.length; i++) ...[
                InkWell(
                  onTap: () => onTap(i),
                  borderRadius: BorderRadius.circular(999),
                  child: Container(
                    width: 28,
                    height: 28,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: i <= current ? t.primary : t.surfaceAlt),
                    child: i < current
                        ? AppIcon(AppIcons.check, size: 16, color: t.onPrimary)
                        : Text(
                            '${i + 1}',
                            style: textOf(context, 'label', color: i <= current ? t.onPrimary : t.textMuted, weight: FontWeight.w600),
                          ),
                  ),
                ),
                if (all || i == current) ...[
                  const SizedBox(width: 6),
                  Flexible(
                    flex: all ? 0 : 1,
                    child: Text(
                      titles[i],
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textOf(context, 'label', color: i == current ? t.textColor : t.textMuted),
                    ),
                  ),
                ],
                if (i < titles.length - 1)
                  Expanded(
                    child: Container(
                      height: 2,
                      constraints: const BoxConstraints(minWidth: 16),
                      margin: const EdgeInsetsDirectional.symmetric(horizontal: 6),
                      color: i < current ? t.primary : t.border,
                    ),
                  ),
              ],
            ],
          );
        },
      ),
    );
  }
}

/// What the primary-action bar shows: Continue / Place order, the order total, busy while the order is being placed.
@immutable
class PlaceBarData {
  const PlaceBarData({required this.place, required this.total, required this.busy});
  final bool place;
  final String total;
  final bool busy;
  @override
  bool operator ==(Object other) => other is PlaceBarData && other.place == place && other.total == total && other.busy == busy;
  @override
  int get hashCode => Object.hash(place, total, busy);
}

/// `stickyPlaceOrder`: the total (caption over a bold amount) and the primary action in one bar. It lives in the screen dock; the
/// flow draws it itself (at its end) when there is no dock. It carries no outer inset: the dock supplies it.
class StickyPlaceBar extends StatelessWidget {
  const StickyPlaceBar({super.key, required this.data, required this.onPressed, this.inFlow = false});
  final PlaceBarData data;
  final VoidCallback onPressed;
  final bool inFlow;

  @override
  Widget build(BuildContext context) {
    final bar = TotalActionBar(
      buttonKey: ValueKey(data.place ? 'checkout-place' : 'checkout-continue'),
      label: ct(context, data.place ? 'checkout.place' : 'checkout.continue'),
      total: data.total,
      icon: data.place ? AppIcons.lockOutline : null,
      busy: data.busy,
      onPressed: data.busy ? null : onPressed,
    );
    return inFlow ? bar : Semantics(container: true, child: bar);
  }
}

/// "Payments are encrypted" with a lock, centred under the primary action.
class _TrustRow extends StatelessWidget {
  const _TrustRow();
  @override
  Widget build(BuildContext context) {
    final muted = context.tokens.textMuted;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        AppIcon(AppIcons.lockOutline, size: 14, color: muted),
        const SizedBox(width: 6),
        Flexible(child: Text(ct(context, 'checkout.trust'), textAlign: TextAlign.center, style: textOf(context, 'caption', color: muted))),
      ],
    );
  }
}
