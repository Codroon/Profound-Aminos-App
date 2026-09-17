import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:woo_management_app/features/reviews/data/reviews_repository.dart';
import 'package:woo_management_app/features/reviews/data/store_notice_repository.dart';
import 'package:woo_management_app/features/reviews/data/woo_api_client.dart';
import 'package:woo_management_app/features/reviews/domain/product_review.dart';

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

Map<String, dynamic> review({
  int id = 1,
  String status = 'hold',
  int rating = 5,
  String text = '<p>Great <strong>stuff</strong>.</p>',
}) => {
  'id': id,
  'date_created_gmt': '2026-09-17T14:05:00',
  'product_id': 69,
  'product_name': 'GLP/GIP-Tz',
  'product_permalink': 'https://shop.example.com/product/glp',
  'status': status,
  'reviewer': 'Sarah Kim',
  'reviewer_email': 'sarah@example.com',
  'review': text,
  'rating': rating,
  'verified': true,
  'reviewer_avatar_urls': {'48': 'https://g/48', '96': 'https://g/96'},
};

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

  group('WooReviewsRepository', () {
    test(
      'lists pending reviews newest first with paging from the headers',
      () async {
        final store = FakeStore(
          {
            'GET /wp-json/wc/v3/products/reviews': [
              review(id: 2),
              review(id: 1, rating: 0),
            ],
          },
          headers: {
            'GET /wp-json/wc/v3/products/reviews': {
              'x-wp-total': '7',
              'x-wp-totalpages': '4',
            },
          },
        );
        final page = await WooReviewsRepository(
          apiFor(store),
        ).fetchPage(status: ReviewStatus.hold, perPage: 2);

        final q = store.requests.single.url.queryParameters;
        expect(q['status'], 'hold');
        expect(q['orderby'], 'date');
        expect(q['order'], 'desc');
        expect(q['per_page'], '2');

        expect(page.total, 7);
        expect(page.totalPages, 4);
        expect(page.hasMore, isTrue);
        expect(page.items.map((r) => r.id), [2, 1]);
        final first = page.items.first;
        expect(first.text, 'Great stuff.');
        expect(first.status, ReviewStatus.hold);
        expect(first.productName, 'GLP/GIP-Tz');
        expect(first.initials, 'SK');
        expect(first.avatarUrl, 'https://g/96');
        expect(first.createdAt, DateTime.utc(2026, 9, 17, 14, 5));
        expect(page.items.last.rating, 0);
      },
    );

    test('the unfiltered list hides trashed reviews', () async {
      final store = FakeStore({
        'GET /wp-json/wc/v3/products/reviews': [
          review(id: 3, status: 'approved'),
          review(id: 4, status: 'trash'),
        ],
      });
      final page = await WooReviewsRepository(apiFor(store)).fetchPage();
      expect(page.items.map((r) => r.id), [3]);
      expect(
        page.hasMore,
        isTrue,
      ); // no headers → falls back to "page not empty"
    });

    test(
      'countPending reads the total header from a one-item request',
      () async {
        final store = FakeStore(
          {
            'GET /wp-json/wc/v3/products/reviews': [review()],
          },
          headers: {
            'GET /wp-json/wc/v3/products/reviews': {'x-wp-total': '12'},
          },
        );
        expect(await WooReviewsRepository(apiFor(store)).countPending(), 12);
        expect(store.requests.single.url.queryParameters['per_page'], '1');
      },
    );

    test('approve sends the status and returns the updated review', () async {
      final store = FakeStore({
        'PUT /wp-json/wc/v3/products/reviews/1': review(status: 'approved'),
      });
      final updated = await WooReviewsRepository(
        apiFor(store),
      ).setStatus(1, ReviewStatus.approved);
      expect(jsonDecode(store.requests.single.body), {'status': 'approved'});
      expect(updated.status, ReviewStatus.approved);
    });

    test('delete forces a permanent delete', () async {
      final store = FakeStore({
        'DELETE /wp-json/wc/v3/products/reviews/1': review(status: 'trash'),
      });
      await WooReviewsRepository(apiFor(store)).delete(1);
      expect(store.requests.single.url.queryParameters['force'], 'true');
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
