import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/features/auth/domain/auth_repository.dart';
import 'package:fittrack/features/auth/domain/registration.dart';

void main() {
  test('restores an existing session and subscribes only once', () async {
    var listens = 0;
    final events = StreamController<AuthSessionStatus>.broadcast(
      onListen: () => listens++,
    );
    final repo = _Repo(events.stream, AuthSessionStatus.authenticated);
    final controller = AuthSessionController(repo);
    await Future.wait([controller.start(), controller.start()]);
    expect(controller.status, AuthSessionStatus.authenticated);
    expect(listens, 1);
    await controller.start();
    expect(listens, 1);
    await controller.disposeAndClose(events);
  });

  test('stream changes override restoration that completes later', () async {
    final restore = Completer<AuthSessionStatus>();
    final events = StreamController<AuthSessionStatus>.broadcast();
    final controller = AuthSessionController(
      _Repo(
        events.stream,
        AuthSessionStatus.unauthenticated,
        restoration: restore.future,
      ),
    );
    final starting = controller.start();
    events.add(AuthSessionStatus.authenticated);
    await Future<void>.delayed(Duration.zero);
    restore.complete(AuthSessionStatus.unauthenticated);
    await starting;
    expect(controller.status, AuthSessionStatus.authenticated);
    controller.dispose();
    await events.close();
  });

  test('login and logout operations update centralized state', () async {
    final events = StreamController<AuthSessionStatus>.broadcast();
    final controller = AuthSessionController(
      _Repo(events.stream, AuthSessionStatus.unauthenticated),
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
    'recovery event gates password update and stale links are rejected',
    () async {
      final events = StreamController<AuthSessionStatus>.broadcast();
      final controller = AuthSessionController(
        _Repo(events.stream, AuthSessionStatus.unauthenticated),
      );
      await controller.start();
      final invalid = await controller.updatePassword('Strongpass1');
      expect(
        (invalid as AuthOperationFailed).failure.kind,
        AuthFailureKind.recoverySessionUnavailable,
      );
      events.add(AuthSessionStatus.recoveryUnavailable);
      await Future<void>.delayed(Duration.zero);
      expect(controller.status, AuthSessionStatus.recoveryUnavailable);
      controller.returnToLogin();
      expect(controller.status, AuthSessionStatus.unauthenticated);
      events.add(AuthSessionStatus.passwordRecovery);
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
}

class _Repo implements AuthRepository {
  _Repo(this.events, this.initial, {this.restoration});
  final Stream<AuthSessionStatus> events;
  final AuthSessionStatus initial;
  final Future<AuthSessionStatus>? restoration;
  @override
  Stream<AuthSessionStatus> get authStateChanges => events;
  @override
  Future<AuthSessionStatus> restoreSession() =>
      restoration ?? Future.value(initial);
  @override
  Future<AuthOperationResult> signInWithPassword(
    String email,
    String password,
  ) async => const AuthOperationSuccess();
  @override
  Future<AuthOperationResult> signOut() async => const AuthOperationSuccess();
  @override
  Future<RegistrationResult> register(RegistrationRequest request) async =>
      const RegistrationSuccess(RegistrationStatus.emailConfirmationRequired);
  @override
  Future<AuthOperationResult> sendPasswordRecovery(
    String email,
    String redirectTo,
  ) async => const AuthOperationSuccess();
  @override
  Future<AuthOperationResult> updatePassword(String password) async =>
      const AuthOperationSuccess();
  @override
  Future<AuthAccountResult> getAccountProfile() async =>
      const AuthAccountLoaded(AuthAccountProfile(email: null, fullName: null));
  @override
  Future<AuthOperationResult> updateDisplayName(String fullName) async =>
      const AuthOperationSuccess();
}

extension on AuthSessionController {
  Future<void> disposeAndClose(
    StreamController<AuthSessionStatus> events,
  ) async {
    dispose();
    await events.close();
  }
}
