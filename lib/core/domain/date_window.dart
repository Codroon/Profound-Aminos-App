import 'package:intl/intl.dart';

import '../utils/store_time.dart';

/// A date range to filter WooCommerce queries by, resolved in the STORE's
/// calendar.
///
/// Every screen that filters by time speaks this type, so "Yesterday" and a
/// custom range are defined once rather than re-derived per feature. The
/// boundaries come from [StoreTime], because WooCommerce records orders in the
/// store's local time: for an admin hours ahead of the store, a window built
/// from the device clock asks for a day the store hasn't reached yet.
///
/// A preset window resolves its dates **every time they are read**, never at
/// construction. That is not a detail: [StoreTime] falls back to the device
/// clock until the store's offset has loaded, so a "today" frozen at
/// construction can be built from the wrong clock — and for an admin ten hours
/// ahead of the store, that window is entirely in the store's future and comes
/// back empty. Resolving on read also means a preset held across midnight
/// still means what it says.
///
/// [after] and [before] map to the WooCommerce `after`/`before` query params
/// and are serialised with the store's offset by `StoreTime.toApiString`.
/// A null bound means "unbounded in that direction".
class DateWindow {
  /// One of the fixed presets. Dates stay live.
  const DateWindow.of(DatePreset preset)
    : _preset = preset,
      _after = null,
      _before = null,
      _label = null;

  const DateWindow._custom({
    required DateTime after,
    required DateTime before,
    required String label,
  }) : _preset = null,
       _after = after,
       _before = before,
       _label = label;

  /// A user-chosen range. Whole days: from the first moment of [start] to the
  /// last of [end], so a single-day pick returns that entire day rather than
  /// an empty instant. These are real dates the user named, so unlike a preset
  /// they are fixed.
  factory DateWindow.custom(DateTime start, DateTime end) {
    final from = DateTime(start.year, start.month, start.day);
    final to = DateTime(end.year, end.month, end.day, 23, 59, 59);
    return DateWindow._custom(
      after: from,
      before: to,
      label: _rangeLabel(from, to),
    );
  }

  final DatePreset? _preset;
  final DateTime? _after;
  final DateTime? _before;
  final String? _label;

  /// Inclusive start of the range; null for no lower bound.
  DateTime? get after => _preset != null ? _preset.after : _after;

  /// Inclusive end of the range; null for "up to the present moment".
  DateTime? get before => _preset != null ? _preset.before : _before;

  /// What to show on the filter button, e.g. "Today" or "3 to 7 Sep".
  String get label => _preset?.label ?? _label!;

  /// The preset this came from, or null when the user picked their own range.
  /// Kept so the picker can tick the active row.
  DatePreset? get preset => _preset;

  bool get isCustom => _preset == null;

  /// The equally-long window immediately before this one, for comparison
  /// lines. Null for [DatePreset.allTime], which has nothing before it.
  ///
  /// Deliberately NOT snapped to whole days. "Today so far" against the whole
  /// of yesterday would flatter every morning and shame every evening; the
  /// comparison has to cover the same elapsed span, ending where this window
  /// begins. At 10am, today's ten hours are compared with yesterday's first
  /// ten hours, which is the only version of the question worth answering.
  DateWindow? get previous {
    final from = after;
    if (from == null) return null;

    final to = before ?? StoreTime.now();
    final span = to.difference(from);
    if (span <= Duration.zero) return null;

    final previousLabel = switch (_preset) {
      DatePreset.today => 'Yesterday',
      DatePreset.yesterday => 'Day before',
      _ => 'Previous period',
    };

    return DateWindow._custom(
      after: from.subtract(span),
      before: from,
      label: previousLabel,
    );
  }

  static String _rangeLabel(DateTime from, DateTime to) {
    final sameYear = from.year == to.year;
    final sameMonth = sameYear && from.month == to.month;
    final sameDay = sameMonth && from.day == to.day;
    // Years only earn their space when the range actually spans them, or when
    // it isn't the current year and could otherwise be misread.
    final thisYear = StoreTime.now().year;
    final needYear = !sameYear || from.year != thisYear;

    final day = DateFormat('d');
    final short = DateFormat('d MMM');
    final full = DateFormat('d MMM yyyy');

    if (sameDay) return (needYear ? full : short).format(from);
    if (needYear) return '${full.format(from)} to ${full.format(to)}';
    // Inside one month the month name only needs saying once: "3 to 7 Sep".
    // This label sits on a pill beside a screen title, so every word costs.
    if (sameMonth) return '${day.format(from)} to ${short.format(to)}';
    return '${short.format(from)} to ${short.format(to)}';
  }

  @override
  bool operator ==(Object other) =>
      other is DateWindow &&
      other._preset == _preset &&
      other._after == _after &&
      other._before == _before &&
      other._label == _label;

  @override
  int get hashCode => Object.hash(_preset, _after, _before, _label);

  @override
  String toString() => 'DateWindow($label, after: $after, before: $before)';
}

/// The fixed ranges offered on every filter. Bounds are computed against the
/// store's clock at the moment they are read — see [DateWindow].
enum DatePreset {
  today('Today'),
  yesterday('Yesterday'),
  thisWeek('This Week'),
  lastWeek('Last Week'),
  thisMonth('This Month'),
  lastMonth('Last Month'),
  thisYear('This Year'),
  lastYear('Last Year'),
  allTime('All Time');

  const DatePreset(this.label);

  final String label;

  DateTime? get after {
    final now = StoreTime.now();
    final startOfToday = DateTime(now.year, now.month, now.day);
    switch (this) {
      case DatePreset.today:
        return startOfToday;
      case DatePreset.yesterday:
        return startOfToday.subtract(const Duration(days: 1));
      case DatePreset.thisWeek:
        // Monday as the first day of the week, matching the old shipping filter.
        return startOfToday.subtract(Duration(days: now.weekday - 1));
      // Trailing windows: "Last Week" is the last seven days up to now, not
      // "this week so far".
      //
      // The two cards that offered these disagreed with each other — Top
      // Products counted a calendar month back, the orders card counted 30
      // days, and only one of them started at midnight — so unifying them has
      // to pick one definition. These are midnight-aligned like every other
      // preset, which moves each card by at most a day or two.
      case DatePreset.lastWeek:
        return startOfToday.subtract(const Duration(days: 7));
      case DatePreset.thisMonth:
        return DateTime(now.year, now.month, 1);
      case DatePreset.lastMonth:
        return DateTime(now.year, now.month - 1, now.day);
      case DatePreset.thisYear:
        return DateTime(now.year, 1, 1);
      case DatePreset.lastYear:
        return DateTime(now.year - 1, now.month, now.day);
      case DatePreset.allTime:
        return null;
    }
  }

  DateTime? get before {
    if (this != DatePreset.yesterday) return null;
    final now = StoreTime.now();
    // One second short of midnight: `before` is inclusive, so passing the start
    // of today would let a shipment placed at 00:00:00 today count as
    // yesterday's.
    return DateTime(
      now.year,
      now.month,
      now.day,
    ).subtract(const Duration(seconds: 1));
  }
}
