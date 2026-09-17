import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/theme/app_tokens.dart';
import '../../../../core/utils/app_format.dart';
import '../../domain/product_review.dart';

/// One review with the decision it needs.
///
/// The primary action depends on where the review is: a pending review's
/// is Approve, an approved one's is Unapprove, a spam one's is Not spam.
/// Everything else lives behind the more button, so the common decision is
/// one tap and the destructive ones are two.
class ReviewTile extends StatelessWidget {
  const ReviewTile({
    super.key,
    required this.review,
    required this.busy,
    required this.onPrimary,
    required this.onMore,
  });

  final ProductReview review;
  final bool busy;

  /// The status the primary button moves the review to.
  final void Function(ReviewStatus to) onPrimary;
  final VoidCallback onMore;

  (String label, ReviewStatus to, bool filled) get _primary => switch (review
      .status) {
    ReviewStatus.hold => ('Approve', ReviewStatus.approved, true),
    ReviewStatus.approved => ('Unapprove', ReviewStatus.hold, false),
    ReviewStatus.spam => ('Not spam', ReviewStatus.approved, false),
    ReviewStatus.trash => ('Restore', ReviewStatus.hold, false),
  };

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final (label, to, filled) = _primary;
    final r = review;

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: t.border.withValues(alpha: dark ? 0.55 : 0.75),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              _Avatar(review: r),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            r.reviewer.isEmpty ? r.reviewerEmail : r.reviewer,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: t.textPrimary,
                            ),
                          ),
                        ),
                        if (r.verified) ...[
                          const SizedBox(width: 5),
                          Tooltip(
                            message: 'Verified purchase',
                            child: Icon(
                              Icons.verified_rounded,
                              size: 16,
                              color: t.success,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    _Stars(rating: r.rating),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                AppFormat.relativeCompact(r.createdAt),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: t.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            r.productName.isEmpty ? 'Product #${r.productId}' : r.productName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: t.primary,
            ),
          ),
          if (r.text.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              r.text,
              maxLines: 8,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14,
                height: 1.45,
                color: t.textPrimary,
              ),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              if (filled)
                FilledButton(
                  onPressed: busy ? null : () => _tap(() => onPrimary(to)),
                  style: FilledButton.styleFrom(
                    backgroundColor: t.primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 10,
                    ),
                    minimumSize: const Size(0, 38),
                    textStyle: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(11),
                    ),
                  ),
                  child: _ButtonChild(label: label, busy: busy),
                )
              else
                OutlinedButton(
                  onPressed: busy ? null : () => _tap(() => onPrimary(to)),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: t.textPrimary,
                    side: BorderSide(color: t.border),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    minimumSize: const Size(0, 38),
                    textStyle: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(11),
                    ),
                  ),
                  child: _ButtonChild(label: label, busy: busy),
                ),
              const Spacer(),
              IconButton(
                tooltip: 'More',
                onPressed: busy ? null : () => _tap(onMore),
                icon: Icon(Icons.more_horiz_rounded, color: t.textSecondary),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static void _tap(VoidCallback action) {
    HapticFeedback.selectionClick();
    action();
  }
}

class _ButtonChild extends StatelessWidget {
  const _ButtonChild({required this.label, required this.busy});

  final String label;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    if (!busy) return Text(label);
    return const SizedBox(
      width: 16,
      height: 16,
      child: CircularProgressIndicator(strokeWidth: 2),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.review});

  final ProductReview review;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fallback = Container(
      alignment: Alignment.center,
      color: t.primary.withValues(alpha: dark ? 0.2 : 0.12),
      child: Text(
        review.initials,
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w800,
          color: t.primary,
        ),
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: SizedBox(
        width: 40,
        height: 40,
        child:
            review.avatarUrl == null
                ? fallback
                : CachedNetworkImage(
                  imageUrl: review.avatarUrl!,
                  fit: BoxFit.cover,
                  placeholder: (_, __) => fallback,
                  errorWidget: (_, __, ___) => fallback,
                ),
      ),
    );
  }
}

/// Five stars; a rating of zero draws them all hollow.
class _Stars extends StatelessWidget {
  const _Stars({required this.rating});

  final int rating;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Semantics(
      label: rating == 0 ? 'No star rating' : '$rating out of 5 stars',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 1; i <= 5; i++)
            Icon(
              i <= rating ? Icons.star_rounded : Icons.star_outline_rounded,
              size: 16,
              color:
                  i <= rating
                      ? t.warning
                      : t.textSecondary.withValues(alpha: 0.5),
            ),
        ],
      ),
    );
  }
}
