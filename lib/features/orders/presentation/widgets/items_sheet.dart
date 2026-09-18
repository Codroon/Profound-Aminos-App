import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/theme/app_tokens.dart';
import '../../../../core/utils/app_format.dart';
import '../../domain/order_detail.dart';
import 'line_thumbnail.dart';
import 'order_sheet.dart';

/// Change quantities on an order, or remove lines. Returns only the lines
/// that changed, or null.
///
/// WooCommerce recalculates the totals and moves stock when this is saved,
/// and it does not charge or refund the customer, so the sheet says so
/// before the button is pressed.
class ItemsSheet extends StatefulWidget {
  const ItemsSheet({super.key, required this.order});

  final OrderDetail order;

  static Future<List<LineQuantityChange>?> show(
    BuildContext context, {
    required OrderDetail order,
  }) {
    return OrderSheet.show<List<LineQuantityChange>>(
      context,
      builder: (_) => ItemsSheet(order: order),
    );
  }

  @override
  State<ItemsSheet> createState() => _ItemsSheetState();
}

class _ItemsSheetState extends State<ItemsSheet> {
  late final Map<int, int> _qty = {
    for (final l in widget.order.lines) l.id: l.quantity,
  };

  List<LineQuantityChange> get _changes => [
    for (final l in widget.order.lines)
      if (_qty[l.id] != l.quantity)
        LineQuantityChange(lineId: l.id, quantity: _qty[l.id]!),
  ];

  bool get _everythingRemoved => _qty.values.every((q) => q == 0);

  double get _newTotal {
    var sum = 0.0;
    for (final l in widget.order.lines) {
      final unit = l.quantity == 0 ? l.price : l.total / l.quantity;
      sum += unit * (_qty[l.id] ?? 0);
    }
    return sum;
  }

  void _set(OrderLine line, int q) {
    HapticFeedback.selectionClick();
    setState(() => _qty[line.id] = q.clamp(0, 999));
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final o = widget.order;
    final changes = _changes;
    return OrderSheet(
      title: 'Edit items',
      subtitle: 'Order #${o.number}',
      primaryLabel: 'Save items',
      onPrimary:
          changes.isEmpty || _everythingRemoved
              ? null
              : () => Navigator.of(context).pop(changes),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final l in o.lines) ...[
            _LineRow(
              line: l,
              quantity: _qty[l.id]!,
              onChanged: (q) => _set(l, q),
            ),
            const SizedBox(height: 10),
          ],
          if (_everythingRemoved)
            const SheetNotice(
              'An order needs at least one item. Cancel the order instead.',
              warning: true,
            )
          else ...[
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Items total after saving',
                    style: TextStyle(fontSize: 13.5, color: t.textSecondary),
                  ),
                ),
                Text(
                  AppFormat.money(_newTotal),
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: t.textPrimary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            const SheetNotice(
              'WooCommerce recalculates the order total and adjusts stock. '
              'It does not charge or refund the customer.',
              warning: true,
            ),
            if (o.isPaid) ...[
              const SizedBox(height: 8),
              const SheetNotice(
                'This order is already paid. Use Refund to return money for '
                'removed items.',
              ),
            ],
          ],
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

class _LineRow extends StatelessWidget {
  const _LineRow({
    required this.line,
    required this.quantity,
    required this.onChanged,
  });

  final OrderLine line;
  final int quantity;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final removed = quantity == 0;
    final unit = line.quantity == 0 ? line.price : line.total / line.quantity;
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 160),
      opacity: removed ? 0.55 : 1,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
        decoration: BoxDecoration(
          color: t.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: t.border),
        ),
        child: Row(
          children: [
            LineThumbnail(line: line, size: 44),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    line.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: t.textPrimary,
                      decoration: removed ? TextDecoration.lineThrough : null,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    removed
                        ? 'Removed'
                        : '${AppFormat.money(unit)} each · '
                            '${AppFormat.money(unit * quantity)}',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: removed ? t.error : t.textSecondary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            QuantityStepper(
              value: quantity,
              min: 0,
              max: 999,
              onChanged: onChanged,
            ),
          ],
        ),
      ),
    );
  }
}

/// A minus, a number and a plus. Shared by the items and refund sheets.
class QuantityStepper extends StatelessWidget {
  const QuantityStepper({
    super.key,
    required this.value,
    required this.onChanged,
    this.min = 0,
    this.max = 999,
  });

  final int value;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    Widget button(IconData icon, bool enabled, VoidCallback onTap) => InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: 34,
        height: 34,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color:
              enabled
                  ? t.primary.withValues(alpha: 0.12)
                  : t.border.withValues(alpha: 0.3),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(
          icon,
          size: 18,
          color: enabled ? t.primary : t.textSecondary.withValues(alpha: 0.5),
        ),
      ),
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        button(Icons.remove_rounded, value > min, () => onChanged(value - 1)),
        SizedBox(
          width: 36,
          child: Text(
            '$value',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: t.textPrimary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
        button(Icons.add_rounded, value < max, () => onChanged(value + 1)),
      ],
    );
  }
}
