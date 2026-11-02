import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:woo_management_app/core/domain/order_status.dart';
import 'package:woo_management_app/features/orders/data/order_repository.dart';
import 'package:woo_management_app/features/orders/domain/order_detail.dart';
import 'package:woo_management_app/features/store/data/woo_api_client.dart';

/// Answers by "METHOD /path" and records every request.
class FakeStore {
  FakeStore(this.responses, {this.statusCodes = const {}});

  final Map<String, Object?> responses;
  final Map<String, int> statusCodes;
  final List<http.Request> requests = [];

  http.Client get client => MockClient((request) async {
    requests.add(request);
    final key = '${request.method} /${request.url.pathSegments.join('/')}';
    final body = responses[key];
    final code = statusCodes[key] ?? (responses.containsKey(key) ? 200 : 404);
    return http.Response(
      body == null ? '' : jsonEncode(body),
      code,
      headers: {'content-type': 'application/json'},
    );
  });
}

WooOrderRepository repoFor(FakeStore store, {bool withSite = false}) =>
    WooOrderRepository(
      WooApiClient(
        credentials:
            () async => (
              baseUrl: 'https://shop.example.com',
              key: 'ck',
              secret: 'cs',
            ),
        client: store.client,
      ),
      site:
          withSite
              ? WooApiClient(
                namespace: '/wp-json/pa/v1',
                credentials:
                    () async => (
                      baseUrl: 'https://shop.example.com',
                      key: 'admin',
                      secret: 'app pass',
                    ),
                client: store.client,
              )
              : null,
    );

/// A trimmed but faithful `GET /orders/{id}` body.
Map<String, dynamic> orderJson({String status = 'processing'}) => {
  'id': 287261,
  'number': '287261',
  'status': status,
  'currency': 'USD',
  'date_created': '2026-09-17T14:05:12',
  'discount_total': '10.00',
  'shipping_total': '8.50',
  'total_tax': '0.00',
  'total': '150.45',
  'customer_id': 42,
  'payment_method': 'stripe',
  'payment_method_title': 'Credit card (Stripe)',
  'transaction_id': 'pi_123',
  'customer_note': 'Leave at the back door',
  'billing': {
    'first_name': 'Hannah',
    'last_name': 'Lis',
    'company': '',
    'address_1': '12 Elm St',
    'address_2': '',
    'city': 'Austin',
    'state': 'TX',
    'postcode': '78701',
    'country': 'US',
    'email': 'hannah@example.com',
    'phone': '555 0100',
  },
  'shipping': {
    'first_name': 'Hannah',
    'last_name': 'Lis',
    'address_1': '12 Elm St',
    'city': 'Austin',
    'state': 'TX',
    'postcode': '78701',
    'country': 'US',
    'phone': '',
  },
  'line_items': [
    {
      'id': 901,
      'product_id': 69,
      'variation_id': 0,
      'name': 'GLP/GIP-Tz',
      'sku': 'TZ-100',
      'quantity': 2,
      'price': 65,
      'subtotal': '140.00',
      'total': '130.00',
      'image': {'src': 'https://cdn.example.com/tz.jpg'},
    },
    {
      'id': 902,
      'product_id': 70,
      'variation_id': 0,
      'name': 'Reconstitution Solution',
      'sku': '',
      'quantity': 1,
      'price': 11.95,
      'subtotal': '11.95',
      'total': '11.95',
    },
  ],
  'refunds': [
    {'id': 5001, 'reason': 'Damaged vial', 'total': '-20.00'},
  ],
};

void main() {
  group('OrderDetail.fromJson', () {
    test('reads the order, both addresses, lines and totals', () {
      final o = OrderDetail.fromJson(orderJson());
      expect(o.id, 287261);
      expect(o.number, '287261');
      expect(o.status, OrderStatus.processing);
      expect(o.createdAt, DateTime(2026, 9, 17, 14, 5, 12));
      expect(o.billing.fullName, 'Hannah Lis');
      expect(o.billing.email, 'hannah@example.com');
      expect(o.shipping.lines, [
        'Hannah Lis',
        '12 Elm St',
        'Austin, TX, 78701',
        'US',
      ]);
      expect(o.lines, hasLength(2));
      expect(o.lines.first.imageUrl, 'https://cdn.example.com/tz.jpg');
      expect(o.lines.first.quantity, 2);
      expect(o.lines.last.imageUrl, isNull);
      expect(o.subtotal, 151.95);
      expect(o.discountTotal, 10);
      expect(o.shippingTotal, 8.5);
      expect(o.total, 150.45);
      expect(o.refundedTotal, 20);
      expect(o.refundable, closeTo(130.45, 0.001));
      expect(o.isPaid, isTrue);
      expect(o.gatewaySupportsRefund, isTrue);
      expect(o.paymentMethod, 'Credit card (Stripe)');
      expect(o.customerNote, 'Leave at the back door');
    });

    test('manual payment methods cannot be refunded through a gateway', () {
      final j = orderJson()..['payment_method'] = 'cod';
      expect(OrderDetail.fromJson(j).gatewaySupportsRefund, isFalse);
      expect(
        OrderDetail.fromJson(orderJson(status: 'on-hold')).isPaid,
        isFalse,
      );
    });
  });

  group('WooOrderRepository', () {
    test('fetch, notes, refunds and trackings hit the right routes', () async {
      final store = FakeStore({
        'GET /wp-json/wc/v3/orders/287261': orderJson(),
        'GET /wp-json/wc/v3/orders/287261/notes': [
          {
            'id': 1,
            'author': 'system',
            'note': 'Order status changed from Pending to Processing.',
            'customer_note': false,
            'date_created_gmt': '2026-09-17T14:05:20',
          },
          {
            'id': 2,
            'author': 'Megan B',
            'note': '<p>Shipping <strong>Monday</strong></p>',
            'customer_note': true,
            'date_created_gmt': '2026-09-18T09:00:00',
          },
        ],
        'GET /wp-json/wc/v3/orders/287261/refunds': [
          {
            'id': 5001,
            'amount': '20.00',
            'reason': 'Damaged vial',
            'date_created_gmt': '2026-09-18T10:00:00',
          },
        ],
        'GET /wp-json/wc/v3/orders/287261/shipment-trackings': [
          {
            'tracking_id': 'a1b2',
            'tracking_provider': 'usps',
            'formatted_tracking_provider': 'USPS',
            'tracking_number': '9400 1000',
            'formatted_tracking_link':
                'https://tools.usps.com/go/Track?q=94001000',
            'date_shipped': '2026-09-18',
          },
        ],
      });
      final repo = repoFor(store);

      final order = await repo.fetch(287261);
      expect(order.number, '287261');

      final notes = await repo.notes(287261);
      expect(notes.first.author, 'Megan B'); // newest first
      expect(notes.first.text, 'Shipping Monday');
      expect(notes.first.customerNote, isTrue);
      expect(store.requests.last.url.queryParameters['per_page'], '50');

      final refunds = await repo.refunds(287261);
      expect(refunds.single.amount, 20);
      expect(refunds.single.reason, 'Damaged vial');

      final trackings = await repo.trackings(287261);
      expect(trackings.single.provider, 'USPS');
      expect(trackings.single.number, '9400 1000');
      expect(trackings.single.url, contains('usps.com'));
      expect(trackings.single.dateShipped, DateTime(2026, 9, 18));
    });

    test('providers are flattened from the plugin\'s country groups', () async {
      final store = FakeStore({
        'GET /wp-json/wc/v3/orders/1/shipment-trackings/providers': {
          'United States': {'usps': 'USPS', 'fedex': 'FedEx'},
          'Global': {'dhl': 'DHL'},
        },
      });
      final providers = await repoFor(store).trackingProviders(1);
      expect(providers.map((p) => p.name), ['DHL', 'FedEx', 'USPS']);
      expect(providers.last.country, 'United States');
      expect(providers.last.slug, 'usps');
    });

    test('status, addresses and lines are single PUTs on the order', () async {
      final store = FakeStore({
        'PUT /wp-json/wc/v3/orders/287261': orderJson(),
      });
      final repo = repoFor(store);

      await repo.updateStatus(287261, OrderStatus.completed);
      expect(jsonDecode(store.requests.last.body), {'status': 'completed'});

      await repo.updateAddresses(
        287261,
        shipping: const OrderAddress(
          firstName: 'Hannah',
          lastName: 'Lis',
          address1: '14 Oak Ave',
          city: 'Austin',
          state: 'TX',
          postcode: '78702',
          country: 'US',
        ),
      );
      final body = jsonDecode(store.requests.last.body) as Map;
      expect(body.keys, ['shipping']);
      expect(body['shipping']['address_1'], '14 Oak Ave');
      expect((body['shipping'] as Map).containsKey('email'), isFalse);

      await repo.updateLines(287261, const [
        LineQuantityChange(lineId: 901, quantity: 1),
        LineQuantityChange(lineId: 902, quantity: 0),
      ]);
      expect(jsonDecode(store.requests.last.body), {
        'line_items': [
          {'id': 901, 'quantity': 1},
          {'id': 902, 'quantity': 0},
        ],
      });
    });

    test('a note can be private or emailed to the customer', () async {
      final store = FakeStore({
        'POST /wp-json/wc/v3/orders/287261/notes': {
          'id': 9,
          'author': 'App',
          'note': 'Shipping Monday',
          'customer_note': true,
          'date_created_gmt': '2026-09-18T09:00:00',
        },
      });
      final note = await repoFor(
        store,
      ).addNote(287261, '  Shipping Monday ', toCustomer: true);
      expect(jsonDecode(store.requests.single.body), {
        'note': 'Shipping Monday',
        'customer_note': true,
      });
      expect(note.customerNote, isTrue);
    });

    test('tracking is posted the way the plugin expects', () async {
      final store = FakeStore({
        'POST /wp-json/wc/v3/orders/287261/shipment-trackings': [
          {
            'tracking_id': 'a1b2',
            'formatted_tracking_provider': 'USPS',
            'tracking_number': '9400',
            'date_shipped': '2026-09-18',
          },
        ],
      });
      final list = await repoFor(store).addTracking(
        287261,
        NewTracking(
          number: ' 9400 ',
          providerSlug: 'usps',
          dateShipped: DateTime(2026, 9, 18),
          markCompleted: true,
        ),
      );
      expect(jsonDecode(store.requests.single.body), {
        'tracking_number': '9400',
        'tracking_provider': 'usps',
        'date_shipped': '2026-09-18',
        'status_shipped': 1,
      });
      expect(list.single.provider, 'USPS');
    });

    test(
      'a refund carries amount, reason, gateway and restock flags',
      () async {
        final store = FakeStore({
          'POST /wp-json/wc/v3/orders/287261/refunds': {
            'id': 5002,
            'amount': '65.00',
            'reason': 'One vial short',
            'date_created_gmt': '2026-09-18T11:00:00',
          },
        });
        final refund = await repoFor(store).refund(
          287261,
          const RefundRequest(
            amount: 65,
            reason: 'One vial short',
            lines: [RefundLine(lineId: 901, quantity: 1, total: 65)],
            throughGateway: true,
            restock: true,
          ),
        );
        expect(jsonDecode(store.requests.single.body), {
          'amount': '65.00',
          'reason': 'One vial short',
          'api_refund': true,
          'api_restock': true,
          'line_items': [
            {'id': 901, 'quantity': 1, 'refund_total': '65.00'},
          ],
        });
        expect(refund.amount, 65);
      },
    );

    test('a refused write surfaces WooCommerce\'s reason', () async {
      final store = FakeStore(
        {
          'POST /wp-json/wc/v3/orders/287261/refunds': {
            'code': 'woocommerce_rest_invalid_order_refund',
            'message': 'Invalid refund amount.',
          },
        },
        statusCodes: {'POST /wp-json/wc/v3/orders/287261/refunds': 400},
      );
      expect(
        () => repoFor(store).refund(287261, const RefundRequest(amount: 9999)),
        throwsA(
          isA<WooApiException>().having(
            (e) => e.message,
            'message',
            contains('Invalid refund amount'),
          ),
        ),
      );
    });
  });

  group('addresses through the site endpoint', () {
    const shipping = OrderAddress(
      firstName: 'kenneth',
      lastName: 'beck',
      address1: '3136 1st Avenue South',
      address2: 'Unit 7',
      city: 'minneapolis',
      state: 'MN',
      postcode: '55408',
      country: 'US',
    );

    test(
      'posts to pa/v1 with who saved it, then reads the order back',
      () async {
        final store = FakeStore({
          'POST /wp-json/pa/v1/pluginhive/order/287261/address': {
            'ok': true,
            'pluginhive': {'found': true, 'hasLabel': false, 'updated': true},
          },
          'GET /wp-json/wc/v3/orders/287261': orderJson(),
        });
        final repo = repoFor(store, withSite: true);
        final result = await repo.updateAddresses(
          287261,
          shipping: shipping,
          actor: 'Megan',
        );
        expect(result.sync.outcome, AddressSyncOutcome.updated);
        expect(result.order.number, '287261');
        final post = store.requests.first;
        expect(post.method, 'POST');
        expect(post.headers['authorization'], startsWith('Basic '));
        final body = jsonDecode(post.body) as Map;
        expect(body['shipping']['address_2'], 'Unit 7');
        expect(body['note'], 'Megan, from the app');
        expect(body.containsKey('billing'), isFalse);
        expect(store.requests.map((r) => r.method), ['POST', 'GET']);
      },
    );

    test('reads the other answers PluginHive can give', () {
      expect(
        AddressSync.fromJson({'found': false, 'updated': false}).outcome,
        AddressSyncOutcome.notInPluginHive,
      );
      expect(
        AddressSync.fromJson({
          'found': true,
          'hasLabel': true,
          'labelInTheWay': true,
          'updated': false,
        }).outcome,
        AddressSyncOutcome.labelInTheWay,
      );
      final failed = AddressSync.fromJson({
        'found': true,
        'updated': false,
        'error': 'shipping: PluginHive HTTP 500',
      });
      expect(failed.outcome, AddressSyncOutcome.failed);
      expect(failed.error, 'shipping: PluginHive HTTP 500');
      expect(
        AddressSync.fromJson(null).outcome,
        AddressSyncOutcome.unavailable,
      );
    });

    test('a site without the snippet falls back to the plain save', () async {
      final store = FakeStore({
        'PUT /wp-json/wc/v3/orders/287261': orderJson(),
      });
      final repo = repoFor(store, withSite: true);
      final result = await repo.updateAddresses(287261, shipping: shipping);
      expect(result.sync.outcome, AddressSyncOutcome.unavailable);
      expect(store.requests.map((r) => r.method), ['POST', 'PUT']);
      expect(store.requests.last.url.path, '/wp-json/wc/v3/orders/287261');
    });

    test('a snippet error is not hidden behind the fallback', () async {
      final store = FakeStore(
        {
          'POST /wp-json/pa/v1/pluginhive/order/287261/address': {
            'code': 'internal',
            'message': 'boom',
          },
          'PUT /wp-json/wc/v3/orders/287261': orderJson(),
        },
        statusCodes: {
          'POST /wp-json/pa/v1/pluginhive/order/287261/address': 500,
        },
      );
      final repo = repoFor(store, withSite: true);
      await expectLater(
        repo.updateAddresses(287261, shipping: shipping),
        throwsA(isA<WooApiException>()),
      );
      expect(store.requests.map((r) => r.method), ['POST']);
    });

    test('without a site client the plain save is used', () async {
      final store = FakeStore({
        'PUT /wp-json/wc/v3/orders/287261': orderJson(),
      });
      final result = await repoFor(
        store,
      ).updateAddresses(287261, shipping: shipping);
      expect(result.sync.outcome, AddressSyncOutcome.unavailable);
      expect(store.requests.single.method, 'PUT');
    });
  });
}
