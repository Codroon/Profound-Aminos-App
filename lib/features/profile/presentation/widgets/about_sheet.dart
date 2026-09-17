import 'package:flutter/material.dart';

import '../../../../core/theme/app_tokens.dart';
import 'brand_header.dart';

/// What this app is, which build it is, and a way back into the intro tour.
class AboutSheet extends StatelessWidget {
  const AboutSheet({super.key, required this.version, this.onTour});

  /// `1.0.0 (3)` — version and build number, as the stores show them.
  final String version;

  /// Replays the intro tour; hidden when the tour isn't available.
  final VoidCallback? onTour;

  static Future<void> show(
    BuildContext context, {
    required String version,
    VoidCallback? onTour,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      useSafeArea: true,
      builder: (_) => AboutSheet(version: version, onTour: onTour),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Container(
      decoration: BoxDecoration(
        color: t.background,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: t.textSecondary.withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 26),
              const Center(child: BrandLockup(width: 190)),
              const SizedBox(height: 18),
              Text(
                'Version $version',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: t.textSecondary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'The admin app for the Profound Aminos store: today\'s '
                'numbers, orders, shipments, support conversations and '
                'alerts, all on one phone.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14,
                  height: 1.45,
                  color: t.textPrimary,
                ),
              ),
              if (onTour != null) ...[
                const SizedBox(height: 22),
                OutlinedButton.icon(
                  onPressed: () {
                    Navigator.of(context).pop();
                    onTour!();
                  },
                  icon: const Icon(Icons.play_circle_outline_rounded, size: 20),
                  label: const Text('Take the tour again'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: t.primary,
                    side: BorderSide(color: t.primary.withValues(alpha: 0.5)),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    textStyle: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }
}
