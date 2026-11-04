import 'package:equatable/equatable.dart';

/// A saved reply: a disclaimer, coupon directions, anything the team types
/// more than twice. The body may carry placeholders in double braces, such
/// as {{first_name}}, filled in when the macro is dropped into the composer.
class Macro extends Equatable {
  const Macro({
    required this.id,
    required this.title,
    required this.body,
    this.updatedBy = '',
    this.updatedAt,
  });

  final String id;
  final String title;
  final String body;
  final String updatedBy;
  final DateTime? updatedAt;

  /// The first line of the body, for list rows.
  String get preview {
    final line = body.trim().split(RegExp(r'\r?\n')).first.trim();
    return line.length > 90 ? '${line.substring(0, 89)}…' : line;
  }

  Macro copyWith({String? title, String? body}) => Macro(
    id: id,
    title: title ?? this.title,
    body: body ?? this.body,
    updatedBy: updatedBy,
    updatedAt: updatedAt,
  );

  @override
  List<Object?> get props => [id, title, body, updatedBy, updatedAt];
}

/// What a macro's placeholders are filled with.
class MacroContext {
  const MacroContext({
    this.firstName = '',
    this.fullName = '',
    this.agentName = '',
    this.ticketNumber = '',
  });

  final String firstName;
  final String fullName;
  final String agentName;
  final String ticketNumber;
}

/// Fills a macro's placeholders.
///
/// Richpanel, Gorgias and hand-typed macros all spell their variables a
/// little differently ({{first_name}}, {{customer.firstName}},
/// {{ ticket.number }}), so this matches on meaning rather than on an exact
/// name: anything mentioning "first" is the first name, anything mentioning
/// "agent" or "operator" is the agent, and so on. A placeholder it cannot
/// place is left as typed, so the person sending sees it and fixes it.
class MacroText {
  MacroText._();

  static final RegExp _placeholder = RegExp(r'\{\{\s*([^{}]+?)\s*\}\}');

  static String fill(String body, MacroContext ctx) {
    return body.replaceAllMapped(_placeholder, (m) {
      final key = m.group(1)!.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
      final value = _valueFor(key, ctx);
      return value ?? m.group(0)!;
    });
  }

  /// The placeholders in [body] that [fill] would leave untouched.
  static List<String> unresolved(String body, MacroContext ctx) => [
    for (final m in _placeholder.allMatches(body))
      if (_valueFor(
            m.group(1)!.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), ''),
            ctx,
          ) ==
          null)
        m.group(0)!,
  ];

  static String? _valueFor(String key, MacroContext ctx) {
    if (key.contains('agent') || key.contains('operator')) {
      return key.contains('first')
          ? ctx.agentName.split(' ').first
          : ctx.agentName;
    }
    if (key.contains('ticket') || key.contains('conversation')) {
      return ctx.ticketNumber;
    }
    if (key.contains('first')) {
      return ctx.firstName.isNotEmpty
          ? ctx.firstName
          : ctx.fullName.split(' ').first;
    }
    if (key == 'name' ||
        key == 'customername' ||
        key == 'fullname' ||
        key == 'customerfullname' ||
        (key.contains('customer') && key.contains('name'))) {
      return ctx.fullName.isNotEmpty ? ctx.fullName : ctx.firstName;
    }
    return null;
  }
}
