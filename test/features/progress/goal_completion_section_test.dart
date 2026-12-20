import 'package:fittrack/features/progress/domain/goal_completion_analytics.dart';
import 'package:fittrack/features/progress/domain/progress_analytics_range.dart';
import 'package:fittrack/features/progress/presentation/progress_goal_completion_section.dart';
import 'package:fittrack/features/weight/domain/weight_goal.dart';
import 'package:fittrack/features/weight/domain/weight_record.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _owner = '123e4567-e89b-42d3-a456-426614174000';
final _audit = DateTime.utc(2026, 1, 1);

void main() {
  testWidgets(
    'daily targets show eligible-day rates and current-target caveat',
    (tester) async {
      final today = DateTime.now();
      final date = DateTime.utc(today.year, today.month, today.day);
      await tester.pumpWidget(
        _app(
          nutrition: _nutrition(
            targets: {
              DailyProgressGoalMetric.calories: 2000,
              DailyProgressGoalMetric.protein: 100,
              DailyProgressGoalMetric.carbohydrates: null,
              DailyProgressGoalMetric.fat: null,
            },
            days: {
              DailyProgressGoalMetric.calories: [
                DailyGoalObservation(date: date, actual: 2200),
                DailyGoalObservation(
                  date: date.subtract(const Duration(days: 2)),
                  actual: 0,
                ),
              ],
              DailyProgressGoalMetric.protein: [
                DailyGoalObservation(date: date, actual: 80),
              ],
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('current configured targets'), findsOneWidget);
      expect(
        find.textContaining('1 of 2 eligible recorded days'),
        findsOneWidget,
      );
      expect(find.textContaining('Latest recorded: 2200 kcal'), findsOneWidget);
      expect(find.text('Not configured'), findsWidgets);
      expect(
        find.byKey(const Key('goal_completion_calories_indicator')),
        findsOneWidget,
      );
    },
  );

  testWidgets('partial data retains known count and hides rates and streaks', (
    tester,
  ) async {
    final today = DateTime.now();
    await tester.pumpWidget(
      _app(
        steps: _source(
          title: 'Daily steps goal',
          partial: true,
          targets: {DailyProgressGoalMetric.steps: 8000},
          days: {
            DailyProgressGoalMetric.steps: [
              DailyGoalObservation(date: today, actual: 9000),
            ],
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining('At least 1 of 1 eligible recorded days'),
      findsOneWidget,
    );
    expect(
      find.textContaining('rate and streak are unavailable'),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('goal_completion_steps_indicator')),
      findsOneWidget,
    );
    expect(find.textContaining('Current streak:'), findsNothing);
  });

  testWidgets('unavailable and unset goals do not use completion colors', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        hydration: _source(
          title: 'Hydration goal',
          unavailable: true,
          targets: const {DailyProgressGoalMetric.hydration: null},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('History is unavailable'), findsOneWidget);
    expect(
      find.textContaining('goal is not configured'),
      findsAtLeastNWidgets(1),
    );
    expect(
      find.byKey(const Key('goal_completion_hydration_indicator')),
      findsNothing,
    );
  });

  testWidgets('weight goal reports configured direction and target progress', (
    tester,
  ) async {
    final today = DateTime.now();
    final date = DateTime.utc(today.year, today.month, today.day);
    final goal = WeightGoal(
      id: '123e4567-e89b-42d3-a456-426614174001',
      ownerUserId: _owner,
      targetWeightKg: 70,
      goalCreatedOn: date.subtract(const Duration(days: 7)),
      createdAt: _audit,
      updatedAt: _audit,
    );
    final tracking = WeightGoalTrackingAnalytics.calculate(
      goal: goal,
      records: [
        _weight(1, date.subtract(const Duration(days: 7)), 80),
        _weight(2, date, 75),
      ],
      now: date,
    );
    await tester.pumpWidget(
      _app(
        weight: WeightGoalSourceSnapshot(
          loading: false,
          historyUnavailable: false,
          goalUnavailable: false,
          goalConfigured: true,
          latestRecordedKg: tracking.latestRecordedKg,
          analytics: tracking,
          onRetry: () {},
          onManage: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Direction from recorded baseline: loss'), findsOneWidget);
    expect(find.textContaining('5.00 kg remaining'), findsOneWidget);
    expect(
      find.textContaining('Starting recorded weight: 80.00 kg'),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('goal_completion_weight_indicator')),
      findsOneWidget,
    );
  });

  testWidgets('section supports dark theme, narrow scrolling, and semantics', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 680));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_app(dark: true));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('progress_goal_completion')), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp('Calories daily goal')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('weight goal retry shows when only goalUnavailable is true', (
    tester,
  ) async {
    var retries = 0;
    await tester.pumpWidget(
      _app(
        weight: WeightGoalSourceSnapshot(
          loading: false,
          historyUnavailable: false,
          goalUnavailable: true,
          goalConfigured: false,
          latestRecordedKg: 75,
          analytics: WeightGoalTrackingAnalytics.calculate(
            goal: null,
            records: const [],
          ),
          onRetry: () => retries++,
          onManage: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    final retry = find.byKey(const Key('goal_completion_weight_retry'));
    expect(retry, findsOneWidget);
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(retries, 1);
  });

  testWidgets(
    'partial weight baseline hides verified completion and remaining distance',
    (tester) async {
      final today = DateTime.now();
      final date = DateTime.utc(today.year, today.month, today.day);
      final goal = WeightGoal(
        id: '123e4567-e89b-42d3-a456-426614174001',
        ownerUserId: _owner,
        targetWeightKg: 70,
        goalCreatedOn: date.subtract(const Duration(days: 30)),
        createdAt: _audit,
        updatedAt: _audit,
      );
      final tracking = WeightGoalTrackingAnalytics.calculate(
        goal: goal,
        records: [_weight(1, date, 70)],
        isPartial: true,
        now: date,
      );
      await tester.pumpWidget(
        _app(
          weight: WeightGoalSourceSnapshot(
            loading: false,
            historyUnavailable: false,
            goalUnavailable: false,
            goalConfigured: true,
            latestRecordedKg: tracking.latestRecordedKg,
            goalCreatedOn: goal.goalCreatedOn,
            analytics: tracking,
            onRetry: () {},
            onManage: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('goal_completion_weight_baseline_unavailable')),
        findsOneWidget,
      );
      expect(
        find.text('Target reached from recorded measurements.'),
        findsNothing,
      );
      expect(find.textContaining('0.00 kg remaining'), findsNothing);
      expect(find.text('Latest recorded weight: 70.00 kg'), findsOneWidget);
      expect(
        find.textContaining('independent of the 30 days range'),
        findsOneWidget,
      );
    },
  );

  testWidgets('daily bar distinguishes latest recorded day from range summary', (
    tester,
  ) async {
    final today = DateTime.now();
    final date = DateTime.utc(today.year, today.month, today.day);
    await tester.pumpWidget(
      _app(
        nutrition: _nutrition(
          targets: const {
            DailyProgressGoalMetric.calories: null,
            DailyProgressGoalMetric.protein: 100,
            DailyProgressGoalMetric.carbohydrates: null,
            DailyProgressGoalMetric.fat: null,
          },
          days: {
            DailyProgressGoalMetric.protein: [
              DailyGoalObservation(date: date, actual: 100),
              DailyGoalObservation(
                date: date.subtract(const Duration(days: 1)),
                actual: 20,
              ),
              DailyGoalObservation(
                date: date.subtract(const Duration(days: 2)),
                actual: 20,
              ),
              DailyGoalObservation(
                date: date.subtract(const Duration(days: 3)),
                actual: 20,
              ),
            ],
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    final barLabel = tester.widget<Text>(
      find.byKey(const Key('goal_completion_protein_bar_label')),
    );
    expect(barLabel.data, contains('Latest recorded day'));
    expect(barLabel.data, contains('100%'));
    expect(
      find.text(
        'Range summary (30 days): 1 of 4 eligible recorded days met the current target (25%).',
      ),
      findsOneWidget,
    );
    final indicator = tester.widget<LinearProgressIndicator>(
      find.byKey(const Key('goal_completion_protein_indicator')),
    );
    expect(indicator.value, 1.0);
    expect(indicator.semanticsLabel, 'Protein latest recorded day progress');
    expect(indicator.semanticsValue, '100%');
  });

  testWidgets(
    'calorie over-target clarifies threshold comparison without celebratory color',
    (tester) async {
      final today = DateTime.now();
      final date = DateTime.utc(today.year, today.month, today.day);
      await tester.pumpWidget(
        _app(
          nutrition: _nutrition(
            targets: const {
              DailyProgressGoalMetric.calories: 2000,
              DailyProgressGoalMetric.protein: null,
              DailyProgressGoalMetric.carbohydrates: null,
              DailyProgressGoalMetric.fat: null,
            },
            days: {
              DailyProgressGoalMetric.calories: [
                DailyGoalObservation(date: date, actual: 2500),
              ],
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      final barLabel = tester.widget<Text>(
        find.byKey(const Key('goal_completion_calories_bar_label')),
      );
      expect(barLabel.data, contains('125%'));
      expect(barLabel.data, contains('Above target'));
      expect(
        find.textContaining('were at or above the current target'),
        findsOneWidget,
      );
      expect(
        find.text(
          'Threshold comparison only: exceeding this target does not confirm an upper limit.',
        ),
        findsOneWidget,
      );
      final indicator = tester.widget<LinearProgressIndicator>(
        find.byKey(const Key('goal_completion_calories_indicator')),
      );
      expect(indicator.color, isNull);
    },
  );

  testWidgets(
    'weight movement wording handles positive, negative, and zero progress',
    (tester) async {
      final today = DateTime.now();
      final date = DateTime.utc(today.year, today.month, today.day);
      final goal = WeightGoal(
        id: '123e4567-e89b-42d3-a456-426614174001',
        ownerUserId: _owner,
        targetWeightKg: 70,
        goalCreatedOn: date.subtract(const Duration(days: 7)),
        createdAt: _audit,
        updatedAt: _audit,
      );
      Future<void> pumpMovement(double latestKg) async {
        final tracking = WeightGoalTrackingAnalytics.calculate(
          goal: goal,
          records: [
            _weight(1, date.subtract(const Duration(days: 7)), 80),
            _weight(2, date, latestKg),
          ],
          now: date,
        );
        await tester.pumpWidget(
          _app(
            weight: WeightGoalSourceSnapshot(
              loading: false,
              historyUnavailable: false,
              goalUnavailable: false,
              goalConfigured: true,
              latestRecordedKg: tracking.latestRecordedKg,
              goalCreatedOn: goal.goalCreatedOn,
              analytics: tracking,
              onRetry: () {},
              onManage: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await pumpMovement(75);
      expect(find.text('Moved toward target: +5.00 kg'), findsOneWidget);
      expect(find.textContaining('Change toward target'), findsNothing);

      await pumpMovement(82);
      expect(find.text('Moved away from target: -2.00 kg'), findsOneWidget);
      expect(find.textContaining('Change toward target: -'), findsNothing);

      await pumpMovement(80);
      expect(
        find.text(
          'No measurable change from starting recorded weight (0.00 kg).',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets('null onRetry hides retry actions for unavailable sources', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        hydration: _source(
          title: 'Hydration goal',
          unavailable: true,
          includeRetry: false,
          targets: const {DailyProgressGoalMetric.hydration: null},
        ),
        weight: WeightGoalSourceSnapshot(
          loading: false,
          historyUnavailable: true,
          goalUnavailable: true,
          goalConfigured: false,
          latestRecordedKg: null,
          analytics: WeightGoalTrackingAnalytics.calculate(
            goal: null,
            records: const [],
          ),
          onRetry: null,
          onManage: null,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Retry'), findsNothing);
    expect(find.byKey(const Key('goal_completion_weight_retry')), findsNothing);
  });
}

Widget _app({
  DailyGoalSourceSnapshot? nutrition,
  DailyGoalSourceSnapshot? hydration,
  DailyGoalSourceSnapshot? steps,
  WeightGoalSourceSnapshot? weight,
  bool dark = false,
}) => MaterialApp(
  theme: ThemeData(colorSchemeSeed: Colors.teal, useMaterial3: true),
  darkTheme: ThemeData(
    colorSchemeSeed: Colors.teal,
    brightness: Brightness.dark,
    useMaterial3: true,
  ),
  themeMode: dark ? ThemeMode.dark : ThemeMode.light,
  home: Scaffold(
    body: SingleChildScrollView(
      child: ProgressGoalCompletionSection(
        range: ProgressAnalyticsRange.thirtyDays,
        nutrition:
            nutrition ??
            _source(
              title: 'Nutrition goals',
              targets: const {
                DailyProgressGoalMetric.calories: null,
                DailyProgressGoalMetric.protein: null,
                DailyProgressGoalMetric.carbohydrates: null,
                DailyProgressGoalMetric.fat: null,
              },
            ),
        hydration:
            hydration ??
            _source(
              title: 'Hydration goal',
              targets: const {DailyProgressGoalMetric.hydration: null},
            ),
        steps:
            steps ??
            _source(
              title: 'Daily steps goal',
              targets: const {DailyProgressGoalMetric.steps: null},
            ),
        weight:
            weight ??
            WeightGoalSourceSnapshot(
              loading: false,
              historyUnavailable: false,
              goalUnavailable: false,
              goalConfigured: false,
              latestRecordedKg: null,
              analytics: WeightGoalTrackingAnalytics.calculate(
                goal: null,
                records: const [],
              ),
              onRetry: () {},
              onManage: () {},
            ),
      ),
    ),
  ),
);

DailyGoalSourceSnapshot _nutrition({
  required Map<DailyProgressGoalMetric, double?> targets,
  required Map<DailyProgressGoalMetric, Iterable<DailyGoalObservation>> days,
}) => _source(title: 'Nutrition goals', targets: targets, days: days);

DailyGoalSourceSnapshot _source({
  required String title,
  String manageLabel = 'Manage goals',
  Map<DailyProgressGoalMetric, double?> targets = const {},
  Map<DailyProgressGoalMetric, Iterable<DailyGoalObservation>> days = const {},
  bool partial = false,
  bool unavailable = false,
  bool includeRetry = true,
}) => DailyGoalSourceSnapshot(
  title: title,
  manageLabel: manageLabel,
  loading: false,
  unavailable: unavailable,
  targetUnavailable: false,
  partial: partial,
  targets: targets,
  days: days,
  onRetry: includeRetry ? () {} : null,
  onManage: () {},
);

WeightRecord _weight(int id, DateTime date, double kg) => WeightRecord(
  id: '123e4567-e89b-42d3-a456-${id.toString().padLeft(12, '0')}',
  ownerUserId: _owner,
  weightKg: kg,
  measuredOn: date,
  createdAt: _audit,
  updatedAt: _audit,
);
