import 'package:flutter_test/flutter_test.dart';
import 'package:woo_management_app/features/products/data/product_extras.dart';

void main() {
  test('only what changed is sent', () {
    final original = {
      'name': 'Tz',
      'featured': false,
      'stock_quantity': '12',
      'dimensions': {'length': '1', 'width': '', 'height': ''},
      'categories': [3, 9],
    };
    expect(changedFields(original, Map.of(original)), isEmpty);

    final changed = changedFields(original, {
      ...original,
      'stock_quantity': '40',
      'categories': [3],
      'dimensions': {'length': '2', 'width': '', 'height': ''},
    });
    expect(changed.keys, ['stock_quantity', 'dimensions', 'categories']);
    expect(changed['stock_quantity'], '40');
  });

  test('an option reads its label, prices and stock', () {
    final v = ProductVariation.fromJson({
      'id': 880,
      'regular_price': '65',
      'sale_price': '',
      'manage_stock': 'parent',
      'stock_quantity': null,
      'stock_status': 'instock',
      'attributes': [
        {'name': 'Strength', 'option': '10 mg'},
      ],
    });
    expect(v.label, '10 mg');
    expect(v.regularPrice, '65');
    expect(v.manageStock, isFalse); // "parent" is not per option tracking
    expect(v.stockQuantity, isNull);
  });

  test('category names lose their HTML entity', () {
    expect(
      ProductCategory.fromJson({'id': 1, 'name': 'Blends &amp; Stacks'}).name,
      'Blends & Stacks',
    );
  });
}
