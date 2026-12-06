// profile.form — name / phone / email / password (sensitive changes need the current password) + delete account.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/json.dart';
import '../../core/models/account.dart';
import '../../core/models/common.dart';
import '../../core/providers.dart';
import '../../engine/contracts.dart';
import 'account_strings.dart';
import 'widgets.dart';

Widget buildProfileForm(BuildContext context, NodeContext n) => n.styled(const ProfileForm());

class ProfileForm extends ConsumerWidget {
  const ProfileForm({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authProvider);
    final user = auth.user;
    if (auth.status == AuthStatus.unknown) return const LoadingBox();
    if (!auth.isLoggedIn || user == null) return const SignInRequired();
    return _ProfileEditor(key: ValueKey(user.id), user: user);
  }
}

class _ProfileEditor extends ConsumerStatefulWidget {
  const _ProfileEditor({super.key, required this.user});
  final User user;
  @override
  ConsumerState<_ProfileEditor> createState() => _ProfileEditorState();
}

class _ProfileEditorState extends ConsumerState<_ProfileEditor> {
  final _form = GlobalKey<FormState>();
  late final _first = TextEditingController(text: widget.user.firstName);
  late final _last = TextEditingController(text: widget.user.lastName);
  late final _phone = TextEditingController(text: widget.user.phone);
  late final _email = TextEditingController(text: widget.user.email);
  final _newPassword = TextEditingController();
  final _current = TextEditingController();
  bool _busy = false;
  String? _error;
  Map<String, String> _fieldErrors = const {};

  @override
  void dispose() {
    for (final c in [_first, _last, _phone, _email, _newPassword, _current]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _sensitive => _email.text.trim().toLowerCase() != widget.user.email.toLowerCase() || _newPassword.text.isNotEmpty;

  Future<void> _save() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
      _fieldErrors = const {};
    });
    try {
      final emailChanged = _email.text.trim().toLowerCase() != widget.user.email.toLowerCase();
      final user = await ref.read(accountRepositoryProvider).update(
            firstName: _first.text.trim(),
            lastName: _last.text.trim(),
            phone: _phone.text.trim(),
            email: emailChanged ? _email.text.trim() : null,
            newPassword: _newPassword.text.isEmpty ? null : _newPassword.text,
            currentPassword: _sensitive ? _current.text : null,
          );
      ref.read(authProvider.notifier).setUser(user);
      _newPassword.clear();
      _current.clear();
      if (mounted) showToast(context, at(context, 'saved'), tone: 'success');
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

  Future<void> _delete() async {
    final deleted = await showDialog<bool>(context: context, builder: (_) => const DeleteAccountDialog());
    if (deleted != true || !mounted) return;
    showToast(context, at(context, 'delete.done'));
    final nav = Navigator.of(context);
    if (nav.canPop()) {
      nav.pop();
    } else {
      context.nav.replace('account');
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final fe = _fieldErrors;
    return AutofillGroup(
      child: Form(
        key: _form,
        child: Padding(
          padding: const EdgeInsetsDirectional.symmetric(vertical: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              SectionTitle(at(context, 'profile.title')),
              AccountField(fieldKey: const ValueKey('profile.firstName'), controller: _first, label: at(context, 'firstName'), autofillHints: const [AutofillHints.givenName], textCapitalization: TextCapitalization.words, enabled: !_busy, error: fe['firstName']),
              const SizedBox(height: 12),
              AccountField(fieldKey: const ValueKey('profile.lastName'), controller: _last, label: at(context, 'lastName'), autofillHints: const [AutofillHints.familyName], textCapitalization: TextCapitalization.words, enabled: !_busy, error: fe['lastName']),
              const SizedBox(height: 12),
              AccountField(
                fieldKey: const ValueKey('profile.phone'),
                controller: _phone,
                label: at(context, 'phone'),
                keyboardType: TextInputType.phone,
                autofillHints: const [AutofillHints.telephoneNumber],
                validator: (v) => validatePhone(context, v),
                enabled: !_busy,
                error: fe['phone'],
              ),
              const SizedBox(height: 20),
              SectionTitle(at(context, 'profile.security'), hint: at(context, 'profile.securityHint')),
              AccountField(
                fieldKey: const ValueKey('profile.email'),
                controller: _email,
                label: at(context, 'email'),
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.email],
                validator: (v) => validateEmail(context, v),
                enabled: !_busy,
                error: fe['email'],
              ),
              const SizedBox(height: 12),
              PasswordField(
                fieldKey: const ValueKey('profile.newPassword'),
                controller: _newPassword,
                label: at(context, 'newPassword'),
                autofillHints: const [AutofillHints.newPassword],
                textInputAction: TextInputAction.next,
                validator: (v) => validatePassword(context, v, optional: true),
                enabled: !_busy,
                error: fe['newPassword'],
              ),
              const SizedBox(height: 12),
              PasswordField(
                fieldKey: const ValueKey('profile.currentPassword'),
                controller: _current,
                label: at(context, 'currentPassword'),
                validator: (v) => (_sensitive && (v ?? '').isEmpty) ? at(context, 'v.match') : null,
                onSubmitted: (_) => _save(),
                enabled: !_busy,
                error: fe['currentPassword'],
              ),
              if (_error != null) ...[const SizedBox(height: 12), ErrorBanner(_error!)],
              const SizedBox(height: 16),
              PrimaryButton(buttonKey: const ValueKey('profile.save'), label: at(context, 'save'), loading: _busy, onPressed: _save),
              const SizedBox(height: 32),
              SectionTitle(at(context, 'profile.danger'), hint: at(context, 'profile.dangerHint')),
              OutlinedButton(
                key: const ValueKey('profile.delete'),
                style: OutlinedButton.styleFrom(minimumSize: const Size(44, 44), foregroundColor: t.error, side: BorderSide(color: t.error)),
                onPressed: _busy ? null : _delete,
                child: Text(at(context, 'profile.danger')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Confirms with the password, then deletes the account (pops `true` on success).
class DeleteAccountDialog extends ConsumerStatefulWidget {
  const DeleteAccountDialog({super.key});
  @override
  ConsumerState<DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends ConsumerState<DeleteAccountDialog> {
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _confirm() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(authProvider.notifier).deleteAccount(password: _password.text);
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
    return AlertDialog(
      title: Text(at(context, 'delete.title')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(at(context, 'delete.body')),
            const SizedBox(height: 16),
            PasswordField(fieldKey: const ValueKey('delete.password'), controller: _password, label: at(context, 'delete.passwordHint'), onSubmitted: (_) => _confirm(), enabled: !_busy),
            if (_error != null) ...[const SizedBox(height: 12), ErrorBanner(_error!)],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.of(context).pop(false), child: Text(at(context, 'cancel'))),
        TextButton(
          key: const ValueKey('delete.confirm'),
          style: TextButton.styleFrom(foregroundColor: t.error),
          onPressed: _busy ? null : _confirm,
          child: _busy ? SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2, color: t.error)) : Text(at(context, 'delete')),
        ),
      ],
    );
  }
}
