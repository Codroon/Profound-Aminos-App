import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../../core/network/app_http_client.dart';

/// Why a Richpanel call failed. Kept explicit because the old Gorgias layer
/// collapsed every failure — timeout, auth, offline, server error — into one
/// generic "An unexpected error occurred", which made the support tab impossible
/// to diagnose from a screenshot.
enum RichpanelErrorKind {
  /// The key is missing from storage. The user has never configured Richpanel.
  noCredentials,

  /// 401 — the key is present but rejected. Wrong or revoked.
  unauthorized,

  /// 403 — the key is valid but not scoped for this endpoint.
  ///
  /// This is a real, observed state: as of the API probe the production key can
  /// read `/users`, `/tags` and `/teams` but is denied on `/tickets`. It needs
  /// its own kind so the UI can tell the admin to widen the key's permissions
  /// instead of showing a meaningless "something went wrong".
  forbidden,

  notFound,
  rateLimited,
  timeout,
  network,
  server,
  badResponse,
}

class RichpanelException implements Exception {
  final RichpanelErrorKind kind;
  final String message;
  final int? statusCode;

  const RichpanelException(this.kind, this.message, {this.statusCode});

  /// A sentence safe to show an admin — says what to do, not just what broke.
  String get userMessage {
    switch (kind) {
      case RichpanelErrorKind.noCredentials:
        return 'Richpanel is not connected yet. Add your API key in Settings.';
      case RichpanelErrorKind.unauthorized:
        return 'Richpanel rejected the API key. It may have been revoked or regenerated.';
      case RichpanelErrorKind.forbidden:
        return 'This Richpanel API key does not have permission for this data. '
            'Update the key\'s scopes in your Richpanel admin.';
      case RichpanelErrorKind.notFound:
        return 'That ticket no longer exists in Richpanel.';
      case RichpanelErrorKind.rateLimited:
        return 'Richpanel is rate limiting requests. Try again shortly.';
      case RichpanelErrorKind.timeout:
        return 'Richpanel took too long to respond. Check your connection and retry.';
      case RichpanelErrorKind.network:
        return 'Could not reach Richpanel. Check your connection.';
      case RichpanelErrorKind.server:
        return 'Richpanel is having problems on their end. Try again shortly.';
      case RichpanelErrorKind.badResponse:
        return 'Richpanel returned something unexpected. This is a bug worth reporting.';
    }
  }

  @override
  String toString() =>
      'RichpanelException(${kind.name}${statusCode != null ? ' $statusCode' : ''}): $message';
}

/// Transport for the Richpanel REST API.
///
/// Two deliberate departures from how the Gorgias layer worked:
///
/// 1. **Credentials are read per request** via [keyProvider], rather than being
///    baked in at construction. The Gorgias service was registered in get_it with
///    an empty credential map and later swapped by unregistering and re-registering
///    the singleton — so whichever instance a repository happened to resolve first
///    was captured forever, and credential refreshes silently missed it. A provider
///    callback removes that whole class of bug.
///
/// 2. **The key is never logged.** Not the key, not the auth header, not response
///    bodies. The previous implementation printed all three on every request.
class RichpanelApiClient {
  static const String baseUrl = 'https://api.richpanel.com/v1';
  static const Duration _timeout = Duration(seconds: 30);

  /// Returns the current API key, or null if Richpanel isn't configured.
  final Future<String?> Function() keyProvider;

  final http.Client _client;

  RichpanelApiClient({required this.keyProvider, http.Client? client})
    : _client = client ?? createAppHttpClient();

  Future<Map<String, dynamic>> get(String path, {Map<String, String>? query}) =>
      _send('GET', path, query: query);

  Future<Map<String, dynamic>> put(String path, {Map<String, dynamic>? body}) =>
      _send('PUT', path, body: body);

  Future<Map<String, dynamic>> post(
    String path, {
    Map<String, dynamic>? body,
  }) => _send('POST', path, body: body);

  Future<Map<String, dynamic>> _send(
    String method,
    String path, {
    Map<String, String>? query,
    Map<String, dynamic>? body,
  }) async {
    final key = await keyProvider();
    if (key == null || key.isEmpty) {
      throw const RichpanelException(
        RichpanelErrorKind.noCredentials,
        'No Richpanel API key in storage',
      );
    }

    final uri = Uri.parse(
      '$baseUrl$path',
    ).replace(queryParameters: (query == null || query.isEmpty) ? null : query);

    final headers = <String, String>{
      'x-richpanel-key': key,
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };

    http.Response res;
    try {
      final request = http.Request(method, uri)..headers.addAll(headers);
      if (body != null) request.body = jsonEncode(body);
      final streamed = await _client.send(request).timeout(_timeout);
      res = await http.Response.fromStream(streamed);
    } on TimeoutException {
      throw RichpanelException(
        RichpanelErrorKind.timeout,
        '$method $path timed out after ${_timeout.inSeconds}s',
      );
    } catch (e) {
      // Note: `e` may name the host but never carries the key, which is only
      // ever in the header map above.
      throw RichpanelException(
        RichpanelErrorKind.network,
        '$method $path failed: $e',
      );
    }

    return _decode(method, path, res);
  }

  Map<String, dynamic> _decode(String method, String path, http.Response res) {
    final code = res.statusCode;

    if (code >= 200 && code < 300) {
      if (res.body.isEmpty) return const {};
      try {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic>) return decoded;
        // Some endpoints could return a bare list; wrap it so callers always
        // get a map and never have to type-test the top level.
        return {'data': decoded};
      } catch (_) {
        throw RichpanelException(
          RichpanelErrorKind.badResponse,
          '$method $path returned ${res.body.length} bytes of non-JSON',
          statusCode: code,
        );
      }
    }

    // Pull out the server's own message when there is one — Richpanel uses both
    // {"error": {"message": ...}} and {"message": ...} shapes.
    String detail = '';
    try {
      final j = jsonDecode(res.body);
      if (j is Map) {
        final err = j['error'];
        detail =
            (err is Map ? err['message'] : err)?.toString() ??
            j['message']?.toString() ??
            '';
      }
    } catch (_) {
      detail = res.body.length > 200 ? res.body.substring(0, 200) : res.body;
    }

    final kind = switch (code) {
      401 => RichpanelErrorKind.unauthorized,
      403 => RichpanelErrorKind.forbidden,
      404 => RichpanelErrorKind.notFound,
      429 => RichpanelErrorKind.rateLimited,
      >= 500 => RichpanelErrorKind.server,
      _ => RichpanelErrorKind.badResponse,
    };

    throw RichpanelException(
      kind,
      '$method $path -> $code $detail',
      statusCode: code,
    );
  }

  void dispose() => _client.close();
}
