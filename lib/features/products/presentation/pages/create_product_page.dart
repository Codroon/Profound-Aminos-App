import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

import '../../../../core/di/injection_container.dart';
import '../../../audit/data/audit_log.dart';
import '../../../audit/domain/audit_entry.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../core/utils/app_format.dart';
import '../../../../widgets/app_toast.dart';
import '../../../../widgets/confirm_sheet.dart';
import '../../../../widgets/labeled_field.dart';
import '../../../orders/presentation/widgets/order_sheet.dart';
import '../../../store/data/woo_api_client.dart';
import '../../bloc/product_bloc.dart';
import '../../bloc/product_event.dart';
import '../../bloc/product_state.dart';
import '../../data/product_extras.dart';
import '../widgets/variation_sheet.dart';

/// Create a product, or edit one.
///
/// When editing, only the fields that actually changed are sent. The form
/// holds a dozen values, and writing all of them back on every save would
/// let a stale screen quietly overwrite something changed on the website in
/// the meantime.
class CreateProductPage extends StatefulWidget {
  final Map<String, dynamic>? product; // If provided, we're in edit mode

  const CreateProductPage({super.key, this.product});

  @override
  State<CreateProductPage> createState() => _CreateProductPageState();
}

class _CreateProductPageState extends State<CreateProductPage> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _description = TextEditingController();
  final _shortDescription = TextEditingController();
  final _regularPrice = TextEditingController();
  final _salePrice = TextEditingController();
  final _sku = TextEditingController();
  final _stockQuantity = TextEditingController();
  final _lowStock = TextEditingController();
  final _weight = TextEditingController();
  final _length = TextEditingController();
  final _width = TextEditingController();
  final _height = TextEditingController();

  String _status = 'draft';
  String _visibility = 'visible';
  String _stockStatus = 'instock';
  String _backorders = 'no';
  String _productType = 'simple';
  bool _manageStock = false;
  bool _featured = false;
  bool _virtual = false;
  bool _downloadable = false;
  DateTime? _saleFrom;
  DateTime? _saleTo;
  List<int> _categoryIds = [];

  final List<File> _newImages = [];
  final List<String> _keptImageUrls = [];

  /// WooCommerce media ids of the product's existing images, keyed by URL, so
  /// kept images can be sent back by id rather than re-downloaded from a URL.
  final Map<String, int> _imageIds = {};
  List<String> _originalImageUrls = const [];
  final ImagePicker _picker = ImagePicker();

  late final ProductExtras _extras = ProductExtras(sl<WooApiClient>());
  List<ProductCategory> _categories = const [];
  List<ProductVariation> _variations = const [];
  bool _variationsLoading = false;
  bool _variationsFailed = false;

  /// The values as loaded, in the shape they are sent, to diff against.
  Map<String, dynamic> _original = const {};
  bool _saved = false;

  static const Map<String, String> _statusLabels = {
    'publish': 'Published',
    'draft': 'Draft',
    'pending': 'Pending review',
    'private': 'Private',
  };
  static const Map<String, String> _visibilityLabels = {
    'visible': 'Shop and search',
    'catalog': 'Shop only',
    'search': 'Search only',
    'hidden': 'Hidden',
  };
  static const Map<String, String> _stockLabels = {
    'instock': 'In stock',
    'outofstock': 'Out of stock',
    'onbackorder': 'On backorder',
  };
  static const Map<String, String> _backorderLabels = {
    'no': 'Do not allow',
    'notify': 'Allow, tell the customer',
    'yes': 'Allow',
  };
  static const Map<String, String> _typeLabels = {
    'simple': 'Simple product',
    'variable': 'Product with options',
    'grouped': 'Grouped',
    'external': 'External link',
  };

  bool get _editing => widget.product != null;
  int? get _productId => widget.product?['id'] as int?;
  bool get _variable => _productType == 'variable';

  @override
  void initState() {
    super.initState();
    if (_editing) _load(widget.product!);
    _original = _editing ? _collect() : const {};
    _loadCategories();
    if (_editing && _variable) _loadVariations();
  }

  @override
  void dispose() {
    for (final c in [
      _name,
      _description,
      _shortDescription,
      _regularPrice,
      _salePrice,
      _sku,
      _stockQuantity,
      _lowStock,
      _weight,
      _length,
      _width,
      _height,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  // ── Loading ────────────────────────────────────────────────────────────────

  void _load(Map<String, dynamic> p) {
    String s(String k) => p[k]?.toString() ?? '';
    _name.text = s('name');
    _description.text = s('description');
    _shortDescription.text = s('short_description');
    if (_statusLabels.containsKey(s('status'))) _status = s('status');
    if (_visibilityLabels.containsKey(s('catalog_visibility'))) {
      _visibility = s('catalog_visibility');
    }
    _featured = p['featured'] == true;
    _regularPrice.text = s('regular_price');
    _salePrice.text = s('sale_price');
    _saleFrom = DateTime.tryParse(s('date_on_sale_from'));
    _saleTo = DateTime.tryParse(s('date_on_sale_to'));
    _sku.text = s('sku');
    _manageStock = p['manage_stock'] == true;
    _stockQuantity.text = p['stock_quantity']?.toString() ?? '';
    _lowStock.text = p['low_stock_amount']?.toString() ?? '';
    if (_stockLabels.containsKey(s('stock_status'))) {
      _stockStatus = s('stock_status');
    }
    if (_backorderLabels.containsKey(s('backorders'))) {
      _backorders = s('backorders');
    }
    _weight.text = s('weight');
    final d = p['dimensions'];
    if (d is Map) {
      _length.text = d['length']?.toString() ?? '';
      _width.text = d['width']?.toString() ?? '';
      _height.text = d['height']?.toString() ?? '';
    }
    if (_typeLabels.containsKey(s('type'))) _productType = s('type');
    _virtual = p['virtual'] == true;
    _downloadable = p['downloadable'] == true;
    final cats = p['categories'];
    _categoryIds = [
      for (final c in cats is List ? cats : const [])
        if (c is Map && c['id'] != null) int.tryParse('${c['id']}') ?? 0,
    ]..removeWhere((id) => id == 0);
    final images = p['images'];
    for (final image in images is List ? images : const []) {
      if (image is! Map) continue;
      final src = image['src']?.toString() ?? '';
      if (src.isEmpty) continue;
      _keptImageUrls.add(src);
      final id = int.tryParse('${image['id'] ?? ''}');
      if (id != null && id > 0) _imageIds[src] = id;
    }
    _originalImageUrls = List.unmodifiable(_keptImageUrls);
  }

  Future<void> _loadCategories() async {
    try {
      final list = await _extras.categories();
      if (mounted) setState(() => _categories = list);
    } catch (_) {
      // The picker says so when it is opened with nothing to show.
    }
  }

  Future<void> _loadVariations() async {
    final id = _productId;
    if (id == null) return;
    setState(() {
      _variationsLoading = true;
      _variationsFailed = false;
    });
    try {
      final list = await _extras.variations(id);
      if (!mounted) return;
      setState(() {
        _variations = list;
        _variationsLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _variationsLoading = false;
        _variationsFailed = true;
      });
    }
  }

  // ── Saving ─────────────────────────────────────────────────────────────────

  static String _day(DateTime? d) =>
      d == null ? '' : '${DateFormat('yyyy-MM-dd').format(d)}T00:00:00';

  /// Every field in the shape WooCommerce takes it.
  Map<String, dynamic> _collect() => {
    'name': _name.text.trim(),
    'description': _description.text.trim(),
    'short_description': _shortDescription.text.trim(),
    'status': _status,
    'catalog_visibility': _visibility,
    'featured': _featured,
    'regular_price': _regularPrice.text.trim(),
    'sale_price': _salePrice.text.trim(),
    'date_on_sale_from': _day(_saleFrom),
    'date_on_sale_to': _day(_saleTo),
    'sku': _sku.text.trim(),
    'manage_stock': _manageStock,
    'stock_quantity': _stockQuantity.text.trim(),
    'low_stock_amount': _lowStock.text.trim(),
    'stock_status': _stockStatus,
    'backorders': _backorders,
    'weight': _weight.text.trim(),
    'dimensions': {
      'length': _length.text.trim(),
      'width': _width.text.trim(),
      'height': _height.text.trim(),
    },
    'virtual': _virtual,
    'downloadable': _downloadable,
    'categories': [..._categoryIds]..sort(),
  };

  /// What differs from the product as it was loaded.
  Map<String, dynamic> _changes() => changedFields(_original, _collect());

  /// [fields] made ready to send: numbers as numbers, categories as objects,
  /// and nothing WooCommerce would reject on this kind of product.
  Map<String, dynamic> _payload(Map<String, dynamic> fields) {
    final data = Map<String, dynamic>.of(fields);
    if (data.containsKey('categories')) {
      data['categories'] = [
        for (final id in _categoryIds) {'id': id},
      ];
    }
    for (final key in ['stock_quantity', 'low_stock_amount']) {
      if (!data.containsKey(key)) continue;
      final text = data[key].toString();
      data[key] = text.isEmpty ? null : int.tryParse(text);
    }
    // A quantity only means something while stock is managed.
    if (!_manageStock) {
      data.remove('stock_quantity');
      data.remove('low_stock_amount');
      data.remove('backorders');
    }
    // A product with options is priced per option, not here.
    if (_variable) {
      for (final key in [
        'regular_price',
        'sale_price',
        'date_on_sale_from',
        'date_on_sale_to',
      ]) {
        data.remove(key);
      }
    }
    return data;
  }

  bool get _imagesChanged =>
      _newImages.isNotEmpty || !listEquals(_keptImageUrls, _originalImageUrls);

  bool get _dirty {
    if (_saved) return false;
    if (_editing) return _changes().isNotEmpty || _imagesChanged;
    return _newImages.isNotEmpty ||
        [
          _name,
          _description,
          _regularPrice,
          _sku,
        ].any((c) => c.text.trim().isNotEmpty);
  }

  void _save() {
    FocusScope.of(context).unfocus();
    if (!_formKey.currentState!.validate()) {
      AppToast.error(context, 'Some fields need attention.');
      return;
    }
    final id = _productId;
    if (_editing && id != null) {
      final data = _payload(_changes());
      if (data.isEmpty && !_imagesChanged) {
        AppToast.info(context, 'Nothing has changed.');
        return;
      }
      context.read<ProductBloc>().add(
        UpdateProduct(
          id,
          data,
          newImages: _newImages,
          keptImages: [
            for (final url in _keptImageUrls)
              if (_imageIds[url] case final mediaId?)
                {'id': mediaId}
              else
                {'src': url},
          ],
          imagesChanged: _imagesChanged,
        ),
      );
    } else {
      context.read<ProductBloc>().add(
        CreateProduct({
          ..._payload(_collect()),
          'type': _productType,
        }, images: _newImages),
      );
    }
  }

  // ── Images ─────────────────────────────────────────────────────────────────

  static const int _maxImages = 5;

  Future<void> _pickImages() async {
    if (_newImages.length + _keptImageUrls.length >= _maxImages) {
      AppToast.info(context, 'A product can have up to $_maxImages images.');
      return;
    }
    try {
      final picked = await _picker.pickMultiImage(
        imageQuality: 80,
        maxWidth: 1200,
      );
      if (picked.isEmpty || !mounted) return;
      setState(() {
        for (final file in picked) {
          if (_newImages.length + _keptImageUrls.length < _maxImages) {
            _newImages.add(File(file.path));
          }
        }
      });
    } catch (_) {
      if (mounted) AppToast.error(context, 'Couldn\'t open the photo library.');
    }
  }

  // ── Pickers ────────────────────────────────────────────────────────────────

  Future<void> _choose({
    required String title,
    required Map<String, String> options,
    required String current,
    required ValueChanged<String> onPicked,
  }) async {
    final picked = await OrderSheet.show<String>(
      context,
      builder:
          (_) =>
              _OptionsSheet(title: title, options: options, current: current),
    );
    if (picked != null && mounted) setState(() => onPicked(picked));
  }

  Future<void> _chooseCategories() async {
    if (_categories.isEmpty) {
      AppToast.info(
        context,
        'Categories haven\'t loaded. Check the connection.',
      );
      _loadCategories();
      return;
    }
    final picked = await OrderSheet.show<List<int>>(
      context,
      builder:
          (_) =>
              _CategoriesSheet(categories: _categories, selected: _categoryIds),
    );
    if (picked != null && mounted) setState(() => _categoryIds = picked);
  }

  Future<void> _pickSaleDate({required bool from}) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: (from ? _saleFrom : _saleTo) ?? now,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 3),
    );
    if (picked == null || !mounted) return;
    setState(() => from ? _saleFrom = picked : _saleTo = picked);
  }

  Future<void> _editVariation(ProductVariation v) async {
    final id = _productId;
    if (id == null) return;
    final updated = await VariationSheet.show(
      context,
      variation: v,
      save: (changes) => _extras.updateVariation(id, v.id, changes),
    );
    if (updated == null || !mounted) return;
    final productName = _name.text.trim();
    sl<AuditLog>().record(
      AuditEvent.product(
        action: 'variation',
        id: '$id',
        name: productName,
        summary:
            'Edited option ${updated.label} of '
            '${productName.isEmpty ? 'product #$id' : productName}',
        details: {
          'option': updated.label,
          'regularPrice': updated.regularPrice,
          'salePrice': updated.salePrice,
          'stock':
              updated.manageStock ? updated.stockQuantity : updated.stockStatus,
        },
      ),
    );
    setState(() {
      _variations = [
        for (final x in _variations) x.id == updated.id ? updated : x,
      ];
    });
    AppToast.success(context, '${updated.label} saved.');
  }

  Future<bool> _confirmDiscard() => ConfirmSheet.show(
    context,
    title: 'Discard changes?',
    message: 'What you changed on this product has not been saved.',
    confirmLabel: 'Discard',
    cancelLabel: 'Keep editing',
    destructive: true,
    icon: Icons.delete_outline_rounded,
  );

  // ── Build ──────────────────────────────────────────────────────────────────

  String? _price(String? v, {bool required = false}) {
    final s = (v ?? '').trim();
    if (s.isEmpty) return required ? 'Enter a price' : null;
    final n = double.tryParse(s);
    if (n == null || n < 0) return 'Enter a number';
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return BlocListener<ProductBloc, ProductState>(
      listener: (context, state) {
        if (state is ProductOperationSuccess) {
          _saved = true;
          AppToast.success(context, state.message);
          Navigator.pop(context);
        } else if (state is ProductError) {
          AppToast.error(context, state.message);
        }
      },
      child: PopScope(
        canPop: !_dirty,
        onPopInvokedWithResult: (didPop, _) async {
          if (didPop) return;
          final leave = await _confirmDiscard();
          if (leave && mounted) {
            _saved = true;
            setState(() {});
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) Navigator.of(context).pop();
            });
          }
        },
        child: Scaffold(
          backgroundColor: t.background,
          body: SafeArea(
            bottom: false,
            child: Column(
              children: [
                _TopBar(
                  title: _editing ? 'Edit product' : 'New product',
                  subtitle:
                      _editing ? (widget.product?['name']?.toString()) : null,
                ),
                Expanded(
                  child: Form(
                    key: _formKey,
                    onChanged: () => setState(() {}),
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                      children: [
                        _imagesSection(t),
                        const SizedBox(height: 12),
                        _basicsSection(),
                        const SizedBox(height: 12),
                        if (_variable && _editing) ...[
                          _variationsSection(t),
                          const SizedBox(height: 12),
                        ] else if (!_variable) ...[
                          _pricingSection(t),
                          const SizedBox(height: 12),
                        ],
                        _inventorySection(),
                        const SizedBox(height: 12),
                        _organiseSection(t),
                        const SizedBox(height: 12),
                        _shippingSection(),
                        if (!_editing) ...[
                          const SizedBox(height: 12),
                          _typeSection(),
                        ],
                      ],
                    ),
                  ),
                ),
                _SaveBar(
                  label: _editing ? 'Save changes' : 'Create product',
                  enabled: _dirty,
                  onSave: _save,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _imagesSection(AppTokens t) {
    final count = _keptImageUrls.length + _newImages.length;
    Widget thumb(Widget image, VoidCallback onRemove, {bool isNew = false}) {
      return Padding(
        padding: const EdgeInsets.only(right: 10),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: SizedBox(width: 84, height: 84, child: image),
            ),
            if (isNew)
              Positioned(
                left: 6,
                bottom: 6,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: t.success,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: const Text(
                    'New',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            Positioned(
              right: -6,
              top: -6,
              child: InkWell(
                onTap: onRemove,
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: t.textPrimary,
                    shape: BoxShape.circle,
                    border: Border.all(color: t.surface, width: 2),
                  ),
                  child: Icon(Icons.close_rounded, size: 14, color: t.surface),
                ),
              ),
            ),
          ],
        ),
      );
    }

    return _Section(
      icon: Icons.image_outlined,
      title: 'Photos',
      trailing: Text(
        '$count of $_maxImages',
        style: TextStyle(fontSize: 12.5, color: t.textSecondary),
      ),
      child: SizedBox(
        height: 96,
        child: ListView(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          padding: const EdgeInsets.only(top: 8),
          children: [
            for (var i = 0; i < _keptImageUrls.length; i++)
              thumb(
                CachedNetworkImage(
                  imageUrl: _keptImageUrls[i],
                  fit: BoxFit.cover,
                  placeholder:
                      (_, __) =>
                          ColoredBox(color: t.border.withValues(alpha: 0.4)),
                  errorWidget:
                      (_, __, ___) => ColoredBox(
                        color: t.border.withValues(alpha: 0.4),
                        child: Icon(
                          Icons.broken_image_outlined,
                          color: t.textSecondary,
                        ),
                      ),
                ),
                () => setState(() => _keptImageUrls.removeAt(i)),
              ),
            for (var i = 0; i < _newImages.length; i++)
              thumb(
                Image.file(_newImages[i], fit: BoxFit.cover),
                () => setState(() => _newImages.removeAt(i)),
                isNew: true,
              ),
            if (count < _maxImages)
              InkWell(
                onTap: _pickImages,
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  width: 84,
                  height: 84,
                  decoration: BoxDecoration(
                    color: t.primary.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: t.primary.withValues(alpha: 0.4)),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.add_photo_alternate_outlined,
                        color: t.primary,
                        size: 24,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Add',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: t.primary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _basicsSection() {
    return _Section(
      icon: Icons.edit_outlined,
      title: 'Basics',
      child: Column(
        children: [
          LabeledField(
            label: 'Name',
            controller: _name,
            textCapitalization: TextCapitalization.words,
            validator:
                (v) =>
                    (v ?? '').trim().isEmpty ? 'Give the product a name' : null,
          ),
          const SizedBox(height: 14),
          LabeledField(
            label: 'Short description',
            controller: _shortDescription,
            hint: 'Shown next to the product photo',
            minLines: 2,
            maxLines: 5,
            textCapitalization: TextCapitalization.sentences,
          ),
          const SizedBox(height: 14),
          LabeledField(
            label: 'Description',
            controller: _description,
            hint: 'The full write up. HTML from the website is kept as is.',
            minLines: 4,
            maxLines: 10,
            textCapitalization: TextCapitalization.sentences,
          ),
        ],
      ),
    );
  }

  Widget _pricingSection(AppTokens t) {
    return _Section(
      icon: Icons.sell_outlined,
      title: 'Price',
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: LabeledField(
                  label: 'Regular price',
                  controller: _regularPrice,
                  hint: '0.00',
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                  ],
                  validator: (v) => _price(v, required: true),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: LabeledField(
                  label: 'Sale price',
                  controller: _salePrice,
                  hint: 'Optional',
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                  ],
                  validator: (v) {
                    final basic = _price(v);
                    if (basic != null) return basic;
                    final sale = double.tryParse((v ?? '').trim());
                    final regular = double.tryParse(_regularPrice.text.trim());
                    if (sale != null && regular != null && sale >= regular) {
                      return 'Below the regular price';
                    }
                    return null;
                  },
                ),
              ),
            ],
          ),
          if (_salePrice.text.trim().isNotEmpty) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: _TapField(
                    label: 'Sale starts',
                    value:
                        _saleFrom == null ? 'Now' : AppFormat.date(_saleFrom),
                    onTap: () => _pickSaleDate(from: true),
                    onClear:
                        _saleFrom == null
                            ? null
                            : () => setState(() => _saleFrom = null),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _TapField(
                    label: 'Sale ends',
                    value: _saleTo == null ? 'No end' : AppFormat.date(_saleTo),
                    onTap: () => _pickSaleDate(from: false),
                    onClear:
                        _saleTo == null
                            ? null
                            : () => setState(() => _saleTo = null),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _variationsSection(AppTokens t) {
    return _Section(
      icon: Icons.tune_rounded,
      title: 'Options and their prices',
      child:
          _variationsLoading
              ? const Padding(
                padding: EdgeInsets.symmetric(vertical: 18),
                child: Center(
                  child: SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              )
              : _variationsFailed
              ? Row(
                children: [
                  Expanded(
                    child: Text(
                      'Couldn\'t load the options.',
                      style: TextStyle(fontSize: 13.5, color: t.textSecondary),
                    ),
                  ),
                  TextButton(
                    onPressed: _loadVariations,
                    child: const Text('Try again'),
                  ),
                ],
              )
              : _variations.isEmpty
              ? Text(
                'This product has no options set up yet. Add them on the website.',
                style: TextStyle(fontSize: 13.5, color: t.textSecondary),
              )
              : Column(
                children: [
                  for (var i = 0; i < _variations.length; i++) ...[
                    if (i > 0)
                      Divider(
                        height: 1,
                        color: t.border.withValues(alpha: 0.5),
                      ),
                    _VariationRow(
                      variation: _variations[i],
                      onTap: () => _editVariation(_variations[i]),
                    ),
                  ],
                  const SizedBox(height: 8),
                  const SheetNotice(
                    'Each option has its own price and stock. Tap one to '
                    'change it; it saves straight away.',
                  ),
                ],
              ),
    );
  }

  Widget _inventorySection() {
    return _Section(
      icon: Icons.inventory_2_outlined,
      title: 'Inventory',
      child: Column(
        children: [
          LabeledField(
            label: 'SKU',
            controller: _sku,
            hint: 'Optional',
            textCapitalization: TextCapitalization.characters,
          ),
          const SizedBox(height: 12),
          LabeledSwitch(
            label: 'Track stock quantity',
            detail:
                _variable
                    ? 'For all options together. Per option stock is set on each option.'
                    : 'WooCommerce counts it down as orders come in',
            value: _manageStock,
            onChanged: (v) => setState(() => _manageStock = v),
          ),
          const SizedBox(height: 12),
          if (_manageStock) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: LabeledField(
                    label: 'In stock',
                    controller: _stockQuantity,
                    hint: '0',
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    validator:
                        (v) =>
                            _manageStock && (v ?? '').trim().isEmpty
                                ? 'Enter a quantity'
                                : null,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: LabeledField(
                    label: 'Low stock alert at',
                    controller: _lowStock,
                    hint: 'Store default',
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            _TapField(
              label: 'When it runs out',
              value: _backorderLabels[_backorders]!,
              onTap:
                  () => _choose(
                    title: 'Backorders',
                    options: _backorderLabels,
                    current: _backorders,
                    onPicked: (v) => _backorders = v,
                  ),
            ),
          ] else
            _TapField(
              label: 'Availability',
              value: _stockLabels[_stockStatus]!,
              onTap:
                  () => _choose(
                    title: 'Availability',
                    options: _stockLabels,
                    current: _stockStatus,
                    onPicked: (v) => _stockStatus = v,
                  ),
            ),
        ],
      ),
    );
  }

  Widget _organiseSection(AppTokens t) {
    final names = [
      for (final c in _categories)
        if (_categoryIds.contains(c.id)) c.name,
    ];
    final fromProduct = widget.product?['categories'];
    final fallback = [
      for (final c in fromProduct is List ? fromProduct : const [])
        if (c is Map && _categoryIds.contains(int.tryParse('${c['id']}')))
          '${c['name'] ?? ''}'.replaceAll('&amp;', '&'),
    ];
    final shown = names.isNotEmpty ? names : fallback;
    return _Section(
      icon: Icons.storefront_outlined,
      title: 'In the shop',
      child: Column(
        children: [
          _TapField(
            label: 'Status',
            value: _statusLabels[_status]!,
            onTap:
                () => _choose(
                  title: 'Status',
                  options: _statusLabels,
                  current: _status,
                  onPicked: (v) => _status = v,
                ),
          ),
          const SizedBox(height: 14),
          _TapField(
            label: 'Categories',
            value: shown.isEmpty ? 'None' : shown.join(', '),
            onTap: _chooseCategories,
          ),
          const SizedBox(height: 14),
          _TapField(
            label: 'Where it appears',
            value: _visibilityLabels[_visibility]!,
            onTap:
                () => _choose(
                  title: 'Where it appears',
                  options: _visibilityLabels,
                  current: _visibility,
                  onPicked: (v) => _visibility = v,
                ),
          ),
          const SizedBox(height: 12),
          LabeledSwitch(
            label: 'Featured product',
            detail: 'Highlighted where the site shows featured items',
            value: _featured,
            onChanged: (v) => setState(() => _featured = v),
          ),
        ],
      ),
    );
  }

  Widget _shippingSection() {
    Widget dim(String label, TextEditingController c) => Expanded(
      child: LabeledField(
        label: label,
        controller: c,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
      ),
    );
    return _Section(
      icon: Icons.local_shipping_outlined,
      title: 'Shipping',
      child: Column(
        children: [
          LabeledSwitch(
            label: 'Nothing to ship',
            detail: 'A service or a download',
            value: _virtual,
            onChanged: (v) => setState(() => _virtual = v),
          ),
          if (!_virtual) ...[
            const SizedBox(height: 14),
            Row(children: [dim('Weight', _weight)]),
            const SizedBox(height: 14),
            Row(
              children: [
                dim('Length', _length),
                const SizedBox(width: 10),
                dim('Width', _width),
                const SizedBox(width: 10),
                dim('Height', _height),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _typeSection() {
    return _Section(
      icon: Icons.category_outlined,
      title: 'Kind of product',
      child: _TapField(
        label: 'Type',
        value: _typeLabels[_productType]!,
        onTap:
            () => _choose(
              title: 'Kind of product',
              options: const {
                'simple': 'Simple product',
                'variable': 'Product with options',
              },
              current: _productType,
              onPicked: (v) => _productType = v,
            ),
      ),
    );
  }
}

// ── Pieces ───────────────────────────────────────────────────────────────────

class _TopBar extends StatelessWidget {
  const _TopBar({required this.title, this.subtitle});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 2, 16, 6),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Back',
            onPressed: () => Navigator.of(context).maybePop(),
            icon: Icon(
              Icons.arrow_back_ios_new_rounded,
              size: 20,
              color: t.textPrimary,
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                    color: t.textPrimary,
                  ),
                ),
                if ((subtitle ?? '').isNotEmpty)
                  Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, color: t.textSecondary),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({
    required this.icon,
    required this.title,
    required this.child,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    // Fields sit straight on the page ground, grouped under a label, the way
    // Settings groups its rows. A card here would put white fields on a white
    // card in light mode.
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 10, 2, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: t.textSecondary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: t.textSecondary,
                  ),
                ),
              ),
              if (trailing != null) trailing!,
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

/// A field that opens something (a picker, a calendar) instead of a keyboard.
class _TapField extends StatelessWidget {
  const _TapField({
    required this.label,
    required this.value,
    required this.onTap,
    this.onClear,
  });

  final String label;
  final String value;
  final VoidCallback onTap;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: t.textSecondary,
          ),
        ),
        const SizedBox(height: 7),
        InkWell(
          onTap: () {
            HapticFeedback.selectionClick();
            FocusScope.of(context).unfocus();
            onTap();
          },
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.fromLTRB(16, 13, 10, 13),
            decoration: BoxDecoration(
              color: t.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: t.border),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    value,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 15.5, color: t.textPrimary),
                  ),
                ),
                if (onClear != null)
                  InkWell(
                    onTap: onClear,
                    borderRadius: BorderRadius.circular(12),
                    child: Padding(
                      padding: const EdgeInsets.all(2),
                      child: Icon(
                        Icons.close_rounded,
                        size: 18,
                        color: t.textSecondary,
                      ),
                    ),
                  )
                else
                  Icon(
                    Icons.expand_more_rounded,
                    size: 22,
                    color: t.textSecondary,
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _VariationRow extends StatelessWidget {
  const _VariationRow({required this.variation, required this.onTap});

  final ProductVariation variation;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final v = variation;
    final onSale = v.salePrice.isNotEmpty;
    final price = AppFormat.moneyFromString(
      onSale ? v.salePrice : v.regularPrice,
    );
    final out = v.stockStatus == 'outofstock';
    final stock =
        v.manageStock && v.stockQuantity != null
            ? '${v.stockQuantity} in stock'
            : (out
                ? 'Out of stock'
                : (v.stockStatus == 'onbackorder'
                    ? 'On backorder'
                    : 'In stock'));
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 11),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    v.label,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: t.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    stock,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: out ? t.error : t.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            Text(
              v.regularPrice.isEmpty && !onSale ? 'No price' : price,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: onSale ? t.success : t.textPrimary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(width: 4),
            Icon(Icons.chevron_right_rounded, size: 22, color: t.textSecondary),
          ],
        ),
      ),
    );
  }
}

/// The save button, fixed at the foot so it is reachable from anywhere in a
/// long form, with a spinner while the store answers.
class _SaveBar extends StatelessWidget {
  const _SaveBar({
    required this.label,
    required this.enabled,
    required this.onSave,
  });

  final String label;
  final bool enabled;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Container(
      decoration: BoxDecoration(
        color: t.background,
        border: Border(top: BorderSide(color: t.border.withValues(alpha: 0.6))),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: BlocBuilder<ProductBloc, ProductState>(
            builder: (context, state) {
              final busy = state is ProductLoading;
              return FilledButton(
                onPressed: busy || !enabled ? null : onSave,
                style: FilledButton.styleFrom(
                  backgroundColor: t.primary,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: t.primary.withValues(alpha: 0.35),
                  disabledForegroundColor: Colors.white70,
                  minimumSize: const Size.fromHeight(52),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  textStyle: const TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                child:
                    busy
                        ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.4,
                            color: Colors.white,
                          ),
                        )
                        : Text(label),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _OptionsSheet extends StatelessWidget {
  const _OptionsSheet({
    required this.title,
    required this.options,
    required this.current,
  });

  final String title;
  final Map<String, String> options;
  final String current;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return OrderSheet(
      title: title,
      child: Column(
        children: [
          for (final e in options.entries)
            InkWell(
              onTap: () {
                HapticFeedback.selectionClick();
                Navigator.of(context).pop(e.key);
              },
              borderRadius: BorderRadius.circular(12),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: 13,
                  horizontal: 4,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        e.value,
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight:
                              e.key == current
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                          color: e.key == current ? t.primary : t.textPrimary,
                        ),
                      ),
                    ),
                    if (e.key == current)
                      Icon(Icons.check_rounded, size: 20, color: t.primary),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

class _CategoriesSheet extends StatefulWidget {
  const _CategoriesSheet({required this.categories, required this.selected});

  final List<ProductCategory> categories;
  final List<int> selected;

  @override
  State<_CategoriesSheet> createState() => _CategoriesSheetState();
}

class _CategoriesSheetState extends State<_CategoriesSheet> {
  late final Set<int> _picked = {...widget.selected};

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return OrderSheet(
      title: 'Categories',
      subtitle: 'A product can sit in more than one',
      primaryLabel: 'Done',
      onPrimary: () => Navigator.of(context).pop(_picked.toList()),
      child: Column(
        children: [
          for (final c in widget.categories)
            InkWell(
              onTap: () {
                HapticFeedback.selectionClick();
                setState(() {
                  if (!_picked.remove(c.id)) _picked.add(c.id);
                });
              },
              borderRadius: BorderRadius.circular(12),
              child: Padding(
                padding: EdgeInsets.fromLTRB(c.parent == 0 ? 4 : 22, 11, 4, 11),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        c.name,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                          color: t.textPrimary,
                        ),
                      ),
                    ),
                    Icon(
                      _picked.contains(c.id)
                          ? Icons.check_box_rounded
                          : Icons.check_box_outline_blank_rounded,
                      size: 22,
                      color:
                          _picked.contains(c.id) ? t.primary : t.textSecondary,
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}
