import 'package:equatable/equatable.dart';
import '../../../core/domain/date_window.dart';

abstract class AnalyticsEvent extends Equatable {
  const AnalyticsEvent();
  @override
  List<Object?> get props => [];
}

class FetchAnalytics extends AnalyticsEvent {
  final int tabIndex;

  /// Window the revenue/orders chart should open on once the base data
  /// resolves. Defaults to this week (Revenue screen); the Orders screen and
  /// the dashboard's revenue tile pass today.
  final DateWindow initialWindow;

  /// Skip the in-memory caches so today's figures are fetched again even if
  /// the last fetch was seconds ago. The slow-moving all-time totals stay
  /// cached; they don't change between two ticks.
  final bool force;

  /// Don't announce a loading state when figures are already on screen —
  /// a background refresh replaces numbers in place, it doesn't blank them.
  final bool silent;

  /// Also fetch the chart report for [initialWindow] once the base data is
  /// in. The Revenue and Orders screens need it; a dashboard refresh does
  /// not, and skipping it saves two requests a tick.
  final bool withReport;

  const FetchAnalytics(
    this.tabIndex, {
    this.initialWindow = const DateWindow.of(DatePreset.thisWeek),
    this.force = false,
    this.silent = false,
    this.withReport = true,
  });

  @override
  List<Object?> get props => [
    tabIndex,
    initialWindow,
    force,
    silent,
    withReport,
  ];
}

class FetchRevenueReport extends AnalyticsEvent {
  final DateWindow window;

  /// Keep the current chart on screen while the new one loads, and keep it
  /// if the load fails. Used by the automatic refresh.
  final bool silent;

  const FetchRevenueReport(this.window, {this.silent = false});

  @override
  List<Object?> get props => [window, silent];
}
