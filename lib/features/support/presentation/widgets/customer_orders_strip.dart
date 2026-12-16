import 'package:flutter/material.dart';
import 'package:woo_management_app/core/di/injection_container.dart';
import 'package:woo_management_app/core/domain/order_status.dart';
import 'package:woo_management_app/core/routes/routes_name.dart';
import 'package:woo_management_app/core/theme/app_tokens.dart';
import 'package:woo_management_app/core/utils/app_format.dart';
import 'package:woo_management_app/features/store/data/woo_api_client.dart';
import 'package:woo_management_app/widgets/status_pill.dart';

import '../../data/customer_order_history.dart';
import '../../domain/order_history.dart';
import 'customer_orders_sheet.dart';

/// The customer's orders, one line under the conversation header, looked up
/// by the email on the ticket.
///
/// The line leads with the newest order that went through, not the newest
/// attempt: a customer who tried a card three times this week and paid last
/// week is asking about last week's order. Failed attempts since then are
/// counted next to it. Tapping opens the whole history.
class CustomerOrdersStrip extends StatefulWidget {
  const CustomerOrdersStrip({
    super.key,
    required this.email,
    required this.customerName,
    this.source,
  });

  final String? email;
  final String customerName;

  /// Injectable for tests; WooCommerce otherwise.
  final CustomerOrdersSource? source;

  @override
  State<CustomerOrdersStrip> createState() => _CustomerOrdersStripState();
}

class _CustomerOrdersStripState extends State<CustomerOrdersStrip> {
  CustomerOrderHistory? _history;

  String get _email => (widget.email ?? '').trim();

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(CustomerOrdersStrip old) {
    super.didUpdateWidget(old);
    if ((old.email ?? '').trim() != _email) _start();
  }

  @override
  void dispose() {
    _history?.dispose();
    super.dispose();
  }

  void _start() {
    _history?.dispose();
    _history = null;
    if (_email.isEmpty) return;
    final history = CustomerOrderHistory(
      email: _email,
      source: widget.source ?? WooCustomerOrdersSource(sl<WooApiClient>()),
    );
    _history = history;
    history.loadMore();
  }

  void _openSearch(String query) =>
      Navigator.pushNamed(context, RouteNames.orderSearch, arguments: query);

  void _openOrder(Map order) => Navigator.pushNamed(
    context,
    RouteNames.orderDetail,
    arguments: order['id'],
  );

  void _showAll(CustomerOrderHistory history) {
    CustomerOrdersSheet.show(
      context,
      history: history,
      customerName: widget.customerName,
      onOpenOrder: (o) {
        Navigator.pop(context);
        _openOrder(o);
      },
      onSearch: () {
        Navigator.pop(context);
        _openSearch(_email);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final history = _history;
    if (history == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: history,
      builder: (context, _) => _strip(context, history),
    );
  }

  Widget _strip(BuildContext context, CustomerOrderHistory h) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final orders = h.orders;

    final Widget body;
    final VoidCallback? onTap;
    if (orders.isEmpty && (h.loading || !h.started)) {
      body = const _Line(
        icon: Icons.shopping_bag_outlined,
        text: 'Looking up orders',
        muted: true,
      );
      onTap = null;
    } else if (orders.isEmpty && h.failed) {
      body = const _Line(
        icon: Icons.shopping_bag_outlined,
        text: 'Could not load orders. Tap to retry.',
        muted: true,
      );
      onTap = h.refresh;
    } else if (orders.isEmpty) {
      body = _Line(
        icon: Icons.shopping_bag_outlined,
        text: 'No orders under this email. Search by name',
        muted: true,
        trailing: Icon(Icons.chevron_right_rounded, color: t.textSecondary),
      );
      onTap = () => _openSearch(widget.customerName);
    } else {
      final lead = OrderHistory.headline(orders)!;
      final order = lead.order;
      final count = h.count;
      final created =
          DateTime.tryParse('${order['date_created_gmt'] ?? ''}Z') ??
          OrderHistory.placedAt(order);
      final status = OrderStatus.fromApi(order['status']?.toString());
      final danger = StatusPill.colorsFor(
        StatusTone.danger,
        Theme.of(context).brightness,
      );
      body = Row(
        children: [
          Icon(Icons.shopping_bag_outlined, size: 18, color: t.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '#${order['number'] ?? order['id']}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  TextSpan(
                    text:
                        '  ${AppFormat.moneyFromString(order['total']?.toString())}'
                        '${created == null ? '' : ' · ${AppFormat.relativeCompact(created)}'}',
                  ),
                  if (lead.failedAfter > 0) ...[
                    const TextSpan(text: ' · '),
                    TextSpan(
                      text: '${lead.failedAfter} failed since',
                      style: TextStyle(
                        color: danger.fg,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  if (count > 1) TextSpan(text: ' · $count orders'),
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, color: t.textPrimary),
            ),
          ),
          const SizedBox(width: 8),
          StatusPill.order(status, dense: true),
          Icon(Icons.chevron_right_rounded, color: t.textSecondary),
        ],
      );
      onTap =
          count > 1 || lead.failedAfter > 0
              ? () => _showAll(h)
              : () => _openOrder(order);
    }

    return Material(
      color: t.surface,
      child: InkWell(
        onTap: onTap,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: t.border.withValues(alpha: dark ? 0.55 : 0.8),
              ),
            ),
          ),
          child: body,
        ),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({
    required this.icon,
    required this.text,
    this.muted = false,
    this.trailing,
  });

  final IconData icon;
  final String text;
  final bool muted;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final color = muted ? t.textSecondary : t.textPrimary;
    return Row(
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 13, color: color),
          ),
        ),
        if (trailing != null) trailing!,
      ],
    );
  }
}
