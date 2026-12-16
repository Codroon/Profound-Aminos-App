import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../../core/utils/app_logger.dart';
import '../../store/data/woo_api_client.dart';

/// One page of a customer's orders, newest first, with the store's total.
typedef CustomerOrdersPage = ({List<Map<String, dynamic>> rows, int total});

/// Where a customer's orders come from.
abstract class CustomerOrdersSource {
  Future<CustomerOrdersPage> page(String email, int page, int perPage);
}

/// WooCommerce's order search, by the email on the ticket.
class WooCustomerOrdersSource implements CustomerOrdersSource {
  WooCustomerOrdersSource(this._api);

  final WooApiClient _api;

  /// Only what the ticket screen shows, so each page stays small: no meta
  /// data, which is most of an order's weight.
  static const String fields =
      'id,number,status,currency,total,date_created,date_created_gmt,'
      'billing,shipping,line_items,payment_method_title,refunds';

  @override
  Future<CustomerOrdersPage> page(String email, int page, int perPage) async {
    final res = await _api.get(
      '/orders',
      query: {
        'search': email,
        'per_page': '$perPage',
        'page': '$page',
        'orderby': 'date',
        'order': 'desc',
        '_fields': fields,
      },
    );
    return (
      rows: [
        for (final o in res.list)
          if (o is Map<String, dynamic>) o,
      ],
      total: res.header('x-wp-total', fallback: 0),
    );
  }
}

/// A customer's whole order history, loaded a page at a time.
///
/// The ticket's one line under the header needs only the first page; the
/// orders sheet keeps going until it has everything. Both share this one
/// object, so opening the sheet never asks for page one again.
///
/// WooCommerce's search matches text anywhere in an order, so searching for
/// `ann@gmail.com` also finds `valerieann@gmail.com`. Only orders billed to
/// exactly this email are kept.
class CustomerOrderHistory extends ChangeNotifier {
  CustomerOrderHistory({
    required String email,
    required CustomerOrdersSource source,
    this.pageSize = 25,
  }) : email = email.trim(),
       _source = source;

  final String email;
  final CustomerOrdersSource _source;
  final int pageSize;

  /// Never more than this many pages, so a search gone wrong can't run away.
  static const int maxPages = 40;

  final List<Map<String, dynamic>> _orders = [];
  final Set<Object?> _ids = {};
  int _nextPage = 1;
  int? _serverTotal;
  int _dropped = 0;
  bool _loading = false;
  bool _failed = false;
  bool _complete = false;
  bool _disposed = false;
  Future<void>? _inFlight;

  List<Map<String, dynamic>> get orders => List.unmodifiable(_orders);
  bool get loading => _loading;
  bool get failed => _failed;

  /// Every order under this email has been loaded.
  bool get complete => _complete;
  bool get started => _nextPage > 1 || _loading;

  /// How many orders the customer has. Exact once [complete]; until then
  /// the store's count, less rows that turned out to be someone else's.
  int get count {
    if (_complete) return _orders.length;
    final estimate = (_serverTotal ?? _orders.length) - _dropped;
    return math.max(_orders.length, estimate);
  }

  /// Starts over from the newest order.
  Future<void> refresh() {
    _orders.clear();
    _ids.clear();
    _nextPage = 1;
    _serverTotal = null;
    _dropped = 0;
    _complete = false;
    _failed = false;
    return loadMore();
  }

  /// Loads the next page, unless one is already on its way or there is
  /// nothing left. Clears an earlier failure, so it doubles as retry.
  Future<void> loadMore() {
    if (_complete || _disposed) return Future.value();
    return _inFlight ??= _loadNext().whenComplete(() => _inFlight = null);
  }

  /// Loads page after page until the history is complete or a page fails.
  Future<void> loadAll() async {
    while (!_complete && !_disposed) {
      await loadMore();
      if (_failed) return;
    }
  }

  Future<void> _loadNext() async {
    // Never tell listeners anything in the same frame the load was asked
    // for: a sheet that starts loading while it is being built would
    // otherwise rebuild its parent mid build.
    await Future<void>.value();
    if (_disposed) return;
    if (email.isEmpty) {
      _complete = true;
      _notify();
      return;
    }
    _loading = true;
    _failed = false;
    _notify();
    try {
      final page = _nextPage;
      final result = await _source.page(email, page, pageSize);
      if (_disposed) return;
      final wanted = email.toLowerCase();
      var kept = 0;
      for (final o in result.rows) {
        final billing = o['billing'];
        final billedTo =
            billing is Map
                ? (billing['email']?.toString() ?? '').trim().toLowerCase()
                : '';
        if (billedTo != wanted) continue;
        // A new order arriving while paging shifts every page by one; the
        // id check keeps that from showing an order twice.
        if (!_ids.add(o['id'])) continue;
        _orders.add(o);
        kept++;
      }
      _dropped += result.rows.length - kept;
      _serverTotal = result.total;
      _nextPage = page + 1;
      _complete =
          result.rows.length < pageSize ||
          (result.total > 0 && page * pageSize >= result.total) ||
          page >= maxPages;
    } catch (e) {
      AppLog.error('Support', 'customer orders page $_nextPage failed: $e');
      if (_disposed) return;
      _failed = true;
    } finally {
      _loading = false;
      _notify();
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
