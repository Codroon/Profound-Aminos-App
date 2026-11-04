import 'package:flutter/material.dart';
import 'package:woo_management_app/core/theme/app_tokens.dart';
import 'package:woo_management_app/widgets/status_view.dart';

import '../../data/macro_repository.dart';
import '../../domain/macro.dart';
import 'support_sheet.dart';

/// Pick a saved reply for the composer. Returns the macro body with its
/// placeholders already filled for this conversation, or null.
class MacroPickerSheet extends StatefulWidget {
  const MacroPickerSheet({
    super.key,
    required this.repository,
    required this.context,
  });

  final MacroRepository repository;
  final MacroContext context;

  static Future<String?> show(
    BuildContext context, {
    required MacroRepository repository,
    required MacroContext fill,
  }) {
    return SupportSheet.showTall<String>(
      context,
      builder:
          (_, controller) =>
              MacroPickerSheet(repository: repository, context: fill),
    );
  }

  @override
  State<MacroPickerSheet> createState() => _MacroPickerSheetState();
}

class _MacroPickerSheetState extends State<MacroPickerSheet> {
  String _query = '';

  List<Macro> _filter(List<Macro> all) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return all;
    return [
      for (final m in all)
        if (m.title.toLowerCase().contains(q) ||
            m.body.toLowerCase().contains(q))
          m,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return SupportSheet(
      title: 'Macros',
      subtitle: 'Tap one to drop it into the reply',
      fill: true,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: SheetSearchField(
              hint: 'Search macros',
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          Expanded(
            child: StreamBuilder<List<Macro>>(
              stream: widget.repository.watch(),
              builder: (context, snap) {
                if (snap.hasError) {
                  return const StatusView.failed(
                    title: 'Could not load macros',
                    detail: 'Check the connection and try again.',
                  );
                }
                if (!snap.hasData) {
                  return Center(
                    child: SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.5,
                        color: t.primary,
                      ),
                    ),
                  );
                }
                final macros = _filter(snap.data!);
                if (macros.isEmpty) {
                  return StatusView.empty(
                    icon: Icons.bolt_outlined,
                    title:
                        snap.data!.isEmpty
                            ? 'No macros yet'
                            : 'Nothing matches "$_query"',
                    detail:
                        snap.data!.isEmpty
                            ? 'Add them under Settings, Team, Macros.'
                            : null,
                  );
                }
                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                  itemCount: macros.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, i) {
                    final m = macros[i];
                    final filled = MacroText.fill(m.body, widget.context);
                    return _MacroOption(
                      macro: m,
                      filledPreview: filled,
                      onTap: () => Navigator.pop(context, filled),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _MacroOption extends StatelessWidget {
  const _MacroOption({
    required this.macro,
    required this.filledPreview,
    required this.onTap,
  });

  final Macro macro;
  final String filledPreview;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final firstLine = filledPreview.trim().split(RegExp(r'\r?\n')).first;
    return Material(
      color: t.background,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: t.border.withValues(alpha: dark ? 0.55 : 0.75),
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      macro.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: t.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      firstLine,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: t.textSecondary,
                        fontSize: 12.5,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.add_circle_outline_rounded, color: t.primary),
            ],
          ),
        ),
      ),
    );
  }
}
