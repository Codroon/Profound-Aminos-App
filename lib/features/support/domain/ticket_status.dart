import '../../../core/domain/order_status.dart' show StatusTone;

/// The lifecycle state of a support ticket.
///
/// Richpanel exposes three states — OPEN, SNOOZED and CLOSED. Everything in the
/// app funnels through this enum so status lives in exactly one place: previously
/// the same set of string literals was compared in six different files, which is
/// why adding "snoozed" used to mean touching all six.
///
/// [unknown] is deliberate. If Richpanel ever returns a state we don't model, we
/// keep the raw value and show it rather than crashing or silently mislabelling
/// the ticket — the old status dropdown threw a Flutter assertion whenever a
/// ticket arrived in a state that wasn't in its hardcoded list.
enum TicketStatus {
  open,
  snoozed,
  closed,
  unknown;

  /// Maps a raw API value onto a status.
  ///
  /// Case-insensitive, because Richpanel sends `OPEN` while cached Gorgias data
  /// (and our own SharedPreferences cache) holds lowercase `open`. Legacy Gorgias
  /// states are folded onto their nearest equivalent so tickets cached before the
  /// migration still render sensibly.
  static TicketStatus fromApi(String? raw) {
    switch (raw?.trim().toLowerCase()) {
      case 'open':
      case 'pending': // legacy Gorgias: awaiting a reply, i.e. still open
        return TicketStatus.open;
      case 'snoozed':
        return TicketStatus.snoozed;
      case 'closed':
      case 'resolved':
      case 'spam': // legacy Gorgias: not actionable, treat as closed
        return TicketStatus.closed;
      default:
        return TicketStatus.unknown;
    }
  }

  /// The value to send back to Richpanel. Uppercase, per their API.
  ///
  /// [unknown] has no representation — callers must not try to write it, which
  /// is why this throws rather than guessing at a default that could silently
  /// reopen or close a customer's ticket.
  String get apiValue {
    switch (this) {
      case TicketStatus.open:
        return 'OPEN';
      case TicketStatus.snoozed:
        return 'SNOOZED';
      case TicketStatus.closed:
        return 'CLOSED';
      case TicketStatus.unknown:
        throw StateError(
          'TicketStatus.unknown cannot be written back to the API. '
          'Guard with `canBeSet` before calling.',
        );
    }
  }

  /// Whether this status can be written back — false only for [unknown].
  bool get canBeSet => this != TicketStatus.unknown;

  /// Human label for the UI.
  String get label {
    switch (this) {
      case TicketStatus.open:
        return 'Open';
      case TicketStatus.snoozed:
        return 'Snoozed';
      case TicketStatus.closed:
        return 'Closed';
      case TicketStatus.unknown:
        return 'Unknown';
    }
  }

  /// Visual weight for the shared status pill. Open is the state that wants
  /// attention, snoozed is parked, closed is done.
  StatusTone get tone {
    switch (this) {
      case TicketStatus.open:
        return StatusTone.progress;
      case TicketStatus.snoozed:
        return StatusTone.waiting;
      case TicketStatus.closed:
        return StatusTone.positive;
      case TicketStatus.unknown:
        return StatusTone.neutral;
    }
  }

  bool get isOpen => this == TicketStatus.open;
  bool get isSnoozed => this == TicketStatus.snoozed;
  bool get isClosed => this == TicketStatus.closed;

  /// The statuses an agent can choose from, in the order they should appear.
  /// Excludes [unknown], which is a read-only fallback.
  static const List<TicketStatus> selectable = [
    TicketStatus.open,
    TicketStatus.snoozed,
    TicketStatus.closed,
  ];

  /// Statuses offered as list filters, with "All" represented by null.
  static const List<TicketStatus?> filters = [
    null,
    TicketStatus.open,
    TicketStatus.snoozed,
    TicketStatus.closed,
  ];
}
