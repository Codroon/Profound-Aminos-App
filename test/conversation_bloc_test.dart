import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:woo_management_app/features/support/bloc/conversation_bloc.dart';
import 'package:woo_management_app/features/support/data/richpanel_api_client.dart';
import 'package:woo_management_app/features/support/data/ticket_repository.dart';
import 'package:woo_management_app/features/support/domain/support_overview.dart';
import 'package:woo_management_app/features/support/domain/ticket.dart';
import 'package:woo_management_app/features/support/domain/ticket_status.dart';

Ticket base({
  TicketStatus status = TicketStatus.open,
  String? assigneeId = 'agent-1',
  List<String> tags = const ['t1'],
  List<TicketMessage> messages = const [],
}) => Ticket(
  id: 'x',
  subject: 's',
  status: status,
  rawStatus: status.apiValue,
  assigneeId: assigneeId,
  tagIds: tags,
  messages: messages,
);

/// A server whose ticket state the test can inspect, with a switch to make
/// the next write fail.
class FakeRepo implements SupportTicketRepository {
  Ticket server = base();
  Object? failNextWith;
  final List<String> log = [];

  /// When set, writes wait on it — for tests about a write that is in flight.
  Completer<void>? gate;

  Future<Ticket> _write(String what, Ticket Function() apply) async {
    log.add(what);
    if (gate != null) await gate!.future;
    final fail = failNextWith;
    if (fail != null) {
      failNextWith = null;
      throw fail;
    }
    server = apply();
    return server;
  }

  @override
  Future<Ticket> fetchTicket(String id) async {
    log.add('fetch');
    final fail = failNextWith;
    if (fail != null) {
      failNextWith = null;
      throw fail;
    }
    return server;
  }

  @override
  Future<Ticket> sendReply(
    String id, {
    required String body,
    required String authorId,
    bool privateNote = false,
  }) => _write(
    'reply:$body',
    () => server.copyWith(
      messages: [
        ...server.messages,
        TicketMessage(
          id: 'm${server.messages.length + 1}',
          kind: privateNote ? MessageKind.note : MessageKind.agent,
          text: body,
          authorId: authorId,
          createdAt: DateTime(2026, 9, 17),
        ),
      ],
    ),
  );

  @override
  Future<Ticket> setStatus(String id, TicketStatus status) => _write(
    'status:${status.apiValue}',
    () => server.copyWith(status: status),
  );

  @override
  Future<Ticket> assign(String id, String? assigneeId) => _write(
    'assign:$assigneeId',
    () => server.copyWith(assigneeId: assigneeId),
  );

  @override
  Future<Ticket> addTags(String id, List<String> tagIds) => _write(
    'add:${tagIds.join(',')}',
    () => server.copyWith(tagIds: [...server.tagIds, ...tagIds]),
  );

  @override
  Future<Ticket> removeTags(String id, List<String> tagIds) => _write(
    'remove:${tagIds.join(',')}',
    () => server.copyWith(
      tagIds: server.tagIds.where((t) => !tagIds.contains(t)).toList(),
    ),
  );

  @override
  Future<TicketPage> fetchPage({
    TicketStatus? status,
    String? cursor,
    int perPage = 20,
  }) => throw UnimplementedError();
  @override
  Future<SupportOverview> fetchOverview({
    required DateTime day,
    required String timezone,
  }) => throw UnimplementedError();
}

void main() {
  late FakeRepo repo;
  late List<Ticket> published;
  late ConversationBloc bloc;

  setUp(() {
    repo = FakeRepo();
    published = [];
    bloc = ConversationBloc(
      repo,
      ticketId: 'x',
      onTicketChanged: published.add,
    );
  });

  tearDown(() => bloc.close());

  test(
    'opening with the inbox copy paints at once, then syncs from the server',
    () async {
      final stale = base(status: TicketStatus.snoozed);
      bloc.add(ConversationOpened('x', initial: stale));
      // Before the fetch resolves the stale copy is already ready to draw.
      expect(bloc.state.status, ConversationStatus.loading);
      await pumpEventQueue();
      expect(bloc.state.status, ConversationStatus.ready);
      expect(bloc.state.ticket, repo.server);
      expect(published, [repo.server]);
    },
  );

  test(
    'opening cold shows loading, then the ticket — or the failure',
    () async {
      bloc.add(const ConversationOpened('x'));
      await pumpEventQueue();
      expect(bloc.state.status, ConversationStatus.ready);

      final cold = ConversationBloc(repo, ticketId: 'x');
      repo.failNextWith = const RichpanelException(
        RichpanelErrorKind.notFound,
        'gone',
      );
      cold.add(const ConversationOpened('x'));
      await pumpEventQueue();
      expect(cold.state.status, ConversationStatus.failure);
      expect(cold.state.failure, isNotNull);
      await cold.close();
    },
  );

  group('replies', () {
    test(
      'appear in the outbox immediately and are replaced by the server copy',
      () async {
        bloc.add(const ConversationOpened('x', initial: null));
        await pumpEventQueue();

        bloc.add(
          const ConversationReplySent(body: '  Hello  ', authorId: 'agent-1'),
        );
        final pending = await bloc.stream.firstWhere(
          (s) => s.outbox.isNotEmpty,
        );
        expect(pending.outbox.single.body, 'Hello');
        expect(pending.hasPendingSends, isTrue);

        await pumpEventQueue();
        expect(bloc.state.outbox, isEmpty);
        expect(bloc.state.ticket!.messages.single.text, 'Hello');
        expect(repo.log.last, 'reply:Hello');
        expect(published.last, repo.server);
      },
    );

    test(
      'a failed send stays in the outbox with its reason, can be retried or discarded',
      () async {
        bloc.add(const ConversationOpened('x'));
        await pumpEventQueue();

        repo.failNextWith = const RichpanelException(
          RichpanelErrorKind.server,
          'down',
        );
        bloc.add(
          const ConversationReplySent(
            body: 'Hi',
            authorId: 'a',
            privateNote: true,
          ),
        );
        await pumpEventQueue();
        expect(bloc.state.outbox.single.isFailed, isTrue);
        expect(bloc.state.outbox.single.error, isNotEmpty);
        expect(bloc.state.ticket!.messages, isEmpty);

        final localId = bloc.state.outbox.single.localId;
        bloc.add(ConversationOutboxRetried(localId));
        await pumpEventQueue();
        expect(bloc.state.outbox, isEmpty);
        expect(bloc.state.ticket!.messages.single.kind, MessageKind.note);

        repo.failNextWith = const RichpanelException(
          RichpanelErrorKind.server,
          'down',
        );
        bloc.add(const ConversationReplySent(body: 'Again', authorId: 'a'));
        await pumpEventQueue();
        bloc.add(ConversationOutboxDiscarded(bloc.state.outbox.single.localId));
        await pumpEventQueue();
        expect(bloc.state.outbox, isEmpty);
      },
    );

    test('blank replies are ignored', () async {
      bloc.add(const ConversationOpened('x'));
      await pumpEventQueue();
      bloc.add(const ConversationReplySent(body: '   ', authorId: 'a'));
      await pumpEventQueue();
      expect(bloc.state.outbox, isEmpty);
      expect(repo.log.where((l) => l.startsWith('reply')), isEmpty);
    });
  });

  group('status, assignee and tags', () {
    setUp(() async {
      bloc.add(const ConversationOpened('x'));
      await pumpEventQueue();
    });

    test(
      'status flips optimistically, then settles on the server answer',
      () async {
        bloc.add(const ConversationStatusChanged(TicketStatus.closed));
        final optimistic = await bloc.stream.first;
        expect(optimistic.ticket!.status, TicketStatus.closed);
        expect(optimistic.action, ConversationAction.status);

        await pumpEventQueue();
        expect(bloc.state.action, ConversationAction.none);
        expect(bloc.state.ticket!.status, TicketStatus.closed);
        expect(repo.log, contains('status:CLOSED'));
        expect(published.last.status, TicketStatus.closed);
      },
    );

    test('a failed write reverts and says why, once per failure', () async {
      repo.failNextWith = const RichpanelException(
        RichpanelErrorKind.forbidden,
        'no',
      );
      bloc.add(const ConversationStatusChanged(TicketStatus.closed));
      await pumpEventQueue();
      expect(bloc.state.ticket!.status, TicketStatus.open);
      expect(bloc.state.action, ConversationAction.none);
      expect(bloc.state.actionError, isNotNull);
      expect(bloc.state.actionErrorSeq, 1);

      repo.failNextWith = const RichpanelException(
        RichpanelErrorKind.forbidden,
        'no',
      );
      bloc.add(const ConversationAssigneeChanged(null));
      await pumpEventQueue();
      expect(bloc.state.ticket!.assigneeId, 'agent-1');
      expect(bloc.state.actionErrorSeq, 2);
    });

    test('unassigning sends null and the same status is a no-op', () async {
      bloc.add(const ConversationStatusChanged(TicketStatus.open));
      await pumpEventQueue();
      expect(repo.log.where((l) => l.startsWith('status')), isEmpty);

      bloc.add(const ConversationAssigneeChanged(null));
      await pumpEventQueue();
      expect(bloc.state.ticket!.isUnassigned, isTrue);
      expect(repo.log, contains('assign:null'));
    });

    test(
      'tags are diffed against the ticket: removals first, then additions',
      () async {
        bloc.add(
          const ConversationTagsChanged(
            added: ['t2', 't1'],
            removed: ['t1', 'missing'],
          ),
        );
        await pumpEventQueue();
        expect(
          repo.log.where((l) => l.startsWith('remove') || l.startsWith('add')),
          ['remove:t1', 'add:t2'],
        );
        expect(bloc.state.ticket!.tagIds, ['t2']);

        repo.log.clear();
        bloc.add(const ConversationTagsChanged(added: ['t2']));
        await pumpEventQueue();
        expect(repo.log, isEmpty);
      },
    );

    test('a second write while one is in flight is ignored', () async {
      repo.gate = Completer<void>();
      bloc.add(const ConversationStatusChanged(TicketStatus.closed));
      await pumpEventQueue();
      expect(bloc.state.action, ConversationAction.status);

      bloc.add(const ConversationStatusChanged(TicketStatus.snoozed));
      await pumpEventQueue();
      repo.gate!.complete();
      await pumpEventQueue();

      expect(repo.log.where((l) => l.startsWith('status')), ['status:CLOSED']);
      expect(bloc.state.ticket!.status, TicketStatus.closed);
      expect(bloc.state.action, ConversationAction.none);
    });
  });
}
