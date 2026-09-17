import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:woo_management_app/core/theme/app_colors.dart';
import 'package:woo_management_app/core/theme/app_theme.dart';

/// Moving the colours into [AppPalette] had to change nothing on screen. These
/// pin every mode-dependent `AppColors` getter to the literal value it returned
/// before the refactor, so a palette edit can only change the look on purpose.
void main() {
  void inMode(ThemeMode mode) => ThemeManager.themeModeNotifier.value = mode;

  tearDown(() => inMode(ThemeMode.dark));

  test('dark mode returns the pre-refactor values', () {
    inMode(ThemeMode.dark);
    expect(AppColors.primary, const Color(0xFF6C4CF1));
    expect(AppColors.planeTrail, const Color(0xFF6C4CF1));
    for (final c in [
      AppColors.backgroundDark,
      AppColors.backgroundLight,
      AppColors.black28,
    ]) {
      expect(c, const Color(0xFF0F1220));
    }
    for (final c in [
      AppColors.cardDark,
      AppColors.surfaceDark,
      AppColors.surfaceLight,
    ]) {
      expect(c, const Color(0xFF15182B));
    }
    expect(AppColors.textPrimary, const Color(0xFFEAF0FF));
    expect(AppColors.textPrimaryLight, const Color(0xFFEAF0FF));
    for (final c in [
      AppColors.textSecondary,
      AppColors.textSecondaryLight,
      AppColors.greyB3,
      AppColors.iconColor,
    ]) {
      expect(c, const Color(0xFF98A0B8));
    }
    expect(AppColors.whiteE4, const Color(0xFFE3E3E4));
    expect(AppColors.greyA9, const Color(0xFF9F9FA9));
    expect(AppColors.border, const Color(0xFF2D3748));
    expect(AppColors.borderLight, const Color(0xFF2D3748));
    const gradient = [Color(0xFF6C4CF1), Color(0xFF8E6BFF)];
    expect(AppColors.primaryGradient, gradient);
    expect(AppColors.secondaryGradient, gradient);
    expect(AppColors.backgroundGradient, const [
      Color(0xFF0F1220),
      Color(0xFF0F1220),
    ]);
  });

  test('light mode returns the pre-refactor values', () {
    inMode(ThemeMode.light);
    expect(AppColors.primary, const Color(0xFF6C3BFF));
    expect(AppColors.planeTrail, const Color(0xFF6C3BFF));
    for (final c in [
      AppColors.backgroundDark,
      AppColors.backgroundLight,
      AppColors.black28,
    ]) {
      expect(c, const Color(0xFFF7F8FA));
    }
    for (final c in [
      AppColors.cardDark,
      AppColors.surfaceDark,
      AppColors.surfaceLight,
    ]) {
      expect(c, const Color(0xFFFFFFFF));
    }
    expect(AppColors.textPrimary, const Color(0xFF1F2937));
    expect(AppColors.textPrimaryLight, const Color(0xFF1F2937));
    expect(AppColors.whiteE4, const Color(0xFF1F2937));
    for (final c in [
      AppColors.textSecondary,
      AppColors.textSecondaryLight,
      AppColors.greyB3,
      AppColors.iconColor,
      AppColors.greyA9,
    ]) {
      expect(c, const Color(0xFF6B7280));
    }
    expect(AppColors.border, const Color(0xFFD1D5DB));
    expect(AppColors.borderLight, const Color(0xFFE2E8F0));
    const gradient = [Color(0xFF6C3BFF), Color(0xFF6C3BFF)];
    expect(AppColors.primaryGradient, gradient);
    expect(AppColors.secondaryGradient, gradient);
    expect(AppColors.backgroundGradient, const [
      Color(0xFFF7F8FA),
      Color(0xFFF7F8FA),
    ]);
  });

  test('brightness-independent colours are identical in both modes', () {
    for (final mode in [ThemeMode.dark, ThemeMode.light]) {
      inMode(mode);
      expect(AppColors.secondary, const Color(0xFFED5A4C));
      expect(AppColors.success, const Color(0xFF009440));
      expect(AppColors.error, const Color(0xFFE53E3E));
      expect(AppColors.warning, const Color(0xFFF1E92B));
      expect(AppColors.info, const Color(0xFF6294E6));
      expect(AppColors.inputField, const Color(0xFF2D2D3D));
    }
  });

  test(
    'each theme is built from its own palette, whatever the current mode',
    () {
      inMode(ThemeMode.dark);
      expect(
        AppTheme.lightTheme.scaffoldBackgroundColor,
        const Color(0xFFF7F8FA),
        reason: 'before the refactor this came out dark while the app was dark',
      );
      expect(AppTheme.lightTheme.colorScheme.surface, const Color(0xFFFFFFFF));
      expect(AppTheme.lightTheme.colorScheme.primary, const Color(0xFF6C3BFF));

      inMode(ThemeMode.light);
      expect(
        AppTheme.darkTheme.scaffoldBackgroundColor,
        const Color(0xFF0F1220),
      );
      expect(AppTheme.darkTheme.cardTheme.color, const Color(0xFF15182B));
      expect(AppTheme.darkTheme.colorScheme.primary, const Color(0xFF6C4CF1));
    },
  );

  test('both themes carry the tokens extension for their own palette', () {
    expect(
      AppTheme.darkTheme.extension<AppTokens>()!.background,
      const Color(0xFF0F1220),
    );
    expect(
      AppTheme.lightTheme.extension<AppTokens>()!.background,
      const Color(0xFFF7F8FA),
    );
  });

  test('tokens interpolate cleanly between the palettes', () {
    final mid = AppTokens.dark.lerp(AppTokens.light, 0.5);
    expect(
      mid.background,
      Color.lerp(const Color(0xFF0F1220), const Color(0xFFF7F8FA), 0.5),
    );
    expect(
      AppTokens.dark.lerp(AppTokens.light, 0).primary,
      AppTokens.dark.primary,
    );
    expect(
      AppTokens.dark.lerp(AppTokens.light, 1).primary,
      AppTokens.light.primary,
    );
  });

  testWidgets(
    'context.tokens follows the theme in scope, including overrides',
    (tester) async {
      late AppTokens outer;
      late AppTokens inner;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Builder(
            builder: (context) {
              outer = context.tokens;
              return Theme(
                data: AppTheme.darkTheme,
                child: Builder(
                  builder: (context) {
                    inner = context.tokens;
                    return const SizedBox();
                  },
                ),
              );
            },
          ),
        ),
      );
      expect(outer.surface, const Color(0xFFFFFFFF));
      expect(
        inner.surface,
        const Color(0xFF15182B),
        reason: 'a forced-dark subtree must get dark tokens on a light app',
      );
    },
  );
}
