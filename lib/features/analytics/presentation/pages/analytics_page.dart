import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:woo_management_app/features/analytics/presentation/widgets/revenue_chart_card.dart';
import 'package:woo_management_app/features/analytics/presentation/widgets/revenue_metrics_cards.dart';
import 'package:woo_management_app/features/analytics/presentation/widgets/revenue_performance_shimmer.dart';
import 'package:woo_management_app/widgets/shared_appbar.dart';
import '../../bloc/analytics_bloc.dart';
import '../../bloc/analytics_event.dart';
import '../../bloc/analytics_state.dart';
import 'package:woo_management_app/core/domain/date_window.dart';
import 'package:woo_management_app/widgets/auto_refresh.dart';

class AnalyticsPage extends StatefulWidget {
  /// Window the chart opens on. The dashboard's revenue tile opens it on
  /// today; otherwise it defaults to this week.
  final DateWindow initialWindow;

  const AnalyticsPage({
    super.key,
    this.initialWindow = const DateWindow.of(DatePreset.thisWeek),
  });

  @override
  State<AnalyticsPage> createState() => _AnalyticsPageState();
}

class _AnalyticsPageState extends State<AnalyticsPage> {
  late DateWindow _window = widget.initialWindow;

  @override
  void initState() {
    super.initState();
    // FIX Bug 3: Only dispatch FetchAnalytics here.
    // FetchRevenueReport is now triggered automatically at the end of
    // _onFetchAnalytics in the bloc, so we don't race against the state.
    context.read<AnalyticsBloc>().add(
      FetchAnalytics(0, initialWindow: widget.initialWindow),
    );
  }

  void _onWindowChanged(DateWindow w) {
    setState(() => _window = w);
    context.read<AnalyticsBloc>().add(FetchRevenueReport(w));
  }

  /// The automatic refresh: the chart for the current window, replaced in
  /// place once the new one is in.
  Future<void> _autoRefresh() async {
    final bloc = context.read<AnalyticsBloc>();
    final s = bloc.state;
    if (s is! AnalyticsLoaded || s.isRevenueLoading) return;
    bloc.add(FetchRevenueReport(_window, silent: true));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const SharedAppbar(title: 'Revenue Performance'),
      body: AutoRefresh(
        tag: 'Revenue',
        onRefresh: _autoRefresh,
        child: BlocBuilder<AnalyticsBloc, AnalyticsState>(
          builder: (context, state) {
            // Full shimmer on very first load only
            if (state is AnalyticsInitial) {
              return const RevenuePerformanceShimmer();
            }

            // Full shimmer only when NOT a revenue-only refresh
            if (state is AnalyticsLoading && !state.isRevenueOnly) {
              return const RevenuePerformanceShimmer();
            }

            if (state is AnalyticsError && state.tabIndex == null) {
              return Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(
                      Icons.error_outline,
                      color: Colors.red,
                      size: 48,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      state.message,
                      style: const TextStyle(color: Colors.red),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton(
                      onPressed: () {
                        context.read<AnalyticsBloc>().add(
                          const FetchAnalytics(0),
                        );
                      },
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              );
            }

            if (state is AnalyticsLoaded) {
              // FIX Bug 1: read isRevenueLoading directly from state —
              // no context.watch conflict, no stale value
              final isLoadingRevenue = state.isRevenueLoading;

              // FIX Bug 5: use netSales consistently as the displayed revenue
              final revenue = state.revenueReport?.netSales ?? 0.0;
              final chartSpots = state.reportChartSpots ?? [];
              final xLabels = state.reportXLabels ?? [];

              // Keep local _period in sync with what the bloc last resolved
              // (handles the case where bloc triggers the initial period fetch)
              final displayWindow = state.selectedWindow ?? _window;

              return RefreshIndicator(
                onRefresh: () async {
                  context.read<AnalyticsBloc>().add(
                    FetchRevenueReport(_window),
                  );
                },
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  physics: const AlwaysScrollableScrollPhysics(),
                  child: Column(
                    children: [
                      RevenueChartCard(
                        window: displayWindow,
                        revenue: revenue,
                        chartSpots: chartSpots,
                        xLabels: xLabels,
                        comparisonSpots: state.reportComparisonSpots,
                        comparisonLabel: displayWindow.previous?.label,
                        onWindowChanged: _onWindowChanged,
                        isLoadingRevenue: isLoadingRevenue,
                      ),
                      const SizedBox(height: 14),
                      RevenueMetricsSection(
                        metrics: state.reportMetrics,
                        loading: isLoadingRevenue,
                        comparisonLabel: displayWindow.previous?.label,
                      ),
                      const SizedBox(height: 24),
                    ],
                  ),
                ),
              );
            }

            return const RevenuePerformanceShimmer();
          },
        ),
      ),
    );
  }
}
