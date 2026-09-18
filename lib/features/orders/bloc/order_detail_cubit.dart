import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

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
  OrderDetailCubit(this._repository, this.orderId)
    : super(const OrderDetailState());

  final OrderRepository _repository;
  final int orderId;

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
  );

  Future<String?> saveAddresses({
    OrderAddress? billing,
    OrderAddress? shipping,
  }) => _write(
    () => _repository.updateAddresses(
      orderId,
      billing: billing,
      shipping: shipping,
    ),
    then: (order) => state.copyWith(order: order),
  );

  Future<String?> saveLines(
    List<LineQuantityChange> changes, {
    List<NewLine> additions = const [],
  }) => _write(
    () => _repository.updateLines(orderId, changes, additions: additions),
    then: (order) => state.copyWith(order: order),
    reloadNotes: true,
  );

  Future<List<ProductHit>> searchProducts(String query) =>
      _repository.searchProducts(query);

  Future<List<VariationHit>> variations(int productId) =>
      _repository.variations(productId);

  Future<String?> addNote(String text, {required bool toCustomer}) => _write(
    () => _repository.addNote(orderId, text, toCustomer: toCustomer),
    then: (note) => state.copyWith(notes: [note, ...state.notes]),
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
  );

  Future<String?> addTracking(NewTracking tracking) => _write(
    () => _repository.addTracking(orderId, tracking),
    then: (list) => state.copyWith(trackings: list),
    // Marking as completed changes the status; notes record it.
    reloadOrder: tracking.markCompleted,
    reloadNotes: true,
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
  );

  Future<String?> refund(RefundRequest request) => _write(
    () => _repository.refund(orderId, request),
    then: (refund) => state.copyWith(refunds: [...state.refunds, refund]),
    // Totals, refunded amount and possibly the status all move.
    reloadOrder: true,
    reloadNotes: true,
  );

  /// Runs one write with the busy flag held, applies [then] to its result,
  /// and optionally re-reads the order and notes afterwards. Returns a
  /// sentence on failure, null on success.
  Future<String?> _write<T>(
    Future<T> Function() call, {
    required OrderDetailState Function(T result) then,
    bool reloadOrder = false,
    bool reloadNotes = false,
  }) async {
    if (state.busy) return 'Still working on the last change.';
    emit(state.copyWith(busy: true));
    try {
      final result = await call();
      emit(then(result));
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
