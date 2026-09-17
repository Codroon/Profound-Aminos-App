import 'package:equatable/equatable.dart';

/// The money story for one date window, using WooCommerce Analytics' own
/// definitions so the app agrees with the store's Analytics page:
///
///   net revenue  = gross sales − coupons − refunds
///   total sales  = net revenue + shipping + taxes
///   avg order    = net revenue ÷ orders
///
/// Built from the `totals` object of `wc-analytics/reports/revenue/stats`
/// (or `orders/stats`, which carries the same keys), never summed from the
/// chart buckets — a truncated interval list must not change the totals.
class RevenueBreakdown extends Equatable {
  const RevenueBreakdown({
    required this.grossSales,
    required this.coupons,
    required this.refunds,
    required this.netRevenue,
    required this.shipping,
    required this.taxes,
    required this.totalSales,
    required this.ordersCount,
    required this.itemsSold,
    required this.couponsCount,
  });

  final double grossSales;
  final double coupons;
  final double refunds;
  final double netRevenue;
  final double shipping;
  final double taxes;
  final double totalSales;
  final int ordersCount;
  final int itemsSold;
  final int couponsCount;

  double get avgOrderValue => ordersCount == 0 ? 0 : netRevenue / ordersCount;
  double get itemsPerOrder => ordersCount == 0 ? 0 : itemsSold / ordersCount;

  bool get isEmpty => ordersCount == 0 && grossSales == 0 && totalSales == 0;

  /// Whether refunds are a separate deduction between gross and net.
  ///
  /// Depends on the WooCommerce version: newer stores report gross sales
  /// with refund orders already netted in, so `net = gross − coupons` and
  /// the refunds figure is informational; older ones give
  /// `net = gross − coupons − refunds`. Checked against the numbers rather
  /// than guessed from a version, so the card never shows a subtraction
  /// that doesn't add up.
  bool get refundsDeductedSeparately =>
      refunds > 0 &&
      (grossSales - coupons - refunds - netRevenue).abs() < 0.01 &&
      (grossSales - coupons - netRevenue).abs() >= 0.01;

  static const RevenueBreakdown zero = RevenueBreakdown(
    grossSales: 0,
    coupons: 0,
    refunds: 0,
    netRevenue: 0,
    shipping: 0,
    taxes: 0,
    totalSales: 0,
    ordersCount: 0,
    itemsSold: 0,
    couponsCount: 0,
  );

  factory RevenueBreakdown.fromTotals(Map<String, dynamic>? totals) {
    final t = totals ?? const <String, dynamic>{};
    return RevenueBreakdown(
      grossSales: _d(t['gross_sales']),
      coupons: _d(t['coupons']),
      refunds: _d(t['refunds']),
      netRevenue: _d(t['net_revenue']),
      shipping: _d(t['shipping']),
      taxes: _d(t['taxes']),
      totalSales: _d(t['total_sales']),
      ordersCount: _i(t['orders_count']),
      itemsSold: _i(t['num_items_sold']),
      couponsCount: _i(t['coupons_count']),
    );
  }

  @override
  List<Object?> get props => [
    grossSales,
    coupons,
    refunds,
    netRevenue,
    shipping,
    taxes,
    totalSales,
    ordersCount,
    itemsSold,
    couponsCount,
  ];
}

/// First-time buyers against repeat buyers, from
/// `wc-analytics/reports/orders/stats?segmentby=customer_type`.
class CustomerSplit extends Equatable {
  const CustomerSplit({
    required this.newOrders,
    required this.returningOrders,
    required this.newRevenue,
    required this.returningRevenue,
  });

  final int newOrders;
  final int returningOrders;
  final double newRevenue;
  final double returningRevenue;

  int get orders => newOrders + returningOrders;
  bool get isEmpty => orders == 0;

  /// Share of orders from first-time buyers, 0–1.
  double get newShare => orders == 0 ? 0 : newOrders / orders;

  /// Null when the response carries no customer-type segments — the store
  /// may run an older WooCommerce, or the report may not be built yet.
  static CustomerSplit? fromOrdersStats(Map<String, dynamic>? json) {
    final totals = json?['totals'];
    if (totals is! Map<String, dynamic>) return null;
    final segments = totals['segments'];
    if (segments is! List || segments.isEmpty) return null;

    var newOrders = 0, returningOrders = 0;
    var newRevenue = 0.0, returningRevenue = 0.0;
    var matched = false;
    for (final s in segments) {
      if (s is! Map) continue;
      // Live stores send the raw `returning_customer` flag as the id (0 new,
      // 1 returning); the labels, and older builds' ids, spell it out.
      final id = s['segment_id']?.toString().toLowerCase() ?? '';
      final label = s['segment_label']?.toString().toLowerCase() ?? '';
      final sub = s['subtotals'];
      if (sub is! Map) continue;
      final isNew = id == 'new' || id == '0' || label.startsWith('new');
      final isReturning =
          id == 'returning' || id == '1' || label.startsWith('return');
      if (isNew) {
        matched = true;
        newOrders += _i(sub['orders_count']);
        newRevenue += _d(sub['net_revenue']);
      } else if (isReturning) {
        matched = true;
        returningOrders += _i(sub['orders_count']);
        returningRevenue += _d(sub['net_revenue']);
      }
    }
    if (!matched) return null;
    return CustomerSplit(
      newOrders: newOrders,
      returningOrders: returningOrders,
      newRevenue: newRevenue,
      returningRevenue: returningRevenue,
    );
  }

  @override
  List<Object?> get props => [
    newOrders,
    returningOrders,
    newRevenue,
    returningRevenue,
  ];
}

/// One row of `wc-analytics/reports/products`, ordered by net revenue.
class TopProduct extends Equatable {
  const TopProduct({
    required this.id,
    required this.name,
    required this.itemsSold,
    required this.netRevenue,
    required this.ordersCount,
    this.imageUrl,
  });

  final int id;
  final String name;
  final int itemsSold;
  final double netRevenue;
  final int ordersCount;
  final String? imageUrl;

  static final RegExp _src = RegExp(r'''src=["']([^"']+)["']''');

  factory TopProduct.fromReportRow(Map<String, dynamic> row) {
    final info = row['extended_info'];
    final ext = info is Map ? info : const {};
    // `extended_info.image` is usually an HTML <img> tag on this store, and
    // occasionally a bare URL.
    final image = (ext['image']?.toString() ?? '').trim();
    final src =
        image.contains('<img')
            ? _src.firstMatch(image)?.group(1)?.trim()
            : (image.startsWith('http') ? image : null);
    return TopProduct(
      id: _i(row['product_id']),
      name:
          (ext['name']?.toString() ?? '').trim().isEmpty
              ? 'Product #${_i(row['product_id'])}'
              : ext['name'].toString().trim(),
      itemsSold: _i(row['items_sold']),
      netRevenue: _d(row['net_revenue']),
      ordersCount: _i(row['orders_count']),
      imageUrl: (src ?? '').isEmpty ? null : src,
    );
  }

  static List<TopProduct> listFrom(List<dynamic>? rows) => [
    for (final r in rows ?? const [])
      if (r is Map<String, dynamic>) TopProduct.fromReportRow(r),
  ];

  TopProduct withImage(String? url) => TopProduct(
    id: id,
    name: name,
    itemsSold: itemsSold,
    netRevenue: netRevenue,
    ordersCount: ordersCount,
    imageUrl: url ?? imageUrl,
  );

  @override
  List<Object?> get props => [
    id,
    name,
    itemsSold,
    netRevenue,
    ordersCount,
    imageUrl,
  ];
}

/// Everything the Revenue screen shows under the chart for one window.
class RevenueMetrics extends Equatable {
  const RevenueMetrics({
    required this.current,
    this.previous,
    this.customers,
    this.topProducts = const [],
  });

  final RevenueBreakdown current;

  /// The preceding window, for the change badges. Null for All Time.
  final RevenueBreakdown? previous;
  final CustomerSplit? customers;
  final List<TopProduct> topProducts;

  @override
  List<Object?> get props => [current, previous, customers, topProducts];
}

/// Percent change from [previous] to [current]; null when there is nothing
/// to compare against, so a badge can stay quiet instead of saying "+∞%".
double? percentChange(num current, num? previous) {
  if (previous == null || previous == 0) return null;
  return (current - previous) / previous * 100;
}

double _d(Object? v) => v == null ? 0 : (double.tryParse(v.toString()) ?? 0);
int _i(Object? v) =>
    v == null ? 0 : (int.tryParse(v.toString()) ?? _d(v).round());
