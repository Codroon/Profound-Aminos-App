import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/theme/app_tokens.dart';
import '../../domain/ticket_status.dart';

/// Open · Snoozed · Closed · All, with live counts where we have them.
///
/// The counts come from the overview (open and snoozed are exact); Closed and
/// All run into the thousands and get none — a number nobody acts on is just
/// noise next to the two that matter.
class TicketFilterBar extends StatelessWidget {
  const TicketFilterBar({
    super.key,
    required this.selected,
    required this.onChanged,
    this.counts = const {},
  });

  /// Null is "All".
  final TicketStatus? selected;
  final ValueChanged<TicketStatus?> onChanged;
  final Map<TicketStatus, int> counts;

  static const List<(TicketStatus?, String)> _options = [
    (TicketStatus.open, 'Open'),
    (TicketStatus.snoozed, 'Snoozed'),
    (TicketStatus.closed, 'Closed'),
    (null, 'All'),
  ];

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 36,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        physics: const BouncingScrollPhysics(),
        itemCount: _options.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final (status, label) = _options[i];
          return _Chip(
            label: label,
            count: status == null ? null : counts[status],
            selected: status == selected,
            onTap: () {
              if (status == selected) return;
              HapticFeedback.selectionClick();
              onChanged(status);
            },
          );
        },
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({
    required this.label,
    required this.selected,
    required this.onTap,
    this.count,
  });

  final String label;
  final int? count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;

    return Semantics(
      button: true,
      selected: selected,
      label: count == null ? label : '$label, $count',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            decoration: BoxDecoration(
              color:
                  selected
                      ? t.primary.withValues(alpha: dark ? 0.22 : 0.12)
                      : t.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color:
                    selected
                        ? t.primary.withValues(alpha: 0.55)
                        : t.border.withValues(alpha: dark ? 0.6 : 0.9),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                    color: selected ? t.primary : t.textPrimary,
                  ),
                ),
                if (count != null) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color:
                          selected
                              ? t.primary
                              : t.border.withValues(alpha: dark ? 0.7 : 0.9),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '$count',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: selected ? Colors.white : t.textPrimary,
                        height: 1.25,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
