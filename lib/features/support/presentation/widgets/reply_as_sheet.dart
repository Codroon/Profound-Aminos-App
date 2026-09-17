import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/theme/app_tokens.dart';
import '../../domain/directory.dart';
import 'initials_avatar.dart';
import 'support_sheet.dart';

/// Which agent this phone replies as. Chosen once, remembered, changeable
/// from the composer.
class ReplyAsSheet extends StatelessWidget {
  const ReplyAsSheet({
    super.key,
    required this.agents,
    required this.scrollController,
    this.currentId,
  });

  final List<Agent> agents;
  final ScrollController scrollController;
  final String? currentId;

  static Future<Agent?> show(
    BuildContext context, {
    required List<Agent> agents,
    String? currentId,
  }) {
    return SupportSheet.showTall<Agent>(
      context,
      initialSize: 0.6,
      builder:
          (_, controller) => ReplyAsSheet(
            agents: agents,
            currentId: currentId,
            scrollController: controller,
          ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return SupportSheet(
      title: 'Reply as',
      subtitle: 'Customers see this name on replies sent from this phone',
      fill: true,
      child: ListView(
        controller: scrollController,
        padding: const EdgeInsets.only(top: 4, bottom: 16),
        children: [
          for (final a in agents)
            InkWell(
              onTap: () {
                HapticFeedback.selectionClick();
                Navigator.of(context).pop(a);
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    InitialsAvatar(
                      initials: a.initials,
                      seed: a.name,
                      size: 36,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            a.name,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight:
                                  a.id == currentId
                                      ? FontWeight.w700
                                      : FontWeight.w600,
                              color:
                                  a.id == currentId ? t.primary : t.textPrimary,
                            ),
                          ),
                          if (a.email != null)
                            Text(
                              a.email!,
                              style: TextStyle(
                                fontSize: 12,
                                color: t.textSecondary,
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (a.id == currentId)
                      Icon(Icons.check_circle, color: t.primary, size: 20),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
