import 'dart:async';
import 'dart:developer';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:gap/gap.dart';
import 'package:woo_management_app/core/theme/app_colors.dart';
import 'package:woo_management_app/widgets/app_reusable_text.dart';

import '../../../../core/routes/routes_name.dart';
import '../../../../widgets/custom_progress_bar.dart';
import 'dashboard/dashboard_tile.dart';
import '../../../gorgias/bloc/gorgias_bloc.dart';
import '../../../gorgias/bloc/gorgias_event.dart';
import '../../../gorgias/bloc/gorgias_state.dart';

class GorgiasCard extends StatefulWidget {
  final int? cachedOpenTickets;
  final int? cachedClosedTickets;
  final int? cachedTotalTickets;
  
  const GorgiasCard({
    super.key,
    this.cachedOpenTickets,
    this.cachedClosedTickets,
    this.cachedTotalTickets,
  });

  @override
  State<GorgiasCard> createState() => _GorgiasCardState();
}

class _GorgiasCardState extends State<GorgiasCard> {
  bool _hasInitialized = false;
  Timer? _retryTimer;
  int _retryAttempts = 0;
  
  // Use cached data if available
  bool get _hasCachedData => 
      widget.cachedOpenTickets != null && 
      widget.cachedClosedTickets != null;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_hasInitialized) {
      _hasInitialized = true;
      // Only fetch if no cached data - otherwise wait for background refresh
      if (!_hasCachedData) {
        _fetchTicketStatsWithRetry();
      }
    }
  }

  @override
  void dispose() {
    _retryTimer?.cancel();
    super.dispose();
  }

  void _fetchTicketStatsWithRetry() {
    final currentState = context.read<GorgiasBloc>().state;
    if (currentState is! TicketStatsLoaded && currentState is! TicketStatsLoading) {
      context.read<GorgiasBloc>().add(const FetchTicketStats());
    }
  }

  /// Auto-retry is capped and backs off.
  ///
  /// This used to reschedule a fixed 5s timer on every error with no ceiling,
  /// so a support integration that is down — or, as during the Richpanel
  /// migration, deliberately disconnected — was retried forever. Observed
  /// hammering the endpoint 16+ times in a single session, burning battery and
  /// filling the log with failures that were never going to resolve on their own.
  ///
  /// After [_maxRetryAttempts] the card stops and offers a manual retry, which
  /// is the honest state: nobody is coming to fix this in the next five seconds.
  static const int _maxRetryAttempts = 4;

  void _scheduleRetry() {
    if (_retryAttempts >= _maxRetryAttempts) return;
    if (_retryTimer?.isActive ?? false) return;

    // 5s, 10s, 20s, 40s.
    final delay = Duration(seconds: 5 * (1 << _retryAttempts));
    _retryAttempts++;
    _retryTimer = Timer(delay, () {
      if (mounted) _fetchTicketStatsWithRetry();
    });
  }

  /// Called from the manual retry so the user's tap isn't ignored because the
  /// automatic attempts are already exhausted.
  void _manualRetry() {
    _retryTimer?.cancel();
    _retryAttempts = 0;
    _fetchTicketStatsWithRetry();
  }

  bool get _autoRetryExhausted => _retryAttempts >= _maxRetryAttempts;

  /// One quiet line for the card's non-data states.
  ///
  /// These were 8-10pt captions, and the retrying state was a red "Error"
  /// with a red spinner: loud for something nobody can act on while an
  /// automatic retry is already on its way. The fallback also drew fake
  /// 45%/70% bars, which read as real numbers.
  Widget _quietStatus(BuildContext context, String text, {bool busy = false}) {
    final t = context.tokens;
    return Row(
      children: [
        if (busy) ...[
          SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              valueColor: AlwaysStoppedAnimation<Color>(t.textSecondary),
            ),
          ),
          const SizedBox(width: 8),
        ],
        Text(
          text,
          style: TextStyle(fontSize: 13, color: t.textSecondary),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {
        Navigator.pushNamed(context, RouteNames.gorgiasDashboard);
      },
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 14, 10, 16),
        // Same surface, radius and hairline edge as every other dashboard tile.
        decoration: DashboardTile.decorationFor(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.support_agent_outlined,
                  color: context.tokens.textSecondary,
                  size: 18,
                ),
                const SizedBox(width: 8),
                // "Support" rather than the vendor's name: this card outlives
                // the Gorgias-to-Richpanel switch, and it's how the client
                // thinks about it.
                Expanded(
                  child: Text(
                    'Support',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: context.tokens.textSecondary,
                      letterSpacing: 0.1,
                    ),
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: context.tokens.textSecondary.withValues(alpha: 0.7),
                ),
              ],
            ),
            const Gap(8),
            BlocConsumer<GorgiasBloc, GorgiasState>(
              listener: (context, state) {
                log(
                  'GorgiasCard listener - State changed to: ${state.runtimeType}',
                );
                if (state is TicketStatsError) {
                  log('GorgiasCard listener - Error: ${state.message}');
                }
                if (state is TicketStatsLoaded) {
                  log(
                    'GorgiasCard listener - Stats loaded: Open=${state.stats.openTickets}, Closed=${state.stats.closedTickets}',
                  );
                }
              },
              builder: (context, state) {
                log(
                  'GorgiasCard builder - Building with state: ${state.runtimeType}',
                );
                if (state is TicketStatsLoaded || _hasCachedData) {
                  // Use live data if available, otherwise use cached
                  final openTickets = state is TicketStatsLoaded 
                      ? state.stats.openTickets 
                      : widget.cachedOpenTickets ?? 0;
                  final closedTickets = state is TicketStatsLoaded 
                      ? state.stats.closedTickets 
                      : widget.cachedClosedTickets ?? 0;
                  final totalTickets = state is TicketStatsLoaded 
                      ? (state.stats.totalTickets > 0 ? state.stats.totalTickets : 1)
                      : ((widget.cachedTotalTickets ?? 0) > 0 ? widget.cachedTotalTickets! : 1);
                  
                  final openProgress = openTickets / totalTickets;
                  final closedProgress = closedTickets / totalTickets;
                  
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Gap(12),
                      // Open Tickets
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          AppReusableText(
                            text: 'Open',
                            color: AppColors.textSecondary,
                            fontSize: 12,
                          ),
                          AppReusableText(
                            text: openTickets.toString(),
                            color: AppColors.textPrimary,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ],
                      ),
                      const Gap(8),
                      CustomProgressBar(
                        progress: openProgress,
                        value: '',
                        color: Colors.orange,
                        backgroundColor: AppColors.backgroundDark,
                      ),
                      const Gap(16),
                      // Closed Tickets
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          AppReusableText(
                            text: 'Closed',
                            color: AppColors.textSecondary,
                            fontSize: 12,
                          ),
                          AppReusableText(
                            text: closedTickets.toString(),
                            color: AppColors.textPrimary,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ],
                      ),
                      const Gap(8),
                      CustomProgressBar(
                        progress: closedProgress,
                        value: '',
                        color: Colors.green,
                        backgroundColor: AppColors.backgroundDark,
                      ),
                    ],
                  );
                } else if (state is TicketStatsLoading && !_hasCachedData) {
                  // Only show loading if no cached data
                  return _quietStatus(context, 'Loading…', busy: true);
                } else if (state is TicketStatsError) {
                  log('TicketStatsError: ${state.message}');
                  // Schedule automatic retry
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    _scheduleRetry();
                  });
                  // Once auto-retry is exhausted the card says so and offers a
                  // tap, instead of showing a spinner and "Retrying..." forever
                  // while nothing is actually being retried.
                  if (_autoRetryExhausted) {
                    return GestureDetector(
                      onTap: _manualRetry,
                      behavior: HitTestBehavior.opaque,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _quietStatus(context, 'Unavailable right now'),
                          const Gap(6),
                          Row(
                            children: [
                              Icon(
                                Icons.refresh_rounded,
                                size: 14,
                                color: context.tokens.primary,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                'Tap to retry',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: context.tokens.primary,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  }
                  // An automatic retry is already scheduled.
                  return _quietStatus(context, 'Reconnecting…', busy: true);
                } else {
                  // Fallback to static data on initial state - auto load
                  log(
                    'GorgiasCard showing fallback data for state: ${state.runtimeType}',
                  );
                  // Routed through the capped retry rather than dispatching
                  // directly. GorgiasBloc is shared with the Support tab, so
                  // any state this card doesn't recognise (the tab's own
                  // loading/error states) lands here — and dispatching from a
                  // builder meant every such rebuild fired another fetch, which
                  // failed, which rebuilt, without limit. That loop, not the
                  // retry timer, was what hammered the endpoint.
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) _scheduleRetry();
                  });
                  return _quietStatus(context, 'Loading…', busy: true);
                }
              },
            ),
          ],
        ),
      ),
    );
  }
}
