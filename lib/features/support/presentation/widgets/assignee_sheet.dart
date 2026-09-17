import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/theme/app_tokens.dart';
import '../../domain/directory.dart';
import 'initials_avatar.dart';
import 'support_sheet.dart';

/// The result of the assignee sheet. Wrapped so "unassign" (an id of null)
/// can be told apart from "dismissed" (no result at all).
class AssigneePick {
  const AssigneePick(this.id);

  /// Agent or team id; null means unassigned.
  final String? id;
}

/// Picks who owns a conversation: an agent, a team, or nobody.
class AssigneeSheet extends StatefulWidget {
  const AssigneeSheet({
    super.key,
    required this.agents,
    required this.teams,
    required this.scrollController,
    this.currentId,
  });

  final List<Agent> agents;
  final List<Team> teams;
  final ScrollController scrollController;
  final String? currentId;

  static Future<AssigneePick?> show(
    BuildContext context, {
    required List<Agent> agents,
    required List<Team> teams,
    String? currentId,
  }) {
    return SupportSheet.showTall<AssigneePick>(
      context,
      builder:
          (_, controller) => AssigneeSheet(
            agents: agents,
            teams: teams,
            currentId: currentId,
            scrollController: controller,
          ),
    );
  }

  @override
  State<AssigneeSheet> createState() => _AssigneeSheetState();
}

class _AssigneeSheetState extends State<AssigneeSheet> {
  String _query = '';

  bool _matches(String name) =>
      _query.isEmpty || name.toLowerCase().contains(_query.toLowerCase());

  void _pick(String? id) {
    HapticFeedback.selectionClick();
    Navigator.of(context).pop(AssigneePick(id));
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final agents = widget.agents.where((a) => _matches(a.name)).toList();
    final teams = widget.teams.where((team) => _matches(team.name)).toList();
    final showUnassigned = _query.isEmpty || _matches('unassigned');

    return SupportSheet(
      title: 'Assign to',
      subtitle: 'An agent, a team, or nobody',
      fill: true,
      child: Column(
        children: [
          SheetSearchField(
            hint: 'Search agents and teams',
            onChanged: (q) => setState(() => _query = q.trim()),
          ),
          Expanded(
            child: ListView(
              controller: widget.scrollController,
              padding: const EdgeInsets.only(bottom: 16),
              children: [
                if (showUnassigned)
                  _row(
                    leading: Container(
                      width: 36,
                      height: 36,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: t.border),
                      ),
                      child: Icon(
                        Icons.person_off_outlined,
                        size: 18,
                        color: t.textSecondary,
                      ),
                    ),
                    title: 'Unassigned',
                    subtitle: 'Leave it in the shared queue',
                    selected: widget.currentId == null,
                    onTap: () => _pick(null),
                  ),
                if (agents.isNotEmpty) const SheetSectionLabel('Agents'),
                for (final a in agents)
                  _row(
                    leading: InitialsAvatar(
                      initials: a.initials,
                      seed: a.name,
                      size: 36,
                    ),
                    title: a.name,
                    subtitle: _role(a.role),
                    selected: a.id == widget.currentId,
                    onTap: () => _pick(a.id),
                  ),
                if (teams.isNotEmpty) const SheetSectionLabel('Teams'),
                for (final team in teams)
                  _row(
                    leading: Container(
                      width: 36,
                      height: 36,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: t.primary.withValues(alpha: 0.12),
                      ),
                      child: Icon(
                        Icons.groups_outlined,
                        size: 19,
                        color: t.primary,
                      ),
                    ),
                    title: team.name,
                    subtitle: 'Team',
                    selected: team.id == widget.currentId,
                    onTap: () => _pick(team.id),
                  ),
                if (agents.isEmpty && teams.isEmpty && !showUnassigned)
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Center(
                      child: Text(
                        'No one matches "$_query"',
                        style: TextStyle(color: t.textSecondary),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Richpanel's role constants, in words.
  static String _role(String? raw) {
    switch ((raw ?? '').toUpperCase()) {
      case 'TENANT_ADMIN':
        return 'Admin';
      case 'TENANT_SUPERVISOR':
        return 'Supervisor';
      case 'TENANT_AGENT_FULL':
      case 'TENANT_AGENT':
        return 'Agent';
      default:
        return raw == null || raw.isEmpty ? 'Agent' : raw;
    }
  }

  Widget _row({
    required Widget leading,
    required String title,
    required String subtitle,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final t = context.tokens;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        child: Row(
          children: [
            leading,
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                      color: selected ? t.primary : t.textPrimary,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: TextStyle(fontSize: 12, color: t.textSecondary),
                  ),
                ],
              ),
            ),
            if (selected) Icon(Icons.check_circle, color: t.primary, size: 20),
          ],
        ),
      ),
    );
  }
}
