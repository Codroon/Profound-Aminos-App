import 'package:woo_management_app/core/utils/app_format.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:woo_management_app/core/theme/app_colors.dart';
import 'package:woo_management_app/widgets/app_reusable_text.dart';
import 'package:woo_management_app/core/domain/date_window.dart';
import 'package:woo_management_app/widgets/date_filter_sheet.dart';
import 'package:woo_management_app/widgets/interactive_line_chart.dart';

/// Orders graph card — same look & behaviour as the product-performance chart,
/// plotting order counts over fixed time buckets for the selected period.
class OrdersChartCard extends StatelessWidget {
  final DateWindow window;

  /// Number of orders within the selected period (big headline figure).
  final int periodOrders;

  /// All-time order count — moved here from the revenue card.
  final int totalOrders;

  final List<FlSpot> chartSpots;
  final List<String> xLabels;

  /// The preceding period, drawn behind as a dashed line. Null while it loads,
  /// when the window has no predecessor, or when that fetch failed.
  final List<FlSpot>? comparisonSpots;
  final String? comparisonLabel;
  final ValueChanged<DateWindow> onWindowChanged;
  final bool isLoading;

  const OrdersChartCard({
    super.key,
    required this.window,
    required this.periodOrders,
    required this.totalOrders,
    required this.chartSpots,
    required this.xLabels,
    this.comparisonSpots,
    this.comparisonLabel,
    required this.onWindowChanged,
    this.isLoading = false,
  });

  /// True when every bucket has zero orders — fixed buckets are never empty.
  bool get _hasNoData =>
      chartSpots.isEmpty || chartSpots.every((s) => s.y == 0);

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.cardDark,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── Header row ────────────────────────────────────────────────────
          Row(
            children: [
              Icon(
                Icons.bar_chart_outlined,
                color: AppColors.primary,
                size: 22,
              ),
              const Gap(8),
              AppReusableText(
                text: 'Orders',
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
              const Spacer(),
              _PeriodDropdown(selected: window, onChanged: onWindowChanged),
            ],
          ),
          const Gap(20),

          // ── Orders count for the period ───────────────────────────────────
          AppReusableText(
            text: 'Orders',
            fontSize: 13,
            color: AppColors.textSecondary,
          ),
          const Gap(4),
          AppReusableText(
            text: periodOrders.toString(),
            fontSize: 38,
            fontWeight: FontWeight.w800,
            color: AppColors.textPrimary,
          ),
          const Gap(20),

          // ── Chart ─────────────────────────────────────────────────────────
          SizedBox(
            height: 140,
            child:
                isLoading
                    ? Center(
                      child: SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: AppColors.primary,
                        ),
                      ),
                    )
                    : _hasNoData
                    ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.bar_chart_rounded,
                            color: AppColors.textSecondary.withValues(
                              alpha: 0.4,
                            ),
                            size: 40,
                          ),
                          const SizedBox(height: 8),
                          AppReusableText(
                            text: 'No orders for this period',
                            color: AppColors.textSecondary,
                            fontSize: 12,
                            textAlignment: TextAlign.center,
                          ),
                        ],
                      ),
                    )
                    : InteractiveLineChart(
                      spots: chartSpots,
                      labels: xLabels,
                      formatValue: (v) => AppFormat.count(v.round()),
                      comparisonSpots: comparisonSpots,
                      comparisonLabel: comparisonLabel,
                    ),
          ),
          const Gap(8),

          // ── X-axis labels (scrollable) ────────────────────────────────────
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children:
                  xLabels.asMap().entries.map((e) {
                    return SizedBox(
                      width: _labelWidth,
                      child: Center(
                        child: AppReusableText(
                          text: e.value,
                          fontSize: 10,
                          color: AppColors.textSecondary,
                          textAlignment: TextAlign.center,
                        ),
                      ),
                    );
                  }).toList(),
            ),
          ),
          const Gap(20),

          // ── Divider ────────────────────────────────────────────────────────
          Divider(color: AppColors.border, height: 1),
          const Gap(16),

          // ── Stats row: Total Orders (all time) ─────────────────────────────
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppReusableText(
                text: 'TOTAL ORDERS',
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color: AppColors.textSecondary,
              ),
              const Gap(4),
              AppReusableText(
                text: AppFormat.count(totalOrders),
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: AppColors.textPrimary,
              ),
            ],
          ),
        ],
      ),
    );
  }

  double get _labelWidth {
    if (xLabels.length <= 7) return 320 / xLabels.length;
    return 44; // scrollable for many labels
  }
}

// ── Period Dropdown ──────────────────────────────────────────────────────────

class _PeriodDropdown extends StatelessWidget {
  final DateWindow selected;
  final ValueChanged<DateWindow> onChanged;

  const _PeriodDropdown({required this.selected, required this.onChanged});

  Future<void> _pick(BuildContext context) async {
    // The app's one date filter, shared with shipping — so "Yesterday" and a
    // custom range are offered here too, and look the same everywhere.
    final picked = await DateFilterSheet.show(context, current: selected);
    if (picked != null) onChanged(picked);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => _pick(context),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: AppColors.backgroundDark,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppReusableText(
              text: selected.label,
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: AppColors.textPrimary,
            ),
            const Gap(4),
            Icon(
              Icons.keyboard_arrow_down_rounded,
              color: AppColors.textSecondary,
              size: 18,
            ),
          ],
        ),
      ),
    );
  }
}
