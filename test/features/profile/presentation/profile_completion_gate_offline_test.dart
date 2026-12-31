import 'package:fittrack/app/fit_track_app.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/features/auth/presentation/auth_repository_scope.dart';
import 'package:fittrack/features/auth/presentation/login_page.dart';
import 'package:fittrack/features/nutrition/data/unavailable_food_repository.dart';
import 'package:fittrack/features/nutrition/presentation/food_repository_scope.dart';
import 'package:fittrack/features/profile/data/local_profile_completion_cache.dart';
import 'package:fittrack/features/profile/domain/fitness_profile.dart';
import 'package:fittrack/features/profile/domain/personal_profile.dart';
import 'package:fittrack/features/profile/domain/profile_data_repositories.dart';
import 'package:fittrack/features/profile/domain/profile_data_result.dart';
import 'package:fittrack/features/profile/domain/profile_values.dart';
import 'package:fittrack/features/profile/presentation/profile_completion_gate.dart';
import 'package:fittrack/features/profile/presentation/profile_onboarding_page.dart';
import 'package:fittrack/features/profile/presentation/profile_repository_scope.dart';
import 'package:fittrack/features/workouts/data/exercise_repository.dart';
import 'package:fittrack/features/workouts/presentation/exercise_repository_scope.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../fakes/fake_appearance_preference_repository.dart';
import '../../../fakes/fake_auth_repository.dart';
import '../../../fakes/fake_profile_repositories.dart';

const _ownerA = '11111111-1111-4111-8111-111111111111';
const _ownerB = '22222222-2222-4222-8222-222222222222';

class _InMemoryKeyValueStore implements ProfileCompletionKeyValueStore {
  final Map<String, Object?> values = <String, Object?>{};

  @override
  Future<Object?> read(String key) async => values[key];

  @override
  Future<bool> writeBool(String key, bool value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    values.remove(key);
    return true;
  }
}

PersonalProfile _profileFor(String userId) => PersonalProfile(
  userId: userId,
  fullName: 'Test User',
  preferredMeasurementUnit: MeasurementSystem.metric,
  heightCm: 175,
);

FitnessProfile _fitnessFor(String userId) => FitnessProfile(
  userId: userId,
  currentWeightKg: 70,
  preferredWeightUnit: WeightUnit.kg,
  activityLevel: ActivityLevel.moderatelyActive,
  experienceLevel: FitnessExperience.beginner,
  goalCategory: FitnessGoalCategory.maintainWeight,
);

Future<void> _pumpSettleSafe(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump();
}

void main() {
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('LocalProfileCompletionCache', () {
    test('normalizes UUID casing and isolates owners', () async {
      final kv = _InMemoryKeyValueStore();
      final cache = LocalProfileCompletionCache(store: kv);

      await cache.writeCompleted(_ownerA.toUpperCase(), completed: true);
      expect(await cache.readCompleted(_ownerA), isTrue);
      expect(await cache.readCompleted(_ownerB), isFalse);

      await cache.clear(_ownerA);
      expect(await cache.readCompleted(_ownerA), isFalse);
      expect(kv.values.isEmpty, isTrue);
    });

    test('fails closed on invalid owner ids and non-boolean values', () async {
      final kv = _InMemoryKeyValueStore();
      final cache = LocalProfileCompletionCache(store: kv);

      kv.values[LocalProfileCompletionCache.storageKeyForOwner(_ownerA)] =
          'true';
      expect(await cache.readCompleted(_ownerA), isFalse);
      expect(await cache.readCompleted('not-a-uuid'), isFalse);
      await cache.writeCompleted('not-a-uuid', completed: true);
      expect(kv.values.containsKey('${LocalProfileCompletionCache.keyPrefix}not-a-uuid'), isFalse);
    });
  });

  group('ProfileCompletionGate offline access', () {
    testWidgets(
      'previously onboarded user opens AppShell offline using cached completion state',
      (tester) async {
        final kv = _InMemoryKeyValueStore();
        final cache = LocalProfileCompletionCache(store: kv);
        final auth = FakeAuthRepository(
          initialStatus: AuthSessionStatus.authenticated,
          initialUserId: _ownerA,
        );
        final session = AuthSessionController(auth);
        await session.start();
        addTearDown(session.dispose);

        // Online check succeeds and persists completion for Owner A.
        final onlineData = FakeProfileRepositories(
          existingProfile: _profileFor(_ownerA),
          existingFitnessProfile: _fitnessFor(_ownerA),
        )
          ..profile.ownerUserId = _ownerA
          ..fitness.ownerUserId = _ownerA
          ..targets.ownerUserId = _ownerA;

        Widget buildGateApp({
          Key? gateKey,
          required ProfileDataRepositories repositories,
        }) => FoodRepositoryScope(
          repository: const UnavailableFoodRepository(),
          child: ExerciseRepositoryScope(
            repository: const LocalExerciseRepository(),
            child: ProfileRepositoryScope(
              repositories: repositories,
              child: AuthRepositoryScope(
                repository: auth,
                sessionController: session,
                child: MaterialApp(
                  home: ProfileCompletionGate(
                    key: gateKey,
                    repositories: repositories,
                    sessionController: session,
                    completionCache: cache,
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.pumpWidget(
          buildGateApp(repositories: onlineData.bundle),
        );
        await _pumpSettleSafe(tester);
        expect(find.byType(NavigationBar), findsOneWidget);
        expect(await cache.readCompleted(_ownerA), isTrue);

        // Subsequent cold start offline with transient unavailable error still enters AppShell.
        final offlineData = FakeProfileRepositories()
          ..profile.ownerUserId = _ownerA
          ..fitness.ownerUserId = _ownerA
          ..targets.ownerUserId = _ownerA
          ..profile.loadOverride = const ProfileDataFailure(
            ProfileFailureKind.unavailable,
          )
          ..fitness.loadOverride = const ProfileDataFailure(
            ProfileFailureKind.unavailable,
          );

        await tester.pumpWidget(
          buildGateApp(
            gateKey: const ValueKey('offline_restart'),
            repositories: offlineData.bundle,
          ),
        );
        await _pumpSettleSafe(tester);
        expect(find.byType(NavigationBar), findsOneWidget);
        expect(find.byKey(const Key('profile_gate_error')), findsNothing);
      },
    );

    testWidgets(
      'online incomplete check refreshes stale true cache and user without cache remains gated',
      (tester) async {
        final kv = _InMemoryKeyValueStore();
        final cache = LocalProfileCompletionCache(store: kv);
        final auth = FakeAuthRepository(
          initialStatus: AuthSessionStatus.authenticated,
          initialUserId: _ownerA,
        );
        final session = AuthSessionController(auth);
        await session.start();
        addTearDown(session.dispose);

        // No cache + transient failure stays gated.
        final offlineNoCache = FakeProfileRepositories()
          ..profile.ownerUserId = _ownerA
          ..fitness.ownerUserId = _ownerA
          ..targets.ownerUserId = _ownerA
          ..profile.loadOverride = const ProfileDataFailure(
            ProfileFailureKind.unavailable,
          );

        await tester.pumpWidget(
          MaterialApp(
            home: ProfileCompletionGate(
              repositories: offlineNoCache.bundle,
              sessionController: session,
              completionCache: cache,
            ),
          ),
        );
        await _pumpSettleSafe(tester);
        expect(find.byKey(const Key('profile_gate_error')), findsOneWidget);
        expect(find.byType(NavigationBar), findsNothing);

        // Seed stale true, then perform online incomplete check -> must overwrite cache to false.
        await cache.writeCompleted(_ownerA, completed: true);
        final incompleteOnline = FakeProfileRepositories()
          ..profile.ownerUserId = _ownerA
          ..fitness.ownerUserId = _ownerA
          ..targets.ownerUserId = _ownerA;

        await tester.pumpWidget(
          MaterialApp(
            home: ProfileCompletionGate(
              key: const ValueKey('online_incomplete'),
              repositories: incompleteOnline.bundle,
              sessionController: session,
              completionCache: cache,
            ),
          ),
        );
        await _pumpSettleSafe(tester);
        expect(find.byType(ProfileOnboardingPage), findsOneWidget);
        expect(await cache.readCompleted(_ownerA), isFalse);
      },
    );

    testWidgets(
      'authoritative profile failure does not unlock from cache',
      (tester) async {
        final kv = _InMemoryKeyValueStore();
        final cache = LocalProfileCompletionCache(store: kv);
        await cache.writeCompleted(_ownerA, completed: true);

        final auth = FakeAuthRepository(
          initialStatus: AuthSessionStatus.authenticated,
          initialUserId: _ownerA,
        );
        final session = AuthSessionController(auth);
        await session.start();
        addTearDown(session.dispose);

        final deniedData = FakeProfileRepositories()
          ..profile.ownerUserId = _ownerA
          ..fitness.ownerUserId = _ownerA
          ..targets.ownerUserId = _ownerA
          ..profile.loadOverride = const ProfileDataFailure(
            ProfileFailureKind.permissionDenied,
          );

        await tester.pumpWidget(
          MaterialApp(
            home: ProfileCompletionGate(
              repositories: deniedData.bundle,
              sessionController: session,
              completionCache: cache,
            ),
          ),
        );
        await _pumpSettleSafe(tester);
        expect(find.byKey(const Key('profile_gate_error')), findsOneWidget);
        expect(find.byType(NavigationBar), findsNothing);
      },
    );

    testWidgets(
      'Owner A cache cannot unlock Owner B profile gate',
      (tester) async {
        final kv = _InMemoryKeyValueStore();
        final cache = LocalProfileCompletionCache(store: kv);
        await cache.writeCompleted(_ownerA, completed: true);

        final auth = FakeAuthRepository(
          initialStatus: AuthSessionStatus.authenticated,
          initialUserId: _ownerB,
        );
        final session = AuthSessionController(auth);
        await session.start();
        addTearDown(session.dispose);

        final ownerBOffline = FakeProfileRepositories()
          ..profile.ownerUserId = _ownerB
          ..fitness.ownerUserId = _ownerB
          ..targets.ownerUserId = _ownerB
          ..profile.loadOverride = const ProfileDataFailure(
            ProfileFailureKind.unavailable,
          )
          ..fitness.loadOverride = const ProfileDataFailure(
            ProfileFailureKind.unavailable,
          );

        await tester.pumpWidget(
          MaterialApp(
            home: ProfileCompletionGate(
              repositories: ownerBOffline.bundle,
              sessionController: session,
              completionCache: cache,
            ),
          ),
        );
        await _pumpSettleSafe(tester);
        expect(find.byKey(const Key('profile_gate_error')), findsOneWidget);
        expect(find.byType(NavigationBar), findsNothing);
      },
    );
  });

  group('FitTrackApp auth stream error & account switching safety', () {
    testWidgets(
      'transient auth stream error keeps authenticated UI mounted, explicit sign-out returns to LoginPage, and account switch replaces UI',
      (tester) async {
        final auth = FakeAuthRepository(
          initialStatus: AuthSessionStatus.authenticated,
          initialUserId: _ownerA,
        );
        final session = AuthSessionController(auth);
        final profiles = FakeProfileRepositories(
          existingProfile: _profileFor(_ownerA),
          existingFitnessProfile: _fitnessFor(_ownerA),
        )
          ..profile.ownerUserId = _ownerA
          ..fitness.ownerUserId = _ownerA
          ..targets.ownerUserId = _ownerA;

        await tester.pumpWidget(
          FitTrackApp(
            authRepository: auth,
            profileRepositories: ProfileDataRepositories(
              profile: profiles.profile,
              fitnessProfile: profiles.fitness,
              fitnessTargets: profiles.targets,
            ),
            sessionController: session,
            appearancePreferenceRepository:
                FakeAppearancePreferenceRepository(),
          ),
        );
        await _pumpSettleSafe(tester);
        expect(find.byType(NavigationBar), findsOneWidget);
        expect(find.byType(LoginPage), findsNothing);

        // Temporary auth stream error must NOT send Owner A to LoginPage.
        auth.changes.addError(StateError('temporary network failure'));
        await _pumpSettleSafe(tester);
        expect(session.status, AuthSessionStatus.unavailable);
        expect(session.userId, _ownerA);
        expect(find.byType(NavigationBar), findsOneWidget);
        expect(find.byType(LoginPage), findsNothing);

        // Consecutive transient error keeps Owner A mounted as well.
        auth.changes.addError(StateError('second network failure'));
        await _pumpSettleSafe(tester);
        expect(session.status, AuthSessionStatus.unavailable);
        expect(session.userId, _ownerA);
        expect(find.byType(NavigationBar), findsOneWidget);

        // Account switch from Owner A (unavailable) to Owner B must NOT preserve Owner A's UI.
        profiles.profile
          ..ownerUserId = _ownerB
          ..existingProfile = null
          ..loadOverride = const ProfileDataFailure(
            ProfileFailureKind.unavailable,
          );
        profiles.fitness
          ..ownerUserId = _ownerB
          ..existingProfile = null
          ..loadOverride = const ProfileDataFailure(
            ProfileFailureKind.unavailable,
          );
        profiles.targets.ownerUserId = _ownerB;

        auth.emitSession(AuthSessionStatus.authenticated, userId: _ownerB);
        await _pumpSettleSafe(tester);
        expect(session.status, AuthSessionStatus.authenticated);
        expect(session.userId, _ownerB);
        expect(find.byType(NavigationBar), findsNothing);
        expect(find.byKey(const Key('profile_gate_error')), findsOneWidget);

        // Explicit sign-out must return to LoginPage.
        expect(await session.signOut(), isA<AuthOperationSuccess>());
        await _pumpSettleSafe(tester);
        expect(session.status, AuthSessionStatus.unauthenticated);
        expect(session.userId, isNull);
        expect(find.byType(LoginPage), findsOneWidget);
      },
    );
  });
}
