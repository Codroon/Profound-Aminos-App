import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/theme/app_tokens.dart';
import '../../../../core/utils/app_format.dart';
import '../../domain/ticket.dart';
import 'channel_icon.dart';
import 'initials_avatar.dart';
import 'ticket_status_pill.dart';

/// One conversation in the inbox.
///
/// Reads top-down in the order an agent triages: who, what it's about, what
/// was said last, then the state and who owns it. A ticket where the customer
/// spoke last is weighted like an unread mail — that is the "needs me" signal
/// and it has to be visible from a metre away.
class TicketTile extends StatelessWidget {
  const TicketTile({
    super.key,
    required this.ticket,
    required this.onTap,
    this.assigneeName,
  });

  final Ticket ticket;
  final VoidCallback onTap;

  /// Resolved by the page from the directory; null when unassigned or when
  /// the directory hasn't loaded.
  final String? assigneeName;

  static const double radius = 16;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final needsReply = ticket.needsReply;

    return Semantics(
      button: true,
      label: '${ticket.customerName}, ${ticket.status.label}'
          '${needsReply ? ', awaiting reply' : ''}',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(radius),
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          child: Ink(
            decoration: BoxDecoration(
              color: t.surface,
              borderRadius: BorderRadius.circular(radius),
              border: Border.all(
                color: t.border.withValues(alpha: dark ? 0.55 : 0.75),
              ),
            ),
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                InitialsAvatar(
                  initials: ticket.customerInitials,
                  seed: ticket.customerName,
                  showDot: needsReply,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(
                            child: Text(
                              ticket.customerName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: t.textPrimary,
                                letterSpacing: -0.1,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          if (ticket.isHighPriority) ...[
                            Icon(
                              Icons.priority_high_rounded,
                              size: 14,
                              color: t.error,
                            ),
                            const SizedBox(width: 2),
                          ],
                          Text(
                            AppFormat.relativeCompact(ticket.updatedAt),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: needsReply ? t.primary : t.textSecondary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        ticket.subject,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: t.textPrimary.withValues(alpha: 0.9),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        ticket.preview,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.35,
                          fontWeight:
                              needsReply ? FontWeight.w500 : FontWeight.w400,
                          color: needsReply
                              ? t.textPrimary.withValues(alpha: 0.92)
                              : t.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          TicketStatusPill(
                            status: ticket.status,
                            rawStatus: ticket.rawStatus,
                            dense: true,
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: _Assignee(name: assigneeName),
                          ),
                          const Spacer(),
                          Icon(
                            channelIcon(ticket.channel.family),
                            size: 13,
                            color: t.textSecondary.withValues(alpha: 0.8),
                          ),
                          const SizedBox(width: 4),
                          // The glyph carries the channel; the label would
                          // crowd the assignee's name off the row.
                          Text(
                            ticket.displayNumber.isEmpty
                                ? ticket.channel.label
                                : ticket.displayNumber,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                              color: t.textSecondary.withValues(alpha: 0.8),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Who owns the ticket: initials and a first name, or a quiet "Unassigned".
class _Assignee extends StatelessWidget {
  const _Assignee({this.name});

  final String? name;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final n = name;
    if (n == null || n.isEmpty) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.person_off_outlined,
            size: 13,
            color: t.textSecondary.withValues(alpha: 0.7),
          ),
          const SizedBox(width: 4),
          Text(
            'Unassigned',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              fontStyle: FontStyle.italic,
              color: t.textSecondary.withValues(alpha: 0.7),
            ),
          ),
        ],
      );
    }
    final first = n.split(' ').first;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        InitialsAvatar(
          initials: n.isEmpty ? '?' : n[0].toUpperCase(),
          seed: n,
          size: 18,
        ),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            first,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: t.textSecondary,
            ),
          ),
        ),
      ],
    );
  }
}
