import 'dart:developer' as developer;

import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:woo_management_app/core/routes/routes_name.dart';
import 'package:woo_management_app/core/theme/app_colors.dart';
import 'package:woo_management_app/core/utils/store_time.dart';
import 'package:woo_management_app/core/utils/app_logger.dart';
import 'package:woo_management_app/features/shipping/data/services/woocommerce_shipping_service.dart';
import 'package:woo_management_app/widgets/app_reusable_text.dart';
import 'package:woo_management_app/widgets/auto_refresh.dart';

import '../widgets/dashboard_shimmer.dart';
import '../widgets/dashboard/dashboard_bento.dart';
import '../widgets/dashboard/staggered_entrance.dart';
import '../widgets/current_orders_widget.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:woo_management_app/core/di/injection_container.dart';
import '../../../analytics/bloc/analytics_bloc.dart';
import '../../../analytics/bloc/analytics_event.dart';
import '../../../analytics/bloc/analytics_state.dart';
import '../../../support/bloc/support_overview_cubit.dart';
import '../../../reviews/bloc/reviews_cubit.dart';
import '../../../support/domain/support_overview.dart';
import '../../../shipping/bloc/shipping_bloc.dart';
import '../../../shipping/bloc/shipping_event.dart';
import '../../../shipping/bloc/shipping_state.dart';
import '../../services/dashboard_cache_service.dart';
import '../../../../core/domain/date_window.dart';
import 'package:fl_chart/fl_chart.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage>
    with SingleTickerProviderStateMixin {
  /// Drives the dashboard's load moment: tiles cascade in and figures count
  /// up. It plays once per app session — switching tabs or pulling to refresh
  /// moves the numbers in place rather than replaying the entrance.
  late final AnimationController _intro = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );
  static bool _introPlayed = false;
  bool _introScheduled = false;

  /// Header, revenue, orders, items, shipping, support, recent orders.
  static const int _introTiles = 7;

  DashboardCacheData? _cachedData;
  bool _hasCache = false;
  bool _isFirstLoad = true;

  /// App-wide singleton; never closed here.
  final SupportOverviewCubit _supportCubit = sl<SupportOverviewCubit>();
  final PendingReviewsCubit _reviewsCubit = sl<PendingReviewsCubit>();

  AnalyticsLoaded? _analyticsData;
  bool _analyticsLoaded = false;

  // Live shipping stats — updated directly from the bloc, independent of cache
  int? _shippingPending;
  int? _shippingInTransit;
  int? _shippingDelivered;
  int? _shippingTotal;

  @override
  void initState() {
    super.initState();
    if (_introPlayed) _intro.value = 1;
    _loadCachedData();
  }

  @override
  void dispose() {
    _intro.dispose();
    super.dispose();
  }

  Future<void> _loadCachedData() async {
    final cache = await DashboardCacheService.loadCache();

    if (mounted) {
      setState(() {
        _cachedData = cache;
        _hasCache = cache != null;
        _isFirstLoad = cache == null;
        // Seed live shipping from cache so the widget shows immediately
        _shippingPending = cache?.shippingPending;
        _shippingInTransit = cache?.shippingInTransit;
        _shippingDelivered = cache?.shippingDelivered;
        _shippingTotal = cache?.shippingTotal;
      });

      if (_hasCache) {
        final age = DateTime.now().difference(cache!.cachedAt);
        AppLog.cache(
          'Dashboard',
          'Served from cache instantly (age: ${_formatAge(age)}) → refreshing in background',
        );
      } else {
        AppLog.net(
          'Dashboard',
          'No cache → fetching fresh data (showing shimmer)',
        );
      }

      if (!mounted) return;
      context.read<AnalyticsBloc>().add(const FetchAnalytics(0));
      // Support paints from the cache at once and refreshes behind it; the
      // cubit is shared with the Support tab, so both show the same numbers.
      final cachedSupport = cache?.supportOverview;
      if (cachedSupport != null) _supportCubit.seed(cachedSupport);
      _supportCubit.load();
      _reviewsCubit.load();

      // Shipping is the only one of the three that filters by a date window —
      // see _fetchTodayShippingStats for why that needs care.
      await _fetchTodayShippingStats();
    }
  }

  /// Fetches the overview's figures for the store's *today*.
  ///
  /// Every path that refreshes the overview goes through here, because each
  /// one has gone wrong in its own way:
  ///
  ///  * WooCommerce reads after/before in the STORE's timezone. Until the store
  ///    offset has loaded, DatePreset.today falls back to the device clock,
  ///    so for an admin hours ahead of the store "today" resolved to a window
  ///    the store hadn't reached yet — the cold-start 0/0/0.
  ///  * Pull-to-refresh and the error-state retry dispatched FetchShipmentStats
  ///    with no window, which the service reads as all time. A pull to refresh
  ///    swapped today's figures for lifetime ones (120,800 fulfilled) under the
  ///    same heading, and the dashboard cache carried them into the next launch.
  ///
  /// The bloc is captured before the await so context isn't used across it.
  Future<void> _fetchTodayShippingStats() async {
    final shippingBloc = context.read<ShippingBloc>();
    await StoreTime.ensureLoaded();
    if (!mounted) return;
    final today = const DateWindow.of(DatePreset.today);
    shippingBloc.add(
      FetchShipmentStats(after: today.after, before: today.before),
    );
  }

  /// Hands the dashboard from skeleton (or error) to content without a gap.
  ///
  /// Swapping the skeleton out in a single frame left a blank screen until the
  /// tiles' cascade became visible, because content arrives at opacity 0 by
  /// design. Here the outgoing skeleton fades out underneath while the tiles
  /// cascade in on top of it. Content itself isn't faded: its entrance is.
  Widget _swap(String id, Widget child) {
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return AnimatedSwitcher(
      // Deliberately longer than the cascade's first step, and eased so the
      // skeleton holds near full opacity early on. Building the real tiles for
      // the first time can stall a frame or two on a cold start; with a short
      // linear fade the skeleton finished disappearing *during* that stall, so
      // the screen went blank until the cascade caught up.
      duration:
          reduceMotion ? Duration.zero : const Duration(milliseconds: 600),
      switchOutCurve: Curves.easeIn,
      transitionBuilder:
          (child, animation) =>
              child.key == const ValueKey('content')
                  ? child
                  : FadeTransition(opacity: animation, child: child),
      layoutBuilder:
          (current, previous) => Stack(
            fit: StackFit.expand,
            children: [...previous, if (current != null) current],
          ),
      child: KeyedSubtree(key: ValueKey(id), child: child),
    );
  }

  /// Starts the load moment the first time real figures are on screen.
  void _maybePlayIntro() {
    if (_introPlayed || _introScheduled) return;
    _introScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _introPlayed = true;
      if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
        _intro.value = 1;
      } else {
        _intro.forward();
      }
    });
  }

  Future<void> _onRefresh() async {
    AppLog.refresh(
      'Dashboard',
      'Pull-to-refresh triggered → forcing fresh fetch',
    );
    await _refreshAll(silent: false);
  }

  /// Every figure on this screen, fetched again past its caches.
  ///
  /// Shared by pull-to-refresh and the ten-second automatic refresh. Silent
  /// means nothing blanks while it runs: numbers glide to their new values
  /// in place. The chart report isn't requested — this screen doesn't draw
  /// it, and skipping it is two requests fewer per tick.
  Future<void> _refreshAll({required bool silent}) async {
    WooCommerceShippingService.clearStatsCache();
    if (!mounted) return;
    final analyticsBloc = context.read<AnalyticsBloc>();
    analyticsBloc.add(
      FetchAnalytics(0, force: true, silent: silent, withReport: false),
    );
    _supportCubit.load(force: true);
    _reviewsCubit.load();
    // Not awaited: the refresh spinner tracks analytics, as before.
    _fetchTodayShippingStats();
    await analyticsBloc.stream
        .firstWhere((s) => s is AnalyticsLoaded || s is AnalyticsError)
        .timeout(
          const Duration(seconds: 35),
          onTimeout: () => analyticsBloc.state,
        );
  }

  String _formatAge(Duration age) {
    if (age.inMinutes < 1) return '${age.inSeconds}s';
    if (age.inHours < 1) return '${age.inMinutes}m';
    if (age.inDays < 1) return '${age.inHours}h';
    return '${age.inDays}d';
  }

  /// Show content as soon as analytics loads — support/shipping render inline
  bool get _isAllDataReady {
    if (_isFirstLoad && !_hasCache) return _analyticsLoaded;
    return true;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.backgroundDark,
      body: SafeArea(
        child: AutoRefresh(
          // Only while this tab is the one on screen and the app is in the
          // foreground; a sheet or pushed page on top pauses it.
          tag: 'Dashboard',
          onRefresh: () => _refreshAll(silent: true),
          child: MultiBlocListener(
            listeners: [
              BlocListener<AnalyticsBloc, AnalyticsState>(
                listenWhen:
                    (previous, current) =>
                        current is AnalyticsLoaded || current is AnalyticsError,
                listener: (context, state) {
                  if (state is AnalyticsLoaded) _handleAnalyticsUpdate(state);
                },
              ),
              BlocListener<SupportOverviewCubit, SupportOverviewState>(
                bloc: _supportCubit,
                listenWhen:
                    (previous, current) =>
                        current.overview != null &&
                        current.overview != previous.overview,
                listener:
                    (context, state) => _handleSupportUpdate(state.overview!),
              ),
              BlocListener<ShippingBloc, ShippingState>(
                listenWhen:
                    (previous, current) =>
                        current is ShippingStatsLoaded ||
                        current is ShipmentsLoaded ||
                        current is ShippingError,
                listener: (context, state) {
                  if (state is ShippingStatsLoaded) {
                    _handleShippingUpdate(state.stats);
                  } else if (state is ShipmentsLoaded) {
                    _handleShippingUpdate(state.stats);
                  }
                },
              ),
            ],
            child: BlocBuilder<AnalyticsBloc, AnalyticsState>(
              buildWhen: (previous, current) {
                if (current is AnalyticsLoaded) {
                  return true;
                }
                if (current is AnalyticsError && !_hasCache) {
                  return true;
                }
                if ((current is AnalyticsInitial ||
                        current is AnalyticsLoading) &&
                    !_hasCache) {
                  return true;
                }
                return false;
              },
              builder: (context, analyticsState) {
                if (!_hasCache &&
                    !_analyticsLoaded &&
                    analyticsState is AnalyticsError) {
                  return _swap('error', _buildErrorState());
                }
                if (!_isAllDataReady) {
                  return _swap('skeleton', const DashboardShimmer());
                }

                // Today's figures — live, or on a cold start with a cache, the
                // last session's until the fetch lands.
                int itemsSold = 0;
                double revenue = 0;
                int ordersToday = 0;
                List<dynamic> orders = [];

                List<FlSpot>? todayHourly;

                if (analyticsState is AnalyticsLoaded) {
                  todayHourly = analyticsState.todayHourlySpots;
                  itemsSold = analyticsState.itemsSoldToday;
                  // netSales is the current-day net revenue (tabIndex 0 window).
                  revenue = analyticsState.netSales;
                  // Despite the name, this is today's order count (the store-local
                  // "today" window) — see analytics_bloc.
                  ordersToday = analyticsState.thisMonthOrderCount;
                  orders = analyticsState.orders.take(3).toList();
                } else if (_hasCache && _cachedData != null) {
                  itemsSold = _cachedData!.itemsSoldToday;
                  revenue = _cachedData!.todayRevenue ?? _cachedData!.revenue;
                  ordersToday = _cachedData!.thisMonthOrderCount;
                  orders = _cachedData!.recentOrders.take(3).toList();
                }

                _maybePlayIntro();
                // Figures count up from 0 only on the frame the load moment
                // starts; AnimatedCount ignores `from` after its first build.
                final countFrom = _introPlayed ? null : 0;

                Widget enter(int index, Widget child) => StaggeredEntrance(
                  controller: _intro,
                  index: index,
                  count: _introTiles,
                  child: child,
                );

                final content = RefreshIndicator(
                  onRefresh: _onRefresh,
                  color: context.tokens.primary,
                  backgroundColor: context.tokens.surface,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                    physics: const AlwaysScrollableScrollPhysics(),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        enter(0, const DashboardHeader()),
                        const Gap(20),
                        enter(
                          1,
                          RevenueHeroTile(
                            revenue: revenue,
                            orders: ordersToday,
                            sparkline: todayHourly,
                            countFrom: countFrom,
                            onTap:
                                () => Navigator.pushNamed(
                                  context,
                                  RouteNames.analytics,
                                  arguments: const DateWindow.of(
                                    DatePreset.today,
                                  ),
                                ),
                          ),
                        ),
                        const Gap(12),
                        Row(
                          children: [
                            Expanded(
                              child: enter(
                                2,
                                MetricTile(
                                  icon: Icons.receipt_long_outlined,
                                  label: 'Orders',
                                  value: ordersToday,
                                  countFrom: countFrom,
                                  semanticLabel:
                                      'Orders today, $ordersToday. Open orders.',
                                  onTap:
                                      () => Navigator.pushNamed(
                                        context,
                                        RouteNames.ordersDetails,
                                      ),
                                ),
                              ),
                            ),
                            const Gap(12),
                            Expanded(
                              child: enter(
                                3,
                                MetricTile(
                                  icon: Icons.inventory_2_outlined,
                                  // Items, not products: this is num_items_sold,
                                  // so two units of one product count twice.
                                  label: 'Items sold',
                                  value: itemsSold,
                                  countFrom: countFrom,
                                  semanticLabel:
                                      'Items sold today, $itemsSold. Open product performance.',
                                  onTap:
                                      () => Navigator.pushNamed(
                                        context,
                                        RouteNames.wooProduct,
                                      ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const Gap(12),
                        enter(
                          4,
                          // Live values, independent of cache timing.
                          ShippingTodayTile(
                            pending: _shippingPending,
                            fulfilled: _shippingDelivered,
                            total: _shippingTotal,
                            countFrom: countFrom,
                            onTap:
                                () => Navigator.pushNamed(
                                  context,
                                  RouteNames.shipments,
                                  arguments: const DateWindow.of(
                                    DatePreset.today,
                                  ),
                                ),
                          ),
                        ),
                        const Gap(12),
                        enter(
                          5,
                          BlocBuilder<
                            SupportOverviewCubit,
                            SupportOverviewState
                          >(
                            bloc: _supportCubit,
                            builder:
                                (context, support) => SupportTile(
                                  overview: support.overview,
                                  isLoading: support.isLoading,
                                  hasFailed: support.failure != null,
                                  retryExhausted: support.retryExhausted,
                                  countFrom: countFrom,
                                  onTap:
                                      () => Navigator.pushNamed(
                                        context,
                                        RouteNames.supportInbox,
                                      ),
                                  onRetry: _supportCubit.retryNow,
                                ),
                          ),
                        ),
                        const Gap(12),
                        enter(
                          6,
                          BlocBuilder<PendingReviewsCubit, PendingReviewsState>(
                            bloc: _reviewsCubit,
                            builder:
                                (context, reviews) => ReviewsTile(
                                  pending: reviews.count,
                                  isLoading: reviews.loading,
                                  hasFailed: reviews.failed,
                                  countFrom: countFrom,
                                  onTap:
                                      () => Navigator.pushNamed(
                                        context,
                                        RouteNames.reviews,
                                      ),
                                  onRetry: _reviewsCubit.load,
                                ),
                          ),
                        ),
                        const Gap(12),
                        enter(7, CurrentOrdersWidget(cachedOrders: orders)),
                      ],
                    ),
                  ),
                );
                return _swap('content', content);
              },
            ),
          ),
        ),
      ),
    );
  }

  void _handleAnalyticsUpdate(AnalyticsLoaded state) {
    setState(() {
      _analyticsData = state;
      _analyticsLoaded = true;
    });
    _updateCache();
    developer.log(
      _isFirstLoad ? 'Analytics data loaded!' : 'Analytics updated!',
      name: 'Dashboard',
    );
    if (_isFirstLoad && mounted) setState(() => _isFirstLoad = false);
  }

  void _handleSupportUpdate(SupportOverview overview) {
    final currentCache = _cachedData;
    if (currentCache == null) return;
    final updatedCache = currentCache.copyWith(
      cachedAt: DateTime.now(),
      support: overview,
    );
    DashboardCacheService.saveCache(updatedCache);
    if (mounted) setState(() => _cachedData = updatedCache);
  }

  void _handleShippingUpdate(dynamic stats) {
    // Always update live state — independent of whether cache exists yet
    setState(() {
      _shippingPending = stats.pending;
      _shippingInTransit = stats.inTransit;
      _shippingDelivered = stats.delivered;
      _shippingTotal = stats.total;
    });

    // Also persist to disk cache if analytics cache exists
    final currentCache = _cachedData;
    if (currentCache == null) return;
    final updatedCache = currentCache.copyWith(
      cachedAt: DateTime.now(),
      shippingPending: stats.pending,
      shippingInTransit: stats.inTransit,
      shippingDelivered: stats.delivered,
      shippingTotal: stats.total,
    );
    DashboardCacheService.saveCache(updatedCache);
    setState(() => _cachedData = updatedCache);
  }

  void _updateCache() {
    if (_analyticsData == null) return;
    // The overview usually lands before analytics on a cold start, when there
    // is no cache yet to write it into — take it from the cubit now rather
    // than losing it until the next refresh.
    final support = _supportCubit.state.overview;
    final cacheData = DashboardCacheData(
      itemsSoldToday: _analyticsData!.itemsSoldToday,
      revenue: _analyticsData!.revenue,
      todayRevenue: _analyticsData!.netSales,
      thisMonthOrderCount: _analyticsData!.thisMonthOrderCount,
      totalOrderCount: _analyticsData!.totalOrderCount,
      currentMonthLabel: 'Today',
      recentOrders: _analyticsData!.orders.take(5).toList(),
      cachedAt: DateTime.now(),
      supportOpen: support?.open ?? _cachedData?.supportOpen,
      supportSnoozed: support?.snoozed ?? _cachedData?.supportSnoozed,
      supportNewToday: support?.newToday ?? _cachedData?.supportNewToday,
      supportClosedToday:
          support?.closedToday ?? _cachedData?.supportClosedToday,
      supportAwaitingReply:
          support?.awaitingReply ?? _cachedData?.supportAwaitingReply,
      supportFetchedAt: support?.fetchedAt ?? _cachedData?.supportFetchedAt,
      shippingPending: _shippingPending,
      shippingInTransit: _shippingInTransit,
      shippingDelivered: _shippingDelivered,
      shippingTotal: _shippingTotal,
    );
    DashboardCacheService.saveCache(cacheData);
    setState(() {
      _cachedData = cacheData;
      _hasCache = true;
    });
  }

  Widget _buildErrorState() {
    return RefreshIndicator(
      onRefresh: _onRefresh,
      color: AppColors.primary,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          SizedBox(
            height: MediaQuery.of(context).size.height * 0.7,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.cloud_off, color: AppColors.error, size: 48),
                    const Gap(16),
                    AppReusableText(
                      text: 'Couldn\'t load dashboard',
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                    const Gap(8),
                    AppReusableText(
                      text: 'Check your connection and try again.',
                      fontSize: 13,
                      color: AppColors.textSecondary,
                    ),
                    const Gap(24),
                    ElevatedButton(
                      onPressed: () {
                        AppLog.refresh(
                          'Dashboard',
                          'Retry tapped → re-fetching',
                        );
                        context.read<AnalyticsBloc>().add(
                          const FetchAnalytics(0),
                        );
                        _supportCubit.retryNow();
                        _fetchTodayShippingStats();
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                      ),
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
