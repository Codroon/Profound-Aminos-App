import '../domain/product_review.dart';
import 'woo_api_client.dart';

/// Product reviews and their moderation state.
abstract class ReviewsRepository {
  /// Newest first. [status] null means every status except trash.
  Future<ReviewPage> fetchPage({
    ReviewStatus? status,
    int page = 1,
    int perPage = 20,
  });

  /// How many reviews are waiting for approval — the dashboard's number.
  Future<int> countPending();

  /// Moves a review between approved / pending / spam / trash and returns
  /// it as the store now has it.
  Future<ProductReview> setStatus(int id, ReviewStatus status);

  /// Permanently deletes a review. WooCommerce only allows this with
  /// `force=true`; without it the review is trashed instead.
  Future<void> delete(int id);

  /// WooCommerce → Settings → Products → "Enable product reviews". Null when
  /// the setting can't be read; an empty queue then stays unexplained.
  Future<bool?> reviewsEnabled();
}

class WooReviewsRepository implements ReviewsRepository {
  WooReviewsRepository(this._api);

  final WooApiClient _api;

  @override
  Future<ReviewPage> fetchPage({
    ReviewStatus? status,
    int page = 1,
    int perPage = 20,
  }) async {
    final res = await _api.get(
      '/products/reviews',
      query: {
        'page': '$page',
        'per_page': '$perPage',
        'orderby': 'date',
        'order': 'desc',
        // `all` includes trash on some versions; list the three live states
        // explicitly instead.
        'status': status?.wire ?? 'all',
      },
    );
    final items = [
      for (final row in res.list)
        if (row is Map<String, dynamic>) ProductReview.fromJson(row),
    ];
    return ReviewPage(
      items:
          status == null
              ? items.where((r) => r.status != ReviewStatus.trash).toList()
              : items,
      page: page,
      total: res.header('X-WP-Total'),
      totalPages: res.header('X-WP-TotalPages', fallback: 0),
    );
  }

  @override
  Future<int> countPending() async {
    // One item is enough: the count comes from the header.
    final res = await _api.get(
      '/products/reviews',
      query: {'status': ReviewStatus.hold.wire, 'per_page': '1'},
    );
    final fromHeader = res.header('X-WP-Total');
    return fromHeader >= 0 ? fromHeader : res.list.length;
  }

  @override
  Future<ProductReview> setStatus(int id, ReviewStatus status) async {
    final res = await _api.put(
      '/products/reviews/$id',
      body: {'status': status.wire},
    );
    return ProductReview.fromJson(res.map);
  }

  @override
  Future<void> delete(int id) async {
    await _api.delete('/products/reviews/$id', query: {'force': 'true'});
  }

  @override
  Future<bool?> reviewsEnabled() async {
    try {
      final res = await _api.get(
        '/settings/products/woocommerce_enable_reviews',
      );
      final value = res.map['value']?.toString().toLowerCase();
      return value == null ? null : value == 'yes';
    } on WooApiException {
      return null;
    }
  }
}
