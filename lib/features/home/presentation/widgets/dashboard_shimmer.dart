import 'package:flutter/material.dart';
import 'package:shimmer/shimmer.dart';

import '../../../../core/theme/app_tokens.dart';

/// First-load skeleton, shaped like the dashboard that replaces it: header,
/// revenue hero, a pair of metric tiles, shipping, support, recent orders.
///
/// Matching the real layout means nothing jumps when the data lands. The
/// previous version drew an avatar row and a four-tile strip that the
/// dashboard doesn't have.
class DashboardShimmer extends StatelessWidget {
  const DashboardShimmer({super.key});

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final base = Color.alphaBlend(
      t.textSecondary.withValues(alpha: 0.10),
      t.surface,
    );
    final highlight = Color.alphaBlend(
      t.textSecondary.withValues(alpha: 0.03),
      t.surface,
    );

    Widget tile(double height) => Container(
          height: height,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
          ),
        );
    Widget line(double width, double height) => Container(
          width: width,
          height: height,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(height / 2),
          ),
        );

    return Shimmer.fromColors(
      baseColor: base,
      highlightColor: highlight,
      child: SingleChildScrollView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            line(150, 26),
            const SizedBox(height: 8),
            line(190, 12),
            const SizedBox(height: 20),
            tile(140),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(child: tile(96)),
                const SizedBox(width: 12),
                Expanded(child: tile(96)),
              ],
            ),
            const SizedBox(height: 12),
            tile(124),
            const SizedBox(height: 12),
            tile(88),
            const SizedBox(height: 12),
            tile(260),
          ],
        ),
      ),
    );
  }
}
