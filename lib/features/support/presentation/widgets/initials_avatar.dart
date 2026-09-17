import 'package:flutter/material.dart';

import '../../../../core/theme/app_tokens.dart';

/// A circle of initials, tinted from the name so the same customer always
/// gets the same colour and a list of twenty tickets doesn't read as twenty
/// identical grey dots.
///
/// Optionally carries a small dot on its corner — the inbox uses it for
/// "the customer spoke last", the one thing an agent scanning the list needs
/// to see before anything else.
class InitialsAvatar extends StatelessWidget {
  const InitialsAvatar({
    super.key,
    required this.initials,
    required this.seed,
    this.size = 44,
    this.showDot = false,
  });

  final String initials;

  /// Whatever identifies the person; only its hash is used.
  final String seed;
  final double size;
  final bool showDot;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final hue = (seed.hashCode % 360).toDouble();
    // Muted in dark mode, pastel in light: the tint should identify, not shout.
    final bg =
        dark
            ? HSLColor.fromAHSL(1, hue, 0.38, 0.30).toColor()
            : HSLColor.fromAHSL(1, hue, 0.55, 0.88).toColor();
    final fg =
        dark
            ? HSLColor.fromAHSL(1, hue, 0.60, 0.84).toColor()
            : HSLColor.fromAHSL(1, hue, 0.50, 0.30).toColor();

    final circle = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
      child: Text(
        initials,
        style: TextStyle(
          color: fg,
          fontSize: size * 0.36,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.3,
        ),
      ),
    );

    if (!showDot) return circle;

    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          circle,
          Positioned(
            right: -1,
            bottom: -1,
            child: Container(
              width: size * 0.3,
              height: size * 0.3,
              decoration: BoxDecoration(
                color: t.primary,
                shape: BoxShape.circle,
                border: Border.all(color: t.surface, width: 2),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
