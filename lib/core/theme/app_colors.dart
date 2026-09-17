import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_palette.dart';

export 'app_palette.dart';
export 'app_tokens.dart';

class ThemeManager {
  static final ValueNotifier<ThemeMode> themeModeNotifier = ValueNotifier(
    ThemeMode.dark,
  );

  static bool get isDarkMode => themeModeNotifier.value == ThemeMode.dark;

  static Future<void> initialize() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final isDark =
          prefs.getBool('isDarkMode') ?? true; // Default to dark mode
      themeModeNotifier.value = isDark ? ThemeMode.dark : ThemeMode.light;
    } catch (e) {
      debugPrint('[ThemeManager] Init failed: $e');
    }
  }

  static Future<void> toggleTheme() async {
    final newMode = isDarkMode ? ThemeMode.light : ThemeMode.dark;
    themeModeNotifier.value = newMode;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('isDarkMode', newMode == ThemeMode.dark);
    } catch (e) {
      debugPrint('[ThemeManager] Toggle failed: $e');
    }
  }
}

/// Colour getters for the existing screens.
///
/// Every mode-dependent getter now reads from [AppPalette], so the light and
/// dark values live in one table rather than being chosen getter by getter.
/// Each returns exactly what it returned before — several legacy names are
/// aliases of the same palette entry, and are kept so no call site changes.
///
/// New UI should prefer `context.tokens` (see app_tokens.dart), which resolves
/// through the theme instead of a global.
class AppColors {
  static AppPalette get _p =>
      ThemeManager.isDarkMode ? AppPalette.dark : AppPalette.light;

  // Primary Colors
  static Color get primary => _p.primary;
  static Color get primaryLight => const Color(0xFF8D79F6);
  static Color get primaryDark => const Color(0xFF3B1ABB);

  // Secondary Colors
  static Color get secondary => AppPalette.secondary;
  static Color get secondaryLight => const Color(0xFFFF9E68);
  static Color get secondaryDark => const Color(0xFFC43A00);
  static Color get amber300 => const Color(0xFFFFD230);

  // Background Colors (Dynamic). The "Dark"/"Light" suffixes are historical —
  // each of these follows the current mode.
  static Color get backgroundDark => _p.background;
  static Color get cardDark => _p.surface;
  static Color get backgroundLight => _p.background;
  static Color get surfaceDark => _p.surface;
  static Color get surfaceLight => _p.surface;
  static Color get greyB3 => _p.textSecondary;

  // Input Field Background
  static Color get inputField => const Color(0xFF2D2D3D);

  // Game/Theme Accent Colors
  static Color get multiplierGreen => const Color(0xFF009440);
  static Color get chartRed => const Color(0xFFEB4E4E);
  static Color get planeTrail => primary;
  static Color get gridLine => const Color(0xff5a5384);

  // Status Colors
  static Color get success => AppPalette.success;
  static Color get error => AppPalette.error;
  static Color get warning => AppPalette.warning;
  static Color get info => AppPalette.info;

  // Text Colors (Dynamic)
  static Color get textPrimary => _p.textPrimary;
  static Color get textSecondary => _p.textSecondary;
  static Color get whiteE4 => _p.textEmphasis;

  static Color get greyD9 => const Color(0xFFD9D9D9);
  static Color get greyA9 => _p.textMuted;
  static Color get textDisabled => const Color(0xFF53565B);
  static Color get textPrimaryLight => _p.textPrimary;
  static Color get textSecondaryLight => _p.textSecondary;
  static Color get iconColor => _p.textSecondary;
  static Color get grey9B => const Color(0xFF9B9B9B);
  static Color get black28 => _p.background;

  // Border Colors
  static Color get border => _p.border;
  static Color get borderLight => _p.borderSubtle;

  // Gradient Colors
  static List<Color> get primaryGradient => _p.primaryGradient;
  static List<Color> get secondaryGradient => _p.primaryGradient;
  static List<Color> get backgroundGradient => [_p.background, _p.background];

  // Chart Colors
  static const List<Color> chartColors = [
    Color(0xFF4299E1),
    Color(0xFF48BB78),
    Color(0xFFF6AD55),
    Color(0xFFED64A6),
    Color(0xFF9F7AEA),
  ];
}
