import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../../core/theme/app_tokens.dart';

/// The surface every dashboard tile sits on.
///
/// Colours come from `context.tokens`, so a tile follows the theme on its own
/// and renders correctly inside a themed subtree.
///
/// One tile per screen may be [hero]: it carries a wash of the brand violet.
/// That is the dashboard's single spend of colour; every other tile stays
/// quiet so the hero reads as the thing to look at first.
class DashboardTile extends StatelessWidget {
  const DashboardTile({
    super.key,
    required this.child,
    this.onTap,
    this.hero = false,
    this.padding = const EdgeInsets.all(16),
    this.semanticLabel,
  });

  final Widget child;
  final VoidCallback? onTap;
  final bool hero;
  final EdgeInsets padding;

  /// Read by screen readers in place of the tile's text when it is tappable.
  final String? semanticLabel;

  static const double radius = 20;

  /// The tile surface on its own, for cards that manage their own layout and
  /// taps but should still look like part of the same set.
  static BoxDecoration decorationFor(
    BuildContext context, {
    bool hero = false,
  }) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return BoxDecoration(
      color: t.surface,
      borderRadius: BorderRadius.circular(radius),
      // A hairline edge. Light mode needs it most — white cards on a near-white
      // page were barely distinguishable — and in dark mode it separates the
      // surface from a background only a few shades darker.
      border: Border.all(
        color: t.border.withValues(alpha: dark ? 0.55 : 0.75),
        width: 1,
      ),
      gradient:
          hero
              ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  // Light mode needs a heavier hand than dark: the same wash that
                  // reads as a clear violet cast over a near-black surface all but
                  // vanishes over white, leaving the hero looking like every
                  // other tile.
                  Color.alphaBlend(
                    t.primary.withValues(alpha: dark ? 0.24 : 0.18),
                    t.surface,
                  ),
                  t.surface,
                ],
              )
              : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final decoration = decorationFor(context, hero: hero);
    final content = Padding(padding: padding, child: child);

    if (onTap == null) {
      return DecoratedBox(decoration: decoration, child: content);
    }

    return Semantics(
      button: true,
      label: semanticLabel,
      child: DecoratedBox(
        decoration: decoration,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(radius),
            onTap: () {
              HapticFeedback.selectionClick();
              onTap!();
            },
            child: content,
          ),
        ),
      ),
    );
  }
}
