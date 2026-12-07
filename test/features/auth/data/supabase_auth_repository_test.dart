import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:fittrack/features/auth/data/supabase_auth_repository.dart';
import 'package:fittrack/features/auth/domain/registration.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';

void main() {
  test(
    'sends normalized email and full name metadata through Supabase Auth',
    () async {
      String? submittedEmail;
      String? submittedPassword;
      Map<String, dynamic>? submittedMetadata;
      final user = _testUser();
      final repository = SupabaseAuthRepository.withSignUp(({
        required email,
        required password,
        data,
      }) async {
        submittedEmail = email;
        submittedPassword = password;
        submittedMetadata = data;
        return AuthResponse(user: user);
      });
      const request = RegistrationRequest(
        fullName: '  Alex Morgan  ',
        email: '  alex@example.com  ',
        password: 'strongpass1',
      );

      final result = await repository.register(request);

      expect(submittedEmail, 'alex@example.com');
      expect(submittedPassword, 'strongpass1');
      expect(submittedMetadata, {'full_name': 'Alex Morgan'});
      expect(result, isA<RegistrationSuccess>());
      expect(
        (result as RegistrationSuccess).status,
        RegistrationStatus.emailConfirmationRequired,
      );
      expect(request.toString(), isNot(contains(request.password)));
    },
  );

  test(
    'returns an active-session outcome when Supabase creates a session',
    () async {
      final user = _testUser();
      final session = Session(
        accessToken: 'test_access_token',
        tokenType: 'bearer',
        user: user,
      );
      final repository = SupabaseAuthRepository.withSignUp(
        ({required email, required password, data}) async =>
            AuthResponse(session: session),
      );

      final result = await repository.register(_testRequest());

      expect(result, isA<RegistrationSuccess>());
      expect(
        (result as RegistrationSuccess).status,
        RegistrationStatus.accountCreatedAndSignedIn,
      );
    },
  );

  test(
    'maps an already-registered response without revealing the email',
    () async {
      final repository = SupabaseAuthRepository.withSignUp(({
        required email,
        required password,
        data,
      }) async {
        throw const AuthApiException(
          'User already registered: alex@example.com',
          code: 'email_exists',
        );
      });

      final result = await repository.register(_testRequest());

      expect(result, isA<RegistrationFailed>());
      final failure = (result as RegistrationFailed).failure;
      expect(failure.kind, RegistrationFailureKind.registrationRejected);
      expect(failure.userMessage, isNot(contains('alex@example.com')));
      expect(failure.userMessage, isNot(contains('already registered')));
    },
  );

  test('maps network and rate-limit errors to safe typed failures', () async {
    final rateLimited = SupabaseAuthRepository.withSignUp(
      ({required email, required password, data}) async =>
          throw const AuthApiException(
            'private provider response',
            code: 'over_email_send_rate_limit',
          ),
    );

    final result = await rateLimited.register(_testRequest());

    expect(result, isA<RegistrationFailed>());
    expect(
      (result as RegistrationFailed).failure.kind,
      RegistrationFailureKind.rateLimited,
    );

    final unavailable = SupabaseAuthRepository.withSignUp(
      ({required email, required password, data}) async =>
          throw AuthRetryableFetchException(message: 'private network detail'),
    );
    final networkResult = await unavailable.register(_testRequest());

    expect(networkResult, isA<RegistrationFailed>());
    expect(
      (networkResult as RegistrationFailed).failure.kind,
      RegistrationFailureKind.connectionUnavailable,
    );
  });

  test(
    'normalizes sign-in email and maps invalid credentials safely',
    () async {
      String? submittedEmail;
      final user = _testUser();
      final session = Session(
        accessToken: 'test_access_token',
        tokenType: 'bearer',
        user: user,
      );
      final success = SupabaseAuthRepository.withOperations(
        signUp: ({required email, required password, data}) async =>
            AuthResponse(),
        signIn: ({required email, required password}) async {
          submittedEmail = email;
          return AuthResponse(session: session, user: user);
        },
        signOut: () async {},
        restore: () async => AuthSessionStatus.unauthenticated,
        authChanges: const Stream.empty(),
      );
      expect(
        await success.signInWithPassword('  alex@example.com ', 'secret'),
        isA<AuthOperationSuccess>(),
      );
      expect(submittedEmail, 'alex@example.com');

      final invalid = SupabaseAuthRepository.withOperations(
        signUp: ({required email, required password, data}) async =>
            AuthResponse(),
        signIn: ({required email, required password}) async =>
            throw const AuthApiException(
              'private provider detail alex@example.com',
              code: 'invalid_credentials',
            ),
        signOut: () async {},
        restore: () async => AuthSessionStatus.unauthenticated,
        authChanges: const Stream.empty(),
      );
      final result = await invalid.signInWithPassword(
        'alex@example.com',
        'secret',
      );
      expect(result, isA<AuthOperationFailed>());
      expect(
        (result as AuthOperationFailed).failure.kind,
        AuthFailureKind.invalidCredentials,
      );
      expect(result.toString(), isNot(contains('private provider detail')));
    },
  );

  test('requires a recovery session for password updates and saves account metadata', () async {
    final events = StreamController<AuthSessionStatus>.broadcast();
    String? recoveryEmail, redirect, newPassword;
    Map<String, dynamic>? changedMetadata;
    const user = User(
      id: 'profile-id',
      appMetadata: {},
      userMetadata: {'full_name': 'Taylor Reed'},
      aud: 'authenticated',
      createdAt: '2026-12-07T00:00:00Z',
      email: 'taylor@example.com',
    );
    final repository = SupabaseAuthRepository.withOperations(
      signUp: ({required email, required password, data}) async =>
          AuthResponse(),
      signIn: ({required email, required password}) async => AuthResponse(),
      signOut: () async {},
      restore: () async => AuthSessionStatus.authenticated,
      authChanges: events.stream,
      recoveryRequest: (email, {required redirectTo}) async {
        recoveryEmail = email;
        redirect = redirectTo;
      },
      passwordUpdate: (password) async {
        newPassword = password;
      },
      readUser: () => user,
      metadataUpdate: (data) async {
        changedMetadata = data;
      },
    );
    final subscription = repository.authStateChanges.listen((_) {});
    final missingSession = await repository.updatePassword('Strongpass1');
    expect(missingSession, isA<AuthOperationFailed>());
    events.add(AuthSessionStatus.passwordRecovery);
    await Future<void>.delayed(Duration.zero);
    expect(
      await repository.sendPasswordRecovery(
        '  taylor@example.com ',
        'com.fittrack.testing://callback/reset',
      ),
      isA<AuthOperationSuccess>(),
    );
    expect(recoveryEmail, 'taylor@example.com');
    expect(redirect, 'com.fittrack.testing://callback/reset');
    expect(
      await repository.updatePassword('Strongpass1'),
      isA<AuthOperationSuccess>(),
    );
    expect(newPassword, 'Strongpass1');
    final profile = await repository.getAccountProfile();
    expect(profile, isA<AuthAccountLoaded>());
    expect((profile as AuthAccountLoaded).profile.email, 'taylor@example.com');
    expect(profile.profile.fullName, 'Taylor Reed');
    expect(
      await repository.updateDisplayName('  Taylor R. '),
      isA<AuthOperationSuccess>(),
    );
    expect(changedMetadata, {'full_name': 'Taylor R.'});
    await subscription.cancel();
    await events.close();
  });

  test(
    'recovery failures are safe and missing redirect prevents an operation',
    () async {
      final limited = SupabaseAuthRepository.withOperations(
        signUp: ({required email, required password, data}) async =>
            AuthResponse(),
        signIn: ({required email, required password}) async => AuthResponse(),
        signOut: () async {},
        restore: () async => AuthSessionStatus.unauthenticated,
        authChanges: const Stream.empty(),
        recoveryRequest: (email, {required redirectTo}) async =>
            throw const AuthApiException(
              'private email details',
              code: 'over_email_send_rate_limit',
            ),
      );
      final result = await limited.sendPasswordRecovery(
        'person@example.com',
        'https://test.invalid/callback',
      );
      expect(result, isA<AuthOperationFailed>());
      expect(
        (result as AuthOperationFailed).failure.kind,
        AuthFailureKind.rateLimited,
      );
      expect(result.toString(), isNot(contains('person@example.com')));
      final noRedirect = await limited.sendPasswordRecovery(
        'person@example.com',
        '',
      );
      expect(
        (noRedirect as AuthOperationFailed).failure.kind,
        AuthFailureKind.recoveryRedirectUnavailable,
      );
      final malformedRedirect = await limited.sendPasswordRecovery(
        'person@example.com',
        'javascript://callback.invalid/reset',
      );
      expect(
        (malformedRedirect as AuthOperationFailed).failure.kind,
        AuthFailureKind.recoveryRedirectUnavailable,
      );
      final offline = SupabaseAuthRepository.withOperations(
        signUp: ({required email, required password, data}) async =>
            AuthResponse(),
        signIn: ({required email, required password}) async => AuthResponse(),
        signOut: () async {},
        restore: () async => AuthSessionStatus.unauthenticated,
        authChanges: const Stream.empty(),
        recoveryRequest: (email, {required redirectTo}) async =>
            throw AuthRetryableFetchException(
              message: 'private network detail',
            ),
      );
      final offlineResult = await offline.sendPasswordRecovery(
        'person@example.com',
        'test-app://callback/reset',
      );
      expect(
        (offlineResult as AuthOperationFailed).failure.kind,
        AuthFailureKind.connectionUnavailable,
      );
    },
  );
}

RegistrationRequest _testRequest() => const RegistrationRequest(
  fullName: 'Alex Morgan',
  email: 'alex@example.com',
  password: 'strongpass1',
);

User _testUser() => const User(
  id: 'user-id',
  appMetadata: {},
  userMetadata: {},
  aud: 'authenticated',
  createdAt: '2026-12-07T00:00:00Z',
);
