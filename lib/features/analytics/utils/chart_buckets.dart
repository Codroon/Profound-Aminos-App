import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:intl/intl.dart';

import '../../../core/domain/date_window.dart';

/// Charting for a user-picked date range.
///
/// The presets each have hand-tuned buckets (8 three-hour slots for today, 7
/// weekdays, 4 weeks in a month, 12 months in a year) and keep them. A custom
/// range can be any length at all, so it needs rules instead: this file holds
/// them, as pure functions, so they can be tested without standing up a bloc.

/// Granularity to request from the WooCommerce analytics endpoint.
///
/// Asking for hourly rows over a year would blow past the 100-row interval cap
/// and return a truncated series, which draws as a chart that simply stops
/// halfway. Each step up keeps the row count inside that cap.
String chartIntervalFor(Duration span) {
  if (span.inHours <= 48) return 'hour';
  if (span.inDays <= 92) return 'day';
  if (span.inDays <= 1100) return 'month';
  return 'year';
}

/// Most points to draw for a span. Enough to show a shape, few enough that the
/// x-axis labels stay readable on a phone.
int chartBucketCountFor(Duration span) {
  if (span.inHours <= 48) return 8;
  if (span.inDays <= 31) return math.max(2, math.min(span.inDays + 1, 10));
  return 12;
}

/// Date format for a bucket label at this span.
DateFormat chartLabelFormatFor(Duration span) {
  if (span.inHours <= 48) return DateFormat('ha');
  if (span.inDays <= 365) return DateFormat('d MMM');
  return DateFormat('MMM yy');
}

/// The instant each bucket starts, for a window.
///
/// Buckets snap to real boundaries — the top of a 3-hour slot, midnight, the
/// first of a month, the first of a year — rather than being equal slices of
/// the span. Equal slices drift: seven slices across 3-9 September put the last
/// one at 8 Sep 23:59, so a day's revenue lands under the previous day's label.
/// A chart that is wrong by one day is worse than one that is obviously broken,
/// because nobody catches it.
List<DateTime> chartBucketStarts(DateWindow window, DateTime fallbackEnd) {
  final start = window.after;
  final end = window.before ?? fallbackEnd;
  if (start == null || !end.isAfter(start)) return const [];

  final span = end.difference(start);
  final maxBuckets = chartBucketCountFor(span);

  // Under two days: 3-hour slots from the start of the first day.
  if (span.inHours <= 48) {
    final midnight = DateTime(start.year, start.month, start.day);
    final slots = <DateTime>[];
    for (var i = 0; i < 8; i++) {
      slots.add(midnight.add(Duration(hours: 3 * i)));
    }
    return slots;
  }

  // Up to a quarter: whole days, grouped when there are more days than points.
  if (span.inDays <= 92) {
    final first = DateTime(start.year, start.month, start.day);
    final last = DateTime(end.year, end.month, end.day);
    final days = last.difference(first).inDays + 1;
    final step = (days / maxBuckets).ceil();
    final starts = <DateTime>[];
    for (var day = 0; day < days; day += step) {
      starts.add(first.add(Duration(days: day)));
    }
    return starts;
  }

  // Up to a few years: whole months, grouped the same way.
  if (span.inDays <= 1100) {
    final first = DateTime(start.year, start.month);
    final months =
        (end.year - first.year) * 12 + (end.month - first.month) + 1;
    final step = (months / maxBuckets).ceil();
    final starts = <DateTime>[];
    for (var m = 0; m < months; m += step) {
      starts.add(DateTime(first.year, first.month + m));
    }
    return starts;
  }

  // Longer: whole years.
  final years = end.year - start.year + 1;
  final step = (years / maxBuckets).ceil();
  final starts = <DateTime>[];
  for (var y = 0; y < years; y += step) {
    starts.add(DateTime(start.year + y));
  }
  return starts;
}

/// Buckets [intervals] across [window].
///
/// The accessors are passed in rather than imported so this stays independent
/// of the analytics payload's shape — and so a test can hand it plain maps.
/// Returns revenue spots, order spots and shared x-axis labels.
(List<FlSpot>, List<FlSpot>, List<String>) buildCustomRangeChart({
  required DateWindow window,
  required List<dynamic> intervals,
  required DateTime fallbackEnd,
  required double Function(dynamic) revenueOf,
  required double Function(dynamic) ordersOf,
  required DateTime? Function(dynamic) dateOf,
}) {
  final starts = chartBucketStarts(window, fallbackEnd);
  if (starts.isEmpty) {
    return (const <FlSpot>[], const <FlSpot>[], const <String>[]);
  }

  final end = window.before ?? fallbackEnd;
  final format = chartLabelFormatFor(end.difference(starts.first));

  final revenue = List<double>.filled(starts.length, 0);
  final orders = List<double>.filled(starts.length, 0);

  for (final interval in intervals) {
    final at = dateOf(interval);
    if (at == null) continue;
    // Rows outside the window can come back when the API snaps to whole
    // periods (a month row for a range starting mid-month); clamping folds
    // them into the nearest edge bucket rather than dropping their revenue.
    var index = starts.lastIndexWhere((s) => !at.isBefore(s));
    if (index < 0) index = 0;
    revenue[index] += revenueOf(interval);
    orders[index] += ordersOf(interval);
  }

  return (
    _spots(revenue),
    _spots(orders),
    starts.map(format.format).toList(),
  );
}

List<FlSpot> _spots(List<double> buckets) => buckets
    .asMap()
    .entries
    .map((e) => FlSpot(e.key.toDouble(), e.value))
    .toList();
