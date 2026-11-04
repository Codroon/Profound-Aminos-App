/// The one Firestore document every phone signs in with.
///
/// Sign-in, Settings → Load from Cloud and Settings → Save to Cloud all go
/// through this document. Until November 2026 the two Settings buttons used
/// a per-user backup instead, so a key rotated in the console kept being
/// overwritten on the phone by the stale backup.
class StoreCredentials {
  StoreCredentials._();

  static const String collection = 'credentials';
  static const String docId = 'c4GnCMfHHkJioZ7fcLBQ';

  /// Document field to secure storage key. The WordPress pair is named
  /// differently in the document than in storage; the rest match.
  static const Map<String, String> _docToStorage = {
    'wooKey': 'wooKey',
    'wooSecret': 'wooSecret',
    'wooUrl': 'wooUrl',
    'wordPressUserName': 'wpUser',
    'wpAppPassword': 'wpPass',
    'richpanelKey': 'richpanelKey',
  };

  /// What goes into secure storage from the document. Every storage key is
  /// present, empty when the document lacks the field, so a field removed
  /// in the console clears the phone's old value instead of leaving it.
  static Map<String, String> toStorage(Map<String, dynamic> doc) {
    String read(String field) => (doc[field] ?? '').toString().trim();
    return {
      for (final e in _docToStorage.entries) e.value: read(e.key),
      'wordPressUserName': read('wordPressUserName'),
    };
  }

  /// What Save to Cloud writes: only the fields that have a value on this
  /// phone, so an empty field here never blanks the shared one.
  static Map<String, String> toDocument(Map<String, String?> storage) {
    final out = <String, String>{};
    for (final e in _docToStorage.entries) {
      final value = (storage[e.value] ?? '').trim();
      if (value.isNotEmpty) out[e.key] = value;
    }
    return out;
  }
}
