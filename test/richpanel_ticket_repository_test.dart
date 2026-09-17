import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:woo_management_app/features/support/data/richpanel_api_client.dart';
import 'package:woo_management_app/features/support/data/ticket_repository.dart';
import 'package:woo_management_app/features/support/domain/ticket_status.dart';

Map<String, dynamic> ticketJson(
  String id, {
  String status = 'OPEN',
  bool trashed = false,
}) => {
  'id': id,
  'status': status,
  'subject': 'Subject $id',
  'conversation_no': 7000,
  'assignee_id': 'unassigned',
  'is_trashed': trashed,
  'comments': [],
  'customer_profile': {'name': 'Jo'},
  'via': {'channel': 'email'},
};

/// A client that records every request and answers from [responses], which
/// maps "METHOD path" (path decoded, so awkward ids read naturally) to a JSON
/// body.
class RecordingClient {
  final List<http.Request> requests = [];
  final Map<String, Object> responses;
  final Map<String, int> statusCodes;

  RecordingClient(this.responses, {this.statusCodes = const {}});

  MockClient get client => MockClient((request) async {
    requests.add(request);
    final key = '${request.method} /${request.url.pathSegments.join('/')}';
    final body = responses[key];
    final code = statusCodes[key] ?? (body == null ? 404 : 200);
    return http.Response(
      body == null ? '' : jsonEncode(body),
      code,
      headers: {'content-type': 'application/json'},
    );
  });
}

RichpanelTicketRepository repoWith(RecordingClient rec) =>
    RichpanelTicketRepository(
      RichpanelApiClient(
        keyProvider: () async => 'test-key',
        client: rec.client,
      ),
    );

void main() {
  group('fetchPage', () {
    test(
      'asks for newest-first with the status and cursor, and parses the page',
      () async {
        final rec = RecordingClient({
          'GET /v1/tickets/list': {
            'data': [
              ticketJson('a'),
              ticketJson('b', trashed: true),
              ticketJson('c'),
            ],
            'next_cursor': 'cursor-2',
            'previous_cursor': '',
          },
        });
        final page = await repoWith(rec).fetchPage(
          status: TicketStatus.snoozed,
          cursor: 'cursor-1',
          perPage: 20,
        );

        final q = rec.requests.single.url.queryParameters;
        expect(q['order'], 'desc');
        expect(q['status'], 'SNOOZED');
        expect(q['cursor'], 'cursor-1');
        expect(q['per_page'], '20');
        expect(rec.requests.single.headers['x-richpanel-key'], 'test-key');

        expect(page.tickets.map((t) => t.id), ['a', 'c']); // trashed skipped
        expect(page.nextCursor, 'cursor-2');
        expect(page.hasMore, isTrue);
      },
    );

    test(
      'omits the status for "all" and treats an empty cursor as the end',
      () async {
        final rec = RecordingClient({
          'GET /v1/tickets/list': {'data': [], 'next_cursor': ''},
        });
        final page = await repoWith(rec).fetchPage();
        expect(
          rec.requests.single.url.queryParameters.containsKey('status'),
          isFalse,
        );
        expect(page.hasMore, isFalse);
      },
    );

    test('never asks for more than Richpanel allows', () async {
      final rec = RecordingClient({
        'GET /v1/tickets/list': {'data': []},
      });
      await repoWith(rec).fetchPage(perPage: 500);
      expect(rec.requests.single.url.queryParameters['per_page'], '100');
    });
  });

  group('fetchTicket', () {
    test('unwraps the "ticket" envelope and escapes awkward ids', () async {
      const id = '<MW5PR08MB8@example.com>';
      final rec = RecordingClient({
        'GET /v1/tickets/$id': {'ticket': ticketJson(id)},
      });
      final t = await repoWith(rec).fetchTicket(id);
      expect(t.id, id);
      // The raw request line must carry the escaped form.
      expect(
        rec.requests.single.url.toString(),
        contains('%3CMW5PR08MB8%40example.com%3E'),
      );
    });

    test('a bare number is looked up by conversation number', () async {
      final rec = RecordingClient({
        'GET /v1/tickets/number/7757': {'ticket': ticketJson('uuid-7757')},
      });
      final t = await repoWith(rec).fetchTicket('7757');
      expect(t.id, 'uuid-7757');
      expect(rec.requests.single.url.path, '/v1/tickets/number/7757');
    });

    test('a 404 surfaces as notFound', () async {
      final rec = RecordingClient({});
      expect(
        () => repoWith(rec).fetchTicket('missing'),
        throwsA(
          isA<RichpanelException>().having(
            (e) => e.kind,
            'kind',
            RichpanelErrorKind.notFound,
          ),
        ),
      );
    });
  });

  group('writes', () {
    test(
      'a reply is a PUT with the documented comment, then a re-fetch',
      () async {
        final rec = RecordingClient({
          'PUT /v1/tickets/t1': {},
          'GET /v1/tickets/t1': {'ticket': ticketJson('t1')},
        });
        final t = await repoWith(
          rec,
        ).sendReply('t1', body: 'Hello there', authorId: 'agent-1');
        expect(t.id, 't1');
        expect(rec.requests.map((r) => r.method), ['PUT', 'GET']);
        final body =
            jsonDecode(rec.requests.first.body) as Map<String, dynamic>;
        expect(body, {
          'ticket': {
            'id': 't1',
            'comment': {
              'body': 'Hello there',
              'sender_type': 'operator',
              'public': true,
              'author_id': 'agent-1',
            },
          },
        });
      },
    );

    test('a private note is the same comment with public=false', () async {
      final rec = RecordingClient({
        'PUT /v1/tickets/t1': {},
        'GET /v1/tickets/t1': {'ticket': ticketJson('t1')},
      });
      await repoWith(
        rec,
      ).sendReply('t1', body: 'n', authorId: 'a', privateNote: true);
      final body = jsonDecode(rec.requests.first.body) as Map<String, dynamic>;
      expect((body['ticket'] as Map)['comment']['public'], isFalse);
    });

    test('status and assignment send only the changed field', () async {
      final rec = RecordingClient({
        'PUT /v1/tickets/t1': {},
        'GET /v1/tickets/t1': {'ticket': ticketJson('t1', status: 'CLOSED')},
      });
      final repo = repoWith(rec);
      final closed = await repo.setStatus('t1', TicketStatus.closed);
      expect(closed.status, TicketStatus.closed);
      expect(jsonDecode(rec.requests[0].body), {
        'ticket': {'id': 't1', 'status': 'CLOSED'},
      });

      await repo.assign('t1', 'agent-9');
      expect(jsonDecode(rec.requests[2].body), {
        'ticket': {'id': 't1', 'assignee_id': 'agent-9'},
      });

      await repo.assign('t1', null);
      expect(jsonDecode(rec.requests[4].body), {
        'ticket': {'id': 't1', 'assignee_id': 'unassigned'},
      });
    });

    test('unknown status can never be written', () async {
      final rec = RecordingClient({});
      expect(
        () => repoWith(rec).setStatus('t1', TicketStatus.unknown),
        throwsStateError,
      );
      expect(rec.requests, isEmpty);
    });

    test(
      'tags use the dedicated add/remove endpoints and skip empty lists',
      () async {
        final rec = RecordingClient({
          'PUT /v1/tickets/t1/add-tags': {},
          'PUT /v1/tickets/t1/remove-tags': {},
          'GET /v1/tickets/t1': {'ticket': ticketJson('t1')},
        });
        final repo = repoWith(rec);
        await repo.addTags('t1', ['x', 'y']);
        expect(rec.requests[0].url.path, '/v1/tickets/t1/add-tags');
        expect(jsonDecode(rec.requests[0].body), {
          'tag_ids': ['x', 'y'],
        });

        await repo.removeTags('t1', ['x']);
        expect(rec.requests[2].url.path, '/v1/tickets/t1/remove-tags');

        await repo.addTags('t1', []);
        expect(rec.requests.length, 5); // only the re-fetch
        expect(rec.requests.last.method, 'GET');
      },
    );
  });

  group('fetchOverview', () {
    test(
      'counts open and snoozed without message bodies and reads the metrics',
      () async {
        var listCalls = 0;
        final client = MockClient((request) async {
          if (request.url.path == '/v1/tickets/list') {
            listCalls++;
            final status = request.url.queryParameters['status'];
            expect(request.url.queryParameters['include_messages'], 'false');
            expect(request.url.queryParameters['per_page'], '100');
            final n = status == 'OPEN' ? 2 : 10;
            return http.Response(
              jsonEncode({
                'data': [
                  for (var i = 0; i < n; i++)
                    ticketJson('$status-$i', status: status!),
                  ticketJson('trashed', status: status!, trashed: true),
                ],
                'next_cursor': '',
              }),
              200,
            );
          }
          if (request.url.path == '/v1/reports/query') {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            expect(body['startDate'], '2026-09-17');
            expect(body['endDate'], '2026-09-17');
            expect(body['timezone'], 'America/Chicago');
            expect(body['metrics'], contains('new_conversations'));
            return http.Response(
              jsonEncode({
                'data': {
                  'aggregations': {
                    'totals': [
                      {'name': 'new_conversations', 'value': 28, 'count': 28},
                      {
                        'name': 'closed_conversations_all',
                        'value': 33,
                        'count': 33,
                      },
                      {'name': 'awaiting_agent_reply', 'value': 1, 'count': 1},
                    ],
                  },
                },
              }),
              200,
            );
          }
          return http.Response('', 404);
        });
        final repo = RichpanelTicketRepository(
          RichpanelApiClient(keyProvider: () async => 'k', client: client),
        );
        final o = await repo.fetchOverview(
          day: DateTime(2026, 9, 17),
          timezone: 'America/Chicago',
        );
        expect(listCalls, 2);
        expect(o.open, 2);
        expect(o.snoozed, 10);
        expect(o.backlog, 12);
        expect(o.newToday, 28);
        expect(o.closedToday, 33);
        expect(o.awaitingReply, 1);
      },
    );

    test('follows the cursor when a status spans more than one page', () async {
      var page = 0;
      final client = MockClient((request) async {
        if (request.url.path == '/v1/reports/query') {
          return http.Response(
            jsonEncode({
              'data': {
                'aggregations': {'totals': []},
              },
            }),
            200,
          );
        }
        final status = request.url.queryParameters['status']!;
        if (status == 'SNOOZED') {
          return http.Response(
            jsonEncode({'data': [], 'next_cursor': ''}),
            200,
          );
        }
        page++;
        final more = request.url.queryParameters['cursor'] == null;
        return http.Response(
          jsonEncode({
            'data': [for (var i = 0; i < 3; i++) ticketJson('p$page-$i')],
            'next_cursor': more ? 'next' : '',
          }),
          200,
        );
      });
      final repo = RichpanelTicketRepository(
        RichpanelApiClient(keyProvider: () async => 'k', client: client),
      );
      final o = await repo.fetchOverview(
        day: DateTime(2026, 9, 17),
        timezone: 'UTC',
      );
      expect(o.open, 6);
      expect(o.newToday, 0);
    });
  });

  group('errors', () {
    test(
      '401 and 403 are told apart, since only one is fixable in Settings',
      () async {
        final rec = RecordingClient(
          {'GET /v1/tickets/list': {}},
          statusCodes: {'GET /v1/tickets/list': 401},
        );
        await expectLater(
          repoWith(rec).fetchPage(),
          throwsA(
            isA<RichpanelException>().having(
              (e) => e.kind,
              'kind',
              RichpanelErrorKind.unauthorized,
            ),
          ),
        );

        final forbidden = RecordingClient(
          {'GET /v1/tickets/list': {}},
          statusCodes: {'GET /v1/tickets/list': 403},
        );
        await expectLater(
          repoWith(forbidden).fetchPage(),
          throwsA(
            isA<RichpanelException>().having(
              (e) => e.kind,
              'kind',
              RichpanelErrorKind.forbidden,
            ),
          ),
        );
      },
    );

    test('a missing key is reported before any request is made', () async {
      final rec = RecordingClient({
        'GET /v1/tickets/list': {'data': []},
      });
      final repo = RichpanelTicketRepository(
        RichpanelApiClient(keyProvider: () async => null, client: rec.client),
      );
      await expectLater(
        repo.fetchPage(),
        throwsA(
          isA<RichpanelException>().having(
            (e) => e.kind,
            'kind',
            RichpanelErrorKind.noCredentials,
          ),
        ),
      );
      expect(rec.requests, isEmpty);
    });
  });
}
