import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/theme/app_tokens.dart';
import '../../data/macro_repository.dart';
import '../../domain/macro.dart';
import '../../domain/directory.dart';
import '../../domain/mention.dart';
import 'mention_picker_sheet.dart';
import 'macro_picker_sheet.dart';

/// Where replies and private notes are written.
///
/// One box, two modes. The note mode is coloured like the note bubbles it
/// produces, so the box itself says which of the two you're about to send —
/// the difference between "the customer gets this" and "they never will".
class ReplyComposer extends StatefulWidget {
  const ReplyComposer({
    super.key,
    required this.customerName,
    required this.replyAsName,
    required this.onSend,
    required this.onChangeIdentity,
    this.macros,
    this.macroContext = const MacroContext(),
    this.agents = const [],
  });

  /// Teammates who can be tagged in a private note.
  final List<Agent> agents;

  final String customerName;

  /// Saved replies for the Macros button; the button is hidden without it.
  final MacroRepository? macros;

  /// What a macro's placeholders are filled with on this conversation.
  final MacroContext macroContext;

  /// The chosen agent's name, or null when nobody has been picked yet.
  final String? replyAsName;
  final void Function(String body, bool privateNote) onSend;
  final VoidCallback onChangeIdentity;

  @override
  State<ReplyComposer> createState() => ReplyComposerState();
}

class ReplyComposerState extends State<ReplyComposer> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focus = FocusNode();
  bool _note = false;
  bool _hasText = false;

  /// Teammates tagged in the note being written, by id. Applied only when
  /// the note is sent; a token the person deleted again is simply skipped.
  final Map<String, MentionTarget> _mentions = {};

  @override
  void initState() {
    super.initState();
    _controller.addListener(() {
      final has = _controller.text.trim().isNotEmpty;
      if (has != _hasText) setState(() => _hasText = has);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// Drops a saved reply in at the cursor, or replaces the selection.
  Future<void> _pickMacro() async {
    final repo = widget.macros;
    if (repo == null) return;
    final text = await MacroPickerSheet.show(
      context,
      repository: repo,
      fill: widget.macroContext,
    );
    if (text == null || !mounted) return;
    final current = _controller.text;
    final sel = _controller.selection;
    final start = sel.isValid ? sel.start : current.length;
    final end = sel.isValid ? sel.end : current.length;
    final next = current.replaceRange(start, end, text);
    _controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: start + text.length),
    );
    _focus.requestFocus();
  }

  /// Tags a teammate: drops "@Name " at the cursor and remembers who it is.
  Future<void> _mention() async {
    final target = await MentionPickerSheet.show(
      context,
      agents: widget.agents,
    );
    if (target == null || !mounted) return;
    _mentions[target.id] = target;
    final text = _controller.text;
    final sel = _controller.selection;
    final start = sel.isValid ? sel.start : text.length;
    final end = sel.isValid ? sel.end : text.length;
    final needsSpace = start > 0 && text[start - 1].trim().isNotEmpty;
    final insert = '${needsSpace ? ' ' : ''}${target.token} ';
    _controller.value = TextEditingValue(
      text: text.replaceRange(start, end, insert),
      selection: TextSelection.collapsed(offset: start + insert.length),
    );
    _focus.requestFocus();
  }

  void _send() {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    HapticFeedback.lightImpact();
    final tagged = [
      for (final m in _mentions.values)
        if (MentionMarkup.stillMentioned(text, m)) m,
    ];
    // A public reply never carries mention markup: the customer would see it.
    final body =
        _note && tagged.isNotEmpty ? MentionMarkup.noteHtml(text, tagged) : text;
    widget.onSend(body, _note);
    _mentions.clear();
    _controller.clear();
    // Keep the keyboard: a second message usually follows the first.
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final noteBg = dark ? const Color(0xFF33261A) : const Color(0xFFFBF0DC);
    final noteFg = dark ? const Color(0xFFE0A75C) : const Color(0xFF8A5A08);

    return Container(
      decoration: BoxDecoration(
        color: t.surface,
        border: Border(top: BorderSide(color: t.border.withValues(alpha: 0.6))),
      ),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                _ModeToggle(
                  note: _note,
                  noteColor: noteFg,
                  onChanged: (v) => setState(() => _note = v),
                ),
                const Spacer(),
                if (_note && widget.agents.isNotEmpty)
                  IconButton(
                    tooltip: 'Tag a teammate',
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 32,
                    ),
                    icon: Icon(
                      Icons.alternate_email_rounded,
                      size: 20,
                      color: noteFg,
                    ),
                    onPressed: _mention,
                  ),
                if (widget.macros != null)
                  IconButton(
                    tooltip: 'Macros',
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 32,
                    ),
                    icon: Icon(Icons.bolt_rounded, size: 20, color: t.primary),
                    onPressed: _pickMacro,
                  ),
                InkWell(
                  onTap: widget.onChangeIdentity,
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 4,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          widget.replyAsName == null
                              ? 'Choose who you reply as'
                              : 'Replying as ${widget.replyAsName}',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color:
                                widget.replyAsName == null
                                    ? t.primary
                                    : t.textSecondary,
                          ),
                        ),
                        Icon(
                          Icons.expand_more_rounded,
                          size: 16,
                          color:
                              widget.replyAsName == null
                                  ? t.primary
                                  : t.textSecondary,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    decoration: BoxDecoration(
                      color: _note ? noteBg : t.background,
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(
                        color:
                            _note
                                ? noteFg.withValues(alpha: 0.5)
                                : t.border.withValues(alpha: 0.8),
                      ),
                    ),
                    child: TextField(
                      controller: _controller,
                      focusNode: _focus,
                      minLines: 1,
                      maxLines: 5,
                      textCapitalization: TextCapitalization.sentences,
                      keyboardType: TextInputType.multiline,
                      style: TextStyle(
                        fontSize: 14.5,
                        height: 1.35,
                        color: t.textPrimary,
                      ),
                      decoration: InputDecoration(
                        hintText:
                            _note
                                ? 'Private note. ${widget.customerName} won\'t see this'
                                : 'Reply to ${widget.customerName}…',
                        hintStyle: TextStyle(
                          fontSize: 14,
                          color:
                              _note
                                  ? noteFg.withValues(alpha: 0.8)
                                  : t.textSecondary,
                        ),
                        isDense: true,
                        border: InputBorder.none,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 11,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                _SendButton(
                  enabled: _hasText,
                  color: _note ? noteFg : t.primary,
                  onTap: _send,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ModeToggle extends StatelessWidget {
  const _ModeToggle({
    required this.note,
    required this.noteColor,
    required this.onChanged,
  });

  final bool note;
  final Color noteColor;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    Widget segment(String label, bool isNote) {
      final selected = isNote == note;
      final color = isNote ? noteColor : t.primary;
      return InkWell(
        onTap: () {
          if (selected) return;
          HapticFeedback.selectionClick();
          onChanged(isNote);
        },
        borderRadius: BorderRadius.circular(999),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(
            color:
                selected ? color.withValues(alpha: 0.16) : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (isNote) ...[
                Icon(
                  Icons.lock_outline_rounded,
                  size: 12,
                  color: selected ? color : t.textSecondary,
                ),
                const SizedBox(width: 4),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: selected ? color : t.textSecondary,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: t.background,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: t.border.withValues(alpha: 0.7)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [segment('Reply', false), segment('Note', true)],
      ),
    );
  }
}

class _SendButton extends StatelessWidget {
  const _SendButton({
    required this.enabled,
    required this.color,
    required this.onTap,
  });

  final bool enabled;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Semantics(
      button: true,
      enabled: enabled,
      label: 'Send',
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          color: enabled ? color : t.border.withValues(alpha: 0.5),
          shape: BoxShape.circle,
        ),
        child: Material(
          color: Colors.transparent,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: enabled ? onTap : null,
            child: Icon(
              Icons.arrow_upward_rounded,
              size: 22,
              color: enabled ? Colors.white : t.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}
