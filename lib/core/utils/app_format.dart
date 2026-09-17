import 'package:intl/intl.dart';

/// One place for every number, currency and date the app renders.
///
/// Before this existed the dashboard formatted revenue compactly ($28.1K) while
/// the screen you reached by tapping it showed the raw value ($28195.52), and
/// total orders rendered as 120338. Same data, three conventions, one app.
class AppFormat {
  AppFormat._();

  static final NumberFormat _int = NumberFormat.decimalPattern('en_US');
  static final NumberFormat _money = NumberFormat.currency(
    locale: 'en_US',
    symbol: '\$',
    decimalDigits: 2,
  );
  static final NumberFormat _moneyWhole = NumberFormat.currency(
    locale: 'en_US',
    symbol: '\$',
    decimalDigits: 0,
  );

  /// `120338` -> `120,338`
  static String count(num? value) => value == null ? '—' : _int.format(value);

  /// `28195.52` -> `$28,195.52`
  static String money(num? value) => value == null ? '—' : _money.format(value);

  /// `28195.52` -> `$28,196` — for headline figures, where cents are noise.
  static String moneyWhole(num? value) =>
      value == null ? '—' : _moneyWhole.format(value);

  /// Parses the strings WooCommerce sends (it returns amounts as strings) and
  /// formats them. Returns a dash rather than throwing on junk, because one
  /// malformed total shouldn't take down a whole order list.
  static String moneyFromString(String? raw) {
    if (raw == null || raw.trim().isEmpty) return '—';
    final parsed = num.tryParse(raw.trim());
    return parsed == null ? raw : money(parsed);
  }

  /// Compact form for tiles where space is tight: `28195.52` -> `$28.2K`,
  /// `1250000` -> `$1.3M`. Below 1000 it stays exact, since `$842` reads better
  /// than `$0.8K`.
  static String moneyCompact(num? value) {
    if (value == null) return '—';
    final v = value.abs();
    if (v < 1000) return _moneyWhole.format(value);
    if (v < 1000000) return '\$${(value / 1000).toStringAsFixed(1)}K';
    if (v < 1000000000) return '\$${(value / 1000000).toStringAsFixed(1)}M';
    return '\$${(value / 1000000000).toStringAsFixed(1)}B';
  }

  /// `370` -> `370`, `120338` -> `120.3K`
  static String countCompact(num? value) {
    if (value == null) return '—';
    final v = value.abs();
    if (v < 1000) return value.toStringAsFixed(0);
    if (v < 1000000) return '${(value / 1000).toStringAsFixed(1)}K';
    return '${(value / 1000000).toStringAsFixed(1)}M';
  }

  /// `Sep 9, 2026 at 4:05 PM`
  static String dateTime(DateTime? d) =>
      d == null ? '—' : DateFormat('MMM d, y').add_jm().format(d.toLocal());

  /// `Sep 9, 2026`
  static String date(DateTime? d) =>
      d == null ? '—' : DateFormat('MMM d, y').format(d.toLocal());

  /// Relative for anything recent, absolute once it stops being useful.
  /// `2m ago` · `3h ago` · `Yesterday at 4:05 PM` · `Sep 2, 2026`
  static String relative(DateTime? d) {
    if (d == null) return '—';
    final local = d.toLocal();
    final diff = DateTime.now().difference(local);

    if (diff.isNegative)
      return dateTime(local); // clock skew — don't say "-3m ago"
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays == 1) {
      return 'Yesterday at ${DateFormat.jm().format(local)}';
    }
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    return date(local);
  }

  /// Tight relative time for list rows, where "Yesterday at 4:05 PM" would
  /// wrap: `now` · `5m` · `3h` · `2d` · `12 Sep` · `12 Sep 25`.
  static String relativeCompact(DateTime? d) {
    if (d == null) return '';
    final local = d.toLocal();
    final now = DateTime.now();
    final diff = now.difference(local);

    if (diff.isNegative || diff.inMinutes < 1) return 'now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m';
    if (diff.inHours < 24) return '${diff.inHours}h';
    if (diff.inDays < 7) return '${diff.inDays}d';
    if (local.year == now.year) return DateFormat('d MMM').format(local);
    return DateFormat('d MMM yy').format(local);
  }

  /// A day as a section label: `Wednesday, 16 Sep` this year, `16 Sep 2025`
  /// otherwise. [now] is injectable for tests.
  static String dayLabel(DateTime d, {DateTime? now}) {
    final ref = now ?? DateTime.now();
    return d.year == ref.year
        ? DateFormat('EEEE, d MMM').format(d)
        : DateFormat('d MMM yyyy').format(d);
  }

  /// Safe parse for the ISO strings both WooCommerce and Richpanel return.
  static DateTime? parseDate(dynamic raw) {
    if (raw == null) return null;
    if (raw is DateTime) return raw;
    return DateTime.tryParse(raw.toString());
  }
}
