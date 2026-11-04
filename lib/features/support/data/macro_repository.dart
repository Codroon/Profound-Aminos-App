import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../../../core/auth/staff_identity.dart';
import '../../../core/utils/app_logger.dart';
import '../domain/macro.dart';

/// Where the team's saved replies live. Shared by every phone, so a macro
/// added by one person is in everyone's picker at once.
abstract class MacroRepository {
  /// Every macro, title order, live.
  Stream<List<Macro>> watch();

  /// Adds (empty id) or replaces (existing id) a macro and returns it with
  /// its id.
  Future<Macro> save(Macro macro);

  Future<void> delete(String id);
}

/// Firestore collection `macros`, one document per macro.
class FirestoreMacroRepository implements MacroRepository {
  FirestoreMacroRepository({FirebaseFirestore? firestore})
    : _firestore = firestore;

  static const String collection = 'macros';

  final FirebaseFirestore? _firestore;

  CollectionReference<Map<String, dynamic>> get _col =>
      (_firestore ?? FirebaseFirestore.instance).collection(collection);

  @override
  Stream<List<Macro>> watch() => _col.snapshots().map(
    (snap) =>
        [for (final d in snap.docs) macroFrom(d.id, d.data())]
          ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase())),
  );

  @override
  Future<Macro> save(Macro macro) async {
    final who = StaffIdentity.current();
    final data = {
      'title': macro.title.trim(),
      'body': macro.body.trim(),
      'updatedBy': who.name,
      'updatedByUid': who.uid,
      'updatedAt': FieldValue.serverTimestamp(),
    };
    final ref = macro.id.isEmpty ? _col.doc() : _col.doc(macro.id);
    await ref.set(data, SetOptions(merge: true));
    return Macro(
      id: ref.id,
      title: macro.title.trim(),
      body: macro.body.trim(),
      updatedBy: who.name,
      updatedAt: DateTime.now(),
    );
  }

  @override
  Future<void> delete(String id) => _col.doc(id).delete();

  static Macro macroFrom(String id, Map<String, dynamic> data) {
    final at = data['updatedAt'];
    return Macro(
      id: id,
      title: (data['title'] ?? '').toString(),
      body: (data['body'] ?? '').toString(),
      updatedBy: (data['updatedBy'] ?? '').toString(),
      updatedAt: at is Timestamp ? at.toDate() : null,
    );
  }
}

/// In-memory list for tests and previews.
class MemoryMacroRepository implements MacroRepository {
  MemoryMacroRepository([List<Macro> seed = const []])
    : _macros = List.of(seed);

  final List<Macro> _macros;
  final StreamController<List<Macro>> _changes =
      StreamController<List<Macro>>.broadcast();
  int _next = 1;

  List<Macro> get macros => List.unmodifiable(_macros);

  void _emit() => _changes.add(macros);

  @override
  Stream<List<Macro>> watch() async* {
    yield macros;
    yield* _changes.stream;
  }

  @override
  Future<Macro> save(Macro macro) async {
    final saved =
        macro.id.isEmpty
            ? Macro(id: 'm${_next++}', title: macro.title, body: macro.body)
            : macro;
    _macros.removeWhere((m) => m.id == saved.id);
    _macros.add(saved);
    _macros.sort(
      (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
    );
    _emit();
    return saved;
  }

  @override
  Future<void> delete(String id) async {
    _macros.removeWhere((m) => m.id == id);
    _emit();
  }
}

/// Logs a repository failure without ever throwing out of a stream.
void logMacroError(Object e) => AppLog.error('Macros', '$e');
