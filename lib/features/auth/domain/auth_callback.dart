import '../../../core/config/supabase_config.dart';

/// Supported authentication callback flows derived from safe URL markers.
/// Only explicit `type=recovery` maps to [recovery]; unrelated values such as
/// `type=profile` stay [unknown].
enum AuthCallbackFlow { unknown, signup, recovery }

/// Recoverable, user-safe authentication callback outcomes.
enum AuthCallbackKind {
  emailVerificationSucceeded,
  emailVerificationCrossDevice,
  emailVerificationExpired,
  emailVerificationInvalid,
  recoveryCrossDevice,
  recoveryExpired,
  recoveryInvalid,
  callbackCrossDevice,
  localDevPortMismatch,
  callbackFailed,
}

/// Sanitized, UI-ready callback notice that never stores raw URIs, tokens,
/// authorization codes, token hashes, PKCE verifiers, or SDK exception text.
class AuthCallbackNotice {
  const AuthCallbackNotice({
    required this.kind,
    required this.title,
    required this.message,
  });

  factory AuthCallbackNotice.fromKind(AuthCallbackKind kind) => switch (kind) {
    AuthCallbackKind.emailVerificationSucceeded => const AuthCallbackNotice(
      kind: AuthCallbackKind.emailVerificationSucceeded,
      title: 'Email verified',
      message: 'Your email address has been verified. Continue to FitTrack to get started.',
    ),
    AuthCallbackKind.emailVerificationCrossDevice => const AuthCallbackNotice(
      kind: AuthCallbackKind.emailVerificationCrossDevice,
      title: 'Opened on a different device?',
      message: 'This verification link could not complete sign-in here because it was opened on a different device or browser. Your email may already be verified—try signing in on the original device, or sign in below.',
    ),
    AuthCallbackKind.emailVerificationExpired => const AuthCallbackNotice(
      kind: AuthCallbackKind.emailVerificationExpired,
      title: 'Verification link expired',
      message: 'This verification link has expired. If your account is already verified, try signing in below. Otherwise, return to registration to request a new account.',
    ),
    AuthCallbackKind.emailVerificationInvalid => const AuthCallbackNotice(
      kind: AuthCallbackKind.emailVerificationInvalid,
      title: 'Verification link unavailable',
      message: 'This verification link is invalid or has already been used. Try signing in if your email is already verified, or return to sign in.',
    ),
    AuthCallbackKind.recoveryCrossDevice => const AuthCallbackNotice(
      kind: AuthCallbackKind.recoveryCrossDevice,
      title: 'Open this link on the same device',
      message: 'Password reset links must be opened in the same browser or device where you requested the reset. Request a new reset link on this device to continue.',
    ),
    AuthCallbackKind.recoveryExpired => const AuthCallbackNotice(
      kind: AuthCallbackKind.recoveryExpired,
      title: 'Reset link expired',
      message: 'This password reset link has expired. Request a new reset link from the sign-in screen to choose a new password.',
    ),
    AuthCallbackKind.recoveryInvalid => const AuthCallbackNotice(
      kind: AuthCallbackKind.recoveryInvalid,
      title: 'Reset link unavailable',
      message: 'This password reset link is invalid or has already been used. Request a new reset link from the sign-in screen to choose a new password.',
    ),
    AuthCallbackKind.callbackCrossDevice => const AuthCallbackNotice(
      kind: AuthCallbackKind.callbackCrossDevice,
      title: 'Opened on a different device?',
      message: 'This authentication link could not complete here because it was opened in a different browser or device than where it was requested. Try signing in, or request a new link on this device.',
    ),
    AuthCallbackKind.localDevPortMismatch => const AuthCallbackNotice(
      kind: AuthCallbackKind.localDevPortMismatch,
      title: 'Local callback address changed',
      message: 'The local development address has changed since this link was sent. Open FitTrack on the configured local port, or return to sign in below.',
    ),
    AuthCallbackKind.callbackFailed => const AuthCallbackNotice(
      kind: AuthCallbackKind.callbackFailed,
      title: 'Link could not be completed',
      message: 'This authentication link could not be completed. Return to sign in to try again.',
    ),
  };

  final AuthCallbackKind kind;
  final String title;
  final String message;

  bool get isSuccess => kind == AuthCallbackKind.emailVerificationSucceeded;

  bool get isRecoveryFailure =>
      kind == AuthCallbackKind.recoveryCrossDevice ||
      kind == AuthCallbackKind.recoveryExpired ||
      kind == AuthCallbackKind.recoveryInvalid;

  bool get isCrossDeviceOrPortMismatch =>
      kind == AuthCallbackKind.emailVerificationCrossDevice ||
      kind == AuthCallbackKind.recoveryCrossDevice ||
      kind == AuthCallbackKind.callbackCrossDevice ||
      kind == AuthCallbackKind.localDevPortMismatch;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AuthCallbackNotice &&
          other.kind == kind &&
          other.title == title &&
          other.message == message;

  @override
  int get hashCode => Object.hash(kind, title, message);

  @override
  String toString() => 'AuthCallbackNotice(${kind.name})';
}

/// Safe inspection outcome for an incoming browser or deep-link URI.
/// Never retains raw tokens, authorization codes, token hashes, or full URIs.
class AuthCallbackInspection {
  const AuthCallbackInspection({
    required this.recognized,
    required this.shouldAllowSdkExchange,
    required this.shouldCleanUrl,
    required this.flow,
    this.fingerprint,
    this.notice,
  });

  const AuthCallbackInspection.ignored()
    : recognized = false,
      shouldAllowSdkExchange = false,
      shouldCleanUrl = false,
      flow = AuthCallbackFlow.unknown,
      fingerprint = null,
      notice = null;

  final bool recognized;
  final bool shouldAllowSdkExchange;
  final bool shouldCleanUrl;
  final AuthCallbackFlow flow;

  /// Non-reversible digest used solely for in-memory duplicate suppression.
  final String? fingerprint;

  /// Pre-exchange recoverable notice (e.g., port mismatch, error params, or
  /// unsupported token_hash in PKCE mode).
  final AuthCallbackNotice? notice;
}

/// Sensitive query/fragment parameter names stripped after callback handling.
const Set<String> sensitiveAuthCallbackParameters = {
  'code',
  'access_token',
  'refresh_token',
  'expires_in',
  'expires_at',
  'token_type',
  'provider_token',
  'provider_refresh_token',
  'token_hash',
  'type',
  'error',
  'error_code',
  'error_description',
  'sb',
};

/// Central classifier for incoming auth callback URIs and recoverable SDK
/// callback errors.
abstract final class AuthCallbackClassifier {
  static AuthCallbackInspection inspectIncomingCallback(
    Uri incoming,
    SupabaseConfig config,
  ) {
    final localWeb = config.localWebCallbackUrl.trim();
    if (config.isWeb &&
        !config.isReleaseMode &&
        localWeb.isNotEmpty &&
        SupabaseConfig.isLocalDevPortMismatch(
          incoming,
          localWeb,
          isReleaseMode: config.isReleaseMode,
        )) {
      return AuthCallbackInspection(
        recognized: true,
        shouldAllowSdkExchange: false,
        shouldCleanUrl: true,
        flow: _extractFlow(_collectSafeParams(incoming)),
        fingerprint: _fingerprintUri(incoming),
        notice: AuthCallbackNotice.fromKind(
          AuthCallbackKind.localDevPortMismatch,
        ),
      );
    }

    if (!config.recognizesAuthCallback(incoming)) {
      return const AuthCallbackInspection.ignored();
    }

    final params = _collectSafeParams(incoming);
    final flow = _extractFlow(params);
    final fingerprint = _fingerprintUri(incoming);

    final hasError = _hasNonEmptyAny(params, const [
      'error',
      'error_code',
      'error_description',
    ]);
    if (hasError) {
      final kind = _classifyErrorMarkers(
        code: params['error_code'] ?? params['error'],
        description: params['error_description'],
        flow: flow,
      );
      return AuthCallbackInspection(
        recognized: true,
        shouldAllowSdkExchange: false,
        shouldCleanUrl: true,
        flow: flow,
        fingerprint: fingerprint,
        notice: AuthCallbackNotice.fromKind(kind),
      );
    }

    final hasCode = _hasNonEmpty(params['code']);
    final hasImplicitTokens = _hasNonEmptyAny(params, const [
      'access_token',
      'refresh_token',
    ]);
    final hasTokenHash = _hasNonEmpty(params['token_hash']);

    // Option C (token_hash verification) is intentionally disabled while
    // AUTH_CALLBACK_MODE remains pkce. Never auto-exchange token_hash links.
    if (hasTokenHash && !hasCode && !hasImplicitTokens) {
      final kind = flow == AuthCallbackFlow.recovery
          ? AuthCallbackKind.recoveryInvalid
          : flow == AuthCallbackFlow.signup
          ? AuthCallbackKind.emailVerificationInvalid
          : AuthCallbackKind.callbackFailed;
      return AuthCallbackInspection(
        recognized: true,
        shouldAllowSdkExchange: false,
        shouldCleanUrl: true,
        flow: flow,
        fingerprint: fingerprint,
        notice: AuthCallbackNotice.fromKind(kind),
      );
    }

    return AuthCallbackInspection(
      recognized: true,
      shouldAllowSdkExchange: hasCode || hasImplicitTokens,
      shouldCleanUrl: true,
      flow: flow,
      fingerprint: fingerprint,
    );
  }

  /// Classifies a thrown/streamed auth error into a recoverable callback kind.
  /// Returns `null` for unrecognized/infrastructure errors so fatal failures
  /// are never suppressed.
  static AuthCallbackKind? classifyCallbackError(
    Object error, {
    AuthCallbackFlow flow = AuthCallbackFlow.unknown,
  }) {
    String? code;
    String? message;

    // Inspect dynamic error shape safely for AuthException-compatible objects
    // without importing supabase_flutter into the domain layer.
    try {
      final dynamic candidate = error;
      if (candidate.runtimeType.toString().contains('Auth')) {
        final rawCode = candidate.code;
        if (rawCode is String) code = rawCode;
        final rawMessage = candidate.message;
        if (rawMessage is String) message = rawMessage;
      }
    } on NoSuchMethodError {
      return null;
    } on Object {
      return null;
    }

    if (code == null && message == null) return null;

    final normalizedCode = (code ?? '').trim().toLowerCase();
    final normalizedMessage = (message ?? '').trim().toLowerCase();

    final isPkceMissing =
        normalizedCode == 'flow_state_not_found' ||
        normalizedCode == 'bad_code_verifier' ||
        normalizedMessage.contains('code verifier') ||
        normalizedMessage.contains('code_verifier') ||
        normalizedMessage.contains('pkce');
    if (isPkceMissing) {
      return switch (flow) {
        AuthCallbackFlow.recovery => AuthCallbackKind.recoveryCrossDevice,
        AuthCallbackFlow.signup =>
          AuthCallbackKind.emailVerificationCrossDevice,
        AuthCallbackFlow.unknown => AuthCallbackKind.callbackCrossDevice,
      };
    }

    final isExpired =
        normalizedCode == 'otp_expired' ||
        normalizedCode == 'flow_state_expired' ||
        normalizedMessage.contains('expired');
    if (isExpired) {
      return switch (flow) {
        AuthCallbackFlow.recovery => AuthCallbackKind.recoveryExpired,
        AuthCallbackFlow.signup => AuthCallbackKind.emailVerificationExpired,
        AuthCallbackFlow.unknown => AuthCallbackKind.emailVerificationExpired,
      };
    }

    final isInvalidCallback =
        normalizedCode == 'invalid_grant' ||
        normalizedCode == 'access_denied' ||
        normalizedCode == 'otp_disabled' ||
        normalizedCode == 'bad_oauth_callback' ||
        normalizedCode == 'invalid_token' ||
        normalizedMessage.contains('invalid flow state') ||
        normalizedMessage.contains('already used') ||
        normalizedMessage.contains('invalid token') ||
        normalizedMessage.contains('invalid grant') ||
        normalizedMessage.contains('invalid otp') ||
        normalizedMessage.contains('one-time password');
    if (isInvalidCallback) {
      return switch (flow) {
        AuthCallbackFlow.recovery => AuthCallbackKind.recoveryInvalid,
        AuthCallbackFlow.signup => AuthCallbackKind.emailVerificationInvalid,
        AuthCallbackFlow.unknown => AuthCallbackKind.callbackFailed,
      };
    }

    return null;
  }

  static AuthCallbackKind _classifyErrorMarkers({
    required String? code,
    required String? description,
    required AuthCallbackFlow flow,
  }) {
    final normalizedCode = (code ?? '').trim().toLowerCase();
    final normalizedDescription = (description ?? '').trim().toLowerCase();

    if (normalizedCode == 'flow_state_not_found' ||
        normalizedCode == 'bad_code_verifier' ||
        normalizedDescription.contains('code verifier') ||
        normalizedDescription.contains('code_verifier') ||
        normalizedDescription.contains('pkce')) {
      return switch (flow) {
        AuthCallbackFlow.recovery => AuthCallbackKind.recoveryCrossDevice,
        AuthCallbackFlow.signup =>
          AuthCallbackKind.emailVerificationCrossDevice,
        AuthCallbackFlow.unknown => AuthCallbackKind.callbackCrossDevice,
      };
    }

    if (normalizedCode == 'otp_expired' ||
        normalizedCode == 'flow_state_expired' ||
        normalizedDescription.contains('expired')) {
      return switch (flow) {
        AuthCallbackFlow.recovery => AuthCallbackKind.recoveryExpired,
        AuthCallbackFlow.signup => AuthCallbackKind.emailVerificationExpired,
        AuthCallbackFlow.unknown => AuthCallbackKind.callbackFailed,
      };
    }

    if (normalizedCode == 'access_denied' ||
        normalizedCode == 'invalid_grant' ||
        normalizedCode == 'invalid_request' ||
        normalizedCode == 'invalid_token' ||
        normalizedCode == 'otp_disabled' ||
        normalizedCode == 'bad_oauth_callback' ||
        normalizedDescription.contains('already used') ||
        normalizedDescription.contains('invalid')) {
      return switch (flow) {
        AuthCallbackFlow.recovery => AuthCallbackKind.recoveryInvalid,
        AuthCallbackFlow.signup => AuthCallbackKind.emailVerificationInvalid,
        AuthCallbackFlow.unknown => AuthCallbackKind.callbackFailed,
      };
    }

    return AuthCallbackKind.callbackFailed;
  }

  static Map<String, String> _collectSafeParams(Uri incoming) {
    final params = <String, String>{...incoming.queryParameters};
    if (incoming.fragment.isNotEmpty && !incoming.fragment.startsWith('/')) {
      try {
        params.addAll(Uri.splitQueryString(incoming.fragment));
      } on FormatException {
        // Ignore malformed non-route fragments; caller falls back safely.
      }
    }
    return params;
  }

  static AuthCallbackFlow _extractFlow(Map<String, String> params) {
    final type = (params['type'] ?? '').trim().toLowerCase();
    return switch (type) {
      'recovery' => AuthCallbackFlow.recovery,
      'signup' ||
      'email' ||
      'email_change' ||
      'invite' => AuthCallbackFlow.signup,
      _ => AuthCallbackFlow.unknown,
    };
  }

  static bool _hasNonEmpty(String? value) =>
      value != null && value.trim().isNotEmpty;

  static bool _hasNonEmptyAny(Map<String, String> params, List<String> keys) =>
      keys.any((key) => _hasNonEmpty(params[key]));

  /// Non-reversible digest for [incoming] used for in-memory deduplication
  /// without retaining raw codes, tokens, hashes, or query strings.
  static String fingerprintFor(Uri incoming) => _fingerprintUri(incoming);

  static String _fingerprintUri(Uri incoming) {
    // Two independent 32-bit FNV-1a passes produce a compact non-reversible
    // key so raw codes/tokens are never retained in memory.
    final canonical =
        '${incoming.scheme.toLowerCase()}|${incoming.host.toLowerCase()}|'
        '${incoming.hasPort ? incoming.port : 0}|${incoming.path}|'
        '${incoming.query}|${incoming.fragment}';
    return '${_fnv1a32(canonical, 0x811c9dc5)}_'
        '${_fnv1a32(canonical, 0x050c5d1f)}';
  }

  static String _fnv1a32(String input, int offsetBasis) {
    var hash = offsetBasis & 0xffffffff;
    for (final unit in input.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return hash.toRadixString(16).padLeft(8, '0');
  }
}

/// Bounded in-memory deduplicator for processed callback digests.
/// Prevents duplicate handling from rebuilds or repeated URI events without
/// suppressing legitimate new callbacks or storing raw secrets.
class AuthCallbackDeduplicator {
  AuthCallbackDeduplicator({this.maxEntries = 16});

  final int maxEntries;
  final List<String> _seen = <String>[];

  bool hasSeen(String fingerprint) => _seen.contains(fingerprint);

  /// Marks [fingerprint] as processed and returns `true` if this is the first
  /// time it was seen.
  bool markProcessed(String fingerprint) {
    if (_seen.contains(fingerprint)) return false;
    _seen.add(fingerprint);
    if (_seen.length > maxEntries) {
      _seen.removeAt(0);
    }
    return true;
  }
}

/// Removes sensitive authentication callback parameters from [uri] while
/// preserving path, origin, unrelated query parameters, and Flutter hash
/// routes (`/#/...`). Returns `null` when nothing needs removal.
Uri? scrubAuthCallbackUri(Uri uri) {
  var changed = false;

  final remainingQuery = <String, List<String>>{};
  uri.queryParametersAll.forEach((key, values) {
    if (sensitiveAuthCallbackParameters.contains(key.toLowerCase())) {
      changed = true;
    } else {
      remainingQuery[key] = values;
    }
  });

  String? remainingFragment;
  final rawFragment = uri.fragment;
  if (rawFragment.isNotEmpty) {
    if (rawFragment.startsWith('/')) {
      // Preserve Flutter hash-based routes intact (e.g. `/#/login?tab=1`).
      remainingFragment = rawFragment;
    } else {
      try {
        final parsedFragment = Uri.splitQueryString(rawFragment);
        final kept = <String>[];
        parsedFragment.forEach((key, value) {
          if (sensitiveAuthCallbackParameters.contains(key.toLowerCase())) {
            changed = true;
          } else {
            kept.add(
              '${Uri.encodeQueryComponent(key)}=${Uri.encodeQueryComponent(value)}',
            );
          }
        });
        remainingFragment = kept.isEmpty ? null : kept.join('&');
      } on FormatException {
        final lower = rawFragment.toLowerCase();
        final looksSensitive = sensitiveAuthCallbackParameters.any(
          (key) => lower.contains('$key='),
        );
        if (looksSensitive) {
          changed = true;
          remainingFragment = null;
        } else {
          remainingFragment = rawFragment;
        }
      }
    }
  }

  if (!changed) return null;

  return Uri(
    scheme: uri.scheme,
    userInfo: uri.userInfo,
    host: uri.host,
    port: uri.hasPort ? uri.port : null,
    path: uri.path,
    queryParameters: remainingQuery.isEmpty ? null : remainingQuery,
    fragment: remainingFragment,
  );
}
