import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:shimmer/shimmer.dart';

import '../../../../../core/domain/order_status.dart';
import '../../../../../core/theme/app_tokens.dart';
import '../../../../../core/utils/app_format.dart';
import '../../../../../core/utils/store_time.dart';
import '../../../../../widgets/status_pill.dart';
import 'animated_count.dart';
import 'dashboard_tile.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:woo_management_app/widgets/sparkline.dart';

// Type scale for the dashboard. Kept here so every tile draws from one set.
const double _heroSize = 36;
const double _metricSize = 28;
const double _labelSize = 13;
const double _metaSize = 13;

/// Title block. States the time scope once, instead of a "• Today" dot on
/// every tile — and states it in the store's calendar.
///
/// Stateful because the store's offset arrives asynchronously. As a stateless
/// const widget this read [StoreTime.now] once, before the offset had loaded,
/// so it printed the *device's* date for the whole session and only corrected
/// after a full rebuild (a theme toggle). For an admin whose device is hours
/// ahead of the store that's a wrong day sitting above today's figures.
class DashboardHeader extends StatefulWidget {
  const DashboardHeader({super.key});

  @override
  State<DashboardHeader> createState() => _DashboardHeaderState();
}

class _DashboardHeaderState extends State<DashboardHeader> {
  @override
  void initState() {
    super.initState();
    if (!StoreTime.isLoaded) {
      StoreTime.ensureLoaded().then((_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    // The store's date, not the device's. For an admin in Pakistan looking at
    // a US store the two are often different days, and every figure on this
    // screen is for the store's day.
    final storeNow = StoreTime.now();
    final date = DateFormat('EEEE, d MMMM').format(storeNow);

    // Name the clock only when it would otherwise look like a bug. Viewing a
    // store in your own timezone, "store time" is noise; hours ahead of it,
    // it's the difference between a wrong date and an explained one.
    final deviceNow = DateTime.now();
    final sameDay = storeNow.year == deviceNow.year &&
        storeNow.month == deviceNow.month &&
        storeNow.day == deviceNow.day;
    final scope = sameDay ? 'Today · $date' : 'Today · $date · store time';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Dashboard',
          style: TextStyle(
            fontSize: 26,
            fontWeight: FontWeight.w800,
            color: t.textPrimary,
            letterSpacing: -0.4,
            height: 1.1,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          scope,
          style: TextStyle(
            fontSize: _metaSize,
            fontWeight: FontWeight.w500,
            color: t.textSecondary,
          ),
        ),
      ],
    );
  }
}

/// The hero tile: today's revenue, with the average order value beneath it.
class RevenueHeroTile extends StatelessWidget {
  const RevenueHeroTile({
    super.key,
    required this.revenue,
    required this.orders,
    this.sparkline,
    this.countFrom,
    this.onTap,
  });

  final double revenue;
  final int orders;

  /// Today's revenue by hour. Null until the first fetch lands, or when the
  /// figures came from cache — the tile reads correctly without it.
  final List<FlSpot>? sparkline;

  /// Passed to [AnimatedCount.from]: 0 during the load moment, null after.
  final num? countFrom;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    // Derived from two figures already on this screen, both for the store's
    // today — a useful number for a store owner, not an estimate.
    final average = orders > 0 ? revenue / orders : null;

    return DashboardTile(
      hero: true,
      onTap: onTap,
      semanticLabel:
          'Revenue today, ${AppFormat.moneyWhole(revenue)}. Open revenue details.',
      padding: const EdgeInsets.fromLTRB(18, 16, 14, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _TileLabel(
            icon: Icons.payments_outlined,
            label: 'Revenue',
            iconColor: t.primary,
            showChevron: onTap != null,
          ),
          const SizedBox(height: 10),
          AnimatedCount(
            value: revenue,
            from: countFrom,
            format: AppFormat.moneyWhole,
            style: TextStyle(
              fontSize: _heroSize,
              fontWeight: FontWeight.w800,
              color: t.textPrimary,
              letterSpacing: -0.8,
              height: 1.05,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            average == null
                ? 'No orders yet today'
                : '${AppFormat.count(orders)} orders · '
                    '${AppFormat.moneyWhole(average)} average order',
            style: TextStyle(
              fontSize: _metaSize,
              fontWeight: FontWeight.w500,
              color: t.textSecondary,
            ),
          ),
          // The strip is reserved from the first frame, not added when the
          // series arrives. Today's shape lands a second or two after the
          // figures do, and a hero tile that grows afterwards shoves every
          // tile below it down — undoing the entrance it just played.
          const SizedBox(height: 10),
          Sparkline(spots: sparkline ?? const [], color: t.primary),
        ],
      ),
    );
  }
}

/// A compact single-figure tile — orders, items sold.
class MetricTile extends StatelessWidget {
  const MetricTile({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    this.countFrom,
    this.onTap,
    this.semanticLabel,
  });

  final IconData icon;
  final String label;
  final int value;
  final num? countFrom;
  final VoidCallback? onTap;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return DashboardTile(
      onTap: onTap,
      semanticLabel: semanticLabel,
      padding: const EdgeInsets.fromLTRB(16, 14, 10, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _TileLabel(
            icon: icon,
            label: label,
            iconColor: t.textSecondary,
            showChevron: onTap != null,
          ),
          const SizedBox(height: 12),
          AnimatedCount(
            value: value,
            from: countFrom,
            format: (v) => AppFormat.count(v.round()),
            style: TextStyle(
              fontSize: _metricSize,
              fontWeight: FontWeight.w800,
              color: t.textPrimary,
              letterSpacing: -0.5,
              height: 1.05,
            ),
          ),
        ],
      ),
    );
  }
}

/// Today's shipping as one tile: how much of today's volume has shipped, as a
/// bar, with the pending/fulfilled split beneath. Replaces three separate boxes
/// that repeated the same scale three times with no relationship between them.
///
/// Colours come from the status-pill system, so "pending" and "fulfilled" are
/// the same amber and green here as on every order and shipment pill.
class ShippingTodayTile extends StatelessWidget {
  const ShippingTodayTile({
    super.key,
    required this.pending,
    required this.fulfilled,
    required this.total,
    this.countFrom,
    this.onTap,
  });

  /// All null while the first fetch is in flight.
  final int? pending;
  final int? fulfilled;
  final int? total;
  final num? countFrom;
  final VoidCallback? onTap;

  bool get _loading => pending == null && fulfilled == null && total == null;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final brightness = Theme.of(context).brightness;
    final done = StatusPill.colorsFor(StatusTone.positive, brightness);
    final waiting = StatusPill.colorsFor(StatusTone.waiting, brightness);

    final tot = total ?? 0;
    final ful = fulfilled ?? 0;
    final pen = pending ?? 0;
    final fulfilledShare = tot > 0 ? (ful / tot).clamp(0.0, 1.0) : 0.0;
    final pendingShare = tot > 0 ? (pen / tot).clamp(0.0, 1.0) : 0.0;

    final meta = TextStyle(
      fontSize: _metaSize,
      fontWeight: FontWeight.w500,
      color: t.textSecondary,
    );

    return DashboardTile(
      onTap: onTap,
      semanticLabel: _loading
          ? 'Shipping today, loading'
          : 'Shipping today: $ful of $tot fulfilled, $pen pending. '
              'Open today\'s shipments.',
      padding: const EdgeInsets.fromLTRB(16, 14, 10, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _TileLabel(
            icon: Icons.local_shipping_outlined,
            label: 'Shipping',
            iconColor: t.textSecondary,
            showChevron: onTap != null,
          ),
          const SizedBox(height: 12),
          if (_loading)
            _BarSkeleton(color: t.textSecondary)
          else if (tot == 0)
            Text('No shipments yet today', style: meta)
          else ...[
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  AnimatedCount(
                    value: ful,
                    from: countFrom,
                    format: (v) => AppFormat.count(v.round()),
                    style: TextStyle(
                      fontSize: _metricSize,
                      fontWeight: FontWeight.w800,
                      color: t.textPrimary,
                      letterSpacing: -0.5,
                      height: 1.05,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'of ${AppFormat.count(tot)} fulfilled',
                      style: meta,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Text(
                    '${(fulfilledShare * 100).round()}%',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: done.fg,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: _SplitBar(
                fulfilledShare: fulfilledShare,
                pendingShare: pendingShare,
                fulfilledColor: done.fg,
                pendingColor: waiting.fg,
                trackColor: t.border.withValues(alpha: 0.45),
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 16,
              runSpacing: 4,
              children: [
                _Legend(
                  color: waiting.fg,
                  text: '${AppFormat.count(pen)} pending',
                ),
                _Legend(
                  color: done.fg,
                  text: '${AppFormat.count(ful)} fulfilled',
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Icon + label row at the top of a tile, with a chevron when it navigates.
class _TileLabel extends StatelessWidget {
  const _TileLabel({
    required this.icon,
    required this.label,
    required this.iconColor,
    required this.showChevron,
  });

  final IconData icon;
  final String label;
  final Color iconColor;
  final bool showChevron;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Row(
      children: [
        Icon(icon, size: 18, color: iconColor),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: _labelSize,
              fontWeight: FontWeight.w600,
              color: t.textSecondary,
              letterSpacing: 0.1,
            ),
          ),
        ),
        if (showChevron)
          Icon(
            Icons.chevron_right_rounded,
            size: 20,
            color: t.textSecondary.withValues(alpha: 0.7),
          ),
      ],
    );
  }
}

/// Fulfilled and pending as proportions of today's total, on one track.
/// Grows from empty on first appearance; afterwards glides between values.
class _SplitBar extends StatelessWidget {
  const _SplitBar({
    required this.fulfilledShare,
    required this.pendingShare,
    required this.fulfilledColor,
    required this.pendingColor,
    required this.trackColor,
  });

  final double fulfilledShare;
  final double pendingShare;
  final Color fulfilledColor;
  final Color pendingColor;
  final Color trackColor;

  static const double _height = 8;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: reduceMotion ? 1 : 0, end: 1),
      duration: const Duration(milliseconds: 900),
      curve: Curves.easeOutCubic,
      builder: (context, grow, _) {
        return ClipRRect(
          borderRadius: BorderRadius.circular(_height / 2),
          child: SizedBox(
            height: _height,
            child: LayoutBuilder(
              builder: (context, box) {
                final w = box.maxWidth;
                final fw = w * fulfilledShare * grow;
                final pw = w * pendingShare * grow;
                return Stack(
                  children: [
                    Positioned.fill(child: ColoredBox(color: trackColor)),
                    AnimatedPositioned(
                      duration: const Duration(milliseconds: 400),
                      curve: Curves.easeOutCubic,
                      left: 0,
                      top: 0,
                      bottom: 0,
                      width: fw,
                      child: ColoredBox(color: fulfilledColor),
                    ),
                    AnimatedPositioned(
                      duration: const Duration(milliseconds: 400),
                      curve: Curves.easeOutCubic,
                      left: fw,
                      top: 0,
                      bottom: 0,
                      width: pw,
                      child: ColoredBox(color: pendingColor),
                    ),
                  ],
                );
              },
            ),
          ),
        );
      },
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.text});

  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          text,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: t.textSecondary,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

/// Placeholder for the shipping bar while its first fetch is in flight —
/// shaped like the content that will replace it, never a zero.
class _BarSkeleton extends StatelessWidget {
  const _BarSkeleton({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    Widget block(double w, double h) => Container(
          width: w,
          height: h,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(h / 2),
          ),
        );
    return Shimmer.fromColors(
      baseColor: color.withValues(alpha: 0.18),
      highlightColor: color.withValues(alpha: 0.06),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          block(150, 24),
          const SizedBox(height: 14),
          block(double.infinity, 8),
          const SizedBox(height: 12),
          block(170, 10),
        ],
      ),
    );
  }
}
