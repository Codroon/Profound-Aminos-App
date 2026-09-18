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
    _report(
      await _cubit.saveAddresses(
        billing: billing ? edited : null,
        shipping: billing ? null : edited,
      ),
      billing ? 'Billing address saved.' : 'Shipping address saved.',
    );
  }

  Future<void> _editItems() async {
    final o = _order;
    if (o == null) return;
    final changes = await ItemsSheet.show(context, order: o);
    if (changes == null || changes.isEmpty || !mounted) return;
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
    _report(await _cubit.saveLines(changes), 'Items saved.');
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
              if (o == null) {
                if (state.failure != null) {
                  return Column(
                    children: [
                      _BackRow(title: 'Order #${widget.orderId}'),
                      Expanded(
                        child: StatusView.failed(
                          title: 'Couldn\'t load this order',
                          detail: state.failure,
                          actionLabel: 'Try again',
                          onAction: () => _cubit.load(),
                        ),
                      ),
                    ],
                  );
                }
                return Column(
                  children: [
                    _BackRow(title: 'Order #${widget.orderId}'),
                    Expanded(
                      child: Center(
                        child: SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: t.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _Header(
                    order: o,
                    onStatusTap: state.busy ? null : _changeStatus,
                  ),
                  SizedBox(
                    height: 2,
                    child:
                        state.busy
                            ? LinearProgressIndicator(
                              minHeight: 2,
                              backgroundColor: Colors.transparent,
                              color: t.primary,
                            )
                            : null,
                  ),
                  Expanded(
                    child: RefreshIndicator(
                      color: t.primary,
                      backgroundColor: t.surface,
                      onRefresh: () => _cubit.load(silent: true),
                      child: ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
                        children: [
                          _CustomerSection(order: o, onOpen: _open),
                          const SizedBox(height: 12),
                          _AddressSection(
                            title: 'Shipping address',
                            address: o.shipping,
                            emptyText: 'No shipping address on this order.',
                            onEdit:
                                state.busy
                                    ? null
                                    : () => _editAddress(billing: false),
                          ),
                          const SizedBox(height: 12),
                          _AddressSection(
                            title: 'Billing address',
                            address: o.billing,
                            emptyText: 'No billing address on this order.',
                            showContact: true,
                            onEdit:
                                state.busy
                                    ? null
                                    : () => _editAddress(billing: true),
                          ),
                          const SizedBox(height: 12),
                          _ItemsSection(
                            order: o,
                            onEdit: state.busy ? null : _editItems,
                          ),
                          const SizedBox(height: 12),
                          _TrackingSection(
                            trackings: state.trackings,
                            unavailable: state.trackingsUnavailable,
                            onAdd: state.busy ? null : _addTracking,
                            onOpen: _open,
                            onDelete: state.busy ? null : _deleteTracking,
                          ),
                          const SizedBox(height: 12),
                          _NotesSection(
                            notes: state.notes,
                            unavailable: state.notesUnavailable,
                            onAdd: state.busy ? null : _addNote,
                            onDelete: state.busy ? null : _deleteNote,
                          ),
                          const SizedBox(height: 12),
                          _RefundsSection(
                            order: o,
                            refunds: state.refunds,
                            onRefund: state.busy ? null : _refund,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

// ── Header ───────────────────────────────────────────────────────────────────

class _BackRow extends StatelessWidget {
  const _BackRow({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 20, 8),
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
              fontSize: 22,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.4,
              color: t.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.order, required this.onStatusTap});

  final OrderDetail order;
  final VoidCallback? onStatusTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final o = order;
    final when = o.createdAt == null ? '' : AppFormat.dateTime(o.createdAt);
    final meta = [
      if (when.isNotEmpty) when,
      if (o.paymentMethod.isNotEmpty) o.paymentMethod,
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 20, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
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
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      '#${o.number}',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.5,
                        color: t.textPrimary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(width: 10),
                    StatusPill.order(o.status, onTap: onStatusTap),
                  ],
                ),
                if (meta.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    meta,
                    style: TextStyle(fontSize: 12.5, color: t.textSecondary),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              AppFormat.money(o.total),
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.4,
                color: t.textPrimary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Sections ─────────────────────────────────────────────────────────────────

/// A titled card with an optional action in its corner.
class _Section extends StatelessWidget {
  const _Section({
    required this.title,
    required this.child,
    this.actionLabel,
    this.onAction,
    this.actionColor,
  });

  final String title;
  final Widget child;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Color? actionColor;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: t.border.withValues(alpha: dark ? 0.55 : 0.75),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.1,
                    color: t.textPrimary,
                  ),
                ),
              ),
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
                    foregroundColor: actionColor ?? t.primary,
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
          const SizedBox(height: 8),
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

class _CustomerSection extends StatelessWidget {
  const _CustomerSection({required this.order, required this.onOpen});

  final OrderDetail order;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final b = order.billing;
    final name = b.fullName.isEmpty ? 'Guest' : b.fullName;
    Widget contact(IconData icon, String text, String url) => InkWell(
      onTap: () => onOpen(url),
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Icon(icon, size: 17, color: t.textSecondary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                text,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: t.primary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
    return _Section(
      title: 'Customer',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            name,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: t.textPrimary,
            ),
          ),
          if (b.email.isNotEmpty)
            contact(Icons.mail_outline_rounded, b.email, 'mailto:${b.email}'),
          if (b.phone.isNotEmpty)
            contact(Icons.phone_outlined, b.phone, 'tel:${b.phone}'),
          if (order.customerNote.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              decoration: BoxDecoration(
                color: t.primary.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
              ),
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
                    order.customerNote,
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
        ],
      ),
    );
  }
}

class _AddressSection extends StatelessWidget {
  const _AddressSection({
    required this.title,
    required this.address,
    required this.emptyText,
    required this.onEdit,
    this.showContact = false,
  });

  final String title;
  final OrderAddress address;
  final String emptyText;
  final VoidCallback? onEdit;
  final bool showContact;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final lines = address.lines;
    return _Section(
      title: title,
      actionLabel: 'Edit',
      onAction: onEdit,
      child:
          lines.isEmpty
              ? _Quiet(emptyText)
              : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final l in lines)
                    Text(
                      l,
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.45,
                        color: t.textPrimary,
                      ),
                    ),
                  if (showContact && address.phone.isNotEmpty)
                    Text(
                      address.phone,
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.45,
                        color: t.textSecondary,
                      ),
                    ),
                  if (showContact && address.email.isNotEmpty)
                    Text(
                      address.email,
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.45,
                        color: t.textSecondary,
                      ),
                    ),
                ],
              ),
    );
  }
}

class _ItemsSection extends StatelessWidget {
  const _ItemsSection({required this.order, required this.onEdit});

  final OrderDetail order;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final o = order;
    final figures = TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w600,
      color: t.textPrimary,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    Widget totalRow(
      String label,
      String value, {
      bool strong = false,
      Color? color,
    }) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: strong ? 15 : 13.5,
                fontWeight: strong ? FontWeight.w700 : FontWeight.w500,
                color: strong ? t.textPrimary : t.textSecondary,
              ),
            ),
          ),
          Text(
            value,
            style: figures.copyWith(
              fontSize: strong ? 16 : 14,
              fontWeight: strong ? FontWeight.w800 : FontWeight.w600,
              color: color ?? t.textPrimary,
            ),
          ),
        ],
      ),
    );
    return _Section(
      title: 'Items',
      actionLabel: 'Edit',
      onAction: onEdit,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final l in o.lines) ...[
            Row(
              children: [
                LineThumbnail(line: l, size: 44),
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
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: t.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${l.quantity} × ${AppFormat.money(l.quantity == 0 ? l.price : l.total / l.quantity)}'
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
                Text(AppFormat.money(l.total), style: figures),
              ],
            ),
            const SizedBox(height: 10),
          ],
          Divider(height: 8, color: t.border.withValues(alpha: 0.7)),
          const SizedBox(height: 4),
          totalRow(
            'Items',
            AppFormat.money(o.lines.fold<double>(0.0, (n, l) => n + l.total)),
          ),
          if (o.discountTotal > 0)
            totalRow(
              'Discount',
              '−${AppFormat.money(o.discountTotal)}',
              color: t.success,
            ),
          totalRow('Shipping', AppFormat.money(o.shippingTotal)),
          if (o.taxTotal > 0) totalRow('Tax', AppFormat.money(o.taxTotal)),
          totalRow('Total', AppFormat.money(o.total), strong: true),
          if (o.refundedTotal > 0)
            totalRow(
              'Refunded',
              '−${AppFormat.money(o.refundedTotal)}',
              color: t.error,
            ),
        ],
      ),
    );
  }
}

class _TrackingSection extends StatelessWidget {
  const _TrackingSection({
    required this.trackings,
    required this.unavailable,
    required this.onAdd,
    required this.onOpen,
    required this.onDelete,
  });

  final List<ShipmentTracking> trackings;
  final bool unavailable;
  final VoidCallback? onAdd;
  final ValueChanged<String> onOpen;
  final ValueChanged<ShipmentTracking>? onDelete;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return _Section(
      title: 'Tracking',
      actionLabel: 'Add',
      onAction: onAdd,
      child:
          unavailable
              ? const _Quiet('Tracking couldn\'t be read from the store.')
              : trackings.isEmpty
              ? const _Quiet('No tracking number yet.')
              : Column(
                children: [
                  for (final tr in trackings)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          Icon(
                            Icons.local_shipping_outlined,
                            size: 20,
                            color: t.textSecondary,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: InkWell(
                              onTap:
                                  tr.url == null ? null : () => onOpen(tr.url!),
                              borderRadius: BorderRadius.circular(8),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${tr.provider.isEmpty ? 'Carrier' : tr.provider} · ${tr.number}',
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color:
                                          tr.url == null
                                              ? t.textPrimary
                                              : t.primary,
                                    ),
                                  ),
                                  if (tr.dateShipped != null)
                                    Text(
                                      'Shipped ${AppFormat.date(tr.dateShipped)}',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        color: t.textSecondary,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Remove',
                            onPressed:
                                onDelete == null ? null : () => onDelete!(tr),
                            icon: Icon(
                              Icons.close_rounded,
                              size: 20,
                              color: t.textSecondary,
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

class _NotesSection extends StatelessWidget {
  const _NotesSection({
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
    final t = context.tokens;
    return _Section(
      title: 'Notes',
      actionLabel: 'Add',
      onAction: onAdd,
      child:
          unavailable
              ? const _Quiet('Notes couldn\'t be read from the store.')
              : notes.isEmpty
              ? const _Quiet('No notes yet.')
              : Column(
                children: [
                  for (final n in notes)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        '${n.author.isEmpty ? 'Note' : n.author} · ${AppFormat.relativeCompact(n.createdAt)}',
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
                                          color: t.primary.withValues(
                                            alpha: 0.12,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            6,
                                          ),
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
                                const SizedBox(height: 3),
                                Text(
                                  n.text,
                                  style: TextStyle(
                                    fontSize: 14,
                                    height: 1.4,
                                    color: t.textPrimary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: 'Delete note',
                            onPressed:
                                onDelete == null ? null : () => onDelete!(n),
                            icon: Icon(
                              Icons.close_rounded,
                              size: 18,
                              color: t.textSecondary,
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

class _RefundsSection extends StatelessWidget {
  const _RefundsSection({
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
    return _Section(
      title: 'Refunds',
      actionLabel: 'Refund',
      actionColor: t.error,
      onAction: canRefund ? onRefund : null,
      child:
          refunds.isEmpty
              ? _Quiet(
                canRefund
                    ? 'Nothing refunded. ${AppFormat.money(o.refundable)} can be refunded.'
                    : o.refundable <= 0.005
                    ? 'Fully refunded.'
                    : 'Refunds are available once the order is paid.',
              )
              : Column(
                children: [
                  for (final r in refunds)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  r.reason.isEmpty ? 'Refund' : r.reason,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: t.textPrimary,
                                  ),
                                ),
                                if (r.createdAt != null)
                                  Text(
                                    AppFormat.relative(r.createdAt),
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: t.textSecondary,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          Text(
                            '−${AppFormat.money(r.amount)}',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: t.error,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (canRefund) ...[
                    const SizedBox(height: 4),
                    _Quiet(
                      '${AppFormat.money(o.refundable)} still refundable.',
                    ),
                  ],
                ],
              ),
    );
  }
}
