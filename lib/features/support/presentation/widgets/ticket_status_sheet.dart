import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/theme/app_tokens.dart';
import '../../domain/ticket_status.dart';
import 'support_sheet.dart';
import 'ticket_status_pill.dart';

/// Lets an agent move a conversation between Open, Snoozed and Closed.
///
/// Opens from the status pill, so the control lives where the information
/// already is. Returns the chosen status, or null if dismissed.
class TicketStatusSheet extends StatelessWidget {
  const TicketStatusSheet({
    super.key,
    required this.current,
    required this.subtitle,
  });

  final TicketStatus current;
  final String subtitle;

  static Future<TicketStatus?> show(
    BuildContext context, {
    required TicketStatus current,
    required String subtitle,
  }) {
    return SupportSheet.show<TicketStatus>(
      context,
      child: TicketStatusSheet(current: current, subtitle: subtitle),
    );
  }

  static String _describe(TicketStatus s) {
    switch (s) {
      case TicketStatus.open:
        return 'Needs a reply or an action.';
      case TicketStatus.snoozed:
        return 'Parked. Comes back when the customer writes or it wakes.';
      case TicketStatus.closed:
        return 'Resolved. Reopens by itself if the customer replies.';
      case TicketStatus.unknown:
        return '';
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return SupportSheet(
      title: 'Conversation status',
      subtitle: subtitle,
      trailing: Padding(
        padding: const EdgeInsets.only(right: 8),
        child: TicketStatusPill(status: current, dense: true),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 4),
          for (final s in TicketStatus.selectable)
            InkWell(
              onTap:
                  s == current
                      ? null
                      : () {
                        HapticFeedback.selectionClick();
                        Navigator.of(context).pop(s);
                      },
              child: Opacity(
                opacity: s == current ? 0.55 : 1,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 104,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: TicketStatusPill(status: s),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          _describe(s),
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.3,
                            color: t.textSecondary,
                          ),
                        ),
                      ),
                      if (s == current) ...[
                        const SizedBox(width: 8),
                        Text(
                          'Current',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: t.textSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          const SizedBox(height: 10),
        ],
      ),
    );
  }
}
