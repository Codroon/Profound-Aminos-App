import 'package:flutter/material.dart';
import 'package:woo_management_app/core/theme/app_tokens.dart';

import '../../domain/macro.dart';
import 'support_sheet.dart';

/// Add or edit one macro. Returns the macro to save, or null when dismissed.
class MacroEditSheet extends StatefulWidget {
  const MacroEditSheet({super.key, this.existing});

  final Macro? existing;

  static Future<Macro?> show(BuildContext context, {Macro? existing}) {
    return SupportSheet.showTall<Macro>(
      context,
      initialSize: 0.8,
      builder: (_, controller) => MacroEditSheet(existing: existing),
    );
  }

  /// The placeholders the composer fills in, offered as one-tap inserts.
  static const List<({String label, String token})> placeholders = [
    (label: 'First name', token: '{{first_name}}'),
    (label: 'Full name', token: '{{customer_name}}'),
    (label: 'Ticket number', token: '{{ticket_number}}'),
    (label: 'Your name', token: '{{agent_name}}'),
  ];

  @override
  State<MacroEditSheet> createState() => _MacroEditSheetState();
}

class _MacroEditSheetState extends State<MacroEditSheet> {
  late final TextEditingController _title = TextEditingController(
    text: widget.existing?.title ?? '',
  );
  late final TextEditingController _body = TextEditingController(
    text: widget.existing?.body ?? '',
  );
  final FocusNode _bodyFocus = FocusNode();

  bool get _canSave =>
      _title.text.trim().isNotEmpty && _body.text.trim().isNotEmpty;

  @override
  void initState() {
    super.initState();
    _title.addListener(_changed);
    _body.addListener(_changed);
  }

  void _changed() => setState(() {});

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    _bodyFocus.dispose();
    super.dispose();
  }

  /// Drops a placeholder where the cursor is in the body.
  void _insert(String token) {
    final text = _body.text;
    final sel = _body.selection;
    final start = sel.isValid ? sel.start : text.length;
    final end = sel.isValid ? sel.end : text.length;
    final next = text.replaceRange(start, end, token);
    _body.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: start + token.length),
    );
    _bodyFocus.requestFocus();
  }

  void _save() {
    if (!_canSave) return;
    final base = widget.existing ?? const Macro(id: '', title: '', body: '');
    Navigator.pop(
      context,
      base.copyWith(title: _title.text.trim(), body: _body.text.trim()),
    );
  }

  InputDecoration _decoration(AppTokens t, String hint) => InputDecoration(
    hintText: hint,
    hintStyle: TextStyle(color: t.textSecondary, fontSize: 14),
    filled: true,
    fillColor: t.background,
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(color: t.border),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(color: t.primary, width: 1.4),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final editing = widget.existing != null;
    return SupportSheet(
      title: editing ? 'Edit macro' : 'New macro',
      subtitle: 'Shows up in the reply box on every phone',
      fill: true,
      trailing: TextButton(
        onPressed: _canSave ? _save : null,
        child: Text(
          'Save',
          style: TextStyle(
            fontWeight: FontWeight.w700,
            color: _canSave ? t.primary : t.textSecondary,
          ),
        ),
      ),
      child: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          4,
          16,
          16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        children: [
          TextField(
            controller: _title,
            textCapitalization: TextCapitalization.sentences,
            style: TextStyle(color: t.textPrimary, fontSize: 15),
            decoration: _decoration(t, 'Title, for example Coupon directions'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _body,
            focusNode: _bodyFocus,
            minLines: 6,
            maxLines: 14,
            textCapitalization: TextCapitalization.sentences,
            style: TextStyle(color: t.textPrimary, fontSize: 14.5, height: 1.4),
            decoration: _decoration(t, 'The reply, exactly as it should go out'),
          ),
          const SizedBox(height: 12),
          Text(
            'Insert a placeholder. It is filled in when the macro is used.',
            style: TextStyle(color: t.textSecondary, fontSize: 12.5),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final p in MacroEditSheet.placeholders)
                ActionChip(
                  label: Text(p.label),
                  avatar: const Icon(Icons.add_rounded, size: 16),
                  onPressed: () => _insert(p.token),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
