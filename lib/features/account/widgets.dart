// Small shared widgets of the account blocks (fields, buttons, states). Colours/radius come from design tokens.
import 'package:flutter/material.dart';

import '../../engine/contracts.dart';
import 'account_strings.dart';
import '../../engine/app_icons.dart';

InputDecoration accountInput(BuildContext context, String label, {Widget? suffix, String? hint, String? error}) {
  final t = context.tokens;
  final radius = BorderRadius.circular(t.inputRadius);
  return InputDecoration(
    labelText: label,
    hintText: hint,
    errorText: error,
    errorMaxLines: 3,
    suffixIcon: suffix,
    filled: true,
    fillColor: t.surface,
    border: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide(color: t.border)),
    enabledBorder: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide(color: t.border)),
    focusedBorder: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide(color: t.primary, width: 1.6)),
    errorBorder: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide(color: t.error)),
  );
}

class AccountField extends StatelessWidget {
  const AccountField({
    super.key,
    required this.controller,
    required this.label,
    this.validator,
    this.keyboardType,
    this.autofillHints,
    this.textInputAction = TextInputAction.next,
    this.onSubmitted,
    this.enabled = true,
    this.error,
    this.textCapitalization = TextCapitalization.none,
    this.fieldKey,
  });
  final TextEditingController controller;
  final String label;
  final FormFieldValidator<String>? validator;
  final TextInputType? keyboardType;
  final Iterable<String>? autofillHints;
  final TextInputAction textInputAction;
  final ValueChanged<String>? onSubmitted;
  final bool enabled;
  final String? error;
  final TextCapitalization textCapitalization;
  final Key? fieldKey;

  @override
  Widget build(BuildContext context) => TextFormField(
        key: fieldKey,
        controller: controller,
        enabled: enabled,
        validator: validator,
        keyboardType: keyboardType,
        autofillHints: enabled ? autofillHints : null,
        textInputAction: textInputAction,
        textCapitalization: textCapitalization,
        onFieldSubmitted: onSubmitted,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        style: context.tokens.text('body').copyWith(color: context.tokens.textColor),
        decoration: accountInput(context, label, error: error),
      );
}

class PasswordField extends StatefulWidget {
  const PasswordField({
    super.key,
    required this.controller,
    required this.label,
    this.validator,
    this.autofillHints = const [AutofillHints.password],
    this.textInputAction = TextInputAction.done,
    this.onSubmitted,
    this.enabled = true,
    this.error,
    this.fieldKey,
  });
  final TextEditingController controller;
  final String label;
  final FormFieldValidator<String>? validator;
  final Iterable<String> autofillHints;
  final TextInputAction textInputAction;
  final ValueChanged<String>? onSubmitted;
  final bool enabled;
  final String? error;
  final Key? fieldKey;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _obscure = true;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return TextFormField(
      key: widget.fieldKey,
      controller: widget.controller,
      enabled: widget.enabled,
      obscureText: _obscure,
      autocorrect: false,
      enableSuggestions: false,
      validator: widget.validator,
      autofillHints: widget.enabled ? widget.autofillHints : null,
      keyboardType: TextInputType.visiblePassword,
      textInputAction: widget.textInputAction,
      onFieldSubmitted: widget.onSubmitted,
      autovalidateMode: AutovalidateMode.onUserInteraction,
      style: t.text('body').copyWith(color: t.textColor),
      decoration: accountInput(
        context,
        widget.label,
        error: widget.error,
        suffix: IconButton(
          tooltip: at(context, _obscure ? 'showPassword' : 'hidePassword'),
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          icon: AppIcon(_obscure ? AppIcons.visibilityOutlined : AppIcons.visibilityOffOutlined, color: t.textMuted),
          onPressed: () => setState(() => _obscure = !_obscure),
        ),
      ),
    );
  }
}

class PrimaryButton extends StatelessWidget {
  const PrimaryButton({super.key, required this.label, required this.onPressed, this.loading = false, this.danger = false, this.buttonKey});
  final String label;
  final VoidCallback? onPressed;
  final bool loading;
  final bool danger;
  final Key? buttonKey;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final bg = danger ? t.error : t.primary;
    return SizedBox(
      width: double.infinity,
      child: FilledButton(
        key: buttonKey,
        style: FilledButton.styleFrom(
          backgroundColor: bg,
          foregroundColor: t.onPrimary,
          minimumSize: Size(44, t.buttonHeight < 44 ? 44 : t.buttonHeight),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(t.buttonRadius)),
        ),
        onPressed: loading ? null : onPressed,
        child: loading
            ? Semantics(label: label, child: SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2, color: t.onPrimary)))
            : Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.text('button').copyWith(color: t.onPrimary)),
      ),
    );
  }
}

/// Inline error message (form-level), announced to screen readers.
class ErrorBanner extends StatelessWidget {
  const ErrorBanner(this.message, {super.key});
  final String message;
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Semantics(
      liveRegion: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsetsDirectional.all(12),
        decoration: BoxDecoration(color: t.error.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(t.inputRadius), border: Border.all(color: t.error.withValues(alpha: 0.4))),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppIcon(AppIcons.errorOutline, size: 20, color: t.error),
            const SizedBox(width: 8),
            Expanded(child: Text(message, style: t.text('bodySmall').copyWith(color: t.error))),
          ],
        ),
      ),
    );
  }
}

/// Error state with a retry button (a block must degrade, never throw).
class ErrorRetry extends StatelessWidget {
  const ErrorRetry({super.key, required this.error, required this.onRetry});
  final Object error;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsetsDirectional.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(errorText(context, error), textAlign: TextAlign.center, style: t.text('body').copyWith(color: t.textMuted)),
          const SizedBox(height: 8),
          TextButton.icon(
            style: TextButton.styleFrom(minimumSize: const Size(44, 44), foregroundColor: t.primary),
            onPressed: onRetry,
            icon: const AppIcon(AppIcons.refresh),
            label: Text(at(context, 'retry')),
          ),
        ],
      ),
    );
  }
}

/// Shown by member-only blocks to guests.
class SignInRequired extends StatelessWidget {
  const SignInRequired({super.key});
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsetsDirectional.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppIcon(AppIcons.lockOutline, size: 40, color: t.textMuted),
          const SizedBox(height: 12),
          Text(at(context, 'signInRequired'), textAlign: TextAlign.center, style: t.text('body').copyWith(color: t.textColor)),
          const SizedBox(height: 16),
          PrimaryButton(label: at(context, 'signIn'), onPressed: () => context.nav.modal<bool>('login')),
        ],
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.message});
  final NamedIcon icon;
  final String message;
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsetsDirectional.symmetric(vertical: 32, horizontal: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppIcon(icon, size: 40, color: t.textMuted),
          const SizedBox(height: 12),
          Text(message, textAlign: TextAlign.center, style: t.text('body').copyWith(color: t.textMuted)),
        ],
      ),
    );
  }
}

class LoadingBox extends StatelessWidget {
  const LoadingBox({super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsetsDirectional.all(24),
        child: Center(child: CircularProgressIndicator(color: context.tokens.primary)),
      );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.hint});
  final String text;
  final String? hint;
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsetsDirectional.only(top: 8, bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(header: true, child: Text(text, style: t.text('subtitle').copyWith(color: t.textColor))),
          if (hint != null) Text(hint!, style: t.text('caption').copyWith(color: t.textMuted)),
        ],
      ),
    );
  }
}

Future<bool> confirmDialog(BuildContext context, {required String title, required String body, required String confirm, bool danger = false}) async {
  final t = context.tokens;
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(onPressed: () => Navigator.of(c).pop(false), child: Text(at(c, 'cancel'))),
        TextButton(
          style: TextButton.styleFrom(foregroundColor: danger ? t.error : t.primary),
          onPressed: () => Navigator.of(c).pop(true),
          child: Text(confirm),
        ),
      ],
    ),
  );
  return ok ?? false;
}
