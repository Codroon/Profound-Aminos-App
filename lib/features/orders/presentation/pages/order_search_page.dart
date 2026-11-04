import 'dart:async';

import 'package:flutter/material.dart';
import 'package:woo_management_app/core/error/failure_kind.dart';
import 'package:woo_management_app/core/routes/routes_name.dart';
import 'package:woo_management_app/core/services/woocommerce_service.dart';
import 'package:woo_management_app/core/theme/app_tokens.dart';
import 'package:woo_management_app/features/orders/presentation/widgets/order_row.dart';
import 'package:woo_management_app/widgets/shared_appbar.dart';
import 'package:woo_management_app/widgets/status_view.dart';

/// Finds an order by number, customer name, email or product, instead of
/// paging through the list. A ticket that mentions an order from last week
/// is one search away from it here.
class OrderSearchPage extends StatefulWidget {
  const OrderSearchPage({super.key, this.initialQuery, this.service});

  /// Pre-filled and searched at once, for example a customer's email from a
  /// support conversation.
  final String? initialQuery;

  /// Injectable for tests; the real service otherwise.
  final WooCommerceService? service;

  static const int pageSize = 20;

  @override
  State<OrderSearchPage> createState() => _OrderSearchPageState();
}

class _OrderSearchPageState extends State<OrderSearchPage> {
  late final WooCommerceService _service =
      widget.service ?? WooCommerceService();
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialQuery ?? '',
  );

  Timer? _debounce;
  int _seq = 0;
  String _searched = '';
  List<dynamic> _results = const [];
  bool _loading = false;
  FailureKind? _failure;

  @override
  void initState() {
    super.initState();
    if ((widget.initialQuery ?? '').trim().isNotEmpty) _search();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 450), _search);
    setState(() {}); // the clear button
  }

  Future<void> _search() async {
    final query = _controller.text.trim();
    final seq = ++_seq;
    if (query.length < 2) {
      setState(() {
        _searched = query;
        _results = const [];
        _loading = false;
        _failure = null;
      });
      return;
    }
    setState(() {
      _loading = true;
      _failure = null;
      _searched = query;
    });
    try {
      final found = await _service.searchOrders(
        query,
        perPage: OrderSearchPage.pageSize,
      );
      if (!mounted || seq != _seq) return;
      setState(() {
        _results = found;
        _loading = false;
      });
    } catch (e) {
      final kind = await FailureKind.detect(e);
      if (!mounted || seq != _seq) return;
      setState(() {
        _failure = kind;
        _loading = false;
      });
    }
  }

  void _clear() {
    _debounce?.cancel();
    _controller.clear();
    _search();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Scaffold(
      appBar: const SharedAppbar(title: 'Find an order'),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: TextField(
              controller: _controller,
              autofocus: (widget.initialQuery ?? '').trim().isEmpty,
              textInputAction: TextInputAction.search,
              onChanged: _onChanged,
              onSubmitted: (_) {
                _debounce?.cancel();
                _search();
              },
              style: TextStyle(color: t.textPrimary, fontSize: 15),
              decoration: InputDecoration(
                hintText: 'Order number, name, email or product',
                hintStyle: TextStyle(color: t.textSecondary, fontSize: 14),
                prefixIcon: Icon(Icons.search_rounded, color: t.textSecondary),
                suffixIcon:
                    _controller.text.isEmpty
                        ? null
                        : IconButton(
                          tooltip: 'Clear',
                          icon: Icon(
                            Icons.close_rounded,
                            color: t.textSecondary,
                          ),
                          onPressed: _clear,
                        ),
                filled: true,
                fillColor: t.surface,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 14,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: t.border),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: t.primary, width: 1.4),
                ),
              ),
            ),
          ),
          Expanded(child: _body(t)),
        ],
      ),
    );
  }

  Widget _body(AppTokens t) {
    if (_loading) {
      return Center(
        child: SizedBox(
          width: 26,
          height: 26,
          child: CircularProgressIndicator(strokeWidth: 2.5, color: t.primary),
        ),
      );
    }
    switch (_failure) {
      case FailureKind.offline:
        return StatusView.offline(actionLabel: 'Try again', onAction: _search);
      case FailureKind.unauthorized:
        return const StatusView.failed(
          title: 'The store rejected the API key',
          detail: 'Check the WooCommerce credentials in Settings.',
        );
      case FailureKind.failed:
        return StatusView.failed(
          title: 'Could not search orders',
          detail: 'The store did not answer. Try again in a moment.',
          actionLabel: 'Try again',
          onAction: _search,
        );
      case null:
        break;
    }
    if (_searched.length < 2) {
      return const StatusView.empty(
        icon: Icons.manage_search_rounded,
        title: 'Search the whole order history',
        detail:
            'Type an order number, a customer name or email, or a product name.',
      );
    }
    if (_results.isEmpty) {
      return StatusView.empty(
        icon: Icons.search_off_rounded,
        title: 'No orders match "$_searched"',
        detail: 'Check the spelling, or try the email address on the ticket.',
      );
    }
    final dark = Theme.of(context).brightness == Brightness.dark;
    final capped = _results.length >= OrderSearchPage.pageSize;
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      physics: const BouncingScrollPhysics(),
      itemCount: _results.length + (capped ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == _results.length) {
          return Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Showing the first ${OrderSearchPage.pageSize}. Add more of the '
              'name or the order number to narrow it down.',
              textAlign: TextAlign.center,
              style: TextStyle(color: t.textSecondary, fontSize: 12.5),
            ),
          );
        }
        final order = _results[index] as Map;
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: t.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: t.border.withValues(alpha: dark ? 0.55 : 0.75),
              ),
            ),
            child: OrderRow(
              order: order,
              onTap:
                  () => Navigator.pushNamed(
                    context,
                    RouteNames.orderDetail,
                    arguments: order['id'],
                  ),
            ),
          ),
        );
      },
    );
  }
}
