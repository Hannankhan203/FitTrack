import 'registration.dart';

/// Authentication operations required by application features.
abstract interface class AuthRepository {
  Future<RegistrationResult> register(RegistrationRequest request);
}
