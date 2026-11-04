import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:woo_management_app/core/di/injection_container.dart';
import 'package:woo_management_app/core/routes/routes_name.dart';
import 'package:woo_management_app/features/support/presentation/pages/support_inbox_page.dart';
import 'package:woo_management_app/features/audit/data/audit_log.dart';
import 'package:woo_management_app/features/orders/bloc/order_detail_cubit.dart';
import 'package:woo_management_app/features/orders/data/order_repository.dart';
import 'package:woo_management_app/features/orders/presentation/pages/order_detail_page.dart';
import 'package:woo_management_app/features/orders/presentation/pages/order_search_page.dart';
import 'package:woo_management_app/features/products/presentation/pages/woo_all_products_page.dart';
import 'package:woo_management_app/features/products/bloc/product_performance/product_performance_bloc.dart';
import 'package:woo_management_app/features/products/presentation/pages/woo_product_performance_page.dart';

import '../../features/analytics/presentation/pages/analytics_page.dart';
import '../../features/analytics/presentation/pages/orders_details_page.dart';
import '../../features/home/presentation/pages/bottom_nav_page.dart';
import '../../features/home/presentation/widgets/woo_all_orders_page.dart';
import '../../features/shipping/presentation/pages/all_shipments_page.dart';
import '../domain/date_window.dart';

class AppRouter {
  static final GlobalKey<NavigatorState> navigatorKey =
      GlobalKey<NavigatorState>();

  static Route<dynamic> generateRoute(RouteSettings settings) {
    switch (settings.name) {
      // Auth Routes
      // case RouteNames.transactions:
      //   return MaterialPageRoute(
      //     builder: (_) => const TransactionHistoryPage(),
      //   );
      //
      // // Profile Routes
      case RouteNames.editProfile:
        return MaterialPageRoute(builder: (_) => BottomNavScreen());
      case RouteNames.wooProduct:
        return MaterialPageRoute(
          builder:
              (_) => BlocProvider(
                create: (_) => sl<ProductPerformanceBloc>(),
                child: const WooProductPerformancePage(),
              ),
        );
      case RouteNames.wooAllProduct:
        return MaterialPageRoute(builder: (_) => const WooAllProductsPage());
      case RouteNames.analytics:
        final window =
            settings.arguments is DateWindow
                ? settings.arguments as DateWindow
                : const DateWindow.of(DatePreset.thisWeek);
        return MaterialPageRoute(
          builder: (_) => AnalyticsPage(initialWindow: window),
        );
      case RouteNames.ordersDetails:
        return MaterialPageRoute(builder: (_) => const OrdersDetailsPage());
      case RouteNames.supportInbox:
        // A push notification passes the ticket id; the inbox opens with that
        // conversation on top of it.
        final ticketId = settings.arguments as String?;
        if (ticketId != null && ticketId.isNotEmpty) {
          // Arriving from a notification: the inbox is only what Back returns
          // to, so it appears without a transition of its own and the
          // conversation is what is seen sliding in.
          return PageRouteBuilder<void>(
            settings: settings,
            transitionDuration: Duration.zero,
            reverseTransitionDuration: const Duration(milliseconds: 250),
            pageBuilder:
                (_, __, ___) => SupportInboxPage(openTicketId: ticketId),
          );
        }
        return MaterialPageRoute(
          builder: (_) => SupportInboxPage(openTicketId: ticketId),
        );
      case RouteNames.orderDetail:
        // Rows pass the id as WooCommerce sent it, which is an int, but a
        // deep link could carry a string.
        final raw = settings.arguments;
        final id = raw is int ? raw : int.tryParse('$raw') ?? 0;
        return MaterialPageRoute(
          builder:
              (_) => BlocProvider(
                create:
                    (_) => OrderDetailCubit(
                      sl<OrderRepository>(),
                      id,
                      audit: sl<AuditLog>(),
                    )..load(),
                child: OrderDetailPage(orderId: id),
              ),
        );
      case RouteNames.orderSearch:
        // An optional query to search at once, such as a customer email.
        final query = settings.arguments;
        return MaterialPageRoute(
          builder:
              (_) => OrderSearchPage(
                initialQuery: query is String ? query : null,
              ),
        );
      case RouteNames.wooAllOrders:
        final orderId = settings.arguments as String?;
        return MaterialPageRoute(
          builder: (_) => WooAllOrdersPage(highlightOrderId: orderId),
        );

      // Shipping Routes
      case RouteNames.shipments:
        // Push notifications pass a String highlight id; the dashboard tile and
        // the shipping tab pass a DateWindow to carry their filter through.
        final shipmentArgs = settings.arguments;
        final shipmentId = shipmentArgs is String ? shipmentArgs : null;
        final shipmentWindow = shipmentArgs is DateWindow ? shipmentArgs : null;
        return MaterialPageRoute(
          // AllShipmentsPage reads WooCommerceShippingService directly and never
          // touches a ShippingBloc, so it needs no BlocProvider — the one that
          // used to wrap it created a bloc nothing read.
          builder:
              (_) => AllShipmentsPage(
                highlightShipmentId: shipmentId,
                initialWindow: shipmentWindow,
              ),
        );

      // Default - Page Not Found
      default:
        return MaterialPageRoute(
          builder:
              (_) => Scaffold(
                body: Center(
                  child: Text('No route defined for ${settings.name}'),
                ),
              ),
        );
    }
  }
}
