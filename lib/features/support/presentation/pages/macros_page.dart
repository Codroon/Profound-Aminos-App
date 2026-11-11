import 'package:flutter/material.dart';
import 'package:woo_management_app/core/di/injection_container.dart';
import 'package:woo_management_app/core/theme/app_tokens.dart';
import 'package:woo_management_app/features/audit/data/audit_log.dart';
import 'package:woo_management_app/features/audit/domain/audit_entry.dart';
import 'package:woo_management_app/widgets/app_toast.dart';
import 'package:woo_management_app/widgets/confirm_sheet.dart';
import 'package:woo_management_app/widgets/shared_appbar.dart';
import 'package:woo_management_app/widgets/status_view.dart';

import '../../data/macro_repository.dart';
import '../../domain/macro.dart';
import '../widgets/macro_edit_sheet.dart';
import '../widgets/macro_import_sheet.dart';

/// The team's saved replies: add, edit, delete. What's here is what the
/// composer's macro picker offers on every phone.
class MacrosPage extends StatefulWidget {
  const MacrosPage({super.key, this.repository, this.audit});

  final MacroRepository? repository;
  final AuditLog? audit;

  @override
  State<MacrosPage> createState() => _MacrosPageState();
}

class _MacrosPageState extends State<MacrosPage> {
  late final MacroRepository _repo = widget.repository ?? sl<MacroRepository>();
  late final AuditLog _audit = widget.audit ?? sl<AuditLog>();

  Future<void> _edit([Macro? existing]) async {
    final result = await MacroEditSheet.show(context, existing: existing);
    if (result == null || !mounted) return;
    try {
      final saved = await _repo.save(result);
      _audit.record(
        AuditEvent(
          action: 'support.macro',
          targetType: AuditTargetType.other,
          targetId: saved.id,
          label: saved.title,
          summary:
              existing == null
                  ? 'Added the macro "${saved.title}"'
                  : 'Edited the macro "${saved.title}"',
        ),
      );
      if (!mounted) return;
      AppToast.success(context, existing == null ? 'Macro added.' : 'Saved.');
    } catch (e) {
      logMacroError(e);
      if (!mounted) return;
      AppToast.error(context, 'Could not save the macro. Try again.');
    }
  }

  Future<void> _delete(Macro macro) async {
    final sure = await ConfirmSheet.show(
      context,
      title: 'Delete "${macro.title}"?',
      message: 'It disappears from the picker on every phone.',
      confirmLabel: 'Delete',
      destructive: true,
      icon: Icons.delete_outline_rounded,
    );
    if (!sure || !mounted) return;
    try {
      await _repo.delete(macro.id);
      _audit.record(
        AuditEvent(
          action: 'support.macro',
          targetType: AuditTargetType.other,
          targetId: macro.id,
          label: macro.title,
          summary: 'Deleted the macro "${macro.title}"',
        ),
      );
      if (!mounted) return;
      AppToast.success(context, 'Deleted.');
    } catch (e) {
      logMacroError(e);
      if (!mounted) return;
      AppToast.error(context, 'Could not delete the macro. Try again.');
    }
  }

  /// Richpanel's macros, pasted from its web app. Same title: updated;
  /// new title: added; nothing here is ever deleted by an import.
  Future<void> _import() async {
    final imported = await MacroImportSheet.show(context);
    if (imported == null || imported.isEmpty || !mounted) return;
    var added = 0;
    var updated = 0;
    var failed = 0;
    try {
      final existing = await _repo.watch().first;
      final byTitle = {for (final m in existing) m.title.toLowerCase(): m};
      for (final m in imported) {
        final old = byTitle[m.title.toLowerCase()];
        try {
          if (old == null) {
            await _repo.save(m);
            added++;
          } else if (old.body.trim() != m.body.trim()) {
            await _repo.save(old.copyWith(body: m.body));
            updated++;
          }
        } catch (e) {
          logMacroError(e);
          failed++;
        }
      }
    } catch (e) {
      logMacroError(e);
      if (!mounted) return;
      AppToast.error(context, 'Could not import the macros. Try again.');
      return;
    }
    if (added + updated > 0) {
      _audit.record(
        AuditEvent(
          action: 'support.macro',
          targetType: AuditTargetType.other,
          targetId: 'import',
          label: 'Macros',
          summary:
              'Imported macros from Richpanel: $added added, $updated updated',
        ),
      );
    }
    if (!mounted) return;
    if (failed > 0) {
      AppToast.error(
        context,
        'Imported $added, updated $updated, but $failed could not be saved.',
      );
    } else if (added + updated == 0) {
      AppToast.info(context, 'Nothing new. All ${imported.length} are already here.');
    } else {
      AppToast.success(context, 'Imported: $added added, $updated updated.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Scaffold(
      appBar: SharedAppbar(
        title: 'Macros',
        actions: [
          IconButton(
            tooltip: 'Import from Richpanel',
            icon: const Icon(Icons.download_rounded),
            onPressed: _import,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _edit(),
        backgroundColor: t.primary,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add_rounded),
        label: const Text('New macro'),
      ),
      body: StreamBuilder<List<Macro>>(
        stream: _repo.watch(),
        builder: (context, snap) {
          if (snap.hasError) {
            logMacroError(snap.error!);
            return StatusView.failed(
              title: 'Could not load macros',
              detail: 'Check the connection and come back.',
              actionLabel: 'Try again',
              onAction: () => setState(() {}),
            );
          }
          if (!snap.hasData) {
            return Center(
              child: SizedBox(
                width: 26,
                height: 26,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: t.primary,
                ),
              ),
            );
          }
          final macros = snap.data!;
          if (macros.isEmpty) {
            return const StatusView.empty(
              icon: Icons.bolt_outlined,
              title: 'No macros yet',
              detail:
                  'Save the replies the team types most: disclaimers, coupon '
                  'directions, shipping times. They show up in the reply box '
                  'on every phone.',
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
            physics: const BouncingScrollPhysics(),
            itemCount: macros.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, i) {
              final m = macros[i];
              return _MacroCard(
                macro: m,
                onTap: () => _edit(m),
                onDelete: () => _delete(m),
              );
            },
          );
        },
      ),
    );
  }
}

class _MacroCard extends StatelessWidget {
  const _MacroCard({
    required this.macro,
    required this.onTap,
    required this.onDelete,
  });

  final Macro macro;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: t.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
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
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      macro.preview,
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
              IconButton(
                tooltip: 'Delete',
                icon: Icon(Icons.delete_outline_rounded, color: t.textSecondary),
                onPressed: onDelete,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
