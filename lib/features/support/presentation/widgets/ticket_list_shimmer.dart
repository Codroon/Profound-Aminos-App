import 'package:flutter/material.dart';
import 'package:shimmer/shimmer.dart';

import '../../../../core/theme/app_tokens.dart';
import 'ticket_tile.dart';

/// Placeholder rows shaped like [TicketTile], so the list doesn't jump when
/// the real ones arrive.
class TicketListShimmer extends StatelessWidget {
  const TicketListShimmer({super.key, this.rows = 6});

  final int rows;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final base = dark ? t.surface : const Color(0xFFE9EBEF);
    final highlight =
        dark
            ? Color.alphaBlend(t.border.withValues(alpha: 0.35), t.surface)
            : Colors.white;

    Widget bar(double width, {double height = 12}) => Container(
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
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        physics: const NeverScrollableScrollPhysics(),
        itemCount: rows,
        separatorBuilder: (_, __) => const SizedBox(height: 10),
        itemBuilder:
            (_, __) => Container(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(TicketTile.radius),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            bar(140, height: 14),
                            const Spacer(),
                            bar(28, height: 10),
                          ],
                        ),
                        const SizedBox(height: 8),
                        bar(200),
                        const SizedBox(height: 8),
                        bar(double.infinity),
                        const SizedBox(height: 6),
                        bar(160),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            bar(64, height: 20),
                            const SizedBox(width: 8),
                            bar(56, height: 14),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
      ),
    );
  }
}
