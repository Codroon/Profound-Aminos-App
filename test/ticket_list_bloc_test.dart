import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:woo_management_app/features/support/bloc/ticket_list_bloc.dart';
import 'package:woo_management_app/features/support/data/richpanel_api_client.dart';
import 'package:woo_management_app/features/support/data/ticket_repository.dart';
import 'package:woo_management_app/features/support/domain/support_overview.dart';
import 'package:woo_management_app/features/support/domain/ticket.dart';
import 'package:woo_management_app/features/support/domain/ticket_status.dart';

Ticket ticket(String id, {TicketStatus status = TicketStatus.open}) => Ticket(
  id: id,
  subject: 'Subject $id',
  status: status,
  rawStatus: status.apiValue,
);

/// Answers each `fetchPage` from a queue per filter, so a test can script
/// pages, failures and slow responses.
class FakeRepo implements SupportTicketRepository {
  final Map<TicketStatus?, List<FutureOr<TicketPage> Function()>> script = {};
  final List<({TicketStatus? status, String? cursor})> calls = [];

  void answer(TicketStatus? status, FutureOr<TicketPage> Function() reply) =>
      script.putIfAbsent(status, () => []).add(reply);

  @override
  Future<TicketPage> fetchPage({
    TicketStatus? status,
    String? cursor,
    int perPage = 20,
  }) async {
    calls.add((status: status, cursor: cursor));
    final queue = script[status];
    if (queue == null || queue.isEmpty) {
      throw StateError('no scripted answer for $status');
    }
    return await queue.removeAt(0)();
  }

  @override
  Future<Ticket> fetchTicket(String id) => throw UnimplementedError();
  @override
  Future<Ticket> sendReply(
    String id, {
    required String body,
    required String authorId,
    bool privateNote = false,
  }) => throw UnimplementedError();
  @override
  Future<Ticket> setStatus(String id, TicketStatus status) =>
      throw UnimplementedError();
  @override
  Future<Ticket> assign(String id, String? assigneeId) =>
      throw UnimplementedError();
  @override
  Future<Ticket> addTags(String id, List<String> tagIds) =>
      throw UnimplementedError();
  @override
  Future<Ticket> removeTags(String id, List<String> tagIds) =>
      throw UnimplementedError();
  @override
  Future<SupportOverview> fetchOverview({
    required DateTime day,
    required String timezone,
  }) => throw UnimplementedError();
}

void main() {
  late FakeRepo repo;
  late TicketListBloc bloc;

  setUp(() {
    repo = FakeRepo();
    bloc = TicketListBloc(repo);
  });

  tearDown(() => bloc.close());

  test(
    'loads the first page for a filter, newest first as the repo gives it',
    () async {
      repo.answer(
        TicketStatus.open,
        () => TicketPage(tickets: [ticket('a'), ticket('b')], nextCursor: 'c2'),
      );
      bloc.add(const TicketListRequested(status: TicketStatus.open));
      await pumpEventQueue();

      expect(bloc.state.status, TicketListStatus.ready);
      expect(bloc.state.filter, TicketStatus.open);
      expect(bloc.state.tickets.map((t) => t.id), ['a', 'b']);
      expect(bloc.state.hasMore, isTrue);
      expect(repo.calls.single.cursor, isNull);
    },
  );

  test(
    'a recently loaded filter comes back from memory without a fetch',
    () async {
      repo.answer(TicketStatus.open, () => TicketPage(tickets: [ticket('a')]));
      repo.answer(
        TicketStatus.snoozed,
        () => TicketPage(tickets: [ticket('s', status: TicketStatus.snoozed)]),
      );
      bloc.add(const TicketListRequested(status: TicketStatus.open));
      await pumpEventQueue();
      bloc.add(const TicketListRequested(status: TicketStatus.snoozed));
      await pumpEventQueue();
      bloc.add(const TicketListRequested(status: TicketStatus.open));
      await pumpEventQueue();

      expect(repo.calls.length, 2);
      expect(bloc.state.filter, TicketStatus.open);
      expect(bloc.state.tickets.single.id, 'a');
    },
  );

  test('refresh keeps the current tickets on screen while it loads', () async {
    repo.answer(TicketStatus.open, () => TicketPage(tickets: [ticket('a')]));
    bloc.add(const TicketListRequested(status: TicketStatus.open));
    await pumpEventQueue();

    final gate = Completer<TicketPage>();
    repo.answer(TicketStatus.open, () => gate.future);
    bloc.add(const TicketListRefreshed());
    await pumpEventQueue();
    expect(bloc.state.status, TicketListStatus.loading);
    expect(bloc.state.isRefreshing, isTrue);
    expect(bloc.state.tickets.single.id, 'a');

    gate.complete(TicketPage(tickets: [ticket('z'), ticket('a')]));
    await pumpEventQueue();
    expect(bloc.state.status, TicketListStatus.ready);
    expect(bloc.state.tickets.map((t) => t.id), ['z', 'a']);
  });

  test(
    'load more appends, skips duplicates, and a failure stops paging quietly',
    () async {
      repo.answer(
        TicketStatus.open,
        () => TicketPage(tickets: [ticket('a'), ticket('b')], nextCursor: 'c2'),
      );
      repo.answer(
        TicketStatus.open,
        () => TicketPage(tickets: [ticket('b'), ticket('c')], nextCursor: 'c3'),
      );
      repo.answer(
        TicketStatus.open,
        () => throw const RichpanelException(RichpanelErrorKind.server, 'boom'),
      );
      bloc.add(const TicketListRequested(status: TicketStatus.open));
      await pumpEventQueue();

      bloc.add(const TicketListMoreRequested());
      await pumpEventQueue();
      expect(repo.calls.last.cursor, 'c2');
      expect(bloc.state.tickets.map((t) => t.id), ['a', 'b', 'c']);
      expect(bloc.state.hasMore, isTrue);

      bloc.add(const TicketListMoreRequested());
      await pumpEventQueue();
      expect(bloc.state.tickets.length, 3);
      expect(bloc.state.hasMore, isFalse);
      expect(bloc.state.status, TicketListStatus.ready);
    },
  );

  test(
    'a failed first load reports why, and keeps stale tickets if it had any',
    () async {
      repo.answer(
        TicketStatus.open,
        () =>
            throw const RichpanelException(
              RichpanelErrorKind.unauthorized,
              'nope',
            ),
      );
      bloc.add(const TicketListRequested(status: TicketStatus.open));
      await pumpEventQueue();
      expect(bloc.state.status, TicketListStatus.failure);
      expect(bloc.state.failure, isNotNull);
      expect(bloc.state.tickets, isEmpty);

      // Now a good load, then a refresh that fails: the good tickets stay.
      repo.answer(TicketStatus.open, () => TicketPage(tickets: [ticket('a')]));
      bloc.add(const TicketListRefreshed());
      await pumpEventQueue();
      repo.answer(
        TicketStatus.open,
        () => throw const RichpanelException(RichpanelErrorKind.server, 'down'),
      );
      bloc.add(const TicketListRefreshed());
      await pumpEventQueue();
      expect(bloc.state.status, TicketListStatus.failure);
      expect(bloc.state.tickets.single.id, 'a');
    },
  );

  test(
    'a changed ticket is patched in place, or dropped when it left the filter',
    () async {
      repo.answer(
        TicketStatus.open,
        () => TicketPage(tickets: [ticket('a'), ticket('b')]),
      );
      repo.answer(null, () => TicketPage(tickets: [ticket('a'), ticket('b')]));
      bloc.add(const TicketListRequested(status: TicketStatus.open));
      await pumpEventQueue();
      bloc.add(const TicketListRequested());
      await pumpEventQueue();

      // Viewing "All": closing 'a' keeps it, now closed.
      bloc.add(
        TicketListTicketChanged(ticket('a', status: TicketStatus.closed)),
      );
      await pumpEventQueue();
      expect(bloc.state.tickets.first.status, TicketStatus.closed);

      // Back on "Open" (from memory): 'a' is gone.
      bloc.add(const TicketListRequested(status: TicketStatus.open));
      await pumpEventQueue();
      expect(bloc.state.tickets.map((t) => t.id), ['b']);
      expect(repo.calls.length, 2);
    },
  );

  test('a slow answer for a filter the user has left is dropped', () async {
    final slow = Completer<TicketPage>();
    repo.answer(TicketStatus.open, () => slow.future);
    repo.answer(
      TicketStatus.closed,
      () => TicketPage(tickets: [ticket('c', status: TicketStatus.closed)]),
    );

    bloc.add(const TicketListRequested(status: TicketStatus.open));
    await pumpEventQueue();
    bloc.add(const TicketListRequested(status: TicketStatus.closed));
    await pumpEventQueue();
    expect(bloc.state.filter, TicketStatus.closed);

    slow.complete(TicketPage(tickets: [ticket('a')]));
    await pumpEventQueue();
    expect(bloc.state.filter, TicketStatus.closed);
    expect(bloc.state.tickets.single.id, 'c');
  });
}
