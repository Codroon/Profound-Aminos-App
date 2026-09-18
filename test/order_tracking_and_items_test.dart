import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:woo_management_app/features/orders/data/order_repository.dart';
import 'package:woo_management_app/features/orders/domain/order_detail.dart';
import 'package:woo_management_app/features/store/data/woo_api_client.dart';

/// The label plugin's meta exactly as the live store sends it.
const labelMeta = {
  'trackingnumber':
      "<a href='https://wwwapps.ups.com/tracking/tracking.cgi?tracknum=1ZX6G0230126809139'>1ZX6G0230126809139</a>",
  'carrier': 'ups-ups-next-day-air',
  'shippingdate': 'September 18, 2026',
  'carrier_ids': 'UPS_OAUTH',
  'carrier_name': 'UPS',
  'service_name': 'UPS Next Day Air®',
};

void main() {
  group('tracking from the shipping label plugin', () {
    test('reads carrier, service, number, link and ship date', () {
      final t = ShipmentTracking.fromLabelMeta(labelMeta).single;
      expect(t.provider, 'UPS');
      expect(t.service, 'UPS Next Day Air');
      expect(t.number, '1ZX6G0230126809139');
      expect(t.url, contains('tracknum=1ZX6G0230126809139'));
      expect(t.dateShipped, DateTime(2026, 9, 18));
      expect(t.removable, isFalse);
    });

    test('one label with two parcels gives two entries', () {
      final list = ShipmentTracking.fromLabelMeta({
        ...labelMeta,
        'trackingnumber':
            "<a href='https://u/1'>AAA111</a>, <a href='https://u/2'>BBB222</a>",
      });
      expect(list.map((t) => t.number), ['AAA111', 'BBB222']);
      expect(list.last.url, 'https://u/2');
    });

    test('a bare number without a link still shows', () {
      final t =
          ShipmentTracking.fromLabelMeta({
            'trackingnumber': '9400100000',
            'carrier_name': 'USPS Ship',
          }).single;
      expect(t.number, '9400100000');
      expect(t.url, isNull);
      expect(t.provider, 'USPS Ship');
    });

    test('nothing usable gives nothing', () {
      expect(ShipmentTracking.fromLabelMeta(null), isEmpty);
      expect(ShipmentTracking.fromLabelMeta({'trackingnumber': ''}), isEmpty);
      expect(ShipmentTracking.fromLabelMeta('text'), isEmpty);
    });

    test('the order carries it from meta_data', () {
      final o = OrderDetail.fromJson({
        'id': 1,
        'number': '1',
        'status': 'completed',
        'total': '10.00',
        'meta_data': [
          {'key': '_other', 'value': 'x'},
          {'key': 'asp_wc_shipment_source', 'value': labelMeta},
        ],
      });
      expect(o.labelTrackings.single.number, '1ZX6G0230126809139');
    });
  });

  test('a built in carrier fills its tracking link', () {
    final ups = TrackingProvider.common.firstWhere((p) => p.slug == 'ups');
    expect(ups.builtIn, isTrue);
    expect(ups.linkFor('1Z 99'), 'https://www.ups.com/track?tracknum=1Z%2099');
  });

  group('adding and replacing products', () {
    late List<http.Request> requests;
    WooOrderRepository repo(Map<String, Object?> responses) {
      requests = [];
      return WooOrderRepository(
        WooApiClient(
          credentials:
              () async => (
                baseUrl: 'https://shop.example.com',
                key: 'ck',
                secret: 'cs',
              ),
          client: MockClient((request) async {
            requests.add(request);
            final key =
                '${request.method} /${request.url.pathSegments.join('/')}';
            return http.Response(
              jsonEncode(responses[key]),
              responses.containsKey(key) ? 200 : 404,
              headers: {'content-type': 'application/json'},
            );
          }),
        ),
      );
    }

    test(
      'a replace is one save: the old line to zero, the new product in',
      () async {
        final r = repo({
          'PUT /wp-json/wc/v3/orders/7': {
            'id': 7,
            'number': '7',
            'status': 'on-hold',
          },
        });
        await r.updateLines(
          7,
          const [LineQuantityChange(lineId: 901, quantity: 0)],
          additions: const [
            NewLine(productId: 70, name: 'Solution', price: 11.95, quantity: 2),
            NewLine(
              productId: 69,
              variationId: 880,
              name: 'Tz, 10 mg',
              price: 65,
            ),
          ],
        );
        expect(jsonDecode(requests.single.body), {
          'line_items': [
            {'id': 901, 'quantity': 0},
            {'product_id': 70, 'quantity': 2},
            {'product_id': 69, 'variation_id': 880, 'quantity': 1},
          ],
        });
      },
    );

    test(
      'search asks for published products and reads what the picker shows',
      () async {
        final r = repo({
          'GET /wp-json/wc/v3/products': [
            {
              'id': 69,
              'name': 'GLP/GIP-Tz',
              'sku': 'TZ',
              'price': '65',
              'type': 'variable',
              'stock_status': 'instock',
              'images': [
                {'src': 'https://cdn/tz.jpg'},
              ],
            },
            {
              'id': 70,
              'name': 'Reconstitution Solution',
              'sku': '',
              'price': '11.95',
              'type': 'simple',
              'stock_status': 'outofstock',
              'images': [],
            },
          ],
        });
        final hits = await r.searchProducts(' tz ');
        final q = requests.single.url.queryParameters;
        expect(q['search'], 'tz');
        expect(q['status'], 'publish');
        expect(hits.first.isVariable, isTrue);
        expect(hits.first.imageUrl, 'https://cdn/tz.jpg');
        expect(hits.last.inStock, isFalse);
        expect(hits.last.price, 11.95);
      },
    );

    test('variations are labelled by their options', () async {
      final r = repo({
        'GET /wp-json/wc/v3/products/69/variations': [
          {
            'id': 880,
            'price': '65',
            'stock_status': 'instock',
            'attributes': [
              {'name': 'Strength', 'option': '10 mg'},
            ],
          },
        ],
      });
      final v = (await r.variations(69)).single;
      expect(v.label, '10 mg');
      expect(v.price, 65);
    });
  });
}
