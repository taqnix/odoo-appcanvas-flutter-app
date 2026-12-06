// Form inputs styled from tokens: text field and a searchable option picker (countries, states, selects).
import 'package:flutter/material.dart';

import '../../../core/models/checkout.dart';
import '../../../engine/contracts.dart';
import '../strings.dart';
import 'ui.dart';
import '../../../engine/app_icons.dart';

InputDecoration commerceInputDecoration(BuildContext context, {required String label, bool required = false, String? error, Widget? suffix, String? hint}) {
  final t = context.tokens;
  final border = OutlineInputBorder(borderRadius: BorderRadius.circular(t.inputRadius), borderSide: BorderSide(color: t.border));
  return InputDecoration(
    labelText: required ? '$label *' : label,
    hintText: hint,
    errorText: error,
    errorMaxLines: 3,
    suffixIcon: suffix,
    filled: true,
    fillColor: t.background,
    labelStyle: textOf(context, 'body', color: t.textMuted),
    border: border,
    enabledBorder: border,
    focusedBorder: border.copyWith(borderSide: BorderSide(color: t.primary, width: 1.5)),
    errorBorder: border.copyWith(borderSide: BorderSide(color: t.error)),
    focusedErrorBorder: border.copyWith(borderSide: BorderSide(color: t.error, width: 1.5)),
  );
}

/// Read-only field that opens a bottom sheet with the options (searchable when there are many).
class PickerField extends StatelessWidget {
  const PickerField({super.key, required this.label, required this.options, required this.value, required this.onSelected, this.required = false, this.error, this.enabled = true});
  final String label;
  final List<FieldOption> options;
  final String value;
  final ValueChanged<String> onSelected;
  final bool required;
  final String? error;
  final bool enabled;

  String get _display {
    for (final o in options) {
      if (o.value == value) return o.label;
    }
    return '';
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final display = _display;
    return Semantics(
      button: true,
      label: required ? '$label *' : label,
      value: display,
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(t.inputRadius),
        onTap: enabled ? () => _open(context) : null,
        child: InputDecorator(
          isEmpty: display.isEmpty,
          decoration: commerceInputDecoration(context, label: label, required: required, error: error, suffix: AppIcon(AppIcons.expandMore, color: t.textMuted)),
          child: Text(display, maxLines: 1, overflow: TextOverflow.ellipsis, style: textOf(context, 'body')),
        ),
      ),
    );
  }

  Future<void> _open(BuildContext context) async {
    FocusScope.of(context).unfocus();
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: context.tokens.background,
      builder: (_) => _OptionSheet(title: label, options: options, selected: value),
    );
    if (picked != null) onSelected(picked);
  }
}

class _OptionSheet extends StatefulWidget {
  const _OptionSheet({required this.title, required this.options, required this.selected});
  final String title;
  final List<FieldOption> options;
  final String selected;
  @override
  State<_OptionSheet> createState() => _OptionSheetState();
}

class _OptionSheetState extends State<_OptionSheet> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final q = _q.trim().toLowerCase();
    final shown = q.isEmpty ? widget.options : widget.options.where((o) => o.label.toLowerCase().contains(q) || o.value.toLowerCase() == q).toList();
    final searchable = widget.options.length > 8;
    return FractionallySizedBox(
      heightFactor: searchable ? 0.85 : null,
      child: Padding(
        padding: EdgeInsetsDirectional.only(top: 16, bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          mainAxisSize: searchable ? MainAxisSize.max : MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(padding: const EdgeInsetsDirectional.symmetric(horizontal: 16), child: SectionTitle(widget.title)),
            if (searchable)
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 4),
                child: TextField(
                  autofocus: false,
                  onChanged: (v) => setState(() => _q = v),
                  textInputAction: TextInputAction.search,
                  decoration: commerceInputDecoration(context, label: ct(context, 'checkout.search')).copyWith(prefixIcon: AppIcon(AppIcons.search, color: t.textMuted)),
                ),
              ),
            Flexible(
              child: ListView.builder(
                shrinkWrap: !searchable,
                itemCount: shown.length,
                itemBuilder: (context, i) {
                  final o = shown[i];
                  final selected = o.value == widget.selected;
                  return Semantics(
                    selected: selected,
                    button: true,
                    child: InkWell(
                      onTap: () => Navigator.of(context).pop(o.value),
                      child: Container(
                        constraints: const BoxConstraints(minHeight: kTap + 4),
                        padding: const EdgeInsetsDirectional.symmetric(horizontal: 16, vertical: 10),
                        child: Row(
                          children: [
                            Expanded(child: Text(o.label, style: textOf(context, 'body', weight: selected ? FontWeight.w600 : null))),
                            if (selected) AppIcon(AppIcons.check, color: t.primary, size: 20),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}
