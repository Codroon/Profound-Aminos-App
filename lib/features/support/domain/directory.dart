import 'package:equatable/equatable.dart';

import 'json_read.dart';

/// Shapes here were taken from live Richpanel responses during the API probe,
/// not from documentation. Every field is parsed defensively: a single malformed
/// row should drop that row, never fail the whole list.

String? _str(dynamic v) => readString(v);

DateTime? _date(dynamic v) => readDate(v);

/// Strips the literal "undefined" that Richpanel splices into names when a user
/// has no surname — the live directory contains entries like "Michael undefined".
String _cleanName(String? raw, String fallback) {
  if (raw == null) return fallback;
  final cleaned =
      raw
          .replaceAll(RegExp(r'\bundefined\b', caseSensitive: false), '')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
  return cleaned.isEmpty ? fallback : cleaned;
}

/// A Richpanel user — an agent who can be assigned tickets.
class Agent extends Equatable {
  final String id;
  final String name;
  final String? email;
  final String? role;
  final DateTime? createdAt;

  const Agent({
    required this.id,
    required this.name,
    this.email,
    this.role,
    this.createdAt,
  });

  /// Returns null when the row has no usable id, so callers can skip it.
  static Agent? tryParse(Map<String, dynamic> json) {
    final id = _str(json['id']);
    if (id == null) return null;
    return Agent(
      id: id,
      name: _cleanName(_str(json['name']), _str(json['email']) ?? 'Agent'),
      email: _str(json['email']),
      role: _str(json['role']),
      createdAt: _date(json['created_at']),
    );
  }

  /// True for tenant admins — useful if we ever want to sort them first.
  bool get isAdmin => (role ?? '').toUpperCase().contains('ADMIN');

  /// Initials for an avatar, e.g. "Michael Green" -> "MG".
  String get initials {
    final parts = name.split(' ').where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first.firstLetter;
    return '${parts.first.firstLetter}${parts.last.firstLetter}';
  }

  @override
  List<Object?> get props => [id, name, email, role];
}

extension on String {
  /// First character, uppercased — guarded against empty strings.
  String get firstLetter => isEmpty ? '' : this[0].toUpperCase();
}

/// A Richpanel tag. The live account has ~273 of these already.
class Tag extends Equatable {
  final String id;
  final String name;
  final String? description;

  const Tag({required this.id, required this.name, this.description});

  static Tag? tryParse(Map<String, dynamic> json) {
    final id = _str(json['id']);
    final name = _str(json['name']);
    if (id == null || name == null) return null;
    var description = _str(json['description']);
    // Richpanel fills the blank with the literal "Not Available", which reads
    // as if the tag were somehow unusable. Treat it as no description.
    if (description != null &&
        RegExp(
          r'^(not available|n/?a|none)$',
          caseSensitive: false,
        ).hasMatch(description.trim())) {
      description = null;
    }
    return Tag(id: id, name: name, description: description);
  }

  @override
  List<Object?> get props => [id, name];
}

/// A Richpanel team, e.g. "General Sales Inquiries".
class Team extends Equatable {
  final String id;
  final String name;

  const Team({required this.id, required this.name});

  static Team? tryParse(Map<String, dynamic> json) {
    final id = _str(json['id']);
    final name = _str(json['name']);
    if (id == null || name == null) return null;
    return Team(id: id, name: name);
  }

  @override
  List<Object?> get props => [id, name];
}
