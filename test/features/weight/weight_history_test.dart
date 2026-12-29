  import 'package:fittrack/core/constants/app_spacing.dart';
  import 'package:fittrack/core/motion/fit_track_motion.dart';
  import 'package:fittrack/features/progress/presentation/progress_page.dart';
  import 'package:fittrack/core/theme/app_semantic_colors.dart';
  import 'package:fittrack/core/theme/app_theme.dart';
  import 'package:fittrack/features/profile/domain/fitness_profile.dart';
  import 'package:fittrack/features/profile/domain/personal_profile.dart';
  import 'package:fittrack/features/profile/domain/profile_values.dart';
  import 'package:fittrack/features/profile/presentation/profile_repository_scope.dart';
  import 'package:fittrack/features/weight/domain/weight_goal.dart';
  import 'package:fittrack/features/weight/domain/weight_goal_baseline.dart';
  import 'package:fittrack/features/weight/domain/weight_history_analytics.dart';
  import 'package:fittrack/features/weight/domain/weight_record.dart';
  import 'package:fittrack/features/weight/domain/weight_repository.dart';
  import 'package:fittrack/features/weight/presentation/weight_history_page.dart';
  import 'package:fittrack/features/weight/presentation/weight_management_page.dart';
  import 'package:fittrack/features/weight/presentation/weight_progress_chart.dart';
  import 'package:fittrack/features/weight/presentation/weight_progress_summary_card.dart';
  import 'package:fittrack/features/weight/presentation/weight_repository_scope.dart';
  import 'package:flutter/material.dart';
  import 'package:flutter_test/flutter_test.dart';

  import '../../fakes/fake_profile_repositories.dart';

  const _owner = '123e4567-e89b-42d3-a456-426614174000';
  final _localClock = DateTime.now();
  final _today = DateTime.utc(
    _localClock.year,
    _localClock.month,
    _localClock.day,
  );
  final _audit = DateTime.utc(2026, 1, 1);

  WeightRecord _record(int index, double kg, {DateTime? date}) => WeightRecord(
    id: '123e4567-e89b-42d3-a456-${(100000000000 + index).toString()}',
    ownerUserId: _owner,
    weightKg: kg,
    measuredOn: date ?? _today.subtract(Duration(days: index)),
    createdAt: _audit,
    updatedAt: _audit,
  );

  WeightGoal _goal(double kg, {DateTime? date}) => WeightGoal(
    id: '123e4567-e89b-42d3-a456-426614174222',
    ownerUserId: _owner,
    targetWeightKg: kg,
    goalCreatedOn: date ?? _today,
    createdAt: _audit,
    updatedAt: _audit,
  );

  void main() {
    group('weight history analytics', () {
      test('orders chronologically and calculates change and distribution', () {
        final summary = WeightHistoryAnalytics.calculate([
          _record(0, 75),
          _record(2, 80),
          _record(1, 70),
        ]);
        expect(summary.recordsChronological.map((r) => r.weightKg), [80, 70, 75]);
        expect(summary.startingWeightKg, 80);
        expect(summary.latestWeightKg, 75);
        expect(summary.changeKg, -5);
        expect(summary.changePercent, -6.25);
        expect(summary.highestWeightKg, 80);
        expect(summary.lowestWeightKg, 70);
        expect(summary.averageWeightKg, 75);
        expect(summary.measurementCount, 3);
      });

      test(
        'bounded loader crosses cursor pages and deduplicates record ids',
        () async {
          final repo = _FakeWeightRecords([
            _record(0, 72),
            _record(1, 71),
            _record(1, 71),
            _record(2, 70),
            _record(3, 69),
          ]);
          final result = await loadWeightHistoryAnalytics(
            repository: repo,
            range: WeightHistoryRange.allHistory,
            pageSize: 2,
            now: _today,
          );
          expect(result, isA<WeightSuccess<WeightHistoryAnalytics>>());
          final summary = (result as WeightSuccess<WeightHistoryAnalytics>).value;
          expect(repo.calls, 3);
          expect(repo.requests.first.beforeDate, isNull);
          expect(repo.requests[1].beforeDate, repo.values[1].measuredOn);
          expect(summary.measurementCount, 4);
          expect(summary.recordsChronological.map((r) => r.weightKg), [
            69,
            70,
            71,
            72,
          ]);
          expect(summary.isPartial, isFalse);
        },
      );

      test('marks analytics partial at the page safety limit', () async {
        final repo = _FakeWeightRecords(
          List.generate(5, (i) => _record(i, 70.0 + i)),
        );
        final result = await loadWeightHistoryAnalytics(
          repository: repo,
          range: WeightHistoryRange.allHistory,
          pageSize: 2,
          maxPages: 1,
          now: _today,
        );
        final summary = (result as WeightSuccess<WeightHistoryAnalytics>).value;
        expect(repo.calls, 1);
        expect(summary.measurementCount, 2);
        expect(summary.isPartial, isTrue);
      });

      test('retains known weight history when a later page fails', () async {
        final repo = _FakeWeightRecords([
          _record(0, 75),
          _record(1, 74),
          _record(2, 73),
        ])..failOnCall = 2;
        final result = await loadWeightHistoryAnalytics(
          repository: repo,
          range: WeightHistoryRange.allHistory,
          pageSize: 1,
          now: _today,
        );
        expect(result, isA<WeightSuccess<WeightHistoryAnalytics>>());
        final summary = (result as WeightSuccess<WeightHistoryAnalytics>).value;
        expect(summary.recordsChronological.map((record) => record.weightKg), [
          75,
        ]);
        expect(summary.isPartial, isTrue);
      });

      test(
        'target progress works in both directions and marks an exact target',
        () {
          final loss = WeightHistoryAnalytics.calculate([
            _record(0, 75),
            _record(1, 80),
          ]);
          expect(
            WeightGoalProgress.calculate(
              goal: _goal(70),
              analytics: loss,
              latestWeightKg: 75,
            )!.fraction,
            0.5,
          );
          final gain = WeightGoalProgress.calculate(
            goal: _goal(90),
            analytics: loss,
            latestWeightKg: 85,
          )!;
          expect(gain.fraction, 0.5);
          final complete = WeightGoalProgress.calculate(
            goal: _goal(75),
            analytics: loss,
            latestWeightKg: 75,
          )!;
          expect(complete.isComplete, isTrue);
          expect(complete.fraction, 1.0);
          final lossTargetCrossed = WeightGoalProgress.calculate(
            goal: _goal(70),
            analytics: loss,
            latestWeightKg: 69,
          )!;
          expect(lossTargetCrossed.isComplete, isTrue);
          expect(lossTargetCrossed.fraction, 1.0);
          final gainTargetCrossed = WeightGoalProgress.calculate(
            goal: _goal(90),
            analytics: loss,
            latestWeightKg: 91,
          )!;
          expect(gainTargetCrossed.isComplete, isTrue);
          expect(gainTargetCrossed.fraction, 1.0);
          expect(
            WeightGoalProgress.calculate(
              goal: null,
              analytics: loss,
              latestWeightKg: 75,
            ),
            isNull,
          );
        },
      );

      test('zero denominator, single-record guard, and decoupled baseline stay safe', () {
        final single = WeightHistoryAnalytics.calculate([_record(0, 75)]);
        expect(single.changeKg, isNull);
        expect(single.changePercent, isNull);
        // A single period measurement must not self-compare to invent 0% progress,
        // while still exposing the valid latest-vs-target difference.
        final singleNoBaseline = WeightGoalProgress.calculate(
          goal: _goal(80),
          analytics: single,
          latestWeightKg: 75,
        )!;
        expect(singleNoBaseline.startingWeightKg, isNull);
        expect(singleNoBaseline.differenceKg, -5);
        expect(singleNoBaseline.fraction, isNull);
        expect(singleNoBaseline.isComplete, isFalse);

        final singleInsufficient = WeightGoalProgress.calculate(
          goal: _goal(80),
          analytics: single,
          latestWeightKg: 75,
          insufficientMeasurements: true,
          baselineWeightKg: 75,
        )!;
        expect(singleInsufficient.startingWeightKg, 75);
        expect(singleInsufficient.differenceKg, -5);
        expect(singleInsufficient.fraction, isNull);
        expect(singleInsufficient.isComplete, isFalse);

        // With a distinct external baseline (e.g. profile weight 96.7), a single
        // weight record (90) computes true goal progress (~40.1%) toward 80.
        final fromProfile = WeightGoalProgress.calculate(
          goal: _goal(80),
          analytics: single,
          latestWeightKg: 90,
          baselineWeightKg: 96.7,
        )!;
        expect(fromProfile.startingWeightKg, 96.7);
        expect(fromProfile.fraction, closeTo(6.7 / 16.7, 1e-9));

        // Two equal measurements permit verified 0 movement; start == target is complete.
        final samePair = WeightHistoryAnalytics.calculate([
          _record(0, 75),
          _record(2, 75),
        ]);
        final noMovement = WeightGoalProgress.calculate(
          goal: _goal(80),
          analytics: samePair,
          latestWeightKg: 75,
        )!;
        expect(noMovement.fraction, 0);
        final zeroSpan = WeightGoalProgress.calculate(
          goal: _goal(75),
          analytics: samePair,
          latestWeightKg: 75,
        )!;
        expect(zeroSpan.isComplete, isTrue);
        expect(zeroSpan.fraction, 1.0);

        final empty = WeightHistoryAnalytics.calculate(const []);
        expect(empty.changeKg, isNull);
        expect(empty.changePercent, isNull);
        expect(empty.averageWeightKg, isNull);
        expect(
          WeightGoalProgress.calculate(
            goal: _goal(80),
            analytics: empty,
            latestWeightKg: null,
          ),
          isNull,
        );
      });
    });

    group('Weight history screen', () {
      testWidgets('loads newest first across bounded pages with change values', (
        tester,
      ) async {
        final repo = _FakeWeightRecords(
          List.generate(33, (i) => _record(i, 80 - i / 10)),
        );
        await _pumpHistory(
          tester,
          repo,
          initialRange: WeightHistoryRange.allHistory,
        );
        expect(repo.calls, 2);
        expect(find.text('Weight History'), findsOneWidget);
        expect(find.text('7 days'), findsOneWidget);
        expect(find.text('30 days'), findsOneWidget);
        expect(find.text('90 days'), findsOneWidget);
        expect(find.text('All history'), findsOneWidget);
        expect(repo.requests[0].limit, weightHistoryPageSize);
        expect(
          repo.requests[1].beforeDate,
          repo.values[weightHistoryPageSize - 1].measuredOn,
        );
        await tester.scrollUntilVisible(
          find.byKey(
            const Key(
              'weight_history_record_123e4567-e89b-42d3-a456-100000000000',
            ),
          ),
          400,
          scrollable: _scrollableFor(const Key('weight_history_scroll')),
        );
        expect(find.text('80 kg'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(
              const Key(
                'weight_history_record_123e4567-e89b-42d3-a456-100000000000',
              ),
            ),
            matching: find.textContaining(
              'kg change vs previous saved measurement',
            ),
          ),
          findsOneWidget,
        );
        await tester.scrollUntilVisible(
          find.byKey(const Key('weight_history_show_more')),
          400,
          scrollable: _scrollableFor(const Key('weight_history_scroll')),
        );
        await tester.tap(find.byKey(const Key('weight_history_show_more')));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.byKey(
            const Key(
              'weight_history_record_123e4567-e89b-42d3-a456-100000000032',
            ),
          ),
          400,
          scrollable: _scrollableFor(const Key('weight_history_scroll')),
        );
        expect(find.text('76.8 kg'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('filters reset the cursor and exclude dates outside range', (
        tester,
      ) async {
        final repo = _FakeWeightRecords([_record(0, 75), _record(10, 70)]);
        await _pumpHistory(tester, repo);
        await tester.tap(find.byKey(const Key('weight_history_range_sevenDays')));
        await tester.pumpAndSettle();
        expect(repo.requests.last.beforeDate, isNull);
        expect(repo.requests.last.from, _today.subtract(const Duration(days: 6)));
        expect(
          find.byWidgetPredicate(
            (widget) =>
                widget is ChoiceChip &&
                widget.selected &&
                widget.label is Text &&
                (widget.label as Text).data == '7 days',
          ),
          findsOneWidget,
        );
        await tester.scrollUntilVisible(
          find.byKey(
            const Key(
              'weight_history_record_123e4567-e89b-42d3-a456-100000000000',
            ),
          ),
          400,
          scrollable: _scrollableFor(const Key('weight_history_scroll')),
        );
        expect(find.text('75 kg'), findsOneWidget);
        expect(find.text('70 kg'), findsNothing);
      });

      testWidgets(
        'pagination failure retains records and retry continues cursor',
        (tester) async {
          final repo = _FakeWeightRecords(
            List.generate(35, (i) => _record(i, 80 - i / 10)),
          )..failOnCall = 2;
          await _pumpHistory(
            tester,
            repo,
            initialRange: WeightHistoryRange.allHistory,
          );
          await tester.scrollUntilVisible(
            find.byKey(const Key('weight_page_error')),
            400,
            scrollable: _scrollableFor(const Key('weight_history_scroll')),
          );
          expect(find.byKey(const Key('weight_page_error')), findsOneWidget);
          expect(
            find.ancestor(
              of: find.byKey(const Key('weight_page_error')),
              matching: find.byWidgetPredicate(
                (w) => w is Semantics && w.properties.liveRegion == true,
              ),
            ),
            findsOneWidget,
          );
          final savedCursor = repo.requests[1].beforeDate;
          repo.failOnCall = null;
          await tester.tap(find.text('Retry loading history'));
          await tester.pumpAndSettle();
          expect(repo.requests.last.beforeDate, savedCursor);
          expect(find.byKey(const Key('weight_page_error')), findsNothing);
          expect(repo.calls, 3);
          expect(repo.values, hasLength(35));
        },
      );

      testWidgets(
        'history edit and delete refresh rows with optimistic versions',
        (tester) async {
          final repo = _FakeWeightRecords([_record(0, 75), _record(1, 74)]);
          await _pumpHistory(
            tester,
            repo,
            initialRange: WeightHistoryRange.allHistory,
          );
          const id = '123e4567-e89b-42d3-a456-100000000000';
          await tester.scrollUntilVisible(
            find.byKey(const Key('weight_history_record_$id')),
            400,
            scrollable: _scrollableFor(const Key('weight_history_scroll')),
          );
          await tester.ensureVisible(
            find.byKey(const Key('weight_history_record_$id')),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('weight_history_record_$id')));
          await tester.pumpAndSettle();
          await tester.ensureVisible(
            find.byKey(const Key('weight_history_edit_$id')),
          );
          await tester.tap(find.byKey(const Key('weight_history_edit_$id')));
          await tester.pumpAndSettle();
          await tester.enterText(
            find.byKey(const Key('weight_record_value')),
            '73',
          );
          await tester.tap(find.byKey(const Key('weight_record_save')));
          await tester.pumpAndSettle();
          expect(repo.lastExpectedUpdate, _audit);
          expect(repo.values.first.weightKg, 73);

          await tester.scrollUntilVisible(
            find.byKey(const Key('weight_history_record_$id')),
            400,
            scrollable: _scrollableFor(const Key('weight_history_scroll')),
          );
          await tester.ensureVisible(
            find.byKey(const Key('weight_history_record_$id')),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('weight_history_record_$id')));
          await tester.pumpAndSettle();
          await tester.ensureVisible(
            find.byKey(const Key('weight_history_delete_$id')),
          );
          await tester.tap(find.byKey(const Key('weight_history_delete_$id')));
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('history_confirm_delete_$id')));
          await tester.pumpAndSettle();
          expect(repo.lastDeleteExpected, _audit.add(const Duration(seconds: 1)));
          expect(repo.values, hasLength(1));
        },
      );

      testWidgets('historical BMI does not classify a user under 18', (
        tester,
      ) async {
        final repo = _FakeWeightRecords([_record(0, 75)]);
        final profiles = FakeProfileRepositories(
          existingProfile: PersonalProfile(
            userId: _owner,
            fullName: 'Test User',
            preferredMeasurementUnit: MeasurementSystem.metric,
            heightCm: 180,
            dateOfBirth: DateTime(_today.year - 15, _today.month, _today.day),
          ),
        );
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              home: ProfileRepositoryScope(
                repositories: profiles.bundle,
                child: WeightHistoryPage(
                  repositories: repo.bundle,
                  initialRange: WeightHistoryRange.allHistory,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        const id = '123e4567-e89b-42d3-a456-100000000000';
        await tester.scrollUntilVisible(
          find.byKey(const Key('weight_history_record_$id')),
          300,
          scrollable: _scrollableFor(const Key('weight_history_scroll')),
        );
        await tester.ensureVisible(
          find.byKey(const Key('weight_history_record_$id')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('weight_history_record_$id')));
        await tester.pumpAndSettle();
        expect(find.text('Estimated BMI: 23.1'), findsOneWidget);
        expect(
          find.text('Adult BMI categories are not shown for people under 18.'),
          findsOneWidget,
        );
        expect(find.text('Healthy weight'), findsNothing);
      });

      testWidgets('single point and no-record chart states are informative', (
        tester,
      ) async {
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              home: Scaffold(
                body: WeightProgressChart(records: [_record(0, 70)]),
              ),
            ),
          ),
        );
        expect(find.byKey(const Key('weight_chart_plot')), findsOneWidget);
        expect(
          find.byKey(const Key('weight_chart_selected_value')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('weight_chart_single_point')), findsNothing);
        expect(find.byKey(const Key('weight_chart_guidance')), findsNothing);
        expect(find.textContaining('70.00 kg'), findsOneWidget);
        await tester.pumpWidget(
          _reducedMotionApp(
            const MaterialApp(
              home: Scaffold(body: WeightProgressChart(records: [])),
            ),
          ),
        );
        expect(find.text('No measurements in this period.'), findsOneWidget);
      });

      testWidgets(
        'chart supports point selection, dark theme, and narrow width',
        (tester) async {
          tester.view.physicalSize = const Size(320, 640);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          await tester.pumpWidget(
            _reducedMotionApp(
              MaterialApp(
                theme: ThemeData(
                  brightness: Brightness.dark,
                  colorSchemeSeed: Colors.teal,
                ),
                home: MediaQuery(
                  data: MediaQueryData(textScaler: TextScaler.linear(1.5)),
                  child: Scaffold(
                    body: WeightProgressChart(
                      records: [_record(10, 82), _record(0, 75)],
                    ),
                  ),
                ),
              ),
            ),
          );
          expect(find.textContaining('75.00 kg'), findsOneWidget);
          await tester.tapAt(const Offset(55, 100));
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('weight_chart_selected_value')),
            findsOneWidget,
          );
          expect(
            tester
                .getSemantics(find.byKey(const Key('weight_chart_semantics')))
                .label,
            allOf(contains('kilograms'), contains('focused scale')),
          );
          expect(find.byKey(const Key('weight_chart_guidance')), findsNothing);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets('Weight Management links to history and back', (tester) async {
        final repo = _FakeWeightRecords([_record(0, 75)]);
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              home: WeightRepositoryScope(
                repositories: repo.bundle,
                child: const WeightManagementPage(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.drag(
          find.byKey(const Key('weight_management_scroll')),
          const Offset(0, -900),
        );
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.byKey(const Key('weight_open_full_history')),
          400,
          scrollable: _scrollableFor(const Key('weight_management_scroll')),
        );
        await tester.tap(find.byKey(const Key('weight_open_full_history')));
        await tester.pumpAndSettle();
        expect(find.text('Weight History'), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.text('Weight Management'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets(
        'Progress shows goal and period summary, opens history, and filters',
        (tester) async {
          final goalDate = _today.subtract(const Duration(days: 2));
          final repo = _FakeWeightRecords([_record(0, 75), _record(2, 80)])
            ..goal = _goal(70, date: goalDate);
          await tester.pumpWidget(
            _reducedMotionApp(
              MaterialApp(
                theme: AppTheme.light,
                home: WeightRepositoryScope(
                  repositories: repo.bundle,
                  child: const Scaffold(body: ProgressPage()),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('Weight progress'), findsOneWidget);
          expect(find.textContaining('Chosen target: 70.00 kg'), findsOneWidget);
          expect(
            find.textContaining('moving toward your weight-loss target'),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('progress_weight_latest_date')),
            findsOneWidget,
          );
          final goalContext = tester.widget<Container>(
            find.byKey(const Key('progress_weight_goal_context')),
          );
          expect(
            (goalContext.decoration! as BoxDecoration).color,
            AppSemanticColors.light.successContainer,
          );
          expect(
            find.byKey(const Key('progress_weight_goal_indicator')),
            findsOneWidget,
          );
          expect(find.byKey(const Key('progress_weight_change')), findsOneWidget);
          final requestCountBeforeRangeChange = repo.requests.length;
          await tester.tap(find.byKey(const Key('analytics_range_sevenDays')));
          await tester.pumpAndSettle();
          expect(
            repo.requests
                .skip(requestCountBeforeRangeChange)
                .any(
                  (request) =>
                      request.from == _today.subtract(const Duration(days: 6)),
                ),
            isTrue,
          );
          await tester.scrollUntilVisible(
            find.byKey(const Key('progress_open_weight_history')),
            400,
            scrollable: _scrollableFor(const Key('progress_analytics_list')),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('progress_open_weight_history')));
          await tester.pumpAndSettle();
          expect(find.text('Weight History'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets('Progress distinguishes an unset weight goal', (tester) async {
        final repo = _FakeWeightRecords([]);
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              home: WeightRepositoryScope(
                repositories: repo.bundle,
                child: const Scaffold(body: ProgressPage()),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Weight target: Not set'), findsOneWidget);
        expect(find.text('Set a weight target'), findsOneWidget);
        expect(find.text('No measurements in this period.'), findsOneWidget);
      });

      testWidgets('Progress identifies a latest measurement outside the range', (
        tester,
      ) async {
        final older = _today.subtract(const Duration(days: 60));
        final repo = _FakeWeightRecords([_record(61, 76, date: older)]);
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              home: WeightRepositoryScope(
                repositories: repo.bundle,
                child: const Scaffold(body: ProgressPage()),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byType(WeightProgressSummaryCard),
            matching: find.textContaining('76.00 kg'),
          ),
          findsOneWidget,
        );
        expect(find.byKey(const Key('progress_weight_latest')), findsOneWidget);
        expect(
          find.byKey(const Key('progress_weight_latest_outside_range')),
          findsOneWidget,
        );
        expect(find.text('No measurements in this period.'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('Progress keeps goal movement neutral without a target', (
        tester,
      ) async {
        final repo = _FakeWeightRecords([_record(0, 75), _record(2, 80)]);
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              home: WeightRepositoryScope(
                repositories: repo.bundle,
                child: const Scaffold(body: ProgressPage()),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.textContaining('shown neutrally because no target is set'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      });

      testWidgets('Progress treats unchanged weight as neutral for a goal', (
        tester,
      ) async {
        final goalDate = _today.subtract(const Duration(days: 3));
        final repo = _FakeWeightRecords([
          _record(0, 80, date: _today),
          _record(3, 80, date: goalDate),
        ])..goal = _goal(90, date: goalDate);
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              home: WeightRepositoryScope(
                repositories: repo.bundle,
                child: const Scaffold(body: ProgressPage()),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.textContaining(
            'No measurable movement toward the configured target',
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      });

      testWidgets('Progress identifies movement toward a weight-gain target', (
        tester,
      ) async {
        final goalDate = _today.subtract(const Duration(days: 3));
        final repo = _FakeWeightRecords([
          _record(0, 85, date: _today),
          _record(3, 80, date: goalDate),
        ])..goal = _goal(90, date: goalDate);
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              home: WeightRepositoryScope(
                repositories: repo.bundle,
                child: const Scaffold(body: ProgressPage()),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.textContaining('moving toward your weight-gain target'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      });

      testWidgets('Progress distinguishes an unavailable goal from unset', (
        tester,
      ) async {
        final repo = _FakeWeightRecords([_record(0, 75)])
          ..goalFailure = WeightFailureKind.unavailable;
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              home: WeightRepositoryScope(
                repositories: repo.bundle,
                child: const Scaffold(body: ProgressPage()),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('progress_weight_goal_unavailable')),
          findsOneWidget,
        );
        expect(find.text('Weight target: Not set'), findsNothing);
        repo.goalFailure = null;
        await tester.scrollUntilVisible(
          find.text('Retry goal'),
          200,
          scrollable: _scrollableFor(const Key('progress_analytics_list')),
        );
        await tester.ensureVisible(find.text('Retry goal'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Retry goal'));
        await tester.pumpAndSettle();
        expect(find.text('Weight target: Not set'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('Progress reports movement away from a weight-gain target', (
        tester,
      ) async {
        final goalDate = _today.subtract(const Duration(days: 3));
        for (final (theme, expectedColor) in [
          (AppTheme.light, AppSemanticColors.light.warningContainer),
          (AppTheme.dark, AppSemanticColors.dark.warningContainer),
        ]) {
          final repo = _FakeWeightRecords([
            _record(0, 75, date: _today),
            _record(3, 80, date: goalDate),
          ])..goal = _goal(90, date: goalDate);
          await tester.pumpWidget(
            _reducedMotionApp(
              MaterialApp(
                theme: theme,
                home: WeightRepositoryScope(
                  repositories: repo.bundle,
                  child: const Scaffold(body: ProgressPage()),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(
            find.textContaining('moving away from your configured target'),
            findsOneWidget,
          );
          final goalContext = tester.widget<Container>(
            find.byKey(const Key('progress_weight_goal_context')),
          );
          expect((goalContext.decoration! as BoxDecoration).color, expectedColor);
          expect(tester.takeException(), isNull);
        }
      });

      testWidgets('Progress weight layout fits narrow enlarged-text screens', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(320, 760);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final goalDate = _today.subtract(const Duration(days: 3));
        final repo = _FakeWeightRecords([
          _record(0, 75, date: _today),
          _record(3, 80, date: goalDate),
        ])..goal = _goal(90, date: goalDate);
        await tester.pumpWidget(
          _reducedMotionApp(
            MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(1.5)),
              child: MaterialApp(
                theme: AppTheme.dark,
                home: WeightRepositoryScope(
                  repositories: repo.bundle,
                  child: const Scaffold(body: ProgressPage()),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.byKey(const Key('progress_weight_snapshot')),
          220,
          scrollable: _scrollableFor(const Key('progress_analytics_list')),
        );
        expect(find.byKey(const Key('progress_weight_snapshot')), findsOneWidget);
        expect(
          find.byKey(const Key('progress_weight_goal_context')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(
          _reducedMotionApp(
            MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(1.5)),
              child: MaterialApp(
                theme: AppTheme.light,
                home: WeightHistoryPage(
                  repositories: repo.bundle,
                  initialRange: WeightHistoryRange.allHistory,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('History range'), findsOneWidget);
        expect(find.byKey(const Key('weight_history_scroll')), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets(
        'WeightProgressSummaryCard aligns period metrics responsively at 320 px and 1.5x/2x text',
        (tester) async {
          tester.view.physicalSize = const Size(320, 900);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final analytics = WeightHistoryAnalytics.calculate([
            _record(0, 75, date: _today),
            _record(5, 80, date: _today.subtract(const Duration(days: 5))),
          ]);
          for (final (theme, scale) in [
            (AppTheme.light, 1.5),
            (AppTheme.dark, 2.0),
          ]) {
            await tester.pumpWidget(
              _reducedMotionApp(
                MaterialApp(
                  theme: theme,
                  home: Builder(
                    builder: (context) => MediaQuery(
                      data: MediaQuery.of(context)
                          .copyWith(textScaler: TextScaler.linear(scale)),
                      child: Scaffold(
                        body: SingleChildScrollView(
                          child: WeightProgressSummaryCard(
                            rangeLabel: '30 days',
                            analytics: analytics,
                            latestWeightKg: 75,
                            latestMeasuredOn: _today,
                            latestOutsideRange: false,
                            latestUnavailable: false,
                            goal: _goal(
                              70,
                              date: _today.subtract(const Duration(days: 5)),
                            ),
                            goalContextStatus: WeightGoalContextStatus.toward,
                            goalContextLabel: 'Saved measurements since this goal began are moving toward your weight-loss target.',
                            loading: false,
                            goalUnavailable: false,
                            error: null,
                            onRetry: () {},
                            onOpenHistory: () {},
                            onManageGoal: () {},
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();

            final changeRect = tester.getRect(
              find.byKey(const Key('progress_weight_change')),
            );
            final rangeRect = tester.getRect(
              find
                  .ancestor(
                    of: find.text('Range'),
                    matching: find.byType(DecoratedBox),
                  )
                  .first,
            );
            // Single-column equal full-width layout at 320 px + enlarged text.
            expect(changeRect.width, closeTo(rangeRect.width, 1.0));
            expect(find.text('75.00 kg'), findsOneWidget);
            expect(find.text('Chosen target: 70.00 kg'), findsOneWidget);
            expect(find.text('75.00–80.00 kg'), findsOneWidget);
            expect(
              tester
                  .getSize(
                    find.ancestor(
                      of: find.text('Edit weight target'),
                      matching: find.byType(TextButton),
                    ),
                  )
                  .height,
              greaterThanOrEqualTo(48),
            );
            expect(
              tester
                  .getSize(find.byKey(const Key('progress_open_weight_history')))
                  .height,
              greaterThanOrEqualTo(48),
            );
            expect(tester.takeException(), isNull);
          }
        },
      );

      testWidgets(
        'WeightProgressSummaryCard preserves 48px targets, loading semantics, and tertiary plain-theme away fallback',
        (tester) async {
          final semanticsHandle = tester.ensureSemantics();
          try {
            // Loading state with semantics label and placeholder.
            await tester.pumpWidget(
              _reducedMotionApp(
                MaterialApp(
                  theme: AppTheme.light,
                  home: Scaffold(
                    body: SingleChildScrollView(
                      child: WeightProgressSummaryCard(
                        rangeLabel: '30 days',
                        analytics: null,
                        latestWeightKg: null,
                        latestMeasuredOn: null,
                        latestOutsideRange: false,
                        latestUnavailable: false,
                        goal: null,
                        goalContextStatus: WeightGoalContextStatus.neutral,
                        goalContextLabel: 'Weight movement is shown neutrally because no target is set.',
                        loading: true,
                        goalUnavailable: false,
                        error: null,
                        onRetry: () {},
                        onOpenHistory: () {},
                        onManageGoal: () {},
                      ),
                    ),
                  ),
                ),
              ),
            );
            await tester.pump();
            expect(
              find.byKey(const Key('progress_weight_loading')),
              findsOneWidget,
            );
            expect(
              find.bySemanticsLabel('Loading weight progress'),
              findsOneWidget,
            );

            // Unset goal CTA target height >= 48 px and plain-theme away uses tertiaryContainer.
            await tester.pumpWidget(
              _reducedMotionApp(
                MaterialApp(
                  home: Scaffold(
                    body: SingleChildScrollView(
                      child: WeightProgressSummaryCard(
                        rangeLabel: '30 days',
                        analytics: WeightHistoryAnalytics.calculate(const []),
                        latestWeightKg: null,
                        latestMeasuredOn: null,
                        latestOutsideRange: false,
                        latestUnavailable: false,
                        goal: null,
                        goalContextStatus: WeightGoalContextStatus.away,
                        goalContextLabel: 'Saved measurements since this goal began are moving away from your configured target.',
                        loading: false,
                        goalUnavailable: false,
                        error: null,
                        onRetry: () {},
                        onOpenHistory: () {},
                        onManageGoal: () {},
                      ),
                    ),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();

            final setTargetButton = find.ancestor(
              of: find.text('Set a weight target'),
              matching: find.byType(OutlinedButton),
            );
            expect(setTargetButton, findsOneWidget);
            expect(
              tester.getSize(setTargetButton).height,
              greaterThanOrEqualTo(48),
            );

            final contextBox = tester.widget<Container>(
              find.byKey(const Key('progress_weight_goal_context')),
            );
            final plainTheme = Theme.of(
              tester.element(
                find.byKey(const Key('progress_weight_goal_context')),
              ),
            );
            expect(
              (contextBox.decoration! as BoxDecoration).color,
              plainTheme.colorScheme.tertiaryContainer,
            );
            expect(
              (contextBox.decoration! as BoxDecoration).color,
              isNot(plainTheme.colorScheme.errorContainer),
            );

            // Error retry target height >= 48 px.
            await tester.pumpWidget(
              _reducedMotionApp(
                MaterialApp(
                  theme: AppTheme.light,
                  home: Scaffold(
                    body: SingleChildScrollView(
                      child: WeightProgressSummaryCard(
                        rangeLabel: '30 days',
                        analytics: null,
                        latestWeightKg: null,
                        latestMeasuredOn: null,
                        latestOutsideRange: false,
                        latestUnavailable: false,
                        goal: null,
                        goalContextStatus: WeightGoalContextStatus.unavailable,
                        goalContextLabel: 'Goal direction is unavailable from the saved history.',
                        loading: false,
                        goalUnavailable: true,
                        error: 'Weight progress is temporarily unavailable.',
                        onRetry: () {},
                        onOpenHistory: () {},
                        onManageGoal: () {},
                      ),
                    ),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
            final retryButton = find.ancestor(
              of: find.text('Retry weight progress'),
              matching: find.byWidgetPredicate((widget) => widget is TextButton),
            );
            expect(tester.getSize(retryButton).height, greaterThanOrEqualTo(48));

            // Goal retry target height >= 48 px.
            await tester.pumpWidget(
              _reducedMotionApp(
                MaterialApp(
                  theme: AppTheme.light,
                  home: Scaffold(
                    body: SingleChildScrollView(
                      child: WeightProgressSummaryCard(
                        rangeLabel: '30 days',
                        analytics: WeightHistoryAnalytics.calculate(const []),
                        latestWeightKg: null,
                        latestMeasuredOn: null,
                        latestOutsideRange: false,
                        latestUnavailable: false,
                        goal: null,
                        goalContextStatus: WeightGoalContextStatus.unavailable,
                        goalContextLabel: 'Goal direction is unavailable from the saved history.',
                        loading: false,
                        goalUnavailable: true,
                        error: null,
                        onRetry: () {},
                        onOpenHistory: () {},
                        onManageGoal: () {},
                      ),
                    ),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
            final retryGoalButton = find.ancestor(
              of: find.text('Retry goal'),
              matching: find.byWidgetPredicate((widget) => widget is TextButton),
            );
            expect(
              tester.getSize(retryGoalButton).height,
              greaterThanOrEqualTo(48),
            );
            expect(tester.takeException(), isNull);
          } finally {
            semanticsHandle.dispose();
          }
        },
      );

      testWidgets(
        'WeightHistoryPage aligns Weight goal terminology, reading width, and fits 320px at 2.0x in light and dark themes',
        (tester) async {
          tester.view.physicalSize = const Size(1024, 768);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          final repo = _FakeWeightRecords([
            _record(0, 75, date: _today),
            _record(3, 80, date: _today.subtract(const Duration(days: 3))),
          ])..goal = _goal(70, date: _today.subtract(const Duration(days: 3)));

          await tester.pumpWidget(
            _reducedMotionApp(
              MaterialApp(
                theme: AppTheme.light,
                home: WeightHistoryPage(
                  repositories: repo.bundle,
                  initialRange: WeightHistoryRange.thirtyDays,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('Weight goal'), findsOneWidget);
          expect(find.text('Chosen weight target'), findsNothing);
          expect(find.text('Edit weight goal'), findsOneWidget);
          expect(find.textContaining('Goal start date:'), findsOneWidget);
          expect(find.text('Latest 75 kg · Target 70 kg'), findsOneWidget);
          expect(find.text('5 kg above your target'), findsOneWidget);
          expect(
            tester
                .getSize(find.byKey(const Key('weight_history_range_sevenDays')))
                .width,
            lessThanOrEqualTo(AppSizes.pageContentReading),
          );
          final cardRect = tester.getRect(find.byType(Card).first);
          expect(cardRect.width, lessThanOrEqualTo(AppSizes.pageContentReading));

          tester.view.physicalSize = const Size(320, 760);
          for (final theme in [AppTheme.light, AppTheme.dark]) {
            await tester.pumpWidget(
              _reducedMotionApp(
                MaterialApp(
                  theme: theme,
                  builder: (context, child) => MediaQuery(
                    data: MediaQuery.of(context)
                        .copyWith(textScaler: const TextScaler.linear(2.0)),
                    child: child!,
                  ),
                  home: WeightHistoryPage(
                    repositories: repo.bundle,
                    initialRange: WeightHistoryRange.allHistory,
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
          }
        },
      );

      testWidgets(
        'WeightHistoryPage and WeightProgressChart display lb analytics, goal progress, deltas, and semantics',
        (tester) async {
          final repo = _FakeWeightRecords([
            _record(0, 75, date: _today),
            _record(3, 80, date: _today.subtract(const Duration(days: 3))),
          ])..goal = _goal(70, date: _today.subtract(const Duration(days: 3)));
          final profiles = FakeProfileRepositories(
            existingProfile: PersonalProfile(
              userId: _owner,
              fullName: 'Test User',
              preferredMeasurementUnit: MeasurementSystem.metric,
              heightCm: 180,
            ),
            existingFitnessProfile: FitnessProfile(
              userId: _owner,
              currentWeightKg: 75,
              preferredWeightUnit: WeightUnit.lb,
              activityLevel: ActivityLevel.moderatelyActive,
              experienceLevel: FitnessExperience.beginner,
              goalCategory: FitnessGoalCategory.maintainWeight,
            ),
          );

          await tester.pumpWidget(
            _reducedMotionApp(
              MaterialApp(
                theme: AppTheme.light,
                home: ProfileRepositoryScope(
                  repositories: profiles.bundle,
                  child: WeightHistoryPage(
                    repositories: repo.bundle,
                    initialRange: WeightHistoryRange.thirtyDays,
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('First saved: 176.37 lb'), findsOneWidget);
          expect(find.text('Latest in period: 165.35 lb'), findsOneWidget);
          expect(find.text('Change in period: -11.02 lb'), findsOneWidget);
          expect(find.text('Average: 170.86 lb'), findsOneWidget);
          expect(
            find.text('Latest 165.35 lb · Target 154.32 lb'),
            findsOneWidget,
          );
          expect(find.text('11.02 lb above your target'), findsOneWidget);
          expect(
            find.textContaining('saved weights (lb) by date'),
            findsOneWidget,
          );
          expect(find.textContaining('Newest first · pounds.'), findsOneWidget);
          expect(
            tester
                .getSemantics(find.byKey(const Key('weight_chart_semantics')))
                .label,
            allOf(contains('pounds'), contains('165.35 pounds')),
          );
          expect(find.textContaining('165.35 lb'), findsWidgets);
          await tester.scrollUntilVisible(
            find.byKey(
              const Key(
                'weight_history_record_123e4567-e89b-42d3-a456-100000000000',
              ),
            ),
            400,
            scrollable: _scrollableFor(const Key('weight_history_scroll')),
          );
          expect(
            find.textContaining('-11.02 lb change vs previous saved measurement'),
            findsOneWidget,
          );
          expect(repo.values.first.weightKg, 75);
        },
      );

      testWidgets(
        'Progress uses saved profile baseline 96.7 with single post-goal 90 record toward 80 target',
        (tester) async {
          final goalDate = _today.subtract(const Duration(days: 5));
          final repo = _FakeWeightRecords([_record(0, 90, date: _today)])
            ..goal = _goal(80, date: goalDate);
          final profiles = FakeProfileRepositories(
            existingFitnessProfile: FitnessProfile(
              userId: _owner,
              currentWeightKg: 96.7,
              preferredWeightUnit: WeightUnit.kg,
              activityLevel: ActivityLevel.moderatelyActive,
              experienceLevel: FitnessExperience.beginner,
              goalCategory: FitnessGoalCategory.loseWeight,
            ),
          );

          await tester.pumpWidget(
            _reducedMotionApp(
              MaterialApp(
                theme: AppTheme.light,
                home: ProfileRepositoryScope(
                  repositories: profiles.bundle,
                  child: WeightRepositoryScope(
                    repositories: repo.bundle,
                    child: const Scaffold(body: ProgressPage()),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          // Period change cannot be computed from 1 record, while Goal uses 96.7 -> 90 -> 80 (~40%).
          expect(find.text('Needs 2+ entries'), findsOneWidget);
          expect(
            find.textContaining('moving toward your weight-loss target'),
            findsOneWidget,
          );
          expect(
            find.text('No measurable movement toward the configured target yet.'),
            findsNothing,
          );
          expect(find.text('Start: 96.70 kg'), findsOneWidget);
          expect(
            find.text('Baseline source: saved profile weight'),
            findsOneWidget,
          );
          expect(find.text('40% · Loss goal'), findsOneWidget);
          expect(
            find.textContaining('Progress from starting weight'),
            findsNothing,
          );
          final indicator = tester.widget<LinearProgressIndicator>(
            find.byKey(const Key('progress_weight_goal_indicator')),
          );
          expect(indicator.value, closeTo(6.7 / 16.7, 1e-6));
          expect(find.text('10.00 kg above your target'), findsOneWidget);
        },
      );

      testWidgets(
        'Progress handles single record without baseline and goal with no baseline without inventing zero movement',
        (tester) async {
          final goalDate = _today.subtract(const Duration(days: 5));

          // 1 record, no profile weight, post-goal only -> baseline unavailable.
          final singleNoBaseline = _FakeWeightRecords([
            _record(0, 90, date: _today),
          ])..goal = _goal(80, date: goalDate);
          await tester.pumpWidget(
            _reducedMotionApp(
              MaterialApp(
                theme: AppTheme.light,
                home: WeightRepositoryScope(
                  repositories: singleNoBaseline.bundle,
                  child: const Scaffold(body: ProgressPage()),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('Needs 2+ entries'), findsOneWidget);
          expect(
            find.byKey(const Key('progress_weight_goal_progress_unavailable')),
            findsOneWidget,
          );
          expect(
            find.textContaining('Starting weight is unavailable'),
            findsWidgets,
          );
          expect(
            find.text('No measurable movement toward the configured target yet.'),
            findsNothing,
          );

          // 1 record ON goalDate without profile/earlier weight -> insufficient measurements.
          final singleOnGoal = _FakeWeightRecords([
            _record(0, 90, date: goalDate),
          ])..goal = _goal(80, date: goalDate);
          await tester.pumpWidget(_reducedMotionApp(const SizedBox.shrink()));
          await tester.pumpWidget(
            _reducedMotionApp(
              MaterialApp(
                theme: AppTheme.light,
                home: WeightRepositoryScope(
                  repositories: singleOnGoal.bundle,
                  child: const Scaffold(body: ProgressPage()),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(
            find.text(
              'Log another measurement to compare progress toward your target.',
            ),
            findsOneWidget,
          );
          expect(
            find.text('No measurable movement toward the configured target yet.'),
            findsNothing,
          );
        },
      );

      testWidgets(
        'WeightHistoryPage renders single-record period safely without null change crash',
        (tester) async {
          final goalDate = _today.subtract(const Duration(days: 5));
          final repo = _FakeWeightRecords([_record(0, 90, date: _today)])
            ..goal = _goal(80, date: goalDate);
          final profiles = FakeProfileRepositories(
            existingFitnessProfile: FitnessProfile(
              userId: _owner,
              currentWeightKg: 96.7,
              preferredWeightUnit: WeightUnit.kg,
              activityLevel: ActivityLevel.moderatelyActive,
              experienceLevel: FitnessExperience.beginner,
              goalCategory: FitnessGoalCategory.loseWeight,
            ),
          );

          await tester.pumpWidget(
            _reducedMotionApp(
              MaterialApp(
                theme: AppTheme.light,
                home: ProfileRepositoryScope(
                  repositories: profiles.bundle,
                  child: WeightHistoryPage(
                    repositories: repo.bundle,
                    initialRange: WeightHistoryRange.thirtyDays,
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(
            find.text('Change in period: Needs 2+ measurements'),
            findsOneWidget,
          );
          expect(find.text('Latest 90 kg · Target 80 kg'), findsOneWidget);
          expect(find.text('10 kg above your target'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'WeightProgressSummaryCard shows start, direction, movement, completion, and pill bar for loss and gain goals',
        (tester) async {
          final goalDate = _today.subtract(const Duration(days: 10));
          final lossRecords = [
            _record(1, 80, date: goalDate),
            _record(2, 75, date: _today),
          ];
          final lossGoal = _goal(70, date: goalDate);
          await tester.pumpWidget(
            _reducedMotionApp(
              MaterialApp(
                theme: AppTheme.light,
                home: Scaffold(
                  body: SingleChildScrollView(
                    child: WeightProgressSummaryCard(
                      rangeLabel: '30 days',
                      analytics: WeightHistoryAnalytics.calculate(lossRecords),
                      latestWeightKg: 75,
                      latestMeasuredOn: _today,
                      latestOutsideRange: false,
                      latestUnavailable: false,
                      goal: lossGoal,
                      goalContextStatus: WeightGoalContextStatus.toward,
                      goalContextLabel: 'Moving toward target.',
                      loading: false,
                      goalUnavailable: false,
                      error: null,
                      onRetry: () {},
                      onOpenHistory: () {},
                      onManageGoal: () {},
                      goalBaselineKg: 80,
                      goalBaselineSource: WeightGoalBaselineSource.weightRecord,
                      goalBaselineRecordDate: goalDate,
                      goalIsGain: false,
                      goalAmountAchievedKg: 5,
                      goalRemainingKg: 5,
                      goalProgressFraction: 0.5,
                      goalTargetReached: false,
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('Start: 80.00 kg'), findsOneWidget);
          expect(find.text('5.00 kg below your target'), findsNothing);
          expect(find.text('5.00 kg above your target'), findsOneWidget);
          expect(find.text('Moved toward target: +5.00 kg'), findsOneWidget);
          expect(find.text('50% · Loss goal'), findsOneWidget);
          final indicator = tester.widget<LinearProgressIndicator>(
            find.byKey(const Key('progress_weight_goal_indicator')),
          );
          expect(indicator.minHeight, 6);
          expect(indicator.value, 0.5);
          expect(indicator.semanticsLabel, 'Weight goal progress');
          expect(indicator.semanticsValue, '50%');

          // Gain goal reaching target shows 100% completion bar in success color.
          final gainRecords = [
            _record(1, 60, date: goalDate),
            _record(2, 70, date: _today),
          ];
          final gainGoal = _goal(70, date: goalDate);
          await tester.pumpWidget(
            _reducedMotionApp(
              MaterialApp(
                theme: AppTheme.light,
                home: Scaffold(
                  body: SingleChildScrollView(
                    child: WeightProgressSummaryCard(
                      rangeLabel: '30 days',
                      analytics: WeightHistoryAnalytics.calculate(gainRecords),
                      latestWeightKg: 70,
                      latestMeasuredOn: _today,
                      latestOutsideRange: false,
                      latestUnavailable: false,
                      goal: gainGoal,
                      goalContextStatus: WeightGoalContextStatus.toward,
                      goalContextLabel: 'Target reached.',
                      loading: false,
                      goalUnavailable: false,
                      error: null,
                      onRetry: () {},
                      onOpenHistory: () {},
                      onManageGoal: () {},
                      goalBaselineKg: 60,
                      goalBaselineSource: WeightGoalBaselineSource.weightRecord,
                      goalBaselineRecordDate: goalDate,
                      goalIsGain: true,
                      goalAmountAchievedKg: 10,
                      goalRemainingKg: 0,
                      goalProgressFraction: 1.0,
                      goalTargetReached: true,
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('Target reached'), findsOneWidget);
          expect(find.text('100% · Gain goal'), findsOneWidget);
          expect(find.text('Moved toward target: +10.00 kg'), findsOneWidget);
          final completeBar = tester.widget<LinearProgressIndicator>(
            find.byKey(const Key('progress_weight_goal_indicator')),
          );
          expect(completeBar.value, 1.0);
          expect(completeBar.color, AppSemanticColors.light.success);
          expect(completeBar.semanticsValue, '100%');
        },
      );

      testWidgets(
        'WeightProgressSummaryCard hides misleading remaining amount on insufficient history and discloses baseline provenance',
        (tester) async {
          final goalDate = _today.subtract(const Duration(days: 5));
          final preGoalDate = _today.subtract(const Duration(days: 12));
          final goal = _goal(70, date: goalDate);

          // Case 1: Insufficient history with pre-goal measurement baseline.
          await tester.pumpWidget(
            _reducedMotionApp(
              MaterialApp(
                theme: AppTheme.light,
                home: Scaffold(
                  body: SingleChildScrollView(
                    child: WeightProgressSummaryCard(
                      rangeLabel: '30 days',
                      analytics: WeightHistoryAnalytics.calculate([
                        _record(1, 82, date: preGoalDate),
                      ]),
                      latestWeightKg: 82,
                      latestMeasuredOn: preGoalDate,
                      latestOutsideRange: false,
                      latestUnavailable: false,
                      goal: goal,
                      goalContextStatus: WeightGoalContextStatus.neutral,
                      goalContextLabel: 'Log another measurement to compare progress toward your target.',
                      loading: false,
                      goalUnavailable: false,
                      error: null,
                      onRetry: () {},
                      onOpenHistory: () {},
                      onManageGoal: () {},
                      goalBaselineKg: 82,
                      goalBaselineSource: WeightGoalBaselineSource.weightRecord,
                      goalBaselineRecordDate: preGoalDate,
                      goalInsufficientHistory: true,
                      goalIsGain: false,
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(
            find.byKey(const Key('progress_weight_goal_difference')),
            findsNothing,
          );
          expect(find.textContaining('above your target'), findsNothing);
          expect(find.textContaining('below your target'), findsNothing);
          expect(
            find.byKey(const Key('progress_weight_goal_indicator')),
            findsNothing,
          );
          expect(
            find.byKey(const Key('progress_weight_goal_progress_unavailable')),
            findsOneWidget,
          );
          expect(find.text('Start: 82.00 kg'), findsOneWidget);
          expect(find.text('Loss goal'), findsOneWidget);
          expect(find.textContaining('(before goal date)'), findsOneWidget);

          // Case 2: Profile-weight fallback remains distinguishable from measurement baseline.
          await tester.pumpWidget(
            _reducedMotionApp(
              MaterialApp(
                theme: AppTheme.light,
                home: Scaffold(
                  body: SingleChildScrollView(
                    child: WeightProgressSummaryCard(
                      rangeLabel: '30 days',
                      analytics: WeightHistoryAnalytics.calculate([
                        _record(1, 90, date: _today),
                      ]),
                      latestWeightKg: 90,
                      latestMeasuredOn: _today,
                      latestOutsideRange: false,
                      latestUnavailable: false,
                      goal: _goal(80, date: goalDate),
                      goalContextStatus: WeightGoalContextStatus.toward,
                      goalContextLabel: 'Moving toward target.',
                      loading: false,
                      goalUnavailable: false,
                      error: null,
                      onRetry: () {},
                      onOpenHistory: () {},
                      onManageGoal: () {},
                      goalBaselineKg: 96.7,
                      goalBaselineSource:
                          WeightGoalBaselineSource.profileCurrentWeight,
                      goalIsGain: false,
                      goalAmountAchievedKg: 6.7,
                      goalRemainingKg: 10,
                      goalProgressFraction: 6.7 / 16.7,
                      goalTargetReached: false,
                      goalIsPartial: true,
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(
            find.text('Baseline source: saved profile weight'),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('progress_weight_goal_partial')),
            findsOneWidget,
          );
          expect(find.text('40% · Loss goal'), findsOneWidget);

          // Case 3: Responsive 320px / 2.0x text scale in light and dark themes.
          addTearDown(() => tester.binding.setSurfaceSize(null));
          await tester.binding.setSurfaceSize(const Size(320, 900));
          for (final theme in [AppTheme.light, AppTheme.dark]) {
            await tester.pumpWidget(
              _reducedMotionApp(
                MaterialApp(
                  theme: theme,
                  home: Builder(
                    builder: (context) => MediaQuery(
                      data: MediaQuery.of(context)
                          .copyWith(textScaler: const TextScaler.linear(2.0)),
                      child: Scaffold(
                        body: SingleChildScrollView(
                          child: WeightProgressSummaryCard(
                            rangeLabel: '30 days',
                            analytics: WeightHistoryAnalytics.calculate([
                              _record(1, 82, date: preGoalDate),
                              _record(2, 76, date: _today),
                            ]),
                            latestWeightKg: 76,
                            latestMeasuredOn: _today,
                            latestOutsideRange: false,
                            latestUnavailable: false,
                            goal: goal,
                            goalContextStatus: WeightGoalContextStatus.toward,
                            goalContextLabel: 'Moving toward target.',
                            loading: false,
                            goalUnavailable: false,
                            error: null,
                            onRetry: () {},
                            onOpenHistory: () {},
                            onManageGoal: () {},
                            goalBaselineKg: 82,
                            goalBaselineSource:
                                WeightGoalBaselineSource.weightRecord,
                            goalBaselineRecordDate: preGoalDate,
                            goalIsGain: false,
                            goalAmountAchievedKg: 6,
                            goalRemainingKg: 6,
                            goalProgressFraction: 0.5,
                            goalTargetReached: false,
                            goalIsPartial: true,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
          }
        },
      );

      testWidgets(
        'ProgressPage renders WeightProgressSummaryCard as the single weight-goal presentation',
        (tester) async {
          final goalDate = _today.subtract(const Duration(days: 7));
          final repo = _FakeWeightRecords([
            _record(1, 80, date: goalDate),
            _record(2, 75, date: _today),
          ])..goal = _goal(70, date: goalDate);
          await tester.pumpWidget(
            _reducedMotionApp(
              MaterialApp(
                theme: AppTheme.light,
                home: WeightRepositoryScope(
                  repositories: repo.bundle,
                  child: const Scaffold(body: ProgressPage()),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(
            find.byKey(const Key('goal_completion_weight_group')),
            findsNothing,
          );
          expect(find.byType(WeightProgressSummaryCard), findsOneWidget);
          expect(find.text('Long-term weight goal'), findsNothing);
          expect(find.text('Moved toward target: +5.00 kg'), findsOneWidget);
          expect(find.text('50% · Loss goal'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'WeightProgressSummaryCard discloses goalHistoryUnavailable without falling back or prompting to log',
        (tester) async {
          final goalDate = _today.subtract(const Duration(days: 7));
          var retryTapped = false;
          Widget buildCard({String? error}) => _reducedMotionApp(
            MaterialApp(
              theme: AppTheme.light,
              home: Scaffold(
                body: SingleChildScrollView(
                  child: WeightProgressSummaryCard(
                    rangeLabel: '30 days',
                    analytics: WeightHistoryAnalytics.calculate([
                      _record(1, 75, date: _today),
                    ]),
                    latestWeightKg: 75,
                    latestMeasuredOn: _today,
                    latestOutsideRange: false,
                    latestUnavailable: false,
                    goal: _goal(70, date: goalDate),
                    goalContextStatus: WeightGoalContextStatus.unavailable,
                    goalContextLabel:
                        'Goal direction is unavailable from the saved history.',
                    loading: false,
                    goalUnavailable: false,
                    goalHistoryUnavailable: true,
                    error: error,
                    onRetry: () => retryTapped = true,
                    onOpenHistory: () {},
                    onManageGoal: () {},
                  ),
                ),
              ),
            ),
          );

          await tester.pumpWidget(buildCard());
          await tester.pumpAndSettle();

          expect(find.text('Chosen target: 70.00 kg'), findsOneWidget);
          expect(
            find.byKey(const Key('progress_weight_goal_history_unavailable')),
            findsOneWidget,
          );
          expect(
            find.text(
              'Saved weight history is unavailable; goal progress cannot be verified.',
            ),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('progress_weight_goal_start')),
            findsNothing,
          );
          expect(
            find.byKey(const Key('progress_weight_goal_difference')),
            findsNothing,
          );
          expect(
            find.byKey(const Key('progress_weight_goal_indicator')),
            findsNothing,
          );
          expect(
            find.byKey(const Key('progress_weight_goal_progress_unavailable')),
            findsNothing,
          );
          expect(find.textContaining('Log a weight measurement'), findsNothing);
          expect(find.textContaining('Log another measurement'), findsNothing);

          final retryButton = find.byKey(
            const Key('progress_weight_goal_history_retry'),
          );
          expect(retryButton, findsOneWidget);
          await tester.tap(retryButton);
          expect(retryTapped, isTrue);

          // When selected-range weight history also failed, suppress duplicate retry button.
          await tester.pumpWidget(
            buildCard(
              error: 'Weight progress is temporarily unavailable. Please retry.',
            ),
          );
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('progress_weight_goal_history_unavailable')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('progress_weight_goal_history_retry')),
            findsNothing,
          );
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'ProgressPage Weight Progress respects lb profile unit without duplicate profile reads and keeps percentages invariant',
        (tester) async {
          final goalDate = _today.subtract(const Duration(days: 3));
          final repo = _FakeWeightRecords([
            _record(0, 75, date: _today),
            _record(3, 80, date: goalDate),
          ])..goal = _goal(70, date: goalDate);
          final profiles = FakeProfileRepositories(
            existingFitnessProfile: FitnessProfile(
              userId: _owner,
              currentWeightKg: 80,
              preferredWeightUnit: WeightUnit.lb,
              activityLevel: ActivityLevel.moderatelyActive,
              experienceLevel: FitnessExperience.beginner,
              goalCategory: FitnessGoalCategory.loseWeight,
            ),
          );

          await tester.pumpWidget(
            _reducedMotionApp(
              MaterialApp(
                theme: AppTheme.light,
                home: ProfileRepositoryScope(
                  repositories: profiles.bundle,
                  child: WeightRepositoryScope(
                    repositories: repo.bundle,
                    child: const Scaffold(body: ProgressPage()),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final card = find.byType(WeightProgressSummaryCard);
          expect(card, findsOneWidget);
          expect(
            find.descendant(
              of: find.byKey(const Key('progress_weight_snapshot')),
              matching: find.text('165.35 lb'),
            ),
            findsOneWidget,
          );
          expect(find.text('Chosen target: 154.32 lb'), findsOneWidget);
          expect(find.text('Start: 176.37 lb'), findsOneWidget);
          expect(find.text('11.02 lb above your target'), findsOneWidget);
          expect(find.text('Moved toward target: +11.02 lb'), findsOneWidget);
          expect(find.text('50% · Loss goal'), findsOneWidget);
          expect(find.text('165.35–176.37 lb'), findsOneWidget);
          expect(find.text('170.86 lb'), findsOneWidget);
          expect(find.textContaining('-11.02 lb ·'), findsOneWidget);
          expect(
            find.descendant(of: card, matching: find.textContaining(' kg')),
            findsNothing,
          );
          expect(
            find.descendant(
              of: card,
              matching: find.byKey(const Key('weight_chart_selected_value')),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(of: card, matching: find.textContaining('165.35 lb')),
            findsWidgets,
          );
          expect(profiles.fitness.loadCalls, 1);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'ProgressPage refresh and weight-range changes do not duplicate FitnessProfile reads',
        (tester) async {
          final goalDate = _today.subtract(const Duration(days: 3));
          final repo = _FakeWeightRecords([
            _record(0, 75, date: _today),
            _record(3, 80, date: goalDate),
          ])..goal = _goal(70, date: goalDate);
          final profiles = FakeProfileRepositories(
            existingProfile: PersonalProfile(
              userId: _owner,
              fullName: 'Jordan Lee',
              heightCm: 175,
              preferredMeasurementUnit: MeasurementSystem.metric,
            ),
            existingFitnessProfile: FitnessProfile(
              userId: _owner,
              currentWeightKg: 80,
              preferredWeightUnit: WeightUnit.lb,
              activityLevel: ActivityLevel.moderatelyActive,
              experienceLevel: FitnessExperience.beginner,
              goalCategory: FitnessGoalCategory.loseWeight,
            ),
          );

          Widget buildPage(int refreshVersion) => _reducedMotionApp(
            MaterialApp(
              theme: AppTheme.light,
              home: ProfileRepositoryScope(
                repositories: profiles.bundle,
                child: WeightRepositoryScope(
                  repositories: repo.bundle,
                  child: Scaffold(
                    body: ProgressPage(refreshVersion: refreshVersion),
                  ),
                ),
              ),
            ),
          );

          await tester.pumpWidget(buildPage(0));
          await tester.pumpAndSettle();
          expect(profiles.fitness.loadCalls, 1);
          expect(profiles.profile.loadCalls, 1);

          // Full refresh reloads FitnessProfile once (reused for step metrics)
          // and PersonalProfile once.
          await tester.pumpWidget(buildPage(1));
          await tester.pumpAndSettle();
          expect(profiles.fitness.loadCalls, 2);
          expect(profiles.profile.loadCalls, 2);

          // Changing the Progress range reloads weight (including FitnessProfile)
          // once without triggering a duplicate FitnessProfile or PersonalProfile read.
          final sevenDaysChip = find.byKey(const Key('analytics_range_sevenDays'));
          await Scrollable.ensureVisible(
            tester.element(sevenDaysChip),
            alignment: 0.5,
          );
          await tester.pumpAndSettle();
          await tester.tap(sevenDaysChip);
          await tester.pumpAndSettle();
          expect(profiles.fitness.loadCalls, 3);
          expect(profiles.profile.loadCalls, 2);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'WeightProgressChart focuses vertical axis when distant baseline and target compress recent measurements',
        (tester) async {
          final records = [
            _record(6, 88.5, date: _today.subtract(const Duration(days: 6))),
            _record(3, 90.0, date: _today.subtract(const Duration(days: 3))),
            _record(0, 89.2, date: _today),
          ];

          await tester.pumpWidget(
            _reducedMotionApp(
              MaterialApp(
                theme: AppTheme.light,
                home: Scaffold(
                  body: SingleChildScrollView(
                    child: WeightProgressChart(
                      records: records,
                      targetWeightKg: 80.0,
                      baselineWeightKg: 96.7,
                      baselineLabel: 'Starting baseline (profile)',
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(
            find.byKey(const Key('weight_chart_off_scale_note')),
            findsNothing,
          );
          expect(find.text('Target · 80.0 kg (below scale)'), findsOneWidget);
          expect(
            find.text('Starting baseline (profile) · 96.7 kg (above scale)'),
            findsOneWidget,
          );
          final semanticsLabel = tester
              .getSemantics(find.byKey(const Key('weight_chart_semantics')))
              .label;
          expect(
            semanticsLabel,
            allOf(
              contains('focused scale in kilograms from 88.'),
              contains('above plotted scale'),
              contains('below plotted scale'),
            ),
          );

          await tester.tap(find.byKey(const Key('weight_chart_plot')));
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('weight_chart_selected_value')),
            findsOneWidget,
          );

          // Opting out preserves full-range reference framing.
          await tester.pumpWidget(
            _reducedMotionApp(
              MaterialApp(
                theme: AppTheme.light,
                home: Scaffold(
                  body: SingleChildScrollView(
                    child: WeightProgressChart(
                      records: records,
                      targetWeightKg: 80.0,
                      baselineWeightKg: 96.7,
                      baselineLabel: 'Starting baseline (profile)',
                      focusOnMeasurements: false,
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('weight_chart_off_scale_note')),
            findsNothing,
          );
          expect(find.text('Target · 80.0 kg'), findsOneWidget);
          expect(
            find.text('Starting baseline (profile) · 96.7 kg'),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'WeightProgressChart keeps comparable target and baseline on-scale without off-scale notice',
        (tester) async {
          await tester.pumpWidget(
            _reducedMotionApp(
              MaterialApp(
                theme: AppTheme.light,
                home: Scaffold(
                  body: SingleChildScrollView(
                    child: WeightProgressChart(
                      records: [
                        _record(
                          5,
                          80.0,
                          date: _today.subtract(const Duration(days: 5)),
                        ),
                        _record(0, 75.0, date: _today),
                      ],
                      targetWeightKg: 70.0,
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(
            find.byKey(const Key('weight_chart_off_scale_note')),
            findsNothing,
          );
          expect(find.text('Target · 70.0 kg'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    });
  }

  Widget _reducedMotionApp(Widget app) => FitTrackMotionScope(
    config: const FitTrackMotionConfig(reducedMotion: true),
    child: app,
  );

  Future<void> _pumpHistory(
    WidgetTester tester,
    _FakeWeightRecords repo, {
    WeightHistoryRange initialRange = WeightHistoryRange.thirtyDays,
  }) async {
    await tester.pumpWidget(
      _reducedMotionApp(
        MaterialApp(
          home: WeightHistoryPage(
            repositories: repo.bundle,
            initialRange: initialRange,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder _scrollableFor(Key listKey) => find
      .descendant(of: find.byKey(listKey), matching: find.byType(Scrollable))
      .first;

  class _FakeWeightRecords implements WeightRecordRepository {
    _FakeWeightRecords(this.values) {
      values.sort(_newestFirst);
    }

    final List<WeightRecord> values;
    final requests = <_HistoryRequest>[];
    WeightGoal? goal;
    WeightFailureKind? goalFailure;
    int calls = 0;
    int? failOnCall;
    DateTime? lastExpectedUpdate;
    DateTime? lastDeleteExpected;

    WeightRepositories get bundle => WeightRepositories(
      records: this,
      goals: _FakeWeightGoals(this),
      authenticatedUserId: () => _owner,
    );

    int _newestFirst(WeightRecord a, WeightRecord b) {
      final date = b.measuredOn.compareTo(a.measuredOn);
      return date == 0 ? b.id.compareTo(a.id) : date;
    }

    @override
    Future<WeightResult<WeightRecord>> create(WeightRecordDraft draft) async =>
        throw UnimplementedError();

    @override
    Future<WeightResult<WeightRecord?>> get(String id) async =>
        WeightSuccess(values.where((r) => r.id == id).firstOrNull);

    @override
    Future<WeightResult<WeightRecord?>> getLatest() async =>
        WeightSuccess(values.firstOrNull);

    @override
    Future<WeightResult<List<WeightRecord>>> listHistory({
      DateTime? from,
      DateTime? through,
      DateTime? beforeDate,
      String? beforeId,
      int limit = 30,
    }) async {
      calls++;
      requests.add(_HistoryRequest(from, through, beforeDate, beforeId, limit));
      if (failOnCall == calls) {
        return const WeightFailure(WeightFailureKind.unavailable);
      }
      final filtered = values.where((r) {
        if (from != null && r.measuredOn.isBefore(from)) return false;
        if (through != null && r.measuredOn.isAfter(through)) return false;
        if (beforeDate != null &&
            (r.measuredOn.isAfter(beforeDate) ||
                (r.measuredOn == beforeDate && r.id.compareTo(beforeId!) >= 0))) {
          return false;
        }
        return true;
      }).toList()..sort(_newestFirst);
      return WeightSuccess(List.unmodifiable(filtered.take(limit)));
    }

    @override
    Future<WeightResult<void>> delete(
      String id, {
      required DateTime expectedUpdatedAt,
    }) async {
      lastDeleteExpected = expectedUpdatedAt;
      values.removeWhere((r) => r.id == id);
      return const WeightSuccess(null);
    }

    @override
    Future<WeightResult<WeightRecord>> update(
      String id,
      WeightRecordDraft draft, {
      required DateTime expectedUpdatedAt,
    }) async {
      lastExpectedUpdate = expectedUpdatedAt;
      final index = values.indexWhere((r) => r.id == id);
      final old = values[index];
      final edited = WeightRecord(
        id: old.id,
        ownerUserId: _owner,
        weightKg: draft.weightKg,
        measuredOn: draft.measuredOn,
        createdAt: old.createdAt,
        updatedAt: old.updatedAt.add(const Duration(seconds: 1)),
      );
      values[index] = edited;
      values.sort(_newestFirst);
      return WeightSuccess(edited);
    }
  }

  class _FakeWeightGoals implements WeightGoalRepository {
    _FakeWeightGoals(this.records);
    final _FakeWeightRecords records;

    @override
    Future<WeightResult<WeightGoal?>> getCurrent() async =>
        records.goalFailure == null
        ? WeightSuccess(records.goal)
        : WeightFailure(records.goalFailure!);

    @override
    Future<WeightResult<WeightGoal>> create(WeightGoalDraft draft) async {
      records.goal = WeightGoal(
        id: '123e4567-e89b-42d3-a456-426614174222',
        ownerUserId: _owner,
        targetWeightKg: draft.targetWeightKg,
        goalCreatedOn: draft.goalCreatedOn,
        startingWeightKg: draft.startingWeightKg,
        startingWeightSource: draft.startingWeightSource,
        createdAt: _audit,
        updatedAt: _audit,
      );
      return WeightSuccess(records.goal!);
    }

    @override
    Future<WeightResult<WeightGoal>> update(
      String id,
      WeightGoalDraft draft, {
      required DateTime expectedUpdatedAt,
    }) async {
      records.goal = WeightGoal(
        id: id,
        ownerUserId: _owner,
        targetWeightKg: draft.targetWeightKg,
        goalCreatedOn: draft.goalCreatedOn,
        startingWeightKg: draft.startingWeightKg,
        startingWeightSource: draft.startingWeightSource,
        createdAt: records.goal?.createdAt ?? _audit,
        updatedAt: _audit,
      );
      return WeightSuccess(records.goal!);
    }
  }

  class _HistoryRequest {
    const _HistoryRequest(
      this.from,
      this.through,
      this.beforeDate,
      this.beforeId,
      this.limit,
    );
    final DateTime? from, through, beforeDate;
    final String? beforeId;
    final int limit;
  }
