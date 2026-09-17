import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../data/ticket_repository.dart';
import '../domain/ticket.dart';
import '../domain/ticket_status.dart';
import 'support_failure.dart';

// ---------------------------------------------------------------------------
// Events
// ---------------------------------------------------------------------------

sealed class TicketListEvent extends Equatable {
  const TicketListEvent();

  @override
  List<Object?> get props => const [];
}

/// Show this filter. Serves both the first load and a filter change; a filter
/// seen recently comes back from memory while a refresh runs behind it.
class TicketListRequested extends TicketListEvent {
  const TicketListRequested({this.status});

  /// Null means every status.
  final TicketStatus? status;

  @override
  List<Object?> get props => [status];
}

/// Pull-to-refresh: reload the current filter from the top.
class TicketListRefreshed extends TicketListEvent {
  const TicketListRefreshed();
}

/// The user is near the bottom; fetch the next page.
class TicketListMoreRequested extends TicketListEvent {
  const TicketListMoreRequested();
}

/// A ticket changed elsewhere (the conversation screen); patch it in place.
class TicketListTicketChanged extends TicketListEvent {
  const TicketListTicketChanged(this.ticket);

  final Ticket ticket;

  @override
  List<Object?> get props => [ticket];
}

// ---------------------------------------------------------------------------
// State
// ---------------------------------------------------------------------------

enum TicketListStatus { initial, loading, ready, failure }

class TicketListState extends Equatable {
  const TicketListState({
    this.filter,
    this.status = TicketListStatus.initial,
    this.tickets = const [],
    this.nextCursor,
    this.isLoadingMore = false,
    this.failure,
    this.loadedAt,
  });

  final TicketStatus? filter;
  final TicketListStatus status;
  final List<Ticket> tickets;
  final String? nextCursor;
  final bool isLoadingMore;

  /// Set when the last load failed. The tickets from before are kept, so a
  /// screen can show them with a notice instead of wiping the inbox.
  final SupportFailure? failure;

  final DateTime? loadedAt;

  bool get hasMore => nextCursor != null && nextCursor!.isNotEmpty;

  /// Loading with something already on screen — draw the list, not a shimmer.
  bool get isRefreshing =>
      status == TicketListStatus.loading && tickets.isNotEmpty;

  bool isFresh(Duration ttl) =>
      loadedAt != null && DateTime.now().difference(loadedAt!) < ttl;

  static const Object _unset = Object();

  TicketListState copyWith({
    Object? filter = _unset,
    TicketListStatus? status,
    List<Ticket>? tickets,
    Object? nextCursor = _unset,
    bool? isLoadingMore,
    Object? failure = _unset,
    Object? loadedAt = _unset,
  }) {
    return TicketListState(
      filter: identical(filter, _unset) ? this.filter : filter as TicketStatus?,
      status: status ?? this.status,
      tickets: tickets ?? this.tickets,
      nextCursor:
          identical(nextCursor, _unset)
              ? this.nextCursor
              : nextCursor as String?,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      failure:
          identical(failure, _unset)
              ? this.failure
              : failure as SupportFailure?,
      loadedAt:
          identical(loadedAt, _unset) ? this.loadedAt : loadedAt as DateTime?,
    );
  }

  @override
  List<Object?> get props => [
    filter,
    status,
    tickets,
    nextCursor,
    isLoadingMore,
    failure,
    loadedAt,
  ];
}

// ---------------------------------------------------------------------------
// Bloc
// ---------------------------------------------------------------------------

/// The inbox: one filter at a time, paged by cursor, newest activity first.
///
/// Each filter's last page set is kept in memory, so flipping Open → Snoozed
/// → Open paints instantly and only refreshes behind the scenes once the copy
/// is older than [_fresh]. The old support bloc reloaded from the network on
/// every filter tap and blanked the list while it did.
class TicketListBloc extends Bloc<TicketListEvent, TicketListState> {
  TicketListBloc(this._repository) : super(const TicketListState()) {
    on<TicketListRequested>(_onRequested);
    on<TicketListRefreshed>(_onRefreshed);
    on<TicketListMoreRequested>(_onMoreRequested);
    on<TicketListTicketChanged>(_onTicketChanged);
  }

  final SupportTicketRepository _repository;

  static const int pageSize = 20;
  static const Duration _fresh = Duration(minutes: 2);

  final Map<TicketStatus?, TicketListState> _cache = {};

  /// Bumped on every first-page load so a slow response for a filter the user
  /// has already left can't overwrite the one they're looking at.
  int _loadSeq = 0;

  Future<void> _onRequested(
    TicketListRequested event,
    Emitter<TicketListState> emit,
  ) async {
    final cached = _cache[event.status];
    if (cached != null && cached.isFresh(_fresh)) {
      emit(cached);
      return;
    }
    await _loadFirstPage(event.status, emit, stale: cached);
  }

  Future<void> _onRefreshed(
    TicketListRefreshed event,
    Emitter<TicketListState> emit,
  ) async {
    await _loadFirstPage(state.filter, emit, stale: state);
  }

  Future<void> _loadFirstPage(
    TicketStatus? filter,
    Emitter<TicketListState> emit, {
    TicketListState? stale,
  }) async {
    final seq = ++_loadSeq;
    emit(
      TicketListState(
        filter: filter,
        status: TicketListStatus.loading,
        tickets: stale?.tickets ?? const [],
        nextCursor: stale?.nextCursor,
        loadedAt: stale?.loadedAt,
      ),
    );

    try {
      final page = await _repository.fetchPage(
        status: filter,
        perPage: pageSize,
      );
      if (seq != _loadSeq) return;
      final loaded = TicketListState(
        filter: filter,
        status: TicketListStatus.ready,
        tickets: page.tickets,
        nextCursor: page.nextCursor,
        loadedAt: DateTime.now(),
      );
      _cache[filter] = loaded;
      emit(loaded);
    } catch (e) {
      final failure = await SupportFailure.from(e);
      if (seq != _loadSeq) return;
      emit(state.copyWith(status: TicketListStatus.failure, failure: failure));
    }
  }

  Future<void> _onMoreRequested(
    TicketListMoreRequested event,
    Emitter<TicketListState> emit,
  ) async {
    if (!state.hasMore ||
        state.isLoadingMore ||
        state.status != TicketListStatus.ready) {
      return;
    }
    final filter = state.filter;
    final seq = _loadSeq;
    emit(state.copyWith(isLoadingMore: true));

    try {
      final page = await _repository.fetchPage(
        status: filter,
        cursor: state.nextCursor,
        perPage: pageSize,
      );
      if (seq != _loadSeq) return;
      final known = state.tickets.map((t) => t.id).toSet();
      final appended = [
        ...state.tickets,
        // A ticket updated between two page fetches can appear twice.
        ...page.tickets.where((t) => !known.contains(t.id)),
      ];
      final next = state.copyWith(
        tickets: appended,
        nextCursor: page.nextCursor,
        isLoadingMore: false,
      );
      _cache[filter] = next;
      emit(next);
    } catch (e) {
      if (seq != _loadSeq) return;
      // Keep what's loaded; stop asking for more so a failing endpoint isn't
      // hammered on every scroll.
      emit(state.copyWith(isLoadingMore: false, nextCursor: null));
    }
  }

  void _onTicketChanged(
    TicketListTicketChanged event,
    Emitter<TicketListState> emit,
  ) {
    final updated = event.ticket;
    for (final entry in _cache.entries.toList()) {
      _cache[entry.key] = _patch(entry.value, updated);
    }
    emit(_patch(state, updated));
  }

  /// Replaces the ticket where present, or drops it when it no longer belongs
  /// under this filter (closing a ticket removes it from the Open list). A
  /// ticket that has moved *into* a filter shows up on the next refresh — the
  /// list is newest-first and we'd only be guessing at its position.
  TicketListState _patch(TicketListState s, Ticket updated) {
    final index = s.tickets.indexWhere((t) => t.id == updated.id);
    if (index < 0) return s;
    final tickets = List<Ticket>.of(s.tickets);
    final belongs = s.filter == null || updated.status == s.filter;
    if (belongs) {
      tickets[index] = updated;
    } else {
      tickets.removeAt(index);
    }
    return s.copyWith(tickets: tickets);
  }
}
