import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:woo_management_app/core/theme/app_theme.dart';
import 'package:woo_management_app/features/analytics/models/revenue_metrics.dart';
import 'package:woo_management_app/features/analytics/presentation/widgets/revenue_metrics_cards.dart';

const _current = RevenueBreakdown(
  grossSales: 5000,
  coupons: 120,
  refunds: 80,
  netRevenue: 4800,
  shipping: 200,
  taxes: 310.25,
  totalSales: 5310.25,
  ordersCount: 40,
  itemsSold: 100,
  couponsCount: 7,
);

const _previous = RevenueBreakdown(
  grossSales: 4000,
  coupons: 100,
  refunds: 0,
  netRevenue: 3900,
  shipping: 150,
  taxes: 250,
  totalSales: 4300,
  ordersCount: 32,
  itemsSold: 90,
  couponsCount: 5,
);

Widget _host(Widget child) => MaterialApp(
  theme: AppTheme.darkTheme,
  home: Scaffold(
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: child,
    ),
  ),
);

void main() {
  testWidgets('shows the KPIs, the breakdown and the change badges', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        const RevenueMetricsSection(
          metrics: RevenueMetrics(current: _current, previous: _previous),
          loading: false,
          comparisonLabel: 'Yesterday',
        ),
      ),
    );
    await tester.pump();

    // KPIs.
    expect(find.text('Orders'), findsOneWidget);
    expect(find.text('40'), findsOneWidget);
    expect(find.text('Avg order value'), findsOneWidget);
    expect(find.text('\$120.00'), findsOneWidget); // 4800 / 40
    expect(find.text('Items sold'), findsOneWidget);
    expect(find.text('100'), findsOneWidget);
    expect(find.text('2.5'), findsOneWidget); // items per order

    // Orders went 32 → 40: +25%, against yesterday.
    expect(find.textContaining('▲ 25%', findRichText: true), findsOneWidget);
    expect(
      find.textContaining('vs yesterday', findRichText: true),
      findsWidgets,
    );

    // Breakdown, in WooCommerce's own terms.
    expect(find.text('Where the money went'), findsOneWidget);
    expect(find.text('Gross sales'), findsOneWidget);
    expect(find.text('\$5,000.00'), findsOneWidget);
    expect(find.text('Coupons · 7 used'), findsOneWidget);
    expect(find.text('−\$120.00'), findsOneWidget);
    expect(find.text('−\$80.00'), findsOneWidget);
    expect(find.text('Net revenue'), findsOneWidget);
    expect(find.text('\$4,800.00'), findsOneWidget);
    expect(find.text('Total sales'), findsOneWidget);
    expect(find.text('\$5,310.25'), findsOneWidget);

    // Nothing to say about customers or products without data.
    expect(find.text('Customers'), findsNothing);
    expect(find.text('Top products'), findsNothing);
  });

  testWidgets('without a previous window the badges stay quiet', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        const RevenueMetricsSection(
          metrics: RevenueMetrics(current: _current),
          loading: false,
        ),
      ),
    );
    await tester.pump();
    expect(find.text('No earlier period'), findsNWidgets(4));
    expect(find.textContaining('%', findRichText: true), findsNothing);
  });

  testWidgets('customers and top products appear when present', (tester) async {
    await tester.pumpWidget(
      _host(
        const RevenueMetricsSection(
          metrics: RevenueMetrics(
            current: _current,
            customers: CustomerSplit(
              newOrders: 10,
              returningOrders: 30,
              newRevenue: 900,
              returningRevenue: 3900,
            ),
            topProducts: [
              TopProduct(
                id: 1,
                name: 'Amino Complex',
                itemsSold: 30,
                netRevenue: 1497,
                ordersCount: 28,
              ),
            ],
          ),
          loading: false,
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Customers'), findsOneWidget);
    expect(find.text('25% new'), findsOneWidget);
    expect(find.text('New customers'), findsOneWidget);
    expect(find.text('10 orders'), findsOneWidget);
    expect(find.text('Top products'), findsOneWidget);
    expect(find.text('Amino Complex'), findsOneWidget);
    expect(find.text('30 sold · 28 orders'), findsOneWidget);
    expect(find.text('\$1,497.00'), findsOneWidget);
  });

  testWidgets('loading with nothing yet shows a skeleton, not nothing', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(const RevenueMetricsSection(metrics: null, loading: true)),
    );
    await tester.pump();
    expect(find.byType(RevenueMetricsSection), findsOneWidget);
    expect(find.text('Where the money went'), findsNothing);
    // The skeleton has real size; an empty widget would not.
    expect(
      tester.getSize(find.byType(RevenueMetricsSection)).height,
      greaterThan(200),
    );
  });
}
