import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../audit/data/audit_log.dart';
import '../../audit/domain/audit_entry.dart';

import '../data/mention_notifier.dart';
import '../data/ticket_repository.dart';
import '../../../core/utils/html_text.dart';
import '../domain/mention.dart';
import '../domain/ticket.dart';
import '../domain/ticket_status.dart';
import 'support_failure.dart';

// ---------------------------------------------------------------------------
// Events
// ---------------------------------------------------------------------------

sealed class ConversationEvent extends Equatable {
  const ConversationEvent();

  @override
  List<Object?> get props => const [];
}

/// Load the conversation. [initial] is the copy the inbox already holds, so
/// the screen paints at once and the fetch only brings it up to date.
class ConversationOpened extends ConversationEvent {
  const ConversationOpened(this.ticketId, {this.initial});

  final String ticketId;
  final Ticket? initial;

  @override
  List<Object?> get props => [ticketId, initial];
}

class ConversationRefreshed extends ConversationEvent {
  const ConversationRefreshed();
}

class ConversationReplySent extends ConversationEvent {
  const ConversationReplySent({
    required this.body,
    required this.authorId,
    this.privateNote = false,
  });

  final String body;
  final String authorId;
  final bool privateNote;

  @override
  List<Object?> get props => [body, authorId, privateNote];
}

/// Try a failed outbox message again.
class ConversationOutboxRetried extends ConversationEvent {
  const ConversationOutboxRetried(this.localId);

  final String localId;

  @override
  List<Object?> get props => [localId];
}

class ConversationOutboxDiscarded extends ConversationEvent {
  const ConversationOutboxDiscarded(this.localId);

  final String localId;

  @override
  List<Object?> get props => [localId];
}

class ConversationStatusChanged extends ConversationEvent {
  const ConversationStatusChanged(this.status);

  final TicketStatus status;

  @override
  List<Object?> get props => [status];
}

class ConversationAssigneeChanged extends ConversationEvent {
  const ConversationAssigneeChanged(this.assigneeId, {this.assigneeName});

  /// Agent or team id; null unassigns.
  final String? assigneeId;

  /// The name shown for [assigneeId], for the activity log.
  final String? assigneeName;

  @override
  List<Object?> get props => [assigneeId, assigneeName];
}

class ConversationTagsChanged extends ConversationEvent {
  const ConversationTagsChanged({
    this.added = const [],
    this.removed = const [],
  });

  final List<String> added;
  final List<String> removed;

  @override
  List<Object?> get props => [added, removed];
}

// ---------------------------------------------------------------------------
// State
// ---------------------------------------------------------------------------

enum ConversationStatus { loading, ready, failure }

/// Which write is in flight, so the control that started it can show it.
enum ConversationAction { none, status, assignee, tags }

/// A reply the user has sent that Richpanel hasn't confirmed yet. Drawn as a
/// bubble immediately; replaced by the real message when the re-fetch lands,
/// or marked failed with a retry.
class OutboxMessage extends Equatable {
  const OutboxMessage({
    required this.localId,
    required this.body,
    required this.authorId,
    required this.privateNote,
    required this.createdAt,
    this.error,
  });

  final String localId;
  final String body;
  final String authorId;
  final bool privateNote;
  final DateTime createdAt;

  /// Set once sending failed.
  final String? error;

  bool get isFailed => error != null;

  OutboxMessage copyWith({Object? error = _unset}) => OutboxMessage(
    localId: localId,
    body: body,
    authorId: authorId,
    privateNote: privateNote,
    createdAt: createdAt,
    error: identical(error, _unset) ? this.error : error as String?,
  );

  static const Object _unset = Object();

  @override
  List<Object?> get props => [
    localId,
    body,
    authorId,
    privateNote,
    createdAt,
    error,
  ];
}

class ConversationState extends Equatable {
  const ConversationState({
    required this.ticketId,
    this.ticket,
    this.status = ConversationStatus.loading,
    this.failure,
    this.action = ConversationAction.none,
    this.outbox = const [],
    this.actionError,
    this.actionErrorSeq = 0,
  });

  final String ticketId;
  final Ticket? ticket;
  final ConversationStatus status;

  /// Why the load failed, when it did.
  final SupportFailure? failure;

  final ConversationAction action;
  final List<OutboxMessage> outbox;

  /// The last write that failed, as a sentence. [actionErrorSeq] increments
  /// with every new one so a listener fires even when the text repeats.
  final String? actionError;
  final int actionErrorSeq;

  bool get isBusy => action != ConversationAction.none;
  bool get hasPendingSends => outbox.any((m) => !m.isFailed);

  static const Object _unset = Object();

  ConversationState copyWith({
    Ticket? ticket,
    ConversationStatus? status,
    Object? failure = _unset,
    ConversationAction? action,
    List<OutboxMessage>? outbox,
    Object? actionError = _unset,
    int? actionErrorSeq,
  }) {
    return ConversationState(
      ticketId: ticketId,
      ticket: ticket ?? this.ticket,
      status: status ?? this.status,
      failure:
          identical(failure, _unset)
              ? this.failure
              : failure as SupportFailure?,
      action: action ?? this.action,
      outbox: outbox ?? this.outbox,
      actionError:
          identical(actionError, _unset)
              ? this.actionError
              : actionError as String?,
      actionErrorSeq: actionErrorSeq ?? this.actionErrorSeq,
    );
  }

  @override
  List<Object?> get props => [
    ticketId,
    ticket,
    status,
    failure,
    action,
    outbox,
    actionError,
    actionErrorSeq,
  ];
}

// ---------------------------------------------------------------------------
// Bloc
// ---------------------------------------------------------------------------

/// One conversation: its messages and every change the admin can make to it.
///
/// Writes are optimistic — the pill flips, the assignee changes, the bubble
/// appears — and then replaced by what the server says once the re-fetch
/// lands. On failure the previous state comes back and [ConversationState.actionError]
/// says why. [onTicketChanged] tells whoever opened the screen (the inbox)
/// about each confirmed change so it can patch its own copy.
class ConversationBloc extends Bloc<ConversationEvent, ConversationState> {
  ConversationBloc(
    this._repository, {
    required String ticketId,
    this.onTicketChanged,
    AuditLog? audit,
    MentionNotifier? mentions,
  }) : _audit = audit ?? MemoryAuditLog(),
       _mentions = mentions ?? const NoopMentionNotifier(),
       super(ConversationState(ticketId: ticketId)) {
    on<ConversationOpened>(_onOpened);
    on<ConversationRefreshed>(_onRefreshed);
    on<ConversationReplySent>(_onReplySent);
    on<ConversationOutboxRetried>(_onOutboxRetried);
    on<ConversationOutboxDiscarded>(_onOutboxDiscarded);
    on<ConversationStatusChanged>(_onStatusChanged);
    on<ConversationAssigneeChanged>(_onAssigneeChanged);
    on<ConversationTagsChanged>(_onTagsChanged);
  }

  final SupportTicketRepository _repository;
  final AuditLog _audit;
  final MentionNotifier _mentions;
  final void Function(Ticket ticket)? onTicketChanged;

  int _outboxSeq = 0;

  /// "ticket #123", or the id when Richpanel gave it no number.
  String _name(Ticket t) =>
      t.displayNumber.isEmpty ? 'ticket ${t.id}' : 'ticket ${t.displayNumber}';

  AuditEvent _event(
    Ticket t,
    String action,
    String summary, [
    Map<String, Object?> details = const {},
  ]) => AuditEvent.ticket(
    action: action,
    id: t.id,
    display: _name(t),
    customer: t.customerName,
    summary: summary,
    details: details,
  );

  Future<void> _onOpened(
    ConversationOpened event,
    Emitter<ConversationState> emit,
  ) async {
    if (event.initial != null) {
      emit(
        state.copyWith(ticket: event.initial, status: ConversationStatus.ready),
      );
    }
    await _load(emit);
  }

  Future<void> _onRefreshed(
    ConversationRefreshed event,
    Emitter<ConversationState> emit,
  ) => _load(emit);

  Future<void> _load(Emitter<ConversationState> emit) async {
    if (state.ticket == null) {
      emit(state.copyWith(status: ConversationStatus.loading, failure: null));
    }
    try {
      final ticket = await _repository.fetchTicket(state.ticketId);
      _publish(ticket);
      emit(
        state.copyWith(
          ticket: ticket,
          status: ConversationStatus.ready,
          failure: null,
        ),
      );
    } catch (e) {
      final failure = await SupportFailure.from(e);
      if (state.ticket != null) {
        // Keep showing what we have; say the refresh failed.
        emit(_withError(state, failure.message));
      } else {
        emit(
          state.copyWith(status: ConversationStatus.failure, failure: failure),
        );
      }
    }
  }

  Future<void> _onReplySent(
    ConversationReplySent event,
    Emitter<ConversationState> emit,
  ) async {
    final body = event.body.trim();
    if (body.isEmpty) return;
    final message = OutboxMessage(
      localId: 'outbox-${++_outboxSeq}',
      body: body,
      authorId: event.authorId,
      privateNote: event.privateNote,
      createdAt: DateTime.now(),
    );
    emit(state.copyWith(outbox: [...state.outbox, message]));
    await _send(message, emit);
  }

  Future<void> _onOutboxRetried(
    ConversationOutboxRetried event,
    Emitter<ConversationState> emit,
  ) async {
    final index = state.outbox.indexWhere((m) => m.localId == event.localId);
    if (index < 0) return;
    final retried = state.outbox[index].copyWith(error: null);
    final outbox = List<OutboxMessage>.of(state.outbox)..[index] = retried;
    emit(state.copyWith(outbox: outbox));
    await _send(retried, emit);
  }

  void _onOutboxDiscarded(
    ConversationOutboxDiscarded event,
    Emitter<ConversationState> emit,
  ) {
    emit(
      state.copyWith(
        outbox: state.outbox.where((m) => m.localId != event.localId).toList(),
      ),
    );
  }

  Future<void> _send(
    OutboxMessage message,
    Emitter<ConversationState> emit,
  ) async {
    try {
      final ticket = await _repository.sendReply(
        state.ticketId,
        body: message.body,
        authorId: message.authorId,
        privateNote: message.privateNote,
      );
      _publish(ticket);
      if (message.privateNote) {
        final mentions = MentionMarkup.parse(message.body);
        if (mentions.isNotEmpty) {
          // The note is in Richpanel; the tagged teammates hear about it
          // through the app's own push. It never fails the send.
          unawaited(
            _mentions.notify(
              ticket: ticket,
              mentions: mentions,
              excerpt: auditExcerpt(htmlToPlainText(message.body)),
            ),
          );
        }
      }
      _audit.record(
        _event(
          ticket,
          message.privateNote ? 'note' : 'reply',
          message.privateNote
              ? 'Added a private note on ${_name(ticket)}'
              : 'Replied to ${ticket.customerName} on ${_name(ticket)}',
          {
            'text': auditExcerpt(htmlToPlainText(message.body)),
            'authorId': message.authorId,
            if (message.privateNote)
              'mentions': [
                for (final m in MentionMarkup.parse(message.body)) m.name,
              ],
          },
        ),
      );
      emit(
        state.copyWith(
          ticket: ticket,
          outbox:
              state.outbox.where((m) => m.localId != message.localId).toList(),
        ),
      );
    } catch (e) {
      final failure = await SupportFailure.from(e);
      final outbox =
          state.outbox
              .map(
                (m) =>
                    m.localId == message.localId
                        ? m.copyWith(error: failure.message)
                        : m,
              )
              .toList();
      emit(state.copyWith(outbox: outbox));
    }
  }

  Future<void> _onStatusChanged(
    ConversationStatusChanged event,
    Emitter<ConversationState> emit,
  ) async {
    final before = state.ticket;
    if (before == null || before.status == event.status || state.isBusy) return;
    await _write(
      emit,
      action: ConversationAction.status,
      optimistic: before.copyWith(status: event.status),
      request: () => _repository.setStatus(state.ticketId, event.status),
      revertTo: before,
      audit:
          (t) => _event(
            t,
            'status',
            switch (event.status) {
              TicketStatus.closed => 'Closed ${_name(t)}',
              TicketStatus.snoozed => 'Snoozed ${_name(t)}',
              TicketStatus.open =>
                before.status.isClosed
                    ? 'Reopened ${_name(t)}'
                    : 'Opened ${_name(t)}',
              _ => 'Changed ${_name(t)} to ${event.status.label}',
            },
            {'from': before.status.apiValue, 'to': event.status.apiValue},
          ),
    );
  }

  Future<void> _onAssigneeChanged(
    ConversationAssigneeChanged event,
    Emitter<ConversationState> emit,
  ) async {
    final before = state.ticket;
    if (before == null ||
        before.assigneeId == event.assigneeId ||
        state.isBusy) {
      return;
    }
    await _write(
      emit,
      action: ConversationAction.assignee,
      optimistic: before.copyWith(assigneeId: event.assigneeId),
      request: () => _repository.assign(state.ticketId, event.assigneeId),
      revertTo: before,
      audit:
          (t) => _event(
            t,
            'assignee',
            event.assigneeId == null
                ? 'Unassigned ${_name(t)}'
                : 'Assigned ${_name(t)} to ${event.assigneeName ?? 'someone'}',
            {'from': before.assigneeId, 'to': event.assigneeId},
          ),
    );
  }

  Future<void> _onTagsChanged(
    ConversationTagsChanged event,
    Emitter<ConversationState> emit,
  ) async {
    final before = state.ticket;
    if (before == null || state.isBusy) return;
    final added = event.added.where((t) => !before.tagIds.contains(t)).toList();
    final removed =
        event.removed.where((t) => before.tagIds.contains(t)).toList();
    if (added.isEmpty && removed.isEmpty) return;

    final tags = [
      ...before.tagIds.where((t) => !removed.contains(t)),
      ...added,
    ];
    await _write(
      emit,
      action: ConversationAction.tags,
      optimistic: before.copyWith(tagIds: tags),
      request: () async {
        Ticket latest = before;
        if (removed.isNotEmpty) {
          latest = await _repository.removeTags(state.ticketId, removed);
        }
        if (added.isNotEmpty) {
          latest = await _repository.addTags(state.ticketId, added);
        }
        return latest;
      },
      revertTo: before,
      audit:
          (t) => _event(t, 'tags', 'Changed the tags on ${_name(t)}', {
            'added': added,
            'removed': removed,
          }),
    );
  }

  Future<void> _write(
    Emitter<ConversationState> emit, {
    required ConversationAction action,
    required Ticket optimistic,
    required Future<Ticket> Function() request,
    required Ticket revertTo,
    AuditEvent Function(Ticket ticket)? audit,
  }) async {
    emit(state.copyWith(ticket: optimistic, action: action));
    try {
      final ticket = await request();
      _publish(ticket);
      if (audit != null) _audit.record(audit(ticket));
      emit(state.copyWith(ticket: ticket, action: ConversationAction.none));
    } catch (e) {
      final failure = await SupportFailure.from(e);
      emit(
        _withError(
          state.copyWith(ticket: revertTo, action: ConversationAction.none),
          failure.message,
        ),
      );
    }
  }

  ConversationState _withError(ConversationState s, String message) =>
      s.copyWith(actionError: message, actionErrorSeq: s.actionErrorSeq + 1);

  void _publish(Ticket ticket) => onTicketChanged?.call(ticket);
}
