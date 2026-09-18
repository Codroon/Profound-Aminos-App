import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/theme/app_tokens.dart';
import '../../../../core/utils/app_format.dart';
import '../../../../widgets/labeled_field.dart';
import '../../domain/order_detail.dart';
import 'items_sheet.dart';
import 'line_thumbnail.dart';
import 'order_sheet.dart';

/// Build a refund: pick items (their amounts add up) or type an amount,
/// give a reason, and choose whether the gateway returns the money and
/// whether items go back into stock. Returns the request, or null. The
/// screen confirms before sending; money is not something to send on a
/// single tap.
class RefundSheet extends StatefulWidget {
  const RefundSheet({super.key, required this.order});

  final OrderDetail order;

  static Future<RefundRequest?> show(
    BuildContext context, {
    required OrderDetail order,
  }) {
    return OrderSheet.show<RefundRequest>(
      context,
      builder: (_) => RefundSheet(order: order),
    );
  }

  @override
  State<RefundSheet> createState() => _RefundSheetState();
}

class _RefundSheetState extends State<RefundSheet> {
  late final Map<int, int> _qty = {for (final l in widget.order.lines) l.id: 0};
  final _amount = TextEditingController();
  final _reason = TextEditingController();
  bool _amountEdited = false;
  late bool _viaGateway = widget.order.gatewaySupportsRefund;
  bool _restock = true;

  @override
  void dispose() {
    _amount.dispose();
    _reason.dispose();
    super.dispose();
  }

  double _lineTotal(OrderLine l, int q) =>
      l.quantity == 0 ? 0 : l.total / l.quantity * q;

  double get _itemsAmount {
    var sum = 0.0;
    for (final l in widget.order.lines) {
      sum += _lineTotal(l, _qty[l.id] ?? 0);
    }
    return sum;
  }

  bool get _anyItems => _qty.values.any((q) => q > 0);

  double get _amountValue =>
      double.tryParse(_amount.text.trim().replaceAll(',', '')) ?? 0;

  String? get _amountError {
    if (_amount.text.trim().isEmpty) return null;
    final v = _amountValue;
    if (v <= 0) return 'Enter an amount above zero';
    if (v > widget.order.refundable + 0.005) {
      return 'At most ${AppFormat.money(widget.order.refundable)} can be refunded';
    }
    return null;
  }

  bool get _ready => _amountValue > 0 && _amountError == null;

  void _setQty(OrderLine l, int q) {
    HapticFeedback.selectionClick();
    setState(() {
      _qty[l.id] = q.clamp(0, l.quantity);
      if (!_amountEdited) {
        _amount.text = _itemsAmount == 0 ? '' : _itemsAmount.toStringAsFixed(2);
      }
    });
  }

  void _submit() {
    Navigator.of(context).pop(
      RefundRequest(
        amount: double.parse(_amountValue.toStringAsFixed(2)),
        reason: _reason.text.trim(),
        lines: [
          for (final l in widget.order.lines)
            if ((_qty[l.id] ?? 0) > 0)
              RefundLine(
                lineId: l.id,
                quantity: _qty[l.id]!,
                total: double.parse(
                  _lineTotal(l, _qty[l.id]!).toStringAsFixed(2),
                ),
              ),
        ],
        throughGateway: _viaGateway,
        restock: _anyItems && _restock,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final o = widget.order;
    final amountLabel =
        _ready ? 'Refund ${AppFormat.money(_amountValue)}' : 'Refund';
    return OrderSheet(
      title: 'Refund',
      subtitle:
          'Order #${o.number} · ${AppFormat.money(o.refundable)} refundable',
      primaryLabel: amountLabel,
      destructive: true,
      onPrimary: _ready ? _submit : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Items to refund',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: t.textSecondary,
            ),
          ),
          const SizedBox(height: 8),
          for (final l in o.lines) ...[
            Container(
              padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
              decoration: BoxDecoration(
                color: t.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color:
                      (_qty[l.id] ?? 0) > 0
                          ? t.error.withValues(alpha: 0.6)
                          : t.border,
                ),
              ),
              child: Row(
                children: [
                  LineThumbnail(line: l, size: 40),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: t.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          (_qty[l.id] ?? 0) > 0
                              ? 'Refund ${AppFormat.money(_lineTotal(l, _qty[l.id]!))}'
                              : '${l.quantity} bought · ${AppFormat.money(l.total)}',
                          style: TextStyle(
                            fontSize: 12.5,
                            color:
                                (_qty[l.id] ?? 0) > 0
                                    ? t.error
                                    : t.textSecondary,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  QuantityStepper(
                    value: _qty[l.id] ?? 0,
                    min: 0,
                    max: l.quantity,
                    onChanged: (q) => _setQty(l, q),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],
          const SizedBox(height: 6),
          LabeledField(
            label: 'Amount',
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
            ],
            hint: 'Filled from the items, or type an amount',
            validator: (_) => _amountError,
            onChanged:
                (_) => setState(() => _amountEdited = _amount.text.isNotEmpty),
          ),
          if (_amountEdited &&
              _anyItems &&
              (_amountValue - _itemsAmount).abs() > 0.005) ...[
            const SizedBox(height: 6),
            SheetNotice(
              'Items add up to ${AppFormat.money(_itemsAmount)}; the rest of the '
              'amount is recorded against the order, for example shipping.',
            ),
          ],
          const SizedBox(height: 14),
          LabeledField(
            label: 'Reason (optional)',
            controller: _reason,
            hint: 'Shown to the customer on the refund',
            textCapitalization: TextCapitalization.sentences,
            maxLength: 200,
          ),
          const SizedBox(height: 8),
          LabeledSwitch(
            label:
                o.gatewaySupportsRefund
                    ? 'Refund through ${o.paymentMethod.isEmpty ? 'the payment gateway' : o.paymentMethod}'
                    : 'Refund through the payment gateway',
            detail:
                o.gatewaySupportsRefund
                    ? 'The gateway returns the money to the customer'
                    : 'Not available for ${o.paymentMethod.isEmpty ? 'this payment method' : o.paymentMethod}. '
                        'The refund is recorded; return the money by hand.',
            value: _viaGateway,
            onChanged:
                o.gatewaySupportsRefund
                    ? (v) => setState(() => _viaGateway = v)
                    : null,
          ),
          const SizedBox(height: 10),
          LabeledSwitch(
            label: 'Put refunded items back in stock',
            detail: _anyItems ? null : 'Pick items above to restock them',
            value: _anyItems && _restock,
            onChanged: _anyItems ? (v) => setState(() => _restock = v) : null,
          ),
          const SizedBox(height: 14),
          const SheetNotice(
            'A refund cannot be undone. You will be asked to confirm.',
            warning: true,
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}
