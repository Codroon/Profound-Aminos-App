import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../../../core/di/injection_container.dart';
import '../../../../core/domain/order_status.dart';
import '../../../../core/routes/routes_name.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../core/utils/app_format.dart';
import '../../../../widgets/status_pill.dart';
import '../../../../widgets/status_view.dart';
import '../../data/audit_log.dart';
import '../../domain/audit_entry.dart';

/// Who changed what, newest first, grouped by day.
///
/// Every write the app makes lands here with the person's name, so the
/// team can see that Kenny refunded an order or Megan closed a ticket
/// without asking around. Tapping an order or ticket entry opens it.
class ActivityPage extends StatefulWidget {
  const ActivityPage({super.key, this.log});

  /// Defaults to the registered log; tests pass their own.
  final AuditLog? log;

  @override
  State<ActivityPage> createState() => _ActivityPageState();
}

class _ActivityPageState extends State<ActivityPage> {
  late final AuditLog _log = widget.log ?? sl<AuditLog>();
  final _scroll = ScrollController();

  List<AuditEntry> _entries = const [];
  Object? _cursor;
  bool _hasMore = true;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _load();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await _log.fetchPage();
      if (!mounted) return;
      setState(() {
        _entries = page.entries;
        _cursor = page.cursor;
        _hasMore = page.hasMore;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Couldn\'t load the activity log.';
      });
    }
  }

  void _onScroll() {
    if (!_hasMore || _loadingMore || _loading) return;
    if (_scroll.position.extentAfter < 400) _loadMore();
  }

  Future<void> _loadMore() async {
    setState(() => _loadingMore = true);
    try {
      final page = await _log.fetchPage(after: _cursor);
      if (!mounted) return;
      setState(() {
        _entries = [..._entries, ...page.entries];
        _cursor = page.cursor;
        _hasMore = page.hasMore;
      });
    } catch (_) {
      if (!mounted) return;
      _hasMore = false;
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  void _open(AuditEntry e) {
    final id = e.targetId;
    if (id == null || id.isEmpty) return;
    switch (e.targetType) {
      case AuditTargetType.order:
        final n = int.tryParse(id);
        if (n != null) {
          Navigator.of(context).pushNamed(RouteNames.orderDetail, arguments: n);
        }
      case AuditTargetType.ticket:
        Navigator.of(context).pushNamed(RouteNames.supportInbox, arguments: id);
      default:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Scaffold(
      backgroundColor: t.background,
      appBar: AppBar(
        backgroundColor: t.background,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_rounded, color: t.textPrimary),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: Text(
          'Activity',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: t.textPrimary,
            letterSpacing: -0.2,
          ),
        ),
        centerTitle: false,
      ),
      body: SafeArea(top: false, child: _body(t)),
    );
  }

  Widget _body(AppTokens t) {
    if (_loading) {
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
    if (_error != null) {
      return StatusView.failed(
        title: _error!,
        actionLabel: 'Try again',
        onAction: _load,
      );
    }
    if (_entries.isEmpty) {
      return const StatusView.empty(
        icon: Icons.history_rounded,
        title: 'Nothing yet',
        detail: 'Changes made from the app will show here with who made them.',
      );
    }
    final rows = _rows();
    return RefreshIndicator(
      color: t.primary,
      backgroundColor: t.surface,
      onRefresh: _load,
      child: ListView.builder(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        itemCount: rows.length + (_loadingMore ? 1 : 0),
        itemBuilder: (context, i) {
          if (i >= rows.length) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    valueColor: AlwaysStoppedAnimation<Color>(t.textSecondary),
                  ),
                ),
              ),
            );
          }
          final row = rows[i];
          if (row is String) return _DayLabel(row);
          final e = row as AuditEntry;
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: ActivityRow(entry: e, onTap: () => _open(e)),
          );
        },
      ),
    );
  }

  /// Day labels interleaved with entries. Pending local writes, which have
  /// no server time yet, sort under today.
  List<Object> _rows() {
    final out = <Object>[];
    String? lastDay;
    final now = DateTime.now();
    for (final e in _entries) {
      final at = (e.at ?? now).toLocal();
      final day = DateFormat('yyyy-MM-dd').format(at);
      if (day != lastDay) {
        out.add(_dayTitle(at, now));
        lastDay = day;
      }
      out.add(e);
    }
    return out;
  }

  static String _dayTitle(DateTime d, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    final that = DateTime(d.year, d.month, d.day);
    final diff = today.difference(that).inDays;
    if (diff == 0) return 'Today';
    if (diff == 1) return 'Yesterday';
    return AppFormat.dayLabel(d, now: now);
  }
}

class _DayLabel extends StatelessWidget {
  const _DayLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
      child: Text(
        text.toUpperCase(),
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.8,
          color: t.textSecondary,
        ),
      ),
    );
  }
}

/// One entry: a glyph for what it touched, the sentence, and who and when.
class ActivityRow extends StatelessWidget {
  const ActivityRow({super.key, required this.entry, this.onTap});

  final AuditEntry entry;
  final VoidCallback? onTap;

  static ({IconData icon, StatusTone? tone}) look(AuditEntry e) {
    final a = e.action;
    if (a.startsWith('order.refund')) {
      return (icon: Icons.undo_rounded, tone: StatusTone.danger);
    }
    if (a.startsWith('order.tracking')) {
      return (icon: Icons.local_shipping_outlined, tone: StatusTone.waiting);
    }
    if (a.startsWith('order.status')) {
      return (icon: Icons.sync_alt_rounded, tone: StatusTone.progress);
    }
    if (a.startsWith('order.note')) {
      return (icon: Icons.sticky_note_2_outlined, tone: StatusTone.progress);
    }
    switch (e.targetType) {
      case AuditTargetType.order:
        return (icon: Icons.shopping_bag_outlined, tone: StatusTone.progress);
      case AuditTargetType.ticket:
        return (icon: Icons.support_agent_outlined, tone: null);
      case AuditTargetType.product:
        return (icon: Icons.inventory_2_outlined, tone: StatusTone.positive);
      case AuditTargetType.store:
        return (icon: Icons.storefront_outlined, tone: StatusTone.waiting);
      case AuditTargetType.account:
        return (icon: Icons.key_rounded, tone: StatusTone.neutral);
      case AuditTargetType.other:
        return (icon: Icons.edit_outlined, tone: StatusTone.neutral);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final brightness = Theme.of(context).brightness;
    final dark = brightness == Brightness.dark;
    final l = look(entry);
    // Support entries take the brand violet, as alerts do.
    final colors =
        l.tone == null
            ? (
              fg: t.primary,
              bg: t.primary.withValues(alpha: dark ? 0.18 : 0.10),
            )
            : StatusPill.colorsFor(l.tone!, brightness);
    final when =
        entry.at == null
            ? 'just now'
            : DateFormat.jm().format(entry.at!.toLocal());
    final canOpen =
        onTap != null &&
        (entry.targetType == AuditTargetType.order ||
            entry.targetType == AuditTargetType.ticket) &&
        (entry.targetId ?? '').isNotEmpty;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap:
            canOpen
                ? () {
                  HapticFeedback.selectionClick();
                  onTap!();
                }
                : null,
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
          decoration: BoxDecoration(
            color: t.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: t.border.withValues(alpha: dark ? 0.55 : 0.75),
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: colors.bg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(l.icon, color: colors.fg, size: 21),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.summary,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: t.textPrimary,
                        letterSpacing: -0.1,
                        height: 1.3,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      [
                        entry.actor,
                        when,
                        if ((entry.label ?? '').isNotEmpty) entry.label!,
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: t.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (canOpen) ...[
                const SizedBox(width: 6),
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Icon(
                    Icons.chevron_right_rounded,
                    size: 20,
                    color: t.textSecondary.withValues(alpha: 0.7),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
