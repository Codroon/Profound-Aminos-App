import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'auth_event.dart';
import 'auth_state.dart';
import '../../../../core/services/api_credential_service.dart';
import '../../../../core/services/crediential_storage_service.dart';
import '../../../../core/services/woocommerce_service.dart';
import '../../../../core/utils/store_time.dart';
import 'package:woo_management_app/features/shipping/data/services/woocommerce_shipping_service.dart';

/// Invalidate all cached credentials/data so freshly saved or cleared
/// credentials take effect immediately instead of waiting for a TTL.
void _invalidateCredentialCaches() {
  WooCommerceService.clearCredentialCache();
  WooCommerceShippingService.clearCredentialCache();
  WooCommerceShippingService.clearStatsCache();
  // Drop the cached store offset so a different store's timezone is re-fetched.
  StoreTime.reset();
}

class AuthBloc extends Bloc<AuthEvent, AuthState> {
  final CredentialStorageService _storageService;

  AuthBloc({CredentialStorageService? storageService})
    : _storageService = storageService ?? CredentialStorageService(),
      super(AuthInitial()) {
    on<SubmitCredentials>(_onSubmitCredentials);
    on<TestCredentials>(_onTestCredentials);
    on<LoadCredentials>(_onLoadCredentials);
    on<ClearCredentials>(_onClearCredentials);
  }

  Future<void> _onSubmitCredentials(
    SubmitCredentials event,
    Emitter<AuthState> emit,
  ) async {
    emit(AuthLoading());
    try {
      await _storageService.saveCredentials(event.credentials);
      _invalidateCredentialCaches();
      debugPrint('[AuthBloc] Credentials saved successfully.');
      emit(AuthSuccess());
    } catch (e) {
      debugPrint('[AuthBloc] Failed to save credentials: ${e.toString()}');
      emit(AuthFailure('Failed to save credentials.'));
    }
  }

  Future<void> _onTestCredentials(
    TestCredentials event,
    Emitter<AuthState> emit,
  ) async {
    emit(AuthLoading());
    try {
      final tester = ApiService(event.credentials);
      final wooOK = await tester.testWooCommerce();
      final wpOK = await tester.testWordPress();
      debugPrint('[AuthBloc] WooCommerce OK: $wooOK, WordPress OK: $wpOK');
      if (wooOK) {
        emit(AuthSuccess());
      } else {
        String failMsg = 'WooCommerce credentials are required and failed.\n';
        if (!wooOK) failMsg += 'WooCommerce failed.';
        debugPrint('[AuthBloc] $failMsg');
        emit(AuthFailure(failMsg));
      }
    } catch (e) {
      debugPrint('[AuthBloc] Error testing credentials: ${e.toString()}');
      emit(AuthFailure('Error testing credentials.'));
    }
  }

  Future<void> _onLoadCredentials(
    LoadCredentials event,
    Emitter<AuthState> emit,
  ) async {
    emit(AuthLoading());
    try {
      final creds = await _storageService.getCredentials();
      // Field names and whether each is set — never the values. This printed
      // the whole credentials object, so the store's consumer key and secret
      // and the support API key went to the device log verbatim on every
      // load, where any log-capture tool or crash reporter would collect them.
      final summary = creds.entries
          .map(
            (e) => '${e.key}=${(e.value?.isEmpty ?? true) ? 'empty' : 'set'}',
          )
          .join(', ');
      debugPrint('[AuthBloc] Credentials loaded: {$summary}');
      emit(CredentialsLoaded(creds));
    } catch (e) {
      debugPrint('[AuthBloc] Failed to load credentials: ${e.toString()}');
      emit(AuthFailure('Failed to load credentials.'));
    }
  }

  Future<void> _onClearCredentials(
    ClearCredentials event,
    Emitter<AuthState> emit,
  ) async {
    emit(AuthLoading());
    try {
      await _storageService.clearAll();
      _invalidateCredentialCaches();
      debugPrint('[AuthBloc] Credentials cleared.');
      emit(AuthSuccess());
    } catch (e) {
      debugPrint('[AuthBloc] Failed to clear credentials: ${e.toString()}');
      emit(AuthFailure('Failed to clear credentials.'));
    }
  }
}
