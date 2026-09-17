import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:woo_management_app/features/reviews/bloc/reviews_cubit.dart';
import 'package:woo_management_app/features/reviews/data/reviews_repository.dart';
import 'package:woo_management_app/features/reviews/data/woo_api_client.dart';
import 'package:woo_management_app/features/reviews/domain/product_review.dart';

ProductReview review(int id, {ReviewStatus status = ReviewStatus.hold}) =>
    ProductReview(
      id: id,
      productId: 1,
      productName: 'Amino Complex',
      reviewer: 'Sarah Kim',
      reviewerEmail: 'sarah@example.com',
      text: 'Great stuff',
      rating: 5,
      status: status,
      verified: true,
      createdAt: DateTime.utc(2026, 9, 17),
    );

/// A store with a fixed queue; `fail` makes every write throw.
class FakeReviews implements ReviewsRepository {
  FakeReviews(this.pages, {this.pending = 0});

  /// Pages by filter status wire ('hold', 'approved', ..., 'all').
  final Map<String, List<List<ProductReview>>> pages;
  int pending;
  bool fail = false;
  final List<String> calls = [];
  Completer<void>? gate;

  @override
  Future<ReviewPage> fetchPage({
    ReviewStatus? status,
    int page = 1,
    int perPage = 20,
  }) async {
    calls.add('fetch ${status?.wire ?? 'all'} p$page');
    if (gate != null) await gate!.future;
    if (fail) throw const WooApiException(WooApiErrorKind.network, 'down');
    final list = pages[status?.wire ?? 'all'] ?? const [];
    final items = page <= list.length ? list[page - 1] : <ProductReview>[];
    return ReviewPage(
      items: items,
      page: page,
      total: list.fold(0, (n, p) => n + p.length),
      totalPages: list.length,
    );
  }

  @override
  Future<int> countPending() async {
    calls.add('count');
    if (fail) throw const WooApiException(WooApiErrorKind.server, 'down');
    return pending;
  }

  @override
  Future<ProductReview> setStatus(int id, ReviewStatus status) async {
    calls.add('set $id ${status.wire}');
    if (fail) {
      throw const WooApiException(WooApiErrorKind.forbidden, 'read-only');
    }
    return review(id, status: status);
  }

  @override
  Future<bool?> reviewsEnabled() async => true;

  @override
  Future<void> delete(int id) async {
    calls.add('delete $id');
    if (fail) throw const WooApiException(WooApiErrorKind.server, 'down');
  }
}

void main() {
  group('ReviewsCubit', () {
    test('loads the pending queue first, newest page one', () async {
      final repo = FakeReviews({
        'hold': [
          [review(3), review(2)],
          [review(1)],
        ],
      });
      final cubit = ReviewsCubit(repo);
      await cubit.load();
      expect(cubit.state.filter, ReviewsFilter.pending);
      expect(cubit.state.items.map((r) => r.id), [3, 2]);
      expect(cubit.state.total, 3);
      expect(cubit.state.hasMore, isTrue);
      expect(cubit.state.loading, isFalse);

      await cubit.loadMore();
      expect(cubit.state.items.map((r) => r.id), [3, 2, 1]);
      expect(cubit.state.hasMore, isFalse);
      expect(repo.calls, ['fetch hold p1', 'fetch hold p2']);
    });

    test('switching filter clears the list and ignores a stale page', () async {
      final repo = FakeReviews({
        'hold': [
          [review(3)],
        ],
        'approved': [
          [review(9, status: ReviewStatus.approved)],
        ],
      });
      final cubit = ReviewsCubit(repo);
      await cubit.load();

      repo.gate = Completer<void>();
      final slow = cubit.load(filter: ReviewsFilter.approved); // held
      expect(cubit.state.items, isEmpty);
      expect(cubit.state.loading, isTrue);

      // The person changes their mind before the first answer arrives.
      final gate = repo.gate!;
      repo.gate = null;
      await cubit.load(filter: ReviewsFilter.pending);
      gate.complete();
      await slow;

      expect(cubit.state.filter, ReviewsFilter.pending);
      expect(cubit.state.items.map((r) => r.id), [3]);
    });

    test('a silent refresh keeps the list through a failure', () async {
      final repo = FakeReviews({
        'hold': [
          [review(3)],
        ],
      });
      final cubit = ReviewsCubit(repo);
      await cubit.load();
      repo.fail = true;
      await cubit.load(silent: true);
      expect(cubit.state.items.map((r) => r.id), [3]);
      expect(cubit.state.loading, isFalse);
      expect(cubit.state.failure, contains('Couldn\'t reach the store'));
    });

    test('approving from Pending removes the review at once', () async {
      final repo = FakeReviews({
        'hold': [
          [review(3), review(2)],
        ],
      });
      final cubit = ReviewsCubit(repo);
      await cubit.load();

      final result = await cubit.moderate(review(3), ReviewStatus.approved);
      expect(result, isNull);
      expect(cubit.state.items.map((r) => r.id), [2]);
      expect(cubit.state.total, 1);
      expect(cubit.state.busyIds, isEmpty);
      expect(repo.calls.last, 'set 3 approved');
    });

    test('a refused moderation puts the review back and explains', () async {
      final repo = FakeReviews({
        'hold': [
          [review(3), review(2)],
        ],
      });
      final cubit = ReviewsCubit(repo);
      await cubit.load();
      repo.fail = true;

      final result = await cubit.moderate(review(3), ReviewStatus.spam);
      expect(result, contains('read-only'));
      expect(cubit.state.items.map((r) => r.id), [3, 2]);
      expect(cubit.state.total, 2);
      expect(cubit.state.busyIds, isEmpty);
    });

    test('in the All list a status change keeps the review in place', () async {
      final repo = FakeReviews({
        'all': [
          [review(3), review(2, status: ReviewStatus.approved)],
        ],
      });
      final cubit = ReviewsCubit(repo);
      await cubit.load(filter: ReviewsFilter.all);
      await cubit.moderate(review(3), ReviewStatus.approved);
      expect(cubit.state.items.map((r) => r.id), [3, 2]);
      expect(cubit.state.items.first.status, ReviewStatus.approved);

      // Trash is the exception: it leaves every list.
      await cubit.moderate(
        review(2, status: ReviewStatus.approved),
        ReviewStatus.trash,
      );
      expect(cubit.state.items.map((r) => r.id), [3]);
    });

    test('delete removes now and restores on failure', () async {
      final repo = FakeReviews({
        'hold': [
          [review(3), review(2)],
        ],
      });
      final cubit = ReviewsCubit(repo);
      await cubit.load();
      expect(await cubit.delete(review(3)), isNull);
      expect(cubit.state.items.map((r) => r.id), [2]);

      repo.fail = true;
      expect(await cubit.delete(review(2)), isNotNull);
      expect(cubit.state.items.map((r) => r.id), [2]);
    });
  });

  group('PendingReviewsCubit', () {
    test(
      'counts, keeps the last count through a failure, and adjusts',
      () async {
        final repo = FakeReviews({}, pending: 4);
        final cubit = PendingReviewsCubit(repo);
        await cubit.load();
        expect(cubit.state.count, 4);

        cubit.adjust(-1);
        expect(cubit.state.count, 3);
        cubit.adjust(-10);
        expect(cubit.state.count, 0);

        repo.fail = true;
        await cubit.load();
        expect(cubit.state.count, 0);
        expect(cubit.state.failed, isTrue);
        expect(cubit.state.loading, isFalse);
      },
    );
  });
}
