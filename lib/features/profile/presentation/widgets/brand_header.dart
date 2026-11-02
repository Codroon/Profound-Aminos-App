import 'package:flutter/material.dart';

import '../../../../core/theme/app_tokens.dart';

/// The brand lockup, picked for the theme: the coloured mark with dark
/// lettering on light grounds, with white lettering on dark ones.
class BrandLockup extends StatelessWidget {
  const BrandLockup({super.key, this.width = 150});

  final double width;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Image.asset(
      dark
          ? 'assets/branding/lockup_dark.png'
          : 'assets/branding/lockup_light.png',
      width: width,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
      semanticLabel: 'Profound Aminos',
    );
  }
}

/// Just the cube, for small placements (a settings header, a splash).
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 56});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      'assets/branding/mark.png',
      width: size,
      height: size,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
      semanticLabel: 'Profound Aminos',
    );
  }
}

/// Settings' opening block: the brand, who is signed in, and where.
///
/// Replaces an avatar-with-initial over a gradient and a row of lifetime
/// figures that belonged on the dashboard, not here.
class BrandHeader extends StatelessWidget {
  const BrandHeader({
    super.key,
    required this.email,
    this.name,
    this.storeHost,
  });

  /// The signed-in person, shown above their address.
  final String? name;
  final String? email;

  /// The store's domain, e.g. `profoundaminos.com`.
  final String? storeHost;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: t.border.withValues(alpha: dark ? 0.55 : 0.75),
        ),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.alphaBlend(
              t.primary.withValues(alpha: dark ? 0.22 : 0.14),
              t.surface,
            ),
            t.surface,
          ],
        ),
      ),
      child: Column(
        children: [
          const BrandLockup(width: 140),
          const SizedBox(height: 14),
          if (name != null && name!.isNotEmpty) ...[
            Text(
              name!,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: t.textPrimary,
                letterSpacing: -0.2,
              ),
            ),
            const SizedBox(height: 2),
          ],
          Text(
            email ?? 'Signed in',
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w500,
              color: name == null ? t.textPrimary : t.textSecondary,
            ),
          ),
          if (storeHost != null) ...[
            const SizedBox(height: 3),
            Text(
              'Managing $storeHost',
              style: TextStyle(fontSize: 12.5, color: t.textSecondary),
            ),
          ],
        ],
      ),
    );
  }
}
