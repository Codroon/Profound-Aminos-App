import 'package:cloud_firestore/cloud_firestore.dart';

import '../../../core/auth/staff_identity.dart';
import '../../../core/utils/app_logger.dart';
import '../domain/mention.dart';
import '../domain/ticket.dart';

/// Tells a teammate they were tagged in a private note.
///
/// Richpanel's own "you were mentioned" alert only fires for notes written
/// in its web app. A note posted through the API shows the mention but tells
/// nobody, so the app does the telling itself: one row per tagged person in
/// Firestore, which a Cloud Function turns into a push to that person's
/// phones. The push opens the conversation.
abstract class MentionNotifier {
  Future<void> notify({
    required Ticket ticket,
    required List<MentionTarget> mentions,
    required String excerpt,
  });
}

/// For tests and previews: tells nobody.
class NoopMentionNotifier implements MentionNotifier {
  const NoopMentionNotifier();

  @override
  Future<void> notify({
    required Ticket ticket,
    required List<MentionTarget> mentions,
    required String excerpt,
  }) async {}
}

/// Firestore collection `mentions`, one document per tagged person per note.
/// Phones are matched by email, so the address on the Richpanel agent has to
/// be the one that person signs into the app with.
class FirestoreMentionNotifier implements MentionNotifier {
  FirestoreMentionNotifier({FirebaseFirestore? firestore})
    : _firestore = firestore;

  static const String collection = 'mentions';

  final FirebaseFirestore? _firestore;

  CollectionReference<Map<String, dynamic>> get _col =>
      (_firestore ?? FirebaseFirestore.instance).collection(collection);

  @override
  Future<void> notify({
    required Ticket ticket,
    required List<MentionTarget> mentions,
    required String excerpt,
  }) async {
    final who = StaffIdentity.current();
    if (!who.isSignedIn) return;
    final me = (who.email ?? '').trim().toLowerCase();
    for (final m in mentions) {
      // Tagging yourself is allowed: it is a reminder, and it is the
      // one way to try this out with a single phone.
      final email = (m.email ?? '').trim().toLowerCase();
      try {
        await _col.add({
          'toEmail': email,
          'toName': m.name,
          'toAgentId': m.id,
          'fromUid': who.uid,
          'fromName': who.name,
          'fromEmail': me,
          'ticketId': ticket.id,
          'ticketNo': ticket.number?.toString() ?? '',
          'subject': ticket.subject,
          'customerName': ticket.customerName,
          'excerpt': excerpt,
          'createdAt': FieldValue.serverTimestamp(),
        });
      } catch (e) {
        // The note itself is already in Richpanel; a lost push is a
        // nuisance, not a reason to fail the send.
        AppLog.error('Mentions', 'Could not queue a mention for ${m.name}: $e');
      }
    }
  }
}
