import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fittrack/app/fit_track_app.dart';
import 'package:fittrack/core/motion/ambient_ticker_controller.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/features/home/domain/home_dashboard.dart';
import 'package:fittrack/features/home/domain/home_dashboard_repository.dart';
import 'package:fittrack/features/home/presentation/home_dashboard_content.dart';
import 'package:fittrack/features/home/presentation/home_page.dart';
import 'package:fittrack/features/workouts/presentation/workouts_page.dart';
import 'package:fittrack/core/motion/fit_track_ambient_backdrop.dart';
import 'package:fittrack/core/motion/fit_track_animated_gradient.dart';
import 'package:fittrack/core/motion/fit_track_flowing_lines.dart';
import 'package:fittrack/core/motion/fit_track_heart_rate_rings.dart';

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
      'HomePage uses a single AmbientMotionHost sharing one controller across Style E background, Style C header lines, and Style D featured workout rings in light and dark themes',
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
              findsOneWidget,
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

            // All three regions share the exact same AmbientTickerController instance.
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
            final ringsController = AmbientMotionScope.maybeControllerOf(
              tester.element(ringsFinder),
            );
            expect(backgroundController, isNotNull);
            expect(identical(backgroundController, headerController), isTrue);
            expect(identical(backgroundController, ringsController), isTrue);
            expect(backgroundController!.isAnimating, isTrue);

            final t0 = backgroundController.value;
            await tester.pump(const Duration(milliseconds: 180));
            final t1 = backgroundController.value;
            expect(t1, isNot(equals(t0)));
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
        expect(find.byType(AmbientMotionHost), findsOneWidget);

        final homeBackdropElement = tester.element(
          find.byKey(const Key('home_dashboard_background_backdrop')),
        );
        final homeController = AmbientMotionScope.maybeControllerOf(
          homeBackdropElement,
        );
        expect(homeController, isNotNull);
        expect(homeController!.isVisible, isTrue);
        expect(homeController.isTickerModeEnabled, isTrue);
        expect(homeController.isAnimating, isTrue);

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
        await tester.pump(const Duration(milliseconds: 200));
        expect(homeController.value, pausedProgress);

        // Switch back to Home tab: same controller resumes cleanly and scroll stays preserved.
        await tester.tap(find.text('Home').last);
        await _pumpSettleSafe(tester);

        final resumedController = AmbientMotionScope.maybeControllerOf(
          tester.element(
            find.byKey(const Key('home_dashboard_background_backdrop')),
          ),
        );
        expect(identical(resumedController, homeController), isTrue);
        expect(homeController.isVisible, isTrue);
        expect(homeController.isTickerModeEnabled, isTrue);
        expect(homeController.isAnimating, isTrue);
        expect(workoutsController.isVisible, isFalse);
        expect(workoutsController.isTickerModeEnabled, isFalse);
        expect(workoutsController.isAnimating, isFalse);
        expect(
          tester.state<ScrollableState>(homeScrollable).position.pixels,
          initialOffset,
        );

        await tester.pumpWidget(const SizedBox.shrink());
        expect(homeController.isDisposed, isTrue);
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
        expect(homeController.isAnimating, isTrue);

        // App lifecycle pause stops ticking; resume restarts cleanly.
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.pump();
        expect(homeController.isAppForeground, isFalse);
        expect(homeController.isAnimating, isFalse);

        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pump();
        expect(homeController.isAppForeground, isTrue);
        expect(homeController.isAnimating, isTrue);

        // Pushing a full-screen route pauses Home's ticker; popping resumes.
        Navigator.of(tester.element(find.byType(HomePage))).push<void>(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Center(child: Text('Detail'))),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Detail'), findsOneWidget);
        expect(homeController.isTickerModeEnabled, isFalse);
        expect(homeController.isAnimating, isFalse);

        Navigator.of(tester.element(find.text('Detail'))).pop();
        await _pumpSettleSafe(tester);
        expect(homeController.isTickerModeEnabled, isTrue);
        expect(homeController.isAnimating, isTrue);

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
        expect(tester.takeException(), isNull);

        // Disposal cleans up all controllers without ticker leaks.
        await tester.pumpWidget(const SizedBox.shrink());
        expect(homeController.isDisposed, isTrue);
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
                        onLogWeight: () {},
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
  });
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
