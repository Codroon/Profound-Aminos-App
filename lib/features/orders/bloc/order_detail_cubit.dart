import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/auth/staff_identity.dart';
import '../../../core/utils/app_format.dart';
import '../../audit/data/audit_log.dart';
import '../../audit/domain/audit_entry.dart';

import '../../../core/domain/order_status.dart';
import '../../../core/utils/app_logger.dart';
import '../../store/data/woo_api_client.dart';
import '../data/order_repository.dart';
import '../domain/order_detail.dart';

class OrderDetailState extends Equatable {
  const OrderDetailState({
    this.order,
    this.notes = const [],
    this.refunds = const [],
    this.trackings = const [],
    this.loading = false,
    this.failure,
    this.busy = false,
    this.notesUnavailable = false,
    this.trackingsUnavailable = false,
  });

  final OrderDetail? order;
  final List<OrderNote> notes;
  final List<OrderRefund> refunds;
  final List<ShipmentTracking> trackings;

  /// The order itself is loading with nothing to show yet.
  final bool loading;

  /// Why the order couldn't be loaded, in a sentence.
  final String? failure;

  /// A write is in flight; buttons wait.
  final bool busy;

  /// Notes or tracking couldn't be read; the rest of the screen still can.
  final bool notesUnavailable;
  final bool trackingsUnavailable;

  bool get hasOrder => order != null;

  OrderDetailState copyWith({
    OrderDetail? order,
    List<OrderNote>? notes,
    List<OrderRefund>? refunds,
    List<ShipmentTracking>? trackings,
    bool? loading,
    Object? failure = _unset,
    bool? busy,
    bool? notesUnavailable,
    bool? trackingsUnavailable,
  }) {
    return OrderDetailState(
      order: order ?? this.order,
      notes: notes ?? this.notes,
      refunds: refunds ?? this.refunds,
      trackings: trackings ?? this.trackings,
      loading: loading ?? this.loading,
      failure: identical(failure, _unset) ? this.failure : failure as String?,
      busy: busy ?? this.busy,
      notesUnavailable: notesUnavailable ?? this.notesUnavailable,
      trackingsUnavailable: trackingsUnavailable ?? this.trackingsUnavailable,
    );
  }

  static const Object _unset = Object();

  @override
  List<Object?> get props => [
    order,
    notes,
    refunds,
    trackings,
    loading,
    failure,
    busy,
    notesUnavailable,
    trackingsUnavailable,
  ];
}

/// One order, and everything an admin can do to it.
///
/// Writes are pessimistic on purpose: each one waits for WooCommerce's
/// answer and shows the order as the store now has it. Money and stock are
/// not things to guess at, and a failed guess would have to be unwound.
class OrderDetailCubit extends Cubit<OrderDetailState> {
  OrderDetailCubit(this._repository, this.orderId, {AuditLog? audit})
    : _audit = audit ?? MemoryAuditLog(),
      super(const OrderDetailState());

  final OrderRepository _repository;
  final AuditLog _audit;
  final int orderId;

  String get _number => state.order?.number ?? '$orderId';
  String get _customer => state.order?.billing.fullName ?? '';

  AuditEvent _event(
    String action,
    String summary, [
    Map<String, Object?> details = const {},
  ]) => AuditEvent.order(
    action: action,
    number: _number,
    customer: _customer,
    summary: summary,
    details: details,
  );

  List<TrackingProvider>? _providers;
  int _seq = 0;

  Future<void> load({bool silent = false}) async {
    final seq = ++_seq;
    if (!silent || !state.hasOrder) {
      emit(state.copyWith(loading: true, failure: null));
    }
    try {
      final order = await _repository.fetch(orderId);
      if (seq != _seq) return;
      emit(state.copyWith(order: order, loading: false, failure: null));
    } catch (e) {
      if (seq != _seq) return;
      AppLog.error('Order', 'load $orderId failed: $e');
      emit(state.copyWith(loading: false, failure: describeError(e)));
      return;
    }
    await _loadSideLists(seq);
  }

  /// Notes, refunds and tracking come from three more routes. Each can
  /// fail on its own without taking the order with it.
  Future<void> _loadSideLists(int seq) async {
    final results = await Future.wait<Object?>([
      _repository.notes(orderId).then<Object?>((v) => v).catchError((e) {
        AppLog.error('Order', 'notes failed: $e');
        return null;
      }),
      _repository.refunds(orderId).then<Object?>((v) => v).catchError((e) {
        AppLog.error('Order', 'refunds failed: $e');
        return null;
      }),
      _repository.trackings(orderId).then<Object?>((v) => v).catchError((e) {
        AppLog.error('Order', 'trackings failed: $e');
        return null;
      }),
    ]);
    if (seq != _seq) return;
    final notes = results[0] as List<OrderNote>?;
    final refunds = results[1] as List<OrderRefund>?;
    final trackings = results[2] as List<ShipmentTracking>?;
    emit(
      state.copyWith(
        notes: notes ?? state.notes,
        refunds: refunds ?? state.refunds,
        trackings: trackings ?? state.trackings,
        notesUnavailable: notes == null,
        trackingsUnavailable: trackings == null,
      ),
    );
  }

  /// Carriers for the tracking picker, fetched once.
  Future<List<TrackingProvider>> providers() async {
    final cached = _providers;
    if (cached != null) return cached;
    try {
      final list = await _repository.trackingProviders(orderId);
      _providers = list;
      return list;
    } catch (e) {
      AppLog.error('Order', 'providers failed: $e');
      return const [];
    }
  }

  Future<String?> changeStatus(OrderStatus status) => _write(
    () => _repository.updateStatus(orderId, status),
    then: (order) => state.copyWith(order: order),
    reloadNotes: true,
    audit:
        (order) => _event(
          'status',
          'Marked order #$_number as ${order.status.label.toLowerCase()}',
          {'from': state.order?.status.apiValue, 'to': order.status.apiValue},
        ),
  );

  /// PluginHive's part of the last address save, for the screen's message.
  AddressSync? lastAddressSync;

  Future<String?> saveAddresses({
    OrderAddress? billing,
    OrderAddress? shipping,
  }) => _write(
    () => _repository.updateAddresses(
      orderId,
      billing: billing,
      shipping: shipping,
      actor: StaffIdentity.current().name,
    ),
    then: (result) {
      lastAddressSync = result.sync;
      return state.copyWith(order: result.order);
    },
    audit: (result) {
      final which =
          billing != null && shipping != null
              ? 'billing and shipping addresses'
              : billing != null
              ? 'billing address'
              : 'shipping address';
      return _event('address', 'Changed the $which on order #$_number', {
        if (billing != null) 'billing': billing.lines.join(', '),
        if (shipping != null) 'shipping': shipping.lines.join(', '),
        'pluginhive': result.sync.outcome.name,
        if (result.sync.error != null) 'pluginhiveError': result.sync.error,
      });
    },
  );

  Future<String?> saveLines(
    List<LineQuantityChange> changes, {
    List<NewLine> additions = const [],
  }) => _write(
    () => _repository.updateLines(orderId, changes, additions: additions),
    then: (order) => state.copyWith(order: order),
    reloadNotes: true,
    audit: (_) {
      final names = {for (final l in state.order?.lines ?? []) l.id: l.name};
      return _event('items', 'Changed the items on order #$_number', {
        'changed': [
          for (final c in changes)
            {'line': names[c.lineId] ?? c.lineId, 'quantity': c.quantity},
        ],
        'added': [
          for (final a in additions) {'name': a.name, 'quantity': a.quantity},
        ],
      });
    },
  );

  Future<List<ProductHit>> searchProducts(String query) =>
      _repository.searchProducts(query);

  Future<List<VariationHit>> variations(int productId) =>
      _repository.variations(productId);

  Future<String?> addNote(String text, {required bool toCustomer}) => _write(
    () => _repository.addNote(orderId, text, toCustomer: toCustomer),
    then: (note) => state.copyWith(notes: [note, ...state.notes]),
    audit:
        (_) => _event(
          'note',
          toCustomer
              ? 'Emailed a note to the customer on order #$_number'
              : 'Added a staff note on order #$_number',
          {'note': auditExcerpt(text), 'toCustomer': toCustomer},
        ),
  );

  Future<String?> deleteNote(OrderNote note) => _write(
    () => _repository.deleteNote(orderId, note.id),
    then:
        (_) => state.copyWith(
          notes: [
            for (final n in state.notes)
              if (n.id != note.id) n,
          ],
        ),
    audit:
        (_) => _event('note_deleted', 'Deleted a note on order #$_number', {
          'note': auditExcerpt(note.text),
        }),
  );

  Future<String?> addTracking(NewTracking tracking) => _write(
    () => _repository.addTracking(orderId, tracking),
    then: (list) => state.copyWith(trackings: list),
    // Marking as completed changes the status; notes record it.
    reloadOrder: tracking.markCompleted,
    reloadNotes: true,
    audit: (_) {
      final carrier = tracking.customProvider ?? tracking.providerSlug ?? '';
      return _event(
        'tracking',
        'Added ${carrier.isEmpty ? '' : '$carrier '}tracking '
            '${tracking.number} to order #$_number'
            '${tracking.markCompleted ? ' and marked it completed' : ''}',
        {
          'number': tracking.number,
          'carrier': carrier,
          'markedCompleted': tracking.markCompleted,
        },
      );
    },
  );

  Future<String?> deleteTracking(ShipmentTracking tracking) => _write(
    () => _repository.deleteTracking(orderId, tracking.id),
    then:
        (_) => state.copyWith(
          trackings: [
            for (final t in state.trackings)
              if (t.id != tracking.id) t,
          ],
        ),
    audit:
        (_) => _event(
          'tracking_removed',
          'Removed tracking ${tracking.number} from order #$_number',
          {'number': tracking.number, 'carrier': tracking.provider},
        ),
  );

  Future<String?> refund(RefundRequest request) =>
      _write(
        () => _repository.refund(orderId, request),
        then: (refund) => state.copyWith(refunds: [...state.refunds, refund]),
        // Totals, refunded amount and possibly the status all move.
        reloadOrder: true,
        reloadNotes: true,
        audit:
            (_) => _event(
              'refund',
              'Refunded ${AppFormat.money(request.amount)} on order #$_number',
              {
                'amount': request.amount,
                'reason': auditExcerpt(request.reason),
                'throughGateway': request.throughGateway,
                'restocked': request.restock,
              },
            ),
      );

  /// Runs one write with the busy flag held, applies [then] to its result,
  /// and optionally re-reads the order and notes afterwards. Returns a
  /// sentence on failure, null on success.
  Future<String?> _write<T>(
    Future<T> Function() call, {
    required OrderDetailState Function(T result) then,
    AuditEvent Function(T result)? audit,
    bool reloadOrder = false,
    bool reloadNotes = false,
  }) async {
    if (state.busy) return 'Still working on the last change.';
    emit(state.copyWith(busy: true));
    try {
      final result = await call();
      // Built before the state moves on, so "from" values are the old ones.
      final entry = audit?.call(result);
      emit(then(result));
      if (entry != null) _audit.record(entry);
      if (reloadOrder) {
        try {
          final order = await _repository.fetch(orderId);
          emit(state.copyWith(order: order));
        } catch (e) {
          AppLog.error('Order', 'reload after write failed: $e');
        }
      }
      if (reloadNotes) {
        try {
          emit(state.copyWith(notes: await _repository.notes(orderId)));
        } catch (_) {}
      }
      return null;
    } catch (e) {
      AppLog.error('Order', 'write failed: $e');
      return describeError(e);
    } finally {
      emit(state.copyWith(busy: false));
    }
  }

  static String describeError(Object e) {
    if (e is WooApiException) {
      // WooCommerce's own sentence is usually the useful one for a refused
      // write ("Invalid refund amount."); keep it when there is one.
      final detail = e.message.split(' -> ').last.trim();
      final own = RegExp(r'^\d{3}\s+(.+)$').firstMatch(detail)?.group(1);
      if (e.kind == WooApiErrorKind.badResponse &&
          own != null &&
          own.isNotEmpty) {
        return own;
      }
      return e.userMessage;
    }
    return 'Something went wrong talking to the store.';
  }
}
