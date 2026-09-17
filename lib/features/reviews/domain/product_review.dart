import 'package:equatable/equatable.dart';

import '../../../core/utils/html_text.dart';

/// Where a review sits in WooCommerce's moderation queue.
///
/// `hold` is what a new review lands in when the store moderates comments;
/// it's invisible on the product page until someone approves it — which is
/// the whole reason this screen exists.
enum ReviewStatus {
  approved('approved', 'Approved'),
  hold('hold', 'Pending'),
  spam('spam', 'Spam'),
  trash('trash', 'Trash');

  const ReviewStatus(this.wire, this.label);

  /// The value WooCommerce uses in `status` fields and query params.
  final String wire;
  final String label;

  static ReviewStatus? fromWire(String? raw) {
    final v = (raw ?? '').trim().toLowerCase();
    for (final s in values) {
      if (s.wire == v) return s;
    }
    return null;
  }
}

/// One product review, as `GET /wc/v3/products/reviews` returns it.
class ProductReview extends Equatable {
  const ProductReview({
    required this.id,
    required this.productId,
    required this.productName,
    required this.reviewer,
    required this.reviewerEmail,
    required this.text,
    required this.rating,
    required this.status,
    required this.verified,
    required this.createdAt,
    this.productPermalink,
    this.avatarUrl,
  });

  final int id;
  final int productId;
  final String productName;
  final String reviewer;
  final String reviewerEmail;

  /// The review body as plain text; WooCommerce sends HTML.
  final String text;

  /// 0–5. Zero means the reviewer left no stars.
  final int rating;
  final ReviewStatus status;

  /// The reviewer bought the product through this store.
  final bool verified;

  /// UTC. WooCommerce sends `date_created_gmt` without a zone suffix.
  final DateTime? createdAt;
  final String? productPermalink;
  final String? avatarUrl;

  factory ProductReview.fromJson(Map<String, dynamic> json) {
    final avatars = json['reviewer_avatar_urls'];
    String? avatar;
    if (avatars is Map && avatars.isNotEmpty) {
      avatar =
          (avatars['96'] ?? avatars['48'] ?? avatars.values.first)?.toString();
    }
    final gmt = json['date_created_gmt']?.toString();
    final created =
        gmt == null || gmt.isEmpty
            ? null
            : DateTime.tryParse(gmt.endsWith('Z') ? gmt : '${gmt}Z');
    return ProductReview(
      id: _int(json['id']),
      productId: _int(json['product_id']),
      productName: (json['product_name']?.toString() ?? '').trim(),
      reviewer: (json['reviewer']?.toString() ?? '').trim(),
      reviewerEmail: (json['reviewer_email']?.toString() ?? '').trim(),
      text: htmlToPlainText(json['review']?.toString() ?? '').trim(),
      rating: _int(json['rating']).clamp(0, 5),
      status:
          ReviewStatus.fromWire(json['status']?.toString()) ??
          ReviewStatus.hold,
      verified: json['verified'] == true,
      createdAt: created,
      productPermalink: json['product_permalink']?.toString(),
      avatarUrl: avatar,
    );
  }

  ProductReview copyWith({ReviewStatus? status}) => ProductReview(
    id: id,
    productId: productId,
    productName: productName,
    reviewer: reviewer,
    reviewerEmail: reviewerEmail,
    text: text,
    rating: rating,
    status: status ?? this.status,
    verified: verified,
    createdAt: createdAt,
    productPermalink: productPermalink,
    avatarUrl: avatarUrl,
  );

  /// "Sarah K." style initials for the avatar fallback.
  String get initials {
    final parts = reviewer.split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
    if (parts.isEmpty) return reviewerEmail.isEmpty ? '?' : reviewerEmail[0];
    return parts.take(2).map((p) => p[0].toUpperCase()).join();
  }

  @override
  List<Object?> get props => [
    id,
    productId,
    productName,
    reviewer,
    reviewerEmail,
    text,
    rating,
    status,
    verified,
    createdAt,
    productPermalink,
    avatarUrl,
  ];
}

/// One page of reviews plus what the `X-WP-Total*` headers said.
class ReviewPage extends Equatable {
  const ReviewPage({
    required this.items,
    required this.page,
    required this.total,
    required this.totalPages,
  });

  final List<ProductReview> items;
  final int page;

  /// Reviews matching the filter across all pages; -1 when the header was
  /// missing (a proxy stripped it), in which case [hasMore] falls back to
  /// "the page was full".
  final int total;
  final int totalPages;

  bool get hasMore => totalPages > 0 ? page < totalPages : items.isNotEmpty;

  @override
  List<Object?> get props => [items, page, total, totalPages];
}

int _int(Object? v) => v == null ? 0 : (int.tryParse(v.toString()) ?? 0);
