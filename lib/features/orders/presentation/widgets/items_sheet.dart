import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/theme/app_tokens.dart';
import '../../../../core/utils/app_format.dart';
import '../../domain/order_detail.dart';
import 'line_thumbnail.dart';
import 'order_sheet.dart';
import 'product_picker_sheet.dart';

/// What the items sheet hands back: quantity changes on existing lines
/// (zero removes) and products to add.
typedef ItemsEdit =
    ({List<LineQuantityChange> changes, List<NewLine> additions});

/// Edit what is on an order: change quantities, remove lines, add products.
/// Replacing a product is removing one and adding another, saved together.
///
/// WooCommerce recalculates the totals and moves stock when this is saved,
/// and it does not charge or refund the customer, so the sheet says so
/// before the button is pressed.
class ItemsSheet extends StatefulWidget {
  const ItemsSheet({
    super.key,
    required this.order,
    required this.search,
    required this.variations,
  });

  final OrderDetail order;
  final ProductSearch search;
  final VariationLookup variations;

  static Future<ItemsEdit?> show(
    BuildContext context, {
    required OrderDetail order,
    required ProductSearch search,
    required VariationLookup variations,
  }) {
    return OrderSheet.show<ItemsEdit>(
      context,
      builder:
          (_) =>
              ItemsSheet(order: order, search: search, variations: variations),
    );
  }

  @override
  State<ItemsSheet> createState() => _ItemsSheetState();
}

class _ItemsSheetState extends State<ItemsSheet> {
  late final Map<int, int> _qty = {
    for (final l in widget.order.lines) l.id: l.quantity,
  };
  final List<NewLine> _added = [];

  List<LineQuantityChange> get _changes => [
    for (final l in widget.order.lines)
      if (_qty[l.id] != l.quantity)
        LineQuantityChange(lineId: l.id, quantity: _qty[l.id]!),
  ];

  bool get _nothingLeft => _qty.values.every((q) => q == 0) && _added.isEmpty;

  double get _newTotal {
    var sum = 0.0;
    for (final l in widget.order.lines) {
      final unit = l.quantity == 0 ? l.price : l.total / l.quantity;
      sum += unit * (_qty[l.id] ?? 0);
    }
    for (final a in _added) {
      sum += a.price * a.quantity;
    }
    return sum;
  }

  void _set(OrderLine line, int q) {
    HapticFeedback.selectionClick();
    setState(() => _qty[line.id] = q.clamp(0, 999));
  }

  void _setAdded(int index, int q) {
    HapticFeedback.selectionClick();
    setState(() {
      if (q <= 0) {
        _added.removeAt(index);
      } else {
        _added[index] = _added[index].withQuantity(q.clamp(1, 999));
      }
    });
  }

  Future<void> _addProduct() async {
    final line = await ProductPickerSheet.show(
      context,
      search: widget.search,
      variations: widget.variations,
    );
    if (line == null || !mounted) return;
    setState(() {
      // The same product picked twice is one line with a higher quantity.
      final i = _added.indexWhere(
        (a) =>
            a.productId == line.productId && a.variationId == line.variationId,
      );
      if (i >= 0) {
        _added[i] = _added[i].withQuantity(_added[i].quantity + 1);
      } else {
        _added.add(line);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final o = widget.order;
    final changes = _changes;
    final dirty = changes.isNotEmpty || _added.isNotEmpty;
    return OrderSheet(
      title: 'Edit items',
      subtitle: 'Order #${o.number}',
      primaryLabel: 'Save items',
      onPrimary:
          !dirty || _nothingLeft
              ? null
              : () => Navigator.of(
                context,
              ).pop((changes: changes, additions: List<NewLine>.of(_added))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final l in o.lines) ...[
            _LineRow(
              thumbnail: LineThumbnail(line: l, size: 44),
              name: l.name,
              unit: l.quantity == 0 ? l.price : l.total / l.quantity,
              quantity: _qty[l.id]!,
              onChanged: (q) => _set(l, q),
            ),
            const SizedBox(height: 10),
          ],
          for (var i = 0; i < _added.length; i++) ...[
            _LineRow(
              thumbnail: LineThumbnail(
                line: OrderLine(
                  id: 0,
                  productId: _added[i].productId,
                  variationId: _added[i].variationId,
                  name: _added[i].name,
                  sku: '',
                  quantity: _added[i].quantity,
                  price: _added[i].price,
                  subtotal: 0,
                  total: 0,
                  imageUrl: _added[i].imageUrl,
                ),
                size: 44,
              ),
              name: _added[i].name,
              unit: _added[i].price,
              quantity: _added[i].quantity,
              isNew: true,
              onChanged: (q) => _setAdded(i, q),
            ),
            const SizedBox(height: 10),
          ],
          OutlinedButton.icon(
            onPressed: _addProduct,
            icon: const Icon(Icons.add_rounded, size: 20),
            label: const Text('Add a product'),
            style: OutlinedButton.styleFrom(
              foregroundColor: t.primary,
              side: BorderSide(color: t.primary.withValues(alpha: 0.5)),
              padding: const EdgeInsets.symmetric(vertical: 13),
              textStyle: const TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
          const SizedBox(height: 14),
          if (_nothingLeft)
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
              'To replace a product, set it to zero and add the new one. '
              'WooCommerce recalculates the total and adjusts stock. It does '
              'not charge or refund the customer.',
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
    required this.thumbnail,
    required this.name,
    required this.unit,
    required this.quantity,
    required this.onChanged,
    this.isNew = false,
  });

  final Widget thumbnail;
  final String name;
  final double unit;
  final int quantity;
  final ValueChanged<int> onChanged;
  final bool isNew;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final removed = quantity == 0;
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 160),
      opacity: removed ? 0.55 : 1,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
        decoration: BoxDecoration(
          color: t.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isNew ? t.success.withValues(alpha: 0.6) : t.border,
          ),
        ),
        child: Row(
          children: [
            thumbnail,
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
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
                        : '${isNew ? 'New · ' : ''}${AppFormat.money(unit)} each · '
                            '${AppFormat.money(unit * quantity)}',
                    style: TextStyle(
                      fontSize: 12.5,
                      color:
                          removed
                              ? t.error
                              : (isNew ? t.success : t.textSecondary),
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
