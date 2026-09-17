import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/utils/store_time.dart';
import '../data/ticket_repository.dart';
import '../domain/support_overview.dart';
import 'support_failure.dart';

class SupportOverviewState extends Equatable {
  const SupportOverviewState({
    this.overview,
    this.isLoading = false,
    this.failure,
    this.retryExhausted = false,
  });

  final SupportOverview? overview;
  final bool isLoading;
  final SupportFailure? failure;

  /// Automatic retries have stopped; only a tap will try again.
  final bool retryExhausted;

  bool get hasData => overview != null;

  SupportOverviewState copyWith({
    SupportOverview? overview,
    bool? isLoading,
    Object? failure = _unset,
    bool? retryExhausted,
  }) {
    return SupportOverviewState(
      overview: overview ?? this.overview,
      isLoading: isLoading ?? this.isLoading,
      failure:
          identical(failure, _unset)
              ? this.failure
              : failure as SupportFailure?,
      retryExhausted: retryExhausted ?? this.retryExhausted,
    );
  }

  static const Object _unset = Object();

  @override
  List<Object?> get props => [overview, isLoading, failure, retryExhausted];
}

/// The dashboard's Support card numbers.
///
/// Retry lives here, not in the widget. The previous card scheduled retries
/// from its build method, and because it shared a bloc with the Support tab,
/// every state it didn't recognise triggered another fetch — a loop that was
/// observed hammering the endpoint sixteen times in one session. A cubit with
/// one timer and a cap can't do that.
class SupportOverviewCubit extends Cubit<SupportOverviewState> {
  SupportOverviewCubit(this._repository) : super(const SupportOverviewState());

  final SupportTicketRepository _repository;

  static const Duration _fresh = Duration(minutes: 3);
  static const int _maxRetries = 4;

  Timer? _retryTimer;
  int _retries = 0;
  int _seq = 0;

  /// Paints last session's numbers before the first fetch, so the dashboard
  /// tile doesn't sit on a skeleton while every tile around it has figures.
  /// Ignored once anything fresher is known; [load] still refreshes it.
  void seed(SupportOverview cached) {
    if (isClosed || state.overview != null) return;
    emit(state.copyWith(overview: cached));
  }

  /// Loads unless the numbers are recent. [force] reloads regardless — for
  /// pull-to-refresh and the manual retry.
  Future<void> load({bool force = false}) async {
    if (isClosed) return;
    final current = state.overview;
    if (!force &&
        current != null &&
        DateTime.now().difference(current.fetchedAt) < _fresh) {
      return;
    }
    if (state.isLoading) return;

    final seq = ++_seq;
    emit(state.copyWith(isLoading: true, failure: null));
    try {
      // "Today" has to be the store's day, and the reporting API wants a zone
      // name for it. Cheap once loaded.
      await StoreTime.ensureLoaded();
      final now = StoreTime.now();
      final overview = await _repository.fetchOverview(
        day: DateTime(now.year, now.month, now.day),
        timezone: StoreTime.ianaName ?? 'UTC',
      );
      if (isClosed || seq != _seq) return;
      _retries = 0;
      emit(SupportOverviewState(overview: overview));
    } catch (e) {
      final failure = await SupportFailure.from(e);
      if (isClosed || seq != _seq) return;
      emit(state.copyWith(isLoading: false, failure: failure));
      _scheduleRetry();
    }
  }

  /// The user tapped "retry": reset the cap so the tap isn't ignored because
  /// the automatic attempts ran out.
  Future<void> retryNow() {
    _retryTimer?.cancel();
    _retries = 0;
    emit(state.copyWith(retryExhausted: false));
    return load(force: true);
  }

  /// 5s, 10s, 20s, 40s, then stop and say so.
  void _scheduleRetry() {
    if (_retries >= _maxRetries) {
      emit(state.copyWith(retryExhausted: true));
      return;
    }
    if (_retryTimer?.isActive ?? false) return;
    final delay = Duration(seconds: 5 * (1 << _retries));
    _retries++;
    _retryTimer = Timer(delay, () => load(force: true));
  }

  @override
  Future<void> close() {
    _retryTimer?.cancel();
    return super.close();
  }
}
