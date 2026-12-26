import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/app/fit_track_app.dart';
import 'package:fittrack/core/constants/app_spacing.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_semantic_colors.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/features/auth/presentation/login_page.dart';
import 'package:fittrack/features/home/domain/home_dashboard_repository.dart';
import 'package:fittrack/features/profile/domain/profile_data_result.dart';
import 'package:fittrack/features/profile/domain/fitness_profile.dart';
import 'package:fittrack/features/profile/domain/fitness_profile_repository.dart';
import 'package:fittrack/features/profile/domain/personal_profile.dart';
import 'package:fittrack/features/profile/domain/profile_repository.dart';
import 'package:fittrack/features/profile/domain/profile_values.dart';
import 'package:fittrack/features/profile/presentation/profile_page.dart';
import 'package:fittrack/features/profile/presentation/fitness_goals_page.dart';
import 'package:fittrack/features/nutrition/presentation/nutrition_goals_page.dart';
import 'package:fittrack/features/profile/presentation/profile_repository_scope.dart';
import 'package:fittrack/features/profile/domain/profile_data_repositories.dart';
import 'package:fittrack/features/auth/presentation/auth_repository_scope.dart';
import 'package:fittrack/features/settings/presentation/settings_page.dart';
import 'package:fittrack/features/weight/domain/weight_goal.dart';
import 'package:fittrack/features/weight/domain/weight_record.dart';
import 'package:fittrack/features/weight/domain/weight_repository.dart';
import 'package:fittrack/features/weight/presentation/weight_management_page.dart';
import 'package:fittrack/features/weight/presentation/weight_repository_scope.dart';
import 'package:fittrack/shared/widgets/app_action_button.dart';
import 'package:fittrack/shared/widgets/app_card.dart';

import '../../../fakes/fake_appearance_preference_repository.dart';
import '../../../fakes/fake_auth_repository.dart';
import '../../../fakes/fake_notification_preferences_repository.dart';
import '../../../fakes/fake_profile_repositories.dart';

void main() {
  testWidgets('loads and displays real account, personal, and fitness data', (
    tester,
  ) async {
    final auth = FakeAuthRepository(
      initialStatus: AuthSessionStatus.authenticated,
    );
    final data = FakeProfileRepositories(
      existingProfile: existingPersonalProfile(),
      existingFitnessProfile: existingFitnessProfile(),
    );
    await _openProfile(tester, auth, data);
    expect(find.text('alex@example.com'), findsOneWidget);
    expect(find.text('Alex Morgan'), findsWidgets);
    expect(find.byKey(const Key('profile_header_avatar')), findsOneWidget);
    expect(find.text('AM'), findsOneWidget);
    expect(find.byTooltip('Edit profile'), findsOneWidget);
    expect(find.text('180 cm'), findsOneWidget);
    expect(find.text('75 kg'), findsOneWidget);
    expect(find.text('Moderately active'), findsOneWidget);
    expect(data.profile.loadCalls, 1);
    expect(data.fitness.loadCalls, 1);
  });

  testWidgets(
    'failed lifecycle refresh retains same-owner saved profile data',
    (tester) async {
      final auth = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
      );
      final data = FakeProfileRepositories(
        existingProfile: existingPersonalProfile(),
        existingFitnessProfile: existingFitnessProfile(),
      );
      final refreshVersion = ValueNotifier(0);
      addTearDown(refreshVersion.dispose);
      await _openProfile(tester, auth, data, refreshVersion: refreshVersion);
      expect(find.text('Alex Morgan'), findsWidgets);
      data.profile.loadOverride = const ProfileDataFailure(
        ProfileFailureKind.unavailable,
      );
      refreshVersion.value++;
      await tester.pumpAndSettle();

      expect(find.text('Alex Morgan'), findsWidgets);
      expect(find.text('alex@example.com'), findsOneWidget);
      expect(find.byKey(const Key('profile_error')), findsOneWidget);
    },
  );

  testWidgets('Profile tab opens the dedicated Fitness goals screen', (
    tester,
  ) async {
    final auth = FakeAuthRepository(
      initialStatus: AuthSessionStatus.authenticated,
    );
    final data = FakeProfileRepositories(
      existingProfile: existingPersonalProfile(),
      existingFitnessProfile: existingFitnessProfile(),
    );
    await _openProfile(tester, auth, data);
    await tester.ensureVisible(find.byKey(const Key('open_fitness_goals')));
    await tester.tap(find.byKey(const Key('open_fitness_goals')));
    await _pumpSettleSafe(tester);
    expect(find.byType(FitnessGoalsPage), findsOneWidget);
    expect(find.text('Fitness goals & targets'), findsWidgets);
  });

  testWidgets('Profile distinguishes fitness targets from nutrition goals', (
    tester,
  ) async {
    final auth = FakeAuthRepository(
      initialStatus: AuthSessionStatus.authenticated,
    );
    final data = FakeProfileRepositories(
      existingProfile: existingPersonalProfile(),
      existingFitnessProfile: existingFitnessProfile(),
    );
    await _openProfile(tester, auth, data);

    expect(find.byKey(const Key('profile_open_settings')), findsOneWidget);
    expect(
      find.byKey(const Key('profile_open_nutrition_goals')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('profile_open_weight_management')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('open_fitness_goals')), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('Daily nutrition goals'), findsOneWidget);
    expect(find.text('Weight management'), findsOneWidget);
    expect(find.text('Fitness goals and targets'), findsOneWidget);
    expect(
      find.text('Calorie and macro targets for daily nutrition progress'),
      findsOneWidget,
    );
    expect(
      find.text('Weight records and target, separate from Profile weight'),
      findsOneWidget,
    );
    expect(
      find.text('Fitness goal, weight, calorie, and macro targets'),
      findsOneWidget,
    );
    expect(find.text('Manage daily nutrition goals'), findsNothing);
    expect(find.text('Open Weight Management'), findsNothing);
    expect(find.text('Weight Management'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Profile nutrition goal shortcut opens its own destination', (
    tester,
  ) async {
    final auth = FakeAuthRepository(
      initialStatus: AuthSessionStatus.authenticated,
    );
    final data = FakeProfileRepositories(
      existingProfile: existingPersonalProfile(),
      existingFitnessProfile: existingFitnessProfile(),
    );
    await _openProfile(tester, auth, data);
    await tester.ensureVisible(
      find.byKey(const Key('profile_open_nutrition_goals')),
    );
    await tester.tap(find.byKey(const Key('profile_open_nutrition_goals')));
    await tester.pumpAndSettle();

    expect(find.byType(NutritionGoalsPage), findsOneWidget);
    expect(find.text('Daily nutrition goals'), findsOneWidget);
    expect(find.byType(FitnessGoalsPage), findsNothing);
  });

  testWidgets(
    'edits personal information and synchronizes account display name',
    (tester) async {
      final auth = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
      );
      final data = FakeProfileRepositories(
        existingProfile: existingPersonalProfile(),
        existingFitnessProfile: existingFitnessProfile(),
      );
      await _openProfile(tester, auth, data);
      await _tapEdit(tester);
      await tester.enterText(
        find.byKey(const Key('profile_display_name')),
        'Jordan Lee',
      );
      await tester.ensureVisible(find.text('Save changes'));
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();
      expect(data.profile.saveCalls, 1);
      expect(data.fitness.saveCalls, 0);
      expect(data.profile.existingProfile?.fullName, 'Jordan Lee');
      expect(auth.updatedName, 'Jordan Lee');
      expect(find.text('Display name saved.'), findsOneWidget);
      final statusIcon = tester.widget<Icon>(
        find.descendant(
          of: find.byKey(const Key('profile_status_success')),
          matching: find.byIcon(Icons.check_circle_outline),
        ),
      );
      expect(
        statusIcon.color,
        AppTheme.light.extension<AppSemanticColors>()!.success,
      );
      _expectLiveRegion(
        tester,
        find.byKey(const Key('profile_status_success')),
      );
    },
  );

  testWidgets('Profile enforces the shared 80-character name boundary', (
    tester,
  ) async {
    final auth = FakeAuthRepository(
      initialStatus: AuthSessionStatus.authenticated,
    );
    final data = FakeProfileRepositories(
      existingProfile: existingPersonalProfile(),
      existingFitnessProfile: existingFitnessProfile(),
    );
    await _openProfile(tester, auth, data);
    await _tapEdit(tester);
    final field = tester.widget<TextField>(
      find.descendant(
        of: find.byKey(const Key('profile_display_name')),
        matching: find.byType(TextField),
      ),
    );
    expect(field.maxLength, 80);

    field.controller!.text = List.filled(80, 'A').join();
    await tester.ensureVisible(find.text('Save changes'));
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(data.profile.saveCalls, 1);
    expect(auth.updatedName?.length, 80);

    await _tapEdit(tester);
    final editedField = tester.widget<TextFormField>(
      find.byKey(const Key('profile_display_name')),
    );
    editedField.controller!.text = List.filled(81, 'B').join();
    await tester.ensureVisible(find.text('Save changes'));
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(data.profile.saveCalls, 1);
    final invalidNameField = tester.widget<TextField>(
      find.descendant(
        of: find.byKey(const Key('profile_display_name')),
        matching: find.byType(TextField),
      ),
    );
    expect(
      invalidNameField.decoration?.errorText,
      'Enter a name between 1 and 80 characters.',
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('profile_display_name')),
        matching: find.text('Enter a name between 1 and 80 characters.'),
      ),
      findsOneWidget,
    );
    expect(
      find.text('Enter a name between 1 and 80 characters.'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('profile_error')), findsNothing);
  });

  testWidgets('Profile editing fits a narrow dark layout at 200% text', (
    tester,
  ) async {
    final auth = FakeAuthRepository(
      initialStatus: AuthSessionStatus.authenticated,
    );
    final data = FakeProfileRepositories(
      existingProfile: existingPersonalProfile(),
      existingFitnessProfile: existingFitnessProfile(),
    );
    await _openProfile(
      tester,
      auth,
      data,
      size: const Size(320, 568),
      theme: AppTheme.dark,
      textScale: 2,
    );
    expect(find.byKey(const Key('profile_header_avatar')), findsOneWidget);
    expect(find.byTooltip('Edit profile'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _tapEdit(tester);
    await tester.ensureVisible(find.byKey(const Key('profile_display_name')));
    await tester.ensureVisible(find.byKey(const Key('profile_save_name')));
    expect(tester.takeException(), isNull);
    expect(
      Theme.of(tester.element(find.byKey(const Key('profile_save_name'))))
          .brightness,
      Brightness.dark,
    );
  });

  testWidgets(
    'edits fitness details without rewriting unchanged personal data',
    (tester) async {
      final auth = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
      );
      final data = FakeProfileRepositories(
        existingProfile: existingPersonalProfile(),
        existingFitnessProfile: existingFitnessProfile(),
      );
      await _openProfile(tester, auth, data);
      await _tapEdit(tester);
      await tester.ensureVisible(find.byKey(const Key('profile_activity')));
      await tester.tap(find.byKey(const Key('profile_activity')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Very active').last);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Save changes'));
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();
      expect(data.profile.saveCalls, 0);
      expect(data.fitness.saveCalls, 1);
      expect(
        data.fitness.existingProfile?.activityLevel,
        ActivityLevel.veryActive,
      );
      expect(find.text('Profile changes saved.'), findsOneWidget);
    },
  );

  testWidgets(
    'cancel confirms discarding edits and leaves repositories unchanged',
    (tester) async {
      final auth = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
      );
      final data = FakeProfileRepositories(
        existingProfile: existingPersonalProfile(),
        existingFitnessProfile: existingFitnessProfile(),
      );
      await _openProfile(tester, auth, data);
      await _tapEdit(tester);
      await tester.enterText(
        find.byKey(const Key('profile_display_name')),
        'Changed Name',
      );
      await tester.ensureVisible(find.text('Cancel'));
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Discard changes?'), findsOneWidget);
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      expect(data.profile.saveCalls, 0);
      expect(find.text('Alex Morgan'), findsWidgets);
    },
  );

  testWidgets('changing weight preference preserves canonical kilograms', (
    tester,
  ) async {
    final auth = FakeAuthRepository(
      initialStatus: AuthSessionStatus.authenticated,
    );
    final data = FakeProfileRepositories(
      existingProfile: existingPersonalProfile(),
      existingFitnessProfile: existingFitnessProfile(),
    );
    await _openProfile(tester, auth, data);
    await _tapEdit(tester);
    await tester.ensureVisible(find.byKey(const Key('profile_weight_unit')));
    await tester.tap(find.byKey(const Key('profile_weight_unit')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pounds (lb)').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Save changes'));
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(data.fitness.saveCalls, 1);
    expect(
      data.fitness.existingProfile!.currentWeightKg,
      closeTo(75, 0.000001),
    );
    expect(data.fitness.existingProfile!.preferredWeightUnit, WeightUnit.lb);
  });

  testWidgets('changing height preference preserves canonical centimeters', (
    tester,
  ) async {
    final auth = FakeAuthRepository(
      initialStatus: AuthSessionStatus.authenticated,
    );
    final data = FakeProfileRepositories(
      existingProfile: existingPersonalProfile(),
      existingFitnessProfile: existingFitnessProfile(),
    );
    await _openProfile(tester, auth, data);
    await _tapEdit(tester);
    await tester.ensureVisible(find.byKey(const Key('profile_height_unit')));
    await tester.tap(find.byKey(const Key('profile_height_unit')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Feet and inches').last);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('profile_height_feet')))
          .controller!
          .text,
      '5',
    );
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('profile_height_inches')))
          .controller!
          .text,
      '10.9',
    );
    await tester.ensureVisible(find.text('Save changes'));
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(data.profile.saveCalls, 1);
    expect(data.profile.existingProfile!.heightCm, 180);
    expect(
      data.profile.existingProfile!.preferredMeasurementUnit,
      MeasurementSystem.imperial,
    );
  });

  testWidgets('profile load failure offers retry without exposing details', (
    tester,
  ) async {
    final auth = FakeAuthRepository(
      initialStatus: AuthSessionStatus.authenticated,
    );
    final data = FakeProfileRepositories(
      existingProfile: existingPersonalProfile(),
      existingFitnessProfile: existingFitnessProfile(),
    );
    data.profile.loadOverride = const ProfileDataFailure(
      ProfileFailureKind.unavailable,
    );
    await _openProfile(tester, auth, data);
    expect(find.textContaining('service is unavailable'), findsOneWidget);
    expect(find.text('Personal information'), findsNothing);
    expect(find.text('Fitness details'), findsNothing);
    expect(find.text('Account'), findsNothing);
    expect(find.text('Not provided'), findsNothing);
    expect(find.byKey(const Key('profile_edit')), findsNothing);
    _expectLiveRegion(tester, find.byKey(const Key('profile_error')));
    data.profile.loadOverride = null;
    await tester.ensureVisible(find.byKey(const Key('profile_retry_load')));
    await tester.tap(find.byKey(const Key('profile_retry_load')));
    await tester.pumpAndSettle();
    expect(find.text('Alex Morgan'), findsWidgets);
    expect(find.byKey(const Key('profile_edit')), findsOneWidget);
    expect(data.profile.loadCalls, 2);
  });

  testWidgets('invalid required name is rejected before repository writes', (
    tester,
  ) async {
    final auth = FakeAuthRepository(
      initialStatus: AuthSessionStatus.authenticated,
    );
    final data = FakeProfileRepositories(
      existingProfile: existingPersonalProfile(),
      existingFitnessProfile: existingFitnessProfile(),
    );
    await _openProfile(tester, auth, data);
    await _tapEdit(tester);
    await tester.enterText(
      find.byKey(const Key('profile_display_name')),
      '   ',
    );
    await tester.ensureVisible(find.text('Save changes'));
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    final invalidNameField = tester.widget<TextField>(
      find.descendant(
        of: find.byKey(const Key('profile_display_name')),
        matching: find.byType(TextField),
      ),
    );
    expect(
      invalidNameField.decoration?.errorText,
      'Enter a name between 1 and 80 characters.',
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('profile_display_name')),
        matching: find.textContaining('Enter a name'),
      ),
      findsOneWidget,
    );
    expect(find.textContaining('Enter a name'), findsOneWidget);
    expect(find.byKey(const Key('profile_error')), findsNothing);
    expect(data.profile.saveCalls, 0);
    expect(data.fitness.saveCalls, 0);
  });

  testWidgets('failed save keeps entered edits and shows safe retry guidance', (
    tester,
  ) async {
    final auth = FakeAuthRepository(
      initialStatus: AuthSessionStatus.authenticated,
    );
    final data = FakeProfileRepositories(
      existingProfile: existingPersonalProfile(),
      existingFitnessProfile: existingFitnessProfile(),
    );
    data.profile.saveResults.add(
      const ProfileDataFailure(ProfileFailureKind.unavailable),
    );
    await _openProfile(tester, auth, data);
    await _tapEdit(tester);
    await tester.enterText(
      find.byKey(const Key('profile_display_name')),
      'Jordan Lee',
    );
    await tester.ensureVisible(find.text('Save changes'));
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(find.textContaining('service is unavailable'), findsOneWidget);
    expect(find.byKey(const Key('profile_display_name')), findsOneWidget);
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('profile_display_name')))
          .controller!
          .text,
      'Jordan Lee',
    );
    expect(data.profile.saveCalls, 1);
    _expectLiveRegion(tester, find.byKey(const Key('profile_error')));
  });

  testWidgets(
    'partial profile save can retry without losing personal or fitness edits',
    (tester) async {
      final auth = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
      );
      final data = FakeProfileRepositories(
        existingProfile: existingPersonalProfile(),
        existingFitnessProfile: existingFitnessProfile(),
      );
      data.fitness.saveResults.add(
        const ProfileDataFailure(ProfileFailureKind.unavailable),
      );
      await _openProfile(tester, auth, data);
      await _tapEdit(tester);
      await tester.enterText(
        find.byKey(const Key('profile_display_name')),
        'Taylor Park',
      );
      await tester.ensureVisible(find.byKey(const Key('profile_activity')));
      await tester.tap(find.byKey(const Key('profile_activity')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Very active').last);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Save changes'));
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Personal information was saved'),
        findsOneWidget,
      );
      expect(data.profile.existingProfile?.fullName, 'Taylor Park');
      expect(
        data.fitness.existingProfile?.activityLevel,
        ActivityLevel.moderatelyActive,
      );
      await tester.ensureVisible(find.text('Save changes'));
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();
      expect(find.text('Display name saved.'), findsOneWidget);
      expect(data.profile.saveCalls, 1);
      expect(data.fitness.saveCalls, 2);
      expect(
        data.fitness.existingProfile?.activityLevel,
        ActivityLevel.veryActive,
      );
    },
  );

  testWidgets('missing records show optional empty values and can be edited', (
    tester,
  ) async {
    final auth = FakeAuthRepository(
      initialStatus: AuthSessionStatus.authenticated,
      accountProfile: const AuthAccountProfile(email: '', fullName: ''),
    );
    final data = FakeProfileRepositories();
    await _openProfile(tester, auth, data);
    expect(find.text('Not provided'), findsWidgets);
    expect(
      tester.widget<Text>(find.byKey(const Key('profile_header_name'))).data,
      'Profile',
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('profile_header_avatar')),
        matching: find.byIcon(Icons.person_outline_rounded),
      ),
      findsOneWidget,
    );
    expect(find.text('Email address unavailable.'), findsOneWidget);
    await _tapEdit(tester);
    expect(find.byKey(const Key('profile_display_name')), findsOneWidget);
    expect(find.byKey(const Key('profile_height_unit')), findsOneWidget);
  });

  testWidgets(
    'mismatched profile ownership is not displayed as current user data',
    (tester) async {
      final auth = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
      );
      final data = FakeProfileRepositories(
        existingProfile: PersonalProfile(
          userId: 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
          fullName: 'Other User',
          preferredMeasurementUnit: MeasurementSystem.metric,
        ),
        existingFitnessProfile: existingFitnessProfile(),
      );
      await _openProfile(tester, auth, data);
      expect(
        find.textContaining('does not match the signed-in account'),
        findsOneWidget,
      );
      expect(find.text('Other User'), findsNothing);
    },
  );

  testWidgets(
    'ProfilePage inside AppShell does not create duplicate Scaffold or AppBar',
    (tester) async {
      final auth = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
      );
      final session = AuthSessionController(auth);
      final data = FakeProfileRepositories(
        existingProfile: existingPersonalProfile(),
        existingFitnessProfile: existingFitnessProfile(),
      );
      addTearDown(session.dispose);
      await tester.pumpWidget(
        _reducedMotionApp(
          FitTrackApp(
            authRepository: auth,
            profileRepositories: data.bundle,
            sessionController: session,
            appearancePreferenceRepository:
                FakeAppearancePreferenceRepository(),
            notificationPreferencesRepository:
                FakeNotificationPreferencesRepository(),
          ),
        ),
      );
      await _pumpSettleSafe(tester);
      await tester.tap(find.text('Profile').last);
      await tester.pumpAndSettle();

      expect(find.byType(ProfilePage), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(ProfilePage),
          matching: find.byType(Scaffold),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byType(ProfilePage),
          matching: find.byType(AppBar),
        ),
        findsNothing,
      );
      expect(find.byType(AppBar), findsOneWidget);
    },
  );

  testWidgets(
    'ProfilePage pushed from WeightManagementPage provides AppBar and back navigation',
    (tester) async {
      final auth = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
      );
      final session = AuthSessionController(auth);
      await session.start();
      addTearDown(session.dispose);
      final data = FakeProfileRepositories(
        existingProfile: PersonalProfile(
          userId: fakeProfileUserId,
          fullName: 'Alex Morgan',
          preferredMeasurementUnit: MeasurementSystem.metric,
          heightCm: null,
        ),
        existingFitnessProfile: existingFitnessProfile(),
      );
      final records = _TestWeightRecords()
        ..values.add(
          WeightRecord(
            id: '123e4567-e89b-42d3-a456-426614174101',
            ownerUserId: fakeProfileUserId,
            weightKg: 75,
            measuredOn: DateTime.utc(2026, 12, 1),
            createdAt: DateTime.utc(2026, 12, 1),
            updatedAt: DateTime.utc(2026, 12, 1),
          ),
        );
      await tester.pumpWidget(
        AuthRepositoryScope(
          repository: auth,
          sessionController: session,
          child: ProfileRepositoryScope(
            repositories: data.bundle,
            child: WeightRepositoryScope(
              repositories: WeightRepositories(
                records: records,
                goals: _TestWeightGoals(),
              ),
              child: _reducedMotionApp(
                MaterialApp(
                  theme: AppTheme.light,
                  home: const WeightManagementPage(),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Open Profile'));
      await tester.tap(find.text('Open Profile'));
      await tester.pumpAndSettle();

      expect(find.byType(ProfilePage), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(ProfilePage),
          matching: find.byType(Scaffold),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(ProfilePage),
          matching: find.byType(AppBar),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('Profile'),
        ),
        findsOneWidget,
      );
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.byType(ProfilePage), findsNothing);
      expect(find.byType(WeightManagementPage), findsOneWidget);
    },
  );

  testWidgets(
    'initial loading shows AppLoadingIndicator without empty profile cards',
    (tester) async {
      final pendingLoad = Completer<ProfileDataResult<PersonalProfile?>>();
      final auth = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
      );
      final data = FakeProfileRepositories(
        existingProfile: existingPersonalProfile(),
        existingFitnessProfile: existingFitnessProfile(),
      );
      final gatedProfile = _GatedProfileRepository(
        data.profile,
        pendingLoad: pendingLoad,
      );
      final bundle = ProfileDataRepositories(
        profile: gatedProfile,
        fitnessProfile: data.fitness,
        fitnessTargets: data.targets,
      );
      final controller = AuthSessionController(auth);
      await controller.start();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: AuthRepositoryScope(
              repository: auth,
              sessionController: controller,
              child: ProfileRepositoryScope(
                repositories: bundle,
                child: const Scaffold(body: ProfilePage()),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.byKey(const Key('profile_loading')), findsOneWidget);
      expect(find.text('Loading profile…'), findsOneWidget);
      expect(find.text('Personal information'), findsNothing);
      expect(find.text('Fitness details'), findsNothing);
      expect(find.text('Account'), findsNothing);
      expect(find.byKey(const Key('profile_edit')), findsNothing);

      pendingLoad.complete(ProfileDataSuccess(existingPersonalProfile()));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('profile_loading')), findsNothing);
      expect(find.text('Alex Morgan'), findsWidgets);
    },
  );

  testWidgets('editing and saving lock navigation cards and Sign out button', (
    tester,
  ) async {
    final pendingSave = Completer<ProfileDataResult<PersonalProfile>>();
    final auth = FakeAuthRepository(
      initialStatus: AuthSessionStatus.authenticated,
    );
    final data = FakeProfileRepositories(
      existingProfile: existingPersonalProfile(),
      existingFitnessProfile: existingFitnessProfile(),
    );
    final gatedProfile = _GatedProfileRepository(
      data.profile,
      pendingSave: pendingSave,
    );
    final bundle = ProfileDataRepositories(
      profile: gatedProfile,
      fitnessProfile: data.fitness,
      fitnessTargets: data.targets,
    );
    final controller = AuthSessionController(auth);
    await controller.start();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _reducedMotionApp(
        MaterialApp(
          theme: AppTheme.light,
          home: AuthRepositoryScope(
            repository: auth,
            sessionController: controller,
            child: ProfileRepositoryScope(
              repositories: bundle,
              child: const Scaffold(body: ProfilePage()),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await _tapEdit(tester);

    const navKeys = [
      Key('profile_open_settings'),
      Key('profile_open_nutrition_goals'),
      Key('profile_open_weight_management'),
      Key('open_fitness_goals'),
    ];

    void expectNavEnabled(bool expectedEnabled) {
      final semantics = tester.ensureSemantics();
      try {
        for (final key in navKeys) {
          final finder = find.byKey(key);
          final tile = tester.widget<SettingsNavigationTile>(finder);
          final listTile = tester.widget<ListTile>(
            find.descendant(of: finder, matching: find.byType(ListTile)),
          );
          expect(tile.onTap != null, expectedEnabled);
          expect(listTile.onTap != null, expectedEnabled);
          final nodeData = tester.getSemantics(finder).getSemanticsData();
          expect(
            nodeData.flagsCollection.isEnabled.name,
            expectedEnabled ? 'isTrue' : 'isFalse',
          );
          expect(nodeData.hasAction(SemanticsAction.tap), expectedEnabled);
        }
      } finally {
        semantics.dispose();
      }
    }

    void expectAllLocked() {
      expectNavEnabled(false);
      expect(
        tester
            .widget<AppActionButton>(find.byKey(const Key('profile_sign_out')))
            .onPressed,
        isNull,
      );
    }

    expectAllLocked();

    await tester.enterText(
      find.byKey(const Key('profile_display_name')),
      'Jordan Lee',
    );
    FocusManager.instance.primaryFocus?.unfocus();
    tester.testTextInput.hide();
    await tester.pumpAndSettle();

    final profileScroll = find.byKey(const Key('profile_scroll'));
    final saveButton = find.byKey(const Key('profile_save_name'));
    await Scrollable.ensureVisible(tester.element(saveButton), alignment: 0.5);
    await tester.pumpAndSettle();
    for (
      var attempt = 0;
      attempt < 10 && saveButton.hitTestable().evaluate().isEmpty;
      attempt++
    ) {
      await tester.drag(profileScroll, const Offset(0, -250));
      await tester.pumpAndSettle();
    }
    expect(saveButton.hitTestable(), findsOneWidget);
    await tester.tap(saveButton);
    await tester.pump();

    expectAllLocked();
    // Saving state shows Saving…, disables form controls, and guards duplicates.
    final savingButton = tester.widget<AppActionButton>(
      find.byKey(const Key('profile_save_name')),
    );
    expect(savingButton.label, 'Saving…');
    expect(savingButton.isLoading, isTrue);
    expect(savingButton.onPressed, isNull);
    expect(
      tester
          .widget<AppActionButton>(find.byKey(const Key('profile_cancel_edit')))
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<TextField>(
            find.descendant(
              of: find.byKey(const Key('profile_display_name')),
              matching: find.byType(TextField),
            ),
          )
          .enabled,
      isFalse,
    );
    final saveCallsBefore = data.profile.saveCalls;
    expect(saveButton.hitTestable(), findsOneWidget);
    await tester.tap(saveButton);
    await tester.pump();
    expect(data.profile.saveCalls, saveCallsBefore);

    pendingSave.complete(
      ProfileDataSuccess(existingPersonalProfile(fullName: 'Jordan Lee')),
    );
    await tester.pumpAndSettle();
    expectNavEnabled(true);
    expect(
      tester
          .widget<AppActionButton>(find.byKey(const Key('profile_sign_out')))
          .onPressed,
      isNotNull,
    );
  });

  testWidgets(
    'system back warns on unsaved edits, preserves on keep, discards on confirm, and allows ordinary pop',
    (tester) async {
      final auth = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
      );
      final data = FakeProfileRepositories(
        existingProfile: existingPersonalProfile(),
        existingFitnessProfile: existingFitnessProfile(),
      );
      final controller = AuthSessionController(auth);
      await controller.start();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        AuthRepositoryScope(
          repository: auth,
          sessionController: controller,
          child: ProfileRepositoryScope(
            repositories: data.bundle,
            child: _reducedMotionApp(
              MaterialApp(
                theme: AppTheme.light,
                home: Builder(
                  builder: (context) => Scaffold(
                    body: Center(
                      child: ElevatedButton(
                        onPressed: () => Navigator.of(context).push<void>(
                          MaterialPageRoute<void>(
                            builder: (_) => const ProfilePage(),
                          ),
                        ),
                        child: const Text('Go to Profile'),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Ordinary back navigation when not editing pops immediately.
      await tester.tap(find.text('Go to Profile'));
      await tester.pumpAndSettle();
      expect(find.byType(ProfilePage), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(ProfilePage), findsNothing);
      expect(find.text('Go to Profile'), findsOneWidget);

      // Reopen, edit name, attempt system back -> confirmation shown.
      await tester.tap(find.text('Go to Profile'));
      await tester.pumpAndSettle();
      await _tapEdit(tester);
      await tester.enterText(
        find.byKey(const Key('profile_display_name')),
        'Unsaved Name',
      );
      await tester.pumpAndSettle();
      final lockedPopScope = find.descendant(
        of: find.byType(ProfilePage),
        matching: find.byWidgetPredicate(
          (widget) => widget is PopScope && !widget.canPop,
        ),
      );
      expect(lockedPopScope, findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Discard changes?'), findsOneWidget);

      // Choosing Keep editing stays on Profile with draft intact.
      await tester.tap(find.text('Keep editing'));
      await tester.pumpAndSettle();
      expect(find.byType(ProfilePage), findsOneWidget);
      expect(
        tester
            .widget<TextFormField>(
              find.byKey(const Key('profile_display_name')),
            )
            .controller!
            .text,
        'Unsaved Name',
      );

      // Confirming Discard pops cleanly and leaves no stale edits on reopen.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Discard changes?'), findsOneWidget);
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      expect(find.byType(ProfilePage), findsNothing);

      await tester.tap(find.text('Go to Profile'));
      await tester.pumpAndSettle();
      expect(find.text('Alex Morgan'), findsWidgets);
      expect(find.text('Unsaved Name'), findsNothing);
    },
  );

  testWidgets('conflict message references Reload latest profile action', (
    tester,
  ) async {
    final auth = FakeAuthRepository(
      initialStatus: AuthSessionStatus.authenticated,
    );
    final data = FakeProfileRepositories(
      existingProfile: existingPersonalProfile(),
      existingFitnessProfile: existingFitnessProfile(),
    );
    data.profile.saveResults.add(
      const ProfileDataFailure(ProfileFailureKind.conflict),
    );
    await _openProfile(tester, auth, data);
    await _tapEdit(tester);
    await tester.enterText(
      find.byKey(const Key('profile_display_name')),
      'Conflict Draft',
    );
    await tester.ensureVisible(find.text('Save changes'));
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Reload latest profile'), findsWidgets);
    expect(find.textContaining('Cancel and reopen Profile'), findsNothing);
    expect(find.byKey(const Key('profile_reload_latest')), findsOneWidget);
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('profile_display_name')))
          .controller!
          .text,
      'Conflict Draft',
    );
  });

  testWidgets(
    'responsive profile header adapts across widths, text scales, and themes',
    (tester) async {
      final auth = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
        accountProfile: const AuthAccountProfile(
          email: 'alexandria.morgan@example.com',
          fullName: 'Alexandria Morgan-Bennett',
        ),
      );
      final data = FakeProfileRepositories(
        existingProfile: existingPersonalProfile(
          fullName: 'Alexandria Morgan-Bennett',
        ),
        existingFitnessProfile: existingFitnessProfile(),
      );
      final controller = AuthSessionController(auth);
      await controller.start();
      addTearDown(controller.dispose);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1;

      const cases =
          <
            ({
              double width,
              double scale,
              bool dark,
              bool expectStackedEdit,
              bool expectAvatarStacked,
            })
          >[
            (
              width: 320,
              scale: 1.0,
              dark: false,
              expectStackedEdit: true,
              expectAvatarStacked: false,
            ),
            (
              width: 320,
              scale: 1.5,
              dark: false,
              expectStackedEdit: true,
              expectAvatarStacked: true,
            ),
            (
              width: 320,
              scale: 2.0,
              dark: true,
              expectStackedEdit: true,
              expectAvatarStacked: true,
            ),
            (
              width: 360,
              scale: 1.0,
              dark: true,
              expectStackedEdit: false,
              expectAvatarStacked: false,
            ),
            (
              width: 360,
              scale: 1.5,
              dark: false,
              expectStackedEdit: true,
              expectAvatarStacked: true,
            ),
            (
              width: 360,
              scale: 2.0,
              dark: true,
              expectStackedEdit: true,
              expectAvatarStacked: true,
            ),
            (
              width: 400,
              scale: 1.0,
              dark: false,
              expectStackedEdit: false,
              expectAvatarStacked: false,
            ),
            (
              width: 400,
              scale: 1.5,
              dark: true,
              expectStackedEdit: true,
              expectAvatarStacked: false,
            ),
            (
              width: 400,
              scale: 2.0,
              dark: false,
              expectStackedEdit: true,
              expectAvatarStacked: false,
            ),
            (
              width: 720,
              scale: 1.0,
              dark: true,
              expectStackedEdit: false,
              expectAvatarStacked: false,
            ),
          ];

      for (final c in cases) {
        final label = 'w=${c.width}, s=${c.scale}, dark=${c.dark}';
        tester.view.physicalSize = Size(c.width, 900);
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              theme: c.dark ? AppTheme.dark : AppTheme.light,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(c.scale)),
                child: child!,
              ),
              home: AuthRepositoryScope(
                repository: auth,
                sessionController: controller,
                child: ProfileRepositoryScope(
                  repositories: data.bundle,
                  child: Scaffold(body: ProfilePage(key: UniqueKey())),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull, reason: label);
        expect(
          find.byKey(const Key('profile_header_avatar')),
          findsOneWidget,
          reason: label,
        );
        expect(
          find.text('Alexandria Morgan-Bennett'),
          findsWidgets,
          reason: label,
        );
        expect(
          find.text('alexandria.morgan@example.com'),
          findsOneWidget,
          reason: label,
        );
        expect(find.byTooltip('Edit profile'), findsOneWidget, reason: label);

        final editFinder = find.byKey(const Key('profile_edit'));
        final editSize = tester.getSize(editFinder);
        expect(editSize.width, greaterThanOrEqualTo(48), reason: label);
        expect(editSize.height, greaterThanOrEqualTo(48), reason: label);

        final avatarBottom = tester
            .getBottomLeft(find.byKey(const Key('profile_header_avatar')))
            .dy;
        final nameTop = tester
            .getTopLeft(find.byKey(const Key('profile_header_name')))
            .dy;
        final emailBottom = tester
            .getBottomLeft(find.byKey(const Key('profile_header_email')))
            .dy;
        final editTop = tester.getTopLeft(editFinder).dy;

        if (c.expectStackedEdit) {
          expect(editTop, greaterThanOrEqualTo(emailBottom), reason: label);
          expect(
            find.descendant(
              of: editFinder,
              matching: find.text('Edit profile'),
            ),
            findsOneWidget,
            reason: label,
          );
        } else {
          expect(editTop, lessThan(emailBottom), reason: label);
          if (c.width >= 720) {
            expect(
              find.descendant(
                of: editFinder,
                matching: find.text('Edit profile'),
              ),
              findsOneWidget,
              reason: label,
            );
          } else {
            expect(
              find.descendant(
                of: editFinder,
                matching: find.text('Edit profile'),
              ),
              findsNothing,
              reason: label,
            );
          }
        }
        if (c.expectAvatarStacked) {
          expect(nameTop, greaterThanOrEqualTo(avatarBottom), reason: label);
        } else {
          expect(nameTop, lessThan(avatarBottom), reason: label);
        }
      }

      // Edit action remains functional at narrow dark 2.0x configuration.
      tester.view.physicalSize = const Size(320, 640);
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.dark,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(2.0)),
              child: child!,
            ),
            home: AuthRepositoryScope(
              repository: auth,
              sessionController: controller,
              child: ProfileRepositoryScope(
                repositories: data.bundle,
                child: Scaffold(body: ProfilePage(key: UniqueKey())),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _tapEdit(tester);
      expect(find.byKey(const Key('profile_display_name')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Profile orders user info before consolidated navigation group and Sign out',
    (tester) async {
      final auth = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
      );
      final data = FakeProfileRepositories(
        existingProfile: existingPersonalProfile(),
        existingFitnessProfile: existingFitnessProfile(),
      );
      await _openProfile(tester, auth, data);

      double topY(Finder finder) => tester.getTopLeft(finder).dy;

      final headerY = topY(find.byKey(const Key('profile_header_name')));
      final personalY = topY(find.text('Personal information'));
      final fitnessY = topY(find.text('Fitness details'));
      final navHeaderY = topY(find.text('Goals and settings'));
      final settingsY = topY(find.byKey(const Key('profile_open_settings')));
      final nutritionY = topY(
        find.byKey(const Key('profile_open_nutrition_goals')),
      );
      final weightY = topY(
        find.byKey(const Key('profile_open_weight_management')),
      );
      final fitnessGoalsY = topY(find.byKey(const Key('open_fitness_goals')));
      final accountY = topY(find.text('Account'));
      final signOutY = topY(find.byKey(const Key('profile_sign_out')));

      expect(headerY, lessThan(personalY));
      expect(personalY, lessThan(fitnessY));
      expect(fitnessY, lessThan(navHeaderY));
      expect(navHeaderY, lessThan(settingsY));
      expect(settingsY, lessThan(nutritionY));
      expect(nutritionY, lessThan(weightY));
      expect(weightY, lessThan(fitnessGoalsY));
      expect(fitnessGoalsY, lessThan(accountY));
      expect(accountY, lessThan(signOutY));

      // All four navigation destinations share one single AppCard with dividers.
      final navCardFinder = find.ancestor(
        of: find.byKey(const Key('profile_open_settings')),
        matching: find.byType(AppCard),
      );
      expect(navCardFinder, findsOneWidget);
      final navCardElement = tester.element(navCardFinder);
      for (final key in const [
        Key('profile_open_nutrition_goals'),
        Key('profile_open_weight_management'),
        Key('open_fitness_goals'),
      ]) {
        expect(
          tester.element(
            find.ancestor(of: find.byKey(key), matching: find.byType(AppCard)),
          ),
          same(navCardElement),
        );
      }
      final navDividers = tester
          .widgetList<Divider>(
            find.descendant(of: navCardFinder, matching: find.byType(Divider)),
          )
          .toList();
      expect(navDividers, hasLength(3));
      for (final divider in navDividers) {
        expect(divider.indent, 56);
      }
      // Sign out remains outside the navigation group.
      expect(
        find.descendant(
          of: navCardFinder,
          matching: find.byKey(const Key('profile_sign_out')),
        ),
        findsNothing,
      );
    },
  );

  testWidgets(
    'consolidated navigation tiles meet 48x48 targets and expose button semantics',
    (tester) async {
      final auth = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
      );
      final data = FakeProfileRepositories(
        existingProfile: existingPersonalProfile(),
        existingFitnessProfile: existingFitnessProfile(),
      );
      await _openProfile(tester, auth, data);

      const expected = <({Key key, String title, String subtitle})>[
        (
          key: Key('profile_open_settings'),
          title: 'Settings',
          subtitle: 'Appearance, notifications, privacy, and account',
        ),
        (
          key: Key('profile_open_nutrition_goals'),
          title: 'Daily nutrition goals',
          subtitle: 'Calorie and macro targets for daily nutrition progress',
        ),
        (
          key: Key('profile_open_weight_management'),
          title: 'Weight management',
          subtitle: 'Weight records and target, separate from Profile weight',
        ),
        (
          key: Key('open_fitness_goals'),
          title: 'Fitness goals and targets',
          subtitle: 'Fitness goal, weight, calorie, and macro targets',
        ),
      ];

      final semantics = tester.ensureSemantics();
      try {
        for (final item in expected) {
          final finder = find.byKey(item.key);
          await tester.ensureVisible(finder);
          final size = tester.getSize(finder);
          expect(size.width, greaterThanOrEqualTo(48));
          expect(size.height, greaterThanOrEqualTo(48));

          final nodeData = tester.getSemantics(finder).getSemanticsData();
          expect(nodeData.flagsCollection.isButton, isTrue);
          expect(nodeData.flagsCollection.isEnabled.name, 'isTrue');
          expect(nodeData.label, '${item.title}. ${item.subtitle}');
          expect(nodeData.hasAction(SemanticsAction.tap), isTrue);

          // Avoid nested buttons or cards inside navigation rows.
          expect(
            find.descendant(
              of: finder,
              matching: find.byType(ButtonStyleButton),
            ),
            findsNothing,
          );
          expect(
            find.descendant(of: finder, matching: find.byType(Card)),
            findsNothing,
          );
        }
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'Weight management and Settings shortcuts open their destinations',
    (tester) async {
      final auth = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
      );
      final data = FakeProfileRepositories(
        existingProfile: existingPersonalProfile(),
        existingFitnessProfile: existingFitnessProfile(),
      );
      final controller = AuthSessionController(auth);
      await controller.start();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: AuthRepositoryScope(
              repository: auth,
              sessionController: controller,
              child: ProfileRepositoryScope(
                repositories: data.bundle,
                child: WeightRepositoryScope(
                  repositories: WeightRepositories(
                    records: _TestWeightRecords(),
                    goals: _TestWeightGoals(),
                  ),
                  child: const Scaffold(body: ProfilePage()),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(
        find.byKey(const Key('profile_open_weight_management')),
      );
      await tester.tap(find.byKey(const Key('profile_open_weight_management')));
      await tester.pumpAndSettle();
      expect(find.byType(WeightManagementPage), findsOneWidget);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.byType(ProfilePage), findsOneWidget);

      await tester.ensureVisible(
        find.byKey(const Key('profile_open_settings')),
      );
      await tester.tap(find.byKey(const Key('profile_open_settings')));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsPage), findsOneWidget);
    },
  );

  testWidgets(
    'formats date of birth with MaterialLocalizations while keeping label visible',
    (tester) async {
      final birthDate = DateTime.utc(1994, 5, 14);
      final auth = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
      );
      final data = FakeProfileRepositories(
        existingProfile: PersonalProfile(
          userId: fakeProfileUserId,
          fullName: 'Alex Morgan',
          dateOfBirth: birthDate,
          preferredMeasurementUnit: MeasurementSystem.metric,
          heightCm: 180,
        ),
        existingFitnessProfile: existingFitnessProfile(),
      );
      await _openProfile(tester, auth, data);

      final context = tester.element(find.byType(ProfilePage));
      final formatted = MaterialLocalizations.of(context)
          .formatMediumDate(DateTime(1994, 5, 14));
      expect(find.text('Date of birth'), findsOneWidget);
      expect(find.text(formatted), findsOneWidget);
      expect(find.text('1994-05-14'), findsNothing);

      await _tapEdit(tester);
      final birthFinder = find.byKey(const Key('profile_birth_date'));
      expect(
        find.descendant(of: birthFinder, matching: find.byType(InputDecorator)),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: birthFinder,
          matching: find.text('Date of birth (optional)'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: birthFinder, matching: find.text(formatted)),
        findsOneWidget,
      );
      expect(find.byKey(const Key('profile_clear_birth_date')), findsOneWidget);
      final birthSize = tester.getSize(birthFinder);
      expect(birthSize.height, greaterThanOrEqualTo(48));

      await tester.ensureVisible(
        find.byKey(const Key('profile_clear_birth_date')),
      );
      await tester.tap(find.byKey(const Key('profile_clear_birth_date')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('profile_clear_birth_date')), findsNothing);
      expect(
        find.descendant(of: birthFinder, matching: find.text(formatted)),
        findsNothing,
      );
    },
  );

  testWidgets(
    'numeric fields show unit suffixes, helper text, and Full name counter',
    (tester) async {
      final auth = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
      );
      final data = FakeProfileRepositories(
        existingProfile: existingPersonalProfile(fullName: 'Alex Morgan'),
        existingFitnessProfile: existingFitnessProfile(),
      );
      await _openProfile(tester, auth, data);
      await _tapEdit(tester);

      // Full name character counter reflects 80-character limit.
      expect(
        find.byKey(const Key('profile_display_name_counter')),
        findsOneWidget,
      );
      expect(find.text('11/80 characters'), findsOneWidget);
      final nameDec = tester
          .widget<TextField>(
            find.descendant(
              of: find.byKey(const Key('profile_display_name')),
              matching: find.byType(TextField),
            ),
          )
          .decoration!;
      expect(nameDec.helperMaxLines, 4);
      await tester.enterText(
        find.byKey(const Key('profile_display_name')),
        'Jordan Lee',
      );
      await tester.pump();
      expect(find.text('10/80 characters'), findsOneWidget);

      // Metric height shows cm suffix and valid range helper text.
      final heightDec = tester
          .widget<TextField>(
            find.descendant(
              of: find.byKey(const Key('profile_height')),
              matching: find.byType(TextField),
            ),
          )
          .decoration!;
      expect(heightDec.suffixText, 'cm');
      expect(heightDec.helperText, contains('99,999.99 cm'));
      expect(heightDec.helperMaxLines, 4);

      // Switch to imperial -> ft / in suffixes and helper text.
      await tester.ensureVisible(find.byKey(const Key('profile_height_unit')));
      await tester.tap(find.byKey(const Key('profile_height_unit')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Feet and inches').last);
      await tester.pumpAndSettle();
      final feetDec = tester
          .widget<TextField>(
            find.descendant(
              of: find.byKey(const Key('profile_height_feet')),
              matching: find.byType(TextField),
            ),
          )
          .decoration!;
      final inchesDec = tester
          .widget<TextField>(
            find.descendant(
              of: find.byKey(const Key('profile_height_inches')),
              matching: find.byType(TextField),
            ),
          )
          .decoration!;
      expect(feetDec.suffixText, 'ft');
      expect(feetDec.helperText, contains('0 or more'));
      expect(inchesDec.suffixText, 'in');
      expect(inchesDec.helperText, contains('less than 12'));

      // Weight kg suffix and helper text, then lb suffix after switching units.
      final kgDec = tester
          .widget<TextField>(
            find.descendant(
              of: find.byKey(const Key('profile_weight')),
              matching: find.byType(TextField),
            ),
          )
          .decoration!;
      expect(kgDec.suffixText, 'kg');
      expect(
        kgDec.helperText,
        'Optional. Enter a value above 0 and up to 9,999,999.99 kg.',
      );

      await tester.ensureVisible(find.byKey(const Key('profile_weight_unit')));
      await tester.tap(find.byKey(const Key('profile_weight_unit')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pounds (lb)').last);
      await tester.pumpAndSettle();
      final lbDec = tester
          .widget<TextField>(
            find.descendant(
              of: find.byKey(const Key('profile_weight')),
              matching: find.byType(TextField),
            ),
          )
          .decoration!;
      expect(lbDec.suffixText, 'lb');
      expect(
        lbDec.helperText,
        'Optional. Enter a value above 0 and up to 9,999,999.99 lb.',
      );
      expect(lbDec.helperText, isNot(contains('stored in kg')));
    },
  );

  testWidgets(
    'validation errors render inside the relevant section with live region',
    (tester) async {
      final auth = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
      );
      final data = FakeProfileRepositories(
        existingProfile: existingPersonalProfile(),
        existingFitnessProfile: existingFitnessProfile(),
      );
      await _openProfile(tester, auth, data);
      await _tapEdit(tester);

      // Invalid Full name displays inline field error without a duplicate banner.
      await tester.enterText(find.byKey(const Key('profile_display_name')), '');
      await tester.ensureVisible(find.byKey(const Key('profile_save_name')));
      await tester.tap(find.byKey(const Key('profile_save_name')));
      await tester.pumpAndSettle();

      final invalidNameField = tester.widget<TextField>(
        find.descendant(
          of: find.byKey(const Key('profile_display_name')),
          matching: find.byType(TextField),
        ),
      );
      expect(
        invalidNameField.decoration?.errorText,
        'Enter a name between 1 and 80 characters.',
      );
      expect(
        find.text('Enter a name between 1 and 80 characters.'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('profile_error')), findsNothing);

      // Typing a valid name clears the inline field error.
      await tester.enterText(
        find.byKey(const Key('profile_display_name')),
        'Alex Morgan',
      );
      await tester.pump();
      final clearedNameField = tester.widget<TextField>(
        find.descendant(
          of: find.byKey(const Key('profile_display_name')),
          matching: find.byType(TextField),
        ),
      );
      expect(clearedNameField.decoration?.errorText, isNull);
      expect(find.byKey(const Key('profile_error')), findsNothing);

      // Invalid weight displays inline field error without a duplicate banner.
      await tester.ensureVisible(find.byKey(const Key('profile_weight')));
      await tester.enterText(find.byKey(const Key('profile_weight')), '-5');
      await tester.ensureVisible(find.byKey(const Key('profile_save_name')));
      await tester.tap(find.byKey(const Key('profile_save_name')));
      await tester.pumpAndSettle();

      final invalidWeightField = tester.widget<TextField>(
        find.descendant(
          of: find.byKey(const Key('profile_weight')),
          matching: find.byType(TextField),
        ),
      );
      expect(invalidWeightField.decoration?.errorText, isNotNull);
      expect(find.byKey(const Key('profile_error')), findsNothing);

      // Entering a valid weight clears the inline error.
      await tester.ensureVisible(find.byKey(const Key('profile_weight')));
      await tester.enterText(find.byKey(const Key('profile_weight')), '72');
      await tester.pump();
      final clearedWeightField = tester.widget<TextField>(
        find.descendant(
          of: find.byKey(const Key('profile_weight')),
          matching: find.byType(TextField),
        ),
      );
      expect(clearedWeightField.decoration?.errorText, isNull);
      expect(find.byKey(const Key('profile_error')), findsNothing);

      // Section save errors render inside the relevant section with live region.
      data.profile.saveResults.add(
        const ProfileDataFailure(ProfileFailureKind.unavailable),
      );
      await tester.ensureVisible(find.byKey(const Key('profile_display_name')));
      await tester.enterText(
        find.byKey(const Key('profile_display_name')),
        'Morgan Alex',
      );
      await tester.ensureVisible(find.byKey(const Key('profile_save_name')));
      await tester.tap(find.byKey(const Key('profile_save_name')));
      await tester.pumpAndSettle();

      final personalCard = find.ancestor(
        of: find.text('Personal information'),
        matching: find.byType(AppCard),
      );
      expect(
        find.descendant(
          of: personalCard,
          matching: find.byKey(const Key('profile_error')),
        ),
        findsOneWidget,
      );
      _expectLiveRegion(tester, find.byKey(const Key('profile_error')));

      data.fitness.saveResults.add(
        const ProfileDataFailure(ProfileFailureKind.unavailable),
      );
      await tester.ensureVisible(find.byKey(const Key('profile_save_name')));
      await tester.tap(find.byKey(const Key('profile_save_name')));
      await tester.pumpAndSettle();

      final fitnessCard = find.ancestor(
        of: find.text('Fitness details'),
        matching: find.byType(AppCard),
      );
      expect(
        find.descendant(
          of: fitnessCard,
          matching: find.byKey(const Key('profile_error')),
        ),
        findsOneWidget,
      );
      _expectLiveRegion(tester, find.byKey(const Key('profile_error')));
    },
  );

  testWidgets(
    'failed reload after conflict keeps unsaved draft, successful reload updates values',
    (tester) async {
      final auth = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
      );
      final data = FakeProfileRepositories(
        existingProfile: existingPersonalProfile(fullName: 'Alex Morgan'),
        existingFitnessProfile: existingFitnessProfile(),
      );
      data.profile.saveResults.add(
        const ProfileDataFailure(ProfileFailureKind.conflict),
      );
      await _openProfile(tester, auth, data);
      await _tapEdit(tester);
      await tester.enterText(
        find.byKey(const Key('profile_display_name')),
        'My Unsaved Draft',
      );
      await tester.ensureVisible(find.byKey(const Key('profile_save_name')));
      await tester.tap(find.byKey(const Key('profile_save_name')));
      await tester.pumpAndSettle();

      // Trigger reload while load fails -> draft must remain preserved.
      data.profile.loadOverride = const ProfileDataFailure(
        ProfileFailureKind.unavailable,
      );
      await tester.ensureVisible(
        find.byKey(const Key('profile_reload_latest')),
      );
      await tester.tap(find.byKey(const Key('profile_reload_latest')));
      await tester.pumpAndSettle();
      expect(find.text('Reload saved profile?'), findsOneWidget);
      await tester.tap(find.text('Reload'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('profile_error')), findsOneWidget);
      expect(
        tester
            .widget<TextFormField>(
              find.byKey(const Key('profile_display_name')),
            )
            .controller!
            .text,
        'My Unsaved Draft',
      );
      expect(find.byKey(const Key('profile_reload_latest')), findsOneWidget);

      // Next reload succeeds -> replaces draft with latest saved profile.
      data.profile.loadOverride = null;
      data.profile.existingProfile = existingPersonalProfile(
        fullName: 'Server Updated Name',
      );
      await tester.ensureVisible(
        find.byKey(const Key('profile_reload_latest')),
      );
      await tester.tap(find.byKey(const Key('profile_reload_latest')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reload'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('profile_display_name')), findsNothing);
      expect(find.text('Server Updated Name'), findsWidgets);
    },
  );

  testWidgets(
    'Account card explains display-name sync and fitness goal matches app terminology',
    (tester) async {
      final auth = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
      );
      final data = FakeProfileRepositories(
        existingProfile: existingPersonalProfile(),
        existingFitnessProfile: FitnessProfile(
          userId: fakeProfileUserId,
          preferredWeightUnit: WeightUnit.kg,
          goalCategory: FitnessGoalCategory.improveGeneralFitness,
        ),
      );
      final refreshVersion = ValueNotifier(0);
      addTearDown(refreshVersion.dispose);
      await _openProfile(tester, auth, data, refreshVersion: refreshVersion);

      final noteFinder = find.byKey(const Key('profile_account_name_note'));
      expect(noteFinder, findsOneWidget);
      expect(
        find.descendant(
          of: noteFinder,
          matching: find.byIcon(Icons.arrow_forward_rounded),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('→'), findsNothing);
      final noteSemantics = tester.ensureSemantics();
      try {
        expect(
          tester.getSemantics(noteFinder).getSemanticsData().label,
          'Synchronized automatically from Personal information to Full name.',
        );
      } finally {
        noteSemantics.dispose();
      }
      expect(find.text('Improve general fitness'), findsOneWidget);
      expect(
        find.byKey(const Key('profile_weight_legacy_notice')),
        findsOneWidget,
      );

      // Unset fitness details consistently display 'Not set' in view and edit modes.
      data.fitness.existingProfile = FitnessProfile(
        userId: fakeProfileUserId,
        preferredWeightUnit: WeightUnit.kg,
      );
      refreshVersion.value++;
      await tester.pumpAndSettle();
      final fitnessCardView = find.ancestor(
        of: find.text('Fitness details'),
        matching: find.byType(AppCard),
      );
      expect(
        find.descendant(of: fitnessCardView, matching: find.text('Not set')),
        findsNWidgets(4),
      );
      expect(
        find.descendant(
          of: fitnessCardView,
          matching: find.text('Not provided'),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: fitnessCardView,
          matching: find.text('Weight unit preference'),
        ),
        findsOneWidget,
      );

      await _tapEdit(tester);
      final fitnessCardEdit = find.ancestor(
        of: find.text('Fitness details'),
        matching: find.byType(AppCard),
      );
      expect(
        find.descendant(of: fitnessCardEdit, matching: find.text('Not set')),
        findsWidgets,
      );
      expect(
        find.descendant(
          of: fitnessCardEdit,
          matching: find.text('Not provided'),
        ),
        findsNothing,
      );
      expect(
        find.byKey(const Key('profile_weight_legacy_notice')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'read-only info hierarchy, Fitness Details order, and notice placement are consistent',
    (tester) async {
      final auth = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
      );
      final data = FakeProfileRepositories(
        existingProfile: existingPersonalProfile(),
        existingFitnessProfile: existingFitnessProfile(),
      );
      await _openProfile(tester, auth, data);

      final theme = AppTheme.light;
      final nameLabel = tester.widget<Text>(find.text('Full name'));
      final nameValue = tester.widget<Text>(
        find.descendant(
          of: find.ancestor(
            of: find.text('Personal information'),
            matching: find.byType(AppCard),
          ),
          matching: find.text('Alex Morgan'),
        ),
      );
      final unsetValues = tester
          .widgetList<Text>(find.text('Not provided'))
          .toList();
      expect(unsetValues, hasLength(2));
      expect(nameLabel.style?.fontSize, theme.textTheme.bodySmall?.fontSize);
      expect(nameLabel.style?.color, theme.colorScheme.onSurfaceVariant);
      expect(nameValue.style?.fontSize, theme.textTheme.bodyLarge?.fontSize);
      expect(nameValue.style?.color, theme.colorScheme.onSurface);
      for (final unsetValue in unsetValues) {
        expect(unsetValue.style?.fontStyle, FontStyle.italic);
        expect(unsetValue.style?.color, theme.colorScheme.onSurfaceVariant);
      }

      final accountCard = find.ancestor(
        of: find.text('Account'),
        matching: find.byType(AppCard),
      );
      expect(
        tester.widget<AppCard>(accountCard).padding,
        const EdgeInsets.all(AppSpacing.md),
      );
      // When synced with Personal information, the redundant name is omitted.
      expect(
        find.descendant(
          of: accountCard,
          matching: find.text('Account display name'),
        ),
        findsNothing,
      );
      expect(
        find.descendant(of: accountCard, matching: find.text('Alex Morgan')),
        findsNothing,
      );
      expect(
        find.descendant(
          of: accountCard,
          matching: find.byKey(const Key('profile_account_name_note')),
        ),
        findsOneWidget,
      );

      // Weight unit preference remains visible even when a weight value exists.
      final fitnessCard = find.ancestor(
        of: find.text('Fitness details'),
        matching: find.byType(AppCard),
      );
      expect(
        find.descendant(
          of: fitnessCard,
          matching: find.text('Weight unit preference'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: fitnessCard, matching: find.text('75 kg')),
        findsOneWidget,
      );

      // Plain-language notice sits below weight and above Activity level.
      final noticeFinder = find.byKey(
        const Key('profile_weight_legacy_notice'),
      );
      final noticeText = tester.widget<Text>(
        find.descendant(of: noticeFinder, matching: find.byType(Text)),
      );
      expect(noticeText.data, isNot(contains('Legacy')));
      expect(noticeText.data, contains('separate from Weight management'));
      expect(noticeText.data, contains('not synchronized'));

      double topY(Finder f) => tester.getTopLeft(f).dy;
      double leftX(Finder f) => tester.getTopLeft(f).dx;
      expect(topY(find.text('Profile weight')), lessThan(topY(noticeFinder)));
      expect(topY(noticeFinder), lessThan(topY(find.text('Activity level'))));
      expect(
        topY(find.text('Activity level')),
        equals(topY(find.text('Fitness experience'))),
      );
      expect(
        leftX(find.text('Activity level')),
        lessThan(leftX(find.text('Fitness experience'))),
      );
      expect(
        topY(find.text('Fitness experience')),
        lessThan(topY(find.text('Fitness goal'))),
      );

      // Edit mode matches view-mode labels, order, and notice placement.
      await _tapEdit(tester);
      final editNotice = find.byKey(const Key('profile_weight_legacy_notice'));
      final editNoticeText = tester.widget<Text>(
        find.descendant(of: editNotice, matching: find.byType(Text)),
      );
      expect(editNoticeText.data, isNot(contains('Legacy')));
      expect(editNoticeText.data, contains('do not update Weight management'));
      expect(
        topY(find.byKey(const Key('profile_weight'))),
        lessThan(topY(find.byKey(const Key('profile_weight_unit')))),
      );
      expect(
        topY(find.byKey(const Key('profile_weight_unit'))),
        lessThan(topY(editNotice)),
      );
      expect(
        topY(editNotice),
        lessThan(topY(find.byKey(const Key('profile_activity')))),
      );
      expect(
        topY(find.byKey(const Key('profile_activity'))),
        lessThan(topY(find.byKey(const Key('profile_experience')))),
      );
      expect(
        topY(find.byKey(const Key('profile_experience'))),
        lessThan(topY(find.byKey(const Key('profile_goal')))),
      );
    },
  );

  testWidgets(
    'fitness dropdown edits clear stale save errors while preserving drafts and conflict recovery',
    (tester) async {
      final auth = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
      );
      final data = FakeProfileRepositories(
        existingProfile: existingPersonalProfile(),
        existingFitnessProfile: existingFitnessProfile(),
      );
      data.fitness.saveResults.add(
        const ProfileDataFailure(ProfileFailureKind.unavailable),
      );
      await _openProfile(tester, auth, data);
      await _tapEdit(tester);

      await tester.ensureVisible(find.byKey(const Key('profile_weight')));
      await tester.enterText(find.byKey(const Key('profile_weight')), '80');
      await tester.ensureVisible(find.byKey(const Key('profile_save_name')));
      await tester.tap(find.byKey(const Key('profile_save_name')));
      await tester.pumpAndSettle();

      // Save failed -> error banner appears and draft weight stays '80'.
      expect(find.byKey(const Key('profile_error')), findsOneWidget);
      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('profile_weight')))
            .controller!
            .text,
        '80',
      );

      // Changing Activity level clears stale non-conflict error banner.
      await tester.ensureVisible(find.byKey(const Key('profile_activity')));
      await tester.tap(find.byKey(const Key('profile_activity')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Very active').last);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('profile_error')), findsNothing);

      // Test Fitness experience clears stale error.
      data.fitness.saveResults.add(
        const ProfileDataFailure(ProfileFailureKind.unavailable),
      );
      await tester.ensureVisible(find.byKey(const Key('profile_save_name')));
      await tester.tap(find.byKey(const Key('profile_save_name')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('profile_error')), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('profile_experience')));
      await tester.tap(find.byKey(const Key('profile_experience')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Advanced').last);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('profile_error')), findsNothing);

      // Test Fitness goal clears stale error.
      data.fitness.saveResults.add(
        const ProfileDataFailure(ProfileFailureKind.unavailable),
      );
      await tester.ensureVisible(find.byKey(const Key('profile_save_name')));
      await tester.tap(find.byKey(const Key('profile_save_name')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('profile_error')), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('profile_goal')));
      await tester.tap(find.byKey(const Key('profile_goal')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gain muscle').last);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('profile_error')), findsNothing);

      // Conflict failure keeps its banner and Reload latest profile button.
      data.fitness.saveResults.add(
        const ProfileDataFailure(ProfileFailureKind.conflict),
      );
      await tester.ensureVisible(find.byKey(const Key('profile_save_name')));
      await tester.tap(find.byKey(const Key('profile_save_name')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('profile_error')), findsOneWidget);
      expect(find.byKey(const Key('profile_reload_latest')), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('profile_goal')));
      await tester.tap(find.byKey(const Key('profile_goal')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lose weight').last);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('profile_error')), findsOneWidget);
      expect(find.byKey(const Key('profile_reload_latest')), findsOneWidget);
    },
  );

  testWidgets(
    'section headings expose header semantics and action buttons meet 48x48 targets',
    (tester) async {
      final auth = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
      );
      final data = FakeProfileRepositories(
        existingProfile: existingPersonalProfile(),
        existingFitnessProfile: existingFitnessProfile(),
      );
      await _openProfile(tester, auth, data);

      final semantics = tester.ensureSemantics();
      try {
        for (final title in const [
          'Your profile',
          'Personal information',
          'Fitness details',
          'Goals and settings',
          'Account',
        ]) {
          final finder = find.text(title);
          expect(finder, findsOneWidget);
          expect(
            tester
                .getSemantics(finder)
                .getSemanticsData()
                .flagsCollection
                .isHeader,
            isTrue,
            reason: 'Expected header semantics for "$title"',
          );
        }
      } finally {
        semantics.dispose();
      }

      // Page title > Section headings > Card subsection titles.
      final theme = AppTheme.light;
      expect(
        tester.widget<Text>(find.text('Profile')).style?.fontSize,
        theme.textTheme.headlineSmall?.fontSize,
      );
      expect(
        tester.widget<Text>(find.text('Your profile')).style?.fontSize,
        theme.textTheme.titleLarge?.fontSize,
      );
      expect(
        tester.widget<Text>(find.text('Goals and settings')).style?.fontSize,
        theme.textTheme.titleLarge?.fontSize,
      );
      for (final cardTitle in const [
        'Personal information',
        'Fitness details',
        'Account',
      ]) {
        expect(
          tester.widget<Text>(find.text(cardTitle)).style?.fontSize,
          theme.textTheme.titleMedium?.fontSize,
        );
      }

      final signOutSize = tester.getSize(
        find.byKey(const Key('profile_sign_out')),
      );
      expect(signOutSize.width, greaterThanOrEqualTo(48));
      expect(signOutSize.height, greaterThanOrEqualTo(48));

      await _tapEdit(tester);
      for (final key in const [
        Key('profile_cancel_edit'),
        Key('profile_save_name'),
        Key('profile_sign_out'),
      ]) {
        await tester.ensureVisible(find.byKey(key));
        final size = tester.getSize(find.byKey(key));
        expect(size.width, greaterThanOrEqualTo(48));
        expect(size.height, greaterThanOrEqualTo(48));
      }
    },
  );

  testWidgets(
    'imperial Feet and Inches stack narrowly, fit side-by-side when wide, and long names/emails do not overflow',
    (tester) async {
      final auth = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
        initialUserId: fakeProfileUserId,
        accountProfile: const AuthAccountProfile(
          email: 'alexandria.morgan.bennett.very.long.email@fitness-tracker.example.com',
          fullName: 'Alexandria Catherine Morgan-Bennett-Fitzwilliam III',
        ),
      );
      final data = FakeProfileRepositories(
        existingProfile: PersonalProfile(
          userId: fakeProfileUserId,
          fullName: 'Alexandria Catherine Morgan-Bennett-Fitzwilliam III',
          preferredMeasurementUnit: MeasurementSystem.imperial,
          heightCm: 175.26,
        ),
        existingFitnessProfile: existingFitnessProfile(),
      );

      // 320px at 2.0x scale: long name/email wrap cleanly and Feet/Inches stack vertically.
      await _openProfile(
        tester,
        auth,
        data,
        size: const Size(320, 720),
        textScale: 2.0,
      );
      expect(tester.takeException(), isNull);
      await _tapEdit(tester);
      await tester.ensureVisible(find.byKey(const Key('profile_height_feet')));
      await tester.ensureVisible(
        find.byKey(const Key('profile_height_inches')),
      );
      expect(tester.takeException(), isNull);
      expect(
        tester.getBottomLeft(find.byKey(const Key('profile_height_feet'))).dy,
        lessThanOrEqualTo(
          tester.getTopLeft(find.byKey(const Key('profile_height_inches'))).dy,
        ),
      );

      // 400px at 1.0x scale: Feet and Inches render side-by-side on the same row.
      await _openProfile(
        tester,
        auth,
        data,
        size: const Size(400, 900),
        textScale: 1.0,
      );
      await _tapEdit(tester);
      await tester.ensureVisible(find.byKey(const Key('profile_height_feet')));
      expect(
        tester.getTopLeft(find.byKey(const Key('profile_height_feet'))).dy,
        equals(
          tester.getTopLeft(find.byKey(const Key('profile_height_inches'))).dy,
        ),
      );
    },
  );

  testWidgets(
    'scroll view dismisses keyboard on drag and explains locked navigation',
    (tester) async {
      final auth = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
      );
      final data = FakeProfileRepositories(
        existingProfile: existingPersonalProfile(),
        existingFitnessProfile: existingFitnessProfile(),
      );
      await _openProfile(tester, auth, data);

      expect(
        find.byKey(const Key('profile_navigation_locked_note')),
        findsNothing,
      );
      final scrollView = tester.widget<SingleChildScrollView>(
        find.byKey(const Key('profile_scroll')),
      );
      expect(
        scrollView.keyboardDismissBehavior,
        ScrollViewKeyboardDismissBehavior.onDrag,
      );

      await _tapEdit(tester);
      expect(
        find.byKey(const Key('profile_navigation_locked_note')),
        findsOneWidget,
      );
      expect(
        find.text('Save or cancel your edits to open these pages.'),
        findsOneWidget,
      );

      // Draft survives drag-scrolling across the form.
      await tester.enterText(
        find.byKey(const Key('profile_display_name')),
        'Scroll Draft Name',
      );
      await tester.drag(
        find.byKey(const Key('profile_scroll')),
        const Offset(0, -300),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextFormField>(
              find.byKey(const Key('profile_display_name')),
            )
            .controller!
            .text,
        'Scroll Draft Name',
      );
    },
  );

  testWidgets(
    'background refresh keeps existing content visible without full-page spinner',
    (tester) async {
      final pendingRefresh = Completer<ProfileDataResult<PersonalProfile?>>();
      final auth = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
      );
      final data = FakeProfileRepositories(
        existingProfile: existingPersonalProfile(fullName: 'Alex Morgan'),
        existingFitnessProfile: existingFitnessProfile(),
      );
      final gatedProfile = _GatedProfileRepository(data.profile);
      final bundle = ProfileDataRepositories(
        profile: gatedProfile,
        fitnessProfile: data.fitness,
        fitnessTargets: data.targets,
      );
      final refreshVersion = ValueNotifier(0);
      addTearDown(refreshVersion.dispose);

      final controller = AuthSessionController(auth);
      await controller.start();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: AuthRepositoryScope(
              repository: auth,
              sessionController: controller,
              child: ProfileRepositoryScope(
                repositories: bundle,
                child: Scaffold(
                  body: ValueListenableBuilder<int>(
                    valueListenable: refreshVersion,
                    builder: (context, version, _) =>
                        ProfilePage(refreshVersion: version),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Alex Morgan'), findsWidgets);

      // Gate the next background refresh load.
      final refreshingRepo = _GatedProfileRepository(
        data.profile,
        pendingLoad: pendingRefresh,
      );
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: AuthRepositoryScope(
              repository: auth,
              sessionController: controller,
              child: ProfileRepositoryScope(
                repositories: ProfileDataRepositories(
                  profile: refreshingRepo,
                  fitnessProfile: data.fitness,
                  fitnessTargets: data.targets,
                ),
                child: Scaffold(
                  body: ValueListenableBuilder<int>(
                    valueListenable: refreshVersion,
                    builder: (context, version, _) =>
                        ProfilePage(refreshVersion: version),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      data.profile.existingProfile = existingPersonalProfile(
        fullName: 'Alex Updated',
      );
      refreshVersion.value++;
      await tester.pump();

      expect(find.byKey(const Key('profile_refreshing')), findsOneWidget);
      expect(find.byKey(const Key('profile_loading')), findsNothing);
      expect(find.text('Alex Morgan'), findsWidgets);
      expect(find.text('Personal information'), findsOneWidget);

      pendingRefresh.complete(ProfileDataSuccess(data.profile.existingProfile));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('profile_refreshing')), findsNothing);
      expect(find.text('Alex Updated'), findsWidgets);
    },
  );

  testWidgets(
    'returning from FitnessGoalsPage refreshes ProfilePage state and prevents stale updatedAt conflicts',
    (tester) async {
      final initialUpdatedAt = DateTime.utc(2026, 1, 1, 10);
      final auth = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
      );
      final data = FakeProfileRepositories(
        existingProfile: existingPersonalProfile(),
        existingFitnessProfile: FitnessProfile(
          userId: fakeProfileUserId,
          currentWeightKg: 75,
          preferredWeightUnit: WeightUnit.kg,
          activityLevel: ActivityLevel.moderatelyActive,
          experienceLevel: FitnessExperience.beginner,
          goalCategory: FitnessGoalCategory.maintainWeight,
          createdAt: initialUpdatedAt,
          updatedAt: initialUpdatedAt,
        ),
      );
      final versionedFitness = _VersionedFitnessProfileRepository(data.fitness);
      final bundle = ProfileDataRepositories(
        profile: data.profile,
        fitnessProfile: versionedFitness,
        fitnessTargets: data.targets,
      );
      final controller = AuthSessionController(auth);
      await controller.start();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        AuthRepositoryScope(
          repository: auth,
          sessionController: controller,
          child: ProfileRepositoryScope(
            repositories: bundle,
            child: _reducedMotionApp(
              const MaterialApp(home: Scaffold(body: ProfilePage())),
            ),
          ),
        ),
      );
      await _pumpSettleSafe(tester);
      expect(find.text('75 kg'), findsOneWidget);
      expect(find.text('Maintain weight'), findsOneWidget);
      expect(data.profile.loadCalls, 1);

      await tester.ensureVisible(find.byKey(const Key('open_fitness_goals')));
      await tester.tap(find.byKey(const Key('open_fitness_goals')));
      await _pumpSettleSafe(tester);
      expect(find.byType(FitnessGoalsPage), findsOneWidget);
      expect(data.profile.loadCalls, 1);

      await tester.ensureVisible(find.byKey(const Key('goals_edit')));
      await tester.tap(find.byKey(const Key('goals_edit')));
      await _pumpSettleSafe(tester);
      await tester.ensureVisible(find.byKey(const Key('goal_category')));
      await tester.tap(find.byKey(const Key('goal_category')));
      await _pumpSettleSafe(tester);
      await tester.tap(find.text('Gain muscle').last);
      await _pumpSettleSafe(tester);
      await tester.enterText(find.byKey(const Key('current_weight')), '80');
      await tester.ensureVisible(find.byKey(const Key('goals_save')));
      await tester.tap(find.byKey(const Key('goals_save')));
      await _pumpSettleSafe(tester);
      expect(find.text('Fitness goals and targets saved.'), findsOneWidget);
      expect(data.profile.loadCalls, 1);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.byType(FitnessGoalsPage), findsNothing);
      expect(data.profile.loadCalls, 2);
      final fitnessCard = find.ancestor(
        of: find.text('Fitness details'),
        matching: find.byType(AppCard),
      );
      expect(
        find.descendant(of: fitnessCard, matching: find.text('80 kg')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: fitnessCard, matching: find.text('Gain muscle')),
        findsOneWidget,
      );

      await _tapEdit(tester);
      await tester.ensureVisible(find.byKey(const Key('profile_activity')));
      await tester.tap(find.byKey(const Key('profile_activity')));
      await _pumpSettleSafe(tester);
      await tester.tap(find.text('Very active').last);
      await _pumpSettleSafe(tester);
      await tester.ensureVisible(find.text('Save changes'));
      await tester.tap(find.text('Save changes'));
      await _pumpSettleSafe(tester);

      expect(find.byKey(const Key('profile_error')), findsNothing);
      expect(find.text('Profile changes saved.'), findsOneWidget);
      expect(find.text('Very active'), findsOneWidget);
      expect(find.text('80 kg'), findsOneWidget);
      expect(find.text('Gain muscle'), findsOneWidget);
    },
  );

  testWidgets(
    'returning from Daily nutrition goals and Weight management refreshes ProfilePage only after return',
    (tester) async {
      final auth = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
      );
      final data = FakeProfileRepositories(
        existingProfile: existingPersonalProfile(fullName: 'Alex Morgan'),
        existingFitnessProfile: existingFitnessProfile(),
      );
      final controller = AuthSessionController(auth);
      await controller.start();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        AuthRepositoryScope(
          repository: auth,
          sessionController: controller,
          child: ProfileRepositoryScope(
            repositories: data.bundle,
            child: WeightRepositoryScope(
              repositories: WeightRepositories(
                records: _TestWeightRecords(),
                goals: _TestWeightGoals(),
              ),
              child: _reducedMotionApp(
                const MaterialApp(home: Scaffold(body: ProfilePage())),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(data.profile.loadCalls, 1);
      expect(data.fitness.loadCalls, 1);

      await tester.ensureVisible(
        find.byKey(const Key('profile_open_nutrition_goals')),
      );
      await tester.tap(find.byKey(const Key('profile_open_nutrition_goals')));
      await tester.pumpAndSettle();
      expect(find.byType(NutritionGoalsPage), findsOneWidget);
      expect(data.profile.loadCalls, 1);
      expect(data.fitness.loadCalls, 1);

      data.profile.existingProfile = existingPersonalProfile(
        fullName: 'Jordan Nutrition',
      );
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(data.profile.loadCalls, 2);
      expect(data.fitness.loadCalls, 2);
      expect(find.text('Jordan Nutrition'), findsWidgets);

      await tester.ensureVisible(
        find.byKey(const Key('profile_open_weight_management')),
      );
      await tester.tap(find.byKey(const Key('profile_open_weight_management')));
      await tester.pumpAndSettle();
      expect(find.byType(WeightManagementPage), findsOneWidget);
      expect(data.profile.loadCalls, 2);
      expect(data.fitness.loadCalls, 2);

      data.profile.existingProfile = existingPersonalProfile(
        fullName: 'Jordan Weight',
      );
      data.fitness.existingProfile = FitnessProfile(
        userId: fakeProfileUserId,
        currentWeightKg: 78,
        preferredWeightUnit: WeightUnit.kg,
        activityLevel: ActivityLevel.moderatelyActive,
        experienceLevel: FitnessExperience.beginner,
        goalCategory: FitnessGoalCategory.maintainWeight,
      );
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(data.profile.loadCalls, 3);
      expect(data.fitness.loadCalls, 3);
      expect(find.text('Jordan Weight'), findsWidgets);
      expect(find.text('78 kg'), findsOneWidget);
    },
  );

  testWidgets(
    'display name sync retries after Auth failure even after reloading ProfilePage and skips redundant Auth updates',
    (tester) async {
      final auth = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
        accountProfile: const AuthAccountProfile(
          email: 'alex@example.com',
          fullName: 'Alex Morgan',
        ),
        profileUpdateResult: const AuthOperationFailed(
          AuthFailure(AuthFailureKind.connectionUnavailable),
        ),
      );
      final data = FakeProfileRepositories(
        existingProfile: existingPersonalProfile(fullName: 'Alex Morgan'),
        existingFitnessProfile: existingFitnessProfile(),
      );
      await _openProfile(tester, auth, data);

      await _tapEdit(tester);
      await tester.enterText(
        find.byKey(const Key('profile_display_name')),
        'Jordan Lee',
      );
      await tester.ensureVisible(find.text('Save changes'));
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();

      expect(data.profile.saveCalls, 1);
      expect(data.profile.existingProfile?.fullName, 'Jordan Lee');
      expect(auth.profileUpdateCalls, 1);
      expect(auth.accountProfile.fullName, 'Alex Morgan');
      expect(
        find.text(
          'Profile details were saved, but account display name was not. Retry to finish updating it.',
        ),
        findsOneWidget,
      );

      // Immediate retry completes the Auth display-name update.
      auth.profileUpdateResult = const AuthOperationSuccess();
      await tester.ensureVisible(find.text('Save changes'));
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();

      expect(auth.profileUpdateCalls, 2);
      expect(auth.accountProfile.fullName, 'Jordan Lee');
      expect(find.text('Display name saved.'), findsOneWidget);

      // Reopening Profile when DB already matches desired name but Auth is stale
      // still detects the mismatch and reconciles Auth cleanly.
      data.profile.existingProfile = existingPersonalProfile(
        fullName: 'Jordan Reconciled',
      );
      await _openProfile(tester, auth, data);
      await _tapEdit(tester);
      await tester.ensureVisible(find.text('Save changes'));
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();

      expect(data.profile.saveCalls, 1);
      expect(auth.profileUpdateCalls, 3);
      expect(auth.accountProfile.fullName, 'Jordan Reconciled');
      expect(find.text('Display name saved.'), findsOneWidget);

      // Editing another field when DB and Auth names already match skips Auth update.
      await _tapEdit(tester);
      await tester.ensureVisible(find.byKey(const Key('profile_activity')));
      await tester.tap(find.byKey(const Key('profile_activity')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Very active').last);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Save changes'));
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();

      expect(auth.profileUpdateCalls, 3);
      expect(find.text('Profile changes saved.'), findsOneWidget);
    },
  );

  testWidgets(
    'height and weight unit round-trips preserve unsaved edits without false warnings',
    (tester) async {
      final auth = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
      );
      final data = FakeProfileRepositories(
        existingProfile: existingPersonalProfile(),
        existingFitnessProfile: existingFitnessProfile(),
      );
      final controller = AuthSessionController(auth);
      await controller.start();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        AuthRepositoryScope(
          repository: auth,
          sessionController: controller,
          child: ProfileRepositoryScope(
            repositories: data.bundle,
            child: _reducedMotionApp(
              MaterialApp(
                theme: AppTheme.light,
                home: Builder(
                  builder: (context) => Scaffold(
                    body: Center(
                      child: ElevatedButton(
                        onPressed: () => Navigator.of(context).push<void>(
                          MaterialPageRoute<void>(
                            builder: (_) => const ProfilePage(),
                          ),
                        ),
                        child: const Text('Go to Profile'),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Go to Profile'));
      await tester.pumpAndSettle();

      // Harmless unit round-trips trigger no false discard dialog.
      await _tapEdit(tester);
      await tester.ensureVisible(find.byKey(const Key('profile_height_unit')));
      await tester.tap(find.byKey(const Key('profile_height_unit')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Feet and inches').last);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('profile_height_unit')));
      await tester.tap(find.byKey(const Key('profile_height_unit')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Centimeters (cm)').last);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('profile_weight_unit')));
      await tester.tap(find.byKey(const Key('profile_weight_unit')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pounds (lb)').last);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('profile_weight_unit')));
      await tester.tap(find.byKey(const Key('profile_weight_unit')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kilograms (kg)').last);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Cancel'));
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Discard changes?'), findsNothing);
      expect(find.byKey(const Key('profile_edit')), findsOneWidget);

      // Re-entering equivalent rounded display values across units causes no false prompt.
      await _tapEdit(tester);
      await tester.ensureVisible(find.byKey(const Key('profile_height_unit')));
      await tester.tap(find.byKey(const Key('profile_height_unit')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Feet and inches').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('profile_height_inches')),
        '10.9',
      );
      await tester.ensureVisible(find.byKey(const Key('profile_height_unit')));
      await tester.tap(find.byKey(const Key('profile_height_unit')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Centimeters (cm)').last);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('profile_weight_unit')));
      await tester.tap(find.byKey(const Key('profile_weight_unit')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pounds (lb)').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('profile_weight')), '165.35');
      await tester.ensureVisible(find.byKey(const Key('profile_weight_unit')));
      await tester.tap(find.byKey(const Key('profile_weight_unit')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kilograms (kg)').last);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Cancel'));
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Discard changes?'), findsNothing);

      // Genuine edits followed by unit round-trips trigger both Cancel and Back prompts
      // and persist canonical values when saved.
      await _tapEdit(tester);
      await tester.ensureVisible(find.byKey(const Key('profile_height')));
      await tester.enterText(find.byKey(const Key('profile_height')), '182');
      await tester.ensureVisible(find.byKey(const Key('profile_height_unit')));
      await tester.tap(find.byKey(const Key('profile_height_unit')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Feet and inches').last);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('profile_height_unit')));
      await tester.tap(find.byKey(const Key('profile_height_unit')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Centimeters (cm)').last);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('profile_weight')));
      await tester.enterText(find.byKey(const Key('profile_weight')), '79');
      await tester.ensureVisible(find.byKey(const Key('profile_weight_unit')));
      await tester.tap(find.byKey(const Key('profile_weight_unit')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pounds (lb)').last);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('profile_weight_unit')));
      await tester.tap(find.byKey(const Key('profile_weight_unit')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kilograms (kg)').last);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Cancel'));
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Discard changes?'), findsOneWidget);
      await tester.tap(find.text('Keep editing'));
      await tester.pumpAndSettle();

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Discard changes?'), findsOneWidget);
      await tester.tap(find.text('Keep editing'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Save changes'));
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();

      expect(data.profile.existingProfile?.heightCm, 182);
      expect(data.fitness.existingProfile?.currentWeightKg, 79);
      expect(find.text('182 cm'), findsOneWidget);
      expect(find.text('79 kg'), findsOneWidget);
    },
  );

  testWidgets(
    'Profile -> Weight management -> Open Profile pops back without duplicate ProfilePage stacking',
    (tester) async {
      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final auth = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
      );
      final controller = AuthSessionController(auth);
      await controller.start();
      addTearDown(controller.dispose);
      final data = FakeProfileRepositories(
        existingProfile: PersonalProfile(
          userId: fakeProfileUserId,
          fullName: 'Alex Morgan',
          preferredMeasurementUnit: MeasurementSystem.metric,
          heightCm: null,
        ),
        existingFitnessProfile: existingFitnessProfile(),
      );
      final records = _TestWeightRecords()
        ..values.add(
          WeightRecord(
            id: '123e4567-e89b-42d3-a456-426614174102',
            ownerUserId: fakeProfileUserId,
            weightKg: 75,
            measuredOn: DateTime.utc(2026, 12, 1),
            createdAt: DateTime.utc(2026, 12, 1),
            updatedAt: DateTime.utc(2026, 12, 1),
          ),
        );

      await tester.pumpWidget(
        AuthRepositoryScope(
          repository: auth,
          sessionController: controller,
          child: ProfileRepositoryScope(
            repositories: data.bundle,
            child: WeightRepositoryScope(
              repositories: WeightRepositories(
                records: records,
                goals: _TestWeightGoals(),
              ),
              child: _reducedMotionApp(
                MaterialApp(
                  theme: AppTheme.light,
                  home: const Scaffold(body: ProfilePage()),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(data.profile.loadCalls, 1);
      expect(data.fitness.loadCalls, 1);

      await tester.ensureVisible(
        find.byKey(const Key('profile_open_weight_management')),
      );
      await tester.tap(find.byKey(const Key('profile_open_weight_management')));
      await tester.pumpAndSettle();
      expect(find.byType(WeightManagementPage), findsOneWidget);

      final openProfileFinder = find.text('Open Profile');
      await tester.scrollUntilVisible(
        openProfileFinder,
        200,
        scrollable: find.descendant(
          of: find.byType(WeightManagementPage),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.down,
          ),
        ),
      );
      await tester.ensureVisible(openProfileFinder);
      await tester.pumpAndSettle();
      await tester.tap(openProfileFinder);
      await tester.pumpAndSettle();

      // Returns directly to the existing ProfilePage instead of pushing another.
      expect(find.byType(WeightManagementPage), findsNothing);
      expect(find.byType(ProfilePage), findsOneWidget);
      expect(find.byType(ProfilePage, skipOffstage: false), findsOneWidget);
      expect(data.profile.loadCalls, 2);
      expect(data.fitness.loadCalls, 2);

      // Edits made on Profile are reflected when reopening Weight Management.
      await _tapEdit(tester);
      await tester.ensureVisible(find.byKey(const Key('profile_height')));
      await tester.enterText(find.byKey(const Key('profile_height')), '200');
      await tester.ensureVisible(find.text('Save changes'));
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();
      expect(data.profile.existingProfile?.heightCm, 200);

      await tester.ensureVisible(
        find.byKey(const Key('profile_open_weight_management')),
      );
      await tester.tap(find.byKey(const Key('profile_open_weight_management')));
      await tester.pumpAndSettle();
      final bmiFinder = find.text('18.8');
      await tester.scrollUntilVisible(
        bmiFinder,
        200,
        scrollable: find.descendant(
          of: find.byType(WeightManagementPage),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.down,
          ),
        ),
      );
      expect(bmiFinder, findsOneWidget);
    },
  );

  testWidgets(
    'WeightManagementPage reuses matching initialPersonalProfile once and refreshes on explicit reload',
    (tester) async {
      final auth = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
      );
      final data = FakeProfileRepositories(
        existingProfile: existingPersonalProfile(),
        existingFitnessProfile: existingFitnessProfile(),
      );
      final records = _TestWeightRecords()
        ..values.add(
          WeightRecord(
            id: '123e4567-e89b-42d3-a456-426614174104',
            ownerUserId: fakeProfileUserId,
            weightKg: 75,
            measuredOn: DateTime.utc(2026, 12, 1),
            createdAt: DateTime.utc(2026, 12, 1),
            updatedAt: DateTime.utc(2026, 12, 1),
          ),
        );
      final controller = AuthSessionController(auth);
      await controller.start();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        AuthRepositoryScope(
          repository: auth,
          sessionController: controller,
          child: ProfileRepositoryScope(
            repositories: data.bundle,
            child: WeightRepositoryScope(
              repositories: WeightRepositories(
                records: records,
                goals: _TestWeightGoals(),
                authenticatedUserId: () => fakeProfileUserId,
              ),
              child: _reducedMotionApp(
                MaterialApp(
                  theme: AppTheme.light,
                  home: WeightManagementPage(
                    initialPersonalProfile: PersonalProfile(
                      userId: fakeProfileUserId,
                      fullName: 'Alex Morgan',
                      preferredMeasurementUnit: MeasurementSystem.metric,
                      heightCm: 180,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Reused initial profile skips immediate loadCurrentProfile().
      expect(data.profile.loadCalls, 0);
      expect(find.byKey(const Key('weight_bmi_value')), findsOneWidget);
      expect(find.text('23.1'), findsOneWidget);

      // Subsequent explicit refresh reloads profile from the repository.
      data.profile.existingProfile = PersonalProfile(
        userId: fakeProfileUserId,
        fullName: 'Alex Morgan',
        preferredMeasurementUnit: MeasurementSystem.metric,
        heightCm: 200,
      );
      final refreshButton = find.byTooltip('Refresh measurements');
      await tester.scrollUntilVisible(
        refreshButton,
        200,
        scrollable: find.descendant(
          of: find.byType(WeightManagementPage),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.down,
          ),
        ),
      );
      await tester.ensureVisible(refreshButton);
      await tester.pumpAndSettle();
      await tester.tap(refreshButton);
      await tester.pumpAndSettle();

      expect(data.profile.loadCalls, 1);
      expect(find.text('18.8'), findsOneWidget);
    },
  );

  testWidgets(
    'WeightManagementPage ignores initialPersonalProfile with mismatched userId',
    (tester) async {
      final auth = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
      );
      final data = FakeProfileRepositories(
        existingProfile: PersonalProfile(
          userId: fakeProfileUserId,
          fullName: 'Alex Morgan',
          preferredMeasurementUnit: MeasurementSystem.metric,
          heightCm: 200,
        ),
        existingFitnessProfile: existingFitnessProfile(),
      );
      final records = _TestWeightRecords()
        ..values.add(
          WeightRecord(
            id: '123e4567-e89b-42d3-a456-426614174105',
            ownerUserId: fakeProfileUserId,
            weightKg: 75,
            measuredOn: DateTime.utc(2026, 12, 1),
            createdAt: DateTime.utc(2026, 12, 1),
            updatedAt: DateTime.utc(2026, 12, 1),
          ),
        );
      final controller = AuthSessionController(auth);
      await controller.start();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        AuthRepositoryScope(
          repository: auth,
          sessionController: controller,
          child: ProfileRepositoryScope(
            repositories: data.bundle,
            child: WeightRepositoryScope(
              repositories: WeightRepositories(
                records: records,
                goals: _TestWeightGoals(),
                authenticatedUserId: () => fakeProfileUserId,
              ),
              child: _reducedMotionApp(
                MaterialApp(
                  theme: AppTheme.light,
                  home: WeightManagementPage(
                    initialPersonalProfile: PersonalProfile(
                      userId: '123e4567-e89b-42d3-a456-426614174999',
                      fullName: 'Other User',
                      preferredMeasurementUnit: MeasurementSystem.metric,
                      heightCm: 150,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Mismatched profile is not reused; repository profile is loaded instead.
      expect(data.profile.loadCalls, 1);
      expect(find.text('18.8'), findsOneWidget);
      expect(find.text('33.3'), findsNothing);
    },
  );

  testWidgets(
    'AppShell Profile tab refreshes after editing Profile from Home -> Weight management',
    (tester) async {
      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final auth = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
      );
      final data = FakeProfileRepositories(
        existingProfile: PersonalProfile(
          userId: fakeProfileUserId,
          fullName: 'Alex Morgan',
          preferredMeasurementUnit: MeasurementSystem.metric,
          heightCm: null,
        ),
        existingFitnessProfile: existingFitnessProfile(),
      );
      final records = _TestWeightRecords()
        ..values.add(
          WeightRecord(
            id: '123e4567-e89b-42d3-a456-426614174103',
            ownerUserId: fakeProfileUserId,
            weightKg: 75,
            measuredOn: DateTime.utc(2026, 12, 1),
            createdAt: DateTime.utc(2026, 12, 1),
            updatedAt: DateTime.utc(2026, 12, 1),
          ),
        );

      final weightRepositories = WeightRepositories(
        records: records,
        goals: _TestWeightGoals(),
        authenticatedUserId: () => fakeProfileUserId,
      );
      final dashboardRepository = HomeDashboardRepository(
        currentUserId: () => fakeProfileUserId,
        weight: weightRepositories,
      );

      await tester.pumpWidget(
        _reducedMotionApp(
          FitTrackApp(
            authRepository: auth,
            profileRepositories: data.bundle,
            weightRepositories: weightRepositories,
            homeDashboardRepository: dashboardRepository,
            appearancePreferenceRepository:
                FakeAppearancePreferenceRepository(),
            notificationPreferencesRepository:
                FakeNotificationPreferencesRepository(),
          ),
        ),
      );
      await _pumpSettleSafe(tester);

      await tester.ensureVisible(find.byKey(const Key('home_overview_weight')));
      await tester.tap(find.byKey(const Key('home_overview_weight')));
      await tester.pumpAndSettle();
      expect(find.byType(WeightManagementPage), findsOneWidget);

      final openProfileFinder = find.text('Open Profile');
      await tester.scrollUntilVisible(
        openProfileFinder,
        200,
        scrollable: find.descendant(
          of: find.byType(WeightManagementPage),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.down,
          ),
        ),
      );
      await tester.tap(openProfileFinder);
      await tester.pumpAndSettle();
      expect(find.byType(ProfilePage), findsOneWidget);

      await _tapEdit(tester);
      await tester.ensureVisible(find.byKey(const Key('profile_height')));
      await tester.enterText(find.byKey(const Key('profile_height')), '200');
      await tester.ensureVisible(find.text('Save changes'));
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();
      expect(data.profile.existingProfile?.heightCm, 200);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.byType(WeightManagementPage), findsOneWidget);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();

      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('app_navigation_bar')),
          matching: find.text('Profile'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ProfilePage), findsOneWidget);
      expect(find.text('200 cm'), findsOneWidget);
    },
  );

  testWidgets(
    'sign-out failure displays accessible error banner near Sign out button when scrolled to bottom',
    (tester) async {
      final auth = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
      );
      final data = FakeProfileRepositories(
        existingProfile: existingPersonalProfile(),
        existingFitnessProfile: existingFitnessProfile(),
      );
      await _openProfile(tester, auth, data);

      const failure = AuthFailure(AuthFailureKind.connectionUnavailable);
      auth.logoutResult = const AuthOperationFailed(failure);

      final signOutButton = find.byKey(const Key('profile_sign_out'));
      await tester.ensureVisible(signOutButton);
      await tester.pumpAndSettle();
      await tester.tap(signOutButton);
      await tester.pumpAndSettle();

      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Sign out'),
        ),
      );
      await tester.pumpAndSettle();

      final signOutError = find.byKey(const Key('profile_sign_out_error'));
      expect(signOutError, findsOneWidget);
      expect(find.byKey(const Key('profile_error')), findsNothing);
      expect(find.text(failure.userMessage), findsOneWidget);
      _expectLiveRegion(tester, signOutError);

      final errorRect = tester.getRect(signOutError);
      final buttonRect = tester.getRect(signOutButton);
      expect(errorRect.top, greaterThanOrEqualTo(0));
      expect(errorRect.bottom, lessThanOrEqualTo(buttonRect.top));
      expect(buttonRect.bottom, lessThanOrEqualTo(900));

      auth.logoutResult = const AuthOperationSuccess();
      await tester.tap(signOutButton);
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Sign out'),
        ),
      );
      await tester.pumpAndSettle();
      expect(auth.logoutCalls, 2);
    },
  );

  testWidgets(
    'sign-out failure during initial load failure keeps load error separate from sign-out error',
    (tester) async {
      final auth = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
      );
      final data = FakeProfileRepositories(
        existingProfile: existingPersonalProfile(),
        existingFitnessProfile: existingFitnessProfile(),
      );
      data.profile.loadOverride = const ProfileDataFailure(
        ProfileFailureKind.unavailable,
      );
      const failure = AuthFailure(AuthFailureKind.connectionUnavailable);
      auth.logoutResult = const AuthOperationFailed(failure);

      await _openProfile(tester, auth, data);

      final loadError = find.byKey(const Key('profile_error'));
      final signOutButton = find.byKey(const Key('profile_sign_out'));
      expect(loadError, findsOneWidget);
      expect(signOutButton, findsOneWidget);

      await tester.ensureVisible(signOutButton);
      await tester.tap(signOutButton);
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Sign out'),
        ),
      );
      await tester.pumpAndSettle();

      final signOutError = find.byKey(const Key('profile_sign_out_error'));
      expect(loadError, findsOneWidget);
      expect(signOutError, findsOneWidget);
      expect(find.text(failure.userMessage), findsOneWidget);
      _expectLiveRegion(tester, signOutError);

      final errorRect = tester.getRect(signOutError);
      final buttonRect = tester.getRect(signOutButton);
      expect(errorRect.bottom, lessThanOrEqualTo(buttonRect.top));
    },
  );

  testWidgets(
    'shows inline errorText on invalid full name and height and displays warning container for over-80-character saved name',
    (tester) async {
      final auth = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
      );
      final longName = 'A' * 85;
      final data = FakeProfileRepositories(
        existingProfile: PersonalProfile(
          userId: fakeProfileUserId,
          fullName: longName,
          preferredMeasurementUnit: MeasurementSystem.metric,
          heightCm: 175,
        ),
        existingFitnessProfile: existingFitnessProfile(),
      );
      await _openProfile(tester, auth, data);

      final warningBox = find.byKey(const Key('profile_name_length_warning'));
      expect(warningBox, findsOneWidget);
      expect(
        (tester.widget<DecoratedBox>(warningBox).decoration as BoxDecoration)
            .color,
        AppTheme.light.extension<AppSemanticColors>()!.warningContainer,
      );
      expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);

      await _tapEdit(tester);
      await tester.enterText(find.byKey(const Key('profile_display_name')), '');
      await tester.ensureVisible(find.byKey(const Key('profile_save_name')));
      await tester.tap(find.byKey(const Key('profile_save_name')));
      await tester.pumpAndSettle();

      expect(
        tester
            .widget<TextField>(
              find.descendant(
                of: find.byKey(const Key('profile_display_name')),
                matching: find.byType(TextField),
              ),
            )
            .decoration
            ?.errorText,
        'Enter a name between 1 and 80 characters.',
      );

      await tester.enterText(
        find.byKey(const Key('profile_display_name')),
        'Alex Morgan',
      );
      await tester.enterText(find.byKey(const Key('profile_height')), '0');
      await tester.ensureVisible(find.byKey(const Key('profile_save_name')));
      await tester.tap(find.byKey(const Key('profile_save_name')));
      await tester.pumpAndSettle();

      expect(
        tester
            .widget<TextField>(
              find.descendant(
                of: find.byKey(const Key('profile_height')),
                matching: find.byType(TextField),
              ),
            )
            .decoration
            ?.errorText,
        isNotNull,
      );
    },
  );

  testWidgets(
    'sign-out confirmation dialog displays destructive styling, keys, copy, and handles cancel or back safely',
    (tester) async {
      for (final theme in [AppTheme.light, AppTheme.dark]) {
        final auth = FakeAuthRepository(
          initialStatus: AuthSessionStatus.authenticated,
        );
        final data = FakeProfileRepositories(
          existingProfile: existingPersonalProfile(),
          existingFitnessProfile: existingFitnessProfile(),
        );
        await _openProfile(tester, auth, data, theme: theme);

        final signOutButton = find.byKey(const Key('profile_sign_out'));
        await tester.ensureVisible(signOutButton);
        await tester.pumpAndSettle();
        await tester.tap(signOutButton);
        await tester.pumpAndSettle();

        final dialog = tester.widget<AlertDialog>(find.byType(AlertDialog));
        expect(dialog.scrollable, isTrue);
        expect(
          dialog.insetPadding,
          const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg,
            vertical: AppSpacing.lg,
          ),
        );
        expect(find.text('Sign out?'), findsOneWidget);
        expect(
          find.text('You will return to the FitTrack sign-in screen.'),
          findsOneWidget,
        );

        final cancelButton = find.byKey(const Key('profile_sign_out_cancel'));
        final confirmButton = find.byKey(const Key('profile_sign_out_confirm'));
        expect(cancelButton, findsOneWidget);
        expect(confirmButton, findsOneWidget);
        expect(
          find.descendant(of: cancelButton, matching: find.text('Cancel')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: confirmButton, matching: find.text('Sign out')),
          findsOneWidget,
        );

        final confirmWidget = tester.widget<FilledButton>(confirmButton);
        expect(
          confirmWidget.style?.backgroundColor?.resolve(const <WidgetState>{}),
          theme.colorScheme.error,
        );
        expect(
          confirmWidget.style?.foregroundColor?.resolve(const <WidgetState>{}),
          theme.colorScheme.onError,
        );

        await tester.tap(cancelButton);
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        expect(auth.logoutCalls, 0);

        await tester.tap(signOutButton);
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        expect(auth.logoutCalls, 0);

        await tester.tap(signOutButton);
        await tester.pumpAndSettle();
        await tester.tap(confirmButton);
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        expect(auth.logoutCalls, 1);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      }
    },
  );

  testWidgets(
    'sign-out confirmation dialog fits narrow 320px dark layout at 200% text with accessible targets',
    (tester) async {
      final auth = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
      );
      final data = FakeProfileRepositories(
        existingProfile: existingPersonalProfile(),
        existingFitnessProfile: existingFitnessProfile(),
      );
      await _openProfile(
        tester,
        auth,
        data,
        size: const Size(320, 568),
        theme: AppTheme.dark,
        textScale: 2,
      );

      final signOutButton = find.byKey(const Key('profile_sign_out'));
      await tester.ensureVisible(signOutButton);
      await tester.pumpAndSettle();
      await tester.tap(signOutButton);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Sign out?'), findsOneWidget);
      final dialogRect = tester.getRect(find.byType(AlertDialog));
      expect(dialogRect.left, greaterThanOrEqualTo(0));
      expect(dialogRect.right, lessThanOrEqualTo(320));
      expect(dialogRect.top, greaterThanOrEqualTo(0));
      expect(dialogRect.bottom, lessThanOrEqualTo(568));

      for (final key in const [
        Key('profile_sign_out_cancel'),
        Key('profile_sign_out_confirm'),
      ]) {
        final size = tester.getSize(find.byKey(key));
        expect(size.width, greaterThanOrEqualTo(48));
        expect(size.height, greaterThanOrEqualTo(48));
      }
    },
  );

  testWidgets(
    'sign-out confirmation dialog dismisses on barrier tap and fits 320px light layout at 200% text',
    (tester) async {
      final auth = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
      );
      final data = FakeProfileRepositories(
        existingProfile: existingPersonalProfile(),
        existingFitnessProfile: existingFitnessProfile(),
      );
      await _openProfile(
        tester,
        auth,
        data,
        size: const Size(320, 568),
        theme: AppTheme.light,
        textScale: 2,
      );

      final signOutButton = find.byKey(const Key('profile_sign_out'));
      await tester.ensureVisible(signOutButton);
      await tester.pumpAndSettle();
      await tester.tap(signOutButton);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Sign out?'), findsOneWidget);
      final dialogRect = tester.getRect(find.byType(AlertDialog));
      expect(dialogRect.left, greaterThanOrEqualTo(0));
      expect(dialogRect.right, lessThanOrEqualTo(320));
      expect(dialogRect.top, greaterThanOrEqualTo(0));
      expect(dialogRect.bottom, lessThanOrEqualTo(568));

      for (final key in const [
        Key('profile_sign_out_cancel'),
        Key('profile_sign_out_confirm'),
      ]) {
        final size = tester.getSize(find.byKey(key));
        expect(size.width, greaterThanOrEqualTo(48));
        expect(size.height, greaterThanOrEqualTo(48));
      }

      // Tapping outside the dialog barrier dismisses without signing out.
      await tester.tapAt(const Offset(4, 4));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(ProfilePage), findsOneWidget);
      expect(auth.logoutCalls, 0);
    },
  );

  testWidgets(
    'pending sign-out displays Signing out state, prevents duplicate calls, and handles failure then completion',
    (tester) async {
      final firstAttempt = Completer<AuthOperationResult>();
      final auth = _PendingSignOutAuthRepository(pendingSignOut: firstAttempt);
      final session = AuthSessionController(auth);
      final data = FakeProfileRepositories(
        existingProfile: existingPersonalProfile(),
        existingFitnessProfile: existingFitnessProfile(),
      );
      addTearDown(() {
        session.dispose();
        auth.changes.close();
      });

      await tester.pumpWidget(
        _reducedMotionApp(
          FitTrackApp(
            authRepository: auth,
            profileRepositories: data.bundle,
            sessionController: session,
            appearancePreferenceRepository:
                FakeAppearancePreferenceRepository(),
            notificationPreferencesRepository:
                FakeNotificationPreferencesRepository(),
          ),
        ),
      );
      await _pumpSettleSafe(tester);

      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('app_navigation_bar')),
          matching: find.text('Profile'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(ProfilePage), findsOneWidget);

      final signOutButton = find.byKey(const Key('profile_sign_out'));
      await tester.ensureVisible(signOutButton);
      await tester.pumpAndSettle();
      await tester.tap(signOutButton);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('profile_sign_out_confirm')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byType(AlertDialog), findsNothing);
      expect(auth.logoutCalls, 1);
      expect(
        find.descendant(of: signOutButton, matching: find.text('Signing out…')),
        findsOneWidget,
      );
      final pendingButton = tester.widget<AppActionButton>(signOutButton);
      expect(pendingButton.label, 'Signing out…');
      expect(pendingButton.isLoading, isTrue);
      expect(pendingButton.onPressed, isNull);

      await tester.tap(signOutButton, warnIfMissed: false);
      await tester.pump();
      expect(auth.logoutCalls, 1);
      expect(find.byType(AlertDialog), findsNothing);

      const failure = AuthFailure(AuthFailureKind.connectionUnavailable);
      firstAttempt.complete(const AuthOperationFailed(failure));
      await tester.pumpAndSettle();

      expect(find.byType(ProfilePage), findsOneWidget);
      expect(find.byType(LoginPage), findsNothing);
      expect(find.byKey(const Key('profile_sign_out_error')), findsOneWidget);
      expect(find.text(failure.userMessage), findsOneWidget);
      final retryButton = tester.widget<AppActionButton>(signOutButton);
      expect(retryButton.label, 'Sign out');
      expect(retryButton.isLoading, isFalse);
      expect(retryButton.onPressed, isNotNull);

      final secondAttempt = Completer<AuthOperationResult>();
      auth.pendingSignOut = secondAttempt;
      await tester.tap(signOutButton);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('profile_sign_out_confirm')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(auth.logoutCalls, 2);
      expect(
        find.descendant(of: signOutButton, matching: find.text('Signing out…')),
        findsOneWidget,
      );

      secondAttempt.complete(const AuthOperationSuccess());
      await tester.pumpAndSettle();

      expect(find.byType(LoginPage), findsOneWidget);
      expect(find.text('Welcome back'), findsOneWidget);
      expect(find.byType(ProfilePage), findsNothing);
      expect(find.byType(NavigationBar), findsNothing);
    },
  );

  testWidgets(
    'superseded load failure does not overwrite newer successful profile load',
    (tester) async {
      for (final throwException in const [true, false]) {
        final auth = FakeAuthRepository(
          initialStatus: AuthSessionStatus.authenticated,
          accountProfile: const AuthAccountProfile(
            email: 'taylor@example.com',
            fullName: 'Taylor Brooks',
          ),
        );
        final controller = AuthSessionController(auth);
        await controller.start();
        addTearDown(controller.dispose);
        addTearDown(auth.changes.close);

        final firstPersonal = Completer<ProfileDataResult<PersonalProfile?>>();
        final secondPersonal = Completer<ProfileDataResult<PersonalProfile?>>();
        final firstFitness = Completer<ProfileDataResult<FitnessProfile?>>();
        final secondFitness = Completer<ProfileDataResult<FitnessProfile?>>();

        final data = FakeProfileRepositories(
          existingProfile: existingPersonalProfile(),
          existingFitnessProfile: existingFitnessProfile(),
        );
        final queuedProfile = _QueuedProfileRepository(data.profile, [
          firstPersonal.future,
          secondPersonal.future,
        ]);
        final queuedFitness = _QueuedFitnessProfileRepository(data.fitness, [
          firstFitness.future,
          secondFitness.future,
        ]);
        final refreshVersion = ValueNotifier(0);
        addTearDown(refreshVersion.dispose);
        final pageKey = ValueKey('stale_load_$throwException');

        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              theme: AppTheme.light,
              home: AuthRepositoryScope(
                repository: auth,
                sessionController: controller,
                child: ProfileRepositoryScope(
                  repositories: ProfileDataRepositories(
                    profile: queuedProfile,
                    fitnessProfile: queuedFitness,
                    fitnessTargets: data.targets,
                  ),
                  child: Scaffold(
                    body: ValueListenableBuilder<int>(
                      valueListenable: refreshVersion,
                      builder: (context, version, _) =>
                          ProfilePage(key: pageKey, refreshVersion: version),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.byKey(const Key('profile_loading')), findsOneWidget);

        // Start a newer load before the initial load finishes.
        refreshVersion.value++;
        await tester.pump();

        // Complete the newer load successfully.
        secondPersonal.complete(
          ProfileDataSuccess(
            PersonalProfile(
              userId: fakeProfileUserId,
              fullName: 'Taylor Brooks',
              preferredMeasurementUnit: MeasurementSystem.metric,
              heightCm: 175,
            ),
          ),
        );
        secondFitness.complete(
          ProfileDataSuccess(
            FitnessProfile(
              userId: fakeProfileUserId,
              currentWeightKg: 68,
              preferredWeightUnit: WeightUnit.kg,
              activityLevel: ActivityLevel.veryActive,
              experienceLevel: FitnessExperience.intermediate,
              goalCategory: FitnessGoalCategory.gainMuscle,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Taylor Brooks'), findsWidgets);
        expect(find.text('175 cm'), findsOneWidget);
        expect(find.text('68 kg'), findsOneWidget);
        expect(find.text('Very active'), findsOneWidget);
        expect(find.byKey(const Key('profile_loading')), findsNothing);
        expect(find.byKey(const Key('profile_refreshing')), findsNothing);
        expect(find.byKey(const Key('profile_error')), findsNothing);

        // Now fail the superseded first load; complete fitness normally to
        // avoid an unawaited future error when personal fails first.
        firstFitness.complete(ProfileDataSuccess(existingFitnessProfile()));
        if (throwException) {
          firstPersonal.completeError(StateError('stale load failure'));
        } else {
          firstPersonal.complete(
            const ProfileDataFailure(ProfileFailureKind.unavailable),
          );
        }
        await tester.pumpAndSettle();

        expect(find.text('Taylor Brooks'), findsWidgets);
        expect(find.text('175 cm'), findsOneWidget);
        expect(find.text('68 kg'), findsOneWidget);
        expect(find.text('Very active'), findsOneWidget);
        expect(find.byKey(const Key('profile_error')), findsNothing);
        expect(find.byKey(const Key('profile_loading')), findsNothing);
        expect(find.byKey(const Key('profile_refreshing')), findsNothing);
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'successful save preserves confirmation and shows refresh warning when post-save refresh fails',
    (tester) async {
      final auth = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
      );
      final data = FakeProfileRepositories(
        existingProfile: existingPersonalProfile(),
        existingFitnessProfile: existingFitnessProfile(),
      );
      await _openProfile(tester, auth, data);
      await _tapEdit(tester);
      await tester.enterText(
        find.byKey(const Key('profile_display_name')),
        'Jordan Lee',
      );
      // Let saveProfile succeed while causing the follow-up refresh to fail.
      data.profile.loadOverride = const ProfileDataFailure(
        ProfileFailureKind.unavailable,
      );
      await tester.ensureVisible(find.text('Save changes'));
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();

      expect(data.profile.saveCalls, 1);
      expect(data.profile.existingProfile?.fullName, 'Jordan Lee');
      expect(auth.updatedName, 'Jordan Lee');

      final successBanner = find.byKey(const Key('profile_status_success'));
      expect(successBanner, findsOneWidget);
      expect(find.text('Display name saved.'), findsOneWidget);
      _expectLiveRegion(tester, successBanner);

      final warningBanner = find.byKey(const Key('profile_refresh_warning'));
      expect(warningBanner, findsOneWidget);
      expect(
        find.text(
          'The latest profile view could not be refreshed. Retry to load the newest values.',
        ),
        findsOneWidget,
      );
      final warningDecor = tester.widget<DecoratedBox>(
        find.descendant(of: warningBanner, matching: find.byType(DecoratedBox)),
      );
      expect(
        (warningDecor.decoration as BoxDecoration).color,
        AppTheme.light.extension<AppSemanticColors>()!.warningContainer,
      );
      _expectLiveRegion(tester, warningBanner);

      expect(find.byKey(const Key('profile_error')), findsNothing);
      expect(find.textContaining('could not save'), findsNothing);
      expect(find.text('Jordan Lee'), findsWidgets);
      expect(find.text('Alex Morgan'), findsNothing);

      // Recovery retry works and keeps the saved profile intact.
      data.profile.loadOverride = null;
      final retryButton = find.byKey(const Key('profile_retry_load'));
      expect(retryButton, findsOneWidget);
      await tester.ensureVisible(retryButton);
      await tester.tap(retryButton);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('profile_refresh_warning')), findsNothing);
      expect(find.byKey(const Key('profile_error')), findsNothing);
      expect(find.text('Jordan Lee'), findsWidgets);
    },
  );

  testWidgets(
    'Personal information and Fitness details use compact 16px cards with responsive two-column view mode and preserve single-column edit mode',
    (tester) async {
      const cases = [
        (size: Size(320, 720), scale: 1.0, expectTwoColumns: false),
        (size: Size(360, 800), scale: 1.0, expectTwoColumns: true),
        (size: Size(400, 900), scale: 1.0, expectTwoColumns: true),
        (size: Size(720, 1600), scale: 1.0, expectTwoColumns: true),
        (size: Size(320, 720), scale: 2.0, expectTwoColumns: false),
      ];

      for (final c in cases) {
        final label = 'size=${c.size.width}x${c.size.height}, scale=${c.scale}';
        final auth = FakeAuthRepository(
          initialStatus: AuthSessionStatus.authenticated,
        );
        final data = FakeProfileRepositories(
          existingProfile: PersonalProfile(
            userId: fakeProfileUserId,
            fullName: 'Alex Morgan',
            dateOfBirth: DateTime(1994, 5, 12),
            gender: 'woman',
            preferredMeasurementUnit: MeasurementSystem.metric,
            heightCm: 170,
          ),
          existingFitnessProfile: existingFitnessProfile(),
        );
        await _openProfile(
          tester,
          auth,
          data,
          size: c.size,
          textScale: c.scale,
        );

        expect(tester.takeException(), isNull, reason: label);

        final personalCardFinder = find.ancestor(
          of: find.text('Personal information'),
          matching: find.byType(AppCard),
        );
        final fitnessCardFinder = find.ancestor(
          of: find.text('Fitness details'),
          matching: find.byType(AppCard),
        );
        final personalCard = tester.widget<AppCard>(personalCardFinder);
        final fitnessCard = tester.widget<AppCard>(fitnessCardFinder);
        expect(
          personalCard.padding,
          const EdgeInsets.all(AppSpacing.md),
          reason: label,
        );
        expect(
          fitnessCard.padding,
          const EdgeInsets.all(AppSpacing.md),
          reason: label,
        );
        if (c.size.width == 720) {
          expect(
            tester.getSize(personalCardFinder).width,
            lessThanOrEqualTo(AppSizes.pageContentReading),
            reason: label,
          );
        }

        // All 5 Personal information and 5 Fitness details labels remain shown.
        for (final text in const [
          'Full name',
          'Date of birth',
          'Gender',
          'Height',
          'Height preference',
          'Profile weight',
          'Weight unit preference',
          'Activity level',
          'Fitness experience',
          'Fitness goal',
        ]) {
          expect(find.text(text), findsOneWidget, reason: '$label ($text)');
        }
        expect(
          find.byKey(const Key('profile_weight_legacy_notice')),
          findsOneWidget,
          reason: label,
        );

        final pairs = [
          (find.text('Date of birth'), find.text('Gender')),
          (find.text('Height'), find.text('Height preference')),
          (find.text('Profile weight'), find.text('Weight unit preference')),
          (find.text('Activity level'), find.text('Fitness experience')),
        ];
        for (final (left, right) in pairs) {
          final leftTopLeft = tester.getTopLeft(left);
          final rightTopLeft = tester.getTopLeft(right);
          if (c.expectTwoColumns) {
            expect(rightTopLeft.dy, equals(leftTopLeft.dy), reason: label);
            expect(rightTopLeft.dx, greaterThan(leftTopLeft.dx), reason: label);
          } else {
            expect(rightTopLeft.dy, greaterThan(leftTopLeft.dy), reason: label);
          }
        }
        expect(
          tester.getTopLeft(find.text('Fitness goal')).dy,
          greaterThan(tester.getTopLeft(find.text('Activity level')).dy),
          reason: label,
        );
      }

      // Edit mode retains its single-column form layout at 400x900 1.0x.
      final editAuth = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
      );
      final editData = FakeProfileRepositories(
        existingProfile: existingPersonalProfile(),
        existingFitnessProfile: existingFitnessProfile(),
      );
      await _openProfile(
        tester,
        editAuth,
        editData,
        size: const Size(400, 900),
      );
      await _tapEdit(tester);
      double topY(Finder f) => tester.getTopLeft(f).dy;
      expect(
        topY(find.byKey(const Key('profile_weight'))),
        lessThan(topY(find.byKey(const Key('profile_weight_unit')))),
      );
      expect(
        topY(find.byKey(const Key('profile_activity'))),
        lessThan(topY(find.byKey(const Key('profile_experience')))),
      );
      expect(
        topY(find.byKey(const Key('profile_experience'))),
        lessThan(topY(find.byKey(const Key('profile_goal')))),
      );
    },
  );

  testWidgets(
    'compact header keeps 56x56 avatar and inline Edit at 360x800, stacks safely at 320x720 2.0x, and Account card surfaces out-of-sync name and warning',
    (tester) async {
      // 1. Synced profile at 360x800 1.0x, 400x900 1.0x, and 320x720 2.0x.
      const cases = [
        (size: Size(360, 800), scale: 1.0, expectStacked: false),
        (size: Size(400, 900), scale: 1.0, expectStacked: false),
        (size: Size(320, 720), scale: 2.0, expectStacked: true),
      ];
      for (final c in cases) {
        final label = 'size=${c.size.width}x${c.size.height}, scale=${c.scale}';
        final auth = FakeAuthRepository(
          initialStatus: AuthSessionStatus.authenticated,
        );
        final data = FakeProfileRepositories(
          existingProfile: existingPersonalProfile(),
          existingFitnessProfile: existingFitnessProfile(),
        );
        await _openProfile(
          tester,
          auth,
          data,
          size: c.size,
          textScale: c.scale,
        );
        expect(tester.takeException(), isNull, reason: label);

        final headerCard = find.ancestor(
          of: find.byKey(const Key('profile_header_name')),
          matching: find.byType(AppCard),
        );
        expect(
          tester.widget<AppCard>(headerCard).padding,
          const EdgeInsets.all(AppSpacing.md),
          reason: label,
        );
        final avatar = find.descendant(
          of: find.byKey(const Key('profile_header_avatar')),
          matching: find.byType(CircleAvatar),
        );
        expect(tester.getSize(avatar), const Size(56, 56), reason: label);

        final editFinder = find.byKey(const Key('profile_edit'));
        final editSize = tester.getSize(editFinder);
        expect(editSize.width, greaterThanOrEqualTo(48), reason: label);
        expect(editSize.height, greaterThanOrEqualTo(48), reason: label);

        final emailBottom = tester
            .getBottomLeft(find.byKey(const Key('profile_header_email')))
            .dy;
        final editTop = tester.getTopLeft(editFinder).dy;
        if (c.expectStacked) {
          expect(editTop, greaterThanOrEqualTo(emailBottom), reason: label);
        } else {
          expect(editTop, lessThan(emailBottom), reason: label);
        }

        final accountCard = find.ancestor(
          of: find.text('Account'),
          matching: find.byType(AppCard),
        );
        expect(
          tester.widget<AppCard>(accountCard).padding,
          const EdgeInsets.all(AppSpacing.md),
          reason: label,
        );
        expect(
          find.descendant(
            of: accountCard,
            matching: find.text('Account display name'),
          ),
          findsNothing,
          reason: label,
        );
        expect(
          find.byKey(const Key('profile_account_name_note')),
          findsOneWidget,
          reason: label,
        );
        expect(
          find.byKey(const Key('profile_sign_out')),
          findsOneWidget,
          reason: label,
        );
      }

      // 2. Out-of-sync >80-character saved profile name displays both the
      //    differing account display name and the warning box.
      final theme = AppTheme.light;
      final auth = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
      );
      final data = FakeProfileRepositories(
        existingProfile: PersonalProfile(
          userId: fakeProfileUserId,
          fullName: 'A' * 85,
          preferredMeasurementUnit: MeasurementSystem.metric,
          heightCm: 175,
        ),
        existingFitnessProfile: existingFitnessProfile(),
      );
      await _openProfile(tester, auth, data, size: const Size(360, 800));
      final accountCard = find.ancestor(
        of: find.text('Account'),
        matching: find.byType(AppCard),
      );
      final accountLabel = tester.widget<Text>(
        find.descendant(
          of: accountCard,
          matching: find.text('Account display name'),
        ),
      );
      final accountValue = tester.widget<Text>(
        find.descendant(of: accountCard, matching: find.text('Alex Morgan')),
      );
      expect(accountLabel.style?.color, theme.colorScheme.onSurfaceVariant);
      expect(accountValue.style?.color, theme.colorScheme.onSurface);
      expect(
        find.byKey(const Key('profile_account_name_note')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('profile_name_length_warning')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'repeated post-save refresh failures keep warning banner and recover on retry',
    (tester) async {
      final auth = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
      );
      final data = FakeProfileRepositories(
        existingProfile: existingPersonalProfile(),
        existingFitnessProfile: existingFitnessProfile(),
      );
      await _openProfile(tester, auth, data);
      await _tapEdit(tester);
      await tester.enterText(
        find.byKey(const Key('profile_display_name')),
        'Jordan Lee',
      );
      data.profile.loadOverride = const ProfileDataFailure(
        ProfileFailureKind.unavailable,
      );
      await tester.ensureVisible(find.text('Save changes'));
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();

      expect(data.profile.saveCalls, 1);
      expect(find.byKey(const Key('profile_status_success')), findsOneWidget);
      expect(find.text('Display name saved.'), findsOneWidget);
      expect(find.byKey(const Key('profile_refresh_warning')), findsOneWidget);
      expect(find.byKey(const Key('profile_error')), findsNothing);
      expect(find.text('Jordan Lee'), findsWidgets);
      expect(find.text('Alex Morgan'), findsNothing);

      // Second consecutive refresh failure keeps amber warning and success banner.
      final retryButton = find.byKey(const Key('profile_retry_load'));
      expect(retryButton, findsOneWidget);
      await tester.ensureVisible(retryButton);
      await tester.tap(retryButton);
      await tester.pumpAndSettle();

      expect(data.profile.loadCalls, 3);
      expect(find.byKey(const Key('profile_status_success')), findsOneWidget);
      expect(find.text('Display name saved.'), findsOneWidget);
      _expectLiveRegion(
        tester,
        find.byKey(const Key('profile_status_success')),
      );
      expect(find.byKey(const Key('profile_refresh_warning')), findsOneWidget);
      _expectLiveRegion(
        tester,
        find.byKey(const Key('profile_refresh_warning')),
      );
      expect(find.byKey(const Key('profile_error')), findsNothing);
      expect(find.text('Jordan Lee'), findsWidgets);
      expect(find.text('Alex Morgan'), findsNothing);

      // Third retry succeeds, clears warning, and shows newest profile data.
      data.profile.existingProfile = PersonalProfile(
        userId: fakeProfileUserId,
        fullName: 'Jordan Lee',
        preferredMeasurementUnit: MeasurementSystem.metric,
        heightCm: 182,
      );
      data.profile.loadOverride = null;
      await tester.ensureVisible(retryButton);
      await tester.tap(retryButton);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('profile_refresh_warning')), findsNothing);
      expect(find.byKey(const Key('profile_error')), findsNothing);
      expect(find.text('Jordan Lee'), findsWidgets);
      expect(find.text('182 cm'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'account switch during post-save refresh with successful new-account load clears prior save feedback',
    (tester) async {
      const accountBId = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
      final accountARefreshAccount = Completer<AuthAccountResult>();
      final accountARefreshProfile =
          Completer<ProfileDataResult<PersonalProfile?>>();
      final accountARefreshFitness =
          Completer<ProfileDataResult<FitnessProfile?>>();

      final auth = _QueuedAuthRepository(
        accountQueue: [accountARefreshAccount.future],
        initialStatus: AuthSessionStatus.authenticated,
        initialUserId: fakeProfileUserId,
      );
      final controller = AuthSessionController(auth);
      await controller.start();
      addTearDown(controller.dispose);
      addTearDown(auth.changes.close);

      final data = FakeProfileRepositories(
        existingProfile: existingPersonalProfile(),
        existingFitnessProfile: existingFitnessProfile(),
      );
      final queuedProfile = _QueuedProfileRepository(data.profile, [
        Future.value(ProfileDataSuccess(existingPersonalProfile())),
        accountARefreshProfile.future,
      ]);
      final queuedFitness = _QueuedFitnessProfileRepository(data.fitness, [
        Future.value(ProfileDataSuccess(existingFitnessProfile())),
        accountARefreshFitness.future,
      ]);

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: AuthRepositoryScope(
              repository: auth,
              sessionController: controller,
              child: ProfileRepositoryScope(
                repositories: ProfileDataRepositories(
                  profile: queuedProfile,
                  fitnessProfile: queuedFitness,
                  fitnessTargets: data.targets,
                ),
                child: const Scaffold(body: ProfilePage()),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await _tapEdit(tester);
      await tester.enterText(
        find.byKey(const Key('profile_display_name')),
        'Jordan Lee',
      );
      await tester.ensureVisible(find.text('Save changes'));
      await tester.tap(find.text('Save changes'));
      for (
        var i = 0;
        i < 5 && find.byKey(const Key('profile_refreshing')).evaluate().isEmpty;
        i++
      ) {
        await tester.pump();
      }
      expect(data.profile.saveCalls, 1);
      expect(find.byKey(const Key('profile_refreshing')), findsOneWidget);

      // Switch to Account B while the post-save refresh is still in flight.
      const accountBProfile = AuthAccountProfile(
        email: 'sam@example.com',
        fullName: 'Sam Rivera',
      );
      auth.accountProfile = accountBProfile;
      data.profile.ownerUserId = accountBId;
      data.fitness.ownerUserId = accountBId;
      auth.emitSession(AuthSessionStatus.authenticated, userId: accountBId);

      accountARefreshAccount.complete(const AuthAccountLoaded(accountBProfile));
      accountARefreshProfile.complete(
        ProfileDataSuccess(
          PersonalProfile(
            userId: accountBId,
            fullName: 'Sam Rivera',
            preferredMeasurementUnit: MeasurementSystem.metric,
            heightCm: 165,
          ),
        ),
      );
      accountARefreshFitness.complete(
        ProfileDataSuccess(
          FitnessProfile(
            userId: accountBId,
            currentWeightKg: 62,
            preferredWeightUnit: WeightUnit.kg,
            activityLevel: ActivityLevel.veryActive,
            experienceLevel: FitnessExperience.intermediate,
            goalCategory: FitnessGoalCategory.gainMuscle,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Sam Rivera'), findsWidgets);
      expect(find.text('sam@example.com'), findsOneWidget);
      expect(find.text('165 cm'), findsOneWidget);
      expect(find.text('62 kg'), findsOneWidget);
      expect(find.byKey(const Key('profile_status_success')), findsNothing);
      expect(find.byKey(const Key('profile_refresh_warning')), findsNothing);
      expect(find.byKey(const Key('profile_error')), findsNothing);
      expect(find.text('Jordan Lee'), findsNothing);
      expect(find.text('Alex Morgan'), findsNothing);
      expect(find.text('alex@example.com'), findsNothing);
      expect(find.text('180 cm'), findsNothing);
      expect(find.text('75 kg'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'account switch during post-save refresh with failed new-account load clears prior data and feedback',
    (tester) async {
      const accountBId = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
      final refreshAccount = Completer<AuthAccountResult>();
      final refreshProfile = Completer<ProfileDataResult<PersonalProfile?>>();
      final refreshFitness = Completer<ProfileDataResult<FitnessProfile?>>();

      final auth = _QueuedAuthRepository(
        accountQueue: [refreshAccount.future],
        initialStatus: AuthSessionStatus.authenticated,
        initialUserId: fakeProfileUserId,
      );
      final controller = AuthSessionController(auth);
      await controller.start();
      addTearDown(controller.dispose);
      addTearDown(auth.changes.close);

      final data = FakeProfileRepositories(
        existingProfile: existingPersonalProfile(),
        existingFitnessProfile: existingFitnessProfile(),
      );
      final accountBPersonal = PersonalProfile(
        userId: accountBId,
        fullName: 'Sam Rivera',
        preferredMeasurementUnit: MeasurementSystem.metric,
        heightCm: 165,
      );
      final accountBFitness = FitnessProfile(
        userId: accountBId,
        currentWeightKg: 62,
        preferredWeightUnit: WeightUnit.kg,
        activityLevel: ActivityLevel.veryActive,
        experienceLevel: FitnessExperience.intermediate,
        goalCategory: FitnessGoalCategory.gainMuscle,
      );
      final queuedProfile = _QueuedProfileRepository(data.profile, [
        Future.value(ProfileDataSuccess(existingPersonalProfile())),
        refreshProfile.future,
      ]);
      final queuedFitness = _QueuedFitnessProfileRepository(data.fitness, [
        Future.value(ProfileDataSuccess(existingFitnessProfile())),
        refreshFitness.future,
      ]);

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: AuthRepositoryScope(
              repository: auth,
              sessionController: controller,
              child: ProfileRepositoryScope(
                repositories: ProfileDataRepositories(
                  profile: queuedProfile,
                  fitnessProfile: queuedFitness,
                  fitnessTargets: data.targets,
                ),
                child: const Scaffold(body: ProfilePage()),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await _tapEdit(tester);
      await tester.enterText(
        find.byKey(const Key('profile_display_name')),
        'Jordan Lee',
      );
      await tester.ensureVisible(find.text('Save changes'));
      await tester.tap(find.text('Save changes'));
      for (
        var i = 0;
        i < 5 && find.byKey(const Key('profile_refreshing')).evaluate().isEmpty;
        i++
      ) {
        await tester.pump();
      }
      expect(data.profile.saveCalls, 1);
      expect(find.byKey(const Key('profile_refreshing')), findsOneWidget);

      // Switch to Account B and fail Account B's load.
      const accountBProfile = AuthAccountProfile(
        email: 'sam@example.com',
        fullName: 'Sam Rivera',
      );
      auth.accountProfile = accountBProfile;
      data.profile.ownerUserId = accountBId;
      data.fitness.ownerUserId = accountBId;
      data.profile.existingProfile = accountBPersonal;
      data.fitness.existingProfile = accountBFitness;
      auth.emitSession(AuthSessionStatus.authenticated, userId: accountBId);

      refreshAccount.complete(const AuthAccountLoaded(accountBProfile));
      refreshProfile.complete(
        const ProfileDataFailure(ProfileFailureKind.unavailable),
      );
      refreshFitness.complete(const ProfileDataSuccess(null));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('profile_status_success')), findsNothing);
      expect(find.byKey(const Key('profile_refresh_warning')), findsNothing);
      expect(find.byKey(const Key('profile_error')), findsOneWidget);
      expect(find.byKey(const Key('profile_retry_load')), findsOneWidget);
      expect(find.text('Jordan Lee'), findsNothing);
      expect(find.text('Alex Morgan'), findsNothing);
      expect(find.text('alex@example.com'), findsNothing);
      expect(find.text('180 cm'), findsNothing);
      expect(find.text('75 kg'), findsNothing);

      // Retrying recovers cleanly into Account B's profile without stale feedback.
      await tester.tap(find.byKey(const Key('profile_retry_load')));
      await tester.pumpAndSettle();

      expect(find.text('Sam Rivera'), findsWidgets);
      expect(find.text('sam@example.com'), findsOneWidget);
      expect(find.text('165 cm'), findsOneWidget);
      expect(find.text('62 kg'), findsOneWidget);
      expect(find.byKey(const Key('profile_status_success')), findsNothing);
      expect(find.byKey(const Key('profile_refresh_warning')), findsNothing);
      expect(find.byKey(const Key('profile_error')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'ordinary refresh failure continues to show destructive error banner and recovers on retry',
    (tester) async {
      final auth = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
      );
      final data = FakeProfileRepositories(
        existingProfile: existingPersonalProfile(),
        existingFitnessProfile: existingFitnessProfile(),
      );
      final refreshVersion = ValueNotifier(0);
      addTearDown(refreshVersion.dispose);
      await _openProfile(tester, auth, data, refreshVersion: refreshVersion);

      data.profile.loadOverride = const ProfileDataFailure(
        ProfileFailureKind.unavailable,
      );
      refreshVersion.value++;
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('profile_error')), findsOneWidget);
      expect(find.byKey(const Key('profile_refresh_warning')), findsNothing);
      expect(find.byKey(const Key('profile_status_success')), findsNothing);
      expect(find.text('Alex Morgan'), findsWidgets);
      expect(find.text('alex@example.com'), findsOneWidget);
      expect(find.text('180 cm'), findsOneWidget);

      data.profile.loadOverride = null;
      await tester.ensureVisible(find.byKey(const Key('profile_retry_load')));
      await tester.tap(find.byKey(const Key('profile_retry_load')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('profile_error')), findsNothing);
      expect(find.byKey(const Key('profile_refresh_warning')), findsNothing);
      expect(find.text('Alex Morgan'), findsWidgets);
      expect(find.text('180 cm'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}

void _expectLiveRegion(WidgetTester tester, Finder finder) {
  final semantics = tester.ensureSemantics();
  try {
    expect(
      tester
          .getSemantics(finder)
          .getSemanticsData()
          .flagsCollection
          .isLiveRegion,
      isTrue,
    );
  } finally {
    semantics.dispose();
  }
}

Future<void> _openProfile(
  WidgetTester tester,
  FakeAuthRepository auth,
  FakeProfileRepositories data, {
  ValueNotifier<int>? refreshVersion,
  Size size = const Size(420, 900),
  ThemeData? theme,
  double textScale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final controller = AuthSessionController(auth);
  await controller.start();
  addTearDown(controller.dispose);
  final pageKey = UniqueKey();
  await tester.pumpWidget(
    _reducedMotionApp(
      MaterialApp(
        theme: theme ?? AppTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: AuthRepositoryScope(
          repository: auth,
          sessionController: controller,
          child: ProfileRepositoryScope(
            repositories: data.bundle,
            child: Scaffold(
              body: refreshVersion == null
                  ? ProfilePage(key: pageKey)
                  : ValueListenableBuilder<int>(
                      valueListenable: refreshVersion,
                      builder: (context, version, _) =>
                          ProfilePage(key: pageKey, refreshVersion: version),
                    ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  expect(find.byType(ProfilePage), findsOneWidget);
}

Future<void> _tapEdit(WidgetTester tester) async {
  await tester.ensureVisible(find.byKey(const Key('profile_edit')));
  await tester.tap(find.byKey(const Key('profile_edit')));
  await tester.pumpAndSettle();
}

class _GatedProfileRepository implements ProfileRepository {
  _GatedProfileRepository(this._inner, {this.pendingLoad, this.pendingSave});

  final FakeProfileRepository _inner;
  final Completer<ProfileDataResult<PersonalProfile?>>? pendingLoad;
  final Completer<ProfileDataResult<PersonalProfile>>? pendingSave;

  @override
  String? get currentUserId => _inner.currentUserId;

  @override
  Future<ProfileDataResult<PersonalProfile?>> loadCurrentProfile() {
    if (pendingLoad != null && !pendingLoad!.isCompleted) {
      return pendingLoad!.future;
    }
    return _inner.loadCurrentProfile();
  }

  @override
  Future<ProfileDataResult<PersonalProfile>> saveProfile(
    PersonalProfile profile,
  ) {
    if (pendingSave != null && !pendingSave!.isCompleted) {
      return pendingSave!.future;
    }
    return _inner.saveProfile(profile);
  }
}

class _QueuedAuthRepository extends FakeAuthRepository {
  _QueuedAuthRepository({
    required this.accountQueue,
    super.initialStatus,
    super.initialUserId,
  });

  final List<Future<AuthAccountResult>> accountQueue;
  bool _initialAccountServed = false;

  @override
  Future<AuthAccountResult> getAccountProfile() {
    if (!_initialAccountServed) {
      _initialAccountServed = true;
      return Future.value(AuthAccountLoaded(accountProfile));
    }
    if (accountQueue.isNotEmpty) return accountQueue.removeAt(0);
    return Future.value(AuthAccountLoaded(accountProfile));
  }
}

class _QueuedProfileRepository implements ProfileRepository {
  _QueuedProfileRepository(this._inner, this._loadQueue);

  final FakeProfileRepository _inner;
  final List<Future<ProfileDataResult<PersonalProfile?>>> _loadQueue;

  @override
  String? get currentUserId => _inner.currentUserId;

  @override
  Future<ProfileDataResult<PersonalProfile?>> loadCurrentProfile() {
    if (_loadQueue.isNotEmpty) return _loadQueue.removeAt(0);
    return _inner.loadCurrentProfile();
  }

  @override
  Future<ProfileDataResult<PersonalProfile>> saveProfile(
    PersonalProfile profile,
  ) => _inner.saveProfile(profile);
}

class _QueuedFitnessProfileRepository implements FitnessProfileRepository {
  _QueuedFitnessProfileRepository(this._inner, this._loadQueue);

  final FakeFitnessProfileRepository _inner;
  final List<Future<ProfileDataResult<FitnessProfile?>>> _loadQueue;

  @override
  String? get currentUserId => _inner.currentUserId;

  @override
  Future<ProfileDataResult<FitnessProfile?>> loadCurrentFitnessProfile() {
    if (_loadQueue.isNotEmpty) return _loadQueue.removeAt(0);
    return _inner.loadCurrentFitnessProfile();
  }

  @override
  Future<ProfileDataResult<FitnessProfile>> saveFitnessProfile(
    FitnessProfile profile,
  ) => _inner.saveFitnessProfile(profile);
}

class _VersionedFitnessProfileRepository implements FitnessProfileRepository {
  _VersionedFitnessProfileRepository(this._inner);

  final FakeFitnessProfileRepository _inner;
  DateTime _clock = DateTime.utc(2026, 1, 1, 12);

  @override
  String? get currentUserId => _inner.currentUserId;

  @override
  Future<ProfileDataResult<FitnessProfile?>> loadCurrentFitnessProfile() =>
      _inner.loadCurrentFitnessProfile();

  @override
  Future<ProfileDataResult<FitnessProfile>> saveFitnessProfile(
    FitnessProfile profile,
  ) {
    final existing = _inner.existingProfile;
    if (existing?.updatedAt != null &&
        profile.updatedAt != existing!.updatedAt) {
      return Future.value(
        const ProfileDataFailure<FitnessProfile>(ProfileFailureKind.conflict),
      );
    }
    _clock = _clock.add(const Duration(minutes: 1));
    final saved = FitnessProfile(
      userId: profile.userId,
      currentWeightKg: profile.currentWeightKg,
      preferredWeightUnit: profile.preferredWeightUnit,
      activityLevel: profile.activityLevel,
      experienceLevel: profile.experienceLevel,
      goalCategory: profile.goalCategory,
      createdAt: existing?.createdAt ?? _clock,
      updatedAt: _clock,
    );
    _inner.saveCalls++;
    _inner.savedProfiles.add(saved);
    _inner.existingProfile = saved;
    return Future.value(ProfileDataSuccess(saved));
  }
}

class _TestWeightRecords implements WeightRecordRepository {
  final List<WeightRecord> values = [];

  @override
  Future<WeightResult<WeightRecord>> create(WeightRecordDraft draft) =>
      throw UnimplementedError();

  @override
  Future<WeightResult<void>> delete(
    String id, {
    required DateTime expectedUpdatedAt,
  }) => throw UnimplementedError();

  @override
  Future<WeightResult<WeightRecord?>> get(String id) async =>
      WeightSuccess(values.where((r) => r.id == id).firstOrNull);

  @override
  Future<WeightResult<WeightRecord?>> getLatest() async =>
      WeightSuccess(values.firstOrNull);

  @override
  Future<WeightResult<List<WeightRecord>>> listHistory({
    DateTime? from,
    DateTime? through,
    DateTime? beforeDate,
    String? beforeId,
    int limit = 30,
  }) async => WeightSuccess(List.unmodifiable(values.take(limit)));

  @override
  Future<WeightResult<WeightRecord>> update(
    String id,
    WeightRecordDraft draft, {
    required DateTime expectedUpdatedAt,
  }) => throw UnimplementedError();
}

class _TestWeightGoals implements WeightGoalRepository {
  @override
  Future<WeightResult<WeightGoal>> create(WeightGoalDraft draft) =>
      throw UnimplementedError();

  @override
  Future<WeightResult<WeightGoal?>> getCurrent() async =>
      const WeightSuccess(null);

  @override
  Future<WeightResult<WeightGoal>> update(
    String id,
    WeightGoalDraft draft, {
    required DateTime expectedUpdatedAt,
  }) => throw UnimplementedError();
}

class _PendingSignOutAuthRepository extends FakeAuthRepository {
  _PendingSignOutAuthRepository({required this.pendingSignOut})
    : super(initialStatus: AuthSessionStatus.authenticated);

  Completer<AuthOperationResult> pendingSignOut;

  @override
  Future<AuthOperationResult> signOut() async {
    logoutCalls++;
    final result = await pendingSignOut.future;
    if (result is AuthOperationSuccess) {
      emitSession(AuthSessionStatus.unauthenticated);
    }
    return result;
  }
}

Future<void> _pumpSettleSafe(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump();
}

Widget _reducedMotionApp(Widget app) => FitTrackMotionScope(
  config: const FitTrackMotionConfig(reducedMotion: true),
  child: app,
);
