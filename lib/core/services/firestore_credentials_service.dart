import 'package:cloud_firestore/cloud_firestore.dart';

import '../auth/staff_identity.dart';
import 'crediential_storage_service.dart';
import 'store_credentials.dart';

/// Something the person holding the phone can act on.
class CredentialsCloudException implements Exception {
  const CredentialsCloudException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Moves the store credentials between this phone and the shared Firestore
/// document that every phone signs in with.
class FirestoreCredentialsService {
  FirestoreCredentialsService({
    FirebaseFirestore? firestore,
    CredentialStorageService? storage,
  }) : _firestore = firestore,
       _storage = storage ?? CredentialStorageService();

  final FirebaseFirestore? _firestore;
  final CredentialStorageService _storage;

  DocumentReference<Map<String, dynamic>> get _doc =>
      (_firestore ?? FirebaseFirestore.instance)
          .collection(StoreCredentials.collection)
          .doc(StoreCredentials.docId);

  /// Writes the fields that have a value on this phone to the shared
  /// document and notes who did it. Empty fields leave the shared ones alone.
  Future<void> uploadCredentialsToFirestore() async {
    final fields = StoreCredentials.toDocument(await _storage.getCredentials());
    if (fields.isEmpty) {
      throw const CredentialsCloudException(
        'Nothing to save. Every field is empty.',
      );
    }
    final who = StaffIdentity.current();
    try {
      await _doc.set({
        ...fields,
        'lastUpdated': FieldValue.serverTimestamp(),
        'updatedBy': who.name,
        'updatedByUid': who.uid,
      }, SetOptions(merge: true));
    } on FirebaseException catch (e) {
      throw CredentialsCloudException(_describe(e, saving: true));
    }
  }

  /// Replaces what this phone holds with the shared document.
  Future<void> downloadCredentialsFromFirestore() async {
    final Map<String, dynamic>? data;
    try {
      data = (await _doc.get()).data();
    } on FirebaseException catch (e) {
      throw CredentialsCloudException(_describe(e, saving: false));
    }
    if (data == null) {
      throw const CredentialsCloudException(
        'The store credentials are not set up in Firebase yet.',
      );
    }
    await _storage.saveCredentials(StoreCredentials.toStorage(data));
  }

  static String _describe(FirebaseException e, {required bool saving}) {
    switch (e.code) {
      case 'permission-denied':
        return saving
            ? 'Firebase refused the change. Sign in again, or ask the '
                'developer to check the Firestore rules.'
            : 'Firebase refused to share the credentials. Sign in again.';
      case 'unavailable':
        return 'Could not reach Firebase. Check the connection.';
      default:
        return 'Firebase answered with an error (${e.code}).';
    }
  }
}
