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
          _Toolbar(
            hide: _hideFailed,
            failedCount: summary.failedOrCancelled,
            onHideChanged: (v) {
              HapticFeedback.selectionClick();
              setState(() => _hideFailed = v);
            },
            onSearch: widget.onSearch,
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

/// The two things to do with the list, side by side under the summary: set
/// failed and cancelled attempts aside, or search every order in the store.
class _Toolbar extends StatelessWidget {
  const _Toolbar({
    required this.hide,
    required this.failedCount,
    required this.onHideChanged,
    required this.onSearch,
  });

  final bool hide;
  final int failedCount;
  final ValueChanged<bool> onHideChanged;
  final VoidCallback onSearch;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: LayoutBuilder(
        builder: (context, box) {
          // Narrow phones get the short label so both fit on one line.
          final searchLabel =
              box.maxWidth < 360 ? 'Search all' : 'Search all orders';
          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              if (failedCount == 0) const Spacer(),
              if (failedCount > 0)
                Flexible(
                  child: _Pill(
                    icon:
                        hide
                            ? Icons.visibility_off_rounded
                            : Icons.filter_list_rounded,
                    label:
                        hide
                            ? 'Failed & cancelled hidden'
                            : 'Hide failed & cancelled',
                    count: failedCount,
                    active: hide,
                    semanticsLabel:
                        hide
                            ? 'Show the $failedCount failed and cancelled orders'
                            : 'Hide the $failedCount failed and cancelled orders',
                    onTap: () => onHideChanged(!hide),
                  ),
                ),
              const SizedBox(width: 8),
              _Pill(
                icon: Icons.search_rounded,
                label: searchLabel,
                color: t.primary,
                semanticsLabel: 'Search all orders',
                onTap: onSearch,
              ),
            ],
          );
        },
      ),
    );
  }
}

/// A slim rounded control, the same height for the toggle and the search so
/// the two read as one toolbar.
class _Pill extends StatelessWidget {
  const _Pill({
    required this.icon,
    required this.label,
    required this.onTap,
    required this.semanticsLabel,
    this.count,
    this.active = false,
    this.color,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final String semanticsLabel;
  final int? count;
  final bool active;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fg = active ? t.primary : (color ?? t.textSecondary);
    final shape = StadiumBorder(
      side: BorderSide(
        color:
            active
                ? t.primary.withValues(alpha: 0.55)
                : t.border.withValues(alpha: dark ? 0.7 : 0.9),
      ),
    );
    return Semantics(
      button: true,
      toggled: count == null ? null : active,
      label: semanticsLabel,
      excludeSemantics: true,
      child: Material(
        color:
            active
                ? t.primary.withValues(alpha: dark ? 0.18 : 0.10)
                : Colors.transparent,
        shape: shape,
        child: InkWell(
          customBorder: shape,
          onTap: onTap,
          child: Container(
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 11),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 16, color: fg),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: fg,
                    ),
                  ),
                ),
                if (count != null) ...[
                  const SizedBox(width: 6),
                  Container(
                    constraints: const BoxConstraints(minWidth: 20),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: fg.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '$count',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: fg,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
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
  const _Footer({required this.history, required this.hidingAll});

  final CustomerOrderHistory history;
  final bool hidingAll;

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
      padding: const EdgeInsets.only(top: 18, bottom: 8),
      child: status,
    );
  }
}
