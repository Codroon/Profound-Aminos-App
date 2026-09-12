import 'package:equatable/equatable.dart';
import 'package:woo_management_app/core/domain/date_window.dart';

/// Period options for the bottom "Top Products" ranking card.
enum TopProductsPeriod { today, lastWeek, lastMonth, lastYear }

abstract class ProductPerformanceEvent extends Equatable {
  const ProductPerformanceEvent();
  @override
  List<Object?> get props => [];
}

/// Load the chart (sold count + time series) for the given [window].
class LoadProductChart extends ProductPerformanceEvent {
  final DateWindow window;
  const LoadProductChart(this.window);
  @override
  List<Object?> get props => [window];
}

/// Load the top-products ranking for the given [period].
class LoadTopProducts extends ProductPerformanceEvent {
  final TopProductsPeriod period;
  const LoadTopProducts(this.period);
  @override
  List<Object?> get props => [period];
}

/// Reveal the next page of the already-loaded top-products list (the list is
/// fetched in full, but shown 10 at a time via "Load More").
class ShowMoreTopProducts extends ProductPerformanceEvent {
  const ShowMoreTopProducts();
}
