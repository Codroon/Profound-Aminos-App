import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:woo_management_app/core/di/injection_container.dart';
import 'package:woo_management_app/core/services/crediential_storage_service.dart';
import 'package:woo_management_app/core/services/firestore_credentials_service.dart';
import 'package:woo_management_app/core/theme/app_tokens.dart';
import 'package:woo_management_app/features/audit/data/audit_log.dart';
import 'package:woo_management_app/features/audit/domain/audit_entry.dart';
import 'package:woo_management_app/features/support/data/richpanel_api_client.dart';
import 'package:woo_management_app/features/support/data/richpanel_repository.dart';
import 'package:woo_management_app/widgets/app_toast.dart';
import 'package:woo_management_app/widgets/confirm_sheet.dart';
import 'package:woo_management_app/widgets/shared_appbar.dart';

/// Just the Richpanel key: see whether one is set, paste a new one, prove it
/// works against Richpanel before it is saved, then share it with the other
/// phones. The store keys live on their own screen; nobody rotating the
/// support key needs to see them.
class RichpanelKeyPage extends StatefulWidget {
  const RichpanelKeyPage({super.key});

  @override
  State<RichpanelKeyPage> createState() => _RichpanelKeyPageState();
}

class _RichpanelKeyPageState extends State<RichpanelKeyPage> {
  final _controller = TextEditingController();
  final _storage = CredentialStorageService();

  bool? _keySet;
  bool _busy = false;
  bool _reveal = false;

  @override
  void initState() {
    super.initState();
    _storage.getRichpanelKey().then((k) {
      if (mounted) setState(() => _keySet = (k ?? '').trim().isNotEmpty);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = (data?.text ?? '').trim();
    if (text.isEmpty) {
      if (mounted) AppToast.info(context, 'Nothing on the clipboard.');
      return;
    }
    setState(() => _controller.text = text);
  }

  /// Proves the key against Richpanel first: a key that cannot list the
  /// agents would only break the inbox, so it is never saved.
  Future<void> _testAndSave() async {
    final key = _controller.text.trim();
    if (key.isEmpty) {
      AppToast.info(context, 'Paste the key first.');
      return;
    }
    setState(() => _busy = true);
    final int agents;
    try {
      final probe = RichpanelApiClient(keyProvider: () async => key);
      final json = await probe.get('/users');
      final list = json['user'];
      agents = list is List ? list.length : 0;
    } on RichpanelException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      AppToast.error(context, e.userMessage);
      return;
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      AppToast.error(context, 'Could not reach Richpanel. Check the connection.');
      return;
    }

    await _storage.saveCredentials({'richpanelKey': key});
    sl<SupportDirectoryRepository>().clearCache();
    sl<AuditLog>().record(
      const AuditEvent(
        action: 'account.credentials',
        targetType: AuditTargetType.account,
        label: 'Richpanel API key',
        summary: 'Changed the Richpanel API key',
        details: {
          'set': ['richpanelKey'],
        },
      ),
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      _keySet = true;
      _controller.clear();
    });
    AppToast.success(
      context,
      'Richpanel accepted the key. $agents agents found. Saved on this phone.',
    );

    final share = await ConfirmSheet.show(
      context,
      title: 'Share with every phone?',
      message:
          'Every phone signs in with the same key. Sharing it means nobody '
          'else has to paste it. Only the Richpanel key changes.',
      confirmLabel: 'Share',
      icon: Icons.cloud_upload_outlined,
    );
    if (!share || !mounted) return;
    setState(() => _busy = true);
    try {
      await FirestoreCredentialsService().uploadCredentialsToFirestore();
      if (!mounted) return;
      AppToast.success(
        context,
        'Shared. Other phones get it at their next sign-in or Load from Cloud.',
      );
    } catch (e) {
      if (!mounted) return;
      AppToast.error(
        context,
        e is CredentialsCloudException
            ? e.message
            : 'Could not share the key. It is still saved on this phone.',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final status = switch (_keySet) {
      null => 'Checking this phone',
      true => 'A key is saved on this phone',
      false => 'No key on this phone yet',
    };
    return Scaffold(
      appBar: const SharedAppbar(title: 'Richpanel'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        physics: const BouncingScrollPhysics(),
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: t.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: t.border),
            ),
            child: Row(
              children: [
                Icon(
                  _keySet == true
                      ? Icons.verified_user_outlined
                      : Icons.key_off_outlined,
                  color: _keySet == true ? t.success : t.textSecondary,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    status,
                    style: TextStyle(
                      color: t.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Text(
            'New API key',
            style: TextStyle(
              color: t.textPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'From Richpanel: Settings, then API. A regenerated key replaces '
            'the old one everywhere, so paste it here and test it before '
            'anyone else signs in.',
            style: TextStyle(color: t.textSecondary, fontSize: 13, height: 1.4),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _controller,
            obscureText: !_reveal,
            enableSuggestions: false,
            autocorrect: false,
            style: TextStyle(color: t.textPrimary, fontSize: 14),
            decoration: InputDecoration(
              hintText: 'Paste the key',
              hintStyle: TextStyle(color: t.textSecondary),
              filled: true,
              fillColor: t.surface,
              suffixIcon: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: _reveal ? 'Hide' : 'Show',
                    icon: Icon(
                      _reveal
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                      color: t.textSecondary,
                    ),
                    onPressed: () => setState(() => _reveal = !_reveal),
                  ),
                  IconButton(
                    tooltip: 'Paste',
                    icon: Icon(Icons.content_paste_rounded, color: t.primary),
                    onPressed: _busy ? null : _paste,
                  ),
                ],
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: t.border),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: t.primary, width: 1.4),
              ),
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 48,
            child: FilledButton.icon(
              onPressed: _busy ? null : _testAndSave,
              style: FilledButton.styleFrom(
                backgroundColor: t.primary,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              icon:
                  _busy
                      ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: Colors.white,
                        ),
                      )
                      : const Icon(Icons.check_circle_outline_rounded),
              label: Text(_busy ? 'Checking with Richpanel' : 'Test and save'),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'The key is checked against Richpanel before it is saved, so a '
            'wrong one never breaks the inbox.',
            style: TextStyle(color: t.textSecondary, fontSize: 12.5),
          ),
        ],
      ),
    );
  }
}
