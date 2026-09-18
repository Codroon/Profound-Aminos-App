import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/domain/order_status.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../core/utils/app_format.dart';
import '../../../../widgets/status_pill.dart';

/// One order in a list: who, what, how much, and where it stands.
///
/// The same row everywhere orders are listed (dashboard, orders screen), so
/// an order looks like itself wherever it turns up. Built from the raw
/// WooCommerce map because that is what those lists already hold.
class OrderRow extends StatelessWidget {
  const OrderRow({
    super.key,
    required this.order,
    required this.onTap,
    this.status,
    this.onStatusTap,
    this.statusBusy = false,
    this.highlighted = false,
  });

  final Map<dynamic, dynamic> order;
  final VoidCallback onTap;

  /// Overrides the status in [order], for a list that has just changed it.
  final OrderStatus? status;
  final VoidCallback? onStatusTap;
  final bool statusBusy;

  /// Drawn with an accent ring, for the order a notification pointed at.
  final bool highlighted;

  static String customerName(Map<dynamic, dynamic> order) {
    String read(Object? address) {
      if (address is! Map) return '';
      return '${address['first_name'] ?? ''} ${address['last_name'] ?? ''}'
          .trim();
    }

    final billing = read(order['billing']);
    if (billing.isNotEmpty) return billing;
    final shipping = read(order['shipping']);
    return shipping.isNotEmpty ? shipping : 'Guest';
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final lines = order['line_items'];
    var items = 0;
    for (final l in lines is List ? lines : const []) {
      if (l is Map) items += int.tryParse('${l['quantity'] ?? 0}') ?? 0;
    }
    final created =
        DateTime.tryParse('${order['date_created_gmt'] ?? ''}Z') ??
        DateTime.tryParse('${order['date_created'] ?? ''}');
    final current = status ?? OrderStatus.fromApi(order['status']?.toString());
    final meta = [
      '#${order['number'] ?? order['id'] ?? ''}',
      if (items > 0) '$items ${items == 1 ? 'item' : 'items'}',
      if (created != null) AppFormat.relativeCompact(created),
    ].join(' · ');

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        borderRadius: BorderRadius.circular(14),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 250),
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            color: highlighted ? t.primary.withValues(alpha: 0.10) : null,
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      customerName(order),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.1,
                        color: t.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: t.textSecondary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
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
                      letterSpacing: -0.2,
                      color: t.textPrimary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: 5),
                  statusBusy
                      ? SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: t.textSecondary,
                        ),
                      )
                      : StatusPill.order(
                        current,
                        dense: true,
                        onTap: onStatusTap,
                      ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
