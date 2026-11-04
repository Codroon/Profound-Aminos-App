import 'package:flutter/material.dart';
import 'package:woo_management_app/core/domain/order_status.dart';
import 'package:woo_management_app/core/routes/routes_name.dart';
import 'package:woo_management_app/core/services/woocommerce_service.dart';
import 'package:woo_management_app/core/theme/app_tokens.dart';
import 'package:woo_management_app/core/utils/app_format.dart';
import 'package:woo_management_app/features/orders/presentation/widgets/order_row.dart';
import 'package:woo_management_app/widgets/status_pill.dart';

import 'support_sheet.dart';

/// The customer's recent orders, one line under the conversation header, so
/// "my order from last week" is a tap away instead of a scroll through the
/// whole order list. Looked up by the email on the ticket.
class CustomerOrdersStrip extends StatefulWidget {
  const CustomerOrdersStrip({
    super.key,
    required this.email,
    required this.customerName,
    this.service,
  });

  final String? email;
  final String customerName;

  /// Injectable for tests; the real service otherwise.
  final WooCommerceService? service;

  static const int limit = 5;

  @override
  State<CustomerOrdersStrip> createState() => _CustomerOrdersStripState();
}

class _CustomerOrdersStripState extends State<CustomerOrdersStrip> {
  late final WooCommerceService _service =
      widget.service ?? WooCommerceService();

  List<Map>? _orders;
  bool _loading = false;
  bool _failed = false;

  String get _email => (widget.email ?? '').trim();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(CustomerOrdersStrip old) {
    super.didUpdateWidget(old);
    if ((old.email ?? '').trim() != _email) _load();
  }

  Future<void> _load() async {
    if (_email.isEmpty) return;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final found = await _service.searchOrders(
        _email,
        perPage: CustomerOrdersStrip.limit,
      );
      if (!mounted) return;
      setState(() {
        _orders = [for (final o in found) if (o is Map) o];
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _failed = true;
        _loading = false;
      });
    }
  }

  void _openSearch() =>
      Navigator.pushNamed(context, RouteNames.orderSearch, arguments: _email);

  void _openOrder(Map order) => Navigator.pushNamed(
    context,
    RouteNames.orderDetail,
    arguments: order['id'],
  );

  void _showAll() {
    final orders = _orders ?? const [];
    SupportSheet.show(
      context,
      child: SupportSheet(
        title: 'Orders from ${widget.customerName}',
        subtitle: _email,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final o in orders)
              OrderRow(
                order: o,
                onTap: () {
                  Navigator.pop(context);
                  _openOrder(o);
                },
              ),
            const SizedBox(height: 4),
            TextButton.icon(
              onPressed: () {
                Navigator.pop(context);
                _openSearch();
              },
              icon: const Icon(Icons.search_rounded, size: 18),
              label: const Text('Search all orders'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_email.isEmpty) return const SizedBox.shrink();
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;

    final Widget body;
    final VoidCallback? onTap;
    if (_loading) {
      body = _Line(
        icon: Icons.shopping_bag_outlined,
        text: 'Looking up orders',
        muted: true,
      );
      onTap = null;
    } else if (_failed) {
      body = _Line(
        icon: Icons.shopping_bag_outlined,
        text: 'Could not load orders. Tap to retry.',
        muted: true,
      );
      onTap = _load;
    } else if (_orders == null || _orders!.isEmpty) {
      body = _Line(
        icon: Icons.shopping_bag_outlined,
        text: 'No orders under this email. Search by name',
        muted: true,
        trailing: Icon(Icons.chevron_right_rounded, color: t.textSecondary),
      );
      onTap = () => Navigator.pushNamed(
        context,
        RouteNames.orderSearch,
        arguments: widget.customerName,
      );
    } else {
      final latest = _orders!.first;
      final more = _orders!.length - 1;
      final created =
          DateTime.tryParse('${latest['date_created_gmt'] ?? ''}Z') ??
          DateTime.tryParse('${latest['date_created'] ?? ''}');
      final status = OrderStatus.fromApi(latest['status']?.toString());
      body = Row(
        children: [
          Icon(Icons.shopping_bag_outlined, size: 18, color: t.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '#${latest['number'] ?? latest['id']}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  TextSpan(
                    text:
                        '  ${AppFormat.moneyFromString(latest['total']?.toString())}'
                        '${created == null ? '' : ' · ${AppFormat.relativeCompact(created)}'}'
                        '${more > 0 ? ' · +$more more' : ''}',
                  ),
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
      onTap = more > 0 ? _showAll : () => _openOrder(latest);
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
