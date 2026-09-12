import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

/// A chart reduced to its shape: no axes, no labels, no dots, no touch.
///
/// It answers one question at a glance — is today rising or falling — inside a
/// tile that has no room for a real chart. Anything more (values, buckets,
/// comparison) belongs on the screen the tile opens, which is a tap away.
class Sparkline extends StatelessWidget {
  const Sparkline({
    super.key,
    required this.spots,
    required this.color,
    this.height = 34,
  });

  final List<FlSpot> spots;
  final Color color;
  final double height;

  /// A flat line carries no information and reads as a rule someone forgot to
  /// remove, so an all-zero series draws nothing at all.
  bool get _hasShape =>
      spots.length > 1 && spots.any((s) => s.y > 0);

  @override
  Widget build(BuildContext context) {
    if (!_hasShape) return SizedBox(height: height);

    final maxY = spots.map((s) => s.y).reduce((a, b) => a > b ? a : b);

    return SizedBox(
      height: height,
      child: IgnorePointer(
        child: LineChart(
          LineChartData(
            gridData: const FlGridData(show: false),
            borderData: FlBorderData(show: false),
            titlesData: const FlTitlesData(show: false),
            lineTouchData: const LineTouchData(enabled: false),
            clipData: const FlClipData.all(),
            minX: 0,
            maxX: (spots.length - 1).toDouble(),
            minY: 0,
            // Headroom so the peak doesn't sit flush against the top edge.
            maxY: maxY <= 0 ? 1 : maxY * 1.15,
            lineBarsData: [
              LineChartBarData(
                spots: spots,
                isCurved: true,
                curveSmoothness: 0.35,
                color: color,
                barWidth: 2,
                isStrokeCapRound: true,
                dotData: const FlDotData(show: false),
                belowBarData: BarAreaData(
                  show: true,
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      color.withValues(alpha: 0.28),
                      color.withValues(alpha: 0.0),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
