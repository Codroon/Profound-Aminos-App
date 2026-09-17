import 'package:flutter/material.dart';

import '../../../../widgets/status_pill.dart';
import '../../domain/ticket_status.dart';

/// The app's status pill, dressed for a ticket.
///
/// Same component as orders and shipments use, so a ticket's state reads the
/// same way everywhere. An unknown status shows Richpanel's own word for it
/// rather than "Unknown", which would hide the one clue an admin has.
class TicketStatusPill extends StatelessWidget {
  const TicketStatusPill({
    super.key,
    required this.status,
    this.rawStatus,
    this.dense = false,
    this.onTap,
  });

  final TicketStatus status;
  final String? rawStatus;
  final bool dense;
  final VoidCallback? onTap;

  static IconData iconFor(TicketStatus status) {
    switch (status) {
      case TicketStatus.open:
        return Icons.radio_button_unchecked_rounded;
      case TicketStatus.snoozed:
        return Icons.snooze_rounded;
      case TicketStatus.closed:
        return Icons.check_circle_outline_rounded;
      case TicketStatus.unknown:
        return Icons.help_outline_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final raw = rawStatus;
    final label =
        status == TicketStatus.unknown && raw != null && raw.isNotEmpty
            ? raw
            : status.label;
    return StatusPill(
      label: label,
      tone: status.tone,
      icon: iconFor(status),
      dense: dense,
      onTap: onTap,
    );
  }
}
