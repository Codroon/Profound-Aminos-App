import 'package:shared_preferences/shared_preferences.dart';

/// Whether this phone has seen the intro tour.
///
/// Versioned so a materially different tour can be shown again after an
/// update without touching every other preference.
class TourStore {
  TourStore(this._prefs);

  final SharedPreferences _prefs;

  static const String _key = 'onboarding.tour_seen.v1';

  bool get seen => _prefs.getBool(_key) ?? false;

  Future<void> markSeen() => _prefs.setBool(_key, true);
}
