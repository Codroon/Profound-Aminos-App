import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/domain/order_status.dart';

/// The one status pill for the whole app.
///
/// Orders, shipments and (once Richpanel lands) tickets all show status, and
/// before this they each drew it differently — a blue PROCESSING here, a grey
/// ON-HOLD there that was nearly unreadable on a light background. One component
/// means one set of colours, one contrast decision, and one place to change it.
///
/// Set [onTap] to make it interactive; it then reads as a control — chevron,
/// stronger border, haptic on press — rather than a label.
class StatusPill extends StatelessWidget {
  final String label;
  final StatusTone tone;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool dense;

  const StatusPill({
    super.key,
    required this.label,
    required this.tone,
    this.icon,
    this.onTap,
    this.dense = false,
  });

  /// Convenience for the common case.
  factory StatusPill.order(
    OrderStatus status, {
    VoidCallback? onTap,
    bool dense = false,
  }) =>
      StatusPill(
        label: status.shortLabel,
        tone: status.tone,
        icon: _iconFor(status),
        onTap: onTap,
        dense: dense,
      );

  static IconData _iconFor(OrderStatus s) {
    switch (s) {
      case OrderStatus.completed:
        return Icons.check_circle_outline;
      case OrderStatus.processing:
        return Icons.autorenew;
      case OrderStatus.pending:
        return Icons.schedule;
      case OrderStatus.onHold:
        return Icons.pause_circle_outline;
      case OrderStatus.cancelled:
        return Icons.cancel_outlined;
      case OrderStatus.refunded:
        return Icons.undo;
      case OrderStatus.failed:
        return Icons.error_outline;
      case OrderStatus.unknown:
        return Icons.help_outline;
    }
  }

  /// Semantic colours, resolved against the current brightness so both themes
  /// stay legible. The light-mode variants are deliberately darker than their
  /// dark-mode counterparts — the previous grey-on-grey pill failed contrast in
  /// light mode entirely.
  static ({Color fg, Color bg}) colorsFor(StatusTone tone, Brightness b) {
    final dark = b == Brightness.dark;
    switch (tone) {
      case StatusTone.positive:
        return dark
            ? (fg: const Color(0xFF6FCF97), bg: const Color(0xFF14301F))
            : (fg: const Color(0xFF1B7A4B), bg: const Color(0xFFE3F3E9));
      case StatusTone.progress:
        return dark
            ? (fg: const Color(0xFF7FB2F0), bg: const Color(0xFF152539))
            : (fg: const Color(0xFF1B5FA8), bg: const Color(0xFFE4EFFB));
      case StatusTone.waiting:
        return dark
            ? (fg: const Color(0xFFE0A75C), bg: const Color(0xFF33261A))
            : (fg: const Color(0xFF8A5A08), bg: const Color(0xFFFBF0DC));
      case StatusTone.danger:
        return dark
            ? (fg: const Color(0xFFF2897E), bg: const Color(0xFF351D1B))
            : (fg: const Color(0xFFA92E22), bg: const Color(0xFFFAE7E5));
      case StatusTone.neutral:
        return dark
            ? (fg: const Color(0xFFA8A4B5), bg: const Color(0xFF272531))
            : (fg: const Color(0xFF5A5766), bg: const Color(0xFFECEBF0));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = colorsFor(tone, Theme.of(context).brightness);
    final interactive = onTap != null;

    final content = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, size: dense ? 12 : 14, color: c.fg),
          SizedBox(width: dense ? 4 : 5),
        ],
        Flexible(
          child: Text(
            label,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: c.fg,
              fontSize: dense ? 11 : 12,
              fontWeight: FontWeight.w600,
              letterSpacing: .2,
            ),
          ),
        ),
        if (interactive) ...[
          SizedBox(width: dense ? 2 : 3),
          Icon(Icons.expand_more, size: dense ? 13 : 15, color: c.fg),
        ],
      ],
    );

    final pill = AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
      padding: EdgeInsets.symmetric(
        horizontal: dense ? 8 : 10,
        vertical: dense ? 3 : 5,
      ),
      decoration: BoxDecoration(
        color: c.bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          // An interactive pill gets a visible edge so it reads as a control.
          color: interactive ? c.fg.withValues(alpha: .35) : Colors.transparent,
          width: 1,
        ),
      ),
      child: content,
    );

    if (!interactive) {
      return Semantics(label: 'Status: $label', child: pill);
    }

    return Semantics(
      button: true,
      label: 'Status: $label. Tap to change.',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: () {
            HapticFeedback.selectionClick();
            onTap!();
          },
          child: pill,
        ),
      ),
    );
  }
}
