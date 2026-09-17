import 'package:equatable/equatable.dart';

/// The numbers the dashboard's Support card shows.
///
/// [open] and [snoozed] are counted from the inbox itself; the rest come from
/// Richpanel's reporting endpoint for the store's current day. Kept separate
/// from the ticket list because the card must not depend on a list nobody has
/// opened yet.
class SupportOverview extends Equatable {
  const SupportOverview({
    required this.open,
    required this.snoozed,
    required this.newToday,
    required this.closedToday,
    required this.awaitingReply,
    required this.fetchedAt,
  });

  final int open;
  final int snoozed;

  /// Conversations created today, store time.
  final int newToday;

  /// Conversations closed today, store time — by an agent or automatically.
  final int closedToday;

  /// Open conversations where the customer spoke last.
  final int awaitingReply;

  final DateTime fetchedAt;

  int get backlog => open + snoozed;

  @override
  List<Object?> get props => [
    open,
    snoozed,
    newToday,
    closedToday,
    awaitingReply,
    fetchedAt,
  ];
}
