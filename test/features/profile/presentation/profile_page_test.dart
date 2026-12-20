import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/features/profile/domain/profile_data_result.dart';
import 'package:fittrack/features/profile/domain/personal_profile.dart';
import 'package:fittrack/features/profile/domain/profile_values.dart';
import 'package:fittrack/features/profile/presentation/profile_page.dart';
import 'package:fittrack/features/profile/presentation/fitness_goals_page.dart';
import 'package:fittrack/features/nutrition/presentation/nutrition_goals_page.dart';
import 'package:fittrack/features/profile/presentation/profile_repository_scope.dart';
import 'package:fittrack/features/auth/presentation/auth_repository_scope.dart';

import '../../../fakes/fake_auth_repository.dart';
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
    await tester.pumpAndSettle();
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

    expect(find.byKey(const Key('open_fitness_goals')), findsOneWidget);
    expect(
      find.byKey(const Key('profile_open_nutrition_goals')),
      findsOneWidget,
    );
    expect(find.text('Fitness goals and targets'), findsOneWidget);
    expect(find.text('Daily nutrition goals'), findsOneWidget);
    expect(find.text('Manage daily nutrition goals'), findsOneWidget);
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
    expect(
      find.text('Enter a name between 1 and 80 characters.'),
      findsOneWidget,
    );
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
      theme: ThemeData.dark(useMaterial3: true),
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
    data.profile.loadOverride = null;
    await tester.ensureVisible(find.byKey(const Key('profile_retry_load')));
    await tester.tap(find.byKey(const Key('profile_retry_load')));
    await tester.pumpAndSettle();
    expect(find.text('Alex Morgan'), findsWidgets);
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
    expect(find.textContaining('Enter a name'), findsOneWidget);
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
      expect(data.profile.saveCalls, 2);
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
  await tester.pumpWidget(
    MaterialApp(
      theme: theme ?? ThemeData(useMaterial3: true),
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
                ? const ProfilePage()
                : ValueListenableBuilder<int>(
                    valueListenable: refreshVersion,
                    builder: (context, version, _) =>
                        ProfilePage(refreshVersion: version),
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
