import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:woo_management_app/core/routes/routes_name.dart';
import 'package:woo_management_app/core/theme/app_tokens.dart';
import 'package:woo_management_app/features/orders/presentation/widgets/order_row.dart';

import '../../../analytics/bloc/analytics_bloc.dart';
import '../../../analytics/bloc/analytics_state.dart';

/// The newest orders, on the dashboard.
///
/// A tile like the others (same surface, border and label) holding the same
/// rows the orders screen uses. A row opens its order; the label opens the
/// full list.
class CurrentOrdersWidget extends StatelessWidget {
  final List<dynamic> cachedOrders;

  const CurrentOrdersWidget({super.key, this.cachedOrders = const []});

  static const int _shown = 5;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 6, 12, 8),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: t.border.withValues(alpha: dark ? 0.55 : 0.75),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () => Navigator.pushNamed(context, RouteNames.wooAllOrders),
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                children: [
                  Icon(
                    Icons.receipt_long_outlined,
                    size: 18,
                    color: t.textSecondary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Latest orders',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: t.textSecondary,
                      ),
                    ),
                  ),
                  Text(
                    'See all',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: t.primary,
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, size: 20, color: t.primary),
                ],
              ),
            ),
          ),
          BlocBuilder<AnalyticsBloc, AnalyticsState>(
            builder: (context, state) {
              final List<dynamic> orders =
                  state is AnalyticsLoaded
                      ? state.allOrders.take(_shown).toList()
                      : cachedOrders.take(_shown).toList();
              if (orders.isNotEmpty) return _rows(context, orders);
              if (state is AnalyticsLoaded) {
                return const _Quiet('No orders yet.');
              }
              if (state is AnalyticsError) {
                return const _Quiet('Orders are unavailable right now.');
              }
              return const _Skeleton();
            },
          ),
        ],
      ),
    );
  }

  Widget _rows(BuildContext context, List<dynamic> orders) {
    final t = context.tokens;
    return Column(
      children: [
        for (var i = 0; i < orders.length; i++) ...[
          if (i > 0)
            Divider(
              height: 1,
              thickness: 1,
              color: t.border.withValues(alpha: 0.5),
            ),
          if (orders[i] is Map)
            OrderRow(
              order: orders[i] as Map,
              onTap:
                  () => Navigator.pushNamed(
                    context,
                    RouteNames.orderDetail,
                    arguments: (orders[i] as Map)['id'],
                  ),
            ),
        ],
      ],
    );
  }
}

class _Quiet extends StatelessWidget {
  const _Quiet(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 22),
      child: Center(
        child: Text(
          text,
          style: TextStyle(fontSize: 13.5, color: t.textSecondary),
        ),
      ),
    );
  }
}

/// Bars in the shape of the rows to come, so the tile keeps its height.
class _Skeleton extends StatelessWidget {
  const _Skeleton();

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    Widget bar(double w, double h) => Container(
      width: w,
      height: h,
      decoration: BoxDecoration(
        color: t.textSecondary.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(h / 2),
      ),
    );
    return Column(
      children: [
        for (var i = 0; i < 3; i++)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 13),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      bar(120, 12),
                      const SizedBox(height: 8),
                      bar(90, 9),
                    ],
                  ),
                ),
                bar(56, 12),
              ],
            ),
          ),
      ],
    );
  }
}
