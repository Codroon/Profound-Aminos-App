import 'package:flutter/material.dart';

/// A number that moves when it changes.
///
/// On first build it counts up from [from] — the dashboard passes 0 for its
/// load moment, or null to appear instantly once the intro has played. After
/// that, any change animates from the value currently on screen to the new one,
/// so a refresh shows a figure moving instead of silently swapping.
///
/// Digits use tabular figures so the number doesn't jitter sideways while it
/// counts, and the animation is skipped when the OS asks for reduced motion.
class AnimatedCount extends StatelessWidget {
  const AnimatedCount({
    super.key,
    required this.value,
    required this.format,
    this.from,
    this.style,
    this.duration = const Duration(milliseconds: 900),
  });

  final num value;
  final String Function(num value) format;

  /// Starting value for the very first build only. Later changes always start
  /// from whatever is currently displayed.
  final num? from;

  final TextStyle? style;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final style = (this.style ?? DefaultTextStyle.of(context).style)
        .copyWith(fontFeatures: const [FontFeature.tabularFigures()]);

    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      return Text(format(value), style: style);
    }

    // TweenAnimationBuilder only reads `begin` on the first build; when `end`
    // changes it animates from the current value, which is exactly the
    // "count up once, then glide between updates" behaviour wanted here.
    return TweenAnimationBuilder<double>(
      tween: Tween(
        begin: (from ?? value).toDouble(),
        end: value.toDouble(),
      ),
      duration: duration,
      curve: Curves.easeOutCubic,
      builder: (context, v, _) => Text(format(v), style: style),
    );
  }
}
