import 'package:flutter/material.dart';

import 'app_palette.dart';

/// Brand colour tokens, carried on [ThemeData] as a theme extension.
///
/// New UI should read colours through `context.tokens` rather than the static
/// `AppColors` getters, for three reasons:
///
///  * A token lookup goes through `Theme.of`, so the widget registers a
///    dependency and rebuilds by itself when the theme changes. `AppColors`
///    reads a global, which only works because the whole tree happens to be
///    rebuilt on a theme switch (see the note on `MaterialApp.key` in app.dart).
///  * It resolves correctly inside a subtree that overrides the theme — a
///    forced-dark hero card on a light dashboard, for instance. A global
///    getter can only ever answer for the app-wide mode.
///  * Values interpolate through [lerp], so theme changes can be animated
///    without every widget flickering between palettes.
///
/// `AppColors` stays in place for the existing screens; nothing needs migrating
/// in one go.
@immutable
class AppTokens extends ThemeExtension<AppTokens> {
  const AppTokens({
    required this.primary,
    required this.background,
    required this.surface,
    required this.textPrimary,
    required this.textSecondary,
    required this.border,
    required this.success,
    required this.error,
    required this.warning,
    required this.info,
  });

  factory AppTokens.fromPalette(AppPalette p) => AppTokens(
        primary: p.primary,
        background: p.background,
        surface: p.surface,
        textPrimary: p.textPrimary,
        textSecondary: p.textSecondary,
        border: p.border,
        success: AppPalette.success,
        error: AppPalette.error,
        warning: AppPalette.warning,
        info: AppPalette.info,
      );

  static final AppTokens dark = AppTokens.fromPalette(AppPalette.dark);
  static final AppTokens light = AppTokens.fromPalette(AppPalette.light);

  final Color primary;
  final Color background;
  final Color surface;
  final Color textPrimary;
  final Color textSecondary;
  final Color border;
  final Color success;
  final Color error;
  final Color warning;
  final Color info;

  @override
  AppTokens copyWith({
    Color? primary,
    Color? background,
    Color? surface,
    Color? textPrimary,
    Color? textSecondary,
    Color? border,
    Color? success,
    Color? error,
    Color? warning,
    Color? info,
  }) {
    return AppTokens(
      primary: primary ?? this.primary,
      background: background ?? this.background,
      surface: surface ?? this.surface,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      border: border ?? this.border,
      success: success ?? this.success,
      error: error ?? this.error,
      warning: warning ?? this.warning,
      info: info ?? this.info,
    );
  }

  @override
  AppTokens lerp(ThemeExtension<AppTokens>? other, double t) {
    if (other is! AppTokens) return this;
    return AppTokens(
      primary: Color.lerp(primary, other.primary, t)!,
      background: Color.lerp(background, other.background, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      border: Color.lerp(border, other.border, t)!,
      success: Color.lerp(success, other.success, t)!,
      error: Color.lerp(error, other.error, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      info: Color.lerp(info, other.info, t)!,
    );
  }
}

extension AppTokensContext on BuildContext {
  /// The brand tokens for the theme in effect at this point in the tree.
  ///
  /// Falls back to the palette for the ambient brightness if a `ThemeData`
  /// without the extension is in scope — a bare `Theme` in a test, or a
  /// third-party widget that builds its own.
  AppTokens get tokens {
    final theme = Theme.of(this);
    return theme.extension<AppTokens>() ??
        (theme.brightness == Brightness.dark ? AppTokens.dark : AppTokens.light);
  }
}
