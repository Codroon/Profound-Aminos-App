import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/utils/app_logger.dart';
import '../data/reviews_repository.dart';
import '../data/woo_api_client.dart';
import '../domain/product_review.dart';

/// What the list is showing. Pending first: it's the queue that needs a
/// decision, and the reason the screen exists.
enum ReviewsFilter {
  pending('Pending', ReviewStatus.hold),
  approved('Approved', ReviewStatus.approved),
  spam('Spam', ReviewStatus.spam),
  all('All', null);

  const ReviewsFilter(this.label, this.status);

  final String label;

  /// Null asks the repository for every live status.
  final ReviewStatus? status;
}

class ReviewsState extends Equatable {
  const ReviewsState({
    this.filter = ReviewsFilter.pending,
    this.items = const [],
    this.total = -1,
    this.page = 0,
    this.hasMore = false,
    this.loading = false,
    this.loadingMore = false,
    this.failure,
    this.busyIds = const {},
    this.reviewsEnabled,
  });

  final ReviewsFilter filter;
  final List<ProductReview> items;

  /// Reviews matching the filter across all pages; -1 until known.
  final int total;
  final int page;
  final bool hasMore;

  /// First page in flight with nothing to show yet.
  final bool loading;
  final bool loadingMore;

  /// A sentence for the person, or null.
  final String? failure;

  /// Reviews with a moderation call in flight, so their buttons can wait.
  final Set<int> busyIds;

  /// WooCommerce's "Enable product reviews" switch; null until read or when
  /// it couldn't be. False explains an empty queue.
  final bool? reviewsEnabled;

  bool get hasData => page > 0;

  ReviewsState copyWith({
    ReviewsFilter? filter,
    List<ProductReview>? items,
    int? total,
    int? page,
    bool? hasMore,
    bool? loading,
    bool? loadingMore,
    Object? failure = _unset,
    Set<int>? busyIds,
    Object? reviewsEnabled = _unset,
  }) {
    return ReviewsState(
      filter: filter ?? this.filter,
      items: items ?? this.items,
      total: total ?? this.total,
      page: page ?? this.page,
      hasMore: hasMore ?? this.hasMore,
      loading: loading ?? this.loading,
      loadingMore: loadingMore ?? this.loadingMore,
      failure: identical(failure, _unset) ? this.failure : failure as String?,
      busyIds: busyIds ?? this.busyIds,
      reviewsEnabled:
          identical(reviewsEnabled, _unset)
              ? this.reviewsEnabled
              : reviewsEnabled as bool?,
    );
  }

  static const Object _unset = Object();

  @override
  List<Object?> get props => [
    filter,
    items,
    total,
    page,
    hasMore,
    loading,
    loadingMore,
    failure,
    busyIds,
    reviewsEnabled,
  ];
}

/// The reviews list and its moderation actions.
///
/// Actions are optimistic: a review approved from the Pending list leaves
/// the list at once, and comes back (with the failure) if the store says no.
/// The list keeps whatever it had through a failed refresh, so a flaky
/// connection never blanks a queue someone is working through.
class ReviewsCubit extends Cubit<ReviewsState> {
  ReviewsCubit(this._repository) : super(const ReviewsState());

  final ReviewsRepository _repository;
  static const int pageSize = 20;

  int _seq = 0;

  Future<void> load({ReviewsFilter? filter, bool silent = false}) async {
    final target = filter ?? state.filter;
    final switching = target != state.filter;
    final seq = ++_seq;
    emit(
      state.copyWith(
        filter: target,
        // A silent refresh of the same filter keeps the list on screen.
        loading: switching || !silent || !state.hasData,
        items: switching ? const [] : null,
        page: switching ? 0 : null,
        failure: null,
      ),
    );
    try {
      final result = await _repository.fetchPage(
        status: target.status,
        page: 1,
        perPage: pageSize,
      );
      if (seq != _seq) return;
      emit(
        state.copyWith(
          items: result.items,
          total: result.total,
          page: 1,
          hasMore: result.hasMore,
          loading: false,
          loadingMore: false,
        ),
      );
      // An empty queue is only worth explaining once; read the switch when
      // there's nothing to show and it hasn't been read yet.
      if (result.items.isEmpty && state.reviewsEnabled == null) {
        final enabled = await _repository.reviewsEnabled();
        if (seq != _seq) return;
        emit(state.copyWith(reviewsEnabled: enabled));
      }
    } catch (e) {
      if (seq != _seq) return;
      AppLog.error('Reviews', 'load failed: $e');
      emit(state.copyWith(loading: false, failure: _describe(e)));
    }
  }

  Future<void> loadMore() async {
    if (!state.hasMore || state.loadingMore || state.loading) return;
    final seq = _seq;
    final next = state.page + 1;
    emit(state.copyWith(loadingMore: true));
    try {
      final result = await _repository.fetchPage(
        status: state.filter.status,
        page: next,
        perPage: pageSize,
      );
      if (seq != _seq) return;
      final seen = {for (final r in state.items) r.id};
      emit(
        state.copyWith(
          items: [
            ...state.items,
            for (final r in result.items)
              if (!seen.contains(r.id)) r,
          ],
          total: result.total,
          page: next,
          hasMore: result.hasMore,
          loadingMore: false,
        ),
      );
    } catch (e) {
      if (seq != _seq) return;
      AppLog.error('Reviews', 'loadMore failed: $e');
      emit(state.copyWith(loadingMore: false, failure: _describe(e)));
    }
  }

  /// Moves [review] to [status]. Returns the failure sentence, or null on
  /// success, so the screen can offer Undo or explain.
  Future<String?> moderate(ProductReview review, ReviewStatus status) async {
    if (state.busyIds.contains(review.id)) return null;
    final before = state.items;
    final beforeTotal = state.total;
    _apply(review.copyWith(status: status));
    emit(state.copyWith(busyIds: {...state.busyIds, review.id}));
    try {
      final updated = await _repository.setStatus(review.id, status);
      // The store's own view of the review wins over the optimistic one.
      if (_fits(updated)) _replace(updated);
      return null;
    } catch (e) {
      AppLog.error('Reviews', 'moderate failed: $e');
      emit(state.copyWith(items: before, total: beforeTotal));
      return _describe(e);
    } finally {
      emit(state.copyWith(busyIds: {...state.busyIds}..remove(review.id)));
    }
  }

  /// Permanently deletes [review]. Returns the failure sentence or null.
  Future<String?> delete(ProductReview review) async {
    if (state.busyIds.contains(review.id)) return null;
    final before = state.items;
    final beforeTotal = state.total;
    emit(
      state.copyWith(
        items: [
          for (final r in state.items)
            if (r.id != review.id) r,
        ],
        total: beforeTotal > 0 ? beforeTotal - 1 : beforeTotal,
        busyIds: {...state.busyIds, review.id},
      ),
    );
    try {
      await _repository.delete(review.id);
      return null;
    } catch (e) {
      AppLog.error('Reviews', 'delete failed: $e');
      emit(state.copyWith(items: before, total: beforeTotal));
      return _describe(e);
    } finally {
      emit(state.copyWith(busyIds: {...state.busyIds}..remove(review.id)));
    }
  }

  /// Whether a review with this status belongs in the current list.
  bool _fits(ProductReview r) {
    final s = state.filter.status;
    if (s == null) return r.status != ReviewStatus.trash;
    return r.status == s;
  }

  /// Optimistic update: keep it in place if it still fits, drop it if not.
  void _apply(ProductReview r) {
    if (_fits(r)) {
      _replace(r);
      return;
    }
    emit(
      state.copyWith(
        items: [
          for (final item in state.items)
            if (item.id != r.id) item,
        ],
        total: state.total > 0 ? state.total - 1 : state.total,
      ),
    );
  }

  void _replace(ProductReview r) {
    emit(
      state.copyWith(
        items: [for (final item in state.items) item.id == r.id ? r : item],
      ),
    );
  }

  static String _describe(Object e) {
    if (e is WooApiException) return e.userMessage;
    return 'Something went wrong talking to the store.';
  }
}

/// The dashboard's number: how many reviews are waiting for approval.
///
/// Its own cubit rather than a field on [ReviewsCubit], because the
/// dashboard shouldn't have to load a page of reviews to print a count.
class PendingReviewsCubit extends Cubit<PendingReviewsState> {
  PendingReviewsCubit(this._repository) : super(const PendingReviewsState());

  final ReviewsRepository _repository;
  int _seq = 0;

  Future<void> load() async {
    final seq = ++_seq;
    emit(state.copyWith(loading: true));
    try {
      final count = await _repository.countPending();
      if (seq != _seq) return;
      emit(PendingReviewsState(count: count, loading: false));
    } catch (e) {
      if (seq != _seq) return;
      AppLog.error('Reviews', 'pending count failed: $e');
      emit(state.copyWith(loading: false, failed: true));
    }
  }

  /// Called by the reviews screen after a moderation so the tile agrees
  /// with the queue without another round-trip.
  void adjust(int delta) {
    final c = state.count;
    if (c == null) return;
    emit(state.copyWith(count: (c + delta).clamp(0, 1 << 30)));
  }
}

class PendingReviewsState extends Equatable {
  const PendingReviewsState({
    this.count,
    this.loading = false,
    this.failed = false,
  });

  /// Null until the first load lands.
  final int? count;
  final bool loading;
  final bool failed;

  PendingReviewsState copyWith({int? count, bool? loading, bool? failed}) =>
      PendingReviewsState(
        count: count ?? this.count,
        loading: loading ?? this.loading,
        failed: failed ?? this.failed,
      );

  @override
  List<Object?> get props => [count, loading, failed];
}
