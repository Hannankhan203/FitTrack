import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/app/fit_track_app.dart';
import 'package:fittrack/core/constants/app_spacing.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/features/account_data/domain/account_data_repository.dart';
import 'package:fittrack/features/account_data/domain/personal_data_export.dart';
import 'package:fittrack/features/account_data/presentation/personal_data_repository_scope.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/features/auth/presentation/auth_repository_scope.dart';
import 'package:fittrack/features/auth/presentation/change_password_page.dart';
import 'package:fittrack/features/auth/presentation/login_page.dart';
import 'package:fittrack/features/nutrition/presentation/nutrition_goals_page.dart';
import 'package:fittrack/features/profile/domain/fitness_profile.dart';
import 'package:fittrack/features/profile/domain/personal_profile.dart';
import 'package:fittrack/features/profile/domain/profile_values.dart';
import 'package:fittrack/features/profile/presentation/fitness_goals_page.dart';
import 'package:fittrack/features/profile/presentation/profile_page.dart';
import 'package:fittrack/features/profile/presentation/profile_repository_scope.dart';
import 'package:fittrack/features/settings/domain/appearance_preference.dart';
import 'package:fittrack/features/settings/domain/notification_preference.dart';
import 'package:fittrack/features/settings/presentation/notification_preferences_panel.dart';
import 'package:fittrack/features/settings/presentation/settings_page.dart';
import 'package:fittrack/features/settings/presentation/privacy_information_page.dart';
import 'package:fittrack/features/weight/domain/weight_goal.dart';
import 'package:fittrack/features/weight/domain/weight_record.dart';
import 'package:fittrack/features/weight/domain/weight_repository.dart';
import 'package:fittrack/features/weight/presentation/weight_management_page.dart';

import '../../../fakes/fake_appearance_preference_repository.dart';
import '../../../fakes/fake_auth_repository.dart';
import '../../../fakes/fake_notification_preferences_repository.dart';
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
    expect(find.byKey(const Key('settings_change_password')), findsOneWidget);
    expect(find.byKey(const Key('settings_personal_data')), findsOneWidget);
    expect(
      find.byKey(const Key('settings_privacy_information')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('settings_fitness_targets')), findsOneWidget);
    expect(find.byKey(const Key('settings_nutrition_goals')), findsOneWidget);
    expect(find.byKey(const Key('settings_weight_management')), findsOneWidget);
    await tester.ensureVisible(
      find.byKey(const Key('settings_change_password')),
    );
    await tester.tap(find.byKey(const Key('settings_change_password')));
    await tester.pumpAndSettle();
    expect(find.byType(ChangePasswordPage), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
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

  testWidgets('Privacy information links to the existing profile controls', (
    tester,
  ) async {
    final harness = await _openSettings(tester);
    addTearDown(harness.dispose);

    await tester.ensureVisible(
      find.byKey(const Key('settings_privacy_information')),
    );
    await tester.tap(find.byKey(const Key('settings_privacy_information')));
    await tester.pumpAndSettle();
    expect(find.byType(PrivacyInformationPage), findsOneWidget);
    for (
      var attempt = 0;
      attempt < 6 &&
          find.byKey(const Key('privacy_manage_profile')).evaluate().isEmpty;
      attempt++
    ) {
      await tester.drag(find.byType(ListView).first, const Offset(0, -700));
      await tester.pumpAndSettle();
    }
    expect(
      tester
          .widget<SettingsNavigationTile>(
            find.byKey(const Key('privacy_manage_profile')),
          )
          .onTap,
      isNotNull,
    );
    expect(
      tester
          .widget<SettingsNavigationTile>(
            find.byKey(const Key('privacy_manage_account_data')),
          )
          .onTap,
      isNull,
    );
    tester
        .widget<SettingsNavigationTile>(
          find.byKey(const Key('privacy_manage_profile')),
        )
        .onTap!
        .call();
    await tester.pumpAndSettle();
    expect(find.byType(ProfilePage), findsOneWidget);
    expect(find.byKey(const Key('profile_display_name')), findsOneWidget);
  });

  testWidgets(
    'privacy information remains readable in light/dark narrow layouts',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      for (final theme in [ThemeData(), ThemeData.dark()]) {
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              theme: theme,
              home: PrivacyInformationPage(onEditProfile: () {}),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Privacy information'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets('privacy information remains scrollable with enlarged text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      _reducedMotionApp(
        MaterialApp(
          theme: ThemeData.dark(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: PrivacyInformationPage(onEditProfile: () {}),
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (var index = 0; index < 6; index++) {
      await tester.drag(find.byType(ListView), const Offset(0, -700));
      await tester.pumpAndSettle();
    }
    expect(
      tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position
          .pixels,
      greaterThan(0),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'privacy disclosures match current storage and service behavior',
    (tester) async {
      tester.view.physicalSize = const Size(900, 5000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(home: PrivacyInformationPage(onEditProfile: () {})),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('remain on this device'), findsOneWidget);
      expect(
        find.textContaining(
          'does not currently request notification permission',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Provider-managed backups'), findsOneWidget);
      expect(
        find.textContaining(
          'not a statement of legal or regulatory certification',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets('Settings reuses the existing combined profile editor', (
    tester,
  ) async {
    final harness = await _openSettings(tester);
    addTearDown(harness.dispose);
    final profileLoadsBeforeEdit = harness.profiles.profile.loadCalls;
    final fitnessLoadsBeforeEdit = harness.profiles.fitness.loadCalls;
    harness.profiles.profile.existingProfile = existingPersonalProfile(
      fullName: 'Alex Updated',
    );
    harness.profiles.fitness.existingProfile = FitnessProfile(
      userId: fakeProfileUserId,
      currentWeightKg: 80,
      preferredWeightUnit: WeightUnit.kg,
      activityLevel: ActivityLevel.veryActive,
      experienceLevel: FitnessExperience.beginner,
      goalCategory: FitnessGoalCategory.maintainWeight,
    );

    await tester.ensureVisible(find.byKey(const Key('settings_edit_profile')));
    await tester.tap(find.byKey(const Key('settings_edit_profile')));
    await tester.pumpAndSettle();

    expect(find.byType(SettingsPage), findsNothing);
    expect(find.byType(ProfilePage), findsOneWidget);
    expect(find.byKey(const Key('profile_save_name')), findsOneWidget);
    expect(find.byKey(const Key('profile_display_name')), findsOneWidget);
    expect(find.byKey(const Key('profile_activity')), findsOneWidget);
    expect(harness.profiles.profile.loadCalls, profileLoadsBeforeEdit + 1);
    expect(harness.profiles.fitness.loadCalls, fitnessLoadsBeforeEdit + 1);
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('profile_display_name')))
          .controller
          ?.text,
      'Alex Updated',
    );
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('profile_weight')))
          .controller
          ?.text,
      '80',
    );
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
    expect(find.text('Daily nutrition goals'), findsOneWidget);
    expect(
      find.text('Calories and macros used by Home daily progress'),
      findsOneWidget,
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

  testWidgets('each reminder preference can be enabled independently', (
    tester,
  ) async {
    final harness = await _openSettings(tester);
    addTearDown(harness.dispose);

    for (final preference in NotificationPreference.values) {
      final key = Key('notification_${preference.storageKey}');
      await tester.ensureVisible(find.byKey(key));
      await tester.tap(
        find.descendant(of: find.byKey(key), matching: find.byType(Switch)),
      );
      await tester.pumpAndSettle();
      expect(harness.notifications.enabled, contains(preference));
      expect(
        harness.notifications.enabled.length,
        NotificationPreference.values
                .takeWhile((value) => value != preference)
                .length +
            1,
      );
    }

    for (final preference in NotificationPreference.values) {
      final key = Key('notification_${preference.storageKey}');
      await tester.ensureVisible(find.byKey(key));
      await tester.tap(
        find.descendant(of: find.byKey(key), matching: find.byType(Switch)),
      );
      await tester.pumpAndSettle();
      expect(harness.notifications.enabled, isNot(contains(preference)));
    }

    expect(
      find.textContaining(
        'does not currently check OS notification permission',
      ),
      findsOneWidget,
    );
    expect(
      find.textContaining('schedule and deliver reminders'),
      findsOneWidget,
    );
    expect(find.text('OS notification permission: granted'), findsNothing);
  });

  testWidgets('failed save restores switch and displays an error', (
    tester,
  ) async {
    final notifications = FakeNotificationPreferencesRepository(
      saveError: StateError('sensitive storage details'),
    );
    final harness = await _openSettings(tester, notifications: notifications);
    addTearDown(harness.dispose);
    final key = const Key('notification_workout');
    await tester.ensureVisible(find.byKey(key));
    await tester.tap(
      find.descendant(of: find.byKey(key), matching: find.byType(Switch)),
    );
    await tester.pumpAndSettle();

    expect(tester.widget<SwitchListTile>(find.byKey(key)).value, isFalse);
    expect(
      find.byKey(const Key('notification_preferences_error')),
      findsOneWidget,
    );
    expect(
      find.ancestor(
        of: find.byKey(const Key('notification_preferences_error')),
        matching: find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.liveRegion == true,
        ),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(NotificationPreferencesPanel),
        matching: find.byWidgetPredicate(
          (w) =>
              w is Semantics &&
              w.properties.header == true &&
              w.properties.label == 'Notification preferences',
        ),
      ),
      findsOneWidget,
    );
    expect(find.textContaining('sensitive storage details'), findsNothing);
  });

  testWidgets('notification controls render in light and dark themes', (
    tester,
  ) async {
    for (final preference in [
      AppearancePreference.light,
      AppearancePreference.dark,
    ]) {
      final harness = await _openSettings(
        tester,
        appearancePreference: preference,
      );
      final expectedBrightness = preference == AppearancePreference.dark
          ? Brightness.dark
          : Brightness.light;
      expect(
        Theme.of(tester.element(find.byType(SettingsPage))).brightness,
        expectedBrightness,
      );
      expect(find.byKey(const Key('notification_workout')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      harness.dispose();
    }
  });

  testWidgets(
    'signed-out session removes personal settings without stale data',
    (tester) async {
      final harness = await _openSettings(tester);
      addTearDown(harness.dispose);

      final workoutKey = const Key('notification_workout');
      await tester.ensureVisible(find.byKey(workoutKey));
      await tester.tap(
        find.descendant(
          of: find.byKey(workoutKey),
          matching: find.byType(Switch),
        ),
      );
      await tester.pumpAndSettle();

      await harness.auth.signOut();
      await tester.pumpAndSettle();

      expect(find.byType(LoginPage), findsOneWidget);
      expect(find.byType(SettingsPage), findsNothing);
      expect(find.text('Alex Morgan'), findsNothing);
      expect(
        harness.notifications.enabled,
        contains(NotificationPreference.workout),
      );
    },
  );

  testWidgets(
    'account switch resets Settings and preserves installation preferences',
    (tester) async {
      final harness = await _openSettings(
        tester,
        appearancePreference: AppearancePreference.dark,
        notifications: FakeNotificationPreferencesRepository(
          enabled: {NotificationPreference.hydration},
        ),
      );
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
      harness.auth.emitSession(
        AuthSessionStatus.authenticated,
        userId: switchedOwner,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('profile_save_name')), findsNothing);
      expect(find.byKey(const Key('settings_edit_profile')), findsNothing);
      expect(harness.appearance.stored, AppearancePreference.dark);
      expect(
        harness.notifications.enabled,
        contains(NotificationPreference.hydration),
      );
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

  testWidgets('Settings standardizes Personal settings divider indentation', (
    tester,
  ) async {
    final harness = await _openSettings(tester);
    addTearDown(harness.dispose);

    final dividers = tester
        .widgetList<Divider>(
          find.descendant(
            of: find.byType(SettingsPage),
            matching: find.byType(Divider),
          ),
        )
        .toList();
    expect(dividers, hasLength(3));
    for (final divider in dividers) {
      expect(divider.indent, 56);
    }
    expect(
      find.text(
        'Weight history, measurements, and goal, separate from Profile weight',
      ),
      findsOneWidget,
    );
  });

  testWidgets(
    'Settings Weight Management Open Profile returns to existing Profile editor',
    (tester) async {
      final now = DateTime.now().toUtc();
      final weightRepositories = WeightRepositories(
        records: _SingleRecordWeightRepository(
          WeightRecord(
            id: '123e4567-e89b-42d3-a456-426614174101',
            ownerUserId: fakeProfileUserId,
            weightKg: 75,
            measuredOn: DateTime(now.year, now.month, now.day),
            createdAt: now,
            updatedAt: now,
          ),
        ),
        goals: _EmptyWeightGoalRepository(),
        authenticatedUserId: () => fakeProfileUserId,
      );
      final harness = await _openSettings(
        tester,
        weightRepositories: weightRepositories,
      );
      addTearDown(harness.dispose);

      await tester.ensureVisible(
        find.byKey(const Key('settings_weight_management')),
      );
      await tester.tap(find.byKey(const Key('settings_weight_management')));
      await tester.pumpAndSettle();
      expect(find.byType(WeightManagementPage), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Update Profile details'),
        400,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('weight_management_scroll')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.tap(find.text('Update Profile details'));
      await tester.pumpAndSettle();

      expect(find.byType(WeightManagementPage), findsNothing);
      expect(find.byType(SettingsPage), findsNothing);
      expect(find.byType(ProfilePage), findsOneWidget);
      expect(find.byKey(const Key('profile_save_name')), findsOneWidget);
    },
  );

  testWidgets(
    'PrivacyInformationPage applies SafeArea, reading width, shared tiles, divider indent, and headers',
    (tester) async {
      tester.view.physicalSize = const Size(1024, 5000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(home: PrivacyInformationPage(onEditProfile: () {})),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.ancestor(
          of: find.byType(ListView),
          matching: find.byType(SafeArea),
        ),
        findsOneWidget,
      );
      expect(
        tester.getSize(find.byKey(const Key('privacy_manage_profile'))).width,
        lessThanOrEqualTo(AppSizes.pageContentReading),
      );
      expect(
        tester
            .widget<SettingsNavigationTile>(
              find.byKey(const Key('privacy_manage_profile')),
            )
            .title,
        'Inspect profile and fitness information',
      );
      expect(
        tester
            .widget<SettingsNavigationTile>(
              find.byKey(const Key('privacy_manage_account_data')),
            )
            .title,
        'Export data or delete account',
      );
      expect(
        tester
            .widget<Divider>(
              find.descendant(
                of: find.byType(PrivacyInformationPage),
                matching: find.byType(Divider),
              ),
            )
            .indent,
        56,
      );
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is Semantics &&
              w.properties.header == true &&
              w.properties.label ==
                  'What FitTrack stores and what you can control',
        ),
        findsOneWidget,
      );
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is Semantics &&
              w.properties.header == true &&
              w.properties.label == 'Privacy controls',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Settings heading hierarchy avoids duplicate Notification preferences headers',
    (tester) async {
      final harness = await _openSettings(tester);
      addTearDown(harness.dispose);

      expect(
        find.byWidgetPredicate(
          (w) =>
              w is Semantics &&
              w.properties.header == true &&
              w.properties.label == 'App preferences',
        ),
        findsOneWidget,
      );
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is Semantics &&
              w.properties.header == true &&
              w.properties.label == 'Appearance',
        ),
        findsOneWidget,
      );
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is Semantics &&
              w.properties.header == true &&
              w.properties.label == 'Notification preferences',
        ),
        findsOneWidget,
      );
      expect(find.text('Notification preferences'), findsOneWidget);
    },
  );

  testWidgets(
    'PrivacyInformationPage updates control availability when auth session changes',
    (tester) async {
      final auth = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
      );
      final session = AuthSessionController(auth);
      await session.start();
      addTearDown(() {
        session.dispose();
        auth.changes.close();
      });
      final profiles = FakeProfileRepositories(
        existingProfile: existingPersonalProfile(),
        existingFitnessProfile: existingFitnessProfile(),
      );
      final personalData = _StubPersonalDataRepository();

      await tester.pumpWidget(
        AuthRepositoryScope(
          repository: auth,
          sessionController: session,
          child: ProfileRepositoryScope(
            repositories: profiles.bundle,
            child: PersonalDataRepositoryScope(
              repository: personalData,
              child: _reducedMotionApp(
                MaterialApp(
                  home: PrivacyInformationPage(onEditProfile: () {}),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        tester
            .widget<SettingsNavigationTile>(
              find.byKey(const Key('privacy_manage_profile')),
            )
            .onTap,
        isNotNull,
      );
      expect(
        tester
            .widget<SettingsNavigationTile>(
              find.byKey(const Key('privacy_manage_account_data')),
            )
            .onTap,
        isNotNull,
      );

      auth.emitSession(AuthSessionStatus.unauthenticated);
      await tester.pumpAndSettle();

      expect(
        tester
            .widget<SettingsNavigationTile>(
              find.byKey(const Key('privacy_manage_profile')),
            )
            .onTap,
        isNull,
      );
      expect(
        tester
            .widget<SettingsNavigationTile>(
              find.byKey(const Key('privacy_manage_account_data')),
            )
            .onTap,
        isNull,
      );

      auth.emitSession(
        AuthSessionStatus.authenticated,
        userId: fakeProfileUserId,
      );
      await tester.pumpAndSettle();

      expect(
        tester
            .widget<SettingsNavigationTile>(
              find.byKey(const Key('privacy_manage_profile')),
            )
            .onTap,
        isNotNull,
      );
      expect(
        tester
            .widget<SettingsNavigationTile>(
              find.byKey(const Key('privacy_manage_account_data')),
            )
            .onTap,
        isNotNull,
      );
    },
  );

  testWidgets(
    'SettingsPage constrains desktop content width to AppSizes.pageContentCompact',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final harness = await _openSettings(tester);
      addTearDown(harness.dispose);

      expect(
        tester
            .getSize(find.byKey(const Key('settings_privacy_information')))
            .width,
        lessThanOrEqualTo(AppSizes.pageContentCompact),
      );
    },
  );
}

Future<_SettingsHarness> _openSettings(
  WidgetTester tester, {
  FakeNotificationPreferencesRepository? notifications,
  AppearancePreference appearancePreference = AppearancePreference.system,
  WeightRepositories? weightRepositories,
}) async {
  final auth = FakeAuthRepository(
    initialStatus: AuthSessionStatus.authenticated,
  );
  final session = AuthSessionController(auth);
  final profiles = FakeProfileRepositories(
    existingProfile: existingPersonalProfile(),
    existingFitnessProfile: existingFitnessProfile(),
  );
  final appearance = FakeAppearancePreferenceRepository(
    stored: appearancePreference,
  );
  notifications ??= FakeNotificationPreferencesRepository();
  final harness = _SettingsHarness(
    auth,
    session,
    profiles,
    appearance,
    notifications,
  );
  await tester.pumpWidget(
    _reducedMotionApp(
      FitTrackApp(
        authRepository: auth,
        profileRepositories: profiles.bundle,
        weightRepositories: weightRepositories,
        sessionController: session,
        appearancePreferenceRepository: appearance,
        notificationPreferencesRepository: notifications,
      ),
    ),
  );
  await _pumpSettleSafe(tester);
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
    this.notifications,
  );

  final FakeAuthRepository auth;
  final AuthSessionController session;
  final FakeProfileRepositories profiles;
  final FakeAppearancePreferenceRepository appearance;
  final FakeNotificationPreferencesRepository notifications;

  void dispose() {
    session.dispose();
    auth.changes.close();
  }
}

class _SingleRecordWeightRepository implements WeightRecordRepository {
  _SingleRecordWeightRepository(this.record);
  final WeightRecord record;

  @override
  Future<WeightResult<WeightRecord>> create(WeightRecordDraft draft) async =>
      const WeightFailure(WeightFailureKind.unavailable);

  @override
  Future<WeightResult<void>> delete(
    String id, {
    required DateTime expectedUpdatedAt,
  }) async => const WeightFailure(WeightFailureKind.unavailable);

  @override
  Future<WeightResult<WeightRecord?>> get(String id) async =>
      WeightSuccess(id == record.id ? record : null);

  @override
  Future<WeightResult<WeightRecord?>> getLatest() async =>
      WeightSuccess(record);

  @override
  Future<WeightResult<List<WeightRecord>>> listHistory({
    DateTime? from,
    DateTime? through,
    DateTime? beforeDate,
    String? beforeId,
    int limit = 30,
  }) async => WeightSuccess(beforeDate == null ? [record] : const []);

  @override
  Future<WeightResult<WeightRecord>> update(
    String id,
    WeightRecordDraft draft, {
    required DateTime expectedUpdatedAt,
  }) async => const WeightFailure(WeightFailureKind.unavailable);
}

class _EmptyWeightGoalRepository implements WeightGoalRepository {
  @override
  Future<WeightResult<WeightGoal>> create(WeightGoalDraft draft) async =>
      const WeightFailure(WeightFailureKind.unavailable);

  @override
  Future<WeightResult<WeightGoal?>> getCurrent() async =>
      const WeightSuccess(null);

  @override
  Future<WeightResult<WeightGoal>> update(
    String id,
    WeightGoalDraft draft, {
    required DateTime expectedUpdatedAt,
  }) async => const WeightFailure(WeightFailureKind.unavailable);
}

class _StubPersonalDataRepository implements PersonalDataRepository {
  @override
  String? get currentUserId => fakeProfileUserId;

  @override
  int get identityRevision => 0;

  @override
  Future<PersonalDataExport> exportPersonalData(
    String expectedUserId, {
    PersonalDataExportCancellation? cancellation,
    void Function(int completedCategories, int totalCategories)? onProgress,
  }) async =>
      const PersonalDataExport([], isComplete: true, unavailableCategories: []);

  @override
  Future<AccountDeletionResult> getAccountDeletionStatus(
    String operationId,
  ) async => const AccountDeletionFailure('Unavailable.');

  @override
  Future<AccountDeletionResult> requestAccountDeletion({
    required String expectedUserId,
    required String currentPassword,
    required String operationId,
  }) async => const AccountDeletionFailure('Unavailable.');
}

Widget _reducedMotionApp(Widget app) => FitTrackMotionScope(
  config: const FitTrackMotionConfig(reducedMotion: true),
  child: app,
);

Future<void> _pumpSettleSafe(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump();
}
