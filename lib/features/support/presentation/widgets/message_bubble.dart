import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/theme/app_tokens.dart';
import '../../../../core/utils/html_text.dart';
import '../../bloc/conversation_bloc.dart';
import '../../domain/ticket.dart';
import 'linkified_text.dart';

/// Colours for one side of the conversation.
class _BubbleStyle {
  const _BubbleStyle({
    required this.background,
    required this.foreground,
    required this.meta,
    this.border,
  });

  final Color background;
  final Color foreground;
  final Color meta;
  final Color? border;

  static _BubbleStyle forKind(BuildContext context, MessageKind kind) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    switch (kind) {
      case MessageKind.customer:
        return _BubbleStyle(
          background: t.surface,
          foreground: t.textPrimary,
          meta: t.textSecondary,
          border: t.border.withValues(alpha: dark ? 0.6 : 0.9),
        );
      case MessageKind.agent:
        return _BubbleStyle(
          background: t.primary,
          foreground: Colors.white,
          meta: Colors.white.withValues(alpha: 0.75),
        );
      case MessageKind.note:
        // The amber of the "waiting" status pill: unmistakably not a reply.
        return dark
            ? const _BubbleStyle(
              background: Color(0xFF33261A),
              foreground: Color(0xFFF3DFBC),
              meta: Color(0xFFE0A75C),
              border: Color(0xFF5A4227),
            )
            : const _BubbleStyle(
              background: Color(0xFFFBF0DC),
              foreground: Color(0xFF4A3306),
              meta: Color(0xFF8A5A08),
              border: Color(0xFFEBD3A6),
            );
      case MessageKind.system:
        return _BubbleStyle(
          background: Colors.transparent,
          foreground: t.textSecondary,
          meta: t.textSecondary,
        );
    }
  }
}

String _clock(DateTime? d) =>
    d == null ? '' : DateFormat.jm().format(d.toLocal());

/// One message in the thread.
///
/// Customer on the left, the team on the right; private notes in amber with a
/// lock so nobody mistakes one for something the customer saw. Quoted email
/// history is folded away by default — it's already on screen as the earlier
/// bubbles.
class MessageBubble extends StatefulWidget {
  const MessageBubble({
    super.key,
    required this.message,
    required this.authorName,
    this.showAuthor = true,
  });

  final TicketMessage message;
  final String authorName;
  final bool showAuthor;

  @override
  State<MessageBubble> createState() => _MessageBubbleState();
}

class _MessageBubbleState extends State<MessageBubble> {
  bool _showQuoted = false;

  @override
  Widget build(BuildContext context) {
    final m = widget.message;
    if (m.kind == MessageKind.system) {
      return _SystemLine(text: m.text, time: m.createdAt);
    }

    final style = _BubbleStyle.forKind(context, m.kind);
    final outgoing = m.kind != MessageKind.customer;
    final split = splitQuotedText(m.text);

    return _BubbleFrame(
      outgoing: outgoing,
      style: style,
      children: [
        if (m.kind == MessageKind.note) _NoteLabel(color: style.meta),
        if (widget.showAuthor && !outgoing)
          Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: Text(
              widget.authorName,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: style.meta,
              ),
            ),
          ),
        if (m.isContactForm)
          _ContactFormCard(fields: m.formFields!, style: style)
        else if (split.visible.isNotEmpty)
          LinkifiedText(
            split.visible,
            style: TextStyle(
              fontSize: 14.5,
              height: 1.38,
              color: style.foreground,
            ),
            linkColor: outgoing ? style.foreground : context.tokens.primary,
          ),
        if (!m.isContactForm && split.hasQuoted) ...[
          const SizedBox(height: 6),
          GestureDetector(
            onTap: () => setState(() => _showQuoted = !_showQuoted),
            behavior: HitTestBehavior.opaque,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  _showQuoted
                      ? Icons.unfold_less_rounded
                      : Icons.more_horiz_rounded,
                  size: 16,
                  color: style.meta,
                ),
                const SizedBox(width: 4),
                Text(
                  _showQuoted ? 'Hide quoted text' : 'Show quoted text',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: style.meta,
                  ),
                ),
              ],
            ),
          ),
          if (_showQuoted)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Container(
                padding: const EdgeInsets.only(left: 10),
                decoration: BoxDecoration(
                  border: Border(
                    left: BorderSide(
                      color: style.meta.withValues(alpha: 0.6),
                      width: 2,
                    ),
                  ),
                ),
                child: Text(
                  split.quoted!,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.35,
                    color: style.foreground.withValues(alpha: 0.75),
                  ),
                ),
              ),
            ),
        ],
        if (m.hasAttachments) ...[
          const SizedBox(height: 8),
          _Attachments(urls: m.attachments, style: style),
        ],
        const SizedBox(height: 4),
        Align(
          alignment: Alignment.centerRight,
          child: Text(
            _clock(m.createdAt),
            style: TextStyle(fontSize: 10.5, color: style.meta),
          ),
        ),
      ],
    );
  }
}

/// A reply the user has sent that the server hasn't confirmed yet.
class OutboxBubble extends StatelessWidget {
  const OutboxBubble({
    super.key,
    required this.message,
    required this.onRetry,
    required this.onDiscard,
  });

  final OutboxMessage message;
  final VoidCallback onRetry;
  final VoidCallback onDiscard;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final kind = message.privateNote ? MessageKind.note : MessageKind.agent;
    final style = _BubbleStyle.forKind(context, kind);

    return _BubbleFrame(
      outgoing: true,
      style: style,
      children: [
        if (message.privateNote) _NoteLabel(color: style.meta),
        Text(
          // A note with mentions is sent as markup; show it as words.
          htmlToPlainText(message.body),
          style: TextStyle(
            fontSize: 14.5,
            height: 1.38,
            color: style.foreground,
          ),
        ),
        const SizedBox(height: 6),
        if (message.isFailed)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline_rounded, size: 14, color: t.error),
              const SizedBox(width: 4),
              Text(
                'Not sent',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: t.error,
                ),
              ),
              const SizedBox(width: 10),
              _InlineAction(
                label: 'Retry',
                color: style.foreground,
                onTap: onRetry,
              ),
              const SizedBox(width: 10),
              _InlineAction(
                label: 'Discard',
                color: style.meta,
                onTap: onDiscard,
              ),
            ],
          )
        else
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 10,
                height: 10,
                child: CircularProgressIndicator(
                  strokeWidth: 1.5,
                  valueColor: AlwaysStoppedAnimation<Color>(style.meta),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                'Sending…',
                style: TextStyle(fontSize: 10.5, color: style.meta),
              ),
            ],
          ),
      ],
    );
  }
}

/// "Today", "Yesterday", or the date — between days in the thread.
class DaySeparator extends StatelessWidget {
  const DaySeparator(this.day, {super.key});

  final DateTime day;

  static String label(DateTime day) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final d = DateTime(day.year, day.month, day.day);
    final diff = today.difference(d).inDays;
    if (diff == 0) return 'Today';
    if (diff == 1) return 'Yesterday';
    if (d.year == now.year) return DateFormat('EEEE, d MMM').format(d);
    return DateFormat('d MMM yyyy').format(d);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
          decoration: BoxDecoration(
            color: t.border.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            label(day),
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.2,
              color: t.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class _BubbleFrame extends StatelessWidget {
  const _BubbleFrame({
    required this.outgoing,
    required this.style,
    required this.children,
  });

  final bool outgoing;
  final _BubbleStyle style;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final maxWidth = MediaQuery.sizeOf(context).width * 0.8;
    return Align(
      alignment: outgoing ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 3),
        constraints: BoxConstraints(maxWidth: maxWidth),
        padding: const EdgeInsets.fromLTRB(12, 9, 12, 7),
        decoration: BoxDecoration(
          color: style.background,
          border:
              style.border == null ? null : Border.all(color: style.border!),
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(18),
            topRight: const Radius.circular(18),
            bottomLeft: Radius.circular(outgoing ? 18 : 5),
            bottomRight: Radius.circular(outgoing ? 5 : 18),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: children,
        ),
      ),
    );
  }
}

/// The contact widget's opening form, as the card it should have been.
class _ContactFormCard extends StatelessWidget {
  const _ContactFormCard({required this.fields, required this.style});

  final List<ContactFormField> fields;
  final _BubbleStyle style;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.list_alt_rounded, size: 13, color: style.meta),
            const SizedBox(width: 4),
            Text(
              'CONTACT FORM',
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8,
                color: style.meta,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        for (final f in fields)
          Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 58,
                  child: Text(
                    f.label,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      height: 1.4,
                      color: style.meta,
                    ),
                  ),
                ),
                Expanded(
                  child: LinkifiedText(
                    f.value,
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.4,
                      fontWeight:
                          f.label == 'Topic'
                              ? FontWeight.w600
                              : FontWeight.w400,
                      color: style.foreground,
                    ),
                    linkColor: context.tokens.primary,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _NoteLabel extends StatelessWidget {
  const _NoteLabel({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.lock_outline_rounded, size: 12, color: color),
          const SizedBox(width: 4),
          Text(
            'Private note',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.2,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

/// Auto-replies and other automation: a quiet centred line, not a bubble
/// that looks like someone on the team typed it.
class _SystemLine extends StatelessWidget {
  const _SystemLine({required this.text, this.time});

  final String text;
  final DateTime? time;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 24),
      child: Column(
        children: [
          Text(
            previewText(text, maxLength: 220),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              height: 1.35,
              fontStyle: FontStyle.italic,
              color: t.textSecondary.withValues(alpha: 0.9),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            'Auto-reply · ${_clock(time)}',
            style: TextStyle(
              fontSize: 10.5,
              color: t.textSecondary.withValues(alpha: 0.7),
            ),
          ),
        ],
      ),
    );
  }
}

class _InlineAction extends StatelessWidget {
  const _InlineAction({
    required this.label,
    required this.color,
    required this.onTap,
  });

  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          decoration: TextDecoration.underline,
          decorationColor: color,
          color: color,
        ),
      ),
    );
  }
}

final RegExp _imageUrl = RegExp(
  r'\.(jpe?g|png|gif|webp|heic)(\?.*)?$',
  caseSensitive: false,
);

/// Images inline, anything else as a file chip; both open externally.
class _Attachments extends StatelessWidget {
  const _Attachments({required this.urls, required this.style});

  final List<String> urls;
  final _BubbleStyle style;

  static String _fileName(String url) {
    final path = Uri.tryParse(url)?.path ?? url;
    final name = path.split('/').where((s) => s.isNotEmpty).lastOrNull ?? url;
    return Uri.decodeComponent(name);
  }

  Future<void> _open(String url) async {
    final uri = Uri.tryParse(url);
    if (uri != null) await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final url in urls)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child:
                _imageUrl.hasMatch(url)
                    ? GestureDetector(
                      onTap: () => _open(url),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: CachedNetworkImage(
                          imageUrl: url,
                          height: 180,
                          fit: BoxFit.cover,
                          placeholder:
                              (_, __) => Container(
                                height: 180,
                                width: 220,
                                color: style.meta.withValues(alpha: 0.15),
                              ),
                          errorWidget:
                              (_, __, ___) => _FileChip(
                                name: _fileName(url),
                                style: style,
                                onTap: () => _open(url),
                              ),
                        ),
                      ),
                    )
                    : _FileChip(
                      name: _fileName(url),
                      style: style,
                      onTap: () => _open(url),
                    ),
          ),
      ],
    );
  }
}

class _FileChip extends StatelessWidget {
  const _FileChip({
    required this.name,
    required this.style,
    required this.onTap,
  });

  final String name;
  final _BubbleStyle style;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: style.foreground.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: style.meta.withValues(alpha: 0.4)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.attach_file_rounded, size: 15, color: style.meta),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: style.foreground,
                ),
              ),
            ),
            const SizedBox(width: 4),
            Icon(Icons.open_in_new_rounded, size: 13, color: style.meta),
          ],
        ),
      ),
    );
  }
}
