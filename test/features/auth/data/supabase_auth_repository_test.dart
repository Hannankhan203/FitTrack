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
      String? submittedRedirect;
      Map<String, dynamic>? submittedMetadata;
      final user = _testUser();
      final repository = SupabaseAuthRepository.withSignUp(({
        required email,
        required password,
        data,
        emailRedirectTo,
      }) async {
        submittedEmail = email;
        submittedPassword = password;
        submittedMetadata = data;
        submittedRedirect = emailRedirectTo;
        return AuthResponse(user: user);
      });
      const request = RegistrationRequest(
        fullName: '  Alex Morgan  ',
        email: '  alex@example.com  ',
        password: 'strongpass1',
        emailRedirectTo: 'https://fittrack-test.example/auth/callback',
      );

      final result = await repository.register(request);

      expect(submittedEmail, 'alex@example.com');
      expect(submittedPassword, 'strongpass1');
      expect(submittedRedirect, 'https://fittrack-test.example/auth/callback');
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
        ({required email, required password, data, emailRedirectTo}) async =>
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
    'fails closed unless signup receives an explicit valid redirect',
    () async {
      final submittedRedirects = <String?>[];
      final repository = SupabaseAuthRepository.withSignUp(
        ({required email, required password, data, emailRedirectTo}) async {
          submittedRedirects.add(emailRedirectTo);
          return AuthResponse();
        },
        isWeb: false,
        isReleaseMode: false,
      );
      const configured = RegistrationRequest(
        fullName: 'Alex Morgan',
        email: 'alex@example.com',
        password: 'strongpass1',
        emailRedirectTo: '  com.example.fittrack://auth-callback  ',
      );
      const missing = RegistrationRequest(
        fullName: 'Alex Morgan',
        email: 'alex@example.com',
        password: 'strongpass1',
      );
      const invalid = RegistrationRequest(
        fullName: 'Alex Morgan',
        email: 'alex@example.com',
        password: 'strongpass1',
        emailRedirectTo: 'javascript://callback.invalid',
      );
      const unknownScheme = RegistrationRequest(
        fullName: 'Alex Morgan',
        email: 'alex@example.com',
        password: 'strongpass1',
        emailRedirectTo: 'test-app://callback/confirm',
      );

      expect(await repository.register(configured), isA<RegistrationSuccess>());
      for (final rejected in [missing, invalid, unknownScheme]) {
        final result = await repository.register(rejected);
        expect(result, isA<RegistrationFailed>());
        expect(
          (result as RegistrationFailed).failure.kind,
          RegistrationFailureKind.signupRedirectUnavailable,
        );
      }

      expect(submittedRedirects, ['com.example.fittrack://auth-callback']);

      final webRepository = SupabaseAuthRepository.withSignUp(
        ({required email, required password, data, emailRedirectTo}) async {
          submittedRedirects.add(emailRedirectTo);
          return AuthResponse();
        },
        isWeb: true,
        isReleaseMode: false,
      );
      final webCustomSchemeResult = await webRepository.register(configured);
      expect(webCustomSchemeResult, isA<RegistrationFailed>());
      expect(
        (webCustomSchemeResult as RegistrationFailed).failure.kind,
        RegistrationFailureKind.signupRedirectUnavailable,
      );
      expect(submittedRedirects, ['com.example.fittrack://auth-callback']);
    },
  );

  test(
    'maps an already-registered response without revealing the email',
    () async {
      final repository = SupabaseAuthRepository.withSignUp(({
        required email,
        required password,
        data,
        emailRedirectTo,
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
      ({required email, required password, data, emailRedirectTo}) async =>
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
      ({required email, required password, data, emailRedirectTo}) async =>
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
        signUp: ({
          required email,
          required password,
          data,
          emailRedirectTo,
        }) async => AuthResponse(),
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
        signUp: ({
          required email,
          required password,
          data,
          emailRedirectTo,
        }) async => AuthResponse(),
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

  test(
    'maps unconfirmed email separately with non-enumerating guidance',
    () async {
      final repository = SupabaseAuthRepository.withOperations(
        signUp: ({
          required email,
          required password,
          data,
          emailRedirectTo,
        }) async => AuthResponse(),
        signIn: ({required email, required password}) async =>
            throw const AuthApiException(
              'Email alex@example.com is not confirmed',
              code: 'email_not_confirmed',
            ),
        signOut: () async {},
        restore: () async => AuthSessionStatus.unauthenticated,
        authChanges: const Stream.empty(),
      );

      final result = await repository.signInWithPassword(
        'alex@example.com',
        'password',
      );

      expect(result, isA<AuthOperationFailed>());
      final failure = (result as AuthOperationFailed).failure;
      expect(failure.kind, AuthFailureKind.emailNotConfirmed);
      expect(failure.userMessage, contains('check your email'));
      expect(failure.userMessage, isNot(contains('alex@example.com')));
      expect(failure.userMessage, isNot(contains('not confirmed')));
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
      signUp: ({
        required email,
        required password,
        data,
        emailRedirectTo,
      }) async => AuthResponse(),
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
        'com.example.fittrack://auth-callback',
      ),
      isA<AuthOperationSuccess>(),
    );
    expect(recoveryEmail, 'taylor@example.com');
    expect(redirect, 'com.example.fittrack://auth-callback');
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
    'profile metadata update rejects a completion after account switch',
    () async {
      final events = StreamController<AuthSessionStatus>.broadcast();
      final completion = Completer<void>();
      var currentUser = _testUser();
      final repository = SupabaseAuthRepository.withOperations(
        signUp: ({
          required email,
          required password,
          data,
          emailRedirectTo,
        }) async => AuthResponse(),
        signIn: ({required email, required password}) async => AuthResponse(),
        signOut: () async {},
        restore: () async => AuthSessionStatus.authenticated,
        authChanges: events.stream,
        readUser: () => currentUser,
        metadataUpdate: (_) => completion.future,
      );
      final subscription = repository.authStateChanges.listen((_) {});

      final pending = repository.updateDisplayName('Updated name');
      currentUser = User(
        id: 'user-b',
        appMetadata: const {},
        userMetadata: const {},
        aud: 'authenticated',
        createdAt: '2026-12-07T00:00:00Z',
        email: 'other@example.invalid',
      );
      events.add(AuthSessionStatus.authenticated);
      await Future<void>.delayed(Duration.zero);
      completion.complete();

      final result = await pending;
      expect(result, isA<AuthOperationFailed>());
      expect(
        (result as AuthOperationFailed).failure.kind,
        AuthFailureKind.accountChanged,
      );

      await subscription.cancel();
      await events.close();
    },
  );

  test(
    'signed-in password change verifies the same identity before updating',
    () async {
      const user = User(
        id: 'user-id',
        appMetadata: {},
        userMetadata: {},
        aud: 'authenticated',
        createdAt: '2026-12-07T00:00:00Z',
        email: 'alex@example.com',
      );
      final session = Session(
        accessToken: 'opaque',
        tokenType: 'bearer',
        user: user,
      );
      User? activeUser = user;
      String? checkedEmail, checkedPassword, updatedPassword, checkedCurrent;
      var updateCalls = 0;
      final repository = SupabaseAuthRepository.withOperations(
        signUp: ({
          required email,
          required password,
          data,
          emailRedirectTo,
        }) async => AuthResponse(),
        signIn: ({required email, required password}) async {
          checkedEmail = email;
          checkedPassword = password;
          return AuthResponse(user: user, session: session);
        },
        signOut: () async {},
        restore: () async => AuthSessionStatus.authenticated,
        authChanges: const Stream.empty(),
        readUser: () => activeUser,
        signedInPasswordUpdate:
            ({
              required currentPassword,
              required newPassword,
              required expectedUserId,
            }) async {
              updateCalls++;
              checkedCurrent = currentPassword;
              updatedPassword = newPassword;
            },
      );

      final result = await repository.changeSignedInPassword(
        expectedUserId: 'user-id',
        currentPassword: 'Oldpass123',
        newPassword: 'Newpass456',
      );

      expect(result, isA<AuthOperationSuccess>());
      expect(checkedEmail, 'alex@example.com');
      expect(checkedPassword, 'Oldpass123');
      expect(checkedCurrent, 'Oldpass123');
      expect(updatedPassword, 'Newpass456');
      expect(updateCalls, 1);
    },
  );

  test(
    'wrong current password and changed identity never update password',
    () async {
      const user = User(
        id: 'user-id',
        appMetadata: {},
        userMetadata: {},
        aud: 'authenticated',
        createdAt: '2026-12-07T00:00:00Z',
        email: 'alex@example.com',
      );
      var updateCalls = 0;
      var activeUser = user;
      final invalid = SupabaseAuthRepository.withOperations(
        signUp: ({
          required email,
          required password,
          data,
          emailRedirectTo,
        }) async => AuthResponse(),
        signIn: ({required email, required password}) async =>
            throw const AuthApiException(
              'private auth response',
              code: 'invalid_credentials',
            ),
        signOut: () async {},
        restore: () async => AuthSessionStatus.authenticated,
        authChanges: const Stream.empty(),
        readUser: () => activeUser,
        signedInPasswordUpdate:
            ({
              required currentPassword,
              required newPassword,
              required expectedUserId,
            }) async {
              updateCalls++;
            },
      );
      final wrongPassword = await invalid.changeSignedInPassword(
        expectedUserId: 'user-id',
        currentPassword: 'wrong',
        newPassword: 'Newpass456',
      );
      expect(
        (wrongPassword as AuthOperationFailed).failure.kind,
        AuthFailureKind.invalidCurrentPassword,
      );
      expect(updateCalls, 0);

      const replacement = User(
        id: 'other-user',
        appMetadata: {},
        userMetadata: {},
        aud: 'authenticated',
        createdAt: '2026-12-07T00:00:00Z',
        email: 'other@example.com',
      );
      final replacementSession = Session(
        accessToken: 'opaque',
        tokenType: 'bearer',
        user: replacement,
      );
      final switched = SupabaseAuthRepository.withOperations(
        signUp: ({
          required email,
          required password,
          data,
          emailRedirectTo,
        }) async => AuthResponse(),
        signIn: ({required email, required password}) async {
          activeUser = replacement;
          return AuthResponse(user: replacement, session: replacementSession);
        },
        signOut: () async {},
        restore: () async => AuthSessionStatus.authenticated,
        authChanges: const Stream.empty(),
        readUser: () => activeUser,
        signedInPasswordUpdate:
            ({
              required currentPassword,
              required newPassword,
              required expectedUserId,
            }) async {
              updateCalls++;
            },
      );
      final changedAccount = await switched.changeSignedInPassword(
        expectedUserId: 'user-id',
        currentPassword: 'Oldpass123',
        newPassword: 'Newpass456',
      );
      expect(
        (changedAccount as AuthOperationFailed).failure.kind,
        AuthFailureKind.accountChanged,
      );
      expect(updateCalls, 0);
    },
  );

  test(
    'identity change during reauthentication aborts even if identity returns',
    () async {
      const user = User(
        id: 'user-id',
        appMetadata: {},
        userMetadata: {},
        aud: 'authenticated',
        createdAt: '2026-12-07T00:00:00Z',
        email: 'alex@example.com',
      );
      const other = User(
        id: 'other-user',
        appMetadata: {},
        userMetadata: {},
        aud: 'authenticated',
        createdAt: '2026-12-07T00:00:00Z',
        email: 'other@example.com',
      );
      final session = Session(
        accessToken: 'opaque',
        tokenType: 'bearer',
        user: user,
      );
      final reauthentication = Completer<AuthResponse>();
      final events = StreamController<AuthSessionStatus>.broadcast();
      User? activeUser = user;
      var updateCalls = 0;
      final repository = SupabaseAuthRepository.withOperations(
        signUp: ({
          required email,
          required password,
          data,
          emailRedirectTo,
        }) async => AuthResponse(),
        signIn: ({required email, required password}) =>
            reauthentication.future,
        signOut: () async {},
        restore: () async => AuthSessionStatus.authenticated,
        authChanges: events.stream,
        readUser: () => activeUser,
        signedInPasswordUpdate:
            ({
              required currentPassword,
              required newPassword,
              required expectedUserId,
            }) async {
              updateCalls++;
            },
      );
      final subscription = repository.authStateChanges.listen((_) {});
      final pending = repository.changeSignedInPassword(
        expectedUserId: 'user-id',
        currentPassword: 'Oldpass123',
        newPassword: 'Newpass456',
      );
      activeUser = other;
      events.add(AuthSessionStatus.authenticated);
      await Future<void>.delayed(Duration.zero);
      activeUser = user;
      events.add(AuthSessionStatus.authenticated);
      await Future<void>.delayed(Duration.zero);
      reauthentication.complete(AuthResponse(user: user, session: session));

      final result = await pending;
      expect(
        (result as AuthOperationFailed).failure.kind,
        AuthFailureKind.accountChanged,
      );
      expect(updateCalls, 0);
      await subscription.cancel();
      await events.close();
    },
  );

  test(
    'recovery failures are safe and missing redirect prevents an operation',
    () async {
      final limited = SupabaseAuthRepository.withOperations(
        signUp: ({
          required email,
          required password,
          data,
          emailRedirectTo,
        }) async => AuthResponse(),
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
        signUp: ({
          required email,
          required password,
          data,
          emailRedirectTo,
        }) async => AuthResponse(),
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
        'com.example.fittrack://auth-callback',
      );
      expect(
        (offlineResult as AuthOperationFailed).failure.kind,
        AuthFailureKind.connectionUnavailable,
      );

      final webRecovery = SupabaseAuthRepository.withOperations(
        signUp: ({
          required email,
          required password,
          data,
          emailRedirectTo,
        }) async => AuthResponse(),
        signIn: ({required email, required password}) async => AuthResponse(),
        signOut: () async {},
        restore: () async => AuthSessionStatus.unauthenticated,
        authChanges: const Stream.empty(),
        recoveryRequest: (email, {required redirectTo}) async =>
            throw StateError('must not be called on Web with custom scheme'),
        isWeb: true,
        isReleaseMode: false,
      );
      final webCustomScheme = await webRecovery.sendPasswordRecovery(
        'person@example.com',
        'com.example.fittrack://auth-callback',
      );
      expect(
        (webCustomScheme as AuthOperationFailed).failure.kind,
        AuthFailureKind.recoveryRedirectUnavailable,
      );
    },
  );

  test(
    'non-Exception Errors are converted to sanitized typed auth failures',
    () async {
      final events = StreamController<AuthSessionStatus>.broadcast();
      const user = User(
        id: 'user-id',
        appMetadata: {},
        userMetadata: {},
        aud: 'authenticated',
        createdAt: '2026-12-07T00:00:00Z',
        email: 'alex@example.com',
      );
      final repository = SupabaseAuthRepository.withOperations(
        signUp: ({
          required email,
          required password,
          data,
          emailRedirectTo,
        }) async => throw StateError('private signUp error'),
        signIn: ({required email, required password}) async =>
            throw StateError('private signIn error'),
        signOut: () async => throw StateError('private signOut error'),
        restore: () async => AuthSessionStatus.authenticated,
        authChanges: events.stream,
        recoveryRequest: (email, {required redirectTo}) async =>
            throw StateError('private recovery error'),
        passwordUpdate: (password) async =>
            throw StateError('private update error'),
        readUser: () => user,
        metadataUpdate: (data) async =>
            throw StateError('private metadata error'),
        signedInPasswordUpdate: ({
          required currentPassword,
          required newPassword,
          required expectedUserId,
        }) async => throw StateError('private password change error'),
      );
      final subscription = repository.authStateChanges.listen((_) {});

      final reg = await repository.register(_testRequest());
      expect(
        (reg as RegistrationFailed).failure.kind,
        RegistrationFailureKind.unexpected,
      );
      expect(
        ((await repository.signInWithPassword(
          'a@b.com',
          'pass',
        )) as AuthOperationFailed).failure.kind,
        AuthFailureKind.unexpected,
      );
      expect(
        ((await repository.signOut()) as AuthOperationFailed).failure.kind,
        AuthFailureKind.unexpected,
      );
      expect(
        ((await repository.sendPasswordRecovery(
          'a@b.com',
          'com.example.fittrack://auth-callback',
        )) as AuthOperationFailed).failure.kind,
        AuthFailureKind.unexpected,
      );

      events.add(AuthSessionStatus.passwordRecovery);
      await Future<void>.delayed(Duration.zero);
      expect(
        ((await repository.updatePassword(
          'Strongpass1',
        )) as AuthOperationFailed).failure.kind,
        AuthFailureKind.unexpected,
      );
      expect(
        ((await repository.updateDisplayName(
          'Alex',
        )) as AuthOperationFailed).failure.kind,
        AuthFailureKind.accountUnavailable,
      );

      await subscription.cancel();
      await events.close();
    },
  );
}

RegistrationRequest _testRequest() => const RegistrationRequest(
  fullName: 'Alex Morgan',
  email: 'alex@example.com',
  password: 'strongpass1',
  emailRedirectTo: 'https://fittrack-test.example/auth/callback',
);

User _testUser() => const User(
  id: 'user-id',
  appMetadata: {},
  userMetadata: {},
  aud: 'authenticated',
  createdAt: '2026-12-07T00:00:00Z',
);
