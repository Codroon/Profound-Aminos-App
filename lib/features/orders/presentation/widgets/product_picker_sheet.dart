import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/theme/app_tokens.dart';
import '../../../../core/utils/app_format.dart';
import '../../../../widgets/labeled_field.dart';
import '../../domain/order_detail.dart';
import 'order_sheet.dart';

typedef ProductSearch = Future<List<ProductHit>> Function(String query);
typedef VariationLookup = Future<List<VariationHit>> Function(int productId);

/// Find a product in the store's catalogue and hand it back as a new order
/// line. A product with variations asks which one before returning.
class ProductPickerSheet extends StatefulWidget {
  const ProductPickerSheet({
    super.key,
    required this.search,
    required this.variations,
  });

  final ProductSearch search;
  final VariationLookup variations;

  static Future<NewLine?> show(
    BuildContext context, {
    required ProductSearch search,
    required VariationLookup variations,
  }) {
    return OrderSheet.show<NewLine>(
      context,
      builder:
          (_) => ProductPickerSheet(search: search, variations: variations),
    );
  }

  @override
  State<ProductPickerSheet> createState() => _ProductPickerSheetState();
}

class _ProductPickerSheetState extends State<ProductPickerSheet> {
  final _query = TextEditingController();
  Timer? _debounce;
  int _seq = 0;

  List<ProductHit> _results = const [];
  bool _searching = true;
  String? _error;

  ProductHit? _variable;
  List<VariationHit> _variations = const [];
  bool _loadingVariations = false;

  @override
  void initState() {
    super.initState();
    // An empty search lists the catalogue, so there is something to tap
    // before a letter is typed.
    _run('');
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () => _run(value));
  }

  Future<void> _run(String query) async {
    final seq = ++_seq;
    setState(() {
      _searching = true;
      _error = null;
    });
    try {
      final hits = await widget.search(query);
      if (!mounted || seq != _seq) return;
      setState(() {
        _results = hits;
        _searching = false;
      });
    } catch (_) {
      if (!mounted || seq != _seq) return;
      setState(() {
        _searching = false;
        _error = 'Couldn\'t search the catalogue. Check the connection.';
      });
    }
  }

  Future<void> _pick(ProductHit p) async {
    HapticFeedback.selectionClick();
    if (!p.isVariable) {
      Navigator.of(context).pop(
        NewLine(
          productId: p.id,
          name: p.name,
          price: p.price,
          imageUrl: p.imageUrl,
        ),
      );
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _variable = p;
      _variations = const [];
      _loadingVariations = true;
    });
    try {
      final list = await widget.variations(p.id);
      if (!mounted) return;
      setState(() {
        _variations = list;
        _loadingVariations = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingVariations = false;
        _error = 'Couldn\'t load the options for ${p.name}.';
        _variable = null;
      });
    }
  }

  void _pickVariation(VariationHit v) {
    HapticFeedback.selectionClick();
    final p = _variable!;
    Navigator.of(context).pop(
      NewLine(
        productId: p.id,
        variationId: v.id,
        name: '${p.name}, ${v.label}',
        price: v.price,
        imageUrl: p.imageUrl,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final variable = _variable;
    return OrderSheet(
      title: variable == null ? 'Add a product' : variable.name,
      subtitle:
          variable == null
              ? 'From the store catalogue'
              : 'Choose which one to add',
      child: variable == null ? _searchBody(t) : _variationBody(t, variable),
    );
  }

  Widget _searchBody(AppTokens t) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LabeledField(
          label: 'Search',
          controller: _query,
          hint: 'Product name or SKU',
          onChanged: _onChanged,
          suffix:
              _searching
                  ? const Padding(
                    padding: EdgeInsets.all(14),
                    child: SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                  : const Icon(Icons.search_rounded),
        ),
        const SizedBox(height: 12),
        if (_error != null)
          SheetNotice(_error!, warning: true)
        else if (!_searching && _results.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(
              'No products match.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, color: t.textSecondary),
            ),
          )
        else
          for (final p in _results) ...[
            _ProductRow(product: p, onTap: p.inStock ? () => _pick(p) : null),
            const SizedBox(height: 8),
          ],
        const SizedBox(height: 8),
      ],
    );
  }

  Widget _variationBody(AppTokens t, ProductHit p) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_loadingVariations)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 32),
            child: Center(
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          )
        else if (_variations.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(
              'This product has no options to choose from.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, color: t.textSecondary),
            ),
          )
        else
          for (final v in _variations) ...[
            InkWell(
              onTap: v.inStock ? () => _pickVariation(v) : null,
              borderRadius: BorderRadius.circular(14),
              child: Opacity(
                opacity: v.inStock ? 1 : 0.5,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
                  decoration: BoxDecoration(
                    color: t.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: t.border),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          v.label,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: t.textPrimary,
                          ),
                        ),
                      ),
                      Text(
                        v.inStock ? AppFormat.money(v.price) : 'Out of stock',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: v.inStock ? t.textPrimary : t.error,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => setState(() => _variable = null),
            icon: const Icon(Icons.arrow_back_rounded, size: 18),
            label: const Text('Back to search'),
            style: TextButton.styleFrom(foregroundColor: t.primary),
          ),
        ),
      ],
    );
  }
}

class _ProductRow extends StatelessWidget {
  const _ProductRow({required this.product, required this.onTap});

  final ProductHit product;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final p = product;
    final fallback = Container(
      alignment: Alignment.center,
      color: t.primary.withValues(alpha: dark ? 0.18 : 0.10),
      child: Text(
        p.name.isEmpty ? '?' : p.name[0].toUpperCase(),
        style: TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w800,
          color: t.primary,
        ),
      ),
    );
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Opacity(
        opacity: onTap == null ? 0.5 : 1,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          decoration: BoxDecoration(
            color: t.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: t.border),
          ),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(11),
                child: SizedBox(
                  width: 44,
                  height: 44,
                  child:
                      p.imageUrl == null
                          ? fallback
                          : CachedNetworkImage(
                            imageUrl: p.imageUrl!,
                            fit: BoxFit.cover,
                            placeholder: (_, __) => fallback,
                            errorWidget: (_, __, ___) => fallback,
                          ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      p.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: t.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      !p.inStock
                          ? 'Out of stock'
                          : p.isVariable
                          ? 'Has options'
                          : (p.sku.isEmpty ? 'In stock' : p.sku),
                      style: TextStyle(
                        fontSize: 12.5,
                        color: p.inStock ? t.textSecondary : t.error,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                p.isVariable
                    ? 'from ${AppFormat.money(p.price)}'
                    : AppFormat.money(p.price),
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: t.textPrimary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
