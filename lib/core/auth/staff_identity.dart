import 'package:firebase_auth/firebase_auth.dart';

/// Who is using the app right now, as a person rather than a uid.
///
/// Accounts are created in the Firebase console, which sets no display
/// name, so the name comes from the sign-in address: megan@profoundaminos.com
/// is Megan. A display name set later on the account wins when present.
class StaffIdentity {
  const StaffIdentity({required this.uid, required this.name, this.email});

  final String uid;
  final String name;
  final String? email;

  static const StaffIdentity nobody = StaffIdentity(uid: '', name: '');

  bool get isSignedIn => uid.isNotEmpty;

  /// The signed-in person, or [nobody] when no one is, or when Firebase
  /// isn't running (widget tests).
  static StaffIdentity current([FirebaseAuth? auth]) {
    final User? user;
    try {
      user = (auth ?? FirebaseAuth.instance).currentUser;
    } catch (_) {
      return nobody;
    }
    if (user == null) return nobody;
    return StaffIdentity(
      uid: user.uid,
      name: nameFor(displayName: user.displayName, email: user.email),
      email: user.email,
    );
  }

  /// A person's name from what the account knows: the display name when one
  /// is set, else the part of the email before the @, tidied up. "Admin" when
  /// there is nothing to go on.
  static String nameFor({String? displayName, String? email}) {
    final given = (displayName ?? '').trim();
    if (given.isNotEmpty) return given;
    final local = (email ?? '').split('@').first.trim();
    if (local.isEmpty) return 'Admin';
    final words = local
        .split(RegExp(r'[._\-+]+'))
        .where((w) => w.isNotEmpty)
        .map((w) => w[0].toUpperCase() + w.substring(1).toLowerCase());
    final name = words.join(' ');
    return name.isEmpty ? 'Admin' : name;
  }
}
