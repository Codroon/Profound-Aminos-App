/// Plain-text projections of the HTML that support channels send.
///
/// Richpanel's `plain_body` is not reliably plain: about half the comments in
/// the live account carry `<p>` and `<br>` tags in it, and email bodies arrive
/// as whole documents with `<style>` blocks and the quoted thread underneath.
/// The inbox needs one readable line and the conversation needs readable
/// paragraphs. Both come from here, by string work, so a list of twenty
/// tickets never has to spin up a rendering engine.
library;

final RegExp _tagLike = RegExp(r'<[a-zA-Z!/][^>]*>');
final RegExp _comments = RegExp(r'<!--[\s\S]*?-->');
final RegExp _dropBlocks = RegExp(
  r'<(style|script|head|title)\b[^>]*>[\s\S]*?</\1\s*>',
  caseSensitive: false,
);
// Only closing block tags and <br> become line breaks. Counting opening tags
// too doubled every boundary, so `</div><div>` read as a blank line; mail
// clients emit one <div> per line, which would have spread a three-line
// message over five.
final RegExp _lineBreaks = RegExp(
  r'<\s*(br|/p|/div|/li|/tr|/h[1-6]|/blockquote|/pre|/table)\b[^>]*>',
  caseSensitive: false,
);
final RegExp _anyTag = RegExp(r'<[^>]+>');
final RegExp _namedEntity = RegExp(r'&([a-zA-Z]+);');
final RegExp _numericEntity = RegExp(r'&#(x[0-9a-fA-F]+|\d+);');
final RegExp _horizontalSpace = RegExp(r'[ \t ​]+');
final RegExp _spaceAroundNewline = RegExp(r'[ \t]*\n[ \t]*');
final RegExp _manyNewlines = RegExp(r'\n{3,}');
final RegExp _anySpace = RegExp(r'\s+');

const Map<String, String> _entities = {
  'nbsp': ' ',
  'amp': '&',
  'lt': '<',
  'gt': '>',
  'quot': '"',
  'apos': "'",
  'hellip': '…',
  'mdash': '—',
  'ndash': '–',
  'rsquo': '’',
  'lsquo': '‘',
  'rdquo': '”',
  'ldquo': '“',
  'copy': '©',
  'reg': '®',
  'trade': '™',
  'zwnj': '',
  'zwj': '',
  'shy': '',
};

/// True when the string contains something that reads as markup.
bool looksLikeHtml(String s) => _tagLike.hasMatch(s);

/// Replaces the entities that show up in support mail. Unknown named entities
/// are left as they are rather than silently deleted.
String decodeHtmlEntities(String s) {
  if (!s.contains('&')) return s;
  return s
      .replaceAllMapped(_numericEntity, (m) {
        final raw = m[1]!;
        final code =
            raw.startsWith('x') || raw.startsWith('X')
                ? int.tryParse(raw.substring(1), radix: 16)
                : int.tryParse(raw);
        if (code == null || code <= 0 || code > 0x10FFFF) return m[0]!;
        return String.fromCharCode(code);
      })
      .replaceAllMapped(_namedEntity, (m) {
        final key = m[1]!.toLowerCase();
        return _entities[key] ?? m[0]!;
      });
}

/// Readable paragraphs from a message body, whether or not it was HTML.
///
/// Block-level tags become line breaks, everything else is dropped, entities
/// are decoded and whitespace is tidied: runs of spaces collapse, at most one
/// blank line survives between paragraphs.
String htmlToPlainText(String input) {
  if (input.isEmpty) return '';
  var s = input;
  if (looksLikeHtml(s)) {
    s = s.replaceAll(_comments, '').replaceAll(_dropBlocks, '');
    s = s.replaceAll(_lineBreaks, '\n');
    s = s.replaceAll(_anyTag, '');
  }
  s = decodeHtmlEntities(s);
  s = s.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  s = s.replaceAll(_horizontalSpace, ' ');
  s = s.replaceAll(_spaceAroundNewline, '\n');
  s = s.replaceAll(_manyNewlines, '\n\n');
  return s.trim();
}

/// One line for a list row: everything flattened onto a single line and cut
/// at [maxLength] with an ellipsis.
String previewText(String input, {int maxLength = 140}) {
  final flat = htmlToPlainText(input).replaceAll(_anySpace, ' ').trim();
  if (flat.length <= maxLength) return flat;
  return '${flat.substring(0, maxLength).trimRight()}…';
}

/// A message body split into what the sender wrote and the thread they were
/// replying to.
class SplitMessage {
  const SplitMessage({required this.visible, this.quoted});

  /// The fresh text.
  final String visible;

  /// The quoted history beneath it, or null when there was none.
  final String? quoted;

  bool get hasQuoted => quoted != null && quoted!.trim().isNotEmpty;
}

final RegExp _onWroteLine = RegExp(r'^On .{3,200}wrote:\s*$');
final RegExp _onWroteStart = RegExp(
  r'^On (Mon|Tue|Wed|Thu|Fri|Sat|Sun|Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec|\d)',
);
final RegExp _separatorLine = RegExp(
  r'^-{2,}\s*(Original Message|Forwarded message|Reply above this line)\s*-{2,}$',
  caseSensitive: false,
);
final RegExp _headerFrom = RegExp(r'^(From|De|Von):\s.+$');
final RegExp _headerFollow = RegExp(
  r'^(Sent|Date|To|Subject|Envoyé|À|Gesendet|An):\s',
  caseSensitive: false,
);

/// Finds where quoted history starts in plain text.
///
/// Email replies carry the whole thread under an "On …, X wrote:" line, under
/// an Outlook-style "From: / Sent: / To:" header block, or as lines prefixed
/// with `>`. In a conversation view that history is already on screen as
/// earlier bubbles, so the caller hides it behind a "show quoted text" toggle
/// instead of rendering every message three times over.
SplitMessage splitQuotedText(String plain) {
  final lines = plain.split('\n');
  var cut = -1;

  for (var i = 0; i < lines.length; i++) {
    final line = lines[i].trim();
    if (line.isEmpty) continue;

    if (line.startsWith('>')) {
      cut = i;
      break;
    }
    if (_separatorLine.hasMatch(line)) {
      cut = i;
      break;
    }
    if (_onWroteLine.hasMatch(line)) {
      cut = i;
      break;
    }
    // "On Sep 16, 2026, at 21:26, Support" / "<s@x.com> wrote:" — the same
    // attribution wrapped onto two lines by a mail client.
    if (_onWroteStart.hasMatch(line) &&
        i + 1 < lines.length &&
        lines[i + 1].trim().endsWith('wrote:')) {
      cut = i;
      break;
    }
    if (_headerFrom.hasMatch(line)) {
      final window = lines.skip(i + 1).take(4).map((l) => l.trim());
      if (window.any(_headerFollow.hasMatch)) {
        cut = i;
        break;
      }
    }
  }

  if (cut <= 0) {
    // Either nothing quoted, or the whole message is a quote — show it as is.
    return SplitMessage(visible: plain.trim());
  }
  final visible = lines.take(cut).join('\n').trim();
  final quoted = lines.skip(cut).join('\n').trim();
  if (visible.isEmpty) return SplitMessage(visible: plain.trim());
  return SplitMessage(visible: visible, quoted: quoted);
}

final RegExp _blockquote = RegExp(
  r'<blockquote\b[^>]*>(?:(?!<blockquote\b)[\s\S])*?</blockquote\s*>',
  caseSensitive: false,
);

/// Removes `<blockquote>` history from HTML, innermost first so nested quotes
/// come out cleanly. [removed] says whether anything was taken out, so the
/// view knows whether to offer the full version.
({String html, bool removed}) stripQuotedHtml(String html) {
  var out = html;
  String previous;
  do {
    previous = out;
    out = out.replaceAll(_blockquote, '');
  } while (out != previous);
  return (html: out, removed: out.length != html.length);
}
