/// Defensive readers for the loosely typed JSON Richpanel returns.
///
/// Numbers arrive as strings, ids as either, dates as ISO strings and the odd
/// field as the literal `"undefined"`. Every reader returns null rather than
/// throwing, so one malformed field drops that field, never the whole record.
library;

String? readString(dynamic v) {
  if (v == null) return null;
  final s = v.toString().trim();
  if (s.isEmpty || s == 'undefined' || s == 'null') return null;
  return s;
}

int? readInt(dynamic v) {
  if (v == null) return null;
  if (v is int) return v;
  if (v is num) return v.toInt();
  return int.tryParse(v.toString().trim());
}

DateTime? readDate(dynamic v) {
  final s = readString(v);
  return s == null ? null : DateTime.tryParse(s);
}

bool readBool(dynamic v, {bool fallback = false}) {
  if (v is bool) return v;
  if (v is num) return v != 0;
  if (v is String) {
    switch (v.trim().toLowerCase()) {
      case 'true':
        return true;
      case 'false':
        return false;
    }
  }
  return fallback;
}

Map<String, dynamic>? readMap(dynamic v) =>
    v is Map ? Map<String, dynamic>.from(v) : null;

List<dynamic> readList(dynamic v) => v is List ? v : const [];
