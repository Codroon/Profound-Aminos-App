import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/di/injection_container.dart';
import '../../../audit/data/audit_log.dart';
import '../../../../core/error/failure_kind.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../widgets/auto_refresh.dart';
import '../../../../widgets/status_view.dart';
import '../../bloc/conversation_bloc.dart';
import '../../data/reply_identity_store.dart';
import '../../data/richpanel_repository.dart';
import '../../data/mention_notifier.dart';
import '../../data/ticket_repository.dart';
import '../../domain/directory.dart';
import '../../domain/ticket.dart';
import '../widgets/assignee_sheet.dart';
import '../widgets/channel_icon.dart';
import '../widgets/initials_avatar.dart';
import '../widgets/message_bubble.dart';
import '../widgets/reply_as_sheet.dart';
import '../widgets/reply_composer.dart';
import '../widgets/customer_orders_strip.dart';
import '../../../../core/auth/staff_identity.dart';
import '../../data/macro_repository.dart';
import '../../domain/macro.dart';
import '../widgets/tag_picker_sheet.dart';
import '../widgets/ticket_status_pill.dart';
import '../widgets/ticket_status_sheet.dart';

/// One conversation, with everything an agent does to it.
///
/// Replaces the previous pair of screens — a "details" form with a hardcoded
/// assignee dropdown and a separate "chat" — with one thread that carries its
/// own controls: status, owner and tags sit above the messages, the reply box
/// below. Nothing here is more than one tap from the message it concerns.
class ConversationPage extends StatefulWidget {
  const ConversationPage({
    super.key,
    required this.ticketId,
    this.initial,
    this.onTicketChanged,
  });

  final String ticketId;

  /// The inbox's copy, so the thread paints before the fetch returns.
  final Ticket? initial;

  /// Called with every confirmed change, so the inbox can patch its row.
  final void Function(Ticket ticket)? onTicketChanged;

  @override
  State<ConversationPage> createState() => _ConversationPageState();
}

class _ConversationPageState extends State<ConversationPage> {
  late final ConversationBloc _bloc;
  late final ReplyIdentityStore _identity;
  final ScrollController _scroll = ScrollController();

  List<Agent> _agents = const [];
  List<Team> _teams = const [];
  List<Tag> _tags = const [];
  Map<String, String> _names = const {};
  late final Future<void> _directoryReady;

  @override
  void initState() {
    super.initState();
    _identity = sl<ReplyIdentityStore>();
    _bloc = ConversationBloc(
      sl<SupportTicketRepository>(),
      ticketId: widget.ticketId,
      onTicketChanged: widget.onTicketChanged,
      audit: sl<AuditLog>(),
      mentions: sl<MentionNotifier>(),
    )..add(ConversationOpened(widget.ticketId, initial: widget.initial));
    _directoryReady = _loadDirectory();
  }

  @override
  void dispose() {
    _scroll.dispose();
    _bloc.close();
    super.dispose();
  }

  Future<void> _loadDirectory() async {
    final directory = sl<SupportDirectoryRepository>();
    // Each list is a nicety on its own; one failing shouldn't blank the rest.
    final results = await Future.wait<Object?>([
      directory.getAgents().catchError((_) => const <Agent>[]),
      directory.getTeams().catchError((_) => const <Team>[]),
      directory.getTags().catchError((_) => const <Tag>[]),
    ]);
    if (!mounted) return;
    setState(() {
      _agents = results[0] as List<Agent>;
      _teams = results[1] as List<Team>;
      _tags = results[2] as List<Tag>;
      _names = {
        for (final a in _agents) a.id: a.name,
        for (final team in _teams) team.id: team.name,
        for (final tag in _tags) tag.id: tag.name,
      };
    });
  }

  String? get _replyAsName {
    final id = _identity.agentId;
    return id == null ? null : _names[id];
  }

  // ---- actions -------------------------------------------------------------

  Future<void> _changeStatus(Ticket ticket) async {
    final picked = await TicketStatusSheet.show(
      context,
      current: ticket.status,
      subtitle: _subtitle(ticket),
    );
    if (picked != null) _bloc.add(ConversationStatusChanged(picked));
  }

  Future<void> _changeAssignee(Ticket ticket) async {
    await _directoryReady;
    if (!mounted) return;
    final pick = await AssigneeSheet.show(
      context,
      agents: _agents,
      teams: _teams,
      currentId: ticket.assigneeId,
    );
    if (pick != null) {
      _bloc.add(
        ConversationAssigneeChanged(
          pick.id,
          assigneeName: pick.id == null ? null : _names[pick.id],
        ),
      );
    }
  }

  Future<void> _editTags(Ticket ticket) async {
    await _directoryReady;
    if (!mounted) return;
    if (_tags.isEmpty) {
      _snack('Tags couldn\'t be loaded from Richpanel.');
      return;
    }
    final current = ticket.tagIds.toSet();
    final chosen = await TagPickerSheet.show(
      context,
      tags: _tags,
      selected: current,
    );
    if (chosen == null) return;
    _bloc.add(
      ConversationTagsChanged(
        added: chosen.difference(current).toList(),
        removed: current.difference(chosen).toList(),
      ),
    );
  }

  /// Picks the reply identity; returns the chosen id, or null if dismissed.
  Future<String?> _chooseIdentity() async {
    await _directoryReady;
    if (!mounted) return null;
    if (_agents.isEmpty) {
      _snack('Agents couldn\'t be loaded from Richpanel.');
      return null;
    }
    final agent = await ReplyAsSheet.show(
      context,
      agents: _agents,
      currentId: _identity.agentId,
    );
    if (agent == null) return null;
    await _identity.set(agent.id);
    if (mounted) setState(() {});
    return agent.id;
  }

  Future<void> _send(String body, bool privateNote) async {
    var authorId = _identity.agentId;
    if (authorId == null || authorId.isEmpty) {
      authorId = await _chooseIdentity();
      if (authorId == null) return;
    }
    _bloc.add(
      ConversationReplySent(
        body: body,
        authorId: authorId,
        privateNote: privateNote,
      ),
    );
    _scrollToLatest();
  }

  /// The automatic refresh: picks up the customer's next message without a
  /// tap, but never in the middle of a write of our own.
  Future<void> _autoRefresh() async {
    final s = _bloc.state;
    if (s.status != ConversationStatus.ready || s.isBusy || s.hasPendingSends) {
      return;
    }
    _bloc.add(const ConversationRefreshed());
  }

  void _scrollToLatest() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _openInRichpanel(Ticket ticket) async {
    final url = ticket.url;
    if (url == null) return;
    final uri = Uri.tryParse(url);
    if (uri != null) await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
      );
  }

  String _subtitle(Ticket t) => [
    if (t.displayNumber.isNotEmpty) t.displayNumber,
    t.channel.label,
  ].join(' · ');

  // ---- build ---------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return BlocProvider.value(
      value: _bloc,
      child: BlocListener<ConversationBloc, ConversationState>(
        listenWhen:
            (a, b) =>
                b.actionErrorSeq != a.actionErrorSeq && b.actionError != null,
        listener: (context, state) => _snack(state.actionError!),
        child: Scaffold(
          backgroundColor: t.background,
          body: SafeArea(
            bottom: false,
            child: BlocBuilder<ConversationBloc, ConversationState>(
              builder: (context, state) {
                final ticket = state.ticket;
                return AutoRefresh(
                  tag: 'Conversation',
                  onRefresh: _autoRefresh,
                  child: Column(
                    children: [
                      _TopBar(
                        ticket: ticket,
                        subtitle: ticket == null ? '' : _subtitle(ticket),
                        onRefresh:
                            () => _bloc.add(const ConversationRefreshed()),
                        onOpenExternal:
                            ticket?.url == null
                                ? null
                                : () => _openInRichpanel(ticket!),
                      ),
                      if (ticket != null)
                        _ContextStrip(
                          ticket: ticket,
                          action: state.action,
                          assigneeName:
                              ticket.assigneeId == null
                                  ? null
                                  : _names[ticket.assigneeId],
                          tagNames: [
                            for (final id in ticket.tagIds) _names[id],
                          ],
                          onStatus: () => _changeStatus(ticket),
                          onAssignee: () => _changeAssignee(ticket),
                          onTags: () => _editTags(ticket),
                        ),
                      if (ticket != null)
                        CustomerOrdersStrip(
                          email: ticket.customer.email,
                          customerName: ticket.customerName,
                        ),
                      Expanded(child: _thread(state)),
                      if (ticket != null)
                        ReplyComposer(
                          customerName:
                              ticket.customer.name?.split(' ').first ??
                              ticket.customerName,
                          replyAsName: _replyAsName,
                          onSend: _send,
                          onChangeIdentity: _chooseIdentity,
                          agents: _agents,
                          macros: sl<MacroRepository>(),
                          macroContext: MacroContext(
                            firstName:
                                ticket.customer.name?.split(' ').first ?? '',
                            fullName:
                                ticket.customer.name ?? ticket.customerName,
                            agentName:
                                _replyAsName ?? StaffIdentity.current().name,
                            ticketNumber: ticket.number?.toString() ?? '',
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _thread(ConversationState state) {
    final t = context.tokens;
    final ticket = state.ticket;

    if (ticket == null) {
      if (state.status == ConversationStatus.failure) {
        final failure = state.failure;
        void retry() => _bloc.add(const ConversationRefreshed());
        return switch (failure?.kind ?? FailureKind.failed) {
          FailureKind.offline => StatusView.offline(
            actionLabel: 'Try again',
            onAction: retry,
          ),
          FailureKind.unauthorized => StatusView.failed(
            title: 'Richpanel rejected the API key',
            detail: failure?.message,
          ),
          FailureKind.failed => StatusView.failed(
            title: 'Couldn\'t open this conversation',
            detail: failure?.message,
            actionLabel: 'Try again',
            onAction: retry,
          ),
        };
      }
      return Center(
        child: SizedBox(
          width: 24,
          height: 24,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            valueColor: AlwaysStoppedAnimation<Color>(t.textSecondary),
          ),
        ),
      );
    }

    final rows = _rows(ticket, state.outbox);
    if (rows.isEmpty) {
      return const StatusView.empty(
        icon: Icons.chat_bubble_outline_rounded,
        title: 'No messages yet',
      );
    }

    // Newest at the bottom, and the list opens there.
    return ListView.builder(
      controller: _scroll,
      reverse: true,
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      itemCount: rows.length,
      itemBuilder: (context, index) {
        final row = rows[rows.length - 1 - index];
        return switch (row) {
          _DayRow(:final day) => DaySeparator(day),
          _MessageRow(:final message, :final showAuthor) => MessageBubble(
            key: ValueKey(message.id),
            message: message,
            authorName: _authorName(ticket, message),
            showAuthor: showAuthor,
          ),
          _OutboxRow(:final message) => OutboxBubble(
            key: ValueKey(message.localId),
            message: message,
            onRetry:
                () => _bloc.add(ConversationOutboxRetried(message.localId)),
            onDiscard:
                () => _bloc.add(ConversationOutboxDiscarded(message.localId)),
          ),
        };
      },
    );
  }

  String _authorName(Ticket ticket, TicketMessage m) {
    switch (m.kind) {
      case MessageKind.customer:
        return ticket.customerName;
      case MessageKind.agent:
      case MessageKind.note:
        return _names[m.authorId] ?? 'Agent';
      case MessageKind.system:
        return 'Auto-reply';
    }
  }

  /// Messages in order with a date marker at each new day, then whatever is
  /// still in the outbox.
  List<_Row> _rows(Ticket ticket, List<OutboxMessage> outbox) {
    final rows = <_Row>[];
    DateTime? lastDay;
    MessageKind? lastKind;
    String? lastAuthor;
    for (final m in ticket.messages) {
      final at = m.createdAt?.toLocal();
      if (at != null && (lastDay == null || !_sameDay(at, lastDay))) {
        rows.add(_DayRow(at));
        lastDay = at;
      }
      // Name the customer once per run of their messages, not on every bubble.
      final showAuthor =
          m.kind == MessageKind.customer &&
          (lastKind != MessageKind.customer || lastAuthor != m.authorId);
      rows.add(_MessageRow(m, showAuthor: showAuthor));
      lastKind = m.kind;
      lastAuthor = m.authorId;
    }
    for (final o in outbox) {
      rows.add(_OutboxRow(o));
    }
    return rows;
  }

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;
}

sealed class _Row {
  const _Row();
}

class _DayRow extends _Row {
  const _DayRow(this.day);
  final DateTime day;
}

class _MessageRow extends _Row {
  const _MessageRow(this.message, {required this.showAuthor});
  final TicketMessage message;
  final bool showAuthor;
}

class _OutboxRow extends _Row {
  const _OutboxRow(this.message);
  final OutboxMessage message;
}

// ---------------------------------------------------------------------------
// Top bar
// ---------------------------------------------------------------------------

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.ticket,
    required this.subtitle,
    required this.onRefresh,
    this.onOpenExternal,
  });

  final Ticket? ticket;
  final String subtitle;
  final VoidCallback onRefresh;
  final VoidCallback? onOpenExternal;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 4),
      child: Row(
        children: [
          IconButton(
            onPressed: () => Navigator.of(context).maybePop(),
            icon: Icon(
              Icons.arrow_back_ios_new_rounded,
              size: 20,
              color: t.textPrimary,
            ),
            tooltip: 'Back',
          ),
          if (ticket != null) ...[
            InitialsAvatar(
              initials: ticket!.customerInitials,
              seed: ticket!.customerName,
              size: 34,
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  ticket?.customerName ?? 'Conversation',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: t.textPrimary,
                    letterSpacing: -0.1,
                  ),
                ),
                if (subtitle.isNotEmpty)
                  Row(
                    children: [
                      if (ticket != null) ...[
                        Icon(
                          channelIcon(ticket!.channel.family),
                          size: 12,
                          color: t.textSecondary,
                        ),
                        const SizedBox(width: 4),
                      ],
                      Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: t.textSecondary,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          IconButton(
            onPressed: onRefresh,
            icon: Icon(Icons.refresh_rounded, color: t.textSecondary),
            tooltip: 'Refresh',
          ),
          if (onOpenExternal != null)
            IconButton(
              onPressed: onOpenExternal,
              icon: Icon(
                Icons.open_in_new_rounded,
                size: 20,
                color: t.textSecondary,
              ),
              tooltip: 'Open in Richpanel',
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Context strip: subject, status, owner, tags
// ---------------------------------------------------------------------------

class _ContextStrip extends StatelessWidget {
  const _ContextStrip({
    required this.ticket,
    required this.action,
    required this.assigneeName,
    required this.tagNames,
    required this.onStatus,
    required this.onAssignee,
    required this.onTags,
  });

  final Ticket ticket;
  final ConversationAction action;
  final String? assigneeName;

  /// One entry per tag id on the ticket; null where the directory has no
  /// name for it (yet).
  final List<String?> tagNames;
  final VoidCallback onStatus;
  final VoidCallback onAssignee;
  final VoidCallback onTags;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final busy = action != ConversationAction.none;
    final unnamed = tagNames.where((n) => n == null).length;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      decoration: BoxDecoration(
        color: t.surface,
        border: Border(
          bottom: BorderSide(
            color: t.border.withValues(alpha: dark ? 0.55 : 0.8),
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            ticket.subject,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              height: 1.3,
              color: t.textPrimary.withValues(alpha: 0.92),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              AnimatedOpacity(
                duration: const Duration(milliseconds: 150),
                opacity: action == ConversationAction.status ? 0.55 : 1,
                child: TicketStatusPill(
                  status: ticket.status,
                  rawStatus: ticket.rawStatus,
                  onTap: busy ? null : onStatus,
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: _OwnerButton(
                  name: assigneeName,
                  busy: action == ConversationAction.assignee,
                  onTap: busy ? null : onAssignee,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final name in tagNames.whereType<String>()) _TagChip(name),
              if (unnamed > 0)
                _TagChip(
                  unnamed == tagNames.length
                      ? '$unnamed tag${unnamed == 1 ? '' : 's'}'
                      : '+$unnamed',
                ),
              _TagChip(
                tagNames.isEmpty ? 'Add tag' : 'Edit',
                icon:
                    tagNames.isEmpty ? Icons.add_rounded : Icons.edit_outlined,
                outlined: true,
                busy: action == ConversationAction.tags,
                onTap: busy ? null : onTags,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _OwnerButton extends StatelessWidget {
  const _OwnerButton({required this.name, required this.busy, this.onTap});

  final String? name;
  final bool busy;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final n = name;
    return Semantics(
      button: true,
      label: 'Assigned to ${n ?? 'nobody'}. Tap to change.',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap:
              onTap == null
                  ? null
                  : () {
                    HapticFeedback.selectionClick();
                    onTap!();
                  },
          borderRadius: BorderRadius.circular(999),
          child: AnimatedOpacity(
            duration: const Duration(milliseconds: 150),
            opacity: busy ? 0.55 : 1,
            child: Container(
              padding: const EdgeInsets.fromLTRB(5, 4, 8, 4),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: t.border),
                color: t.background,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (n == null)
                    Container(
                      width: 20,
                      height: 20,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: t.border),
                      ),
                      child: Icon(
                        Icons.person_off_outlined,
                        size: 12,
                        color: t.textSecondary,
                      ),
                    )
                  else
                    InitialsAvatar(
                      initials: n.isEmpty ? '?' : n[0].toUpperCase(),
                      seed: n,
                      size: 20,
                    ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      n ?? 'Unassigned',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: n == null ? t.textSecondary : t.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(
                    Icons.expand_more_rounded,
                    size: 16,
                    color: t.textSecondary,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TagChip extends StatelessWidget {
  const _TagChip(
    this.label, {
    this.icon,
    this.outlined = false,
    this.busy = false,
    this.onTap,
  });

  final String label;
  final IconData? icon;
  final bool outlined;
  final bool busy;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final chip = AnimatedOpacity(
      duration: const Duration(milliseconds: 150),
      opacity: busy ? 0.55 : 1,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color:
              outlined ? Colors.transparent : t.border.withValues(alpha: 0.35),
          borderRadius: BorderRadius.circular(999),
          border:
              outlined
                  ? Border.all(color: t.primary.withValues(alpha: 0.5))
                  : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon ?? Icons.local_offer_outlined,
              size: 12,
              color: outlined ? t.primary : t.textSecondary,
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: outlined ? t.primary : t.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
    if (onTap == null && !outlined) return chip;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: chip,
      ),
    );
  }
}
