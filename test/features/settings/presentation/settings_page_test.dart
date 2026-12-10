import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/app/fit_track_app.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/features/nutrition/presentation/nutrition_goals_page.dart';
import 'package:fittrack/features/profile/domain/fitness_profile.dart';
import 'package:fittrack/features/profile/domain/personal_profile.dart';
import 'package:fittrack/features/profile/domain/profile_values.dart';
import 'package:fittrack/features/profile/presentation/fitness_goals_page.dart';
import 'package:fittrack/features/profile/presentation/profile_page.dart';
import 'package:fittrack/features/settings/domain/appearance_preference.dart';
import 'package:fittrack/features/settings/presentation/settings_page.dart';
import 'package:fittrack/features/weight/presentation/weight_management_page.dart';

import '../../../fakes/fake_appearance_preference_repository.dart';
import '../../../fakes/fake_auth_repository.dart';
import '../../../fakes/fake_profile_repositories.dart';

void main() {
  testWidgets('Profile opens Settings and system back restores Profile tab', (
    tester,
  ) async {
    final harness = await _openSettings(tester);
    addTearDown(harness.dispose);

    expect(find.byType(SettingsPage), findsOneWidget);
    expect(find.text('App preferences'), findsOneWidget);
    expect(find.text('Personal settings'), findsOneWidget);
    expect(find.byKey(const Key('settings_edit_profile')), findsOneWidget);
    expect(find.byKey(const Key('settings_fitness_targets')), findsOneWidget);
    expect(find.byKey(const Key('settings_nutrition_goals')), findsOneWidget);
    expect(find.byKey(const Key('settings_weight_management')), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(ProfilePage), findsOneWidget);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      4,
    );
  });

  testWidgets('Settings reuses the existing combined profile editor', (
    tester,
  ) async {
    final harness = await _openSettings(tester);
    addTearDown(harness.dispose);

    await tester.ensureVisible(find.byKey(const Key('settings_edit_profile')));
    await tester.tap(find.byKey(const Key('settings_edit_profile')));
    await tester.pumpAndSettle();

    expect(find.byType(SettingsPage), findsNothing);
    expect(find.byType(ProfilePage), findsOneWidget);
    expect(find.byKey(const Key('profile_save_name')), findsOneWidget);
    expect(find.byKey(const Key('profile_display_name')), findsOneWidget);
    expect(find.byKey(const Key('profile_activity')), findsOneWidget);
  });

  testWidgets('goal, nutrition target, and weight routes reuse their screens', (
    tester,
  ) async {
    final harness = await _openSettings(tester);
    addTearDown(harness.dispose);

    await tester.ensureVisible(
      find.byKey(const Key('settings_fitness_targets')),
    );
    await tester.tap(find.byKey(const Key('settings_fitness_targets')));
    await tester.pumpAndSettle();
    expect(find.byType(FitnessGoalsPage), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.ensureVisible(
      find.byKey(const Key('settings_nutrition_goals')),
    );
    await tester.tap(find.byKey(const Key('settings_nutrition_goals')));
    await tester.pumpAndSettle();
    expect(find.byType(NutritionGoalsPage), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.ensureVisible(
      find.byKey(const Key('settings_weight_management')),
    );
    await tester.tap(find.byKey(const Key('settings_weight_management')));
    await tester.pumpAndSettle();
    expect(find.byType(WeightManagementPage), findsOneWidget);
  });

  testWidgets('appearance control updates the app theme from Settings', (
    tester,
  ) async {
    tester.binding.platformDispatcher.platformBrightnessTestValue =
        Brightness.light;
    addTearDown(
      tester.binding.platformDispatcher.clearPlatformBrightnessTestValue,
    );
    final harness = await _openSettings(tester);
    addTearDown(harness.dispose);

    await tester.ensureVisible(find.byKey(const Key('appearance_dark')));
    await tester.tap(find.byKey(const Key('appearance_dark')));
    await tester.pumpAndSettle();
    expect(
      Theme.of(tester.element(find.byType(SettingsPage))).brightness,
      Brightness.dark,
    );
    expect(harness.appearance.stored, AppearancePreference.dark);
  });

  testWidgets(
    'signed-out session removes personal settings without stale data',
    (tester) async {
      final harness = await _openSettings(tester);
      addTearDown(harness.dispose);

      await harness.auth.signOut();
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('settings_signed_out_message')),
        findsOneWidget,
      );
      expect(
        tester
            .widget<SettingsNavigationTile>(
              find.byKey(const Key('settings_edit_profile')),
            )
            .onTap,
        isNull,
      );
      expect(find.text('Alex Morgan'), findsNothing);
      expect(find.byKey(const Key('appearance_system')), findsOneWidget);
    },
  );

  testWidgets(
    'account switch while Settings is open reloads instead of editing stale data',
    (tester) async {
      final harness = await _openSettings(tester);
      addTearDown(harness.dispose);
      const switchedOwner = '123e4567-e89b-42d3-a456-426614174099';
      harness.profiles
        ..profile.ownerUserId = switchedOwner
        ..fitness.ownerUserId = switchedOwner;
      harness.profiles.profile.existingProfile = PersonalProfile(
        userId: switchedOwner,
        fullName: 'Jordan Lee',
        preferredMeasurementUnit: MeasurementSystem.metric,
      );
      harness.profiles.fitness.existingProfile = FitnessProfile(
        userId: switchedOwner,
        preferredWeightUnit: WeightUnit.kg,
      );
      harness.auth.accountProfile = const AuthAccountProfile(
        email: 'jordan@example.com',
        fullName: 'Jordan Lee',
      );

      await tester.ensureVisible(
        find.byKey(const Key('settings_edit_profile')),
      );
      await tester.tap(find.byKey(const Key('settings_edit_profile')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('profile_save_name')), findsNothing);
      expect(find.text('Jordan Lee'), findsWidgets);
      expect(find.text('Alex Morgan'), findsNothing);
    },
  );

  testWidgets('Settings fits a narrow layout and exposes labeled actions', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final harness = await _openSettings(tester);
    addTearDown(harness.dispose);

    expect(
      find.bySemanticsLabel(
        RegExp('Personal and fitness profile.*measurements'),
      ),
      findsOneWidget,
    );
    await tester.ensureVisible(
      find.byKey(const Key('settings_weight_management')),
    );
    expect(tester.takeException(), isNull);
  });
}

Future<_SettingsHarness> _openSettings(WidgetTester tester) async {
  final auth = FakeAuthRepository(
    initialStatus: AuthSessionStatus.authenticated,
  );
  final session = AuthSessionController(auth);
  final profiles = FakeProfileRepositories(
    existingProfile: existingPersonalProfile(),
    existingFitnessProfile: existingFitnessProfile(),
  );
  final appearance = FakeAppearancePreferenceRepository();
  final harness = _SettingsHarness(auth, session, profiles, appearance);
  await tester.pumpWidget(
    FitTrackApp(
      authRepository: auth,
      profileRepositories: profiles.bundle,
      sessionController: session,
      appearancePreferenceRepository: appearance,
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Profile').last);
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.byKey(const Key('profile_open_settings')));
  await tester.tap(find.byKey(const Key('profile_open_settings')));
  await tester.pumpAndSettle();
  return harness;
}

class _SettingsHarness {
  const _SettingsHarness(
    this.auth,
    this.session,
    this.profiles,
    this.appearance,
  );

  final FakeAuthRepository auth;
  final AuthSessionController session;
  final FakeProfileRepositories profiles;
  final FakeAppearancePreferenceRepository appearance;

  void dispose() {
    session.dispose();
    auth.changes.close();
  }
}
