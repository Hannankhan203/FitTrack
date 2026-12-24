import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fittrack/core/motion/ambient_ticker_controller.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/account_data/presentation/personal_data_page.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/features/auth/presentation/auth_repository_scope.dart';
import 'package:fittrack/features/settings/domain/appearance_preference.dart';
import 'package:fittrack/features/settings/domain/notification_preference.dart';
import 'package:fittrack/features/settings/presentation/appearance_controller.dart';
import 'package:fittrack/features/settings/presentation/appearance_controller_scope.dart';
import 'package:fittrack/features/settings/presentation/appearance_preference_panel.dart';
import 'package:fittrack/features/settings/presentation/notification_preferences_controller.dart';
import 'package:fittrack/features/settings/presentation/notification_preferences_controller_scope.dart';
import 'package:fittrack/features/settings/presentation/notification_preferences_panel.dart';
import 'package:fittrack/features/settings/presentation/privacy_information_page.dart';
import 'package:fittrack/features/settings/presentation/settings_page.dart';
import 'package:fittrack/core/motion/fit_track_ambient_backdrop.dart';
import 'package:fittrack/core/motion/fit_track_animated_gradient.dart';
import 'package:fittrack/core/motion/fit_track_flowing_lines.dart';

import '../../../fakes/fake_appearance_preference_repository.dart';
import '../../../fakes/fake_auth_repository.dart';
import '../../../fakes/fake_notification_preferences_repository.dart';

const _settingsHostKey = Key('settings_header_motion_host');
const _settingsBackdropKey = Key('settings_header_motion_backdrop');
const _privacyHostKey = Key('privacy_header_motion_host');
const _privacyBackdropKey = Key('privacy_header_motion_backdrop');
const _confirmPulseKey = Key('appearance_confirm_pulse');

Future<void> _pumpSettleSafe(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump();
}

AmbientTickerController _controllerOf(WidgetTester tester, Key backdropKey) =>
    AmbientMotionScope.maybeControllerOf(
      tester.element(find.byKey(backdropKey)),
    )!;

Future<
  ({
    FakeAuthRepository auth,
    AuthSessionController session,
    FakeAppearancePreferenceRepository appearanceRepo,
    AppearanceController appearance,
    FakeNotificationPreferencesRepository notificationsRepo,
    NotificationPreferencesController notifications,
  })
>
_createFixtures({
  AuthSessionStatus authStatus = AuthSessionStatus.authenticated,
  Object? appearanceSaveError,
  AppearancePreference storedAppearance = AppearancePreference.system,
}) async {
  final auth = FakeAuthRepository(initialStatus: authStatus);
  final session = AuthSessionController(auth);
  await session.start();
  final appearanceRepo = FakeAppearancePreferenceRepository(
    stored: storedAppearance,
    saveError: appearanceSaveError,
  );
  final appearance = AppearanceController(appearanceRepo);
  await appearance.load();
  final notificationsRepo = FakeNotificationPreferencesRepository();
  final notifications = NotificationPreferencesController(notificationsRepo);
  await notifications.load();
  addTearDown(() {
    session.dispose();
    appearance.dispose();
    notifications.dispose();
    auth.changes.close();
  });
  return (
    auth: auth,
    session: session,
    appearanceRepo: appearanceRepo,
    appearance: appearance,
    notificationsRepo: notificationsRepo,
    notifications: notifications,
  );
}

Widget _wrapApp(
  Widget home, {
  required FakeAuthRepository auth,
  required AuthSessionController session,
  required AppearanceController appearance,
  required NotificationPreferencesController notifications,
  ThemeMode themeMode = ThemeMode.light,
  FitTrackMotionConfig? motionConfig,
  double textScale = 1.0,
}) {
  Widget wrapped = home;
  if (motionConfig != null) {
    wrapped = FitTrackMotionScope(config: motionConfig, child: wrapped);
  }
  return AuthRepositoryScope(
    repository: auth,
    sessionController: session,
    child: AppearanceControllerScope(
      controller: appearance,
      child: NotificationPreferencesControllerScope(
        controller: notifications,
        child: MaterialApp(
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          themeMode: themeMode,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child ?? const SizedBox.shrink(),
          ),
          home: wrapped,
        ),
      ),
    ),
  );
}

void main() {
  testWidgets(
    'SettingsPage uses Style E + Style C only on the top Privacy header with a shared controller and keeps controls static',
    (tester) async {
      final f = await _createFixtures();
      final semantics = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          _wrapApp(
            SettingsPage(onEditProfile: () {}),
            auth: f.auth,
            session: f.session,
            appearance: f.appearance,
            notifications: f.notifications,
          ),
        );
        await _pumpSettleSafe(tester);

        expect(find.byType(AmbientMotionHost), findsOneWidget);
        expect(find.byType(FitTrackAmbientBackdrop), findsOneWidget);
        expect(find.byKey(_settingsHostKey), findsOneWidget);

        final backdrop = tester.widget<FitTrackAmbientBackdrop>(
          find.byKey(_settingsBackdropKey),
        );
        expect(backdrop.primaryStyle, FitTrackAmbientStyle.animatedGradient);
        expect(backdrop.secondaryStyle, FitTrackAmbientStyle.flowingLines);

        final controller = _controllerOf(tester, _settingsBackdropKey);
        final gradient = tester.widget<FitTrackAnimatedGradient>(
          find.byType(FitTrackAnimatedGradient),
        );
        final lines = tester.widget<FitTrackFlowingLines>(
          find.byType(FitTrackFlowingLines),
        );
        expect(identical(gradient.progress, controller.progress), isTrue);
        expect(identical(lines.progress, controller.progress), isTrue);

        expect(
          find.descendant(
            of: find.byKey(_settingsBackdropKey),
            matching: find.byType(IgnorePointer),
          ),
          findsWidgets,
        );
        expect(
          find.descendant(
            of: find.byKey(_settingsBackdropKey),
            matching: find.byType(ExcludeSemantics),
          ),
          findsWidgets,
        );

        // Settings tiles, preference panels, and security/data actions remain static.
        for (final key in const [
          Key('settings_privacy_information'),
          Key('settings_change_password'),
          Key('settings_personal_data'),
          Key('settings_edit_profile'),
          Key('settings_fitness_targets'),
          Key('settings_nutrition_goals'),
          Key('settings_weight_management'),
          Key('appearance_system'),
          Key('appearance_dark'),
        ]) {
          expect(find.byKey(key), findsOneWidget);
          expect(
            find.ancestor(
              of: find.byKey(key),
              matching: find.byType(FitTrackAmbientBackdrop),
            ),
            findsNothing,
          );
        }

        expect(
          find.ancestor(
            of: find.byType(AppearancePreferencePanel),
            matching: find.byType(FitTrackAmbientBackdrop),
          ),
          findsNothing,
        );
        expect(
          find.ancestor(
            of: find.byType(NotificationPreferencesPanel),
            matching: find.byType(FitTrackAmbientBackdrop),
          ),
          findsNothing,
        );

        // Notification switch interaction remains intact and outside backdrop.
        final firstPref = NotificationPreference.values.first;
        final switchFinder = find.byKey(
          Key('notification_${firstPref.storageKey}'),
        );
        expect(switchFinder, findsOneWidget);
        expect(
          find.ancestor(
            of: switchFinder,
            matching: find.byType(FitTrackAmbientBackdrop),
          ),
          findsNothing,
        );
        await tester.ensureVisible(switchFinder);
        await tester.tap(switchFinder);
        await _pumpSettleSafe(tester);
        expect(f.notifications.isEnabled(firstPref), isTrue);
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'AppearancePreferencePanel pulses only after successful persistence and stays idle on failure or reduced motion',
    (tester) async {
      final ok = await _createFixtures(
        storedAppearance: AppearancePreference.light,
      );
      await tester.pumpWidget(
        _wrapApp(
          const Scaffold(
            body: AppearancePreferencePanel(key: ValueKey('appearance_ok')),
          ),
          auth: ok.auth,
          session: ok.session,
          appearance: ok.appearance,
          notifications: ok.notifications,
        ),
      );
      await _pumpSettleSafe(tester);

      expect(find.byType(AmbientMotionHost), findsNothing);
      expect(
        tester
            .widget<ScaleTransition>(find.byKey(_confirmPulseKey))
            .scale
            .value,
        1.0,
      );

      await tester.tap(find.byKey(const Key('appearance_dark')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 90));
      expect(ok.appearanceRepo.stored, AppearancePreference.dark);
      expect(
        tester
            .widget<ScaleTransition>(find.byKey(_confirmPulseKey))
            .scale
            .value,
        greaterThan(1.0),
      );

      await tester.pump(const Duration(milliseconds: 300));
      expect(
        tester
            .widget<ScaleTransition>(find.byKey(_confirmPulseKey))
            .scale
            .value,
        1.0,
      );

      // Save failure must NOT pulse confirmation animation.
      final fail = await _createFixtures(
        storedAppearance: AppearancePreference.light,
        appearanceSaveError: StateError('disk full'),
      );
      await tester.pumpWidget(
        _wrapApp(
          const Scaffold(
            body: AppearancePreferencePanel(key: ValueKey('appearance_fail')),
          ),
          auth: fail.auth,
          session: fail.session,
          appearance: fail.appearance,
          notifications: fail.notifications,
        ),
      );
      await _pumpSettleSafe(tester);
      await tester.tap(find.byKey(const Key('appearance_dark')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 90));
      expect(
        tester
            .widget<ScaleTransition>(find.byKey(_confirmPulseKey))
            .scale
            .value,
        1.0,
      );
      expect(
        find.byKey(const Key('appearance_persistence_error')),
        findsOneWidget,
      );

      // Reduced motion skips the confirmation pulse even on successful save.
      final reduced = await _createFixtures(
        storedAppearance: AppearancePreference.light,
      );
      await tester.pumpWidget(
        _wrapApp(
          const Scaffold(
            body: AppearancePreferencePanel(
              key: ValueKey('appearance_reduced'),
            ),
          ),
          auth: reduced.auth,
          session: reduced.session,
          appearance: reduced.appearance,
          notifications: reduced.notifications,
          motionConfig: const FitTrackMotionConfig(reducedMotion: true),
        ),
      );
      await _pumpSettleSafe(tester);
      await tester.tap(find.byKey(const Key('appearance_dark')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 90));
      expect(reduced.appearanceRepo.stored, AppearancePreference.dark);
      expect(
        tester
            .widget<ScaleTransition>(find.byKey(_confirmPulseKey))
            .scale
            .value,
        1.0,
      );
    },
  );

  testWidgets(
    'PrivacyInformationPage uses Style E only on its intro header while PersonalDataPage and DeleteAccountPage stay static',
    (tester) async {
      final f = await _createFixtures();
      await tester.pumpWidget(
        _wrapApp(
          PrivacyInformationPage(onEditProfile: () {}),
          auth: f.auth,
          session: f.session,
          appearance: f.appearance,
          notifications: f.notifications,
        ),
      );
      await _pumpSettleSafe(tester);

      expect(find.byType(AmbientMotionHost), findsOneWidget);
      expect(find.byKey(_privacyHostKey), findsOneWidget);
      final backdrop = tester.widget<FitTrackAmbientBackdrop>(
        find.byKey(_privacyBackdropKey),
      );
      expect(backdrop.primaryStyle, FitTrackAmbientStyle.animatedGradient);
      expect(backdrop.secondaryStyle, isNull);
      expect(find.byType(FitTrackFlowingLines), findsNothing);
      expect(
        find.ancestor(
          of: find.byKey(const Key('privacy_manage_account_data')),
          matching: find.byType(FitTrackAmbientBackdrop),
        ),
        findsNothing,
      );

      for (final staticPage in const [
        PersonalDataPage(),
        DeleteAccountPage(),
      ]) {
        await tester.pumpWidget(
          _wrapApp(
            staticPage,
            auth: f.auth,
            session: f.session,
            appearance: f.appearance,
            notifications: f.notifications,
          ),
        );
        await _pumpSettleSafe(tester);
        expect(find.byType(AmbientMotionHost), findsNothing);
        expect(find.byType(FitTrackAmbientBackdrop), findsNothing);
      }
    },
  );

  testWidgets(
    'reduced motion, visible gate, app lifecycle, opaque route, and disposal work on SettingsPage and PrivacyInformationPage',
    (tester) async {
      final f = await _createFixtures();

      await tester.pumpWidget(
        _wrapApp(
          SettingsPage(onEditProfile: () {}),
          auth: f.auth,
          session: f.session,
          appearance: f.appearance,
          notifications: f.notifications,
          motionConfig: const FitTrackMotionConfig(reducedMotion: true),
        ),
      );
      await _pumpSettleSafe(tester);
      final reducedController = _controllerOf(tester, _settingsBackdropKey);
      expect(reducedController.isAnimating, isFalse);
      expect(
        reducedController.value,
        FitTrackMotion.reducedMotionStaticProgress,
      );

      const pageKey = ValueKey('live_settings');
      await tester.pumpWidget(
        _wrapApp(
          SettingsPage(key: pageKey, onEditProfile: () {}, visible: true),
          auth: f.auth,
          session: f.session,
          appearance: f.appearance,
          notifications: f.notifications,
        ),
      );
      await _pumpSettleSafe(tester);
      final controller = _controllerOf(tester, _settingsBackdropKey);
      expect(controller.isAnimating, isTrue);

      await tester.pumpWidget(
        _wrapApp(
          SettingsPage(key: pageKey, onEditProfile: () {}, visible: false),
          auth: f.auth,
          session: f.session,
          appearance: f.appearance,
          notifications: f.notifications,
        ),
      );
      await _pumpSettleSafe(tester);
      expect(
        identical(_controllerOf(tester, _settingsBackdropKey), controller),
        isTrue,
      );
      expect(controller.isAnimating, isFalse);

      await tester.pumpWidget(
        _wrapApp(
          SettingsPage(key: pageKey, onEditProfile: () {}, visible: true),
          auth: f.auth,
          session: f.session,
          appearance: f.appearance,
          notifications: f.notifications,
        ),
      );
      await _pumpSettleSafe(tester);
      expect(controller.isAnimating, isTrue);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await _pumpSettleSafe(tester);
      expect(controller.isAnimating, isFalse);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _pumpSettleSafe(tester);
      expect(controller.isAnimating, isTrue);

      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('Overlay')),
        ),
      );
      await _pumpSettleSafe(tester);
      expect(controller.isAnimating, isFalse);

      navigator.pop();
      await _pumpSettleSafe(tester);
      expect(controller.isAnimating, isTrue);

      await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
      await _pumpSettleSafe(tester);
      expect(controller.isDisposed, isTrue);

      // Verify PrivacyInformationPage disposal & visibility too.
      const privacyKey = ValueKey('live_privacy');
      await tester.pumpWidget(
        _wrapApp(
          PrivacyInformationPage(
            key: privacyKey,
            onEditProfile: () {},
            visible: true,
          ),
          auth: f.auth,
          session: f.session,
          appearance: f.appearance,
          notifications: f.notifications,
        ),
      );
      await _pumpSettleSafe(tester);
      final privacyController = _controllerOf(tester, _privacyBackdropKey);
      expect(privacyController.isAnimating, isTrue);

      await tester.pumpWidget(
        _wrapApp(
          PrivacyInformationPage(
            key: privacyKey,
            onEditProfile: () {},
            visible: false,
          ),
          auth: f.auth,
          session: f.session,
          appearance: f.appearance,
          notifications: f.notifications,
        ),
      );
      await _pumpSettleSafe(tester);
      expect(
        identical(
          _controllerOf(tester, _privacyBackdropKey),
          privacyController,
        ),
        isTrue,
      );
      expect(privacyController.isAnimating, isFalse);

      await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
      await _pumpSettleSafe(tester);
      expect(privacyController.isDisposed, isTrue);
    },
  );

  testWidgets(
    'SettingsPage renders cleanly in light/dark themes across compact, Galaxy A55, and Chrome viewports',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final f = await _createFixtures();
      const viewports = [
        (size: Size(320, 640), scale: 2.0),
        (size: Size(412, 915), scale: 1.0),
        (size: Size(720, 1600), scale: 1.0),
      ];
      for (final mode in const [ThemeMode.light, ThemeMode.dark]) {
        for (final vp in viewports) {
          tester.view.devicePixelRatio = 1.0;
          tester.view.physicalSize = vp.size;
          await tester.pumpWidget(
            _wrapApp(
              SettingsPage(
                key: ValueKey('settings_${mode.name}_${vp.size.width}'),
                onEditProfile: () {},
              ),
              auth: f.auth,
              session: f.session,
              appearance: f.appearance,
              notifications: f.notifications,
              themeMode: mode,
              textScale: vp.scale,
            ),
          );
          await _pumpSettleSafe(tester);
          expect(tester.takeException(), isNull);
          expect(find.byType(AmbientMotionHost), findsOneWidget);
        }
      }
    },
  );
}
