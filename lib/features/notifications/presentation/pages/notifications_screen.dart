import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:woo_management_app/core/domain/date_window.dart';
import 'package:woo_management_app/core/services/push_notification_service.dart';
import 'package:woo_management_app/core/theme/app_tokens.dart';
import 'package:woo_management_app/core/utils/store_time.dart';
import 'package:woo_management_app/widgets/auto_refresh.dart';
import 'package:woo_management_app/widgets/date_filter_pill.dart';
import 'package:woo_management_app/widgets/status_view.dart';

import '../../bloc/notifications_bloc.dart';
import '../../models/app_notification.dart';
import '../widgets/notification_tile.dart';

/// The Alerts tab: every push the store has sent, newest first, grouped by
/// day.
///
/// Reads like the rest of the app now — same header, same date pill, same
/// surfaces — where before it had its own colours and its own filter. Unread
/// alerts are heavier and dotted rather than tinted, so a busy morning doesn't
/// turn the whole screen violet.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  late NotificationsBloc _bloc;
  final Set<String> _selectedIds = {};
  final ScrollController _scrollController = ScrollController();

  /// The active date filter, as the app's shared window. All time means no
  /// filter at the bloc.
  DateWindow _window = const DateWindow.of(DatePreset.allTime);

  bool get _isSelectionMode => _selectedIds.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _bloc = context.read<NotificationsBloc>();
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    try {
      _bloc.add(MarkAllNotificationsAsRead());
    } catch (_) {}
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    if (pos.pixels >= pos.maxScrollExtent - 300) {
      _bloc.add(LoadMoreNotifications());
    }
  }

  /// The automatic refresh: only at the top of the list, only once loaded,
  /// and never while a selection is in progress.
  Future<void> _autoRefresh() async {
    if (_scrollController.hasClients && _scrollController.offset > 80) return;
    if (_isSelectionMode || _bloc.state is! NotificationsLoaded) return;
    _bloc.add(LoadNotifications());
  }

  /// A window's bounds are store-wall times; the alerts are timestamped as
  /// instants, so convert through the store offset before filtering.
  void _applyWindow(DateWindow window) {
    setState(() => _window = window);
    final after = window.after;
    if (after == null) {
      _bloc.add(ClearNotificationDateFilter());
      return;
    }
    DateTime instant(DateTime wall) =>
        DateTime.tryParse(StoreTime.toApiString(wall)) ?? wall;
    final before = window.before;
    _bloc.add(
      FilterNotificationsByDate(
        from: instant(after),
        // The bloc's upper bound is exclusive; a window ends at 23:59:59.
        to:
            before == null
                ? null
                : instant(before).add(const Duration(seconds: 1)),
      ),
    );
  }

  void _toggleSelected(AppNotification n) {
    setState(() {
      if (!_selectedIds.remove(n.id)) _selectedIds.add(n.id);
    });
  }

  void _deleteSelected() {
    for (final id in _selectedIds) {
      _bloc.add(DeleteNotification(id));
    }
    setState(_selectedIds.clear);
  }

  void _open(AppNotification n) {
    if (!n.isRead) _bloc.add(MarkNotificationAsRead(n.id));
    PushNotificationService.instance.navigateToScreen(n.data);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Scaffold(
      backgroundColor: t.background,
      body: SafeArea(
        bottom: false,
        child: AutoRefresh(
          tag: 'Alerts',
          onRefresh: _autoRefresh,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              BlocBuilder<NotificationsBloc, NotificationsState>(
                builder:
                    (context, state) =>
                        _isSelectionMode
                            ? _SelectionHeader(
                              count: _selectedIds.length,
                              onClose: () => setState(_selectedIds.clear),
                              onDelete: _deleteSelected,
                            )
                            : _Header(
                              unread:
                                  state is NotificationsLoaded
                                      ? state.unreadCount
                                      : null,
                              window: _window,
                              onWindowChanged: _applyWindow,
                            ),
              ),
              const SizedBox(height: 4),
              Expanded(
                child: BlocBuilder<NotificationsBloc, NotificationsState>(
                  builder: (context, state) {
                    if (state is NotificationsError) {
                      return StatusView.failed(
                        title: 'Couldn\'t load alerts',
                        actionLabel: 'Try again',
                        onAction: () => _bloc.add(LoadNotifications()),
                      );
                    }
                    if (state is! NotificationsLoaded) {
                      return Center(
                        child: SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              t.textSecondary,
                            ),
                          ),
                        ),
                      );
                    }
                    if (state.notifications.isEmpty) {
                      return StatusView.empty(
                        icon: Icons.notifications_none_rounded,
                        title:
                            state.hasDateFilter
                                ? 'No alerts in this period'
                                : 'No alerts yet',
                        detail:
                            state.hasDateFilter
                                ? 'Widen the date filter to see older alerts.'
                                : 'Order, shipping and support alerts will appear here.',
                      );
                    }
                    return _list(state);
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _list(NotificationsLoaded state) {
    final t = context.tokens;
    final rows = _rows(state.notifications);

    return RefreshIndicator(
      color: t.primary,
      backgroundColor: t.surface,
      onRefresh: () async {
        _bloc.add(LoadNotifications());
        await _bloc.stream
            .firstWhere((s) => s is! NotificationsLoading)
            .timeout(const Duration(seconds: 20), onTimeout: () => _bloc.state);
      },
      child: ListView.builder(
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        itemCount: rows.length + 1,
        itemBuilder: (context, index) {
          if (index == rows.length) return _footer(state);
          final row = rows[index];
          return switch (row) {
            _DayRow(:final day) => AlertDayHeader(day),
            _AlertRow(:final notification) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: NotificationTile(
                key: ValueKey(notification.id),
                notification: notification,
                selected: _selectedIds.contains(notification.id),
                onTap:
                    () =>
                        _isSelectionMode
                            ? _toggleSelected(notification)
                            : _open(notification),
                onLongPress: () => _toggleSelected(notification),
              ),
            ),
          };
        },
      ),
    );
  }

  /// Newest first, with a day marker wherever the date changes.
  List<_Row> _rows(List<AppNotification> notifications) {
    final sorted = List<AppNotification>.of(notifications)
      ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
    final rows = <_Row>[];
    DateTime? lastDay;
    for (final n in sorted) {
      final d = n.timestamp.toLocal();
      final day = DateTime(d.year, d.month, d.day);
      if (lastDay != day) {
        rows.add(_DayRow(day));
        lastDay = day;
      }
      rows.add(_AlertRow(n));
    }
    return rows;
  }

  Widget _footer(NotificationsLoaded state) {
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
    if (!state.hasMore && state.notifications.isNotEmpty) {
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
}

sealed class _Row {
  const _Row();
}

class _DayRow extends _Row {
  const _DayRow(this.day);
  final DateTime day;
}

class _AlertRow extends _Row {
  const _AlertRow(this.notification);
  final AppNotification notification;
}

/// Title, the unread count, and the date filter — the same header the
/// dashboard and Support use.
class _Header extends StatelessWidget {
  const _Header({
    required this.unread,
    required this.window,
    required this.onWindowChanged,
  });

  final int? unread;
  final DateWindow window;
  final ValueChanged<DateWindow> onWindowChanged;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final subtitle = switch (unread) {
      null => 'Order, shipping and support alerts',
      0 => 'You\'re all caught up',
      1 => '1 unread',
      final n => '$n unread',
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 16, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Alerts',
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.6,
                    height: 1.1,
                    color: t.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 250),
                  child: Text(
                    subtitle,
                    key: ValueKey(subtitle),
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: t.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          DateFilterPill(selected: window, onChanged: onWindowChanged),
        ],
      ),
    );
  }
}

/// The header while alerts are selected for deletion.
class _SelectionHeader extends StatelessWidget {
  const _SelectionHeader({
    required this.count,
    required this.onClose,
    required this.onDelete,
  });

  final int count;
  final VoidCallback onClose;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 8),
      child: Row(
        children: [
          IconButton(
            onPressed: onClose,
            icon: Icon(Icons.close_rounded, color: t.textPrimary),
            tooltip: 'Cancel',
          ),
          Expanded(
            child: Text(
              '$count selected',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: t.textPrimary,
              ),
            ),
          ),
          TextButton.icon(
            onPressed: onDelete,
            icon: Icon(Icons.delete_outline_rounded, size: 20, color: t.error),
            label: Text(
              'Delete',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: t.error,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
