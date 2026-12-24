import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fittrack/core/motion/ambient_ticker_controller.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_brand_colors.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/cardio/domain/cardio_activity.dart';
import 'package:fittrack/features/cardio/presentation/cardio_activity_details_page.dart';
import 'package:fittrack/features/cardio/presentation/cardio_section_page.dart';
import 'package:fittrack/core/motion/fit_track_ambient_backdrop.dart';
import 'package:fittrack/core/motion/fit_track_animated_gradient.dart';
import 'package:fittrack/core/motion/fit_track_flowing_lines.dart';

import '../support/fake_cardio_activity_repository.dart';

final _sampleTime = DateTime.utc(2026, 12, 22, 7, 30);

Future<void> _pumpSettleSafe(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump();
}

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  required String description,
  int maxTicks = 20,
  Duration step = const Duration(milliseconds: 50),
}) async {
  await tester.pump();
  for (var tick = 0; tick < maxTicks && !condition(); tick++) {
    await tester.pump(step);
  }
  expect(
    condition(),
    isTrue,
    reason:
        'Timed out waiting for $description after ${maxTicks * step.inMilliseconds} ms.',
  );
}

AmbientTickerController _controllerOfBackdrop(
  WidgetTester tester,
  Key backdropKey,
) {
  return AmbientMotionScope.maybeControllerOf(
    tester.element(find.byKey(backdropKey)),
  )!;
}

CardioActivity _sampleActivity() => CardioActivity(
  id: '123e4567-e89b-42d3-a456-426614174201',
  ownerUserId: cardioTestOwner,
  activityType: CardioActivityType.running,
  activityAt: _sampleTime,
  durationSeconds: 1800,
  distanceKm: 5.5,
  caloriesBurnedKcal: 420,
  title: 'Morning tempo run',
  notes: 'Felt steady throughout.',
  createdAt: _sampleTime,
  updatedAt: _sampleTime,
);

Widget _wrap({
  required ThemeData theme,
  required Widget child,
  MediaQueryData? mediaQueryData,
  bool ambientEnabled = true,
}) {
  final scoped = FitTrackMotionScope(
    config: FitTrackMotionConfig(ambientEnabled: ambientEnabled),
    child: child,
  );
  return MaterialApp(
    theme: theme,
    home: mediaQueryData == null
        ? scoped
        : MediaQuery(data: mediaQueryData, child: scoped),
  );
}

void main() {
  group('CardioSectionPage & CardioActivityDetailsPage ambient animations', () {
    testWidgets(
      'CardioSectionPage shares one controller across Style E gradient and Style C flowing lines while keeping history items and filters static',
      (tester) async {
        final activity = _sampleActivity();
        for (final theme in [AppTheme.light, AppTheme.dark]) {
          final repo = FakeCardioActivityRepository(initial: [activity]);
          await tester.pumpWidget(
            _wrap(
              theme: theme,
              child: CardioSectionPage(repository: repo),
            ),
          );
          await _pumpSettleSafe(tester);

          final backdropKey = const Key(
            'cardio_history_header_motion_backdrop',
          );
          final backdropFinder = find.byKey(backdropKey);
          expect(
            find.byKey(const Key('cardio_history_motion_host')),
            findsOneWidget,
          );
          expect(find.byType(AmbientMotionHost), findsOneWidget);
          expect(backdropFinder, findsOneWidget);

          final gradient = tester.widget<FitTrackAnimatedGradient>(
            find.descendant(
              of: backdropFinder,
              matching: find.byType(FitTrackAnimatedGradient),
            ),
          );
          final lines = tester.widget<FitTrackFlowingLines>(
            find.descendant(
              of: backdropFinder,
              matching: find.byType(FitTrackFlowingLines),
            ),
          );
          final controller = _controllerOfBackdrop(tester, backdropKey);
          expect(identical(gradient.progress, controller.progress), isTrue);
          expect(identical(lines.progress, controller.progress), isTrue);
          expect(controller.isAnimating, isTrue);

          // Decorative layer blocks pointer hits and excludes semantics.
          expect(
            find.descendant(
              of: backdropFinder,
              matching: find.byType(IgnorePointer),
            ),
            findsAtLeastNWidgets(1),
          );
          expect(
            find.descendant(
              of: backdropFinder,
              matching: find.byType(ExcludeSemantics),
            ),
            findsAtLeastNWidgets(1),
          );

          // History item cards stay free of ambient motion widgets.
          final itemFinder = find.byKey(
            Key('cardio_history_item_${activity.id}'),
          );
          await tester.scrollUntilVisible(
            itemFinder,
            200,
            scrollable: find
                .descendant(
                  of: find.byKey(const Key('cardio_history_scroll')),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          await _pumpSettleSafe(tester);
          expect(
            find.descendant(
              of: itemFinder,
              matching: find.byType(FitTrackAnimatedGradient),
            ),
            findsNothing,
          );
          expect(
            find.descendant(
              of: itemFinder,
              matching: find.byType(FitTrackFlowingLines),
            ),
            findsNothing,
          );
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      'CardioActivityDetailsPage shares one controller inside Midnight Navy hero while keeping metrics accurate and static',
      (tester) async {
        final activity = _sampleActivity();
        for (final theme in [AppTheme.light, AppTheme.dark]) {
          final brand = theme.extension<AppBrandColors>()!;
          final repo = FakeCardioActivityRepository(initial: [activity]);
          await tester.pumpWidget(
            _wrap(
              theme: theme,
              child: CardioActivityDetailsPage(
                repository: repo,
                activityId: activity.id,
              ),
            ),
          );
          await _pumpSettleSafe(tester);

          final hero = tester.widget<Container>(
            find.byKey(const Key('cardio_details_hero')),
          );
          expect((hero.decoration as BoxDecoration).color, brand.surface);

          final backdropKey = const Key('cardio_details_hero_motion_backdrop');
          final backdropFinder = find.byKey(backdropKey);
          expect(
            find.byKey(const Key('cardio_details_motion_host')),
            findsOneWidget,
          );
          expect(find.byType(AmbientMotionHost), findsOneWidget);

          final gradient = tester.widget<FitTrackAnimatedGradient>(
            find.descendant(
              of: backdropFinder,
              matching: find.byType(FitTrackAnimatedGradient),
            ),
          );
          final lines = tester.widget<FitTrackFlowingLines>(
            find.descendant(
              of: backdropFinder,
              matching: find.byType(FitTrackFlowingLines),
            ),
          );
          final controller = _controllerOfBackdrop(tester, backdropKey);
          expect(identical(gradient.progress, controller.progress), isTrue);
          expect(identical(lines.progress, controller.progress), isTrue);
          expect(controller.isAnimating, isTrue);

          // Metric readouts remain unchanged and outside animated backdrop.
          expect(find.text('30m 0s'), findsOneWidget);
          expect(find.text('5.5 km'), findsOneWidget);
          expect(find.text('420 kcal'), findsOneWidget);
          for (final keyName in const [
            'cardio_details_duration',
            'cardio_details_distance',
            'cardio_details_calories',
          ]) {
            expect(
              find.descendant(
                of: find.byKey(Key(keyName)),
                matching: find.byType(FitTrackAmbientBackdrop),
              ),
              findsNothing,
            );
          }
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      'respects reduced motion, visibility gating, app lifecycle pause/resume, disposal, and 320px 2.0x layout',
      (tester) async {
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(320, 640);

        final activity = _sampleActivity();
        final repo = FakeCardioActivityRepository(initial: [activity]);

        await tester.pumpWidget(
          _wrap(
            theme: AppTheme.dark,
            mediaQueryData: const MediaQueryData(
              size: Size(320, 640),
              textScaler: TextScaler.linear(2.0),
              disableAnimations: true,
            ),
            child: CardioSectionPage(repository: repo),
          ),
        );
        await _pumpSettleSafe(tester);

        final reducedController = _controllerOfBackdrop(
          tester,
          const Key('cardio_history_header_motion_backdrop'),
        );
        expect(reducedController.isReducedMotion, isTrue);
        expect(reducedController.isAnimating, isFalse);
        expect(
          reducedController.value,
          FitTrackMotion.reducedMotionStaticProgress,
        );
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(
          _wrap(
            theme: AppTheme.light,
            child: CardioSectionPage(repository: repo),
          ),
        );
        await _pumpSettleSafe(tester);

        final controller = _controllerOfBackdrop(
          tester,
          const Key('cardio_history_header_motion_backdrop'),
        );
        expect(controller.isAnimating, isTrue);

        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.pump();
        expect(controller.isAnimating, isFalse);

        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pump();
        expect(controller.isAnimating, isTrue);

        // Route push pauses ticking behind opaque route via TickerMode.
        final navigator = Navigator.of(
          tester.element(find.byType(CardioSectionPage)),
        );
        navigator.push<void>(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('Covered')),
          ),
        );
        await _pumpSettleSafe(tester);
        expect(controller.isAnimating, isFalse);

        navigator.pop();
        await _pumpUntil(
          tester,
          () => find.text('Covered', skipOffstage: false).evaluate().isEmpty,
          description: 'Covered route to dismiss',
        );
        expect(controller.isAnimating, isTrue);

        // Pointer pass-through on Log cardio activity button.
        await tester.tap(find.byKey(const Key('log_cardio_activity')));
        await _pumpUntil(
          tester,
          () => find.text('Activity details').evaluate().isNotEmpty,
          description: 'Activity details page to appear',
        );
        expect(find.text('Activity details'), findsOneWidget);

        // Dispose cleans up safely.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        expect(controller.isDisposed, isTrue);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
