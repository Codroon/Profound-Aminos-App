import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/di/injection_container.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../widgets/app_toast.dart';
import '../../../../widgets/auto_refresh.dart';
import '../../../../widgets/confirm_sheet.dart';
import '../../../../widgets/status_view.dart';
import '../../bloc/reviews_cubit.dart';
import '../../domain/product_review.dart';
import '../widgets/review_tile.dart';

/// Product reviews, pending ones first, with approve / spam / trash a tap
/// away — the moderation queue WooCommerce otherwise keeps in wp-admin.
class ReviewsPage extends StatefulWidget {
  const ReviewsPage({super.key});

  @override
  State<ReviewsPage> createState() => _ReviewsPageState();
}

class _ReviewsPageState extends State<ReviewsPage> {
  final ScrollController _scroll = ScrollController();
  late final ReviewsCubit _cubit;
  final PendingReviewsCubit _pending = sl<PendingReviewsCubit>();

  @override
  void initState() {
    super.initState();
    _cubit = context.read<ReviewsCubit>();
    _scroll.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    if (_scroll.position.pixels >= _scroll.position.maxScrollExtent - 320) {
      _cubit.loadMore();
    }
  }

  Future<void> _autoRefresh() async {
    if (_scroll.hasClients && _scroll.offset > 80) return;
    final s = _cubit.state;
    if (s.loading || s.busyIds.isNotEmpty) return;
    await _cubit.load(silent: true);
  }

  Future<void> _moderate(ProductReview review, ReviewStatus to) async {
    final wasPending = review.status == ReviewStatus.hold;
    final error = await _cubit.moderate(review, to);
    if (!mounted) return;
    if (error != null) {
      AppToast.error(context, error);
      return;
    }
    // Keep the dashboard's count honest without another round-trip.
    if (wasPending && to != ReviewStatus.hold) _pending.adjust(-1);
    if (!wasPending && to == ReviewStatus.hold) _pending.adjust(1);
    AppToast.success(context, switch (to) {
      ReviewStatus.approved => 'Approved — it\'s live on the product page.',
      ReviewStatus.hold => 'Moved back to pending.',
      ReviewStatus.spam => 'Marked as spam.',
      ReviewStatus.trash => 'Moved to trash.',
    });
  }

  Future<void> _delete(ProductReview review) async {
    final ok = await ConfirmSheet.show(
      context,
      title: 'Delete this review?',
      message:
          'It\'s removed from the store for good. Trash keeps it '
          'recoverable if you\'d rather.',
      confirmLabel: 'Delete',
      destructive: true,
      icon: Icons.delete_outline_rounded,
    );
    if (!ok || !mounted) return;
    final wasPending = review.status == ReviewStatus.hold;
    final error = await _cubit.delete(review);
    if (!mounted) return;
    if (error != null) {
      AppToast.error(context, error);
      return;
    }
    if (wasPending) _pending.adjust(-1);
    AppToast.success(context, 'Review deleted.');
  }

  Future<void> _more(ProductReview review) async {
    final choice = await _ReviewActionsSheet.show(context, review: review);
    if (choice == null || !mounted) return;
    switch (choice) {
      case _ReviewAction.approve:
        await _moderate(review, ReviewStatus.approved);
      case _ReviewAction.pending:
        await _moderate(review, ReviewStatus.hold);
      case _ReviewAction.spam:
        await _moderate(review, ReviewStatus.spam);
      case _ReviewAction.trash:
        await _moderate(review, ReviewStatus.trash);
      case _ReviewAction.delete:
        await _delete(review);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Scaffold(
      backgroundColor: t.background,
      body: SafeArea(
        bottom: false,
        child: AutoRefresh(
          tag: 'Reviews',
          onRefresh: _autoRefresh,
          child: BlocListener<ReviewsCubit, ReviewsState>(
            listenWhen:
                (a, b) =>
                    b.failure != null && b.failure != a.failure && b.hasData,
            listener:
                (context, state) => AppToast.error(context, state.failure!),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                BlocBuilder<ReviewsCubit, ReviewsState>(
                  builder:
                      (context, state) => _Header(
                        state: state,
                        onFilter: (f) => _cubit.load(filter: f),
                      ),
                ),
                Expanded(
                  child: BlocBuilder<ReviewsCubit, ReviewsState>(
                    builder: (context, state) {
                      if (!state.hasData && state.loading) {
                        return const _Skeleton();
                      }
                      if (!state.hasData && state.failure != null) {
                        return StatusView.failed(
                          title: 'Couldn\'t load reviews',
                          detail: state.failure,
                          actionLabel: 'Try again',
                          onAction: () => _cubit.load(),
                        );
                      }
                      if (state.items.isEmpty &&
                          state.reviewsEnabled == false) {
                        return StatusView.empty(
                          icon: Icons.rate_review_outlined,
                          title: 'Reviews are switched off',
                          detail:
                              'Turn on "Enable product reviews" under '
                              'WooCommerce → Settings → Products and they '
                              'will start arriving here.',
                        );
                      }
                      if (state.items.isEmpty) {
                        return StatusView.empty(
                          icon: Icons.rate_review_outlined,
                          title: switch (state.filter) {
                            ReviewsFilter.pending => 'Nothing waiting',
                            ReviewsFilter.approved => 'No approved reviews yet',
                            ReviewsFilter.spam => 'No spam',
                            ReviewsFilter.all => 'No reviews yet',
                          },
                          detail:
                              state.filter == ReviewsFilter.pending
                                  ? 'New reviews land here until you approve them.'
                                  : null,
                        );
                      }
                      return _list(state);
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _list(ReviewsState state) {
    final t = context.tokens;
    return RefreshIndicator(
      color: t.primary,
      backgroundColor: t.surface,
      onRefresh: () => _cubit.load(silent: true),
      child: ListView.separated(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        itemCount: state.items.length + (state.loadingMore ? 1 : 0),
        separatorBuilder: (_, __) => const SizedBox(height: 10),
        itemBuilder: (context, i) {
          if (i >= state.items.length) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: t.textSecondary,
                  ),
                ),
              ),
            );
          }
          final review = state.items[i];
          return ReviewTile(
            key: ValueKey(review.id),
            review: review,
            busy: state.busyIds.contains(review.id),
            onPrimary: (to) => _moderate(review, to),
            onMore: () => _more(review),
          );
        },
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.state, required this.onFilter});

  final ReviewsState state;
  final ValueChanged<ReviewsFilter> onFilter;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final subtitle = switch (state) {
      ReviewsState(hasData: false) => 'Loading…',
      ReviewsState(total: < 0) => state.filter.label,
      ReviewsState(filter: ReviewsFilter.pending, total: 0) =>
        'You\'re all caught up',
      ReviewsState(filter: ReviewsFilter.pending, total: final n) =>
        '$n awaiting approval',
      ReviewsState(total: final n) => '$n ${n == 1 ? 'review' : 'reviews'}',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 20, 0),
          child: Row(
            children: [
              IconButton(
                tooltip: 'Back',
                onPressed: () => Navigator.of(context).maybePop(),
                icon: Icon(
                  Icons.arrow_back_ios_new_rounded,
                  size: 20,
                  color: t.textPrimary,
                ),
              ),
              const SizedBox(width: 2),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Reviews',
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.5,
                        color: t.textPrimary,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: TextStyle(fontSize: 13.5, color: t.textSecondary),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              for (final f in ReviewsFilter.values) ...[
                _FilterPill(
                  label: f.label,
                  selected: f == state.filter,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    onFilter(f);
                  },
                ),
                const SizedBox(width: 8),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
      ],
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? t.primary : t.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: selected ? t.primary : t.border),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            color: selected ? Colors.white : t.textPrimary,
          ),
        ),
      ),
    );
  }
}

class _Skeleton extends StatelessWidget {
  const _Skeleton();

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
      itemCount: 4,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder:
          (_, __) => Container(
            height: 150,
            decoration: BoxDecoration(
              color: t.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: t.border.withValues(alpha: 0.5)),
            ),
          ),
    );
  }
}

enum _ReviewAction { approve, pending, spam, trash, delete }

/// The other places a review can go, plus permanent deletion.
class _ReviewActionsSheet extends StatelessWidget {
  const _ReviewActionsSheet({required this.review});

  final ProductReview review;

  static Future<_ReviewAction?> show(
    BuildContext context, {
    required ProductReview review,
  }) {
    return showModalBottomSheet<_ReviewAction>(
      context: context,
      backgroundColor: Colors.transparent,
      useSafeArea: true,
      builder: (_) => _ReviewActionsSheet(review: review),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final s = review.status;
    Widget row(
      IconData icon,
      String label,
      _ReviewAction action, {
      bool destructive = false,
    }) {
      final color = destructive ? t.error : t.textPrimary;
      return InkWell(
        onTap: () => Navigator.of(context).pop(action),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          child: Row(
            children: [
              Icon(
                icon,
                size: 22,
                color: destructive ? t.error : t.textSecondary,
              ),
              const SizedBox(width: 14),
              Text(
                label,
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: t.background,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 12),
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: t.textSecondary.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
              child: Text(
                '${review.reviewer.isEmpty ? 'Review' : review.reviewer} · '
                '${review.status.label}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: t.textSecondary,
                ),
              ),
            ),
            if (s != ReviewStatus.approved)
              row(
                Icons.check_circle_outline_rounded,
                'Approve',
                _ReviewAction.approve,
              ),
            if (s != ReviewStatus.hold)
              row(
                Icons.hourglass_empty_rounded,
                'Mark as pending',
                _ReviewAction.pending,
              ),
            if (s != ReviewStatus.spam)
              row(
                Icons.report_gmailerrorred_rounded,
                'Mark as spam',
                _ReviewAction.spam,
              ),
            if (s != ReviewStatus.trash)
              row(
                Icons.delete_outline_rounded,
                'Move to trash',
                _ReviewAction.trash,
              ),
            Divider(height: 8, color: t.border.withValues(alpha: 0.6)),
            row(
              Icons.delete_forever_rounded,
              'Delete permanently',
              _ReviewAction.delete,
              destructive: true,
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}
