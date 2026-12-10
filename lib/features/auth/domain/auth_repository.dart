import 'registration.dart';
import 'auth_session.dart';

/// Authentication operations required by application features.
abstract interface class AuthRepository {
  Future<RegistrationResult> register(RegistrationRequest request);
  Future<AuthSession> restoreSession();
  Stream<AuthSession> get authStateChanges;
  Future<AuthOperationResult> signInWithPassword(String email, String password);
  Future<AuthOperationResult> signOut();
  Future<AuthOperationResult> sendPasswordRecovery(
    String email,
    String redirectTo,
  );
  Future<AuthOperationResult> updatePassword(String password);
  Future<AuthOperationResult> changeSignedInPassword({
    required String expectedUserId,
    required String currentPassword,
    required String newPassword,
  });
  Future<AuthAccountResult> getAccountProfile();
  Future<AuthOperationResult> updateDisplayName(String fullName);
}
