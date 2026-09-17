import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/domain/order_status.dart';
import '../core/theme/app_colors.dart';
import 'status_pill.dart';

/// Lets an admin change an order's status.
///
/// Opens as a bottom sheet from the status pill, so the control lives where the
/// information already is rather than behind a separate edit screen.
///
/// Returns the chosen [OrderStatus], or null if dismissed. Confirmation for
/// destructive transitions happens here, inside the sheet, so the caller only
/// ever receives a decision the admin actually meant.
class OrderStatusSheet extends StatelessWidget {
  final int orderId;
  final OrderStatus current;

  const OrderStatusSheet({
    super.key,
    required this.orderId,
    required this.current,
  });

  static Future<OrderStatus?> show(
    BuildContext context, {
    required int orderId,
    required OrderStatus current,
  }) {
    return showModalBottomSheet<OrderStatus>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => OrderStatusSheet(orderId: orderId, current: current),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.cardDark,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        ),
        padding: const EdgeInsets.only(bottom: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.greyB3.withValues(alpha: .4),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Order status',
                          style: TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Order #$orderId',
                          style: TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                  StatusPill(
                    label: current.shortLabel,
                    tone: current.tone,
                    dense: true,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            ...OrderStatus.selectable.map((s) => _row(context, s)),
            const SizedBox(height: 6),
          ],
        ),
      ),
    );
  }

  Widget _row(BuildContext context, OrderStatus status) {
    final isCurrent = status == current;
    return InkWell(
      onTap:
          isCurrent
              ? null
              : () async {
                HapticFeedback.selectionClick();
                if (status.needsConfirmation) {
                  final ok = await _confirm(context, status);
                  if (!ok) return;
                }
                if (context.mounted) Navigator.of(context).pop(status);
              },
      child: Opacity(
        opacity: isCurrent ? .55 : 1,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
          child: Row(
            children: [
              StatusPill(label: status.label, tone: status.tone),
              const Spacer(),
              if (isCurrent)
                Text(
                  'Current',
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                )
              else if (status.needsConfirmation)
                Icon(
                  Icons.warning_amber_rounded,
                  size: 17,
                  color: AppColors.warning,
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// WooCommerce can email the customer and restock items on these transitions,
  /// so a mistap shouldn't be enough to trigger one.
  Future<bool> _confirm(BuildContext context, OrderStatus status) async {
    final result = await showDialog<bool>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            backgroundColor: AppColors.cardDark,
            title: Text(
              'Mark as ${status.label.toLowerCase()}?',
              style: TextStyle(color: AppColors.textPrimary, fontSize: 17),
            ),
            content: Text(
              'Order #$orderId will be set to ${status.label.toLowerCase()}. '
              'Depending on your store settings this may email the customer and '
              'restore stock.',
              style: TextStyle(color: AppColors.textSecondary, fontSize: 14),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: Text(
                  'Cancel',
                  style: TextStyle(color: AppColors.textSecondary),
                ),
              ),
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: Text(
                  'Confirm',
                  style: TextStyle(
                    color: AppColors.error,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
    );
    return result ?? false;
  }
}
