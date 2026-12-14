/// App-owned authentication state, independent of Supabase SDK types.
enum AuthSessionStatus {
  initializing,
  authenticated,
  unauthenticated,
  unavailable,
  passwordRecovery,
  recoveryUnavailable,
}

/// Identity-bearing app session. Generation changes only when the user ID
/// changes, so token refreshes do not reset account-scoped navigation.
class AuthSession {
  const AuthSession(this.status, {this.userId, this.generation = 0});
  final AuthSessionStatus status;
  final String? userId;
  final int generation;

  AuthSession withGeneration(int value) =>
      AuthSession(status, userId: userId, generation: value);
}

enum AuthFailureKind {
  invalidCredentials,
  emailNotConfirmed,
  connectionUnavailable,
  rateLimited,
  unexpected,
  recoveryRedirectUnavailable,
  recoverySessionUnavailable,
  accountUnavailable,
  weakPassword,
  invalidCurrentPassword,
  accountChanged,
  passwordUnchanged,
}

class AuthFailure {
  const AuthFailure(this.kind);
  final AuthFailureKind kind;
  String get userMessage => switch (kind) {
    AuthFailureKind.invalidCredentials =>
      'Email or password is incorrect. Check your details and try again.',
    AuthFailureKind.emailNotConfirmed => 'If you recently registered, check your email for a verification link. Otherwise, check your sign-in details and try again.',
    AuthFailureKind.connectionUnavailable => 'We could not reach the authentication service. Check your connection and try again.',
    AuthFailureKind.rateLimited =>
      'Too many attempts were made. Please wait a little and try again.',
    AuthFailureKind.unexpected => 'Something went wrong. Please try again.',
    AuthFailureKind.recoveryRedirectUnavailable => 'Password recovery is not configured yet. Please contact support or try again later.',
    AuthFailureKind.recoverySessionUnavailable => 'This password reset link is invalid or has expired. Request a new link and try again.',
    AuthFailureKind.accountUnavailable =>
      'We could not load or update your account right now. Please try again.',
    AuthFailureKind.weakPassword => 'Choose a stronger password and try again.',
    AuthFailureKind.invalidCurrentPassword =>
      'The current password is incorrect. Check it and try again.',
    AuthFailureKind.accountChanged => 'Your signed-in account changed. Review the current screen and try again.',
    AuthFailureKind.passwordUnchanged =>
      'Choose a new password that differs from your current password.',
  };
}

sealed class AuthOperationResult {
  const AuthOperationResult();
}

class AuthOperationSuccess extends AuthOperationResult {
  const AuthOperationSuccess({this.session});
  final AuthSession? session;
}

class AuthOperationFailed extends AuthOperationResult {
  const AuthOperationFailed(this.failure);
  final AuthFailure failure;
}

class AuthAccountProfile {
  const AuthAccountProfile({required this.email, required this.fullName});
  final String? email;
  final String? fullName;
}

sealed class AuthAccountResult {
  const AuthAccountResult();
}

class AuthAccountLoaded extends AuthAccountResult {
  const AuthAccountLoaded(this.profile);
  final AuthAccountProfile profile;
}

class AuthAccountFailed extends AuthAccountResult {
  const AuthAccountFailed(this.failure);
  final AuthFailure failure;
}
