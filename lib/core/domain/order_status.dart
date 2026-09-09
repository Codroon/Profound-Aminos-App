/// Visual weight of a status, so the domain doesn't import Flutter to describe
/// how serious something is. Widgets map a tone onto real colours.
enum StatusTone {
  /// Finished, nothing to do — completed, delivered.
  positive,

  /// In flight, expected — processing, in transit.
  progress,

  /// Waiting on someone — pending payment, on hold, snoozed.
  waiting,

  /// Money went back or the order died — refunded, cancelled, failed.
  danger,

  /// We don't recognise it.
  neutral,
}

/// The WooCommerce order lifecycle.
///
/// Values match WooCommerce's REST representation exactly — note `on-hold`
/// carries a hyphen, which is the kind of detail that silently breaks a status
/// write if you assume it's `on_hold` or `onHold`.
///
/// A store can define extra statuses via plugins, which is why [unknown] keeps
/// the original string instead of discarding it: an order in a custom state
/// still displays its real name, it just can't be set from the app.
enum OrderStatus {
  pending,
  processing,
  onHold,
  completed,
  cancelled,
  refunded,
  failed,
  unknown;

  static OrderStatus fromApi(String? raw) {
    switch (raw?.trim().toLowerCase()) {
      case 'pending':
        return OrderStatus.pending;
      case 'processing':
        return OrderStatus.processing;
      case 'on-hold':
      case 'on_hold':
      case 'onhold':
        return OrderStatus.onHold;
      case 'completed':
        return OrderStatus.completed;
      case 'cancelled':
      case 'canceled':
        return OrderStatus.cancelled;
      case 'refunded':
        return OrderStatus.refunded;
      case 'failed':
        return OrderStatus.failed;
      default:
        return OrderStatus.unknown;
    }
  }

  /// The value WooCommerce expects in a PUT body.
  String get apiValue {
    switch (this) {
      case OrderStatus.pending:
        return 'pending';
      case OrderStatus.processing:
        return 'processing';
      case OrderStatus.onHold:
        return 'on-hold';
      case OrderStatus.completed:
        return 'completed';
      case OrderStatus.cancelled:
        return 'cancelled';
      case OrderStatus.refunded:
        return 'refunded';
      case OrderStatus.failed:
        return 'failed';
      case OrderStatus.unknown:
        throw StateError(
          'OrderStatus.unknown cannot be written back — it represents a status '
          'this app does not model (likely a plugin-defined one).',
        );
    }
  }

  bool get canBeSet => this != OrderStatus.unknown;

  /// Label matching what the admin sees in WooCommerce's own dashboard, so the
  /// app and the web admin never disagree about what a state is called.
  String get label {
    switch (this) {
      case OrderStatus.pending:
        return 'Pending payment';
      case OrderStatus.processing:
        return 'Processing';
      case OrderStatus.onHold:
        return 'On hold';
      case OrderStatus.completed:
        return 'Completed';
      case OrderStatus.cancelled:
        return 'Cancelled';
      case OrderStatus.refunded:
        return 'Refunded';
      case OrderStatus.failed:
        return 'Failed';
      case OrderStatus.unknown:
        return 'Unknown';
    }
  }

  /// Compact label for pills, where "Pending payment" is too long.
  String get shortLabel =>
      this == OrderStatus.pending ? 'Pending' : label;

  StatusTone get tone {
    switch (this) {
      case OrderStatus.completed:
        return StatusTone.positive;
      case OrderStatus.processing:
        return StatusTone.progress;
      case OrderStatus.pending:
      case OrderStatus.onHold:
        return StatusTone.waiting;
      case OrderStatus.cancelled:
      case OrderStatus.refunded:
      case OrderStatus.failed:
        return StatusTone.danger;
      case OrderStatus.unknown:
        return StatusTone.neutral;
    }
  }

  /// Whether changing *to* this status deserves a confirmation step.
  ///
  /// Refunding and cancelling have real consequences in WooCommerce — they can
  /// trigger customer emails and stock changes — so the app asks first rather
  /// than acting on a mistap.
  bool get needsConfirmation =>
      this == OrderStatus.refunded ||
      this == OrderStatus.cancelled ||
      this == OrderStatus.failed;

  /// Statuses an admin can set from the app, in WooCommerce's own order.
  static const List<OrderStatus> selectable = [
    OrderStatus.pending,
    OrderStatus.processing,
    OrderStatus.onHold,
    OrderStatus.completed,
    OrderStatus.cancelled,
    OrderStatus.refunded,
    OrderStatus.failed,
  ];
}
