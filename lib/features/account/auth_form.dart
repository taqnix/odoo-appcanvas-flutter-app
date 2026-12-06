// auth.form — sign in / create account (+ forgot password, Google / Apple). Props: mode (login|register|both),
// providers (google|apple|facebook), askPhone. Social buttons appear only when the prop AND the release
// (`auth.providers`, `auth.clientIds`) allow them; Facebook has no native SDK in this build and is never shown.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/features.dart';
import '../../core/json.dart';
import '../../core/models/common.dart';
import '../../core/providers.dart';
import '../../engine/contracts.dart';
import 'account_strings.dart';
import 'social_sign_in.dart';
import 'widgets.dart';
import '../../engine/app_icons.dart';

Widget buildAuthForm(BuildContext context, NodeContext n) => n.styled(AuthForm(
      mode: n.option('mode', fallback: 'both'),
      providers: [for (final p in asList<Object?>(n.value('providers'))) '$p'],
      askPhone: n.flag('askPhone'),
      startWithRegister: n.screenSlug == 'register' || n.screenKind == 'register',
    ));

class AuthForm extends ConsumerStatefulWidget {
  const AuthForm({super.key, this.mode = 'both', this.providers = const [], this.askPhone = false, this.startWithRegister = false});
  final String mode;
  final List<String> providers;
  final bool askPhone;
  final bool startWithRegister;

  @override
  ConsumerState<AuthForm> createState() => _AuthFormState();
}

class _AuthFormState extends ConsumerState<AuthForm> {
  final _form = GlobalKey<FormState>();
  final _login = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _first = TextEditingController();
  final _last = TextEditingController();
  final _phone = TextEditingController();
  late bool _register = widget.mode == 'register' || (widget.mode == 'both' && widget.startWithRegister);
  bool _busy = false;
  String? _error;
  Map<String, String> _fieldErrors = const {};

  @override
  void dispose() {
    for (final c in [_login, _email, _password, _first, _last, _phone]) {
      c.dispose();
    }
    super.dispose();
  }

  Set<String> _allowedSocial() {
    final auth = asMap(ref.watch(releaseConfigProvider)['auth']);
    final enabled = {for (final p in asList<Object?>(auth['providers'])) '$p'};
    final ids = asMap(auth['clientIds']);
    final social = ref.read(socialSignInProvider);
    return {
      if (widget.providers.contains('google') && enabled.contains('google') && asList<Object?>(ids['google']).isNotEmpty) 'google',
      if (widget.providers.contains('apple') && enabled.contains('apple') && social.appleSupported) 'apple',
    };
  }

  void _switch(bool register) => setState(() {
        _register = register;
        _error = null;
        _fieldErrors = const {};
      });

  Future<void> _run(Future<void> Function() action) async {
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
      _fieldErrors = const {};
    });
    try {
      await action();
      TextInput.finishAutofillContext();
      if (!mounted) return;
      final nav = Navigator.of(context);
      if (nav.canPop()) {
        nav.pop(true);
      } else if (!ref.read(appFeaturesProvider).loginRequired) {
        context.nav.replace('account');
      } // else: "Sign-in required" — the router's gate takes the shopper to the first screen
    } on SocialCancelled {
      if (mounted) setState(() => _error = null);
    } on SocialUnavailable {
      if (mounted) setState(() => _error = at(context, 'social.unavailable'));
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

  void _submit() {
    if (!(_form.currentState?.validate() ?? false)) return;
    final auth = ref.read(authProvider.notifier);
    if (_register) {
      _run(() => auth.register(email: _email.text.trim(), password: _password.text, firstName: _first.text.trim(), lastName: _last.text.trim(), phone: _phone.text.trim()));
    } else {
      _run(() => auth.login(_login.text.trim(), _password.text));
    }
  }

  void _social(String provider) {
    final social = ref.read(socialSignInProvider);
    _run(() async {
      final c = provider == 'apple' ? await social.apple() : await social.google();
      await ref.read(authProvider.notifier).social(provider: c.provider, idToken: c.idToken, firstName: c.firstName, lastName: c.lastName, nonce: c.nonce);
    });
  }

  Future<void> _forgot() async {
    final sent = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => ForgotPasswordSheet(initialEmail: _login.text.contains('@') ? _login.text.trim() : ''),
    );
    if (sent == true && mounted) showToast(context, at(context, 'forgot.sent'), tone: 'success');
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final social = _allowedSocial();
    final fe = _fieldErrors;
    return AutofillGroup(
      child: Form(
        key: _form,
        // no side padding of its own: the block lines up with its siblings; spacing comes from the node style
        child: Padding(
          padding: const EdgeInsetsDirectional.only(top: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.mode == 'both') ...[
                SegmentedButton<bool>(
                  key: const ValueKey('auth.mode'),
                  segments: [
                    ButtonSegment(value: false, label: Text(at(context, 'signIn'), maxLines: 1, overflow: TextOverflow.ellipsis)),
                    ButtonSegment(value: true, label: Text(at(context, 'signUp'), maxLines: 1, overflow: TextOverflow.ellipsis)),
                  ],
                  selected: {_register},
                  showSelectedIcon: false,
                  onSelectionChanged: _busy ? null : (s) => _switch(s.first),
                ),
                const SizedBox(height: 20),
              ],
              if (_register) ...[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: AccountField(
                        fieldKey: const ValueKey('auth.firstName'),
                        controller: _first,
                        label: at(context, 'firstName'),
                        autofillHints: const [AutofillHints.givenName],
                        textCapitalization: TextCapitalization.words,
                        enabled: !_busy,
                        error: fe['firstName'],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: AccountField(
                        fieldKey: const ValueKey('auth.lastName'),
                        controller: _last,
                        label: at(context, 'lastName'),
                        autofillHints: const [AutofillHints.familyName],
                        textCapitalization: TextCapitalization.words,
                        enabled: !_busy,
                        error: fe['lastName'],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                AccountField(
                  fieldKey: const ValueKey('auth.email'),
                  controller: _email,
                  label: at(context, 'email'),
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.email],
                  validator: (v) => validateEmail(context, v),
                  enabled: !_busy,
                  error: fe['email'],
                ),
                if (widget.askPhone) ...[
                  const SizedBox(height: 12),
                  AccountField(
                    fieldKey: const ValueKey('auth.phone'),
                    controller: _phone,
                    label: at(context, 'phone'),
                    keyboardType: TextInputType.phone,
                    autofillHints: const [AutofillHints.telephoneNumber],
                    validator: (v) => validatePhone(context, v),
                    enabled: !_busy,
                    error: fe['phone'],
                  ),
                ],
                const SizedBox(height: 12),
                PasswordField(
                  fieldKey: const ValueKey('auth.password'),
                  controller: _password,
                  label: at(context, 'password'),
                  autofillHints: const [AutofillHints.newPassword],
                  validator: (v) => validatePassword(context, v),
                  onSubmitted: (_) => _submit(),
                  enabled: !_busy,
                  error: fe['password'],
                ),
              ] else ...[
                AccountField(
                  fieldKey: const ValueKey('auth.login'),
                  controller: _login,
                  label: at(context, 'emailOrUsername'),
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.username, AutofillHints.email],
                  validator: (v) => (v ?? '').contains('@') ? validateEmail(context, v) : validateRequired(context, v),
                  enabled: !_busy,
                  error: fe['login'] ?? fe['email'],
                ),
                const SizedBox(height: 12),
                PasswordField(
                  fieldKey: const ValueKey('auth.password'),
                  controller: _password,
                  label: at(context, 'password'),
                  validator: (v) => validateRequired(context, v),
                  onSubmitted: (_) => _submit(),
                  enabled: !_busy,
                  error: fe['password'],
                ),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton(
                    key: const ValueKey('auth.forgot'),
                    style: TextButton.styleFrom(minimumSize: const Size(44, 44), foregroundColor: t.primary),
                    onPressed: _busy ? null : _forgot,
                    child: Text(at(context, 'forgot')),
                  ),
                ),
              ],
              if (_error != null) ...[const SizedBox(height: 12), ErrorBanner(_error!)],
              const SizedBox(height: 16),
              PrimaryButton(
                buttonKey: const ValueKey('auth.submit'),
                label: at(context, _register ? 'signUp' : 'signIn'),
                loading: _busy,
                onPressed: _submit,
              ),
              if (widget.mode != 'both')
                // single-mode screens still offer the other form (switches in place, so a sign-in modal keeps working)
                Padding(
                  padding: const EdgeInsetsDirectional.only(top: 8),
                  child: Wrap(
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(at(context, _register ? 'haveAccount' : 'noAccount'), style: t.text('body').copyWith(color: t.textMuted)),
                      TextButton(
                        key: const ValueKey('auth.switch'),
                        style: TextButton.styleFrom(minimumSize: const Size(44, 44), foregroundColor: t.primary),
                        onPressed: _busy ? null : () => _switch(!_register),
                        child: Text(at(context, _register ? 'signIn' : 'signUp')),
                      ),
                    ],
                  ),
                ),
              if (social.isNotEmpty) ...[
                const SizedBox(height: 20),
                Row(children: [
                  Expanded(child: Divider(color: t.border)),
                  Padding(padding: const EdgeInsetsDirectional.symmetric(horizontal: 12), child: Text(at(context, 'or'), style: t.text('caption').copyWith(color: t.textMuted))),
                  Expanded(child: Divider(color: t.border)),
                ]),
                const SizedBox(height: 16),
                for (final p in const ['apple', 'google'])
                  if (social.contains(p))
                    Padding(
                      padding: const EdgeInsetsDirectional.only(bottom: 10),
                      child: OutlinedButton.icon(
                        key: ValueKey('auth.social.$p'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: Size(44, t.buttonHeight < 44 ? 44 : t.buttonHeight),
                          foregroundColor: t.textColor,
                          side: BorderSide(color: t.border),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(t.buttonRadius)),
                        ),
                        onPressed: _busy ? null : () => _social(p),
                        icon: AppIcon(p == 'apple' ? AppIcons.apple : AppIcons.gMobiledata, size: 26),
                        label: Text(at(context, p), maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                    ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class ForgotPasswordSheet extends ConsumerStatefulWidget {
  const ForgotPasswordSheet({super.key, this.initialEmail = ''});
  final String initialEmail;
  @override
  ConsumerState<ForgotPasswordSheet> createState() => _ForgotPasswordSheetState();
}

class _ForgotPasswordSheetState extends ConsumerState<ForgotPasswordSheet> {
  final _form = GlobalKey<FormState>();
  late final _email = TextEditingController(text: widget.initialEmail);
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(authProvider.notifier).forgotPassword(_email.text.trim());
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _error = errorText(context, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: EdgeInsetsDirectional.only(start: 16, end: 16, bottom: 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(header: true, child: Text(at(context, 'forgot.title'), style: t.text('title').copyWith(color: t.textColor))),
            const SizedBox(height: 8),
            Text(at(context, 'forgot.body'), style: t.text('bodySmall').copyWith(color: t.textMuted)),
            const SizedBox(height: 16),
            AccountField(
              fieldKey: const ValueKey('forgot.email'),
              controller: _email,
              label: at(context, 'email'),
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => _send(),
              validator: (v) => validateEmail(context, v),
              enabled: !_busy,
            ),
            if (_error != null) ...[const SizedBox(height: 12), ErrorBanner(_error!)],
            const SizedBox(height: 16),
            PrimaryButton(buttonKey: const ValueKey('forgot.send'), label: at(context, 'forgot.send'), loading: _busy, onPressed: _send),
          ],
        ),
      ),
    );
  }
}
