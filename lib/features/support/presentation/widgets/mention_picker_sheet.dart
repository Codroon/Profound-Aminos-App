import 'package:flutter/material.dart';
import 'package:woo_management_app/core/theme/app_tokens.dart';
import 'package:woo_management_app/widgets/status_view.dart';

import '../../domain/directory.dart';
import '../../domain/mention.dart';
import 'initials_avatar.dart';
import 'support_sheet.dart';

/// Pick a teammate to tag in a private note. Returns the mention, or null.
class MentionPickerSheet extends StatefulWidget {
  const MentionPickerSheet({super.key, required this.agents});

  final List<Agent> agents;

  static Future<MentionTarget?> show(
    BuildContext context, {
    required List<Agent> agents,
  }) {
    return SupportSheet.showTall<MentionTarget>(
      context,
      initialSize: 0.6,
      builder: (_, controller) => MentionPickerSheet(agents: agents),
    );
  }

  @override
  State<MentionPickerSheet> createState() => _MentionPickerSheetState();
}

class _MentionPickerSheetState extends State<MentionPickerSheet> {
  String _query = '';

  List<Agent> get _shown {
    final q = _query.trim().toLowerCase();
    final all = widget.agents.where((a) => a.name.trim().isNotEmpty).toList();
    if (q.isEmpty) return all;
    return [
      for (final a in all)
        if (a.name.toLowerCase().contains(q) ||
            (a.email ?? '').toLowerCase().contains(q))
          a,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final agents = _shown;
    return SupportSheet(
      title: 'Tag a teammate',
      subtitle: 'They get a mention notification in Richpanel',
      fill: true,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: SheetSearchField(
              hint: 'Search the team',
              autofocus: true,
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          Expanded(
            child:
                agents.isEmpty
                    ? StatusView.empty(
                      icon: Icons.alternate_email_rounded,
                      title:
                          widget.agents.isEmpty
                              ? 'The team list has not loaded'
                              : 'Nobody matches "$_query"',
                    )
                    : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                      itemCount: agents.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 6),
                      itemBuilder: (context, i) {
                        final a = agents[i];
                        return Material(
                          color: t.background,
                          borderRadius: BorderRadius.circular(12),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap:
                                () => Navigator.pop(
                                  context,
                                  MentionTarget(
                                    id: a.id,
                                    name: a.name.trim(),
                                    email: a.email,
                                  ),
                                ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              child: Row(
                                children: [
                                  InitialsAvatar(
                                    initials: _initials(a.name),
                                    seed: a.name,
                                    size: 32,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          a.name.trim(),
                                          style: TextStyle(
                                            color: t.textPrimary,
                                            fontSize: 14,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        if ((a.email ?? '').isNotEmpty)
                                          Text(
                                            a.email!,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: t.textSecondary,
                                              fontSize: 12,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  Icon(
                                    Icons.alternate_email_rounded,
                                    size: 18,
                                    color: t.primary,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
          ),
        ],
      ),
    );
  }

  static String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
    return parts.take(2).map((p) => p[0].toUpperCase()).join();
  }
}
