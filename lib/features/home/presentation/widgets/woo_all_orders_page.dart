import 'package:woo_management_app/core/di/injection_container.dart';
import 'package:woo_management_app/features/audit/data/audit_log.dart';
import 'package:woo_management_app/features/audit/domain/audit_entry.dart';
import 'package:woo_management_app/core/domain/order_status.dart';
import 'package:woo_management_app/widgets/order_status_sheet.dart';
import 'package:flutter/material.dart';
import 'package:woo_management_app/core/routes/routes_name.dart';
import 'package:gap/gap.dart';
import 'package:shimmer/shimmer.dart';
import 'package:woo_management_app/core/theme/app_colors.dart';
import 'package:woo_management_app/features/orders/presentation/widgets/order_row.dart';
import 'package:woo_management_app/widgets/shared_appbar.dart';
import 'package:woo_management_app/widgets/pagination_controls.dart';
import '../../../../core/services/woocommerce_service.dart';
import 'package:woo_management_app/widgets/highlight_container.dart';
import 'package:woo_management_app/core/error/failure_kind.dart';
import 'package:woo_management_app/widgets/status_view.dart';
import 'package:woo_management_app/widgets/auto_refresh.dart';

class WooAllOrdersPage extends StatefulWidget {
  final String? highlightOrderId;
  const WooAllOrdersPage({super.key, this.highlightOrderId});

  @override
  State<WooAllOrdersPage> createState() => _WooAllOrdersPageState();
}

class _WooAllOrdersPageState extends State<WooAllOrdersPage> {
  static const int _perPage = 10;

  final WooCommerceService _wooService = WooCommerceService();
  final ScrollController _scrollController = ScrollController();

  /// Cache of previously loaded pages: page number → list of orders
  final Map<int, List<dynamic>> _pageCache = {};

  int _currentPage = 1;
  List<dynamic> _orders = [];
  bool _isLoading = true;
  bool _hasNextPage = true;
  FailureKind? _failure;
  String? _currentHighlightId;
  bool _scrolledToHighlight = false;

  @override
  void initState() {
    super.initState();
    _currentHighlightId = widget.highlightOrderId;
    _fetchOrders();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _fetchOrders() async {
    // If page is already cached, use cached data instantly
    if (_pageCache.containsKey(_currentPage)) {
      setState(() {
        _orders = _pageCache[_currentPage]!;
        _hasNextPage = _orders.length >= _perPage;
        _isLoading = false;
        _failure = null;
      });
      _triggerScrollAndHighlight();
      return;
    }

    setState(() {
      _isLoading = true;
      _failure = null;
    });

    try {
      final orders = await _wooService.getOrders(
        page: _currentPage,
        perPage: _perPage,
      );

      if (mounted) {
        // Cache the fetched page
        _pageCache[_currentPage] = orders;
        setState(() {
          _orders = orders;
          _hasNextPage = orders.length >= _perPage;
          _isLoading = false;
        });
        _triggerScrollAndHighlight();
      }
    } catch (e) {
      // Classified before touching state: saying "you're offline" is only
      // honest once the OS has confirmed it, and that answer is async.
      final kind = await FailureKind.detect(e);
      if (mounted) {
        setState(() {
          _failure = kind;
          _isLoading = false;
        });
      }
    }
  }

  /// The automatic refresh: the first page only, replaced in place. Someone
  /// on page three is reading history, and it shouldn't move under them.
  Future<void> _refreshInPlace() async {
    if (_currentPage != 1 || _isLoading || _failure != null) return;
    if (_scrollController.hasClients && _scrollController.offset > 80) return;
    try {
      final orders = await _wooService.getOrders(page: 1, perPage: _perPage);
      if (!mounted || _currentPage != 1) return;
      _pageCache[1] = orders;
      setState(() {
        _orders = orders;
        _hasNextPage = orders.length >= _perPage;
      });
    } catch (_) {
      // The page already shows what it has; a background miss stays silent.
    }
  }

  void _goToNextPage() {
    if (_hasNextPage && !_isLoading) {
      setState(() => _currentPage++);
      _fetchOrders();
    }
  }

  void _goToPreviousPage() {
    if (_currentPage > 1 && !_isLoading) {
      setState(() => _currentPage--);
      _fetchOrders(); // Will hit cache instantly
    }
  }

  final GlobalKey _highlightKey = GlobalKey();

  void _triggerScrollAndHighlight() {
    if (_currentHighlightId != null && !_scrolledToHighlight) {
      _scrolledToHighlight = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        // Wait a slight delay for list viewport rendering
        Future.delayed(const Duration(milliseconds: 350), () {
          if (_highlightKey.currentContext != null) {
            Scrollable.ensureVisible(
              _highlightKey.currentContext!,
              duration: const Duration(milliseconds: 1000),
              curve: Curves.easeInOutCubic,
              alignment:
                  0.35, // Centers the item beautifully in the visible viewport
            );
            // Auto-clear highlight state after 3 seconds
            Future.delayed(const Duration(seconds: 3), () {
              if (mounted) {
                setState(() {
                  _currentHighlightId = null;
                });
              }
            });
          }
        });
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: SharedAppbar(
        title: 'All Orders',
        actions: [
          IconButton(
            tooltip: 'Find an order',
            icon: const Icon(Icons.search_rounded),
            onPressed:
                () => Navigator.pushNamed(context, RouteNames.orderSearch),
          ),
        ],
      ),
      body: AutoRefresh(
        tag: 'Orders',
        onRefresh: _refreshInPlace,
        child: Column(
          children: [
            // Content area — only this part shows shimmer during loading
            Expanded(child: _buildContent()),

            // Pagination controls pinned at the bottom (always visible after first load)
            if (_failure == null &&
                (_orders.isNotEmpty || _pageCache.isNotEmpty))
              PaginationControls(
                currentPage: _currentPage,
                hasNextPage: _hasNextPage,
                isLoading: _isLoading,
                onPrevious: _goToPreviousPage,
                onNext: _goToNextPage,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildContent() {
    // Show shimmer in the list area when loading
    if (_isLoading) {
      return _buildShimmerList();
    }

    if (_failure != null) {
      return switch (_failure!) {
        FailureKind.offline => StatusView.offline(
          actionLabel: 'Try again',
          onAction: _fetchOrders,
        ),
        FailureKind.unauthorized => const StatusView.failed(
          title: 'Your store credentials were rejected',
          detail: 'Check them in Settings, then reload.',
        ),
        FailureKind.failed => StatusView.failed(
          title: 'Couldn\'t load orders',
          detail: 'The store didn\'t answer. It may be a moment\'s glitch.',
          actionLabel: 'Try again',
          onAction: _fetchOrders,
        ),
      };
    }

    if (_orders.isEmpty) {
      return const StatusView.empty(
        icon: Icons.shopping_cart_outlined,
        title: 'No orders found',
        detail: 'Orders will appear here when customers place them.',
      );
    }

    return ListView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.all(16),
      physics: const BouncingScrollPhysics(),
      itemCount: _orders.length,
      itemBuilder: (context, index) {
        final order = _orders[index];
        final isHighlighted =
            _currentHighlightId != null &&
            order['id']?.toString() == _currentHighlightId;
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: HighlightContainer(
            key: isHighlighted ? _highlightKey : null,
            isHighlighted: isHighlighted,
            child: _OrderItem(order: order),
          ),
        );
      },
    );
  }

  Widget _buildShimmerList() {
    return Shimmer.fromColors(
      baseColor: AppColors.cardDark,
      highlightColor: AppColors.backgroundDark.withValues(alpha: 0.5),
      child: ListView.builder(
        padding: const EdgeInsets.all(16),
        physics: const NeverScrollableScrollPhysics(),
        itemCount: 6,
        itemBuilder: (context, index) {
          return Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    const Gap(12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            height: 14,
                            width: 120,
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                          const Gap(6),
                          Container(
                            height: 12,
                            width: 80,
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Container(
                          height: 16,
                          width: 60,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                        const Gap(6),
                        Container(
                          height: 20,
                          width: 70,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const Gap(12),
                Container(
                  height: 50,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _OrderItem extends StatefulWidget {
  final dynamic order;

  const _OrderItem({required this.order});

  @override
  State<_OrderItem> createState() => _OrderItemState();
}

class _OrderItemState extends State<_OrderItem> {
  /// Local override so the pill updates the instant the admin picks a status,
  /// before WooCommerce has confirmed. Reverted if the write fails.
  OrderStatus? _optimistic;
  bool _saving = false;

  dynamic get order => widget.order;

  OrderStatus get _status =>
      _optimistic ?? OrderStatus.fromApi(order['status']?.toString());

  Future<void> _changeStatus() async {
    final id = int.tryParse(order['id']?.toString() ?? '');
    if (id == null || _saving) return;

    final picked = await OrderStatusSheet.show(
      context,
      orderId: id,
      current: _status,
    );
    if (picked == null || picked == _status) return;

    final previous = _status;
    setState(() {
      _optimistic = picked;
      _saving = true;
    });

    try {
      final updated = await WooCommerceService().updateOrderStatus(id, picked);
      if (!mounted) return;
      // Trust what the store echoed back rather than what we sent — a plugin can
      // refuse or coerce a transition and reports it this way, not as an error.
      final confirmed = OrderStatus.fromApi(updated['status']?.toString());
      sl<AuditLog>().record(
        AuditEvent.order(
          action: 'status',
          number: order['number']?.toString() ?? '$id',
          customer: OrderRow.customerName(order),
          summary:
              'Marked order #${order['number'] ?? id} as '
              '${confirmed.label.toLowerCase()}',
          details: {'from': previous.apiValue, 'to': confirmed.apiValue},
        ),
      );
      setState(() {
        _optimistic = confirmed;
        _saving = false;
      });
      order['status'] =
          confirmed.canBeSet ? confirmed.apiValue : order['status'];
      if (confirmed != picked) {
        _toast(
          'Store saved this as ${confirmed.label.toLowerCase()}',
          isError: false,
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _optimistic = previous;
        _saving = false;
      });
      _toast('Could not update order #$id. $e', isError: true);
    }
  }

  void _toast(String message, {required bool isError}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? AppColors.error : AppColors.success,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 4),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: t.border.withValues(alpha: dark ? 0.55 : 0.75),
        ),
      ),
      child: OrderRow(
        order: order as Map,
        status: _status,
        statusBusy: _saving,
        onStatusTap: _changeStatus,
        onTap:
            () => Navigator.pushNamed(
              context,
              RouteNames.orderDetail,
              arguments: order['id'],
            ),
      ),
    );
  }
}
