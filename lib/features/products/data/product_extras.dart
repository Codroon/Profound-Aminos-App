import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart' show listEquals;

import '../../store/data/woo_api_client.dart';

/// A store category, for the product form's picker.
class ProductCategory extends Equatable {
  const ProductCategory({
    required this.id,
    required this.name,
    this.parent = 0,
  });

  final int id;
  final String name;
  final int parent;

  factory ProductCategory.fromJson(Map<String, dynamic> j) => ProductCategory(
    id: _i(j['id']),
    name: (j['name']?.toString() ?? '').replaceAll('&amp;', '&').trim(),
    parent: _i(j['parent']),
  );

  @override
  List<Object?> get props => [id, name, parent];
}

/// One option of a variable product (a strength, a size), with the fields
/// that are actually set per option in WooCommerce: price and stock.
class ProductVariation extends Equatable {
  const ProductVariation({
    required this.id,
    required this.label,
    required this.regularPrice,
    required this.salePrice,
    required this.manageStock,
    required this.stockQuantity,
    required this.stockStatus,
    required this.sku,
  });

  final int id;
  final String label;
  final String regularPrice;
  final String salePrice;
  final bool manageStock;
  final int? stockQuantity;
  final String stockStatus;
  final String sku;

  factory ProductVariation.fromJson(Map<String, dynamic> j) {
    final attrs = j['attributes'];
    final label = [
      for (final a in attrs is List ? attrs : const [])
        if (a is Map && (a['option']?.toString() ?? '').isNotEmpty)
          a['option'].toString(),
    ].join(', ');
    return ProductVariation(
      id: _i(j['id']),
      label: label.isEmpty ? 'Option #${_i(j['id'])}' : label,
      regularPrice: j['regular_price']?.toString() ?? '',
      salePrice: j['sale_price']?.toString() ?? '',
      // WooCommerce sends true, false, or "parent" here.
      manageStock: j['manage_stock'] == true,
      stockQuantity:
          j['stock_quantity'] == null
              ? null
              : int.tryParse(j['stock_quantity'].toString()),
      stockStatus: j['stock_status']?.toString() ?? 'instock',
      sku: j['sku']?.toString() ?? '',
    );
  }

  @override
  List<Object?> get props => [
    id,
    label,
    regularPrice,
    salePrice,
    manageStock,
    stockQuantity,
    stockStatus,
    sku,
  ];
}

/// The parts of the catalogue API the product form needs beyond the product
/// itself: the category list, and a variable product's options.
class ProductExtras {
  ProductExtras(this._api);

  final WooApiClient _api;

  Future<List<ProductCategory>> categories() async {
    final res = await _api.get(
      '/products/categories',
      query: {
        'per_page': '100',
        'orderby': 'name',
        '_fields': 'id,name,parent',
      },
    );
    return [
      for (final c in res.list)
        if (c is Map<String, dynamic>) ProductCategory.fromJson(c),
    ];
  }

  Future<List<ProductVariation>> variations(int productId) async {
    final res = await _api.get(
      '/products/$productId/variations',
      query: {'per_page': '100'},
    );
    return [
      for (final v in res.list)
        if (v is Map<String, dynamic>) ProductVariation.fromJson(v),
    ];
  }

  Future<ProductVariation> updateVariation(
    int productId,
    int variationId,
    Map<String, dynamic> changes,
  ) async {
    final res = await _api.put(
      '/products/$productId/variations/$variationId',
      body: changes,
    );
    return ProductVariation.fromJson(res.map);
  }
}

/// The entries of [now] that differ from [original], so an edit sends only
/// what the person changed and a stale form can't overwrite the rest.
Map<String, dynamic> changedFields(
  Map<String, dynamic> original,
  Map<String, dynamic> now,
) {
  final out = <String, dynamic>{};
  now.forEach((key, value) {
    final before = original[key];
    final same =
        value is Map
            ? before is Map && value.toString() == before.toString()
            : value is List
            ? before is List && listEquals(value, before)
            : value == before;
    if (!same) out[key] = value;
  });
  return out;
}

int _i(Object? v) => v == null ? 0 : (int.tryParse(v.toString()) ?? 0);
