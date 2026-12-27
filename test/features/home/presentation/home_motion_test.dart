import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fittrack/app/fit_track_app.dart';
import 'package:fittrack/core/constants/app_spacing.dart';
import 'package:fittrack/core/motion/ambient_ticker_controller.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_brand_colors.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/features/cardio/domain/cardio_analytics.dart';
import 'package:fittrack/features/home/domain/home_dashboard.dart';
import 'package:fittrack/features/home/domain/home_dashboard_repository.dart';
import 'package:fittrack/features/home/presentation/home_dashboard_content.dart';
import 'package:fittrack/features/home/presentation/home_motion_widgets.dart';
import 'package:fittrack/features/home/presentation/home_page.dart';
import 'package:fittrack/features/hydration/domain/hydration_goal.dart';
import 'package:fittrack/features/nutrition/domain/daily_nutrition_summary.dart';
import 'package:fittrack/features/nutrition/domain/meal_entry.dart';
import 'package:fittrack/features/nutrition/domain/nutrition_goals.dart';
import 'package:fittrack/features/profile/domain/fitness_targets.dart';
import 'package:fittrack/features/steps/domain/daily_step_record.dart';
import 'package:fittrack/features/steps/domain/step_goal.dart';
import 'package:fittrack/features/weight/domain/weight_goal.dart';
import 'package:fittrack/features/weight/domain/weight_record.dart';
import 'package:fittrack/features/workouts/presentation/workouts_page.dart';
import 'package:fittrack/core/motion/fit_track_ambient_backdrop.dart';
import 'package:fittrack/core/motion/fit_track_animated_gradient.dart';
import 'package:fittrack/core/motion/fit_track_flowing_lines.dart';
import 'package:fittrack/core/motion/fit_track_heart_rate_rings.dart';
import 'package:fittrack/shared/widgets/app_card.dart';

import '../../../fakes/fake_appearance_preference_repository.dart';
import '../../../fakes/fake_auth_repository.dart';
import '../../../fakes/fake_notification_preferences_repository.dart';
import '../../../fakes/fake_profile_repositories.dart';

Future<void> _pumpSettleSafe(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump();
}

void main() {
  group('Home Dashboard animations', () {
    testWidgets(
      'HomePage shares one 14-second AmbientMotionHost across Style E background, Style C header lines, and Daily Goals while scoping Style D featured workout rings to a local 3.2-second ambientPulse host in light and dark themes',
      (tester) async {
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        tester.view.devicePixelRatio = 1.0;

        for (final theme in [AppTheme.light, AppTheme.dark]) {
          for (final viewport in [
            const Size(360, 800),
            const Size(1280, 900),
          ]) {
            tester.view.physicalSize = viewport;
            final repository = HomeDashboardRepository(
              currentUserId: () => fakeProfileUserId,
            );
            addTearDown(repository.dispose);

            await tester.pumpWidget(
              MaterialApp(
                theme: theme,
                home: Scaffold(body: HomePage(dashboardRepository: repository)),
              ),
            );
            await _pumpSettleSafe(tester);

            expect(
              find.byType(AmbientMotionHost),
              findsNWidgets(2),
              reason: '${theme.brightness} @ $viewport',
            );
            expect(find.byType(FitTrackAmbientBackdrop), findsNWidgets(3));
            expect(
              find.byKey(const Key('home_dashboard_background_backdrop')),
              findsOneWidget,
            );
            expect(
              find.descendant(
                of: find.byKey(const Key('home_dashboard_background_backdrop')),
                matching: find.byType(FitTrackAnimatedGradient),
              ),
              findsNWidgets(2),
            );
            expect(
              find.descendant(
                of: find.byKey(const Key('home_daily_goals_motion_backdrop')),
                matching: find.byType(FitTrackAnimatedGradient),
              ),
              findsOneWidget,
            );
            expect(
              find.byKey(const Key('home_header_motion_backdrop')),
              findsOneWidget,
            );
            expect(
              find.descendant(
                of: find.byKey(const Key('home_header_motion_backdrop')),
                matching: find.byType(FitTrackFlowingLines),
              ),
              findsOneWidget,
            );

            // Header brand well remains free of animated decorations inside it.
            expect(
              find.descendant(
                of: find.byKey(const Key('home_header_brand_well')),
                matching: find.byType(FitTrackFlowingLines),
              ),
              findsNothing,
            );

            // Style D cadence rings only appear on the featured Workouts hero card.
            final ringsFinder = find.byKey(
              const Key('home_featured_workout_rings'),
            );
            expect(ringsFinder, findsOneWidget);
            expect(find.byType(FitTrackHeartRateRings), findsOneWidget);
            expect(
              find.byKey(const Key('home_featured_workout_rings_motion_host')),
              findsOneWidget,
            );
            final ringsWidget = tester.widget<FitTrackHeartRateRings>(
              ringsFinder,
            );
            expect(
              ringsWidget.color,
              theme.extension<AppBrandColors>()!.electricLime,
            );
            expect(ringsWidget.ringCount, 3);
            expect(ringsWidget.maxRadius, 40);
            expect(ringsWidget.intensity, 0.62);
            expect(ringsWidget.opacity, 0.24);
            expect(ringsWidget.strokeWidth, 1.5);
            expect(ringsWidget.showCenterAccent, isTrue);

            final workoutsHero = find.byWidgetPredicate(
              (widget) =>
                  widget is Semantics &&
                  widget.properties.label?.startsWith('Workouts: ') == true,
            );
            expect(
              find.descendant(of: workoutsHero, matching: ringsFinder),
              findsOneWidget,
            );

            // Secondary overview tiles remain free of Style D rings.
            for (final prefix in const [
              'Calories: ',
              'Water: ',
              'Steps: ',
              'Latest weight: ',
            ]) {
              final tile = find.byWidgetPredicate(
                (widget) =>
                    widget is Semantics &&
                    widget.properties.label?.startsWith(prefix) == true,
              );
              expect(
                find.descendant(
                  of: tile,
                  matching: find.byType(FitTrackHeartRateRings),
                ),
                findsNothing,
              );
            }

            // Background, header, and Daily Goals share the 14s ambientDrift
            // controller, while featured workout rings run on an independent
            // 3.2s ambientPulse controller.
            final backgroundController = AmbientMotionScope.maybeControllerOf(
              tester.element(
                find.byKey(const Key('home_dashboard_background_backdrop')),
              ),
            );
            final headerController = AmbientMotionScope.maybeControllerOf(
              tester.element(
                find.byKey(const Key('home_header_motion_backdrop')),
              ),
            );
            final dailyGoalsController = AmbientMotionScope.maybeControllerOf(
              tester.element(
                find.byKey(const Key('home_daily_goals_motion_backdrop')),
              ),
            );
            final ringsController = AmbientMotionScope.maybeControllerOf(
              tester.element(ringsFinder),
            );
            expect(backgroundController, isNotNull);
            expect(identical(backgroundController, headerController), isTrue);
            expect(
              identical(backgroundController, dailyGoalsController),
              isTrue,
            );
            expect(
              backgroundController!.duration,
              FitTrackMotion.ambientDrift,
            );
            expect(backgroundController.isAnimating, isTrue);

            expect(ringsController, isNotNull);
            expect(identical(backgroundController, ringsController), isFalse);
            expect(ringsController!.duration, FitTrackMotion.ambientPulse);
            expect(
              identical(ringsWidget.progress, ringsController.progress),
              isTrue,
            );
            expect(ringsController.isAnimating, isTrue);

            final t0 = backgroundController.value;
            final rings0 = ringsController.value;
            await tester.pump(const Duration(milliseconds: 180));
            final t1 = backgroundController.value;
            final rings1 = ringsController.value;
            expect(t1, isNot(equals(t0)));
            expect(rings1, isNot(equals(rings0)));
            expect(tester.takeException(), isNull);
          }
        }

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'AppShell IndexedStack stops Home ticker when switching to another tab, retains Home scroll position, and resumes cleanly on return without duplicate controllers',
      (tester) async {
        final auth = FakeAuthRepository(
          initialStatus: AuthSessionStatus.authenticated,
        );
        final session = AuthSessionController(auth);
        final profiles = FakeProfileRepositories(
          existingProfile: existingPersonalProfile(),
          existingFitnessProfile: existingFitnessProfile(),
        );
        final dashboardRepo = HomeDashboardRepository(
          currentUserId: () => fakeProfileUserId,
        );
        addTearDown(() {
          dashboardRepo.dispose();
          session.dispose();
          auth.changes.close();
        });

        await tester.pumpWidget(
          FitTrackApp(
            authRepository: auth,
            profileRepositories: profiles.bundle,
            homeDashboardRepository: dashboardRepo,
            sessionController: session,
            appearancePreferenceRepository:
                FakeAppearancePreferenceRepository(),
            notificationPreferencesRepository:
                FakeNotificationPreferencesRepository(),
          ),
        );
        await _pumpSettleSafe(tester);

        expect(find.byType(HomePage), findsOneWidget);
        expect(find.byType(AmbientMotionHost), findsNWidgets(2));

        final homeBackdropElement = tester.element(
          find.byKey(const Key('home_dashboard_background_backdrop')),
        );
        final homeController = AmbientMotionScope.maybeControllerOf(
          homeBackdropElement,
        );
        final ringsController = AmbientMotionScope.maybeControllerOf(
          tester.element(find.byKey(const Key('home_featured_workout_rings'))),
        );
        expect(homeController, isNotNull);
        expect(homeController!.isVisible, isTrue);
        expect(homeController.isTickerModeEnabled, isTrue);
        expect(homeController.isAnimating, isTrue);
        expect(ringsController, isNotNull);
        expect(identical(ringsController, homeController), isFalse);
        expect(ringsController!.duration, FitTrackMotion.ambientPulse);
        expect(ringsController.isVisible, isTrue);
        expect(ringsController.isTickerModeEnabled, isTrue);
        expect(ringsController.isAnimating, isTrue);

        // Scroll Home before switching tabs.
        final scrollView = find.byKey(const Key('home_dashboard_scroll_view'));
        final homeScrollable = find.descendant(
          of: scrollView,
          matching: find.byType(Scrollable),
        );
        await tester.drag(homeScrollable, const Offset(0, -140));
        await _pumpSettleSafe(tester);
        final initialOffset = tester
            .state<ScrollableState>(homeScrollable)
            .position
            .pixels;
        expect(initialOffset, greaterThan(0));

        // Switch to Workouts tab: IndexedStack hides Home and disables TickerMode.
        await tester.tap(find.text('Workouts').last);
        await _pumpSettleSafe(tester);
        expect(find.byType(WorkoutsPage), findsOneWidget);
        expect(homeController.isVisible, isFalse);
        expect(homeController.isTickerModeEnabled, isFalse);
        expect(homeController.isAnimating, isFalse);
        expect(ringsController.isTickerModeEnabled, isFalse);
        expect(ringsController.isAnimating, isFalse);

        final workoutsController = AmbientMotionScope.maybeControllerOf(
          tester.element(
            find.byKey(const Key('exercise_library_header_motion_backdrop')),
          ),
        );
        expect(workoutsController, isNotNull);
        expect(workoutsController!.isVisible, isTrue);
        expect(workoutsController.isTickerModeEnabled, isTrue);
        expect(workoutsController.isAnimating, isTrue);

        final pausedProgress = homeController.value;
        final pausedRingsProgress = ringsController.value;
        await tester.pump(const Duration(milliseconds: 200));
        expect(homeController.value, pausedProgress);
        expect(ringsController.value, pausedRingsProgress);

        // Switch back to Home tab: same controllers resume cleanly and scroll stays preserved.
        await tester.tap(find.text('Home').last);
        await _pumpSettleSafe(tester);

        final resumedController = AmbientMotionScope.maybeControllerOf(
          tester.element(
            find.byKey(const Key('home_dashboard_background_backdrop')),
          ),
        );
        final resumedRingsController = AmbientMotionScope.maybeControllerOf(
          tester.element(find.byKey(const Key('home_featured_workout_rings'))),
        );
        expect(identical(resumedController, homeController), isTrue);
        expect(identical(resumedRingsController, ringsController), isTrue);
        expect(homeController.isVisible, isTrue);
        expect(homeController.isTickerModeEnabled, isTrue);
        expect(homeController.isAnimating, isTrue);
        expect(ringsController.isTickerModeEnabled, isTrue);
        expect(ringsController.isAnimating, isTrue);
        expect(workoutsController.isVisible, isFalse);
        expect(workoutsController.isTickerModeEnabled, isFalse);
        expect(workoutsController.isAnimating, isFalse);
        expect(
          tester.state<ScrollableState>(homeScrollable).position.pixels,
          initialOffset,
        );

        await tester.pumpWidget(const SizedBox.shrink());
        expect(homeController.isDisposed, isTrue);
        expect(ringsController.isDisposed, isTrue);
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'respects reduced motion, FitTrackMotionScope opt-out, route coverage pause, app lifecycle pause, and clean disposal',
      (tester) async {
        final repository = HomeDashboardRepository(
          currentUserId: () => fakeProfileUserId,
        );
        addTearDown(repository.dispose);

        Widget buildHarness({
          required bool disableAnimations,
          required bool ambientEnabled,
          ThemeData? theme,
        }) => FitTrackMotionScope(
          config: FitTrackMotionConfig(ambientEnabled: ambientEnabled),
          child: MediaQuery(
            data: MediaQueryData(disableAnimations: disableAnimations),
            child: MaterialApp(
              theme: theme ?? AppTheme.dark,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(disableAnimations: disableAnimations),
                child: child!,
              ),
              home: Scaffold(body: HomePage(dashboardRepository: repository)),
            ),
          ),
        );

        await tester.pumpWidget(
          buildHarness(disableAnimations: false, ambientEnabled: true),
        );
        await _pumpSettleSafe(tester);

        final homeController = AmbientMotionScope.maybeControllerOf(
          tester.element(
            find.byKey(const Key('home_dashboard_background_backdrop')),
          ),
        )!;
        final ringsController = AmbientMotionScope.maybeControllerOf(
          tester.element(find.byKey(const Key('home_featured_workout_rings'))),
        )!;
        expect(homeController.isAnimating, isTrue);
        expect(ringsController.duration, FitTrackMotion.ambientPulse);
        expect(ringsController.isAnimating, isTrue);

        // App lifecycle pause stops ticking; resume restarts cleanly.
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.pump();
        expect(homeController.isAppForeground, isFalse);
        expect(homeController.isAnimating, isFalse);
        expect(ringsController.isAppForeground, isFalse);
        expect(ringsController.isAnimating, isFalse);

        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pump();
        expect(homeController.isAppForeground, isTrue);
        expect(homeController.isAnimating, isTrue);
        expect(ringsController.isAppForeground, isTrue);
        expect(ringsController.isAnimating, isTrue);

        // Pushing a full-screen route pauses Home's tickers; popping resumes.
        Navigator.of(tester.element(find.byType(HomePage))).push<void>(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Center(child: Text('Detail'))),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Detail'), findsOneWidget);
        expect(homeController.isTickerModeEnabled, isFalse);
        expect(homeController.isAnimating, isFalse);
        expect(ringsController.isTickerModeEnabled, isFalse);
        expect(ringsController.isAnimating, isFalse);

        Navigator.of(tester.element(find.text('Detail'))).pop();
        await _pumpSettleSafe(tester);
        expect(homeController.isTickerModeEnabled, isTrue);
        expect(homeController.isAnimating, isTrue);
        expect(ringsController.isTickerModeEnabled, isTrue);
        expect(ringsController.isAnimating, isTrue);

        // MediaQuery.disableAnimations freezes motion at reducedMotionStaticProgress.
        await tester.pumpWidget(
          buildHarness(disableAnimations: true, ambientEnabled: true),
        );
        await _pumpSettleSafe(tester);
        expect(homeController.isReducedMotion, isTrue);
        expect(homeController.isAnimating, isFalse);
        expect(
          homeController.value,
          FitTrackMotion.reducedMotionStaticProgress,
        );
        expect(ringsController.isReducedMotion, isTrue);
        expect(ringsController.isAnimating, isFalse);
        expect(
          ringsController.value,
          FitTrackMotion.reducedMotionStaticProgress,
        );
        expect(tester.takeException(), isNull);

        // Disabling ambient motion in the scope also freezes ambient motion.
        await tester.pumpWidget(
          buildHarness(
            disableAnimations: false,
            ambientEnabled: false,
            theme: AppTheme.light,
          ),
        );
        await _pumpSettleSafe(tester);
        expect(homeController.isEnabled, isFalse);
        expect(homeController.isAnimating, isFalse);
        expect(ringsController.isEnabled, isFalse);
        expect(ringsController.isAnimating, isFalse);
        expect(tester.takeException(), isNull);

        // Disposal cleans up all controllers without ticker leaks.
        await tester.pumpWidget(const SizedBox.shrink());
        expect(homeController.isDisposed, isTrue);
        expect(ringsController.isDisposed, isTrue);
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'preserves pointer pass-through on refresh and scroll, zero dashboard rebuilds during animation frames, and 320px/2.0x text scaling resilience',
      (tester) async {
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        tester.view.devicePixelRatio = 1.0;

        // Track rebuilds in standalone HomeDashboardContent across animation ticks.
        var summaryBuilds = 0;
        final summary = HomeDashboardDailySummary(
          date: DateTime.utc(2026, 12, 16),
          workouts: const HomeDashboardUnavailable(
            HomeDashboardUnavailableReason.unavailable,
          ),
          nutrition: const HomeDashboardUnavailable(
            HomeDashboardUnavailableReason.unavailable,
          ),
          hydration: const HomeDashboardUnavailable(
            HomeDashboardUnavailableReason.unavailable,
          ),
          steps: const HomeDashboardUnavailable(
            HomeDashboardUnavailableReason.unavailable,
          ),
          weight: const HomeDashboardUnavailable(
            HomeDashboardUnavailableReason.unavailable,
          ),
          fitnessTargets: const HomeDashboardUnavailable(
            HomeDashboardUnavailableReason.unavailable,
          ),
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.dark,
            home: AmbientMotionHost(
              child: Scaffold(
                body: SingleChildScrollView(
                  child: Builder(
                    builder: (context) {
                      summaryBuilds++;
                      return HomeDashboardContent(
                        summary: summary,
                        onOpenWorkouts: () {},
                        onOpenNutrition: () {},
                        onOpenHydration: () {},
                        onOpenSteps: () {},
                        onOpenWeight: () {},
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        );
        await _pumpSettleSafe(tester);
        final buildsAfterLoad = summaryBuilds;
        await tester.pump(const Duration(milliseconds: 120));
        await tester.pump(const Duration(milliseconds: 120));
        await tester.pump(const Duration(milliseconds: 120));
        expect(summaryBuilds, buildsAfterLoad);

        // Verify HomePage header refresh button and scroll pass-through + 320px/2.0x layout.
        var refreshReads = 0;
        final countingRepo = _CountingRepository(onLoad: () => refreshReads++);
        addTearDown(countingRepo.dispose);

        for (final theme in [AppTheme.light, AppTheme.dark]) {
          tester.view.physicalSize = const Size(320, 640);
          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(2.0)),
                child: child!,
              ),
              home: Scaffold(
                body: HomePage(dashboardRepository: countingRepo.repo),
              ),
            ),
          );
          await _pumpSettleSafe(tester);
          expect(tester.takeException(), isNull);
          expect(
            find.byKey(const Key('home_header_motion_backdrop')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('home_featured_workout_rings')),
            findsOneWidget,
          );
        }

        final readsBeforeRefresh = refreshReads;
        await tester.ensureVisible(
          find.byKey(const Key('home_dashboard_refresh')),
        );
        await tester.tap(find.byKey(const Key('home_dashboard_refresh')));
        await _pumpSettleSafe(tester);
        expect(refreshReads, greaterThan(readsBeforeRefresh));

        await tester.drag(
          find.byKey(const Key('home_dashboard_scroll_view')),
          const Offset(0, -180),
        );
        await _pumpSettleSafe(tester);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'five target dashboard cards share a coordinated 350ms staggered entrance while Workouts hero remains unwrapped',
      (tester) async {
        final tapped = <String>[];
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            home: AmbientMotionHost(
              child: Scaffold(
                body: SingleChildScrollView(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: HomeDashboardContent(
                    summary: _populatedMotionSummary(),
                    onOpenWorkouts: () => tapped.add('workouts'),
                    onOpenNutrition: () => tapped.add('calories'),
                    onOpenHydration: () => tapped.add('water'),
                    onOpenSteps: () => tapped.add('steps'),
                    onOpenWeight: () => tapped.add('weight'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        expect(find.byType(HomeEntranceHost), findsOneWidget);
        expect(find.byType(HomeEntranceItem), findsNWidgets(5));

        // Approved Workouts hero must not be wrapped by HomeEntranceItem.
        expect(
          find.ancestor(
            of: find.byKey(const Key('home_overview_workouts')),
            matching: find.byType(HomeEntranceItem),
          ),
          findsNothing,
        );

        const targetKeys = [
          Key('home_overview_calories'),
          Key('home_overview_water'),
          Key('home_overview_steps'),
          Key('home_overview_weight'),
          Key('home_daily_goals_card'),
        ];

        final begins = <double>[];
        for (final key in targetKeys) {
          final ancestors = find.ancestor(
            of: find.byKey(key),
            matching: find.byType(HomeEntranceItem),
          );
          expect(ancestors, findsOneWidget, reason: 'One wrapper for $key');
          begins.add(tester.widget<HomeEntranceItem>(ancestors).begin);

          // Daily goals must not have nested HomeEntranceItem descendants.
          if (key == const Key('home_daily_goals_card')) {
            expect(
              find.descendant(
                of: find.byKey(key),
                matching: find.byType(HomeEntranceItem),
              ),
              findsNothing,
            );
          }
        }
        for (var i = 1; i < begins.length; i++) {
          expect(begins[i], greaterThan(begins[i - 1]));
        }

        // Semantics labels stay exposed on frame 0 via alwaysIncludeSemantics.
        for (final (key, expectedLabel) in const [
          (Key('home_overview_calories'), 'Calories: 1,800 kcal'),
          (Key('home_overview_water'), 'Water: 1.50 L'),
          (Key('home_overview_steps'), 'Steps: 6,500 steps'),
          (Key('home_overview_weight'), 'Latest weight: 72.50 kg'),
        ]) {
          expect(
            find.ancestor(
              of: find.byKey(key),
              matching: find.bySemanticsLabel(expectedLabel),
            ),
            findsOneWidget,
            reason: 'Frame-0 semantics for $key',
          );
        }

        // Mid-entrance: earlier card is further along than Daily Goals.
        await tester.pump(const Duration(milliseconds: 115));
        double opacityOf(Key key) {
          final fade = tester.widget<FadeTransition>(
            find
                .ancestor(
                  of: find.byKey(key),
                  matching: find.byType(FadeTransition),
                )
                .first,
          );
          expect(fade.alwaysIncludeSemantics, isTrue);
          return fade.opacity.value;
        }

        expect(
          opacityOf(const Key('home_overview_calories')),
          greaterThan(0.0),
        );
        expect(
          opacityOf(const Key('home_overview_calories')),
          greaterThan(opacityOf(const Key('home_daily_goals_card'))),
        );

        // Settled within 350ms total: all five cards at full opacity, compact height, tappable.
        await tester.pump(const Duration(milliseconds: 245));
        for (final key in targetKeys) {
          expect(opacityOf(key), 1.0, reason: 'Settled opacity for $key');
        }
        for (final key in const [
          Key('home_overview_calories'),
          Key('home_overview_water'),
          Key('home_overview_steps'),
          Key('home_overview_weight'),
        ]) {
          expect(tester.getSize(find.byKey(key)).height, lessThan(96));
          await tester.tap(find.byKey(key));
          await tester.pump();
        }
        expect(tapped, const ['calories', 'water', 'steps', 'weight']);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'Daily Goals card animated backdrop sits flush against the outer card border with no gap and preserves 20px inner padding across light and dark themes',
      (tester) async {
        for (final theme in [AppTheme.light, AppTheme.dark]) {
          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              home: AmbientMotionHost(
                child: Scaffold(
                  body: SingleChildScrollView(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: HomeDashboardContent(
                      summary: _populatedMotionSummary(),
                      onOpenWorkouts: () {},
                      onOpenNutrition: () {},
                      onOpenHydration: () {},
                      onOpenSteps: () {},
                      onOpenWeight: () {},
                    ),
                  ),
                ),
              ),
            ),
          );
          await _pumpSettleSafe(tester);

          final cardFinder = find.byKey(const Key('home_daily_goals_card'));
          final backdropFinder = find.byKey(
            const Key('home_daily_goals_motion_backdrop'),
          );
          expect(cardFinder, findsOneWidget);
          expect(backdropFinder, findsOneWidget);

          final cardWidget = tester.widget<AppCard>(cardFinder);
          expect(cardWidget.padding, EdgeInsets.zero);

          final backdrop = tester.widget<FitTrackAmbientBackdrop>(
            backdropFinder,
          );
          expect(backdrop.borderRadius, BorderRadius.circular(AppRadii.card));
          expect(backdrop.padding, const EdgeInsets.all(AppSpacing.card));

          final cardRect = tester.getRect(cardFinder);
          final backdropRect = tester.getRect(backdropFinder);
          expect(
            backdropRect,
            cardRect,
            reason: '${theme.brightness.name} flush bounds',
          );

          final titleRect = tester.getRect(find.text('Daily goals'));
          expect(
            titleRect.top - cardRect.top,
            greaterThanOrEqualTo(AppSpacing.card),
          );
          expect(
            titleRect.left - cardRect.left,
            greaterThanOrEqualTo(AppSpacing.card),
          );
          expect(tester.takeException(), isNull);
        }

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'Daily Goals progress bars animate smoothly within 350ms and snap immediately under reduced motion',
      (tester) async {
        const expectedProgress = <String, double>{
          'home_daily_goal_progress_calories': 0.9,
          'home_daily_goal_progress_protein': 1.0,
          'home_daily_goal_progress_carbohydrates': 0.8,
          'home_daily_goal_progress_fat': 55.0 / 70.0,
          'home_daily_goal_progress_water': 0.75,
          'home_daily_goal_progress_steps': 0.65,
        };

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            home: AmbientMotionHost(
              child: Scaffold(
                body: SingleChildScrollView(
                  child: HomeDashboardContent(
                    summary: _populatedMotionSummary(),
                    onOpenWorkouts: () {},
                    onOpenNutrition: () {},
                    onOpenHydration: () {},
                    onOpenSteps: () {},
                    onOpenWeight: () {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        // Frame 0 starts bounded indicators at 0.0 before the 0.44..1.00 reveal.
        for (final entry in expectedProgress.entries) {
          final bar = tester.widget<LinearProgressIndicator>(
            find.byKey(Key(entry.key)),
          );
          expect(bar.value, 0.0, reason: '${entry.key} frame 0');
        }

        // Mid-reveal at 245 ms (~0.70 normalized timeline): strictly between 0 and target.
        await tester.pump(const Duration(milliseconds: 245));
        for (final entry in expectedProgress.entries) {
          final bar = tester.widget<LinearProgressIndicator>(
            find.byKey(Key(entry.key)),
          );
          expect(bar.value, greaterThan(0.0), reason: '${entry.key} mid');
          expect(bar.value, lessThan(entry.value), reason: '${entry.key} mid');
        }

        // Settled at 350 ms (+5 ms margin): exact target progress values.
        await tester.pump(const Duration(milliseconds: 110));
        for (final entry in expectedProgress.entries) {
          final bar = tester.widget<LinearProgressIndicator>(
            find.byKey(Key(entry.key)),
          );
          expect(bar.value, entry.value, reason: '${entry.key} settled');
        }

        // Reduced motion via FitTrackMotionScope renders final state on frame 0.
        await tester.pumpWidget(
          FitTrackMotionScope(
            config: const FitTrackMotionConfig(reducedMotion: true),
            child: MaterialApp(
              theme: AppTheme.dark,
              home: AmbientMotionHost(
                child: Scaffold(
                  body: SingleChildScrollView(
                    child: HomeDashboardContent(
                      summary: _populatedMotionSummary(),
                      onOpenWorkouts: () {},
                      onOpenNutrition: () {},
                      onOpenHydration: () {},
                      onOpenSteps: () {},
                      onOpenWeight: () {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        expect(
          find.descendant(
            of: find.byType(HomeEntranceHost),
            matching: find.byType(FadeTransition),
          ),
          findsNothing,
        );
        for (final entry in expectedProgress.entries) {
          final bar = tester.widget<LinearProgressIndicator>(
            find.byKey(Key(entry.key)),
          );
          expect(bar.value, entry.value, reason: '${entry.key} reduced motion');
        }

        // Reduced motion via MediaQuery.disableAnimations also settles on frame 0.
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: MaterialApp(
              theme: AppTheme.light,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(disableAnimations: true),
                child: child!,
              ),
              home: Scaffold(
                body: SingleChildScrollView(
                  child: HomeDashboardContent(
                    summary: _populatedMotionSummary(),
                    onOpenWorkouts: () {},
                    onOpenNutrition: () {},
                    onOpenHydration: () {},
                    onOpenSteps: () {},
                    onOpenWeight: () {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        for (final entry in expectedProgress.entries) {
          final bar = tester.widget<LinearProgressIndicator>(
            find.byKey(Key(entry.key)),
          );
          expect(
            bar.value,
            entry.value,
            reason: '${entry.key} MediaQuery reduced motion',
          );
        }
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'five-card choreography stays overflow-free at 320px width and 2.0x text scale across light and dark themes',
      (tester) async {
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(320, 640);

        for (final theme in [AppTheme.light, AppTheme.dark]) {
          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(2.0)),
                child: child!,
              ),
              home: AmbientMotionHost(
                child: Scaffold(
                  body: SingleChildScrollView(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: HomeDashboardContent(
                      summary: _populatedMotionSummary(),
                      onOpenWorkouts: () {},
                      onOpenNutrition: () {},
                      onOpenHydration: () {},
                      onOpenSteps: () {},
                      onOpenWeight: () {},
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pump();
          expect(tester.takeException(), isNull);
          await tester.pump(const Duration(milliseconds: 175));
          expect(tester.takeException(), isNull);
          await tester.pump(const Duration(milliseconds: 185));
          expect(tester.takeException(), isNull);

          final cardRect = tester.getRect(
            find.byKey(const Key('home_daily_goals_card')),
          );
          final backdropRect = tester.getRect(
            find.byKey(const Key('home_daily_goals_motion_backdrop')),
          );
          expect(backdropRect, cardRect);
        }

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'HomeDashboardContent featured workout rings keep 3.2s ambientPulse scope even beneath a 14s ambientDrift ancestor',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.dark,
            home: AmbientMotionHost(
              key: const Key('test_parent_drift_host'),
              duration: FitTrackMotion.ambientDrift,
              child: Scaffold(
                body: SingleChildScrollView(
                  child: HomeDashboardContent(
                    summary: _populatedMotionSummary(),
                    onOpenWorkouts: () {},
                    onOpenNutrition: () {},
                    onOpenHydration: () {},
                    onOpenSteps: () {},
                    onOpenWeight: () {},
                  ),
                ),
              ),
            ),
          ),
        );
        await _pumpSettleSafe(tester);

        final parentCtrl = AmbientMotionScope.maybeControllerOf(
          tester.element(
            find.byKey(const Key('home_daily_goals_motion_backdrop')),
          ),
        )!;
        final ringsFinder = find.byKey(
          const Key('home_featured_workout_rings'),
        );
        final ringsCtrl = AmbientMotionScope.maybeControllerOf(
          tester.element(ringsFinder),
        )!;
        final rings = tester.widget<FitTrackHeartRateRings>(ringsFinder);

        expect(parentCtrl.duration, FitTrackMotion.ambientDrift);
        expect(ringsCtrl.duration, FitTrackMotion.ambientPulse);
        expect(identical(ringsCtrl, parentCtrl), isFalse);
        expect(identical(rings.progress, ringsCtrl.progress), isTrue);
        expect(rings.intensity, 0.62);
        expect(rings.opacity, 0.24);
        expect(ringsCtrl.isAnimating, isTrue);

        await tester.pumpWidget(const SizedBox.shrink());
        expect(parentCtrl.isDisposed, isTrue);
        expect(ringsCtrl.isDisposed, isTrue);
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'HomePage decorative backdrops and featured workout rings each isolate CustomPaint behind a single RepaintBoundary without wrapping foreground content',
      (tester) async {
        final repository = HomeDashboardRepository(
          currentUserId: () => fakeProfileUserId,
        );
        addTearDown(repository.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.dark,
            home: Scaffold(body: HomePage(dashboardRepository: repository)),
          ),
        );
        await _pumpSettleSafe(tester);

        final headerBoundary = find.descendant(
          of: find.byKey(const Key('home_header_motion_backdrop')),
          matching: find.byType(RepaintBoundary),
        );
        expect(headerBoundary, findsOneWidget);
        expect(
          find.descendant(
            of: headerBoundary,
            matching: find.byKey(const Key('home_welcome_heading')),
          ),
          findsNothing,
        );

        final goalsBoundary = find.descendant(
          of: find.byKey(const Key('home_daily_goals_motion_backdrop')),
          matching: find.byType(RepaintBoundary),
        );
        expect(goalsBoundary, findsOneWidget);
        expect(
          find.descendant(
            of: goalsBoundary,
            matching: find.text('Daily goals'),
          ),
          findsNothing,
        );

        final ringsBoundary = find.descendant(
          of: find.byKey(const Key('home_featured_workout_rings_motion_host')),
          matching: find.byType(RepaintBoundary),
        );
        expect(ringsBoundary, findsOneWidget);
        expect(
          find.descendant(
            of: ringsBoundary,
            matching: find.byType(CustomPaint),
          ),
          findsOneWidget,
        );

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );
  });
}

HomeDashboardDailySummary _populatedMotionSummary() {
  final date = DateTime.utc(2026, 12, 15);
  final created = DateTime.utc(2026, 12, 10);
  final updated = DateTime.utc(2026, 12, 15, 12);
  return HomeDashboardDailySummary(
    date: date,
    workouts: const HomeDashboardAvailable(
      HomeDashboardWorkoutSummary(
        completedStrengthSessions: HomeDashboardAvailable(1),
        completedStrengthDurationSeconds: HomeDashboardAvailable(2700),
        recentStrengthWorkoutName: HomeDashboardAvailable('Upper Body'),
        cardio: HomeDashboardAvailable(
          CardioAnalytics(
            activityCount: 1,
            durationSeconds: 1800,
            distance: CardioMetricTotal(value: 5, recordedCount: 1),
            calories: CardioMetricTotal(value: 320, recordedCount: 1),
            byType: [],
          ),
        ),
      ),
    ),
    nutrition: HomeDashboardAvailable(
      HomeDashboardNutritionSummary(
        intake: DailyNutritionSummary(
          date: date,
          caloriesKcal: 1800,
          proteinG: 120,
          carbohydratesG: 200,
          fatG: 55,
          entryCount: 3,
          mealCounts: const {
            MealType.breakfast: 1,
            MealType.lunch: 1,
            MealType.dinner: 1,
          },
          mealCalories: const {
            MealType.breakfast: 500,
            MealType.lunch: 700,
            MealType.dinner: 600,
          },
        ),
        goals: HomeDashboardAvailable(
          NutritionGoals(
            userId: fakeProfileUserId,
            dailyCaloriesKcal: 2000,
            dailyProteinG: 120,
            dailyCarbohydratesG: 250,
            dailyFatG: 70,
            createdAt: created,
            updatedAt: updated,
          ),
        ),
      ),
    ),
    hydration: HomeDashboardAvailable(
      HomeDashboardHydrationSummary(
        consumedMl: 1500,
        goal: HomeDashboardAvailable(
          HydrationGoal(
            userId: fakeProfileUserId,
            targetMl: 2000,
            createdAt: created,
            updatedAt: updated,
          ),
        ),
      ),
    ),
    steps: HomeDashboardAvailable(
      HomeDashboardStepsSummary(
        record: DailyStepRecord(
          id: '123e4567-e89b-42d3-a456-426614174102',
          ownerUserId: fakeProfileUserId,
          calendarDate: date,
          stepCount: 6500,
          source: StepRecordingSource.manual,
          createdAt: created,
          updatedAt: updated,
        ),
        goal: HomeDashboardAvailable(
          StepGoal(
            userId: fakeProfileUserId,
            dailyTarget: 10000,
            createdAt: created,
            updatedAt: updated,
          ),
        ),
      ),
    ),
    weight: HomeDashboardAvailable(
      HomeDashboardWeightSummary(
        latest: WeightRecord(
          id: '123e4567-e89b-42d3-a456-426614174100',
          ownerUserId: fakeProfileUserId,
          weightKg: 72.5,
          measuredOn: date,
          createdAt: created,
          updatedAt: updated,
        ),
        goal: HomeDashboardAvailable(
          WeightGoal(
            id: '123e4567-e89b-42d3-a456-426614174101',
            ownerUserId: fakeProfileUserId,
            targetWeightKg: 70,
            goalCreatedOn: date,
            createdAt: created,
            updatedAt: updated,
          ),
        ),
      ),
    ),
    fitnessTargets: HomeDashboardAvailable(
      FitnessTargets(userId: fakeProfileUserId),
    ),
  );
}

class _CountingRepository {
  _CountingRepository({required VoidCallback onLoad}) {
    repo = HomeDashboardRepository(
      currentUserId: () {
        onLoad();
        return fakeProfileUserId;
      },
    );
  }

  late final HomeDashboardRepository repo;

  void dispose() => repo.dispose();
}
