import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/di/injection_container.dart';
import '../../../../core/error/failure_kind.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../widgets/auto_refresh.dart';
import '../../../../widgets/status_view.dart';
import '../../bloc/support_overview_cubit.dart';
import '../../bloc/ticket_list_bloc.dart';
import '../../data/richpanel_repository.dart';
import '../../data/ticket_repository.dart';
import '../../domain/ticket.dart';
import '../../domain/ticket_status.dart';
import '../widgets/ticket_filter_bar.dart';
import '../widgets/ticket_list_shimmer.dart';
import '../widgets/ticket_tile.dart';
import 'conversation_page.dart';

/// The Support tab: every conversation, newest activity first.
///
/// Serves as both the tab (nothing to go back to) and a pushed route from the
/// dashboard's Support card or a push notification. [openTicketId] is the
/// notification case: the inbox opens underneath and the conversation on top,
/// so "back" lands somewhere useful.
class SupportInboxPage extends StatefulWidget {
  const SupportInboxPage({super.key, this.openTicketId});

  final String? openTicketId;

  @override
  State<SupportInboxPage> createState() => _SupportInboxPageState();
}

class _SupportInboxPageState extends State<SupportInboxPage> {
  late final TicketListBloc _bloc;
  final ScrollController _scroll = ScrollController();

  /// Agent and team names by id, for the assignee on each row. Loaded once;
  /// a miss just leaves the row without a name rather than blocking the list.
  Map<String, String> _names = const {};

  @override
  void initState() {
    super.initState();
    _bloc = TicketListBloc(sl<SupportTicketRepository>())
      ..add(const TicketListRequested(status: TicketStatus.open));
    _scroll.addListener(_onScroll);
    _loadDirectory();
    sl<SupportOverviewCubit>().load();
    final deepLink = widget.openTicketId;
    if (deepLink != null && deepLink.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openDeepLink(deepLink);
      });
    }
  }

  @override
  void dispose() {
    _scroll
      ..removeListener(_onScroll)
      ..dispose();
    _bloc.close();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    if (_scroll.position.pixels >= _scroll.position.maxScrollExtent - 400) {
      _bloc.add(const TicketListMoreRequested());
    }
  }

  Future<void> _loadDirectory() async {
    try {
      final directory = sl<SupportDirectoryRepository>();
      final agentsFuture = directory.getAgents();
      final teamsFuture = directory.getTeams();
      final agents = await agentsFuture;
      final teams = await teamsFuture;
      if (!mounted) return;
      setState(() {
        _names = {
          for (final a in agents) a.id: a.name,
          for (final team in teams) team.id: team.name,
        };
      });
    } catch (_) {
      // Names are a nicety; the inbox works without them.
    }
  }

  Future<void> _refresh() async {
    _bloc.add(const TicketListRefreshed());
    sl<SupportOverviewCubit>().load(force: true);
    // Resolve when the load settles, so the indicator doesn't hang.
    await _bloc.stream
        .firstWhere((s) => s.status != TicketListStatus.loading)
        .timeout(const Duration(seconds: 30), onTimeout: () => _bloc.state);
  }

  /// The automatic refresh: only while the list is at the top (so nobody's
  /// place in it jumps) and only once it has loaded.
  Future<void> _autoRefresh() async {
    if (_scroll.hasClients && _scroll.offset > 80) return;
    if (_bloc.state.status != TicketListStatus.ready) return;
    await _refresh();
  }

  void _openConversation(Ticket ticket) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder:
            (_) => ConversationPage(
              ticketId: ticket.id,
              initial: ticket,
              onTicketChanged: (t) => _bloc.add(TicketListTicketChanged(t)),
            ),
      ),
    );
  }

  /// A push notification landed us here: put its conversation on top so the
  /// inbox is what "back" returns to.
  void _openDeepLink(String ticketId) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder:
            (_) => ConversationPage(
              ticketId: ticketId,
              onTicketChanged: (t) => _bloc.add(TicketListTicketChanged(t)),
            ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final canPop = Navigator.of(context).canPop();

    return MultiBlocProvider(
      providers: [
        BlocProvider.value(value: _bloc),
        BlocProvider.value(value: sl<SupportOverviewCubit>()),
      ],
      child: Scaffold(
        backgroundColor: t.background,
        body: SafeArea(
          bottom: false,
          child: AutoRefresh(
            tag: 'Support',
            onRefresh: _autoRefresh,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Header(showBack: canPop),
                const SizedBox(height: 12),
                BlocBuilder<TicketListBloc, TicketListState>(
                  buildWhen: (a, b) => a.filter != b.filter,
                  builder: (context, list) {
                    return BlocBuilder<
                      SupportOverviewCubit,
                      SupportOverviewState
                    >(
                      builder: (context, overview) {
                        final o = overview.overview;
                        return TicketFilterBar(
                          selected: list.filter,
                          counts:
                              o == null
                                  ? const {}
                                  : {
                                    TicketStatus.open: o.open,
                                    TicketStatus.snoozed: o.snoozed,
                                  },
                          onChanged:
                              (status) => _bloc.add(
                                TicketListRequested(status: status),
                              ),
                        );
                      },
                    );
                  },
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: BlocConsumer<TicketListBloc, TicketListState>(
                    listenWhen:
                        (a, b) =>
                            b.status == TicketListStatus.failure &&
                            a.status != TicketListStatus.failure &&
                            b.tickets.isNotEmpty,
                    listener: (context, state) {
                      // The list is still there; just say the refresh failed.
                      ScaffoldMessenger.of(context)
                        ..hideCurrentSnackBar()
                        ..showSnackBar(
                          SnackBar(
                            content: Text(
                              'Couldn\'t refresh. ${state.failure?.message ?? 'Try again.'}',
                            ),
                            behavior: SnackBarBehavior.floating,
                          ),
                        );
                    },
                    builder: (context, state) => _body(context, state),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _body(BuildContext context, TicketListState state) {
    final t = context.tokens;

    if (state.tickets.isEmpty) {
      switch (state.status) {
        case TicketListStatus.initial:
        case TicketListStatus.loading:
          return const TicketListShimmer();
        case TicketListStatus.failure:
          return _failure(state);
        case TicketListStatus.ready:
          return _empty(state.filter);
      }
    }

    return RefreshIndicator(
      onRefresh: _refresh,
      color: t.primary,
      backgroundColor: t.surface,
      child: ListView.separated(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        itemCount: state.tickets.length + 1,
        separatorBuilder: (_, __) => const SizedBox(height: 10),
        itemBuilder: (context, index) {
          if (index == state.tickets.length) {
            return _footer(state);
          }
          final ticket = state.tickets[index];
          return TicketTile(
            key: ValueKey(ticket.id),
            ticket: ticket,
            assigneeName:
                ticket.assigneeId == null ? null : _names[ticket.assigneeId],
            onTap: () => _openConversation(ticket),
          );
        },
      ),
    );
  }

  Widget _footer(TicketListState state) {
    final t = context.tokens;
    if (state.isLoadingMore) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 18),
        child: Center(
          child: SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              valueColor: AlwaysStoppedAnimation<Color>(t.textSecondary),
            ),
          ),
        ),
      );
    }
    if (!state.hasMore) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 18),
        child: Center(
          child: Text(
            'That\'s everything',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: t.textSecondary.withValues(alpha: 0.7),
            ),
          ),
        ),
      );
    }
    return const SizedBox(height: 12);
  }

  Widget _failure(TicketListState state) {
    final failure = state.failure;
    final kind = failure?.kind ?? FailureKind.failed;
    void retry() => _bloc.add(const TicketListRefreshed());

    return switch (kind) {
      FailureKind.offline => StatusView.offline(
        actionLabel: 'Try again',
        onAction: retry,
      ),
      FailureKind.unauthorized => StatusView.failed(
        title:
            failure?.needsSetup == true
                ? 'Richpanel isn\'t connected'
                : 'Richpanel rejected the API key',
        detail: failure?.message,
        actionLabel: 'Try again',
        onAction: retry,
      ),
      FailureKind.failed => StatusView.failed(
        title: 'Couldn\'t load conversations',
        detail: failure?.message,
        actionLabel: 'Try again',
        onAction: retry,
      ),
    };
  }

  Widget _empty(TicketStatus? filter) {
    return switch (filter) {
      TicketStatus.open => const StatusView.empty(
        icon: Icons.inbox_outlined,
        title: 'Inbox zero',
        detail: 'No open conversations. Every customer has an answer.',
      ),
      TicketStatus.snoozed => const StatusView.empty(
        icon: Icons.snooze_rounded,
        title: 'Nothing snoozed',
        detail: 'Snoozed conversations come back here until they wake.',
      ),
      TicketStatus.closed => const StatusView.empty(
        icon: Icons.check_circle_outline_rounded,
        title: 'No closed conversations',
        detail: 'Closed conversations will appear here.',
      ),
      _ => const StatusView.empty(
        icon: Icons.support_agent_outlined,
        title: 'No conversations yet',
        detail: 'Conversations from every channel will appear here.',
      ),
    };
  }
}

/// Title and a live one-line summary, in the dashboard's own voice.
class _Header extends StatelessWidget {
  const _Header({required this.showBack});

  final bool showBack;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: EdgeInsets.fromLTRB(showBack ? 8 : 20, 12, 20, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (showBack)
            IconButton(
              onPressed: () => Navigator.of(context).maybePop(),
              icon: Icon(
                Icons.arrow_back_ios_new_rounded,
                size: 20,
                color: t.textPrimary,
              ),
              tooltip: 'Back',
            ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Support',
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.6,
                    height: 1.1,
                    color: t.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                BlocBuilder<SupportOverviewCubit, SupportOverviewState>(
                  builder: (context, state) {
                    final o = state.overview;
                    final text =
                        o == null
                            ? 'Conversations across every channel'
                            : '${o.open} open · ${o.snoozed} snoozed · '
                                '${o.newToday} new today';
                    return AnimatedSwitcher(
                      duration: const Duration(milliseconds: 300),
                      child: Text(
                        text,
                        key: ValueKey(text),
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: t.textSecondary,
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
