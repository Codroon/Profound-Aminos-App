import 'package:equatable/equatable.dart';

/// What kind of thing an entry is about. Drives the glyph in the list and
/// where a tap goes.
enum AuditTargetType { order, ticket, product, store, account, other }

/// Something a person did in the app that changed the store, Richpanel, or
/// the app's own setup.
///
/// Written once, never edited. The summary is a finished sentence so the
/// Activity screen can show it as is; [details] holds the specifics for
/// anyone who needs to know exactly what changed.
class AuditEntry extends Equatable {
  const AuditEntry({
    required this.id,
    required this.uid,
    required this.actor,
    required this.action,
    required this.summary,
    required this.targetType,
    this.email,
    this.targetId,
    this.label,
    this.details = const {},
    this.at,
  });

  final String id;

  /// Firebase uid of the person, and their name as the app knew it then.
  final String uid;
  final String actor;
  final String? email;

  /// Machine key such as `order.status` or `ticket.reply`.
  final String action;

  /// The sentence shown in the list: "Marked order #311800 as completed".
  final String summary;

  final AuditTargetType targetType;

  /// The order number, ticket id or product id, as a string.
  final String? targetId;

  /// A short name for the target, e.g. the customer or the product name.
  final String? label;

  final Map<String, Object?> details;

  /// Server time of the write. Null while the write is pending locally.
  final DateTime? at;

  static AuditTargetType typeFrom(Object? raw) {
    final s = raw?.toString() ?? '';
    for (final t in AuditTargetType.values) {
      if (t.name == s) return t;
    }
    return AuditTargetType.other;
  }

  @override
  List<Object?> get props => [
    id,
    uid,
    actor,
    email,
    action,
    summary,
    targetType,
    targetId,
    label,
    details,
    at,
  ];
}

/// What a write site hands to the log: everything except who and when,
/// which the log fills in.
class AuditEvent {
  const AuditEvent({
    required this.action,
    required this.summary,
    required this.targetType,
    this.targetId,
    this.label,
    this.details = const {},
  });

  final String action;
  final String summary;
  final AuditTargetType targetType;
  final String? targetId;
  final String? label;
  final Map<String, Object?> details;

  // Builders for the sentences the app writes, kept together so the wording
  // stays consistent and so a test can pin it.

  static AuditEvent order({
    required String action,
    required String number,
    required String customer,
    required String summary,
    Map<String, Object?> details = const {},
  }) => AuditEvent(
    action: 'order.$action',
    summary: summary,
    targetType: AuditTargetType.order,
    targetId: number,
    label: customer,
    details: details,
  );

  static AuditEvent ticket({
    required String action,
    required String id,
    required String display,
    required String customer,
    required String summary,
    Map<String, Object?> details = const {},
  }) => AuditEvent(
    action: 'ticket.$action',
    summary: summary,
    targetType: AuditTargetType.ticket,
    targetId: id,
    label: customer,
    details: {'ticket': display, ...details},
  );

  static AuditEvent product({
    required String action,
    required String? id,
    required String name,
    required String summary,
    Map<String, Object?> details = const {},
  }) => AuditEvent(
    action: 'product.$action',
    summary: summary,
    targetType: AuditTargetType.product,
    targetId: id,
    label: name,
    details: details,
  );
}

/// Trims free text for the details map, so a long note doesn't bloat the
/// log and the list stays readable.
String auditExcerpt(String text, [int max = 200]) {
  final flat = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (flat.length <= max) return flat;
  return '${flat.substring(0, max - 1).trimRight()}…';
}
