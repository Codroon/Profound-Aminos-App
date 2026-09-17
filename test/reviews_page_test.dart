import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:woo_management_app/core/theme/app_theme.dart';
import 'package:woo_management_app/features/reviews/bloc/reviews_cubit.dart';
import 'package:woo_management_app/features/reviews/data/reviews_repository.dart';
import 'package:woo_management_app/features/reviews/data/woo_api_client.dart';
import 'package:woo_management_app/features/reviews/domain/product_review.dart';
import 'package:woo_management_app/features/reviews/presentation/pages/reviews_page.dart';

ProductReview review(
  int id, {
  ReviewStatus status = ReviewStatus.hold,
  int rating = 4,
  String name = 'Sarah Kim',
}) => ProductReview(
  id: id,
  productId: 69,
  productName: 'GLP/GIP-Tz',
  reviewer: name,
  reviewerEmail: 'sarah@example.com',
  text: 'Arrived quickly and exactly as described.',
  rating: rating,
  status: status,
  verified: true,
  createdAt: DateTime.now().subtract(const Duration(hours: 3)),
);

class FakeReviews implements ReviewsRepository {
  FakeReviews(this.byStatus, {this.enabled = true});

  final Map<String, List<ProductReview>> byStatus;
  final bool? enabled;
  bool fail = false;
  final List<String> calls = [];

  @override
  Future<ReviewPage> fetchPage({
    ReviewStatus? status,
    int page = 1,
    int perPage = 20,
  }) async {
    calls.add('fetch ${status?.wire ?? 'all'}');
    if (fail) throw const WooApiException(WooApiErrorKind.network, 'down');
    final items =
        page == 1 ? (byStatus[status?.wire ?? 'all'] ?? []) : <ProductReview>[];
    return ReviewPage(
      items: items,
      page: page,
      total: items.length,
      totalPages: 1,
    );
  }

  @override
  Future<int> countPending() async => byStatus['hold']?.length ?? 0;

  @override
  Future<ProductReview> setStatus(int id, ReviewStatus status) async {
    calls.add('set $id ${status.wire}');
    if (fail) {
      throw const WooApiException(WooApiErrorKind.forbidden, 'read-only');
    }
    return review(id, status: status);
  }

  @override
  Future<bool?> reviewsEnabled() async => enabled;

  @override
  Future<void> delete(int id) async {
    calls.add('delete $id');
  }
}

Future<(FakeReviews, PendingReviewsCubit)> pumpPage(
  WidgetTester tester, {
  Map<String, List<ProductReview>>? reviews,
  bool? reviewsEnabled = true,
}) async {
  final repo = FakeReviews(
    reviews ??
        {
          'hold': [review(1), review(2, name: 'Tom Oduya', rating: 0)],
        },
    enabled: reviewsEnabled,
  );
  final pending = PendingReviewsCubit(repo);
  await pending.load();
  final sl = GetIt.instance;
  if (sl.isRegistered<PendingReviewsCubit>()) {
    sl.unregister<PendingReviewsCubit>();
  }
  sl.registerSingleton<PendingReviewsCubit>(pending);

  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.darkTheme,
      home: BlocProvider(
        create: (_) => ReviewsCubit(repo)..load(),
        child: const ReviewsPage(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (repo, pending);
}

/// A page test that also unmounts at the end: the page's AutoRefresh keeps
/// a periodic timer, and the pending-count cubit lives in get_it.
void testPage(String description, Future<void> Function(WidgetTester) body) {
  testWidgets(description, (tester) async {
    await body(tester);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    final sl = GetIt.instance;
    if (sl.isRegistered<PendingReviewsCubit>()) {
      await sl<PendingReviewsCubit>().close();
      sl.unregister<PendingReviewsCubit>();
    }
  });
}

void main() {
  testPage('lists pending reviews with name, stars, product and Approve', (
    tester,
  ) async {
    await pumpPage(tester);

    expect(find.text('Reviews'), findsOneWidget);
    expect(find.text('2 awaiting approval'), findsOneWidget);
    expect(find.text('Sarah Kim'), findsOneWidget);
    expect(find.text('Tom Oduya'), findsOneWidget);
    expect(find.text('GLP/GIP-Tz'), findsNWidgets(2));
    expect(find.text('Approve'), findsNWidgets(2));
    // Sarah's four filled stars; Tom's none.
    expect(find.byIcon(Icons.star_rounded), findsNWidgets(4));
    expect(find.byIcon(Icons.star_outline_rounded), findsNWidgets(6));
  });

  testPage('Approve removes the review from Pending and updates the count', (
    tester,
  ) async {
    final (repo, pending) = await pumpPage(tester);

    await tester.tap(find.text('Approve').first);
    await tester.pumpAndSettle();

    expect(repo.calls, contains('set 1 approved'));
    expect(find.text('Sarah Kim'), findsNothing);
    expect(find.text('1 awaiting approval'), findsOneWidget);
    expect(pending.state.count, 1);
    expect(find.textContaining('live on the product page'), findsOneWidget);
  });

  testPage('a refused approval puts the review back and says why', (
    tester,
  ) async {
    final (repo, _) = await pumpPage(tester);
    repo.fail = true;

    await tester.tap(find.text('Approve').first);
    await tester.pumpAndSettle();

    expect(find.text('Sarah Kim'), findsOneWidget);
    expect(find.textContaining('read-only'), findsOneWidget);
  });

  testPage('More offers the other states and permanent delete', (tester) async {
    await pumpPage(tester);

    await tester.tap(find.byTooltip('More').first);
    await tester.pumpAndSettle();

    expect(find.text('Mark as spam'), findsOneWidget);
    expect(find.text('Move to trash'), findsOneWidget);
    expect(find.text('Delete permanently'), findsOneWidget);
    // Already pending, so that option is absent.
    expect(find.text('Mark as pending'), findsNothing);

    await tester.tap(find.text('Mark as spam'));
    await tester.pumpAndSettle();
    expect(find.text('Sarah Kim'), findsNothing);
    expect(find.text('Marked as spam.'), findsOneWidget);
  });

  testPage('switching to All loads that filter', (tester) async {
    final (repo, _) = await pumpPage(
      tester,
      reviews: {
        'hold': [review(1)],
        'all': [
          review(1),
          review(5, status: ReviewStatus.approved, name: 'Ana Ruiz'),
        ],
      },
    );
    await tester.tap(find.text('All'));
    await tester.pumpAndSettle();
    expect(repo.calls.last, 'fetch all');
    expect(find.text('Ana Ruiz'), findsOneWidget);
    expect(find.text('Unapprove'), findsOneWidget);
    expect(find.text('2 reviews'), findsOneWidget);
  });

  testPage('an empty queue says so', (tester) async {
    await pumpPage(tester, reviews: {});
    expect(find.text('Nothing waiting'), findsOneWidget);
    expect(find.text('You\'re all caught up'), findsOneWidget);
  });

  testPage('an empty queue with reviews switched off says that instead', (
    tester,
  ) async {
    await pumpPage(tester, reviews: {}, reviewsEnabled: false);
    expect(find.text('Reviews are switched off'), findsOneWidget);
  });
}
