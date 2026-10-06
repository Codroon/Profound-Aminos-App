import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../widgets/labeled_field.dart';
import '../../domain/order_detail.dart';
import 'order_sheet.dart';

/// Edit a billing or shipping address. Returns the new address, or null.
///
/// Validation mirrors what WooCommerce refuses: a two-letter country code,
/// a first and last name, a street and a city. The email field only shows
/// for billing, which is the address WooCommerce keeps it on.
class AddressSheet extends StatefulWidget {
  const AddressSheet({super.key, required this.initial, required this.billing});

  final OrderAddress initial;
  final bool billing;

  static Future<OrderAddress?> show(
    BuildContext context, {
    required OrderAddress initial,
    required bool billing,
  }) {
    return OrderSheet.show<OrderAddress>(
      context,
      builder: (_) => AddressSheet(initial: initial, billing: billing),
    );
  }

  @override
  State<AddressSheet> createState() => _AddressSheetState();
}

class _AddressSheetState extends State<AddressSheet> {
  final _form = GlobalKey<FormState>();
  late OrderAddress _draft = widget.initial;

  bool get _dirty => _draft != widget.initial;

  void _save() {
    if (!_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    Navigator.of(context).pop(
      _draft.copyWith(
        country: _draft.country.trim().toUpperCase(),
        state: _draft.state.trim().toUpperCase(),
      ),
    );
  }

  String? _required(String? v) => (v ?? '').trim().isEmpty ? 'Required' : null;

  @override
  Widget build(BuildContext context) {
    final a = _draft;
    return OrderSheet(
      title: widget.billing ? 'Billing address' : 'Shipping address',
      subtitle:
          widget.billing
              ? 'Where the invoice goes'
              : 'Where the parcel goes. The label prints from this.',
      primaryLabel: 'Save address',
      onPrimary: _dirty ? _save : null,
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: LabeledField(
                    label: 'First name',
                    initialValue: a.firstName,
                    validator: _required,
                    textCapitalization: TextCapitalization.words,
                    onChanged:
                        (v) =>
                            setState(() => _draft = a.copyWith(firstName: v)),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: LabeledField(
                    label: 'Last name',
                    initialValue: a.lastName,
                    validator: _required,
                    textCapitalization: TextCapitalization.words,
                    onChanged:
                        (v) => setState(
                          () => _draft = _draft.copyWith(lastName: v),
                        ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            LabeledField(
              label: 'Company (optional)',
              initialValue: a.company,
              textCapitalization: TextCapitalization.words,
              onChanged:
                  (v) => setState(() => _draft = _draft.copyWith(company: v)),
            ),
            const SizedBox(height: 14),
            LabeledField(
              label: 'Address line 1',
              initialValue: a.address1,
              validator: _required,
              textCapitalization: TextCapitalization.words,
              onChanged:
                  (v) => setState(() => _draft = _draft.copyWith(address1: v)),
            ),
            const SizedBox(height: 14),
            LabeledField(
              label: 'Address line 2 (optional)',
              initialValue: a.address2,
              textCapitalization: TextCapitalization.words,
              onChanged:
                  (v) => setState(() => _draft = _draft.copyWith(address2: v)),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: LabeledField(
                    label: 'City',
                    initialValue: a.city,
                    validator: _required,
                    textCapitalization: TextCapitalization.words,
                    onChanged:
                        (v) =>
                            setState(() => _draft = _draft.copyWith(city: v)),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: LabeledField(
                    label: 'State',
                    initialValue: a.state,
                    hint: 'TX',
                    textCapitalization: TextCapitalization.characters,
                    onChanged:
                        (v) =>
                            setState(() => _draft = _draft.copyWith(state: v)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: LabeledField(
                    label: 'Postcode',
                    initialValue: a.postcode,
                    validator: _required,
                    textCapitalization: TextCapitalization.characters,
                    onChanged:
                        (v) => setState(
                          () => _draft = _draft.copyWith(postcode: v),
                        ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: LabeledField(
                    label: 'Country',
                    initialValue: a.country,
                    hint: 'US',
                    maxLength: 2,
                    textCapitalization: TextCapitalization.characters,
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp('[A-Za-z]')),
                    ],
                    validator:
                        (v) =>
                            RegExp(r'^[A-Za-z]{2}$').hasMatch((v ?? '').trim())
                                ? null
                                : 'Two letters',
                    onChanged:
                        (v) => setState(
                          () => _draft = _draft.copyWith(country: v),
                        ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            LabeledField(
              label: widget.billing ? 'Phone' : 'Phone (optional)',
              initialValue: a.phone,
              keyboardType: TextInputType.phone,
              onChanged:
                  (v) => setState(() => _draft = _draft.copyWith(phone: v)),
            ),
            if (widget.billing) ...[
              const SizedBox(height: 14),
              LabeledField(
                label: 'Email',
                initialValue: a.email,
                keyboardType: TextInputType.emailAddress,
                validator: (v) {
                  final s = (v ?? '').trim();
                  if (s.isEmpty) return 'Required';
                  if (!s.contains('@') || !s.contains('.')) {
                    return 'Enter a valid email';
                  }
                  return null;
                },
                onChanged:
                    (v) => setState(() => _draft = _draft.copyWith(email: v)),
              ),
            ],
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}
