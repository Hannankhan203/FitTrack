import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/cardio/domain/cardio_activity.dart';
import 'package:fittrack/features/cardio/domain/cardio_activity_repository.dart';
import 'package:fittrack/features/cardio/domain/cardio_analytics.dart';
import 'package:fittrack/features/home/domain/home_dashboard.dart';
import 'package:fittrack/features/progress/domain/weekly_progress_analytics.dart';
import 'package:fittrack/features/progress/presentation/progress_page.dart';
import 'package:fittrack/features/progress/presentation/weekly_progress_section.dart';
import 'package:fittrack/features/weight/domain/weight_goal.dart';
import 'package:fittrack/features/weight/domain/weight_goal_baseline.dart';
import 'package:fittrack/features/weight/domain/weight_history_analytics.dart';
import 'package:fittrack/features/weight/domain/weight_record.dart';
import 'package:fittrack/features/weight/presentation/weight_progress_summary_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _owner = '123e4567-e89b-42d3-a456-426614174000';
const _goalId = '123e4567-e89b-42d3-a456-426614174090';
const _cardioId = '123e4567-e89b-42d3-a456-426614174050';

Widget _reducedMotion(Widget child) => FitTrackMotionScope(
  config: const FitTrackMotionConfig(reducedMotion: true),
  child: child,
);

CardioActivity _cardioActivity(
  String id, {
  required DateTime activityAt,
  required int durationSeconds,
  double? distanceKm,
  int? caloriesBurnedKcal,
  CardioActivityType activityType = CardioActivityType.running,
}) => CardioActivity(
  id: id,
  ownerUserId: _owner,
  activityType: activityType,
  activityAt: activityAt,
  durationSeconds: durationSeconds,
  distanceKm: distanceKm,
  caloriesBurnedKcal: caloriesBurnedKcal,
  createdAt: activityAt,
  updatedAt: activityAt,
);

WeightRecord _weight(int id, DateTime date, double kg) => WeightRecord(
  id: '123e4567-e89b-42d3-a456-${id.toString().padLeft(12, '0')}',
  ownerUserId: _owner,
  weightKg: kg,
  measuredOn: date,
  createdAt: DateTime.utc(date.year, date.month, date.day, 8),
  updatedAt: DateTime.utc(date.year, date.month, date.day, 8),
);

WeightGoal _weightGoal(double targetKg) => WeightGoal(
  id: _goalId,
  ownerUserId: _owner,
  targetWeightKg: targetKg,
  goalCreatedOn: DateTime.utc(2026, 5, 1),
  createdAt: DateTime.utc(2026, 5, 1),
  updatedAt: DateTime.utc(2026, 5, 1),
);

Widget _weightCardHost({
  required List<WeightRecord> records,
  WeightGoal? goal,
  double? baselineKg,
  WeightGoalBaselineSource? baselineSource,
  bool baselineUnavailable = false,
  ThemeData? theme,
  double textScale = 1,
}) => _reducedMotion(
  MaterialApp(
    theme: theme ?? AppTheme.light,
    home: Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: WeightProgressSummaryCard(
              rangeLabel: '30 days',
              analytics: WeightHistoryAnalytics.calculate(records),
              latestWeightKg: records.isEmpty ? null : records.last.weightKg,
              latestMeasuredOn: records.isEmpty
                  ? null
                  : records.last.measuredOn,
              latestOutsideRange: false,
              latestUnavailable: false,
              goal: goal,
              goalContextStatus: WeightGoalContextStatus.toward,
              goalContextLabel: 'On track',
              loading: false,
              goalUnavailable: false,
              error: null,
              goalBaselineKg: baselineKg,
              goalBaselineSource: baselineSource,
              goalBaselineUnavailable: baselineUnavailable,
              onRetry: () {},
              onOpenHistory: () {},
              onManageGoal: () {},
            ),
          ),
        ),
      ),
    ),
  ),
);

void main() {
  group('Inline Weight trajectory chart', () {
    testWidgets('0 measurements shows empty state without inline chart', (
      tester,
    ) async {
      await tester.pumpWidget(_weightCardHost(records: const []));
      await tester.pumpAndSettle();
      expect(find.text('No measurements in this period.'), findsOneWidget);
      expect(
        find.byKey(const Key('progress_weight_inline_chart')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      '1 measurement shows single marker guidance without trend line',
      (tester) async {
        await tester.pumpWidget(
          _weightCardHost(
            records: [_weight(1, DateTime.utc(2026, 6, 10), 78.4)],
            goal: _weightGoal(72.0),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('progress_weight_inline_chart')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('weight_chart_single_point')),
          findsNothing,
        );
        expect(find.byKey(const Key('weight_chart_guidance')), findsNothing);
        expect(
          find.byKey(const Key('weight_chart_selected_value')),
          findsOneWidget,
        );
        expect(
          tester
              .widget<Text>(
                find.byKey(const Key('weight_chart_selected_value')),
              )
              .data,
          contains('78.40 kg'),
        );
        expect(
          find.byKey(const Key('weight_chart_target_legend')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('weight_chart_baseline_legend')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'multiple measurements show target and baseline legends when present',
      (tester) async {
        await tester.pumpWidget(
          _weightCardHost(
            records: [
              _weight(1, DateTime.utc(2026, 6, 1), 80.0),
              _weight(2, DateTime.utc(2026, 6, 5), 79.1),
              _weight(3, DateTime.utc(2026, 6, 10), 78.2),
            ],
            goal: _weightGoal(75.0),
            baselineKg: 81.5,
            baselineSource: WeightGoalBaselineSource.profileCurrentWeight,
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('progress_weight_inline_chart')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('weight_chart_target_legend')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('weight_chart_baseline_legend')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('missing baseline omits baseline reference line legend', (
      tester,
    ) async {
      await tester.pumpWidget(
        _weightCardHost(
          records: [
            _weight(1, DateTime.utc(2026, 6, 1), 80.0),
            _weight(2, DateTime.utc(2026, 6, 10), 79.0),
          ],
          goal: _weightGoal(75.0),
          baselineKg: 82.0,
          baselineUnavailable: true,
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('weight_chart_baseline_legend')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('weight_chart_target_legend')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('Cardio sparse-data charts', () {
    testWidgets('1 recorded cardio session renders charts with sparse note', (
      tester,
    ) async {
      final today = DateTime.now();
      final repo = _FakeCardioRepository([
        CardioActivity(
          id: _cardioId,
          ownerUserId: _owner,
          activityType: CardioActivityType.running,
          activityAt: DateTime.utc(today.year, today.month, today.day, 7, 30),
          durationSeconds: 1800,
          distanceKm: 5.0,
          caloriesBurnedKcal: 360,
          createdAt: DateTime.utc(today.year, today.month, today.day, 8),
          updatedAt: DateTime.utc(today.year, today.month, today.day, 8),
        ),
      ]);

      await tester.pumpWidget(
        _reducedMotion(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(body: ProgressPage(cardioRepository: repo)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const Key('cardio_single_session_note')),
        400,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('progress_analytics_list')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('cardio_single_session_note')),
        findsOneWidget,
      );
      expect(find.text('1 recorded cardio day in this range.'), findsOneWidget);
      expect(find.byKey(const Key('cardio_activity_chart')), findsOneWidget);
      expect(find.byKey(const Key('cardio_duration_chart')), findsOneWidget);
      expect(find.byKey(const Key('cardio_distance_chart')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('0 cardio sessions shows empty state without trend charts', (
      tester,
    ) async {
      final repo = _FakeCardioRepository(const []);
      await tester.pumpWidget(
        _reducedMotion(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(body: ProgressPage(cardioRepository: repo)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Cardio progress'),
        400,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('progress_analytics_list')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('cardio_activity_chart')), findsNothing);
      expect(find.byKey(const Key('cardio_single_session_note')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'multiple sessions on 1 local date still show concise single-day note',
      (tester) async {
        final now = DateTime.now();
        final morning = DateTime(now.year, now.month, now.day, 8).toUtc();
        final evening = DateTime(now.year, now.month, now.day, 18).toUtc();
        final repo = _FakeCardioRepository([
          _cardioActivity(
            '123e4567-e89b-42d3-a456-426614174052',
            activityAt: evening,
            durationSeconds: 15,
          ),
          _cardioActivity(
            '123e4567-e89b-42d3-a456-426614174051',
            activityAt: morning,
            durationSeconds: 30,
            distanceKm: 0.04,
          ),
        ]);

        await tester.pumpWidget(
          _reducedMotion(
            MaterialApp(
              theme: AppTheme.light,
              home: Scaffold(body: ProgressPage(cardioRepository: repo)),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final scrollable = find
            .descendant(
              of: find.byKey(const Key('progress_analytics_list')),
              matching: find.byType(Scrollable),
            )
            .first;
        await tester.scrollUntilVisible(
          find.byKey(const Key('cardio_single_session_note')),
          400,
          scrollable: scrollable,
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('cardio_single_session_note')),
          findsOneWidget,
        );
        expect(
          find.text('1 recorded cardio day in this range.'),
          findsOneWidget,
        );

        final activityChart = find.byKey(const Key('cardio_activity_chart'));
        await tester.scrollUntilVisible(
          activityChart,
          400,
          scrollable: scrollable,
        );
        await tester.pumpAndSettle();
        final activityLabel = tester
            .widget<Semantics>(activityChart)
            .properties
            .label!;
        expect(activityLabel, contains(': 2 sessions'));
        expect(activityLabel, contains('no cardio recorded'));

        final durationChart = find.byKey(const Key('cardio_duration_chart'));
        await tester.scrollUntilVisible(
          durationChart,
          400,
          scrollable: scrollable,
        );
        await tester.pumpAndSettle();
        final durationLabel = tester
            .widget<Semantics>(durationChart)
            .properties
            .label!;
        expect(durationLabel, contains(': 45s'));
        expect(durationLabel, isNot(contains('0.0 min')));
        expect(durationLabel, isNot(contains('45s minutes')));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'duration and distance trend charts match summary formatting, preserve missing vs zero, and support tap readouts',
      (tester) async {
        final now = DateTime.now();
        final todayNoon = DateTime(now.year, now.month, now.day, 12);
        DateTime localDaysAgo(int days) => DateTime(
          todayNoon.year,
          todayNoon.month,
          todayNoon.day - days,
          12,
        ).toUtc();

        final repo = _FakeCardioRepository([
          // Day 0 (today): tiny nonzero duration (2s) and tiny nonzero distance (0.04 km).
          _cardioActivity(
            '123e4567-e89b-42d3-a456-426614174061',
            activityAt: localDaysAgo(0),
            durationSeconds: 2,
            distanceKm: 0.04,
          ),
          // Day -1: minute-level duration (1m 30s) and explicit 0 km.
          _cardioActivity(
            '123e4567-e89b-42d3-a456-426614174062',
            activityAt: localDaysAgo(1),
            durationSeconds: 90,
            distanceKm: 0,
          ),
          // Day -2: exact minutes (30m) and missing distance.
          _cardioActivity(
            '123e4567-e89b-42d3-a456-426614174063',
            activityAt: localDaysAgo(2),
            durationSeconds: 1800,
          ),
          // Day -3: hour-level duration (1h 5m 10s) and two-decimal distance (5.25 km).
          _cardioActivity(
            '123e4567-e89b-42d3-a456-426614174064',
            activityAt: localDaysAgo(3),
            durationSeconds: 3910,
            distanceKm: 5.25,
          ),
          // Day -4: 45s duration and trailing-zero two-decimal distance (1.20 km).
          _cardioActivity(
            '123e4567-e89b-42d3-a456-426614174065',
            activityAt: localDaysAgo(4),
            durationSeconds: 45,
            distanceKm: 1.2,
          ),
        ]);

        await tester.pumpWidget(
          _reducedMotion(
            MaterialApp(
              theme: AppTheme.light,
              home: Scaffold(body: ProgressPage(cardioRepository: repo)),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Switch to 7-day range so each daily bucket has wide tap targets.
        await tester.tap(find.byKey(const Key('analytics_range_sevenDays')));
        await tester.pumpAndSettle();

        final scrollable = find
            .descendant(
              of: find.byKey(const Key('progress_analytics_list')),
              matching: find.byType(Scrollable),
            )
            .first;

        final durationChart = find.byKey(const Key('cardio_duration_chart'));
        await tester.scrollUntilVisible(
          durationChart,
          400,
          scrollable: scrollable,
        );
        await tester.pumpAndSettle();

        // Multiple recorded dates must not show the single-day note.
        expect(
          find.byKey(const Key('cardio_single_session_note')),
          findsNothing,
        );

        final durationLabel = tester
            .widget<Semantics>(durationChart)
            .properties
            .label!;
        expect(durationLabel, contains(': 2s'));
        expect(durationLabel, contains(': 45s'));
        expect(durationLabel, contains(': 1m 30s'));
        expect(durationLabel, contains(': 30m'));
        expect(durationLabel, contains(': 1h 5m 10s'));
        expect(durationLabel, contains('no cardio recorded'));
        expect(durationLabel, isNot(contains('0.0 min')));
        expect(durationLabel, isNot(contains('0.0 minutes')));
        expect(durationLabel, isNot(contains('s minutes')));
        expect(durationLabel, isNot(contains('m minutes')));

        // Tap today's bucket (rightmost slot) to verify duration readout.
        await tester.ensureVisible(durationChart);
        await tester.pumpAndSettle();
        final durationRect = tester.getRect(durationChart);
        await tester.tapAt(
          Offset(durationRect.right - 20, durationRect.center.dy),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('· 2s'), findsOneWidget);
        expect(find.textContaining('0.0 min'), findsNothing);

        final distanceChart = find.byKey(const Key('cardio_distance_chart'));
        await tester.scrollUntilVisible(
          distanceChart,
          400,
          scrollable: scrollable,
        );
        await tester.pumpAndSettle();

        final distanceLabel = tester
            .widget<Semantics>(distanceChart)
            .properties
            .label!;
        expect(distanceLabel, contains(': 0.04 km'));
        expect(distanceLabel, contains(': 0 km'));
        expect(distanceLabel, contains(': 5.25 km'));
        expect(distanceLabel, contains(': 1.20 km'));
        expect(distanceLabel, contains('no distance recorded'));
        expect(distanceLabel, isNot(contains('0.0 km')));
        expect(distanceLabel, isNot(contains('km km')));

        // Tap today's bucket (rightmost slot) to verify distance readout.
        await tester.ensureVisible(distanceChart);
        await tester.pumpAndSettle();
        final distanceRect = tester.getRect(distanceChart);
        await tester.tapAt(
          Offset(distanceRect.right - 20, distanceRect.center.dy),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('· 0.04 km'), findsOneWidget);

        // Activity Trend remains integer session counts with missing-date labels.
        final activityChart = find.byKey(const Key('cardio_activity_chart'));
        await tester.scrollUntilVisible(
          activityChart,
          -400,
          scrollable: scrollable,
        );
        await tester.pumpAndSettle();
        final activityLabel = tester
            .widget<Semantics>(activityChart)
            .properties
            .label!;
        expect(activityLabel, contains(': 1 sessions'));
        expect(activityLabel, contains('no cardio recorded'));
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Weekly consistency scorecard responsive light/dark rendering', () {
    testWidgets(
      'renders cleanly at 320px/360px with 1.5x/2.0x text in light and dark themes',
      (tester) async {
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final start = DateTime.utc(2026, 6, 8);
        final summary = HomeDashboardWeeklySummary(
          from: start,
          through: start.add(const Duration(days: 6)),
          stepsGoal: 8000,
          hydrationGoalMl: 2000,
          days: [
            HomeDashboardWeeklyDay(
              date: start,
              completedStrengthWorkouts: 1,
              nutritionEntries: 2,
              consumedCaloriesKcal: 1950,
              steps: 9200,
              hydrationMl: 2200,
              weightMeasurements: 1,
              firstWeightKg: 75.2,
              latestWeightKg: 75.2,
              minimumWeightKg: 75.2,
              maximumWeightKg: 75.2,
            ),
            HomeDashboardWeeklyDay(
              date: start.add(const Duration(days: 1)),
              steps: 4100,
              hydrationMl: 1200,
            ),
            for (var i = 2; i < 7; i++)
              HomeDashboardWeeklyDay(date: start.add(Duration(days: i))),
          ],
        );

        for (final (size, theme, scale) in [
          (const Size(320, 820), AppTheme.light, 1.5),
          (const Size(320, 820), AppTheme.light, 2.0),
          (const Size(360, 820), AppTheme.dark, 1.5),
          (const Size(360, 820), AppTheme.dark, 2.0),
        ]) {
          await tester.binding.setSurfaceSize(size);
          await tester.pumpWidget(
            _reducedMotion(
              MaterialApp(
                theme: theme,
                home: Builder(
                  builder: (context) => MediaQuery(
                    data: MediaQuery.of(context)
                        .copyWith(textScaler: TextScaler.linear(scale)),
                    child: Scaffold(
                      body: SingleChildScrollView(
                        padding: const EdgeInsets.all(12),
                        child: WeeklyProgressSection(
                          analytics: WeeklyProgressAnalytics(
                            current: summary,
                            previous: null,
                            comparisonDayCount: 7,
                          ),
                          selectedDate: start,
                          currentWeekStart: start,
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
              ),
            ),
          );
          await tester.pumpAndSettle();
          final scorecard = find.byKey(
            const Key('weekly_consistency_scorecard'),
          );
          expect(scorecard, findsOneWidget);
          expect(
            find.descendant(
              of: scorecard,
              matching: find.text('Daily consistency'),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(of: scorecard, matching: find.text('Goal met')),
            findsOneWidget,
          );
          expect(
            find.descendant(of: scorecard, matching: find.text('Below goal')),
            findsOneWidget,
          );
          expect(
            find.descendant(of: scorecard, matching: find.text('Not recorded')),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        }
      },
    );
  });
}

class _FakeCardioRepository implements CardioActivityRepository {
  _FakeCardioRepository(this._activities);

  final List<CardioActivity> _activities;

  @override
  Future<CardioResult<CardioAnalytics>> analytics({
    DateTime? from,
    DateTime? through,
  }) async {
    final matching = _activities.where((a) {
      if (from != null && a.activityAt.isBefore(from.toUtc())) return false;
      if (through != null && !a.activityAt.isBefore(through.toUtc())) {
        return false;
      }
      return true;
    }).toList();
    final distanceRows = matching.where((a) => a.distanceKm != null).toList();
    final calorieRows = matching
        .where((a) => a.caloriesBurnedKcal != null)
        .toList();
    return CardioSuccess(
      CardioAnalytics(
        activityCount: matching.length,
        durationSeconds: matching.fold<int>(
          0,
          (sum, a) => sum + a.durationSeconds,
        ),
        distance: CardioMetricTotal(
          value: distanceRows.fold<double>(0, (sum, a) => sum + a.distanceKm!),
          recordedCount: distanceRows.length,
        ),
        calories: CardioMetricTotal(
          value: calorieRows.fold<int>(
            0,
            (sum, a) => sum + a.caloriesBurnedKcal!,
          ),
          recordedCount: calorieRows.length,
        ),
        byType: const [],
      ),
    );
  }

  @override
  Future<CardioResult<List<CardioActivity>>> list({
    CardioActivityType? activityType,
    DateTime? from,
    DateTime? through,
    CardioActivity? before,
    int limit = 20,
  }) async {
    final filtered = _activities.where((a) {
      if (activityType != null && a.activityType != activityType) return false;
      if (from != null && a.activityAt.isBefore(from.toUtc())) return false;
      if (through != null && !a.activityAt.isBefore(through.toUtc())) {
        return false;
      }
      return true;
    }).toList();
    return CardioSuccess(filtered.take(limit).toList());
  }

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
