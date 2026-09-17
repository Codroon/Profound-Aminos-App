import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/domain/order_status.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../core/utils/app_format.dart';
import '../../../../widgets/status_pill.dart';
import '../../models/app_notification.dart';

/// What kind of thing an alert is about, from its push `type`.
///
/// Drives the glyph and the colour, which come from the same palette the
/// status pills use — an order alert is the same blue as a processing order,
/// a delivery the same green as a fulfilled shipment.
enum AlertKind { order, refund, shipment, delivered, support, other }

AlertKind alertKindOf(AppNotification n) {
  final type = (n.data['type']?.toString() ?? '').toLowerCase();
  final title = n.title.toLowerCase();
  if (type.startsWith('ticket') || type.startsWith('message')) {
    return AlertKind.support;
  }
  if (type.contains('refund') || title.contains('refund')) {
    return AlertKind.refund;
  }
  if (type.startsWith('shipment') ||
      type.startsWith('tracking') ||
      type == 'shipping') {
    return title.contains('deliver') ? AlertKind.delivered : AlertKind.shipment;
  }
  if (type.startsWith('order')) return AlertKind.order;
  return AlertKind.other;
}

/// One alert in the list.
///
/// Unread is weight and a dot, not a tinted card: a tint makes every unread
/// alert shout, and after a busy morning that's the whole screen shouting.
class NotificationTile extends StatelessWidget {
  const NotificationTile({
    super.key,
    required this.notification,
    required this.onTap,
    required this.onLongPress,
    this.selected = false,
  });

  final AppNotification notification;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final bool selected;

  static const double radius = 16;

  ({IconData icon, StatusTone tone}) _look(AlertKind kind) {
    switch (kind) {
      case AlertKind.order:
        return (icon: Icons.shopping_bag_outlined, tone: StatusTone.progress);
      case AlertKind.refund:
        return (icon: Icons.undo_rounded, tone: StatusTone.danger);
      case AlertKind.shipment:
        return (icon: Icons.local_shipping_outlined, tone: StatusTone.waiting);
      case AlertKind.delivered:
        return (
          icon: Icons.check_circle_outline_rounded,
          tone: StatusTone.positive,
        );
      case AlertKind.support:
        return (icon: Icons.support_agent_outlined, tone: StatusTone.neutral);
      case AlertKind.other:
        return (
          icon: Icons.notifications_none_rounded,
          tone: StatusTone.neutral,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final brightness = Theme.of(context).brightness;
    final dark = brightness == Brightness.dark;
    final kind = alertKindOf(notification);
    final look = _look(kind);
    // Support alerts take the brand violet rather than a status tone; they're
    // about people, not about an order's state.
    final colors =
        kind == AlertKind.support
            ? (
              fg: t.primary,
              bg: t.primary.withValues(alpha: dark ? 0.18 : 0.10),
            )
            : StatusPill.colorsFor(look.tone, brightness);
    final unread = !notification.isRead;

    return Semantics(
      button: true,
      selected: selected,
      label:
          '${unread ? 'Unread. ' : ''}${notification.title}. ${notification.body}',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(radius),
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          onLongPress: () {
            HapticFeedback.mediumImpact();
            onLongPress();
          },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
            decoration: BoxDecoration(
              color:
                  selected
                      ? t.primary.withValues(alpha: dark ? 0.16 : 0.08)
                      : t.surface,
              borderRadius: BorderRadius.circular(radius),
              border: Border.all(
                color:
                    selected
                        ? t.primary.withValues(alpha: 0.6)
                        : t.border.withValues(alpha: dark ? 0.55 : 0.75),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 160),
                  child:
                      selected
                          ? Container(
                            key: const ValueKey('check'),
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: t.primary,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Icon(
                              Icons.check_rounded,
                              color: Colors.white,
                              size: 22,
                            ),
                          )
                          : Container(
                            key: const ValueKey('icon'),
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: colors.bg,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(look.icon, color: colors.fg, size: 21),
                          ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Text(
                              notification.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight:
                                    unread ? FontWeight.w700 : FontWeight.w600,
                                color: t.textPrimary,
                                letterSpacing: -0.1,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            AppFormat.relativeCompact(notification.timestamp),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: unread ? t.primary : t.textSecondary,
                            ),
                          ),
                          if (unread && !selected) ...[
                            const SizedBox(width: 6),
                            Padding(
                              padding: const EdgeInsets.only(top: 5),
                              child: Container(
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  color: t.primary,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        notification.body,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.35,
                          fontWeight:
                              unread ? FontWeight.w500 : FontWeight.w400,
                          color:
                              unread
                                  ? t.textPrimary.withValues(alpha: 0.88)
                                  : t.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "Today", "Yesterday", or the weekday and date — a section label between
/// days, in the same voice as the conversation thread's day markers.
class AlertDayHeader extends StatelessWidget {
  const AlertDayHeader(this.day, {super.key});

  final DateTime day;

  static String label(DateTime day) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final d = DateTime(day.year, day.month, day.day);
    final diff = today.difference(d).inDays;
    if (diff == 0) return 'Today';
    if (diff == 1) return 'Yesterday';
    return AppFormat.dayLabel(d, now: now);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
      child: Text(
        label(day).toUpperCase(),
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.8,
          color: t.textSecondary,
        ),
      ),
    );
  }
}
