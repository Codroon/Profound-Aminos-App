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

  const FetchAnalytics(this.tabIndex,
      {this.initialWindow = const DateWindow.of(DatePreset.thisWeek)});
  @override
  List<Object?> get props => [tabIndex, initialWindow];
}

class FetchRevenueReport extends AnalyticsEvent {
  final DateWindow window;
  const FetchRevenueReport(this.window);
  @override
  List<Object?> get props => [window];
}