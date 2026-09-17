import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../../core/network/app_http_client.dart';

/// Why a WooCommerce REST call failed, in terms a screen can act on.
enum WooApiErrorKind {
  /// The store URL or keys are missing from storage.
  noCredentials,

  /// 401 — key/secret rejected.
  unauthorized,

  /// 403 — the key is read-only or lacks this capability.
  forbidden,
  notFound,
  timeout,
  network,
  server,
  badResponse,
}

class WooApiException implements Exception {
  const WooApiException(this.kind, this.message, {this.statusCode});

  final WooApiErrorKind kind;
  final String message;
  final int? statusCode;

  String get userMessage => switch (kind) {
    WooApiErrorKind.noCredentials =>
      'The store isn\'t connected yet. Add the WooCommerce keys in Settings.',
    WooApiErrorKind.unauthorized =>
      'WooCommerce rejected the API keys. Check them in Settings.',
    WooApiErrorKind.forbidden =>
      'The WooCommerce key is read only. It needs read and write access to change this.',
    WooApiErrorKind.notFound => 'That no longer exists on the store.',
    WooApiErrorKind.timeout =>
      'The store took too long to respond. Check the connection and retry.',
    WooApiErrorKind.network =>
      'Couldn\'t reach the store. Check the connection.',
    WooApiErrorKind.server => 'The store returned an error. Try again shortly.',
    WooApiErrorKind.badResponse =>
      'The store returned something unexpected. Worth reporting.',
  };

  @override
  String toString() =>
      'WooApiException(${kind.name}${statusCode != null ? ' $statusCode' : ''}): $message';
}

/// Store URL and keys, read fresh for every request so a credential change
/// in Settings takes effect without a restart.
typedef WooCredentials = ({String baseUrl, String key, String secret});

/// A decoded WooCommerce response: the JSON body plus the headers, because
/// paging totals travel in `X-WP-Total` / `X-WP-TotalPages`.
class WooResponse {
  const WooResponse(this.body, this.headers);

  final Object? body;
  final Map<String, String> headers;

  int header(String name, {int fallback = -1}) =>
      int.tryParse(headers[name.toLowerCase()] ?? '') ?? fallback;

  Map<String, dynamic> get map =>
      body is Map<String, dynamic> ? body as Map<String, dynamic> : const {};

  List<dynamic> get list => body is List ? body as List : const [];
}

/// Transport for the store's REST API — WooCommerce's `/wp-json/wc/v3` by
/// default, or WordPress core's `/wp-json/wp/v2` with the application
/// password as [credentials].
///
/// Authenticates with HTTP Basic over HTTPS rather than the query-string
/// key/secret the older service uses, so a logged URL can never carry the
/// secret. Neither the keys nor response bodies are logged here.
class WooApiClient {
  WooApiClient({
    required this.credentials,
    this.namespace = '/wp-json/wc/v3',
    http.Client? client,
  }) : _client = client ?? createAppHttpClient();

  static const Duration _timeout = Duration(seconds: 30);

  /// Null when the store hasn't been set up on this device.
  final Future<WooCredentials?> Function() credentials;

  /// The REST namespace every path is appended to.
  final String namespace;
  final http.Client _client;

  Future<WooResponse> get(String path, {Map<String, String>? query}) =>
      _send('GET', path, query: query);

  Future<WooResponse> put(String path, {Map<String, dynamic>? body}) =>
      _send('PUT', path, body: body);

  Future<WooResponse> post(String path, {Map<String, dynamic>? body}) =>
      _send('POST', path, body: body);

  Future<WooResponse> delete(String path, {Map<String, String>? query}) =>
      _send('DELETE', path, query: query);

  Future<WooResponse> _send(
    String method,
    String path, {
    Map<String, String>? query,
    Map<String, dynamic>? body,
  }) async {
    final creds = await credentials();
    if (creds == null ||
        creds.baseUrl.isEmpty ||
        creds.key.isEmpty ||
        creds.secret.isEmpty) {
      throw const WooApiException(
        WooApiErrorKind.noCredentials,
        'No WooCommerce credentials in storage',
      );
    }

    final base =
        creds.baseUrl.endsWith('/')
            ? creds.baseUrl.substring(0, creds.baseUrl.length - 1)
            : creds.baseUrl;
    final uri = Uri.parse(
      '$base$namespace$path',
    ).replace(queryParameters: (query == null || query.isEmpty) ? null : query);
    final auth = base64Encode(utf8.encode('${creds.key}:${creds.secret}'));

    http.Response res;
    try {
      final request =
          http.Request(method, uri)
            ..headers['Authorization'] = 'Basic $auth'
            ..headers['Accept'] = 'application/json';
      if (body != null) {
        request.headers['Content-Type'] = 'application/json';
        request.body = jsonEncode(body);
      }
      final streamed = await _client.send(request).timeout(_timeout);
      res = await http.Response.fromStream(streamed);
    } on TimeoutException {
      throw WooApiException(
        WooApiErrorKind.timeout,
        '$method $path timed out after ${_timeout.inSeconds}s',
      );
    } catch (e) {
      throw WooApiException(WooApiErrorKind.network, '$method $path failed');
    }
    return _decode(method, path, res);
  }

  WooResponse _decode(String method, String path, http.Response res) {
    final code = res.statusCode;
    if (code >= 200 && code < 300) {
      if (res.body.isEmpty) return WooResponse(null, res.headers);
      try {
        return WooResponse(jsonDecode(res.body), res.headers);
      } catch (_) {
        throw WooApiException(
          WooApiErrorKind.badResponse,
          '$method $path returned ${res.body.length} bytes of non-JSON',
          statusCode: code,
        );
      }
    }

    // WooCommerce errors look like {code, message, data:{status}}.
    var detail = '';
    try {
      final j = jsonDecode(res.body);
      if (j is Map) detail = j['message']?.toString() ?? '';
    } catch (_) {}

    final kind = switch (code) {
      401 => WooApiErrorKind.unauthorized,
      403 => WooApiErrorKind.forbidden,
      404 => WooApiErrorKind.notFound,
      >= 500 => WooApiErrorKind.server,
      _ => WooApiErrorKind.badResponse,
    };
    throw WooApiException(
      kind,
      '$method $path -> $code $detail',
      statusCode: code,
    );
  }

  void dispose() => _client.close();
}
