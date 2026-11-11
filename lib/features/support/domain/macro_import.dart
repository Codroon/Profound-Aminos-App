import 'dart:convert';

import 'package:woo_management_app/core/utils/html_text.dart';

import 'macro.dart';

/// Reads macros out of an export pasted from Richpanel.
///
/// Richpanel has no macros endpoint in its public API, but its web app loads
/// every macro in one request, and that response can be copied out of the
/// browser's developer tools. Its exact shape is not documented and may
/// change, so this reads by meaning rather than by a fixed schema: any object
/// with a title-like field and a body-like field is a macro, wherever it sits
/// in the JSON. HTML bodies are turned into the plain text the composer
/// uses.
class MacroImport {
  MacroImport._();

  static const List<String> _titleKeys = [
    'title',
    'name',
    'label',
    'subject',
    'macroName',
    'macro_name',
    'shortcut',
  ];

  static const List<String> _bodyKeys = [
    'body',
    'text',
    'message',
    'content',
    'html',
    'reply',
    'replyText',
    'reply_text',
    'macroBody',
    'macro_body',
    'template',
    'value',
  ];

  /// Containers a macro's body may hide in, such as a list of actions
  /// where one action is the reply.
  static const List<String> _nestedKeys = [
    'replies',
    'actions',
    'action',
    'data',
    'macro',
    'payload',
    'reply',
    'message',
  ];

  static const int _maxDepth = 8;

  /// The macros found in [text], in the order they appear. Richpanel
  /// allows two macros with one name; here titles are unique, so the second
  /// becomes "Name (2)". An exact repeat (same title, same text) is dropped.
  /// Empty when nothing parses.
  static List<Macro> parse(String text) {
    final decoded = _decode(text);
    if (decoded == null) return const [];
    final found = <Macro>[];
    _collect(decoded, found, 0);
    final byTitle = <String, Macro>{};
    final out = <Macro>[];
    for (final m in found) {
      final first = byTitle[m.title.toLowerCase()];
      if (first != null && first.body == m.body) continue;
      var title = m.title;
      var n = 2;
      while (byTitle.containsKey(title.toLowerCase())) {
        title = '${m.title} (${n++})';
      }
      final macro = title == m.title ? m : Macro(id: '', title: title, body: m.body);
      byTitle[title.toLowerCase()] = macro;
      out.add(macro);
    }
    return out;
  }

  /// JSON from the pasted text, tolerating text around it (a label, a
  /// trailing newline, a copied "data: " prefix).
  static Object? _decode(String text) {
    final raw = text.trim();
    if (raw.isEmpty) return null;
    try {
      return jsonDecode(raw);
    } catch (_) {
      // Fall through and look for the JSON inside.
    }
    final starts = [raw.indexOf('['), raw.indexOf('{')]
      ..removeWhere((i) => i < 0);
    if (starts.isEmpty) return null;
    final start = starts.reduce((a, b) => a < b ? a : b);
    final close = raw[start] == '[' ? ']' : '}';
    final end = raw.lastIndexOf(close);
    if (end <= start) return null;
    try {
      return jsonDecode(raw.substring(start, end + 1));
    } catch (_) {
      return null;
    }
  }

  static void _collect(Object? node, List<Macro> out, int depth) {
    if (depth > _maxDepth) return;
    if (node is List) {
      for (final item in node) {
        _collect(item, out, depth + 1);
      }
      return;
    }
    if (node is! Map) return;
    final macro = _macroFrom(node);
    if (macro != null) {
      out.add(macro);
      return;
    }
    for (final value in node.values) {
      if (value is List || value is Map) _collect(value, out, depth + 1);
    }
  }

  static Macro? _macroFrom(Map node) {
    final title = _firstString(node, _titleKeys);
    if (title == null) return null;
    final body = _bodyOf(node, 0);
    if (body == null) return null;
    return Macro(id: '', title: title, body: body);
  }

  /// A body-like string on [node], or inside one of its nested containers.
  static String? _bodyOf(Map node, int depth) {
    final direct = _firstString(node, _bodyKeys, asBody: true);
    if (direct != null) return direct;
    if (depth > 3) return null;
    for (final key in _nestedKeys) {
      final inner = node[key];
      if (inner is Map) {
        final found = _bodyOf(inner, depth + 1);
        if (found != null) return found;
      } else if (inner is List) {
        for (final item in inner) {
          if (item is Map) {
            final found = _bodyOf(item, depth + 1);
            if (found != null) return found;
          }
        }
      }
    }
    return null;
  }

  static String? _firstString(Map node, List<String> keys, {bool asBody = false}) {
    for (final key in keys) {
      final value = node[key];
      if (value is! String) continue;
      final text = asBody ? _cleanBody(value) : value.trim();
      if (text.isNotEmpty) return text;
    }
    return null;
  }

  /// Plain text for the composer: HTML flattened, line endings normalised,
  /// surrounding whitespace dropped.
  static String _cleanBody(String raw) {
    final looksHtml = RegExp(r'<[a-zA-Z/][^>]*>').hasMatch(raw);
    final text = looksHtml ? htmlToPlainText(raw) : raw;
    return text.replaceAll('\r\n', '\n').trim();
  }
}
