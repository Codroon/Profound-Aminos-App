import 'package:equatable/equatable.dart';

import '../../../core/error/failure_kind.dart';
import '../../../core/network/network_info.dart';
import '../data/richpanel_api_client.dart';

/// What a support screen needs to know about an error: how to draw it
/// ([kind]) and one sentence to say about it ([message]).
///
/// The transport already classifies Richpanel's answers; this folds that onto
/// the app-wide [FailureKind] the shared status views take, and keeps the
/// transport's own sentence, which says what to *do* — "add your API key in
/// Settings" — rather than what broke.
class SupportFailure extends Equatable {
  const SupportFailure({
    required this.kind,
    required this.message,
    this.needsSetup = false,
  });

  final FailureKind kind;
  final String message;

  /// True when Richpanel has never been connected on this device, which is a
  /// different state from a key that stopped working.
  final bool needsSetup;

  static Future<SupportFailure> from(Object error) async {
    if (error is RichpanelException) {
      switch (error.kind) {
        case RichpanelErrorKind.noCredentials:
          return SupportFailure(
            kind: FailureKind.unauthorized,
            message: error.userMessage,
            needsSetup: true,
          );
        case RichpanelErrorKind.unauthorized:
        case RichpanelErrorKind.forbidden:
          return SupportFailure(
            kind: FailureKind.unauthorized,
            message: error.userMessage,
          );
        case RichpanelErrorKind.network:
          // The transport saw a connection problem, but that also covers a
          // request dropped mid-flight on a working network; only the OS can
          // say which, so ask it before claiming "offline".
          var connected = true;
          try {
            connected = await NetworkInfoImpl().isConnected;
          } catch (_) {}
          return SupportFailure(
            kind: connected ? FailureKind.failed : FailureKind.offline,
            message:
                connected
                    ? 'Richpanel didn\'t answer. It may be a moment\'s glitch.'
                    : error.userMessage,
          );
        case RichpanelErrorKind.timeout:
        case RichpanelErrorKind.notFound:
        case RichpanelErrorKind.rateLimited:
        case RichpanelErrorKind.server:
        case RichpanelErrorKind.badResponse:
          return SupportFailure(
            kind: FailureKind.failed,
            message: error.userMessage,
          );
      }
    }
    final kind = await FailureKind.detect(error);
    return SupportFailure(
      kind: kind,
      message: switch (kind) {
        FailureKind.offline => 'You\'re offline. Reconnect and try again.',
        FailureKind.unauthorized =>
          'Richpanel rejected the API key. Check it in Settings.',
        FailureKind.failed => 'Something went wrong talking to Richpanel.',
      },
    );
  }

  @override
  List<Object?> get props => [kind, message, needsSetup];
}
