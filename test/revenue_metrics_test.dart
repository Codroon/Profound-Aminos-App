import 'package:flutter_test/flutter_test.dart';
import 'package:woo_management_app/features/analytics/models/revenue_metrics.dart';

/// Shapes below follow WooCommerce Analytics responses: amounts arrive as
/// numbers or numeric strings, and `segments` only when `segmentby` was set.
void main() {
  group('RevenueBreakdown', () {
    test('reads WooCommerce totals and derives averages', () {
      final b = RevenueBreakdown.fromTotals({
        'orders_count': 42,
        'num_items_sold': '105',
        'gross_sales': '5000.50',
        'coupons': 120.5,
        'coupons_count': 7,
        'refunds': '80',
        'taxes': '310.25',
        'shipping': 200,
        'net_revenue': '4800',
        'total_sales': '5310.25',
      });
      expect(b.ordersCount, 42);
      expect(b.itemsSold, 105);
      expect(b.grossSales, 5000.50);
      expect(b.coupons, 120.5);
      expect(b.couponsCount, 7);
      expect(b.refunds, 80);
      expect(b.netRevenue, 4800);
      expect(b.totalSales, 5310.25);
      expect(b.avgOrderValue, closeTo(114.29, 0.01));
      expect(b.itemsPerOrder, 2.5);
      expect(b.isEmpty, isFalse);
    });

    test('knows whether refunds sit between gross and net', () {
      // Newer WooCommerce: refund orders are already netted into gross.
      final netted = RevenueBreakdown.fromTotals({
        'gross_sales': '209953.10',
        'coupons': '40048.25',
        'refunds': '12.23',
        'net_revenue': '169904.85',
      });
      expect(netted.refundsDeductedSeparately, isFalse);

      // Older WooCommerce: gross − coupons − refunds = net.
      final separate = RevenueBreakdown.fromTotals({
        'gross_sales': '1000',
        'coupons': '100',
        'refunds': '50',
        'net_revenue': '850',
      });
      expect(separate.refundsDeductedSeparately, isTrue);

      // No refunds: nothing to decide.
      expect(RevenueBreakdown.zero.refundsDeductedSeparately, isFalse);
    });

    test('missing totals become zero, not a crash', () {
      final b = RevenueBreakdown.fromTotals(null);
      expect(b, RevenueBreakdown.zero);
      expect(b.avgOrderValue, 0);
      expect(b.itemsPerOrder, 0);
      expect(b.isEmpty, isTrue);
    });
  });

  group('CustomerSplit', () {
    test('sums new and returning segments', () {
      final split = CustomerSplit.fromOrdersStats({
        'totals': {
          'orders_count': 10,
          'segments': [
            {
              'segment_id': 'new',
              'segment_label': 'New',
              'subtotals': {'orders_count': 3, 'net_revenue': '300'},
            },
            {
              'segment_id': 'returning',
              'segment_label': 'Returning',
              'subtotals': {'orders_count': 7, 'net_revenue': 1050.5},
            },
          ],
        },
      });
      expect(split, isNotNull);
      expect(split!.newOrders, 3);
      expect(split.returningOrders, 7);
      expect(split.newRevenue, 300);
      expect(split.returningRevenue, 1050.5);
      expect(split.newShare, 0.3);
    });

    test('reads the live shape: ids 0 and 1 for new and returning', () {
      final split = CustomerSplit.fromOrdersStats({
        'totals': {
          'segments': [
            {
              'segment_id': 0,
              'segment_label': 'New',
              'subtotals': {'orders_count': 300, 'net_revenue': '48000'},
            },
            {
              'segment_id': 1,
              'segment_label': 'Returning',
              'subtotals': {'orders_count': 755, 'net_revenue': '121904.85'},
            },
          ],
        },
      });
      expect(split, isNotNull);
      expect(split!.newOrders, 300);
      expect(split.returningOrders, 755);
      expect(split.newShare, closeTo(0.284, 0.001));
    });

    test('is null when the store sends no customer-type segments', () {
      expect(CustomerSplit.fromOrdersStats({'totals': {}}), isNull);
      expect(
        CustomerSplit.fromOrdersStats({
          'totals': {
            'segments': [
              {
                'segment_id': 'product-12',
                'subtotals': {'orders_count': 1},
              },
            ],
          },
        }),
        isNull,
      );
      expect(CustomerSplit.fromOrdersStats(null), isNull);
    });
  });

  group('TopProduct', () {
    test('takes the name and pulls the image URL out of the img tag', () {
      final rows = TopProduct.listFrom([
        {
          'product_id': 812,
          'items_sold': 30,
          'net_revenue': '1497.00',
          'orders_count': 28,
          'extended_info': {
            'name': 'Amino Complex 500g',
            'image':
                '<img src="https://cdn.example.com/amino-150x150.jpg" alt="" />',
          },
        },
        {
          'product_id': 900,
          'items_sold': '2',
          'net_revenue': 40,
          'orders_count': 2,
        },
        'not a row',
      ]);
      expect(rows, hasLength(2));
      expect(rows.first.name, 'Amino Complex 500g');
      expect(rows.first.imageUrl, 'https://cdn.example.com/amino-150x150.jpg');
      expect(rows.first.netRevenue, 1497.0);
      expect(rows.last.name, 'Product #900');
      expect(rows.last.imageUrl, isNull);
      expect(rows.last.itemsSold, 2);
    });
  });

  group('percentChange', () {
    test('is null with nothing to compare against', () {
      expect(percentChange(10, null), isNull);
      expect(percentChange(10, 0), isNull);
    });

    test('is signed', () {
      expect(percentChange(120, 100), 20);
      expect(percentChange(75, 100), -25);
    });
  });
}
