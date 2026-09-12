import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../core/theme/app_tokens.dart';

/// The app's line chart: one implementation, and one you can read values off.
///
/// The three chart cards (revenue, orders, products) each carried a private
/// copy of the same configuration, none of which set `lineTouchData`. That left
/// fl_chart's default tooltip — a bare "1234.0" with no currency, no thousands
/// separator and no idea which bucket it belonged to — which is why the charts
/// read as decoration rather than as something to interrogate.
///
/// Touch anywhere on the plot and the nearest bucket is marked with a dashed
/// rule and a ringed dot, and its value is shown formatted above its own label.
class InteractiveLineChart extends StatelessWidget {
  const InteractiveLineChart({
    super.key,
    required this.spots,
    required this.labels,
    required this.formatValue,
  });

  final List<FlSpot> spots;

  /// One per spot; the x-axis captions drawn beneath the chart. The tooltip
  /// repeats the relevant one, so a scrubbing thumb never has to be lifted to
  /// see which bucket is being read.
  final List<String> labels;

  final String Function(double) formatValue;

  String _labelAt(int index) =>
      index >= 0 && index < labels.length ? labels[index] : '';

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;

    final maxY = spots.isEmpty
        ? 1.0
        : spots.map((s) => s.y).reduce((a, b) => a > b ? a : b);
    final effectiveMax = maxY < 1 ? 1.0 : maxY * 1.2;

    return LineChart(
      LineChartData(
        gridData: const FlGridData(show: false),
        borderData: FlBorderData(show: false),
        clipData: const FlClipData.all(),
        minX: 0,
        maxX: (spots.length - 1).toDouble(),
        minY: 0,
        maxY: effectiveMax,
        titlesData: const FlTitlesData(
          leftTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
          topTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
          bottomTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
        ),
        lineTouchData: LineTouchData(
          enabled: true,
          handleBuiltInTouches: true,
          // Generous, because these charts are short: a thumb lands nowhere
          // near the line itself, and requiring precision would make the
          // feature feel broken rather than absent.
          touchSpotThreshold: 40,
          getTouchedSpotIndicator: (barData, indexes) => indexes
              .map(
                (_) => TouchedSpotIndicatorData(
                  FlLine(
                    color: t.primary.withValues(alpha: 0.55),
                    strokeWidth: 1.5,
                    dashArray: const [4, 3],
                  ),
                  FlDotData(
                    show: true,
                    getDotPainter: (spot, percent, bar, index) =>
                        FlDotCirclePainter(
                      radius: 5,
                      color: t.surface,
                      strokeWidth: 2.5,
                      strokeColor: t.primary,
                    ),
                  ),
                ),
              )
              .toList(),
          touchTooltipData: LineTouchTooltipData(
            // Tinted like the dashboard's hero tile rather than fl_chart's
            // default slab of grey.
            getTooltipColor: (_) => Color.alphaBlend(
              t.primary.withValues(alpha: 0.22),
              t.surface,
            ),
            tooltipBorder: BorderSide(
              color: t.primary.withValues(alpha: 0.45),
            ),
            tooltipPadding:
                const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            fitInsideHorizontally: true,
            fitInsideVertically: true,
            getTooltipItems: (touched) => touched.map((spot) {
              final label = _labelAt(spot.spotIndex);
              return LineTooltipItem(
                formatValue(spot.y),
                TextStyle(
                  color: t.textPrimary,
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
                children: label.isEmpty
                    ? null
                    : [
                        TextSpan(
                          text: '\n$label',
                          style: TextStyle(
                            color: t.textSecondary,
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                textAlign: TextAlign.center,
              );
            }).toList(),
          ),
        ),
        lineBarsData: [
          LineChartBarData(
            spots: spots,
            isCurved: true,
            curveSmoothness: 0.35,
            color: t.primary,
            barWidth: 2.5,
            isStrokeCapRound: true,
            dotData: FlDotData(
              show: true,
              getDotPainter: (spot, percent, bar, index) {
                // Only the peak carries a dot when nothing is being touched —
                // the eye goes to the best hour of the day without being told.
                final peak = spots.map((s) => s.y).reduce((a, b) => a > b ? a : b);
                if (spot.y == peak) {
                  return FlDotCirclePainter(
                    radius: 4,
                    color: Colors.white,
                    strokeWidth: 2,
                    strokeColor: t.primary,
                  );
                }
                return FlDotCirclePainter(
                  radius: 0,
                  color: Colors.transparent,
                );
              },
            ),
            belowBarData: BarAreaData(
              show: true,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  t.primary.withValues(alpha: 0.35),
                  t.primary.withValues(alpha: 0.0),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
