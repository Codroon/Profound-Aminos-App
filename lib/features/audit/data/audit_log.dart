import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;

import '../../../core/auth/staff_identity.dart';
import '../../../core/utils/app_logger.dart';
import '../domain/audit_entry.dart';

/// One page of entries plus the cursor for the next one.
class AuditPage {
  const AuditPage({
    required this.entries,
    required this.cursor,
    required this.hasMore,
  });

  final List<AuditEntry> entries;
  final Object? cursor;
  final bool hasMore;
}

/// The record of who changed what from the app.
///
/// [record] never throws and never waits on the network: a write that is
/// already done must not look failed because the log could not be reached.
abstract class AuditLog {
  void record(AuditEvent event);

  Future<AuditPage> fetchPage({Object? after, int limit = 40});
}

/// Keeps entries in memory. For tests, and for code that has no log wired.
class MemoryAuditLog implements AuditLog {
  MemoryAuditLog({this.identity = const StaffIdentity(uid: 't', name: 'Test')});

  final StaffIdentity identity;
  final List<AuditEntry> entries = [];

  @override
  void record(AuditEvent event) {
    entries.add(
      AuditEntry(
        id: '${entries.length + 1}',
        uid: identity.uid,
        actor: identity.name,
        email: identity.email,
        action: event.action,
        summary: event.summary,
        targetType: event.targetType,
        targetId: event.targetId,
        label: event.label,
        details: event.details,
        at: DateTime.now(),
      ),
    );
  }

  @override
  Future<AuditPage> fetchPage({Object? after, int limit = 40}) async =>
      AuditPage(
        entries: entries.reversed.toList(),
        cursor: null,
        hasMore: false,
      );
}

/// Firestore-backed log in the `audit_log` collection.
///
/// Rules allow any signed-in person to read and to create entries under
/// their own uid, and nobody to change or delete one.
class FirestoreAuditLog implements AuditLog {
  FirestoreAuditLog({FirebaseFirestore? firestore, FirebaseAuth? auth})
    : _db = firestore ?? FirebaseFirestore.instance,
      _auth = auth ?? FirebaseAuth.instance;

  final FirebaseFirestore _db;
  final FirebaseAuth _auth;

  static const collection = 'audit_log';

  CollectionReference<Map<String, dynamic>> get _col =>
      _db.collection(collection);

  /// The document written for [event] by [who], without the timestamp.
  static Map<String, Object?> payload(AuditEvent event, StaffIdentity who) => {
    'uid': who.uid,
    'actor': who.name,
    'email': who.email,
    'action': event.action,
    'summary': event.summary,
    'targetType': event.targetType.name,
    'targetId': event.targetId,
    'label': event.label,
    'details': event.details,
    'platform': defaultTargetPlatform.name,
  };

  @override
  void record(AuditEvent event) {
    final who = StaffIdentity.current(_auth);
    if (!who.isSignedIn) {
      AppLog.error('Audit', 'no signed-in user for ${event.action}');
      return;
    }
    _col
        .add({...payload(event, who), 'at': FieldValue.serverTimestamp()})
        .then((_) => AppLog.ok('Audit', event.action))
        .catchError((Object e) {
          AppLog.error('Audit', 'write failed for ${event.action}: $e');
        });
  }

  @override
  Future<AuditPage> fetchPage({Object? after, int limit = 40}) async {
    Query<Map<String, dynamic>> q = _col
        .orderBy('at', descending: true)
        .limit(limit);
    if (after is DocumentSnapshot) q = q.startAfterDocument(after);
    final snap = await q.get();
    final entries = [for (final d in snap.docs) entryFrom(d.id, d.data())];
    return AuditPage(
      entries: entries,
      cursor: snap.docs.isEmpty ? null : snap.docs.last,
      hasMore: snap.docs.length == limit,
    );
  }

  static AuditEntry entryFrom(String id, Map<String, dynamic> d) {
    final at = d['at'];
    final details = d['details'];
    return AuditEntry(
      id: id,
      uid: d['uid']?.toString() ?? '',
      actor: d['actor']?.toString() ?? 'Someone',
      email: d['email']?.toString(),
      action: d['action']?.toString() ?? '',
      summary: d['summary']?.toString() ?? '',
      targetType: AuditEntry.typeFrom(d['targetType']),
      targetId: d['targetId']?.toString(),
      label: d['label']?.toString(),
      details:
          details is Map
              ? details.map((k, v) => MapEntry(k.toString(), v as Object?))
              : const {},
      at: at is Timestamp ? at.toDate() : null,
    );
  }
}
