import 'package:equatable/equatable.dart';

/// A teammate tagged in a private note.
class MentionTarget extends Equatable {
  const MentionTarget({required this.id, required this.name, this.email});

  final String id;
  final String name;
  final String? email;

  /// How the mention reads in the composer: "@Megan B".
  String get token => '@$name';

  @override
  List<Object?> get props => [id, name, email];
}

/// Richpanel's own markup for a mention inside a note, copied from what its
/// web app writes: an `rp-agent-mention` element carrying the agent's id,
/// name and email, around the visible "@Name". Verified on a test ticket on
/// 2026-11-05: a note posted through the API with this markup comes back
/// typed Note with the mention intact.
class MentionMarkup {
  MentionMarkup._();

  static const String _zws = '​';

  static final RegExp _tag = RegExp(
    r'<rp-agent-mention\b([^>]*)>(.*?)</rp-agent-mention>',
    caseSensitive: false,
    dotAll: true,
  );
  static final RegExp _attr = RegExp(r'data-mention-(\w+)="([^"]*)"');

  /// One mention element.
  static String element(MentionTarget m) =>
      '<rp-agent-mention data-mention-id="${_escapeAttr(m.id)}" '
      'data-mention-label="${_escapeAttr(m.name)}" '
      'data-mention-email="${_escapeAttr(m.email ?? '')}" '
      'data-mention-type="user">'
      '$_zws<span>@${_escapeText(m.name)}</span>$_zws'
      '</rp-agent-mention>';

  /// The HTML body for a note typed as plain text with "@Name" tokens.
  ///
  /// Everything is escaped except the mentions, which become elements.
  /// Longer names are matched first so "@Megan Brown" is not half-taken by
  /// "@Megan". A mention whose token is no longer in the text (the person
  /// deleted it) is simply not sent.
  static String noteHtml(String text, Iterable<MentionTarget> mentions) {
    final targets =
        mentions.toList()..sort((a, b) => b.name.length.compareTo(a.name.length));
    final out = StringBuffer();
    var rest = text;
    while (rest.isNotEmpty) {
      var at = -1;
      MentionTarget? hit;
      for (final m in targets) {
        if (m.name.isEmpty) continue;
        final i = rest.indexOf(m.token);
        if (i >= 0 && (at < 0 || i < at)) {
          at = i;
          hit = m;
        }
      }
      if (hit == null) {
        out.write(_escapeText(rest));
        break;
      }
      out.write(_escapeText(rest.substring(0, at)));
      out.write(element(hit));
      rest = rest.substring(at + hit.token.length);
    }
    final body = out.toString().replaceAll('\r\n', '\n').replaceAll('\n', '<br>');
    return '<p>$body</p>';
  }

  /// Who is mentioned in a note's HTML.
  static List<MentionTarget> parse(String html) {
    return [
      for (final m in _tag.allMatches(html))
        () {
          final attrs = {
            for (final a in _attr.allMatches(m.group(1)!))
              a.group(1)!: _unescape(a.group(2)!),
          };
          final label =
              attrs['label'] ??
              _unescape(
                m.group(2)!.replaceAll(RegExp(r'<[^>]+>'), ''),
              ).replaceAll(_zws, '').replaceFirst('@', '').trim();
          return MentionTarget(
            id: attrs['id'] ?? '',
            name: label,
            email: (attrs['email'] ?? '').isEmpty ? null : attrs['email'],
          );
        }(),
    ];
  }

  /// True when [text] still carries the token for [m].
  static bool stillMentioned(String text, MentionTarget m) =>
      text.contains(m.token);

  static String _escapeText(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');

  static String _escapeAttr(String s) => _escapeText(s).replaceAll('"', '&quot;');

  static String _unescape(String s) => s
      .replaceAll('&quot;', '"')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&amp;', '&');
}
