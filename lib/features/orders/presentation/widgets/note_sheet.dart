import 'package:flutter/material.dart';

import '../../../../widgets/labeled_field.dart';
import 'order_sheet.dart';

/// What a new note is: its text and whether the customer gets it.
typedef NoteDraft = ({String text, bool toCustomer});

/// Add a note to an order. Private by default; the switch emails it to the
/// customer through WooCommerce, exactly like the admin's "Note to customer".
class NoteSheet extends StatefulWidget {
  const NoteSheet({super.key, required this.customerName});

  final String customerName;

  static Future<NoteDraft?> show(
    BuildContext context, {
    required String customerName,
  }) {
    return OrderSheet.show<NoteDraft>(
      context,
      builder: (_) => NoteSheet(customerName: customerName),
    );
  }

  @override
  State<NoteSheet> createState() => _NoteSheetState();
}

class _NoteSheetState extends State<NoteSheet> {
  final _text = TextEditingController();
  bool _toCustomer = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ready = _text.text.trim().isNotEmpty;
    final who =
        widget.customerName.isEmpty ? 'the customer' : widget.customerName;
    return OrderSheet(
      title: 'Add a note',
      subtitle:
          _toCustomer
              ? 'Emailed to $who and kept on the order'
              : 'Kept on the order, staff only',
      primaryLabel: _toCustomer ? 'Send note to customer' : 'Add note',
      onPrimary:
          ready
              ? () => Navigator.of(
                context,
              ).pop((text: _text.text.trim(), toCustomer: _toCustomer))
              : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LabeledField(
            label: 'Note',
            controller: _text,
            autofocus: true,
            minLines: 3,
            maxLines: 6,
            maxLength: 1000,
            textCapitalization: TextCapitalization.sentences,
            hint:
                _toCustomer
                    ? 'e.g. Your parcel ships Monday with USPS.'
                    : 'e.g. Customer called, wants it left with the neighbour.',
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 8),
          LabeledSwitch(
            label: 'Email this note to the customer',
            detail: 'Uses the WooCommerce customer note email',
            value: _toCustomer,
            onChanged: (v) => setState(() => _toCustomer = v),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}
