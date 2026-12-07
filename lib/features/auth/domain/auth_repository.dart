import 'registration.dart';
import 'auth_session.dart';

/// Authentication operations required by application features.
abstract interface class AuthRepository {
  Future<RegistrationResult> register(RegistrationRequest request);
  Future<AuthSessionStatus> restoreSession();
  Stream<AuthSessionStatus> get authStateChanges;
  Future<AuthOperationResult> signInWithPassword(String email, String password);
  Future<AuthOperationResult> signOut();
}
