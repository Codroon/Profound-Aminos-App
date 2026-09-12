import 'dart:io';

import 'package:dio/dio.dart';
import 'package:http/http.dart' as http;

import '../network/network_info.dart';

/// What went wrong, at the only level of detail a screen can act on.
///
/// The lists in this app caught errors and stringified them — `'Failed to load
/// shipments: $e'` — so a dead connection, an expired key and a 500 all reached
/// the user as the same sentence. This narrows a caught error to the three
/// cases a screen genuinely renders differently.
enum FailureKind {
  /// No usable connection. Worth saying plainly: "failed to load" sends people
  /// hunting for a bug that is actually their aeroplane mode.
  offline,

  /// Reached the store, but it refused or broke. Retrying may help.
  failed,

  /// Credentials are wrong or expired. Retrying will not help, so the screen
  /// should say so rather than offering a button that can't work.
  unauthorized;

  /// Classifies a caught error.
  ///
  /// Deliberately conservative: anything not recognisably a connection problem
  /// is reported as [failed] rather than guessed at. Telling someone they are
  /// offline when they aren't is worse than saying nothing specific.
  static FailureKind of(Object error) {
    if (error is SocketException) return FailureKind.offline;

    if (error is DioException) {
      switch (error.type) {
        case DioExceptionType.connectionError:
          return FailureKind.offline;
        case DioExceptionType.connectionTimeout:
        case DioExceptionType.sendTimeout:
        case DioExceptionType.receiveTimeout:
          // A timeout is usually a bad connection rather than a broken store,
          // but it isn't proof of being offline, so it stays a plain failure.
          return FailureKind.failed;
        case DioExceptionType.badResponse:
          final code = error.response?.statusCode;
          if (code == 401 || code == 403) return FailureKind.unauthorized;
          return FailureKind.failed;
        case DioExceptionType.badCertificate:
        case DioExceptionType.cancel:
        case DioExceptionType.unknown:
          // Dio reports a dead network as `unknown` wrapping a SocketException
          // often enough that it's worth unwrapping before giving up.
          final inner = error.error;
          if (inner is SocketException) return FailureKind.offline;
          return FailureKind.failed;
      }
    }

    return FailureKind.failed;
  }

  /// Like [of], but asks the OS when the error type can't settle it.
  ///
  /// On Android a dead network arrives as an http `ClientException` that also
  /// implements `SocketException`, so [of] already gets it right. On iOS the
  /// Cupertino client raises a plain `ClientException` with no such marker, and
  /// classifying every one of those as "offline" would be a lie — they're also
  /// thrown for malformed responses and connections dropped mid-flight.
  ///
  /// So for the inconclusive cases we ask connectivity directly rather than
  /// sniffing an error message, and only then upgrade to [offline].
  static Future<FailureKind> detect(Object error) async {
    final kind = of(error);
    if (kind != FailureKind.failed) return kind;

    if (error is http.ClientException || error is DioException) {
      try {
        if (!await NetworkInfoImpl().isConnected) return FailureKind.offline;
      } catch (_) {
        // Connectivity itself failed to answer; keep the honest fallback.
      }
    }
    return kind;
  }
}
