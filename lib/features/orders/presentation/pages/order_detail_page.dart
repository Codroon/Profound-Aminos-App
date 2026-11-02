import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/domain/order_status.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../core/utils/app_format.dart';
import '../../../../widgets/app_toast.dart';
import '../../../../widgets/auto_refresh.dart';
import '../../../../widgets/confirm_sheet.dart';
import '../../../../widgets/order_status_sheet.dart';
import '../../../../widgets/status_pill.dart';
import '../../../../widgets/status_view.dart';
import '../../bloc/order_detail_cubit.dart';
import '../../domain/order_detail.dart';
import '../widgets/address_sheet.dart';
import '../widgets/items_sheet.dart';
import '../widgets/line_thumbnail.dart';
import '../widgets/note_sheet.dart';
import '../widgets/refund_sheet.dart';
import '../widgets/tracking_sheet.dart';

/// One order, with everything an admin changes on it: status, addresses,
/// items, tracking, notes and refunds. Each edit is a sheet; the page shows
/// the order as WooCommerce has it after every save.
class OrderDetailPage extends StatefulWidget {
  const OrderDetailPage({super.key, required this.orderId});

  final int orderId;

  @override
  State<OrderDetailPage> createState() => _OrderDetailPageState();
}

class _OrderDetailPageState extends State<OrderDetailPage> {
  late final OrderDetailCubit _cubit = context.read<OrderDetailCubit>();

  OrderDetail? get _order => _cubit.state.order;

  void _report(String? error, String success) {
    if (!mounted) return;
    if (error != null) {
      AppToast.error(context, error);
    } else {
      AppToast.success(context, success);
    }
  }

  Future<void> _autoRefresh() async {
    if (_cubit.state.busy) return;
    await _cubit.load(silent: true);
  }

  Future<void> _changeStatus() async {
    final o = _order;
    if (o == null) return;
    final picked = await OrderStatusSheet.show(
      context,
      orderId: o.id,
      current: o.status,
    );
    if (picked == null || picked == o.status || !mounted) return;
    _report(
      await _cubit.changeStatus(picked),
      'Order is now ${picked.label.toLowerCase()}.',
    );
  }

  Future<void> _editAddress({required bool billing}) async {
    final o = _order;
    if (o == null) return;
    final edited = await AddressSheet.show(
      context,
      initial: billing ? o.billing : o.shipping,
      billing: billing,
    );
    if (edited == null || !mounted) return;
    final error = await _cubit.saveAddresses(
      billing: billing ? edited : null,
      shipping: billing ? null : edited,
    );
    if (!mounted) return;
    if (error != null) {
      AppToast.error(context, error);
      return;
    }
    final which = billing ? 'Billing' : 'Shipping';
    final sync = _cubit.lastAddressSync;
    switch (sync?.outcome) {
      case AddressSyncOutcome.updated:
        AppToast.success(
          context,
          '$which address saved. PluginHive updated too.',
        );
      case AddressSyncOutcome.labelInTheWay:
        AppToast.info(
          context,
          'Saved in WooCommerce. A label already exists in PluginHive, so '
          'void it there and create it again.',
        );
      case AddressSyncOutcome.failed:
        AppToast.info(
          context,
          'Saved in WooCommerce, but PluginHive refused: ${sync!.error}',
        );
      case AddressSyncOutcome.notInPluginHive:
      case AddressSyncOutcome.unavailable:
      case null:
        AppToast.success(context, '$which address saved.');
    }
  }

  Future<void> _editItems() async {
    final o = _order;
    if (o == null) return;
    final edit = await ItemsSheet.show(
      context,
      order: o,
      search: _cubit.searchProducts,
      variations: _cubit.variations,
    );
    if (edit == null || !mounted) return;
    if (edit.changes.isEmpty && edit.additions.isEmpty) return;
    if (o.isPaid) {
      final ok = await ConfirmSheet.show(
        context,
        title: 'Change items on a paid order?',
        message:
            'The total and stock change in WooCommerce. The customer is not '
            'charged or refunded by this.',
        confirmLabel: 'Save items',
        icon: Icons.edit_outlined,
      );
      if (!ok || !mounted) return;
    }
    _report(
      await _cubit.saveLines(edit.changes, additions: edit.additions),
      'Items saved.',
    );
  }

  Future<void> _copy(String text, String said) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) AppToast.info(context, said);
  }

  Future<void> _addNote() async {
    final o = _order;
    if (o == null) return;
    final draft = await NoteSheet.show(
      context,
      customerName: o.billing.firstName,
    );
    if (draft == null || !mounted) return;
    _report(
      await _cubit.addNote(draft.text, toCustomer: draft.toCustomer),
      draft.toCustomer ? 'Note sent to the customer.' : 'Note added.',
    );
  }

  Future<void> _deleteNote(OrderNote note) async {
    final ok = await ConfirmSheet.show(
      context,
      title: 'Delete this note?',
      message:
          note.customerNote
              ? 'The customer keeps the email they already received.'
              : 'It is removed from the order for good.',
      confirmLabel: 'Delete',
      destructive: true,
      icon: Icons.delete_outline_rounded,
    );
    if (!ok || !mounted) return;
    _report(await _cubit.deleteNote(note), 'Note deleted.');
  }

  Future<void> _addTracking() async {
    final tracking = await TrackingSheet.show(
      context,
      providers: _cubit.providers(),
    );
    if (tracking == null || !mounted) return;
    _report(
      await _cubit.addTracking(tracking),
      tracking.markCompleted
          ? 'Tracking added and order completed.'
          : 'Tracking added.',
    );
  }

  Future<void> _deleteTracking(ShipmentTracking t) async {
    final ok = await ConfirmSheet.show(
      context,
      title: 'Remove this tracking number?',
      message: '${t.provider} ${t.number} is removed from the order.',
      confirmLabel: 'Remove',
      destructive: true,
      icon: Icons.local_shipping_outlined,
    );
    if (!ok || !mounted) return;
    _report(await _cubit.deleteTracking(t), 'Tracking removed.');
  }

  Future<void> _refund() async {
    final o = _order;
    if (o == null) return;
    final request = await RefundSheet.show(context, order: o);
    if (request == null || !mounted) return;
    final amount = AppFormat.money(request.amount);
    final ok = await ConfirmSheet.show(
      context,
      title: 'Refund $amount?',
      message:
          request.throughGateway
              ? 'The money goes back to the customer through '
                  '${o.paymentMethod.isEmpty ? 'the payment gateway' : o.paymentMethod}. '
                  'This cannot be undone.'
              : 'The refund is recorded on the order and the money is returned by '
                  'hand. This cannot be undone.',
      confirmLabel: 'Refund $amount',
      destructive: true,
      icon: Icons.undo_rounded,
    );
    if (!ok || !mounted) return;
    _report(await _cubit.refund(request), 'Refunded $amount.');
  }

  Future<void> _open(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Scaffold(
      backgroundColor: t.background,
      body: SafeArea(
        bottom: false,
        child: AutoRefresh(
          tag: 'Order',
          onRefresh: _autoRefresh,
          child: BlocBuilder<OrderDetailCubit, OrderDetailState>(
            builder: (context, state) {
              final o = state.order;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _TopBar(
                    title: 'Order #${o?.number ?? widget.orderId}',
                    busy: state.busy,
                  ),
                  Expanded(
                    child:
                        o == null
                            ? (state.failure != null
                                ? StatusView.failed(
                                  title: 'Couldn\'t load this order',
                                  detail: state.failure,
                                  actionLabel: 'Try again',
                                  onAction: () => _cubit.load(),
                                )
                                : Center(
                                  child: SizedBox(
                                    width: 24,
                                    height: 24,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: t.textSecondary,
                                    ),
                                  ),
                                ))
                            : _body(o, state),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _body(OrderDetail o, OrderDetailState state) {
    final t = context.tokens;
    final busy = state.busy;
    final trackings = [...o.labelTrackings, ...state.trackings];
    return RefreshIndicator(
      color: t.primary,
      backgroundColor: t.surface,
      onRefresh: () => _cubit.load(silent: true),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
        children: [
          _Hero(
            order: o,
            onStatusTap: busy ? null : _changeStatus,
            onCall:
                o.billing.phone.isEmpty
                    ? null
                    : () => _open('tel:${o.billing.phone}'),
            onEmail:
                o.billing.email.isEmpty
                    ? null
                    : () => _open('mailto:${o.billing.email}'),
            onNote: busy ? null : _addNote,
          ),
          if (o.customerNote.isNotEmpty) ...[
            const SizedBox(height: 12),
            _CustomerNote(text: o.customerNote),
          ],
          const SizedBox(height: 12),
          _ProductsCard(order: o, onEdit: busy ? null : _editItems),
          const SizedBox(height: 12),
          _PaymentCard(
            order: o,
            refunds: state.refunds,
            onRefund: busy ? null : _refund,
          ),
          const SizedBox(height: 12),
          _TrackingCard(
            trackings: trackings,
            unavailable: state.trackingsUnavailable && trackings.isEmpty,
            onAdd: busy ? null : _addTracking,
            onOpen: _open,
            onCopy: (n) => _copy(n, 'Tracking number copied.'),
            onDelete: busy ? null : _deleteTracking,
          ),
          const SizedBox(height: 12),
          _AddressCard(
            title: 'Shipping address',
            icon: Icons.local_shipping_outlined,
            address: o.shipping,
            emptyText: 'No shipping address on this order.',
            onEdit: busy ? null : () => _editAddress(billing: false),
            onCopy: () => _copy(o.shipping.lines.join('\n'), 'Address copied.'),
          ),
          const SizedBox(height: 12),
          _AddressCard(
            title: 'Billing address',
            icon: Icons.receipt_long_outlined,
            address: o.billing,
            emptyText: 'No billing address on this order.',
            showContact: true,
            onEdit: busy ? null : () => _editAddress(billing: true),
            onCopy: () => _copy(o.billing.lines.join('\n'), 'Address copied.'),
          ),
          const SizedBox(height: 12),
          _ActivityCard(
            notes: state.notes,
            unavailable: state.notesUnavailable,
            onAdd: busy ? null : _addNote,
            onDelete: busy ? null : _deleteNote,
          ),
        ],
      ),
    );
  }
}

// ── Chrome ───────────────────────────────────────────────────────────────────

class _TopBar extends StatelessWidget {
  const _TopBar({required this.title, required this.busy});

  final String title;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 2, 16, 2),
          child: Row(
            children: [
              IconButton(
                tooltip: 'Back',
                onPressed: () => Navigator.of(context).maybePop(),
                icon: Icon(
                  Icons.arrow_back_ios_new_rounded,
                  size: 20,
                  color: t.textPrimary,
                ),
              ),
              Text(
                title,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.2,
                  color: t.textPrimary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 2,
          child:
              busy
                  ? LinearProgressIndicator(
                    minHeight: 2,
                    backgroundColor: Colors.transparent,
                    color: t.primary,
                  )
                  : null,
        ),
      ],
    );
  }
}

/// A plain card with a label row: icon, title, and an action in the corner.
class _Card extends StatelessWidget {
  const _Card({
    required this.icon,
    required this.title,
    required this.child,
    this.trailing,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final Widget child;
  final Widget? trailing;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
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
          SizedBox(
            height: 36,
            child: Row(
              children: [
                Icon(icon, size: 18, color: t.textSecondary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: t.textSecondary,
                    ),
                  ),
                ),
                if (trailing != null) trailing!,
                if (actionLabel != null)
                  TextButton(
                    onPressed:
                        onAction == null
                            ? null
                            : () {
                              HapticFeedback.selectionClick();
                              onAction!();
                            },
                    style: TextButton.styleFrom(
                      foregroundColor: t.primary,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 32),
                      textStyle: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    child: Text(actionLabel!),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          child,
        ],
      ),
    );
  }
}

class _Quiet extends StatelessWidget {
  const _Quiet(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Text(text, style: TextStyle(fontSize: 13.5, color: t.textSecondary));
  }
}

// ── Hero ─────────────────────────────────────────────────────────────────────

/// Who, how much, and where the order stands: the three things someone opens
/// an order to see, on the same tinted ground as the dashboard's revenue tile.
class _Hero extends StatelessWidget {
  const _Hero({
    required this.order,
    required this.onStatusTap,
    required this.onCall,
    required this.onEmail,
    required this.onNote,
  });

  final OrderDetail order;
  final VoidCallback? onStatusTap;
  final VoidCallback? onCall;
  final VoidCallback? onEmail;
  final VoidCallback? onNote;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final o = order;
    final name = o.billing.fullName.isEmpty ? 'Guest' : o.billing.fullName;
    final items = o.lines.fold<int>(0, (n, l) => n + l.quantity);
    final meta = [
      if (o.createdAt != null) AppFormat.dateTime(o.createdAt),
      '$items ${items == 1 ? 'item' : 'items'}',
    ].join(' · ');
    final paid =
        o.paymentMethod.isEmpty
            ? null
            : (o.isPaid || o.status == OrderStatus.refunded
                ? 'Paid with ${o.paymentMethod}'
                : 'Payment: ${o.paymentMethod}');
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: t.border.withValues(alpha: dark ? 0.55 : 0.75),
        ),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.alphaBlend(
              t.primary.withValues(alpha: dark ? 0.24 : 0.14),
              t.surface,
            ),
            t.surface,
          ],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.4,
                        height: 1.15,
                        color: t.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      meta,
                      style: TextStyle(fontSize: 12.5, color: t.textSecondary),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              StatusPill.order(o.status, onTap: onStatusTap),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            AppFormat.money(o.total),
            style: TextStyle(
              fontSize: 34,
              fontWeight: FontWeight.w800,
              letterSpacing: -1,
              height: 1.05,
              color: t.textPrimary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          if (paid != null) ...[
            const SizedBox(height: 4),
            Text(
              o.refundedTotal > 0
                  ? '$paid · ${AppFormat.money(o.refundedTotal)} refunded'
                  : paid,
              style: TextStyle(fontSize: 13, color: t.textSecondary),
            ),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              _QuickAction(
                icon: Icons.phone_outlined,
                label: 'Call',
                onTap: onCall,
              ),
              const SizedBox(width: 10),
              _QuickAction(
                icon: Icons.mail_outline_rounded,
                label: 'Email',
                onTap: onEmail,
              ),
              const SizedBox(width: 10),
              _QuickAction(
                icon: Icons.edit_note_rounded,
                label: 'Add note',
                onTap: onNote,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final enabled = onTap != null;
    return Expanded(
      child: Opacity(
        opacity: enabled ? 1 : 0.4,
        child: Material(
          color: t.background.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            onTap:
                enabled
                    ? () {
                      HapticFeedback.selectionClick();
                      onTap!();
                    }
                    : null,
            borderRadius: BorderRadius.circular(14),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 18, color: t.primary),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: t.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CustomerNote extends StatelessWidget {
  const _CustomerNote({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: t.primary.withValues(alpha: dark ? 0.14 : 0.08),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.format_quote_rounded, size: 20, color: t.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Customer wrote at checkout',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: t.primary,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  text,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.4,
                    color: t.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ── Products ─────────────────────────────────────────────────────────────────

class _ProductsCard extends StatelessWidget {
  const _ProductsCard({required this.order, required this.onEdit});

  final OrderDetail order;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final o = order;
    return _Card(
      icon: Icons.inventory_2_outlined,
      title: o.lines.length == 1 ? '1 product' : '${o.lines.length} products',
      actionLabel: 'Edit',
      onAction: onEdit,
      child: Column(
        children: [
          for (var i = 0; i < o.lines.length; i++) ...[
            if (i > 0)
              Divider(height: 20, color: t.border.withValues(alpha: 0.5)),
            _ProductLine(line: o.lines[i]),
          ],
        ],
      ),
    );
  }
}

class _ProductLine extends StatelessWidget {
  const _ProductLine({required this.line});

  final OrderLine line;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final l = line;
    final unit = l.quantity == 0 ? l.price : l.total / l.quantity;
    return Row(
      children: [
        LineThumbnail(line: l, size: 52),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                  height: 1.25,
                  color: t.textPrimary,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                '${AppFormat.money(unit)} × ${l.quantity}'
                '${l.sku.isNotEmpty ? ' · ${l.sku}' : ''}',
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
        Text(
          AppFormat.money(l.total),
          style: TextStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w700,
            color: t.textPrimary,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

// ── Payment ──────────────────────────────────────────────────────────────────

/// The order as a receipt, with refunds listed under it and the refund
/// action at the foot, where the money is.
class _PaymentCard extends StatelessWidget {
  const _PaymentCard({
    required this.order,
    required this.refunds,
    required this.onRefund,
  });

  final OrderDetail order;
  final List<OrderRefund> refunds;
  final VoidCallback? onRefund;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final o = order;
    final canRefund =
        o.refundable > 0.005 &&
        (o.status == OrderStatus.processing ||
            o.status == OrderStatus.completed ||
            o.status == OrderStatus.onHold);
    Widget row(
      String label,
      String value, {
      bool strong = false,
      Color? color,
    }) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: strong ? 15 : 14,
                  fontWeight: strong ? FontWeight.w700 : FontWeight.w500,
                  color: strong ? t.textPrimary : t.textSecondary,
                ),
              ),
            ),
            Text(
              value,
              style: TextStyle(
                fontSize: strong ? 17 : 14,
                fontWeight: strong ? FontWeight.w800 : FontWeight.w600,
                color: color ?? t.textPrimary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      );
    }

    return _Card(
      icon: Icons.payments_outlined,
      title: 'Payment',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          row(
            'Products',
            AppFormat.money(o.lines.fold<double>(0, (n, l) => n + l.total)),
          ),
          if (o.discountTotal > 0)
            row(
              'Discount',
              '−${AppFormat.money(o.discountTotal)}',
              color: t.success,
            ),
          row('Shipping', AppFormat.money(o.shippingTotal)),
          if (o.taxTotal > 0) row('Tax', AppFormat.money(o.taxTotal)),
          Divider(height: 16, color: t.border.withValues(alpha: 0.6)),
          row('Order total', AppFormat.money(o.total), strong: true),
          for (final r in refunds)
            row(
              r.reason.isEmpty
                  ? 'Refund · ${AppFormat.relativeCompact(r.createdAt)}'
                  : 'Refund · ${r.reason}',
              '−${AppFormat.money(r.amount)}',
              color: t.error,
            ),
          if (o.refundedTotal > 0)
            row(
              'Net after refunds',
              AppFormat.money(o.total - o.refundedTotal),
              strong: true,
            ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: canRefund ? onRefund : null,
            icon: const Icon(Icons.undo_rounded, size: 18),
            label: Text(
              canRefund
                  ? 'Issue refund'
                  : (o.refundable <= 0.005 && o.total > 0
                      ? 'Fully refunded'
                      : 'Refund available once paid'),
            ),
            style: OutlinedButton.styleFrom(
              foregroundColor: t.error,
              disabledForegroundColor: t.textSecondary,
              side: BorderSide(
                color:
                    canRefund
                        ? t.error.withValues(alpha: 0.5)
                        : t.border.withValues(alpha: 0.6),
              ),
              padding: const EdgeInsets.symmetric(vertical: 12),
              textStyle: const TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Tracking ─────────────────────────────────────────────────────────────────

class _TrackingCard extends StatelessWidget {
  const _TrackingCard({
    required this.trackings,
    required this.unavailable,
    required this.onAdd,
    required this.onOpen,
    required this.onCopy,
    required this.onDelete,
  });

  final List<ShipmentTracking> trackings;
  final bool unavailable;
  final VoidCallback? onAdd;
  final ValueChanged<String> onOpen;
  final ValueChanged<String> onCopy;
  final ValueChanged<ShipmentTracking>? onDelete;

  @override
  Widget build(BuildContext context) {
    return _Card(
      icon: Icons.local_shipping_outlined,
      title: 'Shipment tracking',
      actionLabel: 'Add',
      onAction: onAdd,
      child:
          trackings.isEmpty
              ? _Quiet(
                unavailable
                    ? 'Tracking couldn\'t be read from the store.'
                    : 'Not shipped yet. Add a tracking number when it goes out.',
              )
              : Column(
                children: [
                  for (var i = 0; i < trackings.length; i++) ...[
                    if (i > 0) const SizedBox(height: 10),
                    _TrackingBlock(
                      tracking: trackings[i],
                      onOpen: onOpen,
                      onCopy: onCopy,
                      onDelete: onDelete,
                    ),
                  ],
                ],
              ),
    );
  }
}

class _TrackingBlock extends StatelessWidget {
  const _TrackingBlock({
    required this.tracking,
    required this.onOpen,
    required this.onCopy,
    required this.onDelete,
  });

  final ShipmentTracking tracking;
  final ValueChanged<String> onOpen;
  final ValueChanged<String> onCopy;
  final ValueChanged<ShipmentTracking>? onDelete;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final tr = tracking;
    final carrier = [
      if (tr.provider.isNotEmpty) tr.provider,
      // "UPS Next Day Air" already names the carrier; don't say UPS twice.
      if (tr.service != null && tr.service != tr.provider)
        tr.service!.startsWith(tr.provider)
            ? tr.service!.substring(tr.provider.length).trim()
            : tr.service!,
    ].where((s) => s.isNotEmpty).join(' · ');
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
      decoration: BoxDecoration(
        color: t.success.withValues(alpha: dark ? 0.10 : 0.07),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: t.success.withValues(alpha: dark ? 0.20 : 0.14),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(
              Icons.local_shipping_rounded,
              size: 19,
              color: t.success,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: InkWell(
              onTap: () => onCopy(tr.number),
              borderRadius: BorderRadius.circular(8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    carrier.isEmpty ? 'Carrier' : carrier,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: t.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    tr.number,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.2,
                      color: t.textPrimary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  if (tr.dateShipped != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      'Shipped ${AppFormat.date(tr.dateShipped)}',
                      style: TextStyle(fontSize: 12.5, color: t.textSecondary),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (tr.url != null)
            TextButton(
              onPressed: () => onOpen(tr.url!),
              style: TextButton.styleFrom(
                foregroundColor: t.primary,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                minimumSize: const Size(0, 36),
                textStyle: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              child: const Text('Track'),
            ),
          if (tr.removable)
            IconButton(
              tooltip: 'Remove',
              onPressed: onDelete == null ? null : () => onDelete!(tr),
              icon: Icon(Icons.close_rounded, size: 19, color: t.textSecondary),
            ),
        ],
      ),
    );
  }
}

// ── Addresses ────────────────────────────────────────────────────────────────

class _AddressCard extends StatelessWidget {
  const _AddressCard({
    required this.title,
    required this.icon,
    required this.address,
    required this.emptyText,
    required this.onEdit,
    required this.onCopy,
    this.showContact = false,
  });

  final String title;
  final IconData icon;
  final OrderAddress address;
  final String emptyText;
  final VoidCallback? onEdit;
  final VoidCallback onCopy;
  final bool showContact;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final lines = address.lines;
    return _Card(
      icon: icon,
      title: title,
      trailing:
          lines.isEmpty
              ? null
              : IconButton(
                tooltip: 'Copy address',
                onPressed: onCopy,
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  Icons.copy_rounded,
                  size: 17,
                  color: t.textSecondary,
                ),
              ),
      actionLabel: 'Edit',
      onAction: onEdit,
      child:
          lines.isEmpty
              ? _Quiet(emptyText)
              : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    lines.first,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: t.textPrimary,
                    ),
                  ),
                  for (final l in lines.skip(1))
                    Text(
                      l,
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.45,
                        color: t.textPrimary,
                      ),
                    ),
                  if (showContact &&
                      (address.phone.isNotEmpty || address.email.isNotEmpty))
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        [
                          address.email,
                          address.phone,
                        ].where((s) => s.isNotEmpty).join(' · '),
                        style: TextStyle(fontSize: 13, color: t.textSecondary),
                      ),
                    ),
                ],
              ),
    );
  }
}

// ── Activity ─────────────────────────────────────────────────────────────────

/// The order's notes as a timeline: what the store did, what staff wrote,
/// and what the customer was told.
class _ActivityCard extends StatelessWidget {
  const _ActivityCard({
    required this.notes,
    required this.unavailable,
    required this.onAdd,
    required this.onDelete,
  });

  final List<OrderNote> notes;
  final bool unavailable;
  final VoidCallback? onAdd;
  final ValueChanged<OrderNote>? onDelete;

  @override
  Widget build(BuildContext context) {
    return _Card(
      icon: Icons.history_rounded,
      title: 'Activity',
      actionLabel: 'Add note',
      onAction: onAdd,
      child:
          unavailable
              ? const _Quiet('Notes couldn\'t be read from the store.')
              : notes.isEmpty
              ? const _Quiet('Nothing recorded yet.')
              : Column(
                children: [
                  for (var i = 0; i < notes.length; i++)
                    _TimelineNote(
                      note: notes[i],
                      last: i == notes.length - 1,
                      onDelete: onDelete,
                    ),
                ],
              ),
    );
  }
}

class _TimelineNote extends StatelessWidget {
  const _TimelineNote({
    required this.note,
    required this.last,
    required this.onDelete,
  });

  final OrderNote note;
  final bool last;
  final ValueChanged<OrderNote>? onDelete;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final n = note;
    final author = n.author.toLowerCase();
    final system =
        author == 'system' || author == 'woocommerce' || author.isEmpty;
    final dot =
        n.customerNote
            ? t.primary
            : (system ? t.textSecondary.withValues(alpha: 0.5) : t.info);
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 18,
            child: Column(
              children: [
                const SizedBox(height: 5),
                Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
                ),
                if (!last)
                  Expanded(
                    child: Container(
                      width: 1.5,
                      margin: const EdgeInsets.only(top: 4),
                      color: t.border.withValues(alpha: 0.7),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: last ? 0 : 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          '${system ? 'Store' : n.author} · ${AppFormat.relativeCompact(n.createdAt)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: t.textSecondary,
                          ),
                        ),
                      ),
                      if (n.customerNote) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: t.primary.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            'Sent to customer',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: t.primary,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    n.text,
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.4,
                      color: system ? t.textSecondary : t.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (!system)
            InkWell(
              onTap: onDelete == null ? null : () => onDelete!(n),
              borderRadius: BorderRadius.circular(12),
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: Icon(
                  Icons.close_rounded,
                  size: 17,
                  color: t.textSecondary.withValues(alpha: 0.8),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
