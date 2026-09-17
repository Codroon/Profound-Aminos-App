import 'dart:convert';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:woo_management_app/core/utils/app_logger.dart';
import 'package:woo_management_app/core/utils/store_time.dart';
import 'analytics_event.dart';
import 'analytics_state.dart';
import '../repository/analytics_repository.dart';
import '../models/revenue_metrics.dart';
import '../models/sales_report_model.dart';
import '../utils/nullable.dart'; // adjust path to wherever you put nullable.dart
import '../../../core/domain/date_window.dart';
import '../utils/chart_buckets.dart';

class AnalyticsBloc extends Bloc<AnalyticsEvent, AnalyticsState> {
  final AnalyticsRepository repository;
  final Map<int, AnalyticsTabData> _tabDataCache = {};

  // Shared cache — refreshed once per 5-minute window
  List<dynamic>? _ordersCache;
  int? _ordersTotalCache;
  int? _thisMonthOrdersCache;
  int? _totalProductCountCache;
  int? _itemsSoldTodayCache;
  double? _allTimeRevenueCache;
  DateTime? _sharedCacheUpdated;

  // Guards against duplicate concurrent fetches. Several screens (home,
  // profile) fire FetchAnalytics on startup; without this each would spawn a
  // full network fan-out, overwhelming the host. The in-flight fetch emits to
  // all listeners, so duplicates can safely be skipped.
  bool _isFetching = false;

  AnalyticsBloc({required this.repository}) : super(AnalyticsInitial()) {
    on<FetchAnalytics>(_onFetchAnalytics);
    on<FetchRevenueReport>(_onFetchRevenueReport);
  }

  /// Today's revenue shape, for the dashboard tile. Cached alongside the
  /// other shared figures so switching tabs doesn't refetch it.
  List<FlSpot>? _todayHourlyCache;

  bool get _sharedCacheValid =>
      _sharedCacheUpdated != null &&
      DateTime.now().difference(_sharedCacheUpdated!).inMinutes < 5 &&
      _ordersCache != null &&
      _ordersTotalCache != null &&
      _thisMonthOrdersCache != null &&
      _totalProductCountCache != null &&
      _itemsSoldTodayCache != null &&
      _allTimeRevenueCache != null;

  String _formatDate(DateTime d) {
    String pad(int v) => v.toString().padLeft(2, '0');
    return '${d.year}-${pad(d.month)}-${pad(d.day)}';
  }

  // ── Fetch Global Dashboard Data ───────────────────────────────────────────
  Future<void> _onFetchAnalytics(
    FetchAnalytics event,
    Emitter<AnalyticsState> emit,
  ) async {
    // Make sure the store's timezone offset is loaded before we build any
    // "today/this week" date window — otherwise we'd query the device's day.
    await StoreTime.ensureLoaded();
    final now = DateTime.now();

    if (!event.force &&
        _tabDataCache[event.tabIndex] != null &&
        now.difference(_tabDataCache[event.tabIndex]!.lastUpdated).inMinutes <
            5 &&
        _sharedCacheValid) {
      AppLog.cache(
        'Analytics',
        'tab ${event.tabIndex} → serving in-memory cache (instant)',
      );
      final cached = _tabDataCache[event.tabIndex]!;
      emit(
        _carryReport(
          AnalyticsLoaded(
            cached.totalOrders,
            todayHourlySpots: _todayHourlyCache,
            revenue: _allTimeRevenueCache!,
            netSales: cached.netSales,
            percentageChange: cached.percentageChange,
            chartData: cached.chartData,
            products: cached.products,
            orders: cached.orders,
            allOrders: _ordersCache!,
            totalOrderCount: _ordersTotalCache!,
            thisMonthOrderCount: _thisMonthOrdersCache!,
            totalProductCount: _totalProductCountCache!,
            itemsSoldToday: _itemsSoldTodayCache!,
            tabIndex: event.tabIndex,
            tabDataCache: Map.from(_tabDataCache),
            isRevenueLoading: event.withReport,
          ),
        ),
      );
      // Trigger revenue fetch after cache hit
      if (event.withReport) add(FetchRevenueReport(event.initialWindow));
      return;
    }

    if (_isFetching) {
      AppLog.cache(
        'Analytics',
        'tab ${event.tabIndex} → fetch already in flight, skipping duplicate',
      );
      return;
    }
    _isFetching = true;

    // A silent refresh keeps the figures on screen; only a first load, or a
    // refresh with nothing to show, gets the shimmer.
    if (!(event.silent && state is AnalyticsLoaded)) {
      emit(AnalyticsLoading(tabIndex: event.tabIndex));
    }

    // Two cadences of data. The all-time totals and the product count move
    // slowly and stay on the five-minute cache; today's figures are what a
    // forced refresh is for.
    final refreshShared = !_sharedCacheValid;
    final refreshToday = refreshShared || event.force;

    final sw = Stopwatch()..start();
    AppLog.net(
      'Analytics',
      'tab ${event.tabIndex} → background refresh START (fetching from network)',
    );

    try {
      // Date windows are built from the store's wall-clock time so "today"
      // matches the store's calendar day, not the device's.
      final storeNow = StoreTime.now();
      DateTime start;
      if (event.tabIndex == 0) {
        start = DateTime(storeNow.year, storeNow.month, storeNow.day);
      } else if (event.tabIndex == 1) {
        start = storeNow.subtract(const Duration(days: 7));
      } else {
        start = DateTime(storeNow.year, storeNow.month - 1, storeNow.day);
      }

      final tz = StoreTime.offsetSuffix;
      final dateMin = _formatDate(start);
      final dateMax = _formatDate(storeNow);
      final allTimeMin = '${storeNow.year - 15}-01-01';
      final perPage = (event.tabIndex == 0) ? 10 : 20;

      final results = await Future.wait([
        repository.getRevenueStats(
          after: '${dateMin}T00:00:00$tz',
          before: '${dateMax}T23:59:59$tz',
          interval: 'day',
        ),
        repository.getOrders(page: 1, perPage: perPage),
        repository.getProducts(page: 1, perPage: perPage),
        if (!refreshShared)
          Future.value(<String, dynamic>{})
        else
          repository.getRevenueStats(
            after: '${allTimeMin}T00:00:00$tz',
            before: '${dateMax}T23:59:59$tz',
            interval: 'year',
          ),
        Future<dynamic>.value(0), // Placeholder to maintain indexes
        if (!refreshToday)
          Future.value(<String, dynamic>{})
        else
          repository.getRevenueStats(
            after: '${_formatDate(storeNow)}T00:00:00$tz',
            before: '${dateMax}T23:59:59$tz',
            // Hourly, so the dashboard's sparkline has a shape to draw. The
            // totals this call already provided are unaffected.
            interval: 'hour',
            perPage: 100,
          ),
        if (!refreshShared)
          Future<dynamic>.value(0)
        else
          repository.getProductsTotalCount(),
      ]);

      final tabRevenueStats = results[0] as Map<String, dynamic>;
      _ordersCache = results[1] as List<dynamic>;
      final products = results[2] as List<dynamic>;

      if (refreshShared) {
        final allTimeStats = results[3] as Map<String, dynamic>;
        final allTimeTotals =
            allTimeStats['totals'] as Map<String, dynamic>? ?? {};

        _allTimeRevenueCache =
            double.tryParse(allTimeTotals['net_revenue']?.toString() ?? '0') ??
            0.0;
        _ordersTotalCache =
            int.tryParse(allTimeTotals['orders_count']?.toString() ?? '0') ?? 0;
        _totalProductCountCache = results[6] as int;
        _sharedCacheUpdated = now;
      }

      if (refreshToday) {
        // results[5] is the store-local "today" window, so both the order
        // count and items-sold count below are for today in the store's
        // timezone (not the device's).
        final thisMonthStats = results[5] as Map<String, dynamic>;
        final thisMonthTotals =
            thisMonthStats['totals'] as Map<String, dynamic>? ?? {};
        _thisMonthOrdersCache =
            int.tryParse(thisMonthTotals['orders_count']?.toString() ?? '0') ??
            0;
        _itemsSoldTodayCache =
            int.tryParse(
              thisMonthTotals['num_items_sold']?.toString() ?? '0',
            ) ??
            0;

        // Same 8 x 3h buckets the charts use, so the sparkline and the revenue
        // screen tell the same story about the day.
        final todayIntervals =
            thisMonthStats['intervals'] as List<dynamic>? ?? const [];
        final todayBuckets = List<double>.filled(8, 0);
        for (final iv in todayIntervals) {
          final d = _intervalDate(iv);
          if (d == null) continue;
          todayBuckets[(d.hour ~/ 3).clamp(0, 7)] += _revenueOf(iv);
        }
        _todayHourlyCache = _spots(todayBuckets);
      }

      final filteredOrders =
          _ordersCache!.where((o) {
            final date = DateTime.tryParse(o['date_created'] ?? '') ?? storeNow;
            return date.isAfter(start);
          }).toList();

      final tabTotals =
          tabRevenueStats['totals'] as Map<String, dynamic>? ?? {};
      final double netSales =
          double.tryParse(tabTotals['net_revenue']?.toString() ?? '0') ?? 0.0;

      AppLog.ok(
        'Analytics',
        'tab ${event.tabIndex} → refresh DONE in ${sw.elapsedMilliseconds}ms '
            '(revenue:\$${_allTimeRevenueCache?.toStringAsFixed(0)}, '
            'itemsSoldToday:$_itemsSoldTodayCache, orders:$_ordersTotalCache)',
      );

      emit(
        _carryReport(
          AnalyticsLoaded(
            0,
            todayHourlySpots: _todayHourlyCache,
            revenue: _allTimeRevenueCache!,
            netSales: netSales,
            percentageChange: 0,
            chartData: const [],
            products: products,
            orders: filteredOrders,
            allOrders: _ordersCache!,
            totalOrderCount: _ordersTotalCache!,
            thisMonthOrderCount: _thisMonthOrdersCache!,
            totalProductCount: _totalProductCountCache!,
            itemsSoldToday: _itemsSoldTodayCache!,
            tabIndex: event.tabIndex,
            tabDataCache: Map.from(_tabDataCache),
            // Mark revenue as loading — bloc will trigger fetch next
            isRevenueLoading: event.withReport,
          ),
        ),
      );

      // Trigger revenue fetch automatically after initial load
      // so there is no race condition from initState
      if (event.withReport) add(FetchRevenueReport(event.initialWindow));
    } catch (e) {
      AppLog.error(
        'Analytics',
        'tab ${event.tabIndex} → refresh FAILED in ${sw.elapsedMilliseconds}ms: $e',
      );
      emit(
        AnalyticsError('Failed to fetch analytics.', tabIndex: event.tabIndex),
      );
    } finally {
      _isFetching = false;
    }
  }

  /// A fresh base-data state built from scratch would drop the chart report
  /// the Revenue or Orders screen is showing. A dashboard refresh mustn't do
  /// that to a screen underneath it, so the report fields ride along.
  AnalyticsLoaded _carryReport(AnalyticsLoaded fresh) {
    final previous = state;
    if (previous is! AnalyticsLoaded) return fresh;
    return fresh.copyWith(
      isRevenueLoading: fresh.isRevenueLoading || previous.isRevenueLoading,
      selectedWindow: Nullable<DateWindow?>(previous.selectedWindow),
      revenueReport: Nullable<SalesReportModel?>(previous.revenueReport),
      reportChartSpots: Nullable<List<FlSpot>?>(previous.reportChartSpots),
      reportOrderSpots: Nullable<List<FlSpot>?>(previous.reportOrderSpots),
      reportXLabels: Nullable<List<String>?>(previous.reportXLabels),
      reportComparisonSpots: Nullable<List<FlSpot>?>(
        previous.reportComparisonSpots,
      ),
      reportComparisonOrderSpots: Nullable<List<FlSpot>?>(
        previous.reportComparisonOrderSpots,
      ),
      reportMetrics: Nullable<RevenueMetrics?>(previous.reportMetrics),
    );
  }

  // ── Fetch Specific Revenue Report ─────────────────────────────────────────
  Future<void> _onFetchRevenueReport(
    FetchRevenueReport event,
    Emitter<AnalyticsState> emit,
  ) async {
    final currentState = state;

    if (currentState is! AnalyticsLoaded) return;

    if (!event.silent) {
      emit(
        currentState.copyWith(
          isRevenueLoading: true,
          selectedWindow: Nullable<DateWindow?>(event.window),
          revenueReport: const Nullable<SalesReportModel?>(null),
          reportChartSpots: const Nullable<List<FlSpot>?>(null),
          reportOrderSpots: const Nullable<List<FlSpot>?>(null),
          reportXLabels: const Nullable<List<String>?>(null),
          reportComparisonSpots: const Nullable<List<FlSpot>?>(null),
          reportComparisonOrderSpots: const Nullable<List<FlSpot>?>(null),
          reportMetrics: const Nullable<RevenueMetrics?>(null),
        ),
      );
    }

    try {
      await StoreTime.ensureLoaded();
      // Store wall-clock "now" so chart buckets and the query window align with
      // the store's calendar day (the analytics intervals come back in store
      // time too).
      final now = StoreTime.now();
      final tz = StoreTime.offsetSuffix;
      final (start, end, interval) = _chartRange(event.window, now);

      final after = '${_formatDate(start)}T00:00:00$tz';
      final before = '${_formatDate(end)}T23:59:59$tz';
      final reportMap = await repository.getRevenueStats(
        after: after,
        before: before,
        interval: interval,
        // Cover the full window: 24 hours / 31 days / 12 months — the stats
        // intervals array defaults to only 10 rows otherwise (max is 100).
        perPage: 100,
      );

      final combinedReport = SalesReportModel.fromAnalyticsJson(reportMap);
      final intervals = reportMap['intervals'] as List<dynamic>? ?? const [];
      // Fixed time buckets (same approach as the product-performance chart) so
      // today/this-week/this-month always render the full detailed range.
      final (spots, orderSpots, labels) = _buildChart(
        event.window,
        intervals,
        now,
      );

      // The comparison series, the customer split and the top products are
      // independent of each other and of the chart; fetch them together, and
      // let each fail on its own — the chart never waits on a footnote.
      //
      // The split and the products move slowly, so a background tick reuses
      // them and only refetches every sixth time (about once a minute); the
      // chart and the totals still refresh on every tick.
      final held = _heldExtras(event);
      final (comparison, customers, topProducts) =
          await (
            _fetchComparison(event.window, interval, now, tz),
            held == null
                ? _fetchCustomerSplit(after, before)
                : Future.value(held.customers),
            held == null
                ? _fetchTopProducts(after, before)
                : Future.value(held.topProducts),
          ).wait;
      final (comparisonSpots, comparisonOrderSpots, previousTotals) =
          comparison;
      final metrics = RevenueMetrics(
        current: RevenueBreakdown.fromTotals(
          reportMap['totals'] as Map<String, dynamic>?,
        ),
        previous: previousTotals,
        customers: customers,
        topProducts: topProducts,
      );

      // Build on whatever is current now, not on the state captured before
      // the awaits: a background base-data refresh may have landed meanwhile.
      final base =
          state is AnalyticsLoaded ? state as AnalyticsLoaded : currentState;
      emit(
        base.copyWith(
          isRevenueLoading: false,
          revenueReport: Nullable<SalesReportModel?>(combinedReport),
          reportChartSpots: Nullable<List<FlSpot>?>(spots),
          reportOrderSpots: Nullable<List<FlSpot>?>(orderSpots),
          reportXLabels: Nullable<List<String>?>(labels),
          reportComparisonSpots: Nullable<List<FlSpot>?>(comparisonSpots),
          reportComparisonOrderSpots: Nullable<List<FlSpot>?>(
            comparisonOrderSpots,
          ),
          reportMetrics: Nullable<RevenueMetrics?>(metrics),
          selectedWindow: Nullable<DateWindow?>(event.window),
        ),
      );
    } catch (_) {
      // A silent refresh that fails keeps the chart it was replacing.
      if (event.silent) return;
      // On error, stop spinner and show empty — don't crash to full error screen
      emit(
        currentState.copyWith(
          isRevenueLoading: false,
          revenueReport: const Nullable<SalesReportModel?>(null),
          reportChartSpots: Nullable<List<FlSpot>?>(<FlSpot>[]),
          reportOrderSpots: Nullable<List<FlSpot>?>(<FlSpot>[]),
          reportXLabels: Nullable<List<String>?>(<String>[]),
          reportComparisonSpots: const Nullable<List<FlSpot>?>(null),
          reportComparisonOrderSpots: const Nullable<List<FlSpot>?>(null),
          reportMetrics: const Nullable<RevenueMetrics?>(null),
        ),
      );
    }
  }

  int _extrasTicks = 0;
  bool _splitEmptyLogged = false;

  /// The current metrics when a silent refresh of the same window may keep
  /// their slow-moving parts; null when they must be fetched.
  RevenueMetrics? _heldExtras(FetchRevenueReport event) {
    final current = state;
    if (!event.silent || current is! AnalyticsLoaded) {
      _extrasTicks = 0;
      return null;
    }
    final metrics = current.reportMetrics;
    if (metrics == null || current.selectedWindow != event.window) {
      _extrasTicks = 0;
      return null;
    }
    _extrasTicks++;
    if (_extrasTicks % 6 == 0) return null;
    return metrics;
  }

  /// New against returning buyers for the window; null when the store
  /// doesn't segment (older WooCommerce) or the call fails.
  Future<CustomerSplit?> _fetchCustomerSplit(
    String after,
    String before,
  ) async {
    try {
      final map = await repository.getOrdersStats(
        after: after,
        before: before,
        segmentBy: 'customer_type',
      );
      final split = CustomerSplit.fromOrdersStats(map);
      // Seen live 2026-09-18: both segments present, every subtotal zero —
      // the store hasn't run WooCommerce's customer analytics import, so
      // returning_customer is unset on every order. Nothing to draw; the
      // card stays hidden and this says why, once.
      if (split != null && split.isEmpty && !_splitEmptyLogged) {
        _splitEmptyLogged = true;
        final totals = map['totals'];
        final segments = totals is Map ? totals['segments'] : null;
        final raw = jsonEncode(segments);
        AppLog.net(
          'Analytics',
          'customer split empty (store has no new/returning data); '
              'segments: ${raw.length > 300 ? raw.substring(0, 300) : raw}',
        );
      }
      if (split == null) {
        final totals = map['totals'];
        final segments = totals is Map ? totals['segments'] : null;
        AppLog.net(
          'Analytics',
          'customer split unavailable: totals keys '
              '${totals is Map ? totals.keys.join(',') : totals.runtimeType}; '
              'segments ${segments is List ? segments.map((s) => s is Map ? s['segment_id'] : s.runtimeType).join('|') : segments.runtimeType}',
        );
      }
      return split;
    } catch (e) {
      AppLog.error('Analytics', 'customer split failed: $e');
      return null;
    }
  }

  /// The five products that earned the most in the window, with thumbnails
  /// backfilled from the products endpoint when the report omits them.
  Future<List<TopProduct>> _fetchTopProducts(
    String after,
    String before,
  ) async {
    try {
      final rows = await repository.getProductsReport(
        after: after,
        before: before,
        orderBy: 'net_revenue',
        perPage: 5,
      );
      final products = TopProduct.listFrom(rows);
      final missing = [
        for (final p in products)
          if (p.imageUrl == null) p.id,
      ];
      if (missing.isEmpty) return products;
      final images = await repository.getProductImages(missing);
      return [for (final p in products) p.withImage(images[p.id])];
    } catch (e) {
      AppLog.error('Analytics', 'top products failed: $e');
      return const [];
    }
  }

  // ── Chart construction (fixed buckets, mirrors product-performance) ─────────

  /// The preceding period's series, for the dashed comparison line.
  ///
  /// Deliberately swallows its own failures: a comparison is context, and
  /// losing it must never cost the user the report they actually asked for.
  Future<(List<FlSpot>?, List<FlSpot>?, RevenueBreakdown?)> _fetchComparison(
    DateWindow window,
    String interval,
    DateTime now,
    String tz,
  ) async {
    final previous = window.previous;
    if (previous == null) return (null, null, null);

    try {
      final start = previous.after!;
      final end = previous.before ?? now;

      final map = await repository.getRevenueStats(
        after: '${_formatDate(start)}T00:00:00$tz',
        before: '${_formatDate(end)}T23:59:59$tz',
        interval: interval,
        perPage: 100,
      );

      final intervals = map['intervals'] as List<dynamic>? ?? const [];

      // Calendar presets bucket by hour-of-day / weekday / day / month, so the
      // previous period's rows fall into the same slots when bucketed against
      // the CURRENT window. Span-driven windows bucket against their own
      // bounds, so those must use the previous window or every point clamps
      // into the first bucket and draws as a flat line at the left edge.
      final preset = window.preset;
      final spanDriven =
          preset == null ||
          preset == DatePreset.lastWeek ||
          preset == DatePreset.lastMonth ||
          preset == DatePreset.lastYear;

      final (revenue, orders, _) = _buildChart(
        spanDriven ? previous : window,
        intervals,
        now,
      );
      final totals = RevenueBreakdown.fromTotals(
        map['totals'] as Map<String, dynamic>?,
      );
      return (revenue, orders, totals);
    } catch (e) {
      AppLog.error('Analytics', 'comparison series failed: $e');
      return (null, null, null);
    }
  }

  /// Range start, range end and analytics interval granularity for a window.
  ///
  /// Presets keep the ranges they have always used and run up to now. A custom
  /// range is the only case with a real end date, and the only one whose
  /// granularity has to be derived rather than chosen by hand.
  (DateTime, DateTime, String) _chartRange(DateWindow window, DateTime now) {
    final midnight = DateTime(now.year, now.month, now.day);
    switch (window.preset) {
      case DatePreset.today:
        return (midnight, now, 'hour');
      case DatePreset.yesterday:
        final yesterday = midnight.subtract(const Duration(days: 1));
        return (yesterday, window.before ?? midnight, 'hour');
      case DatePreset.thisWeek:
        return (midnight.subtract(Duration(days: now.weekday - 1)), now, 'day');
      case DatePreset.thisMonth:
        return (DateTime(now.year, now.month, 1), now, 'day');
      case DatePreset.thisYear:
        return (DateTime(now.year, 1, 1), now, 'month');
      case DatePreset.allTime:
        return (DateTime(now.year - 15, 1, 1), now, 'year');
      // The trailing presets have no hand-laid bucket shape of their own: a
      // rolling week, month or year is derived from its span exactly like a
      // range the user picked.
      case DatePreset.lastWeek:
      case DatePreset.lastMonth:
      case DatePreset.lastYear:
      case null:
        final start = window.after ?? DateTime(now.year - 15, 1, 1);
        final end = window.before ?? now;
        return (start, end, chartIntervalFor(end.difference(start)));
    }
  }

  double _revenueOf(dynamic interval) {
    final sub = (interval as Map)['subtotals'] as Map? ?? const {};
    return double.tryParse(sub['net_revenue']?.toString() ?? '0') ?? 0.0;
  }

  double _ordersOf(dynamic interval) {
    final sub = (interval as Map)['subtotals'] as Map? ?? const {};
    return (int.tryParse(sub['orders_count']?.toString() ?? '0') ?? 0)
        .toDouble();
  }

  DateTime? _intervalDate(dynamic interval) {
    final raw = (interval as Map)['date_start']?.toString() ?? '';
    // Analytics returns "2026-06-09 14:00:00" — make it ISO-parseable.
    return DateTime.tryParse(raw.replaceFirst(' ', 'T'));
  }

  /// Builds revenue spots, order spots, and shared x-axis labels using fixed
  /// buckets so each period renders its full range even when data is sparse.
  (List<FlSpot>, List<FlSpot>, List<String>) _buildChart(
    DateWindow window,
    List<dynamic> intervals,
    DateTime now,
  ) {
    switch (window.preset) {
      // A range the user picked can be any length, so its buckets are derived
      // from the span instead of laid out by hand like the presets below.
      case DatePreset.lastWeek:
      case DatePreset.lastMonth:
      case DatePreset.lastYear:
      case null:
        return buildCustomRangeChart(
          window: window,
          intervals: intervals,
          fallbackEnd: now,
          revenueOf: _revenueOf,
          ordersOf: _ordersOf,
          dateOf: _intervalDate,
        );

      case DatePreset.yesterday:
        // Same shape as today: a single day in three-hour slots.
        final rev = List<double>.filled(8, 0);
        final ord = List<double>.filled(8, 0);
        for (final iv in intervals) {
          final d = _intervalDate(iv);
          if (d == null) continue;
          final b = (d.hour ~/ 3).clamp(0, 7);
          rev[b] += _revenueOf(iv);
          ord[b] += _ordersOf(iv);
        }
        return (
          _spots(rev),
          _spots(ord),
          const ['12am', '3am', '6am', '9am', '12pm', '3pm', '6pm', '9pm'],
        );

      case DatePreset.today:
        // 8 buckets of 3 hours.
        final rev = List<double>.filled(8, 0);
        final ord = List<double>.filled(8, 0);
        for (final iv in intervals) {
          final d = _intervalDate(iv);
          if (d == null) continue;
          final b = (d.hour ~/ 3).clamp(0, 7);
          rev[b] += _revenueOf(iv);
          ord[b] += _ordersOf(iv);
        }
        return (
          _spots(rev),
          _spots(ord),
          const ['12am', '3am', '6am', '9am', '12pm', '3pm', '6pm', '9pm'],
        );

      case DatePreset.thisWeek:
        final rev = List<double>.filled(7, 0);
        final ord = List<double>.filled(7, 0);
        for (final iv in intervals) {
          final d = _intervalDate(iv);
          if (d == null) continue;
          final b = (d.weekday - 1).clamp(0, 6);
          rev[b] += _revenueOf(iv);
          ord[b] += _ordersOf(iv);
        }
        return (
          _spots(rev),
          _spots(ord),
          const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'],
        );

      case DatePreset.thisMonth:
        // 4 week buckets within the month.
        final rev = List<double>.filled(4, 0);
        final ord = List<double>.filled(4, 0);
        for (final iv in intervals) {
          final d = _intervalDate(iv);
          if (d == null) continue;
          final b = ((d.day - 1) ~/ 7).clamp(0, 3);
          rev[b] += _revenueOf(iv);
          ord[b] += _ordersOf(iv);
        }
        return (
          _spots(rev),
          _spots(ord),
          const ['Wk 1', 'Wk 2', 'Wk 3', 'Wk 4'],
        );

      case DatePreset.thisYear:
        final rev = List<double>.filled(12, 0);
        final ord = List<double>.filled(12, 0);
        for (final iv in intervals) {
          final d = _intervalDate(iv);
          if (d == null) continue;
          final b = (d.month - 1).clamp(0, 11);
          rev[b] += _revenueOf(iv);
          ord[b] += _ordersOf(iv);
        }
        return (
          _spots(rev),
          _spots(ord),
          const [
            'Jan',
            'Feb',
            'Mar',
            'Apr',
            'May',
            'Jun',
            'Jul',
            'Aug',
            'Sep',
            'Oct',
            'Nov',
            'Dec',
          ],
        );

      case DatePreset.allTime:
        // Aggregate by year, labels driven by the actual data.
        final revByYear = <int, double>{};
        final ordByYear = <int, double>{};
        for (final iv in intervals) {
          final d = _intervalDate(iv);
          if (d == null) continue;
          revByYear[d.year] = (revByYear[d.year] ?? 0) + _revenueOf(iv);
          ordByYear[d.year] = (ordByYear[d.year] ?? 0) + _ordersOf(iv);
        }
        final years = revByYear.keys.toList()..sort();
        if (years.isEmpty) {
          return (const <FlSpot>[], const <FlSpot>[], const <String>[]);
        }
        final revSpots =
            years
                .asMap()
                .entries
                .map((e) => FlSpot(e.key.toDouble(), revByYear[e.value] ?? 0))
                .toList();
        final ordSpots =
            years
                .asMap()
                .entries
                .map((e) => FlSpot(e.key.toDouble(), ordByYear[e.value] ?? 0))
                .toList();
        final labels = years.map((y) => y.toString()).toList();
        // fl_chart needs maxX > minX — pad a single-point series.
        if (revSpots.length == 1) {
          revSpots.add(FlSpot(1, revSpots.first.y));
          ordSpots.add(FlSpot(1, ordSpots.first.y));
          labels.add('');
        }
        return (revSpots, ordSpots, labels);
    }
  }

  List<FlSpot> _spots(List<double> buckets) =>
      buckets
          .asMap()
          .entries
          .map((e) => FlSpot(e.key.toDouble(), e.value))
          .toList();
}
