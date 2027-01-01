import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:fittrack/features/auth/domain/auth_callback.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/features/auth/domain/auth_repository.dart';
import 'package:fittrack/features/auth/domain/registration.dart';

void main() {
  test('restores an existing session and subscribes only once', () async {
    var listens = 0;
    var cancellations = 0;
    final events = StreamController<AuthSession>.broadcast(
      onListen: () => listens++,
      onCancel: () => cancellations++,
    );
    final repo = _Repo(
      events.stream,
      const AuthSession(AuthSessionStatus.authenticated, userId: 'user-a'),
    );
    final controller = AuthSessionController(repo);
    await Future.wait([controller.start(), controller.start()]);
    expect(controller.status, AuthSessionStatus.authenticated);
    expect(controller.userId, 'user-a');
    expect(listens, 1);
    await controller.start();
    expect(listens, 1);
    controller.dispose();
    await Future<void>.delayed(Duration.zero);
    expect(cancellations, 1);
    await events.close();
  });

  test('stream changes override restoration that completes later', () async {
    final restore = Completer<AuthSession>();
    final events = StreamController<AuthSession>.broadcast();
    final controller = AuthSessionController(
      _Repo(
        events.stream,
        const AuthSession(AuthSessionStatus.unauthenticated),
        restoration: restore.future,
      ),
    );
    final starting = controller.start();
    events.add(
      const AuthSession(AuthSessionStatus.authenticated, userId: 'user-a'),
    );
    await Future<void>.delayed(Duration.zero);
    restore.complete(const AuthSession(AuthSessionStatus.unauthenticated));
    await starting;
    expect(controller.status, AuthSessionStatus.authenticated);
    controller.dispose();
    await events.close();
  });

  test('late restoration cannot undo a newer sign-out event', () async {
    final restore = Completer<AuthSession>();
    final events = StreamController<AuthSession>.broadcast();
    final controller = AuthSessionController(
      _Repo(
        events.stream,
        const AuthSession(
          AuthSessionStatus.authenticated,
          userId: 'stale-user',
        ),
        restoration: restore.future,
      ),
    );
    final starting = controller.start();
    events.add(const AuthSession(AuthSessionStatus.unauthenticated));
    await Future<void>.delayed(Duration.zero);
    restore.complete(
      const AuthSession(AuthSessionStatus.authenticated, userId: 'stale-user'),
    );
    await starting;
    expect(controller.status, AuthSessionStatus.unauthenticated);
    expect(controller.userId, isNull);
    controller.dispose();
    await events.close();
  });

  test('auth stream errors enter unavailable while preserving authenticated identity', () async {
    final events = StreamController<AuthSession>.broadcast();
    final controller = AuthSessionController(
      _Repo(
        events.stream,
        const AuthSession(AuthSessionStatus.authenticated, userId: 'user-a'),
      ),
    );
    await controller.start();
    final initialGeneration = controller.generation;
    events.addError(StateError('sensitive SDK error'));
    await Future<void>.delayed(Duration.zero);
    expect(controller.status, AuthSessionStatus.unavailable);
    expect(controller.userId, 'user-a');
    expect(controller.generation, initialGeneration);

    // Repeated transient errors while unavailable must keep identity intact.
    events.addError(StateError('second transient failure'));
    await Future<void>.delayed(Duration.zero);
    expect(controller.status, AuthSessionStatus.unavailable);
    expect(controller.userId, 'user-a');
    expect(controller.generation, initialGeneration);

    // Explicit sign-out still clears identity and returns to unauthenticated.
    expect(await controller.signOut(), isA<AuthOperationSuccess>());
    expect(controller.status, AuthSessionStatus.unauthenticated);
    expect(controller.userId, isNull);
    controller.dispose();
    await events.close();
  });

  test(
    'auth stream errors while unauthenticated never fabricate a user identity',
    () async {
      final events = StreamController<AuthSession>.broadcast();
      final controller = AuthSessionController(
        _Repo(
          events.stream,
          const AuthSession(AuthSessionStatus.unauthenticated),
        ),
      );
      await controller.start();
      events.addError(StateError('temporary network failure'));
      await Future<void>.delayed(Duration.zero);
      expect(controller.status, AuthSessionStatus.unavailable);
      expect(controller.userId, isNull);
      controller.dispose();
      await events.close();
    },
  );

  test(
    'genuine unauthenticated event after unavailable clears preserved identity',
    () async {
      final events = StreamController<AuthSession>.broadcast();
      final controller = AuthSessionController(
        _Repo(
          events.stream,
          const AuthSession(AuthSessionStatus.authenticated, userId: 'user-a'),
        ),
      );
      await controller.start();
      events.addError(StateError('transient stream error'));
      await Future<void>.delayed(Duration.zero);
      expect(controller.status, AuthSessionStatus.unavailable);
      expect(controller.userId, 'user-a');

      events.add(const AuthSession(AuthSessionStatus.unauthenticated));
      await Future<void>.delayed(Duration.zero);
      expect(controller.status, AuthSessionStatus.unauthenticated);
      expect(controller.userId, isNull);
      controller.dispose();
      await events.close();
    },
  );

  test(
    'account replacement increments identity generation without status change',
    () async {
      final events = StreamController<AuthSession>.broadcast();
      final controller = AuthSessionController(
        _Repo(
          events.stream,
          const AuthSession(AuthSessionStatus.authenticated, userId: 'user-a'),
        ),
      );
      await controller.start();
      final initialGeneration = controller.generation;
      events.add(
        const AuthSession(AuthSessionStatus.authenticated, userId: 'user-b'),
      );
      await Future<void>.delayed(Duration.zero);
      expect(controller.status, AuthSessionStatus.authenticated);
      expect(controller.userId, 'user-b');
      expect(controller.generation, initialGeneration + 1);
      controller.dispose();
      await events.close();
    },
  );

  test(
    'same-user token refresh does not change identity generation or notify',
    () async {
      final events = StreamController<AuthSession>.broadcast();
      final controller = AuthSessionController(
        _Repo(
          events.stream,
          const AuthSession(AuthSessionStatus.authenticated, userId: 'user-a'),
        ),
      );
      await controller.start();
      var notifications = 0;
      final initialGeneration = controller.generation;
      controller.addListener(() => notifications++);
      events.add(
        const AuthSession(AuthSessionStatus.authenticated, userId: 'user-a'),
      );
      await Future<void>.delayed(Duration.zero);
      expect(controller.generation, initialGeneration);
      expect(notifications, 0);
      controller.dispose();
      await events.close();
    },
  );

  test(
    'sign-out pending is observable and failed sign-out retains session',
    () async {
      final events = StreamController<AuthSession>.broadcast();
      final pending = Completer<AuthOperationResult>();
      final repo = _Repo(
        events.stream,
        const AuthSession(AuthSessionStatus.authenticated, userId: 'user-a'),
      )..signOutResult = pending.future;
      final controller = AuthSessionController(repo);
      await controller.start();
      final operation = controller.signOut();
      expect(controller.signOutInProgress, isTrue);
      expect(controller.status, AuthSessionStatus.authenticated);
      pending.complete(
        const AuthOperationFailed(AuthFailure(AuthFailureKind.unexpected)),
      );
      await operation;
      expect(controller.signOutInProgress, isFalse);
      expect(controller.status, AuthSessionStatus.authenticated);
      expect(controller.userId, 'user-a');
      controller.dispose();
      await events.close();
    },
  );

  test(
    'signed-in password operation is rejected if identity changes in flight',
    () async {
      final events = StreamController<AuthSession>.broadcast();
      final completion = Completer<AuthOperationResult>();
      final repo = _Repo(
        events.stream,
        const AuthSession(AuthSessionStatus.authenticated, userId: 'user-a'),
      )..passwordChange = completion.future;
      final controller = AuthSessionController(repo);
      await controller.start();
      final pending = controller.changeSignedInPassword(
        currentPassword: 'Oldpass123',
        newPassword: 'Newpass456',
      );
      events.add(
        const AuthSession(AuthSessionStatus.authenticated, userId: 'user-b'),
      );
      await Future<void>.delayed(Duration.zero);
      completion.complete(const AuthOperationSuccess());

      final result = await pending;
      expect(
        (result as AuthOperationFailed).failure.kind,
        AuthFailureKind.accountChanged,
      );
      expect(controller.userId, 'user-b');
      controller.dispose();
      await events.close();
    },
  );

  test(
    'display-name result is rejected if identity changes in flight',
    () async {
      final events = StreamController<AuthSession>.broadcast();
      final completion = Completer<AuthOperationResult>();
      final repo = _Repo(
        events.stream,
        const AuthSession(AuthSessionStatus.authenticated, userId: 'user-a'),
      )..profileUpdate = completion.future;
      final controller = AuthSessionController(repo);
      await controller.start();

      final pending = controller.updateDisplayName('Updated name');
      events.add(
        const AuthSession(AuthSessionStatus.authenticated, userId: 'user-b'),
      );
      await Future<void>.delayed(Duration.zero);
      completion.complete(const AuthOperationSuccess());

      final result = await pending;
      expect(
        (result as AuthOperationFailed).failure.kind,
        AuthFailureKind.accountChanged,
      );
      expect(controller.userId, 'user-b');
      controller.dispose();
      await events.close();
    },
  );

  test('login and logout operations update centralized state', () async {
    final events = StreamController<AuthSession>.broadcast();
    final controller = AuthSessionController(
      _Repo(
        events.stream,
        const AuthSession(AuthSessionStatus.unauthenticated),
      ),
    );
    await controller.start();
    expect(
      await controller.signIn('person@example.com', 'password'),
      isA<AuthOperationSuccess>(),
    );
    expect(controller.status, AuthSessionStatus.authenticated);
    expect(await controller.signOut(), isA<AuthOperationSuccess>());
    expect(controller.status, AuthSessionStatus.unauthenticated);
    controller.dispose();
    await events.close();
  });

  test(
    'late sign-in result cannot override a newer signed-out event',
    () async {
      final events = StreamController<AuthSession>.broadcast();
      final completion = Completer<AuthOperationResult>();
      final repo = _Repo(
        events.stream,
        const AuthSession(AuthSessionStatus.unauthenticated),
      )..signInResult = completion.future;
      final controller = AuthSessionController(repo);
      await controller.start();

      final pending = controller.signIn('person@example.com', 'password');
      events.add(const AuthSession(AuthSessionStatus.unauthenticated));
      await Future<void>.delayed(Duration.zero);
      completion.complete(
        const AuthOperationSuccess(
          session: AuthSession(
            AuthSessionStatus.authenticated,
            userId: 'stale-user',
          ),
        ),
      );

      final result = await pending;
      final failure = (result as AuthOperationFailed).failure;
      expect(failure.kind, AuthFailureKind.accountChanged);
      expect(failure.userMessage, isNot(contains('password settings')));
      expect(controller.status, AuthSessionStatus.unauthenticated);
      expect(controller.userId, isNull);
      controller.dispose();
      await events.close();
    },
  );

  test(
    'recovery event gates password update and stale links are rejected',
    () async {
      final events = StreamController<AuthSession>.broadcast();
      final controller = AuthSessionController(
        _Repo(
          events.stream,
          const AuthSession(AuthSessionStatus.unauthenticated),
        ),
      );
      await controller.start();
      final invalid = await controller.updatePassword('Strongpass1');
      expect(
        (invalid as AuthOperationFailed).failure.kind,
        AuthFailureKind.recoverySessionUnavailable,
      );
      events.add(const AuthSession(AuthSessionStatus.recoveryUnavailable));
      await Future<void>.delayed(Duration.zero);
      expect(controller.status, AuthSessionStatus.recoveryUnavailable);
      controller.returnToLogin();
      expect(controller.status, AuthSessionStatus.unauthenticated);
      events.add(const AuthSession(AuthSessionStatus.passwordRecovery));
      await Future<void>.delayed(Duration.zero);
      expect(controller.status, AuthSessionStatus.passwordRecovery);
      expect(
        await controller.updatePassword('Strongpass1'),
        isA<AuthOperationSuccess>(),
      );
      expect(controller.status, AuthSessionStatus.authenticated);
      controller.dispose();
      await events.close();
    },
  );

  test(
    'repository Errors return safe failures and clear signOutInProgress',
    () async {
      final events = StreamController<AuthSession>.broadcast();
      final repo = _Repo(
        events.stream,
        const AuthSession(AuthSessionStatus.authenticated, userId: 'user-a'),
      )..throwOnOperations = true;
      final controller = AuthSessionController(repo);
      await controller.start();

      expect(
        ((await controller.signIn(
          'a@b.com',
          'pass',
        )) as AuthOperationFailed).failure.kind,
        AuthFailureKind.unexpected,
      );
      expect(
        ((await controller.signOut()) as AuthOperationFailed).failure.kind,
        AuthFailureKind.unexpected,
      );
      expect(controller.signOutInProgress, isFalse);
      expect(
        ((await controller.sendPasswordRecovery(
          'a@b.com',
          'com.fittrack.testing:/auth',
        )) as AuthOperationFailed).failure.kind,
        AuthFailureKind.unexpected,
      );
      expect(
        ((await controller.changeSignedInPassword(
          currentPassword: 'Oldpass123',
          newPassword: 'Newpass456',
        )) as AuthOperationFailed).failure.kind,
        AuthFailureKind.unexpected,
      );
      expect(
        ((await controller.getAccountProfile()) as AuthAccountFailed)
            .failure
            .kind,
        AuthFailureKind.accountUnavailable,
      );
      expect(
        ((await controller.updateDisplayName(
          'Alex',
        )) as AuthOperationFailed).failure.kind,
        AuthFailureKind.accountUnavailable,
      );

      events.add(
        const AuthSession(AuthSessionStatus.passwordRecovery, userId: 'user-a'),
      );
      await Future<void>.delayed(Duration.zero);
      expect(
        ((await controller.updatePassword(
          'Strongpass1',
        )) as AuthOperationFailed).failure.kind,
        AuthFailureKind.unexpected,
      );

      controller.dispose();
      await events.close();
    },
  );

  test('duplicate signOut calls invoke repository once and keep flag active until completion', () async {
    final events = StreamController<AuthSession>.broadcast();
    final pending = Completer<AuthOperationResult>();
    final repo = _Repo(
      events.stream,
      const AuthSession(AuthSessionStatus.authenticated, userId: 'user-a'),
    )..signOutResult = pending.future;
    final controller = AuthSessionController(repo);
    await controller.start();

    final first = controller.signOut();
    expect(controller.signOutInProgress, isTrue);
    final second = await controller.signOut();
    expect(repo.signOutCalls, 1);
    expect(second, isA<AuthOperationFailed>());
    expect(controller.signOutInProgress, isTrue);

    pending.complete(const AuthOperationSuccess());
    final firstResult = await first;
    expect(firstResult, isA<AuthOperationSuccess>());
    expect(controller.signOutInProgress, isFalse);
    expect(controller.status, AuthSessionStatus.unauthenticated);

    controller.dispose();
    await events.close();
  });

  test(
    'signOut after dispose completes without notifying disposed listeners',
    () async {
      final events = StreamController<AuthSession>.broadcast();
      final repo = _Repo(
        events.stream,
        const AuthSession(AuthSessionStatus.authenticated, userId: 'user-a'),
      );
      final controller = AuthSessionController(repo);
      await controller.start();
      controller.dispose();

      final result = await controller.signOut();
      expect(result, isA<AuthOperationSuccess>());
      expect(controller.signOutInProgress, isFalse);

      await events.close();
    },
  );

  test('stale recoverySessionUnavailable does not overwrite a newer same-user recovery event', () async {
    final events = StreamController<AuthSession>.broadcast();
    final pending = Completer<AuthOperationResult>();
    final repo = _Repo(
      events.stream,
      const AuthSession(AuthSessionStatus.passwordRecovery, userId: 'user-a'),
    )..updatePasswordResult = pending.future;
    final controller = AuthSessionController(repo);
    await controller.start();

    final updating = controller.updatePassword('Strongpass1');
    events.add(
      const AuthSession(AuthSessionStatus.passwordRecovery, userId: 'user-a'),
    );
    await Future<void>.delayed(Duration.zero);

    pending.complete(
      const AuthOperationFailed(
        AuthFailure(AuthFailureKind.recoverySessionUnavailable),
      ),
    );
    final result = await updating;
    expect(result, isA<AuthOperationFailed>());
    expect(controller.status, AuthSessionStatus.passwordRecovery);

    controller.dispose();
    await events.close();
  });

  test('recoverable callback stream error does not set unavailable or destroy session', () async {
    final events = StreamController<AuthSession>.broadcast();
    final cleaned = <Uri>[];
    final callbackUri = Uri.parse(
      'https://fittrack-test.example/auth/callback?code=stale',
    );
    final controller = AuthSessionController(
      _Repo(
        events.stream,
        const AuthSession(AuthSessionStatus.authenticated, userId: 'user-a'),
      ),
      initialCallbackFlow: AuthCallbackFlow.signup,
      initialCallbackUri: callbackUri,
      onCleanCallbackUri: (uri) {
        cleaned.add(uri);
        return true;
      },
    );
    await controller.start();
    expect(cleaned, [callbackUri]);

    events.addError(
      const AuthApiException(
        'PKCE code verifier missing',
        code: 'flow_state_not_found',
      ),
    );
    await Future<void>.delayed(Duration.zero);

    expect(controller.status, AuthSessionStatus.authenticated);
    expect(controller.userId, 'user-a');
    expect(
      controller.callbackNotice?.kind,
      AuthCallbackKind.callbackCrossDevice,
    );
    controller.dispose();
    await events.close();
  });

  test(
    'unauthenticated callback errors keep login usable and never authenticate',
    () async {
      final events = StreamController<AuthSession>.broadcast();
      final controller = AuthSessionController(
        _Repo(
          events.stream,
          const AuthSession(AuthSessionStatus.unauthenticated),
        ),
        initialCallbackFlow: AuthCallbackFlow.signup,
      );
      await controller.start();

      events.addError(
        const AuthApiException('Token expired', code: 'otp_expired'),
      );
      await Future<void>.delayed(Duration.zero);

      expect(controller.status, AuthSessionStatus.unauthenticated);
      expect(controller.userId, isNull);
      expect(
        controller.callbackNotice?.kind,
        AuthCallbackKind.emailVerificationExpired,
      );
      controller.clearCallbackNotice();
      expect(controller.callbackNotice, isNull);
      controller.dispose();
      await events.close();
    },
  );

  test('same-device signup confirmation requires authoritative authenticated state', () async {
    final events = StreamController<AuthSession>.broadcast();
    final callOrder = <String>[];
    final restore = Completer<AuthSession>();
    final callbackUri = Uri.parse(
      'https://fittrack-test.example/auth/callback?type=signup&code=ok',
    );
    final controller = AuthSessionController(
      _Repo(
        events.stream,
        const AuthSession(AuthSessionStatus.unauthenticated),
        restoration: restore.future.then((session) {
          callOrder.add('restore_done');
          return session;
        }),
      ),
      initialCallbackFlow: AuthCallbackFlow.signup,
      initialCallbackUri: callbackUri,
      onCleanCallbackUri: (_) {
        callOrder.add('clean_url');
        return true;
      },
    );

    final starting = controller.start();
    expect(controller.callbackNotice, isNull);
    expect(callOrder, isEmpty);

    restore.complete(const AuthSession(AuthSessionStatus.unauthenticated));
    await starting;
    expect(controller.callbackNotice, isNull);
    expect(callOrder, ['restore_done', 'clean_url']);

    events.add(
      const AuthSession(AuthSessionStatus.authenticated, userId: 'verified-1'),
    );
    await Future<void>.delayed(Duration.zero);
    expect(
      controller.callbackNotice?.kind,
      AuthCallbackKind.emailVerificationSucceeded,
    );
    expect(callOrder, ['restore_done', 'clean_url']);

    controller.dispose();
    await events.close();
  });

  test('recovery callback failure enters recoveryUnavailable and returnToLogin clears notice', () async {
    final events = StreamController<AuthSession>.broadcast();
    final controller = AuthSessionController(
      _Repo(
        events.stream,
        const AuthSession(AuthSessionStatus.unauthenticated),
      ),
      initialCallbackNotice: AuthCallbackNotice.fromKind(
        AuthCallbackKind.recoveryCrossDevice,
      ),
    );
    await controller.start();

    expect(controller.status, AuthSessionStatus.recoveryUnavailable);
    expect(
      controller.callbackNotice?.kind,
      AuthCallbackKind.recoveryCrossDevice,
    );

    controller.returnToLogin();
    expect(controller.status, AuthSessionStatus.unauthenticated);
    expect(controller.callbackNotice, isNull);

    controller.dispose();
    await events.close();
  });
}

class _Repo implements AuthRepository {
  _Repo(this.events, this.initial, {this.restoration});
  final Stream<AuthSession> events;
  final AuthSession initial;
  final Future<AuthSession>? restoration;
  bool throwOnOperations = false;
  int signOutCalls = 0;
  Future<AuthOperationResult>? signOutResult;
  Future<AuthOperationResult>? signInResult;
  Future<AuthOperationResult>? updatePasswordResult;
  Future<AuthOperationResult>? passwordChange;
  Future<AuthOperationResult>? profileUpdate;
  @override
  Stream<AuthSession> get authStateChanges => events;
  @override
  Future<AuthSession> restoreSession() => restoration ?? Future.value(initial);
  @override
  Future<AuthOperationResult> signInWithPassword(
    String email,
    String password,
  ) {
    if (throwOnOperations) throw StateError('sign-in crashed');
    return signInResult ??
        Future.value(
          const AuthOperationSuccess(
            session: AuthSession(
              AuthSessionStatus.authenticated,
              userId: 'user-a',
            ),
          ),
        );
  }

  @override
  Future<AuthOperationResult> signOut() {
    signOutCalls++;
    if (throwOnOperations) throw StateError('sign-out crashed');
    return signOutResult ?? Future.value(const AuthOperationSuccess());
  }

  @override
  Future<RegistrationResult> register(RegistrationRequest request) async =>
      const RegistrationSuccess(RegistrationStatus.emailConfirmationRequired);
  @override
  Future<AuthOperationResult> sendPasswordRecovery(
    String email,
    String redirectTo,
  ) async {
    if (throwOnOperations) throw StateError('recovery crashed');
    return const AuthOperationSuccess();
  }

  @override
  Future<AuthOperationResult> updatePassword(String password) async {
    if (throwOnOperations) throw StateError('updatePassword crashed');
    return updatePasswordResult ?? Future.value(const AuthOperationSuccess());
  }

  @override
  Future<AuthOperationResult> changeSignedInPassword({
    required String expectedUserId,
    required String currentPassword,
    required String newPassword,
  }) {
    if (throwOnOperations) throw StateError('changeSignedInPassword crashed');
    return passwordChange ?? Future.value(const AuthOperationSuccess());
  }

  @override
  Future<AuthAccountResult> getAccountProfile() async {
    if (throwOnOperations) throw StateError('getAccountProfile crashed');
    return const AuthAccountLoaded(
      AuthAccountProfile(email: null, fullName: null),
    );
  }

  @override
  Future<AuthOperationResult> updateDisplayName(String fullName) {
    if (throwOnOperations) throw StateError('updateDisplayName crashed');
    return profileUpdate ?? Future.value(const AuthOperationSuccess());
  }
}
