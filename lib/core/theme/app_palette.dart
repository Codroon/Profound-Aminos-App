import 'package:flutter/material.dart';

/// The complete colour set for one brightness.
///
/// Before this existed, the light and dark values were private constants inside
/// AppColors, picked one getter at a time at runtime — so there was no single
/// place to see, or change, what "light mode" actually is. These two palettes
/// are that place.
///
/// The values are exactly the ones AppColors has always returned. Introducing
/// this class changes nothing on screen; it gives the upcoming visual work one
/// table to edit instead of forty getters.
@immutable
class AppPalette {
  const AppPalette._({
    required this.brightness,
    required this.primary,
    required this.primaryGradient,
    required this.background,
    required this.surface,
    required this.textPrimary,
    required this.textSecondary,
    required this.textEmphasis,
    required this.textMuted,
    required this.border,
    required this.borderSubtle,
  });

  final Brightness brightness;

  /// Brand violet. Deliberately a touch bluer in light mode.
  final Color primary;
  final List<Color> primaryGradient;

  /// Page background.
  final Color background;

  /// Cards, sheets and bars.
  final Color surface;

  final Color textPrimary;

  /// Secondary text, captions and icons.
  final Color textSecondary;

  /// Near-white emphasis text in dark mode (legacy `AppColors.whiteE4`).
  final Color textEmphasis;

  /// Muted grey text (legacy `AppColors.greyA9`).
  final Color textMuted;

  final Color border;

  /// Softer divider; differs from [border] only in light mode
  /// (legacy `AppColors.borderLight`).
  final Color borderSubtle;

  bool get isDark => brightness == Brightness.dark;

  // Colours that are the same in both themes.
  static const Color secondary = Color(0xFFED5A4C);
  static const Color success = Color(0xFF009440);
  static const Color error = Color(0xFFE53E3E);
  static const Color warning = Color(0xFFF1E92B);
  static const Color info = Color(0xFF6294E6);

  static const AppPalette dark = AppPalette._(
    brightness: Brightness.dark,
    primary: Color(0xFF6C4CF1),
    primaryGradient: [Color(0xFF6C4CF1), Color(0xFF8E6BFF)],
    background: Color(0xFF0F1220),
    surface: Color(0xFF15182B),
    textPrimary: Color(0xFFEAF0FF),
    textSecondary: Color(0xFF98A0B8),
    textEmphasis: Color(0xFFE3E3E4),
    textMuted: Color(0xFF9F9FA9),
    border: Color(0xFF2D3748),
    borderSubtle: Color(0xFF2D3748),
  );

  static const AppPalette light = AppPalette._(
    brightness: Brightness.light,
    primary: Color(0xFF6C3BFF),
    primaryGradient: [Color(0xFF6C3BFF), Color(0xFF6C3BFF)],
    background: Color(0xFFF7F8FA),
    surface: Color(0xFFFFFFFF),
    textPrimary: Color(0xFF1F2937),
    textSecondary: Color(0xFF6B7280),
    textEmphasis: Color(0xFF1F2937),
    textMuted: Color(0xFF6B7280),
    border: Color(0xFFD1D5DB),
    borderSubtle: Color(0xFFE2E8F0),
  );

  static AppPalette of(Brightness brightness) =>
      brightness == Brightness.dark ? dark : light;
}
