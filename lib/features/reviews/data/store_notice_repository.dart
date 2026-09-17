import 'package:equatable/equatable.dart';

import 'woo_api_client.dart';

/// The banner WooCommerce can show across the top of every storefront page
/// (Appearance → Customize → WooCommerce → Store Notice).
///
/// Useful precisely when the owner is away from a computer: a shipping
/// delay, a holiday closure, a flash sale — typed once on the phone, live on
/// the site.
class StoreNotice extends Equatable {
  const StoreNotice({required this.enabled, required this.text});

  final bool enabled;
  final String text;

  static const StoreNotice off = StoreNotice(enabled: false, text: '');

  StoreNotice copyWith({bool? enabled, String? text}) =>
      StoreNotice(enabled: enabled ?? this.enabled, text: text ?? this.text);

  @override
  List<Object?> get props => [enabled, text];
}

/// The site doesn't expose the notice over REST yet — see
/// `docs/store-notice-snippet.md` for the ten lines that fix it.
class StoreNoticeUnavailable implements Exception {
  const StoreNoticeUnavailable();

  static const String userMessage =
      "This store doesn't expose its notice to the app yet. It needs the "
      'small WordPress snippet in docs/store-notice-snippet.md.';
}

abstract class StoreNoticeRepository {
  /// Throws [StoreNoticeUnavailable] when the site hasn't registered the
  /// options for REST.
  Future<StoreNotice> fetch();

  /// Writes both options and returns what the site confirmed.
  Future<StoreNotice> save(StoreNotice notice);
}

/// Backed by WordPress core's `wp/v2/settings`, authenticated with the
/// application password.
///
/// WooCommerce moved the store notice from its General settings to the
/// Customizer in 3.3, and the Customizer's options are not in any group of
/// the WooCommerce settings API. WordPress's own settings endpoint carries
/// any option registered with `show_in_rest`, which a short snippet on the
/// site does for these two.
class WpStoreNoticeRepository implements StoreNoticeRepository {
  WpStoreNoticeRepository(this._api);

  final WooApiClient _api;

  static const String enabledKey = 'woocommerce_demo_store';
  static const String textKey = 'woocommerce_demo_store_notice';

  @override
  Future<StoreNotice> fetch() async {
    final res = await _api.get('/settings');
    return _parse(res.map);
  }

  @override
  Future<StoreNotice> save(StoreNotice notice) async {
    final res = await _api.post(
      '/settings',
      body: {
        textKey: notice.text.trim(),
        enabledKey: notice.enabled ? 'yes' : 'no',
      },
    );
    return _parse(res.map);
  }

  /// Both keys must be present; WordPress leaves out anything the site
  /// hasn't registered, and silently ignores writes to it.
  static StoreNotice _parse(Map<String, dynamic> settings) {
    if (!settings.containsKey(enabledKey) || !settings.containsKey(textKey)) {
      throw const StoreNoticeUnavailable();
    }
    return StoreNotice(
      enabled: settings[enabledKey]?.toString().toLowerCase() == 'yes',
      text: (settings[textKey]?.toString() ?? '').trim(),
    );
  }
}
