import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/steps/domain/daily_step_activity.dart';
import 'package:fittrack/features/steps/domain/step_goal_streak.dart';
import 'package:fittrack/features/steps/domain/step_tracking_models.dart';
import 'package:fittrack/features/steps/presentation/daily_steps_activity_chart.dart';
import 'package:fittrack/features/steps/presentation/daily_steps_streak_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _owner = '123e4567-e89b-42d3-a456-426614174011';

Widget _wrap({
  required Widget child,
  ThemeData? theme,
  double width = 390,
  double height = 780,
  double textScale = 1.0,
}) => MaterialApp(
  theme: theme ?? AppTheme.light,
  home: MediaQuery(
    data: MediaQueryData(
      size: Size(width, height),
      textScaler: TextScaler.linear(textScale),
    ),
    child: Scaffold(
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: child,
      ),
    ),
  ),
);

DailyStepActivity _sampleActivity() {
  final hours = List<int>.filled(24, 0)
    ..[8] = 420
    ..[9] = 1250
    ..[18] = 680;
  return DailyStepActivity(
    ownerUserId: _owner,
    calendarDate: DateTime(2026, 12, 28),
    hourlySteps: hours,
    estimatedActiveDurationMs: 135000, // 2m 15s
    source: DailyStepActivitySource.sensorCounter,
    completeness: DailyStepActivityCompleteness.complete,
    lastEventTimestamp: DateTime.utc(2026, 12, 28, 18, 20),
    lastElapsedRealtimeMs: 55000,
    lastSensorKind: StepSensorKind.stepCounter,
    boutOpen: false,
    updatedAt: DateTime.utc(2026, 12, 28, 18, 20),
  );
}

void main() {
  group('DailyStepsHourlyActivityCard', () {
    testWidgets(
      'renders 12 AM–11 PM chart, Estimated Walking Time, and updates readout on navigation',
      (tester) async {
        await tester.pumpWidget(
          _wrap(
            child: DailyStepsHourlyActivityCard(activity: _sampleActivity()),
          ),
        );

        expect(find.text('Estimated Walking Time'), findsOneWidget);
        expect(find.text('2m 15s'), findsOneWidget);
        expect(find.text('12 AM'), findsOneWidget);
        expect(find.text('11 PM'), findsOneWidget);
        // Starts focused on the peak hour (9 AM · 1,250 steps).
        expect(find.text('9 AM · 1,250 steps'), findsOneWidget);

        await tester.tap(find.byKey(const Key('daily_steps_hourly_prev')));
        await tester.pump();
        expect(find.text('8 AM · 420 steps'), findsOneWidget);

        await tester.tap(find.byKey(const Key('daily_steps_hourly_next')));
        await tester.pump();
        expect(find.text('9 AM · 1,250 steps'), findsOneWidget);
      },
    );

    testWidgets(
      'shows honest unavailable state for manual entries without fabricating bars',
      (tester) async {
        await tester.pumpWidget(
          _wrap(
            child: const DailyStepsHourlyActivityCard(
              activity: null,
              isManualEntry: true,
              hasDailySteps: true,
            ),
          ),
        );

        expect(
          find.byKey(const Key('daily_steps_hourly_unavailable')),
          findsOneWidget,
        );
        expect(
          find.text('Hourly activity unavailable for manual entry.'),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('daily_steps_hourly_chart_canvas')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'renders cleanly at 320px width, 1.6x text scale, in light and dark themes',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        for (final theme in [AppTheme.light, AppTheme.dark]) {
          await tester.pumpWidget(
            _wrap(
              theme: theme,
              width: 320,
              height: 640,
              textScale: 1.6,
              child: DailyStepsHourlyActivityCard(activity: _sampleActivity()),
            ),
          );
          expect(tester.takeException(), isNull);
          expect(find.text('Estimated Walking Time'), findsOneWidget);
        }
      },
    );
  });

  group('DailyStepsStreakCard', () {
    testWidgets(
      'renders dynamic goal, active streak, and completedToday states',
      (tester) async {
        await tester.pumpWidget(
          _wrap(
            child: const DailyStepsStreakCard(
              streak: StepGoalStreakResult(
                status: StepGoalStreakStatus.completedToday,
                currentStreak: 12,
                longestStreak: 18,
                todaySteps: 8400,
                todayGoal: 8000,
                todayCompleted: true,
                yesterdayCompleted: true,
                isPartial: false,
                hasApproximateGoalBoundary: false,
              ),
            ),
          ),
        );

        expect(find.text('Today’s goal completed'), findsOneWidget);
        expect(find.text('12 days'), findsOneWidget);
        expect(find.text('18 days'), findsOneWidget);
        expect(find.text('8,400 / 8,000 steps'), findsOneWidget);
        expect(
          find.byKey(const Key('daily_steps_streak_progress_bar')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'renders noGoal, broken, and approximate boundary note accurately',
      (tester) async {
        await tester.pumpWidget(
          _wrap(
            child: const DailyStepsStreakCard(
              streak: StepGoalStreakResult(
                status: StepGoalStreakStatus.noGoal,
                currentStreak: null,
                longestStreak: null,
                todaySteps: 4000,
                todayGoal: null,
                todayCompleted: false,
                yesterdayCompleted: false,
                isPartial: false,
                hasApproximateGoalBoundary: false,
              ),
            ),
          ),
        );
        expect(
          find.text('Set a daily step goal to track streaks'),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('daily_steps_current_streak')),
          findsNothing,
        );

        await tester.pumpWidget(
          _wrap(
            child: const DailyStepsStreakCard(
              streak: StepGoalStreakResult(
                status: StepGoalStreakStatus.broken,
                currentStreak: 0,
                longestStreak: 5,
                todaySteps: 1200,
                todayGoal: 9500,
                todayCompleted: false,
                yesterdayCompleted: false,
                isPartial: false,
                hasApproximateGoalBoundary: true,
              ),
            ),
          ),
        );
        expect(
          find.text('Streak paused — start a new run today'),
          findsOneWidget,
        );
        expect(find.text('0 days'), findsOneWidget);
        expect(find.text('5 days'), findsOneWidget);
        expect(find.text('1,200 / 9,500 steps · 8,300 left'), findsOneWidget);
        expect(
          find.byKey(const Key('daily_steps_streak_boundary_note')),
          findsOneWidget,
        );
      },
    );

    testWidgets('renders cleanly at 320px width, 1.6x text scale, dark theme', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        _wrap(
          theme: AppTheme.dark,
          width: 320,
          height: 640,
          textScale: 1.6,
          child: const DailyStepsStreakCard(
            streak: StepGoalStreakResult(
              status: StepGoalStreakStatus.inProgressWithActiveStreak,
              currentStreak: 4,
              longestStreak: 9,
              todaySteps: 3000,
              todayGoal: 7500,
              todayCompleted: false,
              yesterdayCompleted: true,
              isPartial: false,
              hasApproximateGoalBoundary: false,
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Streak active · today in progress'), findsOneWidget);
    });
  });
}
