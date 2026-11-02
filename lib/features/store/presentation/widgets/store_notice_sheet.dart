import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/di/injection_container.dart';
import '../../../audit/data/audit_log.dart';
import '../../../audit/domain/audit_entry.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../widgets/app_toast.dart';
import '../../data/store_notice_repository.dart';
import '../../data/woo_api_client.dart';

/// Edit the banner WooCommerce shows across the top of the shop.
///
/// One switch and one line of text; the whole point is that a shipping
/// delay or a holiday closure can be announced from a phone in ten
/// seconds. Save writes the text before the switch so a failure never
/// turns the banner on with stale copy.
class StoreNoticeSheet extends StatefulWidget {
  const StoreNoticeSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      useSafeArea: true,
      builder: (_) => const StoreNoticeSheet(),
    );
  }

  @override
  State<StoreNoticeSheet> createState() => _StoreNoticeSheetState();
}

class _StoreNoticeSheetState extends State<StoreNoticeSheet> {
  final StoreNoticeRepository _repo = sl<StoreNoticeRepository>();
  final TextEditingController _text = TextEditingController();

  StoreNotice? _loaded;
  bool _enabled = false;
  bool _loading = true;
  bool _saving = false;
  String? _error;

  static const int maxLength = 200;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final notice = await _repo.fetch();
      if (!mounted) return;
      setState(() {
        _loaded = notice;
        _enabled = notice.enabled;
        _text.text = notice.text;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = switch (e) {
          StoreNoticeUnavailable() => StoreNoticeUnavailable.userMessage,
          WooApiException(kind: WooApiErrorKind.noCredentials) =>
            "The WordPress username and app password aren't set. Add them "
                'under API credentials.',
          WooApiException() => e.userMessage,
          _ => "Couldn't load the store notice.",
        };
      });
    }
  }

  bool get _dirty =>
      _loaded != null &&
      (_enabled != _loaded!.enabled || _text.text.trim() != _loaded!.text);

  Future<void> _save() async {
    final text = _text.text.trim();
    if (_enabled && text.isEmpty) {
      AppToast.error(context, 'Write the notice before switching it on.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _saving = true);
    try {
      final saved = await _repo.save(
        StoreNotice(enabled: _enabled, text: text),
      );
      if (!mounted) return;
      final was = _loaded;
      sl<AuditLog>().record(
        AuditEvent(
          action: 'store.notice',
          targetType: AuditTargetType.store,
          targetId: 'notice',
          label: 'Store notice',
          summary:
              was != null && was.enabled != saved.enabled
                  ? (saved.enabled
                      ? 'Turned the store notice on'
                      : 'Turned the store notice off')
                  : 'Changed the store notice',
          details: {'enabled': saved.enabled, 'text': auditExcerpt(saved.text)},
        ),
      );
      HapticFeedback.mediumImpact();
      Navigator.of(context).pop();
      AppToast.success(
        context,
        saved.enabled ? 'Notice is live on the shop.' : 'Notice hidden.',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      AppToast.error(context, switch (e) {
        StoreNoticeUnavailable() => StoreNoticeUnavailable.userMessage,
        WooApiException() => e.userMessage,
        _ => "Couldn't save the notice.",
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    return AnimatedPadding(
      duration: const Duration(milliseconds: 150),
      padding: EdgeInsets.only(bottom: inset),
      child: Container(
        decoration: BoxDecoration(
          color: t.background,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: t.textSecondary.withValues(alpha: 0.3),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  'Store notice',
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                    color: t.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'A banner across the top of every page of the shop.',
                  style: TextStyle(fontSize: 13.5, color: t.textSecondary),
                ),
                const SizedBox(height: 18),
                if (_loading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 40),
                    child: Center(
                      child: SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  )
                else if (_error != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Column(
                      children: [
                        Text(
                          _error!,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 14,
                            color: t.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextButton(
                          onPressed: _load,
                          child: const Text('Try again'),
                        ),
                      ],
                    ),
                  )
                else ...[
                  _SwitchRow(
                    label: 'Show notice',
                    value: _enabled,
                    onChanged:
                        _saving ? null : (v) => setState(() => _enabled = v),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _text,
                    enabled: !_saving,
                    maxLength: maxLength,
                    maxLines: 3,
                    minLines: 2,
                    textCapitalization: TextCapitalization.sentences,
                    onChanged: (_) => setState(() {}),
                    style: TextStyle(fontSize: 15, color: t.textPrimary),
                    cursorColor: t.primary,
                    decoration: InputDecoration(
                      hintText: 'e.g. Orders placed after 2 pm ship Monday.',
                      hintStyle: TextStyle(
                        color: t.textSecondary.withValues(alpha: 0.7),
                      ),
                      filled: true,
                      fillColor: t.surface,
                      counterStyle: TextStyle(
                        fontSize: 11.5,
                        color: t.textSecondary,
                      ),
                      contentPadding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: t.border),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: t.border),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: t.primary, width: 1.6),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  FilledButton(
                    onPressed: _saving || !_dirty ? null : _save,
                    style: FilledButton.styleFrom(
                      backgroundColor: t.primary,
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: t.primary.withValues(
                        alpha: 0.35,
                      ),
                      disabledForegroundColor: Colors.white70,
                      minimumSize: const Size.fromHeight(50),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      textStyle: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    child:
                        _saving
                            ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.2,
                                color: Colors.white,
                              ),
                            )
                            : Text(_enabled ? 'Publish notice' : 'Save'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 6, 8, 6),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: t.border),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: t.textPrimary,
              ),
            ),
          ),
          Switch.adaptive(
            value: value,
            onChanged: onChanged,
            activeTrackColor: t.primary,
            inactiveThumbColor: t.textSecondary,
            inactiveTrackColor: t.border.withValues(alpha: 0.6),
            trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
          ),
        ],
      ),
    );
  }
}
