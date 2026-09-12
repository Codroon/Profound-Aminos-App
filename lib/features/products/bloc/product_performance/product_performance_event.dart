import 'package:equatable/equatable.dart';
import 'package:woo_management_app/core/domain/date_window.dart';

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

/// Load the top-products ranking for the given [window].
class LoadTopProducts extends ProductPerformanceEvent {
  final DateWindow window;
  const LoadTopProducts(this.window);
  @override
  List<Object?> get props => [window];
}

/// Reveal the next page of the already-loaded top-products list (the list is
/// fetched in full, but shown 10 at a time via "Load More").
class ShowMoreTopProducts extends ProductPerformanceEvent {
  const ShowMoreTopProducts();
}
