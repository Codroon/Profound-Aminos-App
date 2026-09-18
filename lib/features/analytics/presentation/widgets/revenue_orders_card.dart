import 'package:flutter/material.dart';
import 'package:woo_management_app/core/routes/routes_name.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:gap/gap.dart';
import 'package:woo_management_app/core/theme/app_colors.dart';
import 'package:woo_management_app/core/utils/store_time.dart';
import 'package:woo_management_app/widgets/app_reusable_text.dart';
import 'package:woo_management_app/widgets/animated_dots.dart';
import '../../bloc/analytics_bloc.dart';
import 'package:woo_management_app/core/domain/date_window.dart';
import 'package:woo_management_app/widgets/date_filter_pill.dart';

class RevenueOrdersCard extends StatefulWidget {
  const RevenueOrdersCard({super.key});

  @override
  State<RevenueOrdersCard> createState() => _RevenueOrdersCardState();
}

class _RevenueOrdersCardState extends State<RevenueOrdersCard> {
  DateWindow _window = const DateWindow.of(DatePreset.today);

  // Keyed by window instead of by a fixed enum, so these can no longer be
  // seeded up front: a custom range is a key nobody knew about at build time.
  final Map<DateWindow, List<dynamic>> _ordersMap = {};
  final Map<DateWindow, int> _pageMap = {};
  final Map<DateWindow, bool> _loadingMap = {};
  final Map<DateWindow, bool> _hasMoreMap = {};

  List<dynamic> _ordersFor(DateWindow w) => _ordersMap[w] ??= <dynamic>[];
  int _pageFor(DateWindow w) => _pageMap[w] ?? 1;
  bool _loadingFor(DateWindow w) => _loadingMap[w] ?? false;
  bool _hasMoreFor(DateWindow w) => _hasMoreMap[w] ?? true;

  @override
  void initState() {
    super.initState();
    // Load today up front; other windows fetch the first time they're picked.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _refresh(_window);
    });
  }

  /// Switch to [p] and reload its latest orders from scratch (resets the
  /// pagination cursor). Called on every chip tap so the list always reflects
  /// fresh data for the selected filter.
  void _selectWindow(DateWindow w) {
    if (_window == w) return;
    setState(() => _window = w);
    _refresh(w);
  }

  /// Clear the cached page for [p] and fetch the first page again.
  Future<void> _refresh(DateWindow w) async {
    setState(() {
      _ordersFor(w).clear();
      _pageMap[w] = 1;
      _hasMoreMap[w] = true;
      _loadingMap[w] = false;
    });
    await _fetchOrders(w);
  }

  // ── Date Range ────────────────────────────────────────────────────────────

  (String after, String before) _getRange(DateWindow w) {
    // Store wall-clock + offset so day boundaries match how WooCommerce
    // evaluates `after`/`before`. The window resolves its own bounds on read,
    // so a preset held across midnight still means what it says.
    final now = StoreTime.now();
    final tz = StoreTime.offsetSuffix;
    final pad = (int v) => v.toString().padLeft(2, '0');

    final start = w.after ?? DateTime(now.year - 15, 1, 1);
    final end = w.before ?? now;
    final afterStr =
        "${start.year}-${pad(start.month)}-${pad(start.day)}T00:00:00$tz";
    final beforeStr =
        "${end.year}-${pad(end.month)}-${pad(end.day)}T23:59:59$tz";
    return (afterStr, beforeStr);
  }

  // ── Fetch Logic ──────────────────────────────────────────────────────────

  Future<void> _fetchOrders(DateWindow w) async {
    if (_loadingFor(w) || !_hasMoreFor(w)) return;

    setState(() => _loadingMap[w] = true);

    try {
      // Capture the repository before awaiting so we don't touch `context`
      // across an async gap.
      final repo = context.read<AnalyticsBloc>().repository;
      await StoreTime.ensureLoaded();
      final (after, before) = _getRange(w);

      final results = await repo.getOrdersByDateRange(
        after: after,
        before: before,
        page: _pageFor(w),
        perPage: 10,
      );

      if (mounted) {
        setState(() {
          _ordersFor(w).addAll(results);
          _loadingMap[w] = false;
          if (results.length < 10) {
            _hasMoreMap[w] = false;
          } else {
            _pageMap[w] = _pageFor(w) + 1;
          }
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loadingMap[w] = false;
          _hasMoreMap[w] = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final orders = _ordersFor(_window);
    final isLoading = _loadingFor(_window);
    final hasMore = _hasMoreFor(_window);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.cardDark,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── Header ─────────────────────────────────────────────────────────
          Row(
            children: [
              Icon(
                Icons.shopping_bag_outlined,
                color: AppColors.primary,
                size: 20,
              ),
              const Gap(8),
              AppReusableText(
                text: 'Orders',
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: AppColors.textPrimary,
              ),
            ],
          ),
          const Gap(16),

          // ── Date filter ───────────────────────────────────────────────────
          // The shared pill in place of four chips: same presets, plus the rest
          // of the app's, plus custom ranges.
          Align(
            alignment: Alignment.centerLeft,
            child: DateFilterPill(selected: _window, onChanged: _selectWindow),
          ),
          const Gap(20),

          // ── Orders list ────────────────────────────────────────────────────
          if (orders.isEmpty && !isLoading)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Center(
                child: Column(
                  children: [
                    Icon(
                      Icons.shopping_bag_outlined,
                      color: AppColors.textSecondary.withValues(alpha: 0.35),
                      size: 40,
                    ),
                    const Gap(8),
                    AppReusableText(
                      text: 'No orders for this period',
                      color: AppColors.textSecondary,
                      fontSize: 13,
                      textAlignment: TextAlign.center,
                    ),
                  ],
                ),
              ),
            )
          else ...[
            ...orders.map((o) => _OrderRow(order: o)),

            // ── Load More / Spinner ─────────────────────────────────────────
            if (isLoading)
              const Center(
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: AnimatedDots(dotSize: 10, spacing: 6),
                ),
              )
            else if (hasMore)
              GestureDetector(
                onTap: () => _fetchOrders(_window),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: AppColors.primary.withValues(alpha: 0.25),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      AppReusableText(
                        text: 'Load More',
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.primary,
                      ),
                      const Gap(6),
                      Icon(
                        Icons.keyboard_arrow_down_rounded,
                        color: AppColors.primary,
                        size: 18,
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

// ── Order row ─────────────────────────────────────────────────────────────────

class _OrderRow extends StatelessWidget {
  final Map<String, dynamic> order;
  const _OrderRow({required this.order});

  Color _statusColor(String status) {
    switch (status.toLowerCase()) {
      case 'completed':
        return const Color(0xFF4CAF50);
      case 'processing':
        return const Color(0xFF2196F3);
      case 'pending':
        return const Color(0xFFFFC107);
      case 'refunded':
      case 'cancelled':
        return const Color(0xFFF44336);
      default:
        return AppColors.textSecondary;
    }
  }

  @override
  Widget build(BuildContext context) {
    final id = order['id']?.toString() ?? '-';
    final status = order['status']?.toString() ?? 'unknown';
    final total =
        '\$${double.tryParse(order['total']?.toString() ?? '0')?.toStringAsFixed(2) ?? '0.00'}';
    final dateStr = order['date_created'] as String? ?? '';
    final date = DateTime.tryParse(dateStr);
    final dateLabel =
        date != null ? '${date.day}/${date.month}/${date.year}' : '-';
    final billing = order['billing'] as Map? ?? {};
    final name =
        '${billing['first_name'] ?? ''} ${billing['last_name'] ?? ''}'.trim();

    return InkWell(
      onTap:
          () => Navigator.pushNamed(
            context,
            RouteNames.orderDetail,
            arguments: order['id'],
          ),
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Center(
                child: AppReusableText(
                  text: '#$id',
                  fontSize: 9,
                  fontWeight: FontWeight.w700,
                  color: AppColors.primary,
                ),
              ),
            ),
            const Gap(12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppReusableText(
                    text: name.isEmpty ? 'Order #$id' : name,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                    maxLines: 1,
                  ),
                  const Gap(3),
                  AppReusableText(
                    text: dateLabel,
                    fontSize: 11,
                    color: AppColors.textSecondary,
                  ),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                AppReusableText(
                  text: total,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
                const Gap(3),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: _statusColor(status).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: AppReusableText(
                    text: status[0].toUpperCase() + status.substring(1),
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: _statusColor(status),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
