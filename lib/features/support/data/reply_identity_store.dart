import 'package:shared_preferences/shared_preferences.dart';

/// Which agent the app replies as.
///
/// Richpanel stamps every outgoing message with an agent id, and this app has
/// one login for the whole team rather than one per agent. So the admin picks
/// an identity once, and every reply from this device carries it. Kept on the
/// device, not in Firestore: two phones can legitimately reply as two people.
class ReplyIdentityStore {
  ReplyIdentityStore(this._prefs);

  final SharedPreferences _prefs;

  static const String _key = 'support.reply_as_agent_id';

  String? get agentId => _prefs.getString(_key);

  bool get isSet => (agentId ?? '').isNotEmpty;

  Future<void> set(String? agentId) {
    if (agentId == null || agentId.isEmpty) return _prefs.remove(_key);
    return _prefs.setString(_key, agentId);
  }
}
