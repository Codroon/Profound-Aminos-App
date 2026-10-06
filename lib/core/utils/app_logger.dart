import 'package:flutter/foundation.dart';

/// Lightweight, tagged logger that prints to the console reliably in BOTH
/// the VS Code terminal (`flutter run` / Debug Console) and the native Xcode
/// console. We use [debugPrint] (not dart:developer log) because the latter
/// often does not surface in Xcode's console or the plain run terminal.
///
/// Use this for tracing background API activity so it's easy to watch exactly
/// when each request fires, how long it took, and whether it hit the network,
/// the cache, or timed out.
///
/// Every message is redacted before it is printed, see [_redact]. The app now
/// sends the WooCommerce key and secret in the Authorization header, but a
/// logged URL or error from any older path must never carry live credentials.
class AppLog {
  AppLog._();

  /// Query parameters whose values must never reach a log.
  ///
  /// WooCommerce takes `consumer_key`/`consumer_secret` as query parameters, so
  /// an http `ClientException` — which includes the full URI in its
  /// `toString()` — prints the store's live credentials on every failed
  /// request. That was reaching logcat verbatim, where any log-capture tool or
  /// crash reporter would pick it up.
  static final RegExp _secrets = RegExp(
    r'((?:consumer_key|consumer_secret|oauth_consumer_key|key|secret|token|password|access_token|api_key)=)[^&\s"]+',
    caseSensitive: false,
  );

  /// Bearer tokens and Basic auth blobs, which appear when headers are dumped.
  static final RegExp _authHeader = RegExp(
    r'((?:bearer|basic)\s+)[A-Za-z0-9\-._~+/=]{8,}',
    caseSensitive: false,
  );

  static String _redact(String message) => message
      .replaceAllMapped(_secrets, (m) => '${m[1]}<redacted>')
      .replaceAllMapped(_authHeader, (m) => '${m[1]}<redacted>');

  static void net(String tag, String message) =>
      debugPrint('🌐 [$tag] ${_redact(message)}');

  static void cache(String tag, String message) =>
      debugPrint('📦 [$tag] ${_redact(message)}');

  static void ok(String tag, String message) =>
      debugPrint('✅ [$tag] ${_redact(message)}');

  static void refresh(String tag, String message) =>
      debugPrint('🔄 [$tag] ${_redact(message)}');

  static void timeout(String tag, String message) =>
      debugPrint('⏱️ [$tag] ${_redact(message)}');

  static void error(String tag, String message) =>
      debugPrint('❌ [$tag] ${_redact(message)}');
}
