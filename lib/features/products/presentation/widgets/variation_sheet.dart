import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../widgets/app_toast.dart';
import '../../../../widgets/labeled_field.dart';
import '../../../orders/presentation/widgets/order_sheet.dart';
import '../../../store/data/woo_api_client.dart';
import '../../data/product_extras.dart';

typedef VariationSave =
    Future<ProductVariation> Function(Map<String, dynamic> changes);

/// Price and stock for one option of a product. Saves on its own, since an
/// option is its own record in WooCommerce, and sends only what changed.
/// Returns the option as the store now has it, or null.
class VariationSheet extends StatefulWidget {
  const VariationSheet({
    super.key,
    required this.variation,
    required this.save,
  });

  final ProductVariation variation;
  final VariationSave save;

  static Future<ProductVariation?> show(
    BuildContext context, {
    required ProductVariation variation,
    required VariationSave save,
  }) {
    return OrderSheet.show<ProductVariation>(
      context,
      builder: (_) => VariationSheet(variation: variation, save: save),
    );
  }

  @override
  State<VariationSheet> createState() => _VariationSheetState();
}

class _VariationSheetState extends State<VariationSheet> {
  final _form = GlobalKey<FormState>();
  late final _regular = TextEditingController(
    text: widget.variation.regularPrice,
  );
  late final _sale = TextEditingController(text: widget.variation.salePrice);
  late final _quantity = TextEditingController(
    text: widget.variation.stockQuantity?.toString() ?? '',
  );
  late bool _manageStock = widget.variation.manageStock;
  late bool _inStock = widget.variation.stockStatus != 'outofstock';
  bool _busy = false;

  @override
  void dispose() {
    _regular.dispose();
    _sale.dispose();
    _quantity.dispose();
    super.dispose();
  }

  Map<String, dynamic> get _changes {
    final v = widget.variation;
    final out = <String, dynamic>{};
    if (_regular.text.trim() != v.regularPrice) {
      out['regular_price'] = _regular.text.trim();
    }
    if (_sale.text.trim() != v.salePrice) out['sale_price'] = _sale.text.trim();
    if (_manageStock != v.manageStock) out['manage_stock'] = _manageStock;
    if (_manageStock) {
      final q = int.tryParse(_quantity.text.trim());
      if (q != v.stockQuantity) out['stock_quantity'] = q;
    } else {
      // Only the in/out switch is offered here; a backorder setting made on
      // the website is left alone unless the option is switched off.
      final wasIn = v.stockStatus != 'outofstock';
      if (_inStock != wasIn) {
        out['stock_status'] = _inStock ? 'instock' : 'outofstock';
      }
    }
    return out;
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    try {
      final updated = await widget.save(_changes);
      if (!mounted) return;
      Navigator.of(context).pop(updated);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      AppToast.error(
        context,
        e is WooApiException ? e.userMessage : 'Couldn\'t save this option.',
      );
    }
  }

  String? _price(String? v, {bool required = false}) {
    final s = (v ?? '').trim();
    if (s.isEmpty) return required ? 'Enter a price' : null;
    final n = double.tryParse(s);
    if (n == null || n < 0) return 'Enter a number';
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final money = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))];
    return OrderSheet(
      title: widget.variation.label,
      subtitle: 'Price and stock for this option',
      primaryLabel: 'Save option',
      busy: _busy,
      onPrimary: _changes.isEmpty ? null : _save,
      child: Form(
        key: _form,
        onChanged: () => setState(() {}),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: LabeledField(
                    label: 'Regular price',
                    controller: _regular,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    inputFormatters: money,
                    validator: (v) => _price(v, required: true),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: LabeledField(
                    label: 'Sale price',
                    controller: _sale,
                    hint: 'Optional',
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    inputFormatters: money,
                    validator: (v) {
                      final basic = _price(v);
                      if (basic != null) return basic;
                      final sale = double.tryParse((v ?? '').trim());
                      final regular = double.tryParse(_regular.text.trim());
                      if (sale != null && regular != null && sale >= regular) {
                        return 'Below the regular price';
                      }
                      return null;
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            LabeledSwitch(
              label: 'Track stock for this option',
              value: _manageStock,
              onChanged: _busy ? null : (v) => setState(() => _manageStock = v),
            ),
            const SizedBox(height: 12),
            if (_manageStock)
              LabeledField(
                label: 'In stock',
                controller: _quantity,
                hint: '0',
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                validator:
                    (v) => (v ?? '').trim().isEmpty ? 'Enter a quantity' : null,
              )
            else
              LabeledSwitch(
                label: 'Available to buy',
                detail: 'Off marks this option out of stock',
                value: _inStock,
                onChanged: _busy ? null : (v) => setState(() => _inStock = v),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}
