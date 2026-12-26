import 'package:fittrack/core/constants/app_spacing.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_semantic_colors.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/cardio/domain/cardio_activity.dart';
import 'package:fittrack/features/home/domain/home_dashboard.dart';
import 'package:fittrack/features/progress/data/progress_activity_history_repository.dart';
import 'package:fittrack/features/progress/domain/activity_history.dart';
import 'package:fittrack/features/progress/domain/goal_completion_analytics.dart';
import 'package:fittrack/features/progress/domain/progress_analytics_range.dart';
import 'package:fittrack/features/progress/domain/weekly_progress_analytics.dart';
import 'package:fittrack/features/progress/presentation/progress_activity_history_section.dart';
import 'package:fittrack/features/progress/presentation/progress_goal_completion_section.dart';
import 'package:fittrack/features/progress/presentation/progress_page.dart';
import 'package:fittrack/features/progress/presentation/weekly_progress_section.dart';
import 'package:fittrack/features/workouts/data/exercise_repository.dart';
import 'package:fittrack/features/workouts/domain/exercise.dart';
import 'package:fittrack/features/workouts/domain/workout_models.dart';
import 'package:fittrack/features/workouts/domain/workout_repositories.dart';
import 'package:fittrack/shared/widgets/app_card.dart';
import 'package:fittrack/shared/widgets/section_header.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../cardio/support/fake_cardio_activity_repository.dart';

const _owner = '123e4567-e89b-42d3-a456-426614174000';

void main() {
  testWidgets(
    'WeeklyProgressSection uses theme tertiary nutrition accent, compact snapshot grid, AppCard, and liveRegion in light and dark themes',
    (tester) async {
      final semanticsHandle = tester.ensureSemantics();
      try {
        final start = DateTime.utc(2026, 12, 7);
        final summary = HomeDashboardWeeklySummary(
          from: start,
          through: start.add(const Duration(days: 6)),
          days: [
            for (var index = 0; index < 7; index++)
              HomeDashboardWeeklyDay(
                date: start.add(Duration(days: index)),
                completedStrengthWorkouts: 1,
                cardioActivities: 1,
                workoutDurationSeconds: 2400,
                strengthDurationSeconds: 1500,
                cardioDurationSeconds: 900,
                cardioDistanceKm: 3.0,
                consumedCaloriesKcal: 2100,
                proteinG: 140,
                carbohydratesG: 220,
                fatG: 70,
                hydrationMl: 2000,
                steps: 9000,
                weightMeasurements: index.isEven ? 1 : 0,
                firstWeightKg: index == 0 ? 75.0 : null,
                latestWeightKg: index.isEven ? 74.5 : null,
                minimumWeightKg: index.isEven ? 74.5 : null,
                maximumWeightKg: index.isEven ? 75.0 : null,
              ),
          ],
        );
        final analytics = WeeklyProgressAnalytics(
          current: summary,
          previous: null,
          comparisonDayCount: 7,
        );

        for (final theme in [AppTheme.light, AppTheme.dark]) {
          await tester.pumpWidget(
            _reducedMotionApp(
              MaterialApp(
                theme: theme,
                home: Scaffold(
                  body: SingleChildScrollView(
                    child: WeeklyProgressSection(
                      analytics: analytics,
                      selectedDate: DateTime(2026, 12, 9),
                      currentWeekStart: DateTime(2026, 12, 7),
                      loading: false,
                      error: null,
                      onPrevious: () {},
                      onNext: () {},
                      onRetry: () {},
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.byType(AppCard), findsOneWidget);
          final nutritionDot = find.byWidgetPredicate(
            (widget) =>
                widget is Container &&
                widget.decoration is BoxDecoration &&
                (widget.decoration as BoxDecoration).shape == BoxShape.circle &&
                (widget.decoration as BoxDecoration).color ==
                    theme.colorScheme.tertiary,
          );
          expect(nutritionDot, findsWidgets);

          final snapshotGrid = find.byKey(const Key('weekly_snapshot_grid'));
          expect(snapshotGrid, findsOneWidget);
          for (final tileKey in const [
            Key('weekly_snapshot_training'),
            Key('weekly_snapshot_nutrition'),
            Key('weekly_snapshot_steps'),
            Key('weekly_snapshot_hydration'),
          ]) {
            expect(
              find.descendant(of: snapshotGrid, matching: find.byKey(tileKey)),
              findsOneWidget,
            );
          }
          expect(
            find.descendant(of: snapshotGrid, matching: find.text('Weight')),
            findsNothing,
          );
          expect(find.textContaining(RegExp(r'Protein \d+%')), findsNothing);
          expect(find.textContaining(RegExp(r'Carbs \d+%')), findsNothing);
          expect(find.textContaining(RegExp(r'Fat \d+%')), findsNothing);

          final nutritionIcon = tester.widget<Icon>(
            find.descendant(
              of: find.byKey(const Key('weekly_snapshot_nutrition')),
              matching: find.byIcon(Icons.restaurant_outlined),
            ),
          );
          expect(nutritionIcon.color, theme.colorScheme.tertiary);

          final rangeText = tester.widget<Text>(
            find
                .byWidgetPredicate(
                  (widget) =>
                      widget is Text && (widget.data?.contains('–') ?? false),
                )
                .first,
          );
          expect(
            rangeText.style?.fontFeatures,
            contains(const FontFeature.tabularFigures()),
          );
          expect(tester.takeException(), isNull);
        }

        // Loading and error states expose liveRegion semantics and 48px Retry target.
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              theme: AppTheme.light,
              home: Scaffold(
                body: WeeklyProgressSection(
                  analytics: null,
                  selectedDate: DateTime(2026, 12, 9),
                  currentWeekStart: DateTime(2026, 12, 7),
                  loading: true,
                  error: null,
                  onPrevious: () {},
                  onNext: () {},
                  onRetry: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(
          find.ancestor(
            of: find.byKey(const Key('weekly_progress_loading')),
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is Semantics &&
                  (widget.properties.liveRegion ?? false),
            ),
          ),
          findsOneWidget,
        );

        var retries = 0;
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              theme: AppTheme.dark,
              home: Scaffold(
                body: WeeklyProgressSection(
                  analytics: null,
                  selectedDate: DateTime(2026, 12, 9),
                  currentWeekStart: DateTime(2026, 12, 7),
                  loading: false,
                  error: 'Weekly overview unavailable',
                  onPrevious: () {},
                  onNext: () {},
                  onRetry: () => retries++,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final errorBanner = find.byWidgetPredicate(
          (widget) =>
              widget is DecoratedBox &&
              widget.decoration is BoxDecoration &&
              (widget.decoration as BoxDecoration).color ==
                  AppTheme.dark.colorScheme.errorContainer,
        );
        expect(errorBanner, findsOneWidget);
        final retryButton = find.widgetWithText(TextButton, 'Retry');
        expect(
          tester.getSize(retryButton).height,
          greaterThanOrEqualTo(AppSizes.minimumTapTarget),
        );
        await tester.tap(retryButton);
        await tester.pump();
        expect(retries, 1);
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets(
    'ProgressPage analytics use AppCard, AppSpacing.xl icon wells, and stack cleanly at 320px 2.0x in both themes',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1;
      const exercises = LocalExerciseRepository();
      final builtIn = exercises.getAllBuiltInExercises().first;
      final now = DateTime.now().toUtc();
      final analyticsRepo = _FakeWorkoutAnalyticsRepo([
        _sampleWorkoutRecord(builtIn, now.subtract(const Duration(days: 1))),
      ]);
      final cardioRepo = FakeCardioActivityRepository(
        initial: [
          CardioActivity(
            id: '123e4567-e89b-42d3-a456-426614174501',
            ownerUserId: cardioTestOwner,
            activityType: CardioActivityType.running,
            activityAt: now.subtract(const Duration(days: 1)),
            durationSeconds: 1800,
            distanceKm: 5.0,
            caloriesBurnedKcal: 340,
            createdAt: now,
            updatedAt: now,
          ),
        ],
      );

      for (final (theme, width, scale) in [
        (AppTheme.light, 320.0, 2.0),
        (AppTheme.dark, 320.0, 2.0),
        (AppTheme.dark, 840.0, 1.0),
      ]) {
        tester.view.physicalSize = Size(width, 900);
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              theme: theme,
              home: Builder(
                builder: (context) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: TextScaler.linear(scale)),
                  child: Scaffold(
                    body: ProgressPage(
                      key: ValueKey((theme.brightness, width, scale)),
                      repository: analyticsRepo,
                      exercises: exercises,
                      cardioRepository: cardioRepo,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final longTermHeading = find.byKey(
          const Key('long_term_progress_heading'),
        );
        await tester.scrollUntilVisible(
          longTermHeading,
          250,
          scrollable: _progressScrollable(),
        );
        await tester.pumpAndSettle();
        final iconWell = find.descendant(
          of: longTermHeading,
          matching: find.byType(Container),
        );
        expect(iconWell, findsOneWidget);
        expect(tester.getSize(iconWell).width, AppSpacing.xl);
        expect(tester.getSize(iconWell).height, AppSpacing.xl);

        final summaryStrip = find.byKey(
          const Key('workout_frequency_summary_strip'),
        );
        await tester.scrollUntilVisible(
          summaryStrip,
          250,
          scrollable: _progressScrollable(),
        );
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byType(WorkoutFrequencyChartCard),
            matching: summaryStrip,
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: summaryStrip, matching: find.byType(AppCard)),
          findsNothing,
        );
        expect(
          find.descendant(
            of: summaryStrip,
            matching: find.text('Completed workouts'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: summaryStrip,
            matching: find.text('Active strength days'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: summaryStrip,
            matching: find.text('Average per week'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: summaryStrip,
            matching: find.text('Recorded duration'),
          ),
          findsNothing,
        );
        expect(find.text('Average recorded duration'), findsNothing);
        expect(find.text('Completed sets'), findsNothing);
        expect(find.text('Completed reps'), findsNothing);
        expect(find.text('Weighted volume'), findsNothing);

        if (width == 320.0 && scale >= 2.0) {
          final completedItem = find.byKey(
            const Key('workout_summary_completed_workouts'),
          );
          final activeDaysItem = find.byKey(
            const Key('workout_summary_active_days'),
          );
          await tester.scrollUntilVisible(
            activeDaysItem,
            250,
            scrollable: _progressScrollable(),
          );
          await tester.pumpAndSettle();
          final completedRect = tester.getRect(completedItem);
          final activeDaysRect = tester.getRect(activeDaysItem);
          expect(activeDaysRect.top, greaterThan(completedRect.bottom - 1.0));
        }

        final cardioGrid = find.byKey(const Key('cardio_summary_grid'));
        await tester.scrollUntilVisible(
          cardioGrid,
          250,
          scrollable: _progressScrollable(),
        );
        await tester.pumpAndSettle();
        expect(
          find.descendant(of: cardioGrid, matching: find.byType(AppCard)),
          findsNothing,
        );
        expect(
          find.descendant(
            of: cardioGrid,
            matching: find.byKey(const Key('cardio_summary_activities')),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: cardioGrid,
            matching: find.byKey(const Key('cardio_summary_duration')),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: cardioGrid,
            matching: find.byKey(const Key('cardio_summary_distance')),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: cardioGrid,
            matching: find.byKey(const Key('cardio_summary_calories')),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'ProgressGoalCompletionSection counts above-target day as met with neutral over-target note and keeps semantic warning notice for unavailable source',
    (tester) async {
      final today = DateTime.now();
      final date = DateTime.utc(today.year, today.month, today.day);
      for (final theme in [AppTheme.light, AppTheme.dark]) {
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              theme: theme,
              themeAnimationDuration: Duration.zero,
              home: Scaffold(
                body: SingleChildScrollView(
                  child: ProgressGoalCompletionSection(
                    range: GoalCompletionRange.thirtyDays,
                    nutrition: DailyGoalSourceSnapshot(
                      title: 'Nutrition goals',
                      manageLabel: 'Manage nutrition goals',
                      loading: false,
                      unavailable: false,
                      targetUnavailable: false,
                      partial: false,
                      targets: const {
                        DailyProgressGoalMetric.calories: 2000,
                        DailyProgressGoalMetric.protein: null,
                        DailyProgressGoalMetric.carbohydrates: null,
                        DailyProgressGoalMetric.fat: null,
                      },
                      days: {
                        DailyProgressGoalMetric.calories: [
                          DailyGoalObservation(date: date, actual: 2600),
                        ],
                      },
                      onRetry: () {},
                      onManage: () {},
                    ),
                    hydration: DailyGoalSourceSnapshot(
                      title: 'Hydration goal',
                      manageLabel: 'Manage hydration goal',
                      loading: false,
                      unavailable: true,
                      targetUnavailable: false,
                      partial: false,
                      targets: const {},
                      days: const {},
                      onRetry: () {},
                      onManage: () {},
                    ),
                    steps: DailyGoalSourceSnapshot(
                      title: 'Daily steps goal',
                      manageLabel: 'Manage step goal',
                      loading: true,
                      unavailable: false,
                      targetUnavailable: false,
                      partial: false,
                      targets: const {},
                      days: const {},
                      onRetry: () {},
                      onManage: () {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));

        expect(
          find.byKey(const Key('goal_completion_source_loading')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('progress_goal_completion')),
            matching: find.byType(LinearProgressIndicator),
          ),
          findsOneWidget, // Only the loading indicator in steps.
        );
        expect(
          find.byKey(const Key('goal_completion_calories_window_bar')),
          findsOneWidget,
        );
        final caloriesRow = find.byKey(const Key('goal_completion_calories'));
        expect(
          find.descendant(
            of: caloriesRow,
            matching: find.text('1 of 1 day met'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: caloriesRow,
            matching: find.text(
              '1 met · 0 not met · 29 unrecorded (3% of 30 days)',
            ),
          ),
          findsOneWidget,
        );
        final overTarget = tester.widget<Text>(
          find.descendant(
            of: caloriesRow,
            matching: find.byKey(
              const Key('goal_completion_calories_over_target'),
            ),
          ),
        );
        expect(overTarget.data, '1 day over target');
        expect(overTarget.style?.color, theme.colorScheme.onSurfaceVariant);
        expect(
          find.byKey(const Key('goal_completion_threshold_notice')),
          findsNothing,
        );
        expect(find.byIcon(Icons.arrow_upward_rounded), findsNothing);

        final warningBg = theme
            .extension<AppSemanticColors>()
            ?.warningContainer;
        expect(
          find.byWidgetPredicate(
            (widget) =>
                widget is Container &&
                widget.decoration is BoxDecoration &&
                (widget.decoration as BoxDecoration).color == warningBg,
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'ProgressActivityHistorySection uses themed errorContainer banner, AppCard, SectionHeader, and 48px retry in both themes',
    (tester) async {
      final semanticsHandle = tester.ensureSemantics();
      try {
        for (final theme in [AppTheme.light, AppTheme.dark]) {
          await tester.pumpWidget(
            _reducedMotionApp(
              MaterialApp(
                theme: theme,
                home: Scaffold(
                  body: SingleChildScrollView(
                    child: ProgressActivityHistorySection(
                      repository: _FailingHistoryRepository(),
                      range: ProgressAnalyticsRange.thirtyDays,
                      onOpenActivity: (_) {},
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.byType(AppCard), findsOneWidget);
          expect(find.byType(SectionHeader), findsOneWidget);
          expect(
            find.byWidgetPredicate(
              (widget) =>
                  widget is Container &&
                  widget.decoration is BoxDecoration &&
                  (widget.decoration as BoxDecoration).color ==
                      theme.colorScheme.errorContainer,
            ),
            findsOneWidget,
          );
          final retry = find.widgetWithText(
            TextButton,
            'Retry activity history',
          );
          expect(
            tester.getSize(retry).height,
            greaterThanOrEqualTo(AppSizes.minimumTapTarget),
          );
          final errorSemantics = tester.getSemantics(
            find.byKey(const Key('progress_activity_error')),
          );
          expect(errorSemantics.label, contains('temporarily unavailable'));
          expect(tester.takeException(), isNull);
        }
      } finally {
        semanticsHandle.dispose();
      }
    },
  );
}

Finder _progressScrollable() => find
    .descendant(
      of: find.byKey(const Key('progress_analytics_list')),
      matching: find.byType(Scrollable),
    )
    .first;

WorkoutAnalyticsRecord _sampleWorkoutRecord(Exercise exercise, DateTime at) {
  const sessionId = '123e4567-e89b-42d3-a456-426614174600';
  const entryId = '123e4567-e89b-42d3-a456-426614174601';
  const setId = '123e4567-e89b-42d3-a456-426614174602';
  return WorkoutAnalyticsRecord(
    session: WorkoutSession(
      id: sessionId,
      ownerId: _owner,
      name: 'Upper strength',
      startedAt: at,
      completedAt: at.add(const Duration(minutes: 40)),
      recordedDurationSeconds: 2400,
      durationSource: WorkoutDurationSource.activeTimer,
      status: WorkoutSessionStatus.completed,
    ),
    exercise: WorkoutSessionExercise(
      id: entryId,
      sessionId: sessionId,
      exercise: WorkoutExerciseReference(
        exerciseId: exercise.id,
        isCustom: false,
      ),
      order: 1,
      plannedSets: 3,
      targetRepetitions: 8,
      targetWeightKg: 60,
    ),
    set: WorkoutSet(
      id: setId,
      ownerId: _owner,
      sessionExerciseId: entryId,
      setNumber: 1,
      repetitions: 8,
      weightKg: 60,
      isCompleted: true,
      createdAt: at,
      updatedAt: at,
    ),
  );
}

class _FakeWorkoutAnalyticsRepo implements WorkoutAnalyticsRepository {
  _FakeWorkoutAnalyticsRepo(this.records);
  final List<WorkoutAnalyticsRecord> records;

  @override
  Future<WorkoutResult<WorkoutAnalyticsData>> analytics({
    DateTime? from,
    DateTime? through,
  }) async => WorkoutSuccess(WorkoutAnalyticsData(records: records));
}

class _FailingHistoryRepository implements ProgressActivityHistoryRepository {
  @override
  String? currentUserId = _owner;

  @override
  Future<ActivityHistoryResult> load(ProgressAnalyticsRange range) async {
    throw StateError('unavailable');
  }
}

Widget _reducedMotionApp(Widget app) => FitTrackMotionScope(
  config: const FitTrackMotionConfig(reducedMotion: true),
  child: app,
);
