import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:woo_management_app/features/store/data/woo_api_client.dart';
import 'package:woo_management_app/features/support/data/customer_order_history.dart';
import 'package:woo_management_app/features/support/domain/order_history.dart';

Map<String, dynamic> order(
  int id, {
  String status = 'completed',
  String total = '100.00',
  String date = '2026-12-10T10:00:00',
  String email = 'val@example.com',
  List<Map<String, dynamic>> refunds = const [],
  List<Map<String, dynamic>>? lines,
}) => {
  'id': id,
  'number': '$id',
  'status': status,
  'total': total,
  'date_created': date,
  'billing': {'first_name': 'Valerie', 'last_name': 'Berg', 'email': email},
  'refunds': refunds,
  'line_items':
      lines ??
      [
        {'name': 'BPC-157 10mg', 'quantity': 2},
        {'name': 'Bac Water', 'quantity': 1},
      ],
  'payment_method_title': 'Affirm',
};

/// Serves [all] a page at a time, newest first, like WooCommerce does.
class PagedSource implements CustomerOrdersSource {
  PagedSource(this.all, {this.failPage});

  final List<Map<String, dynamic>> all;
  int? failPage;
  final List<int> asked = [];

  @override
  Future<CustomerOrdersPage> page(String email, int page, int perPage) async {
    asked.add(page);
    if (page == failPage) throw Exception('store down');
    final start = (page - 1) * perPage;
    final rows =
        start >= all.length
            ? <Map<String, dynamic>>[]
            : all.sublist(start, (start + perPage).clamp(0, all.length));
    return (rows: rows, total: all.length);
  }
}

void main() {
  group('OrderHistory', () {
    test('failed, cancelled, drafts and binned orders did not go through', () {
      for (final s in ['failed', 'cancelled', 'canceled', 'checkout-draft', 'trash']) {
        expect(OrderHistory.didNotGoThrough(order(1, status: s)), isTrue, reason: s);
      }
      for (final s in ['pending', 'on-hold', 'processing', 'completed', 'refunded', 'shipped']) {
        expect(OrderHistory.didNotGoThrough(order(1, status: s)), isFalse, reason: s);
      }
    });

    test('paid means through and not waiting on the money', () {
      expect(OrderHistory.isPaid(order(1, status: 'completed')), isTrue);
      expect(OrderHistory.isPaid(order(1, status: 'processing')), isTrue);
      expect(OrderHistory.isPaid(order(1, status: 'pending')), isFalse);
      expect(OrderHistory.isPaid(order(1, status: 'on-hold')), isFalse);
      expect(OrderHistory.isPaid(order(1, status: 'failed')), isFalse);
    });

    test('leads with the newest order that went through, counting the failures after it', () {
      final orders = [
        order(5, status: 'failed'),
        order(4, status: 'cancelled'),
        order(3, status: 'failed'),
        order(2, status: 'completed'),
        order(1, status: 'failed'),
      ];
      final lead = OrderHistory.headline(orders)!;
      expect(lead.order['id'], 2);
      expect(lead.failedAfter, 3);
    });

    test('with nothing through, leads with the newest attempt', () {
      final lead = OrderHistory.headline([order(2, status: 'failed'), order(1, status: 'cancelled')])!;
      expect(lead.order['id'], 2);
      expect(lead.failedAfter, 0);
      expect(OrderHistory.headline(const []), isNull);
    });

    test('a pending payment leads, since it may be the one being asked about', () {
      final lead = OrderHistory.headline([order(2, status: 'pending'), order(1)])!;
      expect(lead.order['id'], 2);
    });

    test('spent counts paid orders less refunds, and finds the first order', () {
      final s = OrderHistory.summarize([
        order(4, status: 'failed', total: '269.36', date: '2026-12-14T09:00:00'),
        order(3, total: '269.36', date: '2026-12-12T09:00:00', refunds: [
          {'id': 9, 'total': '-69.36'},
        ]),
        order(2, status: 'processing', total: '95.90', date: '2026-11-03T09:00:00'),
        order(1, status: 'pending', total: '50.00', date: '2025-03-01T09:00:00'),
      ]);
      expect(s.orders, 4);
      expect(s.paid, 2);
      expect(s.failedOrCancelled, 1);
      expect(s.spent, closeTo(200 + 95.90, 1e-9));
      expect(s.firstOrderAt, DateTime(2025, 3, 1, 9));
    });

    test('groups by month, newest first, undated last', () {
      final groups = OrderHistory.byMonth([
        order(4, date: '2026-12-14T09:00:00'),
        order(3, date: '2026-12-01T09:00:00'),
        order(2, date: '2026-10-20T09:00:00'),
        order(1, date: ''),
      ]);
      expect(groups.map((g) => g.label), ['December 2026', 'October 2026', '']);
      expect(groups.first.orders.map((o) => o['id']), [4, 3]);
    });

    test('says what was in the order and when', () {
      expect(OrderHistory.items(order(1)), '2 × BPC-157 10mg, Bac Water');
      expect(OrderHistory.items(order(1, lines: const [])), '');
      expect(OrderHistory.day(DateTime(2026, 12, 14), now: DateTime(2026, 12, 17)), 'Mon 14 Dec');
      expect(OrderHistory.day(DateTime(2025, 12, 14), now: DateTime(2026, 12, 17)), '14 Dec 2025');
    });
  });

  group('WooCustomerOrdersSource', () {
    test('asks for one slim page, newest first, and reads the total', () async {
      late http.Request seen;
      final client = MockClient((r) async {
        seen = r;
        return http.Response(
          jsonEncode([order(2), order(1)]),
          200,
          headers: {'content-type': 'application/json', 'x-wp-total': '37'},
        );
      });
      final source = WooCustomerOrdersSource(
        WooApiClient(
          credentials: () async => (baseUrl: 'https://shop.example.com', key: 'ck', secret: 'cs'),
          client: client,
        ),
      );
      final page = await source.page('val@example.com', 2, 25);
      expect(page.rows, hasLength(2));
      expect(page.total, 37);
      expect(seen.url.path, '/wp-json/wc/v3/orders');
      final q = seen.url.queryParameters;
      expect(q['search'], 'val@example.com');
      expect(q['page'], '2');
      expect(q['per_page'], '25');
      expect(q['orderby'], 'date');
      expect(q['order'], 'desc');
      expect(q['_fields'], contains('line_items'));
      expect(q['_fields'], isNot(contains('meta_data')));
    });
  });

  group('CustomerOrderHistory', () {
    test('the first page is all the ticket line needs', () async {
      final source = PagedSource([for (var i = 60; i > 0; i--) order(i)]);
      final h = CustomerOrderHistory(email: 'val@example.com', source: source);
      await h.loadMore();
      expect(h.orders, hasLength(25));
      expect(h.count, 60);
      expect(h.complete, isFalse);
      expect(source.asked, [1]);
      h.dispose();
    });

    test('loads the whole history a page at a time, then stops', () async {
      final source = PagedSource([for (var i = 60; i > 0; i--) order(i)]);
      final h = CustomerOrderHistory(email: 'val@example.com', source: source);
      await h.loadMore();
      await h.loadAll();
      expect(h.orders, hasLength(60));
      expect(h.orders.first['id'], 60);
      expect(h.orders.last['id'], 1);
      expect(h.complete, isTrue);
      expect(source.asked, [1, 2, 3]);
      await h.loadAll();
      expect(source.asked, [1, 2, 3]);
      h.dispose();
    });

    test('keeps only orders billed to exactly this email', () async {
      final source = PagedSource([
        order(3, email: 'VAL@example.com '),
        order(2, email: 'anneval@example.com'),
        order(1),
      ]);
      final h = CustomerOrderHistory(email: ' val@example.com', source: source);
      await h.loadAll();
      expect(h.orders.map((o) => o['id']), [3, 1]);
      expect(h.count, 2);
      h.dispose();
    });

    test('an order that shifts the pages is not shown twice', () async {
      final all = [for (var i = 30; i > 0; i--) order(i)];
      final source = PagedSource(all);
      final h = CustomerOrderHistory(email: 'val@example.com', source: source, pageSize: 10);
      await h.loadMore();
      // A new order lands at the top before page two is read.
      all.insert(0, order(31));
      await h.loadAll();
      final ids = h.orders.map((o) => o['id']).toList();
      expect(ids.toSet().length, ids.length);
      h.dispose();
    });

    test('a failed page stops the run and a retry carries on', () async {
      final source = PagedSource([for (var i = 60; i > 0; i--) order(i)], failPage: 2);
      final h = CustomerOrderHistory(email: 'val@example.com', source: source);
      await h.loadAll();
      expect(h.failed, isTrue);
      expect(h.orders, hasLength(25));
      source.failPage = null;
      await h.loadAll();
      expect(h.failed, isFalse);
      expect(h.orders, hasLength(60));
      h.dispose();
    });

    test('loads made at the same moment share one request', () async {
      final source = PagedSource([order(1)]);
      final h = CustomerOrderHistory(email: 'val@example.com', source: source);
      await Future.wait([h.loadMore(), h.loadMore(), h.loadAll()]);
      expect(source.asked, [1]);
      h.dispose();
    });
  });
}
