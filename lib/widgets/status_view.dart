import 'package:flutter/material.dart';

import '../core/theme/app_tokens.dart';

/// The screen-filling state a list shows when it has nothing to show.
///
/// Every list in the app hand-rolled its own: 48px icons here, 80px there,
/// `AppColors.error` on one screen and `Colors.red` on the next, some with a
/// helpful second line and some without. Worse, "nothing here" and "the request
/// failed" often looked identical, so an admin couldn't tell an empty day from
/// a dead connection.
///
/// Three named constructors instead of a pile of flags, so a call site reads as
/// what happened rather than how to draw it.
class StatusView extends StatelessWidget {
  const StatusView._({
    super.key,
    required this.icon,
    required this.title,
    required _Tone tone,
    this.detail,
    this.actionLabel,
    this.onAction,
  }) : _tone = tone;

  /// Nothing to show, and nothing went wrong. [detail] is worth giving when the
  /// user might wonder whether they did something wrong — "orders will appear
  /// here when customers place them" answers that.
  const StatusView.empty({
    Key? key,
    required IconData icon,
    required String title,
    String? detail,
    String? actionLabel,
    VoidCallback? onAction,
  }) : this._(
          key: key,
          icon: icon,
          title: title,
          tone: _Tone.neutral,
          detail: detail,
          actionLabel: actionLabel,
          onAction: onAction,
        );

  /// The request failed for a reason that isn't the network.
  const StatusView.failed({
    Key? key,
    required String title,
    String? detail,
    String? actionLabel,
    VoidCallback? onAction,
  }) : this._(
          key: key,
          icon: Icons.error_outline_rounded,
          title: title,
          tone: _Tone.error,
          detail: detail,
          actionLabel: actionLabel,
          onAction: onAction,
        );

  /// The device has no connection. Said plainly, because "failed to load" sends
  /// people hunting for a bug that is actually their aeroplane mode.
  const StatusView.offline({
    Key? key,
    String title = 'You\'re offline',
    String? detail = 'Reconnect and try again.',
    String? actionLabel,
    VoidCallback? onAction,
  }) : this._(
          key: key,
          icon: Icons.wifi_off_rounded,
          title: title,
          tone: _Tone.warning,
          detail: detail,
          actionLabel: actionLabel,
          onAction: onAction,
        );

  final IconData icon;
  final String title;
  final String? detail;
  final String? actionLabel;
  final VoidCallback? onAction;

  /// Private, because the tone is chosen by the constructor the caller picked —
  /// exposing it would invite `StatusView` to be configured rather than named.
  final _Tone _tone;

  Color _iconColor(AppTokens t) => switch (_tone) {
        _Tone.neutral => t.textSecondary.withValues(alpha: 0.45),
        _Tone.warning => t.warning,
        _Tone.error => t.error,
      };

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 48, color: _iconColor(t)),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: t.textPrimary,
              ),
            ),
            if (detail != null) ...[
              const SizedBox(height: 6),
              Text(
                detail!,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: t.textSecondary,
                  height: 1.35,
                ),
              ),
            ],
            if (onAction != null && actionLabel != null) ...[
              const SizedBox(height: 20),
              // Outlined rather than filled: retrying is an offer, not the
              // screen's main act, and a solid button here competes with the
              // real actions elsewhere on the page.
              OutlinedButton.icon(
                onPressed: onAction,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: Text(actionLabel!),
                style: OutlinedButton.styleFrom(
                  foregroundColor: t.primary,
                  side: BorderSide(color: t.primary.withValues(alpha: 0.5)),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

enum _Tone { neutral, warning, error }
