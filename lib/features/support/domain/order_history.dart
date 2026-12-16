import 'package:intl/intl.dart';

/// Reading a customer's order history the way support needs it: which
/// orders actually went through, which were failed or cancelled payment
/// attempts, what the customer has spent, and when.
///
/// Works on the raw WooCommerce order maps the lists already hold.
class OrderHistory {
  OrderHistory._();

  /// Statuses that never became a real order: a payment that failed, an
  /// order cancelled before it was paid, a checkout left as a draft, or one
  /// in the bin. A pending order is not here, because a payment such as
  /// Affirm can sit pending while it is being approved.
  static const Set<String> _didNotGoThrough = {
    'failed',
    'cancelled',
    'canceled',
    'checkout-draft',
    'trash',
  };

  /// Paid for and not waiting on anything. Pending and on hold are still
  /// waiting for the money.
  static const Set<String> _waiting = {'pending', 'on-hold'};

  static String status(Map order) =>
      (order['status']?.toString() ?? '').trim().toLowerCase();

  static bool didNotGoThrough(Map order) =>
      _didNotGoThrough.contains(status(order));

  static bool isPaid(Map order) {
    final s = status(order);
    return s.isNotEmpty &&
        !_didNotGoThrough.contains(s) &&
        !_waiting.contains(s);
  }

  /// When the order was placed, in the store's own time (WooCommerce's
  /// `date_created` carries no zone).
  static DateTime? placedAt(Map order) =>
      DateTime.tryParse(order['date_created']?.toString() ?? '');

  static double _amount(Object? raw) =>
      double.tryParse(raw?.toString() ?? '') ?? 0;

  /// The order total less anything refunded on it.
  static double kept(Map order) {
    var refunded = 0.0;
    final refunds = order['refunds'];
    for (final r in refunds is List ? refunds : const []) {
      if (r is Map) refunded += _amount(r['total']).abs();
    }
    final net = _amount(order['total']) - refunded;
    return net < 0 ? 0 : net;
  }

  /// The order to lead with: the newest one that went through, and how many
  /// failed or cancelled attempts came after it. When nothing went through,
  /// the newest order and zero. Null for an empty list.
  ///
  /// [orders] must be newest first.
  static ({Map order, int failedAfter})? headline(List<Map> orders) {
    if (orders.isEmpty) return null;
    var failed = 0;
    for (final o in orders) {
      if (!didNotGoThrough(o)) return (order: o, failedAfter: failed);
      failed++;
    }
    return (order: orders.first, failedAfter: 0);
  }

  static OrderHistorySummary summarize(List<Map> orders) {
    var paid = 0;
    var notThrough = 0;
    var spent = 0.0;
    DateTime? first;
    for (final o in orders) {
      if (didNotGoThrough(o)) {
        notThrough++;
      } else if (isPaid(o)) {
        paid++;
        spent += kept(o);
      }
      final at = placedAt(o);
      if (at != null && (first == null || at.isBefore(first))) first = at;
    }
    return OrderHistorySummary(
      orders: orders.length,
      paid: paid,
      failedOrCancelled: notThrough,
      spent: spent,
      firstOrderAt: first,
    );
  }

  /// [orders] split by the month they were placed in, newest month first.
  /// Orders without a date go in a last group with an empty label.
  static List<({String label, List<Map> orders})> byMonth(
    List<Map> orders,
  ) {
    final groups = <String, List<Map>>{};
    final labels = <String, String>{};
    final undated = <Map>[];
    for (final o in orders) {
      final at = placedAt(o);
      if (at == null) {
        undated.add(o);
        continue;
      }
      final key = '${at.year}-${at.month.toString().padLeft(2, '0')}';
      groups.putIfAbsent(key, () => []).add(o);
      labels[key] ??= DateFormat('MMMM y').format(at);
    }
    final keys = groups.keys.toList()..sort((a, b) => b.compareTo(a));
    return [
      for (final k in keys) (label: labels[k]!, orders: groups[k]!),
      if (undated.isNotEmpty) (label: '', orders: undated),
    ];
  }

  /// `2 × BPC-157 10mg, Bac Water`: what was in the order, in one line.
  static String items(Map order) {
    final lines = order['line_items'];
    return [
      for (final l in lines is List ? lines : const [])
        if (l is Map && (l['name']?.toString().trim() ?? '').isNotEmpty)
          () {
            final q = int.tryParse('${l['quantity'] ?? 1}') ?? 1;
            final name = l['name'].toString().trim();
            return q > 1 ? '$q × $name' : name;
          }(),
    ].join(', ');
  }

  /// `Sun 14 Dec`, or `14 Dec 2025` when it isn't this year.
  static String day(DateTime d, {DateTime? now}) {
    final ref = now ?? DateTime.now();
    return DateFormat(d.year == ref.year ? 'EEE d MMM' : 'd MMM y').format(d);
  }
}

/// What the whole history adds up to.
class OrderHistorySummary {
  const OrderHistorySummary({
    required this.orders,
    required this.paid,
    required this.failedOrCancelled,
    required this.spent,
    required this.firstOrderAt,
  });

  final int orders;

  /// Orders that went through and are not waiting on payment.
  final int paid;
  final int failedOrCancelled;

  /// What the paid orders came to, less refunds.
  final double spent;
  final DateTime? firstOrderAt;
}
