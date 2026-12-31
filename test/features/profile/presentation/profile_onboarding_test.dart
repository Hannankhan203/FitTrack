import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fittrack/app/fit_track_app.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/features/profile/domain/profile_data_result.dart';
import 'package:fittrack/features/profile/domain/profile_unit_conversion.dart';
import 'package:fittrack/features/profile/presentation/profile_onboarding_page.dart';

import '../../../fakes/fake_auth_repository.dart';
import '../../../fakes/fake_profile_repositories.dart';
import '../../../fakes/fake_appearance_preference_repository.dart';

void main() {
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test('unit conversions preserve the physical value to display precision', () {
    expect(centimetersFromFeetAndInches(5, 10), closeTo(177.8, 0.0001));
    expect(kilogramsFromPounds(150), closeTo(68.0388555, 0.000001));
    expect(feetAndInchesFromCentimeters(177.8).feet, 5);
    expect(feetAndInchesFromCentimeters(177.8).inches, 10);
    expect(() => centimetersFromFeetAndInches(5, 12), throwsFormatException);
  });

  testWidgets('signed-in user with both records skips onboarding', (
    tester,
  ) async {
    final auth = FakeAuthRepository(
      initialStatus: AuthSessionStatus.authenticated,
    );
    final profiles = FakeProfileRepositories(
      existingProfile: existingPersonalProfile(),
      existingFitnessProfile: existingFitnessProfile(),
    );
    await tester.pumpWidget(
      FitTrackApp(
        authRepository: auth,
        profileRepositories: profiles.bundle,
        sessionController: AuthSessionController(auth),
        appearancePreferenceRepository: FakeAppearancePreferenceRepository(),
      ),
    );
    await _pumpSettleSafe(tester);
    expect(find.byType(ProfileOnboardingPage), findsNothing);
    expect(find.byType(NavigationBar), findsOneWidget);
    // The completion gate, Profile tab, and Home each resolve current personal
    // and fitness profiles (Home reads both for preferred units and walking
    // distance/calorie estimation).
    expect(profiles.profile.loadCalls, 3);
    expect(profiles.fitness.loadCalls, 3);
  });

  testWidgets('missing profile routes authenticated user to onboarding', (
    tester,
  ) async {
    final auth = FakeAuthRepository(
      initialStatus: AuthSessionStatus.authenticated,
    );
    final profiles = FakeProfileRepositories();
    await tester.pumpWidget(
      FitTrackApp(
        authRepository: auth,
        profileRepositories: profiles.bundle,
        sessionController: AuthSessionController(auth),
        appearancePreferenceRepository: FakeAppearancePreferenceRepository(),
      ),
    );
    await _pumpSettleSafe(tester);
    expect(find.byType(ProfileOnboardingPage), findsOneWidget);
    expect(find.text('Step 1 of 4'), findsOneWidget);
  });

  testWidgets('required name validation and skipped optional fields can save', (
    tester,
  ) async {
    final profiles = FakeProfileRepositories();
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: ProfileOnboardingPage(
          repositories: profiles.bundle,
          onCompleted: () {},
        ),
      ),
    );
    await tester.tap(find.text('Continue'));
    await _pumpSettleSafe(tester);
    expect(find.textContaining('1 and 100'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('full-name')),
      'Sam Taylor',
    );
    await tester.tap(find.text('Continue'));
    await _pumpSettleSafe(tester);
    await tester.tap(find.byKey(const ValueKey('height-unit')));
    await _pumpSettleSafe(tester);
    await tester.tap(find.text('Centimeters (cm)').last);
    await _pumpSettleSafe(tester);
    await tester.tap(find.byKey(const ValueKey('weight-unit')));
    await _pumpSettleSafe(tester);
    await tester.tap(find.text('Kilograms (kg)').last);
    await _pumpSettleSafe(tester);
    await tester.tap(find.text('Continue'));
    await _pumpSettleSafe(tester);
    await tester.tap(find.text('Skip for now'));
    await tester.tap(find.text('Continue'));
    await _pumpSettleSafe(tester);
    expect(find.text('Not provided'), findsWidgets);
    await tester.tap(find.text('Save profile'));
    await _pumpSettleSafe(tester);
    expect(find.text('Profile saved'), findsOneWidget);
    expect(profiles.profile.savedProfiles.single.fullName, 'Sam Taylor');
    expect(profiles.profile.savedProfiles.single.heightCm, isNull);
    expect(profiles.fitness.savedProfiles.single.currentWeightKg, isNull);
  });

  testWidgets('partial save failure retains answers and retry completes', (
    tester,
  ) async {
    final profiles = FakeProfileRepositories();
    profiles.fitness.saveResults.add(
      const ProfileDataFailure(ProfileFailureKind.unavailable),
    );
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: ProfileOnboardingPage(
          repositories: profiles.bundle,
          onCompleted: () {},
        ),
      ),
    );
    await tester.enterText(
      find.byKey(const ValueKey('full-name')),
      'Casey Doe',
    );
    await tester.tap(find.text('Continue'));
    await _pumpSettleSafe(tester);
    await tester.tap(find.byKey(const ValueKey('height-unit')));
    await _pumpSettleSafe(tester);
    await tester.tap(find.text('Centimeters (cm)').last);
    await _pumpSettleSafe(tester);
    await tester.tap(find.byKey(const ValueKey('weight-unit')));
    await _pumpSettleSafe(tester);
    await tester.tap(find.text('Kilograms (kg)').last);
    await _pumpSettleSafe(tester);
    await tester.tap(find.text('Continue'));
    await _pumpSettleSafe(tester);
    await tester.tap(find.text('Continue'));
    await _pumpSettleSafe(tester);
    await tester.tap(find.text('Save profile'));
    await _pumpSettleSafe(tester);
    expect(find.textContaining('personal details were saved'), findsOneWidget);
    expect(find.text('Casey Doe'), findsOneWidget);
    await tester.tap(find.text('Save profile'));
    await _pumpSettleSafe(tester);
    expect(find.text('Profile saved'), findsOneWidget);
    expect(profiles.profile.saveCalls, 2);
    expect(profiles.fitness.saveCalls, 2);
  });

  testWidgets(
    'onboarding remains scrollable with large text and keyboard inset',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      tester.view.viewInsets = const FakeViewPadding(bottom: 280);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);

      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.8)),
            child: child!,
          ),
          home: ProfileOnboardingPage(
            repositories: FakeProfileRepositories().bundle,
            onCompleted: () {},
          ),
        ),
      );
      await tester.showKeyboard(find.byKey(const ValueKey('full-name')));
      await _pumpSettleSafe(tester);

      final continueButton = find.text('Continue');
      await tester.ensureVisible(continueButton);
      await _pumpSettleSafe(tester);
      expect(tester.getRect(continueButton).bottom, lessThanOrEqualTo(360));
      expect(tester.takeException(), isNull);
    },
  );
}

Future<void> _pumpSettleSafe(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump();
}
