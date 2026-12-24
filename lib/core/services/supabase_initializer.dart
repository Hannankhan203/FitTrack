import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';
import '../errors/supabase_setup_error.dart';
import '../../features/auth/domain/auth_callback.dart';
import 'auth_callback_url_cleaner.dart';
import 'secure_auth_storage.dart';

typedef SupabaseClientFactory = Future<SupabaseClient> Function(
  SupabaseConfig config,
);

sealed class SupabaseInitializationResult {
  const SupabaseInitializationResult();
}

class SupabaseInitializationSuccess extends SupabaseInitializationResult {
  const SupabaseInitializationSuccess(
    this.client, {
    this.initialCallbackNotice,
    this.initialCallbackFlow,
    this.initialCallbackUri,
  });

  final SupabaseClient client;
  final AuthCallbackNotice? initialCallbackNotice;
  final AuthCallbackFlow? initialCallbackFlow;
  final Uri? initialCallbackUri;
}

class SupabaseInitializationUnavailable extends SupabaseInitializationResult {
  const SupabaseInitializationUnavailable(this.error);

  final SupabaseSetupError error;
}

/// Validates configuration and initializes Supabase behind an injectable seam.
class SupabaseInitializer {
  const SupabaseInitializer();

  /// Builds the SDK callback predicate enforcing Prompt 03 matching, Prompt 04
  /// port-mismatch rejection, PKCE-only `token_hash` blocking, and bounded
  /// duplicate suppression.
  static bool Function(Uri uri) buildDetectSessionInUriPredicate(
    SupabaseConfig config, {
    AuthCallbackDeduplicator? deduplicator,
    void Function(AuthCallbackInspection inspection)? onInspection,
  }) {
    final seen = deduplicator ?? AuthCallbackDeduplicator();
    return (Uri incoming) {
      final inspection = AuthCallbackClassifier.inspectIncomingCallback(
        incoming,
        config,
      );
      if (!inspection.recognized) return false;
      onInspection?.call(inspection);
      if (!inspection.shouldAllowSdkExchange) return false;
      final fingerprint = inspection.fingerprint;
      if (fingerprint != null && !seen.markProcessed(fingerprint)) {
        return false;
      }
      return true;
    };
  }

  /// Builds Supabase Auth client options with explicit PKCE flow, secure
  /// session/PKCE storage, and FitTrack's validated callback URI predicate.
  static FlutterAuthClientOptions buildAuthClientOptions(
    SupabaseConfig config, {
    required LocalStorage localStorage,
    required GotrueAsyncStorage pkceAsyncStorage,
    AuthCallbackDeduplicator? deduplicator,
    void Function(AuthCallbackInspection inspection)? onInspection,
  }) {
    return FlutterAuthClientOptions(
      authFlowType: AuthFlowType.pkce,
      localStorage: localStorage,
      pkceAsyncStorage: pkceAsyncStorage,
      detectSessionInUriPredicate: buildDetectSessionInUriPredicate(
        config,
        deduplicator: deduplicator,
        onInspection: onInspection,
      ),
    );
  }

  Future<SupabaseInitializationResult> initialize(
    SupabaseConfig config, {
    SupabaseClientFactory? clientFactory,
    Uri? Function()? readInitialUri,
    AuthCallbackDeduplicator? deduplicator,
  }) async {
    if (!config.isValid) {
      return SupabaseInitializationUnavailable(_configurationError(config));
    }

    final initialUri =
        (readInitialUri ?? AuthCallbackUrlCleaner.defaultReadCurrentUri)();
    final initialInspection = initialUri == null
        ? const AuthCallbackInspection.ignored()
        : AuthCallbackClassifier.inspectIncomingCallback(initialUri, config);

    final callbackDeduplicator = deduplicator ?? AuthCallbackDeduplicator();
    AuthCallbackNotice? observedNotice = initialInspection.notice;
    AuthCallbackFlow? observedFlow = initialInspection.recognized
        ? initialInspection.flow
        : null;
    Uri? callbackCleanupUri =
        initialInspection.recognized && initialInspection.shouldCleanUrl
        ? initialUri
        : null;

    try {
      final client = await (clientFactory != null
          ? clientFactory(config)
          : _initializeWithSupabase(
              config,
              deduplicator: callbackDeduplicator,
              onInspection: (inspection) {
                if (inspection.notice != null) {
                  observedNotice ??= inspection.notice;
                }
                if (observedFlow == null ||
                    observedFlow == AuthCallbackFlow.unknown) {
                  observedFlow = inspection.flow;
                }
              },
            ));
      return SupabaseInitializationSuccess(
        client,
        initialCallbackNotice: observedNotice,
        initialCallbackFlow: observedFlow,
        initialCallbackUri: callbackCleanupUri,
      );
    } on SecureAuthStorageInitializationException catch (error) {
      return SupabaseInitializationUnavailable(
        SupabaseSetupError(
          kIsWeb
              ? SupabaseSetupErrorKind.browserStorageInitializationFailed
              : SupabaseSetupErrorKind.secureStorageInitializationFailed,
          kIsWeb
              ? 'Browser authentication storage could not initialize. Allow site storage and run FitTrack on HTTPS or localhost.'
              : 'Secure authentication storage could not initialize on this device.',
          diagnosticCode: error.diagnosticCode,
        ),
      );
    } on Object catch (error) {
      final callbackKind = AuthCallbackClassifier.classifyCallbackError(
        error,
        flow: observedFlow ?? AuthCallbackFlow.unknown,
      );
      if (callbackKind != null) {
        final notice = AuthCallbackNotice.fromKind(callbackKind);
        return SupabaseInitializationUnavailable(
          SupabaseSetupError(
            SupabaseSetupErrorKind.initializationFailed,
            notice.message,
            diagnosticCode: error.runtimeType.toString(),
          ),
        );
      }
      return SupabaseInitializationUnavailable(
        // The SDK exception is intentionally sanitized at the boundary.
        // The exception type is useful in debug logs but never its message.
        SupabaseSetupError(
          SupabaseSetupErrorKind.initializationFailed,
          'Supabase SDK initialization failed. Check the configuration, connection, and browser storage settings.',
          diagnosticCode: error.runtimeType.toString(),
        ),
      );
    }
  }

  SupabaseSetupError _configurationError(SupabaseConfig config) {
    final issues = config.validationIssues;
    final kind = switch (true) {
      _
          when config.configurationFailure ==
              SupabaseConfigurationFailure.assetUnavailable =>
        SupabaseSetupErrorKind.configurationAssetUnavailable,
      _
          when config.configurationFailure ==
              SupabaseConfigurationFailure.malformedJson =>
        SupabaseSetupErrorKind.malformedConfigurationJson,
      _
          when config.configurationFailure ==
              SupabaseConfigurationFailure.invalidSchema =>
        SupabaseSetupErrorKind.invalidConfigurationSchema,
      _ when config.url.trim().isEmpty => SupabaseSetupErrorKind.missingUrl,
      _ when issues.any((issue) => issue.startsWith('SUPABASE_URL')) =>
        SupabaseSetupErrorKind.invalidUrl,
      _ when config.publishableKey.trim().isEmpty =>
        SupabaseSetupErrorKind.missingPublishableKey,
      _
          when issues.any(
            (issue) => issue.startsWith('SUPABASE_PUBLISHABLE_KEY'),
          ) =>
        SupabaseSetupErrorKind.invalidPublishableKey,
      _ when issues.contains('SITE_URL is missing.') =>
        SupabaseSetupErrorKind.missingSiteUrl,
      _ when issues.any((issue) => issue.startsWith('SITE_URL')) =>
        SupabaseSetupErrorKind.invalidSiteUrl,
      _
          when issues.any(
            (issue) =>
                issue.startsWith('WEB_AUTH_CALLBACK_URL') ||
                issue.startsWith('LOCAL_WEB_CALLBACK_URL') ||
                issue.startsWith('MOBILE_APP_CALLBACK_URL') ||
                issue.startsWith('AUTH_CALLBACK_MODE'),
          ) =>
        SupabaseSetupErrorKind.invalidAuthRedirect,
      _ => SupabaseSetupErrorKind.invalidConfiguration,
    };
    return SupabaseSetupError(kind, issues.join(' '));
  }

  Future<SupabaseClient> _initializeWithSupabase(
    SupabaseConfig config, {
    required AuthCallbackDeduplicator deduplicator,
    required void Function(AuthCallbackInspection inspection) onInspection,
  }) async {
    final sessionKey =
        'sb-${Uri.parse(config.url).host.split('.').first}-auth-token';
    final secureAuthStorage = SecureSupabaseAuthStorage(sessionKey: sessionKey);
    // Probe the same storage instance before Supabase marks its global client
    // initialized. A browser storage denial must not leave a half-initialized
    // singleton that makes later startup attempts report misleading success.
    try {
      await secureAuthStorage.initialize();
    } on Object catch (error) {
      // Platform storage exceptions may include keys or stored values. Keep
      // only the exception type for the sanitized startup diagnostic.
      throw SecureAuthStorageInitializationException(
        error.runtimeType.toString(),
      );
    }
    await Supabase.initialize(
      url: config.url,
      publishableKey: config.publishableKey,
      // Supabase SDK debug logs may include request or auth error details.
      // Keep diagnostics limited to FitTrack's sanitized setup errors.
      debug: false,
      authOptions: buildAuthClientOptions(
        config,
        localStorage: secureAuthStorage,
        pkceAsyncStorage: secureAuthStorage,
        deduplicator: deduplicator,
        onInspection: onInspection,
      ),
    );
    return Supabase.instance.client;
  }
}
