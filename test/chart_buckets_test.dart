import 'package:flutter_test/flutter_test.dart';
import 'package:woo_management_app/core/domain/date_window.dart';
import 'package:woo_management_app/core/utils/store_time.dart';
import 'package:woo_management_app/features/analytics/utils/chart_buckets.dart';

/// The presets draw themselves with hand-tuned buckets. A user-picked range
/// can be any length, so its chart is derived instead — these are the rules
/// that derive it.
void main() {
  setUp(() => StoreTime.setOffset(const Duration(hours: -5)));
  tearDown(StoreTime.reset);

  group('granularity', () {
    test('steps up with the span so the interval cap is never hit', () {
      // WooCommerce analytics caps intervals at 100 rows; asking for hours
      // across a year returns a truncated series that draws as a chart which
      // simply stops halfway.
      expect(chartIntervalFor(const Duration(hours: 6)), 'hour');
      expect(chartIntervalFor(const Duration(hours: 48)), 'hour');
      expect(chartIntervalFor(const Duration(hours: 49)), 'day');
      expect(chartIntervalFor(const Duration(days: 92)), 'day');
      expect(chartIntervalFor(const Duration(days: 93)), 'month');
      expect(chartIntervalFor(const Duration(days: 1100)), 'month');
      expect(chartIntervalFor(const Duration(days: 1101)), 'year');
    });

    test('bucket counts stay readable on a phone', () {
      expect(chartBucketCountFor(const Duration(hours: 20)), 8);
      expect(chartBucketCountFor(const Duration(days: 3)), 4);
      expect(chartBucketCountFor(const Duration(days: 31)), 10);
      expect(chartBucketCountFor(const Duration(days: 400)), 12);
    });
  });

  group('buildCustomRangeChart', () {
    double revenueOf(dynamic row) => (row as Map)['rev'] as double;
    double ordersOf(dynamic row) => (row as Map)['ord'] as double;
    DateTime? dateOf(dynamic row) => (row as Map)['at'] as DateTime?;

    test('drops each row into the bucket its date falls in', () {
      final window = DateWindow.custom(
        DateTime(2026, 9, 3),
        DateTime(2026, 9, 9),
      );
      final rows = [
        {'at': DateTime(2026, 9, 3, 10), 'rev': 100.0, 'ord': 1.0},
        {'at': DateTime(2026, 9, 6, 12), 'rev': 25.0, 'ord': 2.0},
        {'at': DateTime(2026, 9, 9, 20), 'rev': 50.0, 'ord': 3.0},
      ];

      final (revenue, orders, labels) = buildCustomRangeChart(
        window: window,
        intervals: rows,
        fallbackEnd: DateTime(2026, 9, 12),
        revenueOf: revenueOf,
        ordersOf: ordersOf,
        dateOf: dateOf,
      );

      // 3 Sep 00:00 to 9 Sep 23:59:59 is just under seven days.
      expect(revenue, hasLength(7));
      expect(orders, hasLength(7));
      expect(labels, hasLength(7));

      expect(revenue.first.y, 100);
      expect(revenue.last.y, 50);
      expect(revenue.map((s) => s.y).reduce((a, b) => a + b), 175);
      expect(orders.first.y, 1);
      expect(orders.last.y, 3);
      expect(labels.first, '3 Sep');
      expect(labels.last, '9 Sep');
    });

    test('a row outside the window folds into the nearest edge', () {
      // Month-granularity rows can start before the window when the API snaps
      // to whole periods; dropping them would silently lose revenue.
      final window = DateWindow.custom(
        DateTime(2026, 9, 3),
        DateTime(2026, 9, 9),
      );
      final (revenue, _, __) = buildCustomRangeChart(
        window: window,
        intervals: [
          {'at': DateTime(2026, 9, 1), 'rev': 10.0, 'ord': 0.0},
          {'at': DateTime(2026, 9, 30), 'rev': 5.0, 'ord': 0.0},
        ],
        fallbackEnd: DateTime(2026, 9, 12),
        revenueOf: revenueOf,
        ordersOf: ordersOf,
        dateOf: dateOf,
      );

      expect(revenue.first.y, 10);
      expect(revenue.last.y, 5);
    });

    test('skips rows with no parseable date instead of throwing', () {
      final window = DateWindow.custom(
        DateTime(2026, 9, 3),
        DateTime(2026, 9, 9),
      );
      final (revenue, _, __) = buildCustomRangeChart(
        window: window,
        intervals: [
          {'at': null, 'rev': 99.0, 'ord': 1.0},
        ],
        fallbackEnd: DateTime(2026, 9, 12),
        revenueOf: revenueOf,
        ordersOf: ordersOf,
        dateOf: dateOf,
      );

      expect(revenue.every((s) => s.y == 0), isTrue);
    });

    test('an hours-long range is labelled by hour', () {
      final window = DateWindow.custom(
        DateTime(2026, 9, 9),
        DateTime(2026, 9, 9),
      );
      final (revenue, _, labels) = buildCustomRangeChart(
        window: window,
        intervals: const [],
        fallbackEnd: DateTime(2026, 9, 12),
        revenueOf: revenueOf,
        ordersOf: ordersOf,
        dateOf: dateOf,
      );

      expect(revenue, hasLength(8));
      expect(labels.first, '12AM');
    });

    test('an unbounded window has nothing to bucket', () {
      final (revenue, orders, labels) = buildCustomRangeChart(
        window: const DateWindow.of(DatePreset.allTime),
        intervals: const [],
        fallbackEnd: DateTime(2026, 9, 12),
        revenueOf: revenueOf,
        ordersOf: ordersOf,
        dateOf: dateOf,
      );

      expect(revenue, isEmpty);
      expect(orders, isEmpty);
      expect(labels, isEmpty);
    });
  });
}
