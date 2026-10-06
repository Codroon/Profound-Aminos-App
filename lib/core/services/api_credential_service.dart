import 'package:flutter/foundation.dart';
import 'dart:convert';
import 'package:http/http.dart' as http;

/// Checks a set of store credentials by making one harmless request each.
///
/// Used by the credential set-up screen's "test" button. Only WooCommerce is
/// required; WordPress is optional and skipped when not configured. Richpanel
/// isn't tested here: its key is validated by the first Support call, which
/// reports exactly what was wrong (missing, rejected, or lacking a scope).
class ApiService {
  final Map<String, String> creds;

  ApiService(this.creds);

  String _basicAuth(String user, String pass) {
    final str = '$user:$pass';
    return 'Basic ${base64Encode(utf8.encode(str))}';
  }

  Future<bool> testWooCommerce() async {
    final url = '${creds['wooUrl']}/wp-json/wc/v3/orders';
    try {
      final res = await http.get(
        Uri.parse(url),
        headers: {
          'Authorization': _basicAuth(creds['wooKey']!, creds['wooSecret']!),
        },
      );
      // Status only. The body is a page of real orders, which has no business
      // in a device log.
      debugPrint('[WooCommerce] Status: ${res.statusCode}');
      if (res.statusCode != 200) {
        debugPrint('[WooCommerce] Credential issue: Key/Secret/URL may be invalid.');
      }
      return res.statusCode == 200;
    } catch (e) {
      debugPrint('[WooCommerce] Exception: ${e.toString()}');
      return false;
    }
  }

  Future<bool> testWordPress() async {
    if ((creds['wpUser']?.isEmpty ?? true) ||
        (creds['wpPass']?.isEmpty ?? true)) {
      debugPrint(
        '[WordPress] Skipping test: Username or App Password not provided.',
      );
      return true;
    }
    final url = '${creds['wooUrl']}/wp-json/wp/v2/users/me';
    try {
      final res = await http.get(
        Uri.parse(url),
        headers: {
          'Authorization': _basicAuth(creds['wpUser']!, creds['wpPass']!),
        },
      );
      debugPrint('[WordPress] Status: ${res.statusCode}');
      if (res.statusCode != 200) {
        debugPrint(
          '[WordPress] Credential issue: Username/App Password/URL may be invalid.',
        );
      }
      return res.statusCode == 200;
    } catch (e) {
      debugPrint('[WordPress] Exception: ${e.toString()}');
      return false;
    }
  }
}
