import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../../../core/domain/order_status.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../core/utils/app_format.dart';
import '../../../../widgets/status_pill.dart';
import '../../data/customer_order_history.dart';
import '../../domain/order_history.dart';
import 'support_sheet.dart';

/// Every order a customer has placed, from the ticket, without leaving for
/// WooCommerce.
///
/// Loads the whole history behind the first page, groups it by month, and
/// can set failed and cancelled payment attempts aside with one tap, so the
/// order that went through two weeks ago isn't buried under this week's
/// declined cards.
class CustomerOrdersSheet extends StatefulWidget {
  const CustomerOrdersSheet({
    super.key,
    required this.history,
    required this.customerName,
    required this.onOpenOrder,
    required this.onSearch,
    this.controller,
  });

  final CustomerOrderHistory history;
  final String customerName;
  final ValueChanged<Map> onOpenOrder;
  final VoidCallback onSearch;
  final ScrollController? controller;

  static Future<void> show(
    BuildContext context, {
    required CustomerOrderHistory history,
    required String customerName,
    required ValueChanged<Map> onOpenOrder,
    required VoidCallback onSearch,
  }) => SupportSheet.showTall<void>(
    context,
    initialSize: 0.85,
    builder:
        (_, controller) => CustomerOrdersSheet(
          history: history,
          customerName: customerName,
          onOpenOrder: onOpenOrder,
          onSearch: onSearch,
          controller: controller,
        ),
  );

  @override
  State<CustomerOrdersSheet> createState() => _CustomerOrdersSheetState();
}

class _CustomerOrdersSheetState extends State<CustomerOrdersSheet> {
  bool _hideFailed = false;

  @override
  void initState() {
    super.initState();
    widget.history.loadAll();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.history,
      builder: (context, _) {
        final h = widget.history;
        final all = h.orders;
        final summary = OrderHistory.summarize(all);
        final shown =
            _hideFailed
                ? [
                  for (final o in all)
                    if (!OrderHistory.didNotGoThrough(o)) o,
                ]
                : all;
        final groups = OrderHistory.byMonth(shown);

        final items = <Widget>[
          _Summary(summary: summary, history: h),
          if (summary.failedOrCancelled > 0)
            _FilterRow(
              hide: _hideFailed,
              hiddenCount: summary.failedOrCancelled,
              shown: shown.length,
              total: all.length,
              onChanged: (v) {
                HapticFeedback.selectionClick();
                setState(() => _hideFailed = v);
              },
            ),
          for (final g in groups) ...[
            _MonthHeader(label: g.label, count: g.orders.length),
            for (final o in g.orders)
              _HistoryRow(
                key: ValueKey('order-${o['id']}'),
                order: o,
                onTap: () => widget.onOpenOrder(o),
              ),
          ],
          _Footer(
            history: h,
            hidingAll: _hideFailed && shown.isEmpty && all.isNotEmpty,
            onSearch: widget.onSearch,
          ),
        ];

        return SupportSheet(
          title: 'Orders from ${widget.customerName}',
          subtitle: h.email,
          fill: true,
          child: ListView.builder(
            controller: widget.controller,
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            itemCount: items.length,
            itemBuilder: (_, i) => items[i],
          ),
        );
      },
    );
  }
}

/// Spent, orders, failed attempts: the customer at a glance.
class _Summary extends StatelessWidget {
  const _Summary({required this.summary, required this.history});

  final OrderHistorySummary summary;
  final CustomerOrderHistory history;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final danger =
        StatusPill.colorsFor(StatusTone.danger, Theme.of(context).brightness);
    final first = summary.firstOrderAt;
    final caption =
        !history.complete
            ? (history.failed
                ? 'Some older orders could not be loaded yet.'
                : 'Adding up older orders…')
            : first == null
            ? null
            : 'Customer since ${DateFormat('MMMM y').format(first)}';

    Widget stat(String value, String label, {Color? color}) => Expanded(
      child: Column(
        children: [
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
              color: color ?? t.textPrimary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11.5, color: t.textSecondary),
          ),
        ],
      ),
    );
    Widget divider() => Container(
      width: 1,
      height: 30,
      color: t.border.withValues(alpha: dark ? 0.5 : 0.7),
    );

    return Container(
      margin: const EdgeInsets.only(top: 4, bottom: 10),
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 10),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: t.border.withValues(alpha: dark ? 0.5 : 0.7)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              stat(AppFormat.moneyWhole(summary.spent), 'Spent'),
              divider(),
              stat(
                AppFormat.count(history.count),
                history.count == 1 ? 'Order' : 'Orders',
              ),
              divider(),
              stat(
                AppFormat.count(summary.failedOrCancelled),
                'Failed or cancelled',
                color: summary.failedOrCancelled > 0 ? danger.fg : null,
              ),
            ],
          ),
          if (caption != null) ...[
            const SizedBox(height: 8),
            Text(
              caption,
              style: TextStyle(fontSize: 12, color: t.textSecondary),
            ),
          ],
        ],
      ),
    );
  }
}

class _FilterRow extends StatelessWidget {
  const _FilterRow({
    required this.hide,
    required this.hiddenCount,
    required this.shown,
    required this.total,
    required this.onChanged,
  });

  final bool hide;
  final int hiddenCount;
  final int shown;
  final int total;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Row(
        children: [
          // Flexible so a large text setting shortens the label instead of
          // pushing the row off screen.
          Flexible(
            child: FilterChip(
              label: Text(
                'Hide failed and cancelled ($hiddenCount)',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              selected: hide,
              onSelected: onChanged,
              showCheckmark: true,
              visualDensity: VisualDensity.compact,
            ),
          ),
          if (hide) ...[
            const SizedBox(width: 8),
            Text(
              'Showing $shown of $total',
              style: TextStyle(fontSize: 12, color: t.textSecondary),
            ),
          ],
        ],
      ),
    );
  }
}

class _MonthHeader extends StatelessWidget {
  const _MonthHeader({required this.label, required this.count});

  final String label;
  final int count;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 16, 4, 4),
      child: Text(
        label.isEmpty ? 'Date not known · $count' : '$label · $count',
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.2,
          color: t.textSecondary,
        ),
      ),
    );
  }
}

/// One order in the history: number, day, how it was paid, what was in it,
/// the total and where it stands. A failed or cancelled attempt is drawn
/// quieter, so the orders that went through stand out.
class _HistoryRow extends StatelessWidget {
  const _HistoryRow({super.key, required this.order, required this.onTap});

  final Map order;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final placed = OrderHistory.placedAt(order);
    final payment = (order['payment_method_title']?.toString() ?? '').trim();
    final items = OrderHistory.items(order);
    final quiet = OrderHistory.didNotGoThrough(order);
    final status = OrderStatus.fromApi(order['status']?.toString());
    final top = [
      if (placed != null) OrderHistory.day(placed),
      if (payment.isNotEmpty) payment,
    ].join(' · ');

    final row = Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.fromLTRB(4, 10, 4, 10),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: t.border.withValues(alpha: dark ? 0.35 : 0.5),
              ),
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: '#${order['number'] ?? order['id'] ?? ''}',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: t.textPrimary,
                            ),
                          ),
                          if (top.isNotEmpty)
                            TextSpan(
                              text: '  ·  $top',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: t.textSecondary,
                              ),
                            ),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (items.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        items,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: t.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    AppFormat.moneyFromString(order['total']?.toString()),
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: t.textPrimary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: 5),
                  StatusPill.order(status, dense: true),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    return quiet ? Opacity(opacity: 0.6, child: row) : row;
  }
}

class _Footer extends StatelessWidget {
  const _Footer({
    required this.history,
    required this.hidingAll,
    required this.onSearch,
  });

  final CustomerOrderHistory history;
  final bool hidingAll;
  final VoidCallback onSearch;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final h = history;
    final style = TextStyle(fontSize: 12.5, color: t.textSecondary);

    Widget status;
    if (h.loading) {
      status = Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: t.textSecondary,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            h.orders.isEmpty ? 'Looking up orders…' : 'Loading older orders…',
            style: style,
          ),
        ],
      );
    } else if (h.failed) {
      status = TextButton.icon(
        onPressed: h.loadAll,
        icon: const Icon(Icons.refresh_rounded, size: 18),
        label: Text(
          h.orders.isEmpty
              ? 'Could not load orders. Try again'
              : 'Could not load older orders. Try again',
        ),
      );
    } else if (h.orders.isEmpty) {
      status = Text(
        'No orders billed to this email.',
        textAlign: TextAlign.center,
        style: style,
      );
    } else if (hidingAll) {
      status = Text(
        'Every order under this email failed or was cancelled.',
        textAlign: TextAlign.center,
        style: style,
      );
    } else {
      status = Text(
        h.count == 1
            ? 'That is the only order billed to this email.'
            : 'That is every order billed to this email.',
        textAlign: TextAlign.center,
        style: style,
      );
    }

    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Column(
        children: [
          status,
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: onSearch,
            icon: const Icon(Icons.search_rounded, size: 18),
            label: const Text('Search all orders'),
          ),
        ],
      ),
    );
  }
}
