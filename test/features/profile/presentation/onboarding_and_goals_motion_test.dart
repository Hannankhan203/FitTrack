import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fittrack/core/motion/ambient_ticker_controller.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/features/profile/domain/personal_profile.dart';
import 'package:fittrack/features/profile/domain/profile_data_repositories.dart';
import 'package:fittrack/features/profile/domain/profile_data_result.dart';
import 'package:fittrack/features/profile/domain/profile_repository.dart';
import 'package:fittrack/features/profile/presentation/fitness_goals_page.dart';
import 'package:fittrack/features/profile/presentation/profile_completion_gate.dart';
import 'package:fittrack/features/profile/presentation/profile_onboarding_page.dart';
import 'package:fittrack/features/profile/presentation/profile_repository_scope.dart';
import 'package:fittrack/shared/widgets/app_action_button.dart';
import 'package:fittrack/shared/widgets/app_card.dart';
import 'package:fittrack/shared/widgets/app_progress_indicator.dart';
import 'package:fittrack/core/motion/fit_track_ambient_backdrop.dart';
import 'package:fittrack/core/motion/fit_track_animated_gradient.dart';
import 'package:fittrack/core/motion/fit_track_energy_pulse.dart';
import 'package:fittrack/core/motion/fit_track_floating_particles.dart';
import 'package:fittrack/core/motion/fit_track_flowing_lines.dart';
import 'package:fittrack/core/motion/fit_track_heart_rate_rings.dart';

import '../../../fakes/fake_auth_repository.dart';
import '../../../fakes/fake_profile_repositories.dart';

const _onboardingHeaderHostKey = Key('onboarding_header_motion_host');
const _onboardingHeaderBackdropKey = Key('onboarding_header_motion_backdrop');
const _onboardingCompleteHostKey = Key('onboarding_complete_motion_host');
const _onboardingCompleteBackdropKey = Key(
  'onboarding_complete_motion_backdrop',
);
const _goalsIntroHostKey = Key('fitness_goals_intro_motion_host');
const _goalsIntroBackdropKey = Key('fitness_goals_intro_motion_backdrop');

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

Widget _wrapApp(
  Widget child, {
  ThemeMode themeMode = ThemeMode.light,
  FitTrackMotionConfig? motionConfig,
  double textScale = 1.0,
}) {
  Widget content = child;
  if (motionConfig != null) {
    content = FitTrackMotionScope(config: motionConfig, child: content);
  }
  return MaterialApp(
    theme: AppTheme.light,
    darkTheme: AppTheme.dark,
    themeMode: themeMode,
    builder: (context, inner) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(textScale)),
      child: inner ?? const SizedBox.shrink(),
    ),
    home: content,
  );
}

Widget _wrapGoals({
  required FakeProfileRepositories data,
  Key? pageKey,
  bool visible = true,
  ThemeMode themeMode = ThemeMode.light,
  FitTrackMotionConfig? motionConfig,
  double textScale = 1.0,
}) {
  return _wrapApp(
    ProfileRepositoryScope(
      repositories: data.bundle,
      child: FitnessGoalsPage(key: pageKey, visible: visible),
    ),
    themeMode: themeMode,
    motionConfig: motionConfig,
    textScale: textScale,
  );
}

Future<void> _advanceWizardToSavedState(WidgetTester tester) async {
  await tester.enterText(find.byKey(const ValueKey('full-name')), 'Sam Taylor');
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
}

void main() {
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets(
    'ProfileOnboardingPage pairs Style E + Style C on wizard progress header, keeps form steps static, and transitions to Style E + Style B on completion',
    (tester) async {
      final profiles = FakeProfileRepositories();
      var completedCalls = 0;

      await tester.pumpWidget(
        _wrapApp(
          ProfileOnboardingPage(
            repositories: profiles.bundle,
            onCompleted: () => completedCalls++,
          ),
        ),
      );
      await _pumpSettleSafe(tester);

      expect(find.byType(AmbientMotionHost), findsOneWidget);
      expect(find.byKey(_onboardingHeaderHostKey), findsOneWidget);
      expect(find.byKey(_onboardingCompleteHostKey), findsNothing);

      final headerBackdrop = tester.widget<FitTrackAmbientBackdrop>(
        find.byKey(_onboardingHeaderBackdropKey),
      );
      expect(
        headerBackdrop.primaryStyle,
        FitTrackAmbientStyle.animatedGradient,
      );
      expect(headerBackdrop.secondaryStyle, FitTrackAmbientStyle.flowingLines);
      expect(find.byType(FitTrackHeartRateRings), findsNothing);

      final headerController = _controllerOf(
        tester,
        _onboardingHeaderBackdropKey,
      );
      final headerGradient = tester.widget<FitTrackAnimatedGradient>(
        find.descendant(
          of: find.byKey(_onboardingHeaderBackdropKey),
          matching: find.byType(FitTrackAnimatedGradient),
        ),
      );
      final headerLines = tester.widget<FitTrackFlowingLines>(
        find.descendant(
          of: find.byKey(_onboardingHeaderBackdropKey),
          matching: find.byType(FitTrackFlowingLines),
        ),
      );
      expect(
        identical(headerGradient.progress, headerController.progress),
        isTrue,
      );
      expect(
        identical(headerLines.progress, headerController.progress),
        isTrue,
      );
      expect(headerController.isAnimating, isTrue);

      expect(
        find.descendant(
          of: find.byKey(_onboardingHeaderBackdropKey),
          matching: find.byType(IgnorePointer),
        ),
        findsAtLeastNWidgets(1),
      );
      expect(
        find.descendant(
          of: find.byKey(_onboardingHeaderBackdropKey),
          matching: find.byType(ExcludeSemantics),
        ),
        findsAtLeastNWidgets(1),
      );

      // Step progress stays inside the animated header while interactive form inputs remain outside.
      expect(
        find.descendant(
          of: find.byKey(_onboardingHeaderBackdropKey),
          matching: find.byType(AppProgressIndicator),
        ),
        findsOneWidget,
      );
      expect(
        find.ancestor(
          of: find.byKey(const ValueKey('full-name')),
          matching: find.byType(FitTrackAmbientBackdrop),
        ),
        findsNothing,
      );
      expect(
        find.ancestor(
          of: find.byType(AppCard),
          matching: find.byType(FitTrackAmbientBackdrop),
        ),
        findsNothing,
      );
      expect(
        find.ancestor(
          of: find.text('Continue'),
          matching: find.byType(FitTrackAmbientBackdrop),
        ),
        findsNothing,
      );

      await _advanceWizardToSavedState(tester);

      expect(find.text('Profile saved'), findsOneWidget);
      expect(headerController.isDisposed, isTrue);
      expect(find.byType(AmbientMotionHost), findsOneWidget);
      expect(find.byKey(_onboardingCompleteHostKey), findsOneWidget);

      final completeBackdrop = tester.widget<FitTrackAmbientBackdrop>(
        find.byKey(_onboardingCompleteBackdropKey),
      );
      expect(
        completeBackdrop.primaryStyle,
        FitTrackAmbientStyle.animatedGradient,
      );
      expect(
        completeBackdrop.secondaryStyle,
        FitTrackAmbientStyle.floatingParticles,
      );
      expect(find.byType(FitTrackHeartRateRings), findsNothing);

      final completeController = _controllerOf(
        tester,
        _onboardingCompleteBackdropKey,
      );
      final completeGradient = tester.widget<FitTrackAnimatedGradient>(
        find.descendant(
          of: find.byKey(_onboardingCompleteBackdropKey),
          matching: find.byType(FitTrackAnimatedGradient),
        ),
      );
      final completeParticles = tester.widget<FitTrackFloatingParticles>(
        find.descendant(
          of: find.byKey(_onboardingCompleteBackdropKey),
          matching: find.byType(FitTrackFloatingParticles),
        ),
      );
      expect(
        identical(completeGradient.progress, completeController.progress),
        isTrue,
      );
      expect(
        identical(completeParticles.progress, completeController.progress),
        isTrue,
      );
      expect(completeController.isAnimating, isTrue);

      final continueButton = find.widgetWithText(
        AppActionButton,
        'Continue to FitTrack',
      );
      expect(continueButton, findsOneWidget);
      expect(
        find.ancestor(
          of: continueButton,
          matching: find.byType(FitTrackAmbientBackdrop),
        ),
        findsNothing,
      );

      await tester.tap(continueButton);
      await _pumpSettleSafe(tester);
      expect(completedCalls, 1);
    },
  );

  testWidgets(
    'ProfileOnboardingPage respects reduced motion, visible gate, lifecycle, TickerMode, and disposal',
    (tester) async {
      final profiles = FakeProfileRepositories();

      await tester.pumpWidget(
        _wrapApp(
          ProfileOnboardingPage(
            repositories: profiles.bundle,
            onCompleted: () {},
          ),
          motionConfig: const FitTrackMotionConfig(reducedMotion: true),
        ),
      );
      await _pumpSettleSafe(tester);
      final reducedController = _controllerOf(
        tester,
        _onboardingHeaderBackdropKey,
      );
      expect(reducedController.isAnimating, isFalse);
      expect(
        reducedController.value,
        FitTrackMotion.reducedMotionStaticProgress,
      );

      const pageKey = ValueKey('live_onboarding');
      await tester.pumpWidget(
        _wrapApp(
          ProfileOnboardingPage(
            key: pageKey,
            repositories: profiles.bundle,
            onCompleted: () {},
            visible: true,
          ),
        ),
      );
      await _pumpSettleSafe(tester);
      final controller = _controllerOf(tester, _onboardingHeaderBackdropKey);
      expect(controller.isAnimating, isTrue);

      await tester.pumpWidget(
        _wrapApp(
          ProfileOnboardingPage(
            key: pageKey,
            repositories: profiles.bundle,
            onCompleted: () {},
            visible: false,
          ),
        ),
      );
      await _pumpSettleSafe(tester);
      expect(
        identical(
          _controllerOf(tester, _onboardingHeaderBackdropKey),
          controller,
        ),
        isTrue,
      );
      expect(controller.isAnimating, isFalse);

      await tester.pumpWidget(
        _wrapApp(
          ProfileOnboardingPage(
            key: pageKey,
            repositories: profiles.bundle,
            onCompleted: () {},
            visible: true,
          ),
        ),
      );
      await _pumpSettleSafe(tester);
      expect(controller.isAnimating, isTrue);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await _pumpSettleSafe(tester);
      expect(controller.isAnimating, isFalse);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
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

      await tester.pumpWidget(_wrapApp(const SizedBox.shrink()));
      await _pumpSettleSafe(tester);
      expect(controller.isDisposed, isTrue);
    },
  );

  testWidgets(
    'ProfileOnboardingPage renders cleanly across light/dark themes and compact/Galaxy A55/Chrome viewports',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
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
              ProfileOnboardingPage(
                key: ValueKey('onboarding_${mode.name}_${vp.size.width}'),
                repositories: FakeProfileRepositories().bundle,
                onCompleted: () {},
              ),
              themeMode: mode,
              textScale: vp.scale,
            ),
          );
          await _pumpSettleSafe(tester);
          expect(tester.takeException(), isNull);
          expect(find.byKey(_onboardingHeaderHostKey), findsOneWidget);
        }
      }
    },
  );

  testWidgets(
    'FitnessGoalsPage uses Style E on intro header during viewing, adds Style A pulse sharing controller only on save completion, and keeps cards/forms static',
    (tester) async {
      final data = FakeProfileRepositories(
        existingFitnessProfile: existingFitnessProfile(),
      );
      await tester.pumpWidget(_wrapGoals(data: data));
      await _pumpSettleSafe(tester);

      expect(find.byType(AmbientMotionHost), findsOneWidget);
      expect(find.byKey(_goalsIntroHostKey), findsOneWidget);

      final introBackdrop = tester.widget<FitTrackAmbientBackdrop>(
        find.byKey(_goalsIntroBackdropKey),
      );
      expect(introBackdrop.primaryStyle, FitTrackAmbientStyle.animatedGradient);
      expect(introBackdrop.secondaryStyle, isNull);
      expect(find.byType(FitTrackEnergyPulse), findsNothing);
      expect(find.byType(FitTrackHeartRateRings), findsNothing);

      final controller = _controllerOf(tester, _goalsIntroBackdropKey);
      expect(controller.isAnimating, isTrue);

      for (final key in const [
        Key('goals_edit'),
        Key('fitness_targets_manage_home_nutrition_goals'),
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
          of: find.byType(AppCard),
          matching: find.byType(FitTrackAmbientBackdrop),
        ),
        findsNothing,
      );

      // Entering edit mode and saving triggers restrained Style A pulse on the same host/controller.
      await tester.ensureVisible(find.byKey(const Key('goals_edit')));
      await tester.tap(find.byKey(const Key('goals_edit')));
      await _pumpSettleSafe(tester);

      await tester.enterText(find.byKey(const Key('daily_calories')), '2200');
      await tester.ensureVisible(find.byKey(const Key('goals_save')));
      await tester.tap(find.byKey(const Key('goals_save')));
      await _pumpSettleSafe(tester);

      expect(find.text('Fitness goals and targets saved.'), findsOneWidget);
      final savedBackdrop = tester.widget<FitTrackAmbientBackdrop>(
        find.byKey(_goalsIntroBackdropKey),
      );
      expect(savedBackdrop.primaryStyle, FitTrackAmbientStyle.animatedGradient);
      expect(savedBackdrop.secondaryStyle, FitTrackAmbientStyle.energyPulse);

      final afterSaveController = _controllerOf(tester, _goalsIntroBackdropKey);
      expect(identical(afterSaveController, controller), isTrue);
      final gradient = tester.widget<FitTrackAnimatedGradient>(
        find.descendant(
          of: find.byKey(_goalsIntroBackdropKey),
          matching: find.byType(FitTrackAnimatedGradient),
        ),
      );
      final pulse = tester.widget<FitTrackEnergyPulse>(
        find.descendant(
          of: find.byKey(_goalsIntroBackdropKey),
          matching: find.byType(FitTrackEnergyPulse),
        ),
      );
      expect(identical(gradient.progress, controller.progress), isTrue);
      expect(identical(pulse.progress, controller.progress), isTrue);

      // Re-entering edit mode returns the header to calm Style E without pulse.
      await tester.ensureVisible(find.byKey(const Key('goals_edit')));
      await tester.tap(find.byKey(const Key('goals_edit')));
      await _pumpSettleSafe(tester);
      expect(find.byType(FitTrackEnergyPulse), findsNothing);
    },
  );

  testWidgets(
    'FitnessGoalsPage keeps error state static and respects reduced motion, visible gate, lifecycle, TickerMode, disposal, and responsive viewports',
    (tester) async {
      final failData = FakeProfileRepositories()
        ..targets.loadOverride = const ProfileDataFailure(
          ProfileFailureKind.unavailable,
        );
      await tester.pumpWidget(_wrapGoals(data: failData));
      await _pumpSettleSafe(tester);
      expect(find.byKey(const Key('goals_error')), findsOneWidget);
      expect(find.byType(AmbientMotionHost), findsNothing);
      expect(find.byType(FitTrackAmbientBackdrop), findsNothing);

      final data = FakeProfileRepositories(
        existingFitnessProfile: existingFitnessProfile(),
      );
      await tester.pumpWidget(
        _wrapGoals(
          data: data,
          motionConfig: const FitTrackMotionConfig(reducedMotion: true),
        ),
      );
      await _pumpSettleSafe(tester);
      final reduced = _controllerOf(tester, _goalsIntroBackdropKey);
      expect(reduced.isAnimating, isFalse);
      expect(reduced.value, FitTrackMotion.reducedMotionStaticProgress);

      const pageKey = ValueKey('live_goals');
      await tester.pumpWidget(_wrapGoals(data: data, pageKey: pageKey));
      await _pumpSettleSafe(tester);
      final controller = _controllerOf(tester, _goalsIntroBackdropKey);
      expect(controller.isAnimating, isTrue);

      await tester.pumpWidget(
        _wrapGoals(data: data, pageKey: pageKey, visible: false),
      );
      await _pumpSettleSafe(tester);
      expect(
        identical(_controllerOf(tester, _goalsIntroBackdropKey), controller),
        isTrue,
      );
      expect(controller.isAnimating, isFalse);

      await tester.pumpWidget(
        _wrapGoals(data: data, pageKey: pageKey, visible: true),
      );
      await _pumpSettleSafe(tester);
      expect(controller.isAnimating, isTrue);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await _pumpSettleSafe(tester);
      expect(controller.isAnimating, isFalse);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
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

      await tester.pumpWidget(_wrapApp(const SizedBox.shrink()));
      await _pumpSettleSafe(tester);
      expect(controller.isDisposed, isTrue);

      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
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
            _wrapGoals(
              data: data,
              pageKey: ValueKey('goals_${mode.name}_${vp.size.width}'),
              themeMode: mode,
              textScale: vp.scale,
            ),
          );
          await _pumpSettleSafe(tester);
          expect(tester.takeException(), isNull);
          expect(find.byKey(_goalsIntroHostKey), findsOneWidget);
        }
      }
    },
  );

  testWidgets(
    'ProfileCompletionGate keeps loading and error states completely static',
    (tester) async {
      final auth = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
      );
      final session = AuthSessionController(auth);
      await session.start();
      addTearDown(session.dispose);

      final completer = Completer<ProfileDataResult<PersonalProfile?>>();
      final data = FakeProfileRepositories();
      final pendingRepo = _PendingProfileRepository(
        data.profile,
        pendingLoad: completer,
      );
      final pendingBundle = ProfileDataRepositories(
        profile: pendingRepo,
        fitnessProfile: data.fitness,
        fitnessTargets: data.targets,
      );

      await tester.pumpWidget(
        _wrapApp(
          ProfileCompletionGate(
            repositories: pendingBundle,
            sessionController: session,
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(const Key('profile_gate_loading')), findsOneWidget);
      expect(find.byType(AmbientMotionHost), findsNothing);
      expect(find.byType(FitTrackAmbientBackdrop), findsNothing);

      completer.complete(
        const ProfileDataFailure<PersonalProfile?>(
          ProfileFailureKind.unavailable,
        ),
      );
      await _pumpSettleSafe(tester);
      expect(find.byKey(const Key('profile_gate_error')), findsOneWidget);
      expect(find.byType(AmbientMotionHost), findsNothing);
      expect(find.byType(FitTrackAmbientBackdrop), findsNothing);
    },
  );

  testWidgets(
    'ProfileOnboardingPage animates step progress forward and backward without restarting on form input rebuilds',
    (tester) async {
      final profiles = FakeProfileRepositories();
      await tester.pumpWidget(
        _wrapApp(
          ProfileOnboardingPage(
            repositories: profiles.bundle,
            onCompleted: () {},
          ),
        ),
      );
      await _pumpSettleSafe(tester);

      final barFinder = find.descendant(
        of: find.byType(AppProgressIndicator),
        matching: find.byType(LinearProgressIndicator),
      );
      expect(
        tester.widget<LinearProgressIndicator>(barFinder).value,
        closeTo(0.25, 1e-6),
      );

      // Typing on step 1 does not alter or restart progress animation.
      await tester.enterText(find.byKey(const ValueKey('full-name')), 'Alex');
      await tester.pump();
      expect(
        tester.widget<LinearProgressIndicator>(barFinder).value,
        closeTo(0.25, 1e-6),
      );

      // Advance forward: 0.25 -> 0.50.
      await tester.tap(find.text('Continue'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 110));
      final forwardMid = tester
          .widget<LinearProgressIndicator>(barFinder)
          .value!;
      expect(forwardMid, greaterThan(0.25));
      expect(forwardMid, lessThan(0.5));
      await _pumpSettleSafe(tester);
      expect(
        tester.widget<LinearProgressIndicator>(barFinder).value,
        closeTo(0.5, 1e-6),
      );

      // Navigate back: 0.50 -> 0.25.
      await tester.tap(find.text('Back'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 110));
      final backMid = tester.widget<LinearProgressIndicator>(barFinder).value!;
      expect(backMid, greaterThan(0.25));
      expect(backMid, lessThan(0.5));
      await _pumpSettleSafe(tester);
      expect(
        tester.widget<LinearProgressIndicator>(barFinder).value,
        closeTo(0.25, 1e-6),
      );

      // Reduced motion snaps step progress immediately.
      await tester.pumpWidget(
        _wrapApp(
          ProfileOnboardingPage(
            key: const ValueKey('reduced_onboarding'),
            repositories: profiles.bundle,
            onCompleted: () {},
          ),
          motionConfig: const FitTrackMotionConfig(reducedMotion: true),
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.enterText(find.byKey(const ValueKey('full-name')), 'Jordan');
      await tester.tap(find.text('Continue'));
      await tester.pump();
      await tester.pump();
      expect(
        tester.widget<LinearProgressIndicator>(barFinder).value,
        closeTo(0.5, 1e-6),
      );
    },
  );
}

class _PendingProfileRepository implements ProfileRepository {
  _PendingProfileRepository(this._inner, {required this.pendingLoad});

  final ProfileRepository _inner;
  final Completer<ProfileDataResult<PersonalProfile?>> pendingLoad;

  @override
  String? get currentUserId => _inner.currentUserId;

  @override
  Future<ProfileDataResult<PersonalProfile?>> loadCurrentProfile() =>
      pendingLoad.future;

  @override
  Future<ProfileDataResult<PersonalProfile>> saveProfile(
    PersonalProfile profile,
  ) => _inner.saveProfile(profile);
}
