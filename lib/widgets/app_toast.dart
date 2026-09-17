import 'package:flutter/material.dart';

import '../core/theme/app_tokens.dart';

/// The app's one way of saying "that worked" or "that didn't".
///
/// A floating bar on the app's own surface with a small coloured glyph —
/// instead of the third-party toast whose green and red slabs looked like
/// they came from a different app. Short by default; an error stays a little
/// longer because someone has to read it.
class AppToast {
  AppToast._();

  static void success(BuildContext context, String message) =>
      _show(context, message, _Tone.success);

  static void error(BuildContext context, String message) =>
      _show(context, message, _Tone.error);

  static void info(BuildContext context, String message) =>
      _show(context, message, _Tone.info);

  static void _show(BuildContext context, String message, _Tone tone) {
    final t = context.tokens;
    final (icon, color) = switch (tone) {
      _Tone.success => (Icons.check_circle_rounded, t.success),
      _Tone.error => (Icons.error_rounded, t.error),
      _Tone.info => (Icons.info_rounded, t.primary),
    };
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: t.surface,
          elevation: 4,
          duration: Duration(seconds: tone == _Tone.error ? 5 : 3),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: t.border.withValues(alpha: 0.7)),
          ),
          content: Row(
            children: [
              Icon(icon, size: 20, color: color),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  message,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    height: 1.3,
                    color: t.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
  }
}

enum _Tone { success, error, info }
