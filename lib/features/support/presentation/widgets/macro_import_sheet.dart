import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:woo_management_app/core/theme/app_tokens.dart';

import '../../domain/macro.dart';
import '../../domain/macro_import.dart';
import 'support_sheet.dart';

/// Paste Richpanel's macro export, see what was found, import it. Returns
/// the macros to import, or null when dismissed.
class MacroImportSheet extends StatefulWidget {
  const MacroImportSheet({super.key});

  static Future<List<Macro>?> show(BuildContext context) {
    return SupportSheet.showTall<List<Macro>>(
      context,
      initialSize: 0.85,
      builder: (_, controller) => const MacroImportSheet(),
    );
  }

  @override
  State<MacroImportSheet> createState() => _MacroImportSheetState();
}

class _MacroImportSheetState extends State<MacroImportSheet> {
  final TextEditingController _text = TextEditingController();
  List<Macro> _found = const [];

  /// What a macros.json in the app's own folder held, if there was one.
  List<Macro>? _fromFile;
  String? _fileNote;

  @override
  void initState() {
    super.initState();
    _text.addListener(_parse);
    _loadFileIfAny();
  }

  /// A macros.json placed in the app's own cache or files folder stands in
  /// for the paste. The clipboard cannot always carry the export (the
  /// Android emulator's shared clipboard drops anything this large), and a
  /// file can be put there with adb on a debug build.
  Future<void> _loadFileIfAny() async {
    try {
      File? file;
      for (final dir in [
        await getTemporaryDirectory(),
        await getApplicationSupportDirectory(),
        Directory.systemTemp,
      ]) {
        final candidate = File('${dir.path}${Platform.pathSeparator}macros.json');
        if (await candidate.exists()) {
          file = candidate;
          break;
        }
      }
      if (file == null) return;
      final found = MacroImport.parse(await file.readAsString());
      if (!mounted) return;
      setState(() {
        _fromFile = found;
        if (_text.text.trim().isEmpty) _found = found;
        _fileNote =
            found.isEmpty
                ? 'A macros.json was found in the app folder but holds no '
                    'macros.'
                : 'Loaded from the macros.json in the app folder. Paste '
                    'below to use something else instead.';
      });
    } catch (_) {
      // No file, or unreadable: the paste box is the normal way in.
    }
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _parse() {
    final text = _text.text;
    final found =
        text.trim().isEmpty && _fromFile != null
            ? _fromFile!
            : MacroImport.parse(text);
    if (found.length != _found.length || !mounted) {
      setState(() => _found = found);
    } else {
      _found = found;
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final hasText = _text.text.trim().isNotEmpty;
    final count = _found.length;
    return SupportSheet(
      title: 'Import macros',
      subtitle: 'Paste the export from Richpanel',
      fill: true,
      trailing: TextButton(
        onPressed: count == 0 ? null : () => Navigator.pop(context, _found),
        child: Text(
          count == 0 ? 'Import' : 'Import $count',
          style: TextStyle(
            fontWeight: FontWeight.w700,
            color: count == 0 ? t.textSecondary : t.primary,
          ),
        ),
      ),
      child: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          4,
          16,
          16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        children: [
          Text(
            'On a computer, open Richpanel, press F12, choose Network and '
            'reload the page. Click the request named macros, open its '
            'Response, select all, copy, and paste it below.',
            style: TextStyle(
              color: t.textSecondary,
              fontSize: 12.5,
              height: 1.4,
            ),
          ),
          if (_fileNote != null) ...[
            const SizedBox(height: 8),
            Text(
              _fileNote!,
              style: TextStyle(
                color: t.primary,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 12),
          TextField(
            controller: _text,
            minLines: 6,
            maxLines: 10,
            autofocus: true,
            keyboardType: TextInputType.multiline,
            style: TextStyle(
              color: t.textPrimary,
              fontSize: 12.5,
              fontFamily: 'monospace',
            ),
            decoration: InputDecoration(
              hintText: 'Paste here',
              hintStyle: TextStyle(color: t.textSecondary, fontSize: 14),
              filled: true,
              fillColor: t.background,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 12,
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
          const SizedBox(height: 12),
          if (hasText && count == 0)
            Text(
              'No macros found in that text. Check that the whole response '
              'was copied.',
              style: TextStyle(color: t.error, fontSize: 13),
            ),
          if (count > 0) ...[
            Text(
              count == 1 ? 'Found 1 macro' : 'Found $count macros',
              style: TextStyle(
                color: t.textPrimary,
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            for (final m in _found.take(5))
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  '${m.title}: ${m.preview}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: t.textSecondary, fontSize: 12.5),
                ),
              ),
            if (count > 5)
              Text(
                'and ${count - 5} more',
                style: TextStyle(color: t.textSecondary, fontSize: 12.5),
              ),
            const SizedBox(height: 8),
            Text(
              'A macro with the same title as one already here is updated. '
              'The rest are added. Nothing is deleted.',
              style: TextStyle(
                color: t.textSecondary,
                fontSize: 12.5,
                height: 1.4,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
