import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:woo_management_app/features/store/data/store_notice_repository.dart';
import 'package:woo_management_app/features/store/data/woo_api_client.dart';

/// Answers requests by "METHOD /path" and records what was sent.
class FakeStore {
  FakeStore(
    this.responses, {
    this.headers = const {},
    this.statusCodes = const {},
  });

  final Map<String, Object?> responses;
  final Map<String, Map<String, String>> headers;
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
      headers: {'content-type': 'application/json', ...?headers[key]},
    );
  });
}

WooApiClient apiFor(FakeStore store) => WooApiClient(
  credentials:
      () async => (
        baseUrl: 'https://shop.example.com/',
        key: 'ck_test',
        secret: 'cs_test',
      ),
  client: store.client,
);

void main() {
  group('WooApiClient', () {
    test('authenticates with Basic auth, never with query keys', () async {
      final store = FakeStore({'GET /wp-json/wc/v3/products/reviews': []});
      await apiFor(store).get('/products/reviews', query: {'page': '1'});
      final req = store.requests.single;
      expect(
        req.url.toString(),
        'https://shop.example.com/wp-json/wc/v3/products/reviews?page=1',
      );
      expect(
        req.headers['Authorization'],
        'Basic ${base64Encode(utf8.encode('ck_test:cs_test'))}',
      );
      expect(req.url.queryParameters.containsKey('consumer_key'), isFalse);
    });

    test('maps WooCommerce errors to kinds and keeps the message', () async {
      final store = FakeStore(
        {
          'PUT /wp-json/wc/v3/products/reviews/9': {
            'code': 'woocommerce_rest_cannot_edit',
            'message': 'Sorry, you cannot edit this resource.',
          },
        },
        statusCodes: {'PUT /wp-json/wc/v3/products/reviews/9': 403},
      );
      expect(
        () => apiFor(
          store,
        ).put('/products/reviews/9', body: {'status': 'approved'}),
        throwsA(
          isA<WooApiException>()
              .having((e) => e.kind, 'kind', WooApiErrorKind.forbidden)
              .having((e) => e.message, 'message', contains('cannot edit')),
        ),
      );
    });

    test('refuses to call out without credentials', () async {
      final api = WooApiClient(
        credentials: () async => null,
        client: FakeStore({}).client,
      );
      expect(
        () => api.get('/products/reviews'),
        throwsA(
          isA<WooApiException>().having(
            (e) => e.kind,
            'kind',
            WooApiErrorKind.noCredentials,
          ),
        ),
      );
    });
  });

  group('WpStoreNoticeRepository', () {
    WooApiClient wp(FakeStore store) => WooApiClient(
      namespace: '/wp-json/wp/v2',
      credentials:
          () async => (
            baseUrl: 'https://shop.example.com',
            key: 'admin',
            secret: 'abcd efgh ijkl',
          ),
      client: store.client,
    );

    test('reads both options from WordPress core settings', () async {
      final store = FakeStore({
        'GET /wp-json/wp/v2/settings': {
          'title': 'Profound Aminos',
          'woocommerce_demo_store': 'yes',
          'woocommerce_demo_store_notice': ' Orders ship Monday. ',
        },
      });
      final notice = await WpStoreNoticeRepository(wp(store)).fetch();
      expect(
        notice,
        const StoreNotice(enabled: true, text: 'Orders ship Monday.'),
      );
      expect(
        store.requests.single.url.toString(),
        'https://shop.example.com/wp-json/wp/v2/settings',
      );
    });

    test('says so when the site has not registered the options', () async {
      final store = FakeStore({
        'GET /wp-json/wp/v2/settings': {'title': 'Profound Aminos'},
      });
      expect(
        () => WpStoreNoticeRepository(wp(store)).fetch(),
        throwsA(isA<StoreNoticeUnavailable>()),
      );
    });

    test('save posts text and switch together and trusts the reply', () async {
      final store = FakeStore({
        'POST /wp-json/wp/v2/settings': {
          'woocommerce_demo_store': 'yes',
          'woocommerce_demo_store_notice': 'Closed Friday',
        },
      });
      final saved = await WpStoreNoticeRepository(
        wp(store),
      ).save(const StoreNotice(enabled: true, text: ' Closed Friday '));
      expect(jsonDecode(store.requests.single.body), {
        'woocommerce_demo_store_notice': 'Closed Friday',
        'woocommerce_demo_store': 'yes',
      });
      expect(saved, const StoreNotice(enabled: true, text: 'Closed Friday'));
    });
  });
}
