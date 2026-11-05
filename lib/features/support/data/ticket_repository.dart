import '../domain/json_read.dart';
import '../domain/support_overview.dart';
import '../domain/ticket.dart';
import '../domain/ticket_status.dart';
import 'richpanel_api_client.dart';

/// Everything the support screens do with conversations.
///
/// Reads return domain objects; writes return the ticket as the server holds
/// it afterwards. Richpanel answers a successful `PUT` with `{}`, so a write
/// re-fetches rather than guessing at the result — a screen that shows what
/// it *hoped* happened is how an admin ends up replying twice.
abstract class SupportTicketRepository {
  /// One page of the inbox, newest activity first. [status] null means every
  /// status.
  Future<TicketPage> fetchPage({
    TicketStatus? status,
    String? cursor,
    int perPage = 20,
  });

  Future<Ticket> fetchTicket(String id);

  /// A public reply, or a private note when [privateNote] is true. [authorId]
  /// is the agent the message is sent as.
  Future<Ticket> sendReply(
    String id, {
    required String body,
    required String authorId,
    bool privateNote = false,
  });

  Future<Ticket> setStatus(String id, TicketStatus status);

  /// Assign to an agent or team id; null unassigns.
  Future<Ticket> assign(String id, String? assigneeId);

  Future<Ticket> addTags(String id, List<String> tagIds);

  Future<Ticket> removeTags(String id, List<String> tagIds);

  /// Counts for the dashboard card. [day] is the store's current date and
  /// [timezone] an IANA name for it, which is what the reporting API takes.
  Future<SupportOverview> fetchOverview({
    required DateTime day,
    required String timezone,
  });
}

class RichpanelTicketRepository implements SupportTicketRepository {
  RichpanelTicketRepository(this._api);

  final RichpanelApiClient _api;

  /// Richpanel caps `per_page` at 100.
  static const int _maxPerPage = 100;

  /// Counting pages through the inbox 100 at a time; ten pages is a thousand
  /// open tickets, well past anything this store has seen.
  static const int _maxCountPages = 10;

  @override
  Future<TicketPage> fetchPage({
    TicketStatus? status,
    String? cursor,
    int perPage = 20,
  }) async {
    final query = <String, String>{
      'per_page': perPage.clamp(1, _maxPerPage).toString(),
      // Undocumented but honoured: without it the list runs oldest-first,
      // which for this account means page one is the 2025 import.
      'order': 'desc',
      // Without this the comments array silently omits every private note.
      'include_private_notes': 'true',
      if (status != null && status.canBeSet) 'status': status.apiValue,
      if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
    };
    final json = await _api.get('/tickets/list', query: query);
    return TicketPage(
      tickets: _parseTickets(json['data'], path: '/tickets/list'),
      nextCursor: readString(json['next_cursor']),
    );
  }

  @override
  Future<Ticket> fetchTicket(String id) async {
    // A push notification may carry the conversation's number rather than
    // its id — Richpanel's webhook form calls both "Ticket ID". Numbers have
    // their own endpoint.
    final number = int.tryParse(id.trim());
    final path = number != null ? '/tickets/number/$number' : _ticketPath(id);
    // Without this the comments array silently omits every private note.
    final json = await _api.get(path, query: {'include_private_notes': 'true'});
    final raw = readMap(json['ticket']);
    final ticket = raw == null ? null : Ticket.tryParse(raw);
    if (ticket == null) {
      throw RichpanelException(
        RichpanelErrorKind.badResponse,
        'GET /tickets/{id}: expected a ticket under "ticket"',
      );
    }
    return ticket;
  }

  @override
  Future<Ticket> sendReply(
    String id, {
    required String body,
    required String authorId,
    bool privateNote = false,
  }) async {
    await _api.put(
      _ticketPath(id),
      body: {
        'ticket': {
          'id': id,
          'comment': {
            'body': body,
            'sender_type': 'operator',
            'public': !privateNote,
            'author_id': authorId,
          },
        },
      },
    );
    return fetchTicket(id);
  }

  @override
  Future<Ticket> setStatus(String id, TicketStatus status) async {
    // Only the changed field is sent. Whether Richpanel treats an omitted
    // field as "leave alone" is confirmed by the write test against a test
    // ticket; if it resets them, send the full state here instead.
    await _api.put(
      _ticketPath(id),
      body: {
        'ticket': {'id': id, 'status': status.apiValue},
      },
    );
    return fetchTicket(id);
  }

  @override
  Future<Ticket> assign(String id, String? assigneeId) async {
    await _api.put(
      _ticketPath(id),
      body: {
        'ticket': {'id': id, 'assignee_id': assigneeId ?? 'unassigned'},
      },
    );
    return fetchTicket(id);
  }

  @override
  Future<Ticket> addTags(String id, List<String> tagIds) async {
    if (tagIds.isNotEmpty) {
      await _api.put('${_ticketPath(id)}/add-tags', body: {'tag_ids': tagIds});
    }
    return fetchTicket(id);
  }

  @override
  Future<Ticket> removeTags(String id, List<String> tagIds) async {
    if (tagIds.isNotEmpty) {
      await _api.put(
        '${_ticketPath(id)}/remove-tags',
        body: {'tag_ids': tagIds},
      );
    }
    return fetchTicket(id);
  }

  @override
  Future<SupportOverview> fetchOverview({
    required DateTime day,
    required String timezone,
  }) async {
    final results = await Future.wait<Object>([
      _countByStatus(TicketStatus.open),
      _countByStatus(TicketStatus.snoozed),
      _metricsFor(day: day, timezone: timezone),
    ]);
    final metrics = results[2] as Map<String, num>;
    return SupportOverview(
      open: results[0] as int,
      snoozed: results[1] as int,
      newToday: (metrics['new_conversations'] ?? 0).round(),
      closedToday: (metrics['closed_conversations_all'] ?? 0).round(),
      awaitingReply: (metrics['awaiting_agent_reply'] ?? 0).round(),
      fetchedAt: DateTime.now(),
    );
  }

  /// Counts a status by walking the inbox without message bodies — about half
  /// a kilobyte a ticket instead of fifteen.
  Future<int> _countByStatus(TicketStatus status) async {
    var total = 0;
    String? cursor;
    for (var page = 0; page < _maxCountPages; page++) {
      final json = await _api.get(
        '/tickets/list',
        query: {
          'per_page': '$_maxPerPage',
          'status': status.apiValue,
          'include_messages': 'false',
          if (cursor != null) 'cursor': cursor,
        },
      );
      for (final row in readList(json['data'])) {
        final map = readMap(row);
        if (map != null && !readBool(map['is_trashed'])) total++;
      }
      cursor = readString(json['next_cursor']);
      if (cursor == null) break;
    }
    return total;
  }

  Future<Map<String, num>> _metricsFor({
    required DateTime day,
    required String timezone,
  }) async {
    String two(int v) => v.toString().padLeft(2, '0');
    final date = '${day.year}-${two(day.month)}-${two(day.day)}';
    final json = await _api.post(
      '/reports/query',
      body: {
        'startDate': date,
        'endDate': date,
        'metrics': [
          'new_conversations',
          'closed_conversations_all',
          'awaiting_agent_reply',
        ],
        'timezone': timezone,
      },
    );
    final totals = readList(
      readMap(readMap(json['data'])?['aggregations'])?['totals'],
    );
    final out = <String, num>{};
    for (final row in totals) {
      final map = readMap(row);
      final name = readString(map?['name']);
      final value = map?['value'];
      if (name != null && value is num) out[name] = value;
    }
    return out;
  }

  List<Ticket> _parseTickets(dynamic raw, {required String path}) {
    if (raw is! List) {
      throw RichpanelException(
        RichpanelErrorKind.badResponse,
        'GET $path: expected a list under "data", got ${raw.runtimeType}',
      );
    }
    final out = <Ticket>[];
    for (final row in raw) {
      final map = readMap(row);
      if (map == null) continue;
      final ticket = Ticket.tryParse(map);
      // Skip unusable rows rather than failing the page, and hide trashed
      // conversations — Richpanel still returns them.
      if (ticket != null && !ticket.isTrashed) out.add(ticket);
    }
    return out;
  }

  /// Ids are not always UUIDs: imported and email-sourced conversations use
  /// `<...@...>`-style ids that must be escaped to survive a path segment.
  static String _ticketPath(String id) => '/tickets/${Uri.encodeComponent(id)}';
}
