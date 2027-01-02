import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/features/cardio/domain/cardio_activity.dart';
import 'package:fittrack/features/cardio/domain/cardio_activity_repository.dart';
import 'package:fittrack/features/home/domain/home_dashboard_repository.dart';
import 'package:fittrack/features/home/presentation/home_dashboard_repository_scope.dart';
import 'package:fittrack/core/constants/app_spacing.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/workouts/data/exercise_repository.dart';
import 'package:fittrack/features/workouts/data/custom_exercise_gateway.dart';
import 'package:fittrack/features/workouts/domain/exercise.dart';
import 'package:fittrack/features/workouts/domain/exercise_category.dart';
import 'package:fittrack/features/workouts/domain/exercise_repository.dart';
import 'package:fittrack/features/workouts/domain/workout_models.dart';
import 'package:fittrack/features/workouts/domain/workout_repositories.dart';
import 'package:fittrack/features/workouts/presentation/exercise_repository_scope.dart';
import 'package:fittrack/features/workouts/presentation/workout_history_page.dart';
import 'package:fittrack/features/workouts/presentation/workout_logging_page.dart';
import 'package:fittrack/features/workouts/presentation/workouts_page.dart';
import 'package:fittrack/features/cardio/presentation/cardio_repository_scope.dart';
import 'package:fittrack/features/workouts/presentation/workout_repository_scope.dart';
import 'package:fittrack/shared/widgets/section_switcher.dart';

import '../../cardio/support/fake_cardio_activity_repository.dart';

void main() {
  testWidgets(
    'manual logger is a Workouts section and fits a narrow viewport',
    (tester) async {
      tester.view.physicalSize = const Size(320, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await _open(tester);

      expect(find.text('Library'), findsOneWidget);
      expect(find.text('Templates'), findsOneWidget);
      expect(find.text('Log Workout'), findsOneWidget);
      await tester.tap(find.text('Log Workout'));
      await tester.pumpAndSettle();
      expect(find.text('Strength exercise'), findsOneWidget);
      expect(find.byKey(const Key('manual_body_part')), findsOneWidget);
      expect(find.byKey(const Key('manual_exercise')), findsOneWidget);
      expect(find.byKey(const Key('manual_set_reps_0')), findsOneWidget);
      expect(find.byKey(const Key('manual_set_weight_0')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'manual logger starts with Set 1 and hides fabricated duration when invalid',
    (tester) async {
      final sessions = _ManualSessionRepository();
      await _open(tester, sessions: sessions);
      await _openManualStrengthLogger(tester);

      expect(find.byKey(const Key('manual_set_count')), findsNothing);
      expect(
        find.byKey(const Key('manual_actual_duration_minutes')),
        findsOneWidget,
      );
      expect(find.text('Set 1'), findsOneWidget);
      expect(find.text('Set 2'), findsNothing);
      expect(find.byKey(const Key('manual_set_remove_0')), findsNothing);
      expect(find.text('Enter valid sets to estimate'), findsOneWidget);

      await _chooseManualExercise(tester);
      await tester.enterText(find.byKey(const Key('manual_set_reps_0')), '0');
      await tester.enterText(
        find.byKey(const Key('manual_set_weight_0')),
        '42.5',
      );
      await tester.pump();
      expect(find.text('Enter valid sets to estimate'), findsOneWidget);

      final save = find.byKey(const Key('save_manual_workout'));
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();

      expect(sessions.saveCalls, 0);
      expect(find.text('Enter a positive whole number.'), findsOneWidget);
      expect(find.text('Enter valid sets to estimate'), findsOneWidget);
    },
  );

  testWidgets(
    'manual save preserves dynamic sets, saves estimated duration, and resets to Set 1',
    (tester) async {
      final sessions = _ManualSessionRepository();
      await _open(tester, sessions: sessions);
      await _openManualStrengthLogger(tester);
      await _chooseManualExercise(tester);
      await _enterManualSets(tester);

      // compound: setup (120) + (8+9+10)*5 (135) + 2*(165+30) (390) = 645s (10m 45s).
      expect(
        tester
            .widget<Text>(
              find.byKey(const Key('manual_estimated_duration_value')),
            )
            .data,
        '~10m 45s',
      );

      final save = find.byKey(const Key('save_manual_workout'));
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();

      expect(sessions.saveCalls, 1);
      expect(sessions.savedDraft?.exerciseName, 'Barbell Bench Press');
      expect(sessions.savedDraft?.sets.map((set) => set.repetitions), [
        8,
        9,
        10,
      ]);
      expect(sessions.savedDraft?.recordedDurationSeconds, 645);
      expect(
        sessions.savedDraft?.durationSource,
        WorkoutDurationSource.estimated,
      );
      expect(find.text('Exercise logged · Estimated 10m 45s'), findsOneWidget);

      expect(find.text('Set 1'), findsOneWidget);
      expect(find.text('Set 2'), findsNothing);
      expect(find.byKey(const Key('manual_set_remove_0')), findsNothing);
      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('manual_set_reps_0')))
            .controller!
            .text,
        isEmpty,
      );
      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('manual_set_weight_0')))
            .controller!
            .text,
        isEmpty,
      );
      expect(
        tester
            .widget<TextFormField>(
              find.byKey(const Key('manual_actual_duration_minutes')),
            )
            .controller!
            .text,
        isEmpty,
      );
      expect(find.text('Enter valid sets to estimate'), findsOneWidget);
    },
  );

  testWidgets('manual submission disables repeat save while pending', (
    tester,
  ) async {
    final sessions = _ManualSessionRepository()..saveGate = Completer<void>();
    await _open(tester, sessions: sessions);
    await _openManualStrengthLogger(tester);
    await _chooseManualExercise(tester);
    await _enterManualSets(tester);
    final durationField = find.byKey(
      const Key('manual_actual_duration_minutes'),
    );
    await tester.ensureVisible(durationField);
    await tester.pumpAndSettle();
    await tester.tap(durationField);
    await tester.pump();
    final durationFocusNode = tester
        .widget<EditableText>(
          find.descendant(
            of: durationField,
            matching: find.byType(EditableText),
          ),
        )
        .focusNode;
    expect(durationFocusNode.hasFocus, isTrue);
    expect(FocusManager.instance.primaryFocus, same(durationFocusNode));

    final save = find.byKey(const Key('save_manual_workout'));
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pump();

    expect(durationFocusNode.hasFocus, isFalse);
    expect(FocusManager.instance.primaryFocus, isNot(same(durationFocusNode)));
    expect(FocusManager.instance.primaryFocus, isA<FocusScopeNode>());
    expect(sessions.saveCalls, 1);
    expect(find.text('Saving exercise…'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(
            find.descendant(of: save, matching: find.byType(FilledButton)),
          )
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<DropdownButtonFormField<String>>(
            find.byKey(const Key('manual_body_part')),
          )
          .onChanged,
      isNull,
    );
    expect(
      tester
          .widget<DropdownButtonFormField<String>>(
            find.byKey(const Key('manual_exercise')),
          )
          .onChanged,
      isNull,
    );
    expect(
      tester
          .widget<DropdownButtonFormField<WorkoutLoadType>>(
            find.byKey(const Key('manual_load_type')),
          )
          .onChanged,
      isNull,
    );
    expect(
      tester
          .widget<DropdownButtonFormField<WorkoutLoadUnit>>(
            find.byKey(const Key('manual_weight_unit')),
          )
          .onChanged,
      isNull,
    );
    expect(
      tester
          .widget<DropdownButtonFormField<WorkoutLoadBasis>>(
            find.byKey(const Key('manual_load_basis')),
          )
          .onChanged,
      isNull,
    );
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('manual_set_reps_0')))
          .enabled,
      isFalse,
    );
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('manual_set_weight_0')))
          .enabled,
      isFalse,
    );
    expect(tester.widget<TextFormField>(durationField).enabled, isFalse);
    expect(
      tester
          .widget<OutlinedButton>(find.byKey(const Key('manual_add_set')))
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<IconButton>(find.byKey(const Key('manual_set_remove_0')))
          .onPressed,
      isNull,
    );

    await tester.tap(save, warnIfMissed: false);
    await tester.pump();
    expect(sessions.saveCalls, 1);

    sessions.saveGate!.complete();
    await tester.pumpAndSettle();
    expect(sessions.saveCalls, 1);
  });

  testWidgets('manual save failure keeps entered values for retry', (
    tester,
  ) async {
    final sessions = _ManualSessionRepository()
      ..saveFailure = WorkoutFailureKind.unavailable;
    await _open(tester, sessions: sessions);
    await _openManualStrengthLogger(tester);
    await _chooseManualExercise(tester);
    await _enterManualSets(tester);
    final durationField = find.byKey(
      const Key('manual_actual_duration_minutes'),
    );
    await tester.ensureVisible(durationField);
    await tester.pumpAndSettle();
    await tester.enterText(durationField, '12');
    final save = find.byKey(const Key('save_manual_workout'));
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Your entries are still here; retry'),
      findsOneWidget,
    );
    expect(sessions.saveCalls, 1);
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('manual_set_reps_0')))
          .controller!
          .text,
      '8',
    );
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('manual_set_reps_2')))
          .controller!
          .text,
      '10',
    );
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('manual_set_weight_0')))
          .controller!
          .text,
      '42.5',
    );
    expect(tester.widget<TextFormField>(durationField).controller!.text, '12');
  });

  testWidgets(
    'dynamic sets add sequentially, remove safely, renumber, and update estimate',
    (tester) async {
      await _open(tester);
      await _openManualStrengthLogger(tester);

      expect(find.text('Set 1'), findsOneWidget);
      expect(find.byKey(const Key('manual_set_remove_0')), findsNothing);

      final reps0 = find.byKey(const Key('manual_set_reps_0'));
      await tester.ensureVisible(reps0);
      await tester.pump();
      await tester.enterText(reps0, '10');
      await tester.enterText(find.byKey(const Key('manual_set_weight_0')), '0');
      await tester.pump();
      expect(
        tester
            .widget<Text>(
              find.byKey(const Key('manual_estimated_duration_value')),
            )
            .data,
        '~1m 40s',
      );

      await tester.enterText(reps0, '20');
      await tester.pump();
      expect(
        tester
            .widget<Text>(
              find.byKey(const Key('manual_estimated_duration_value')),
            )
            .data,
        '~2m 20s',
      );

      await tester.enterText(reps0, '10');
      await tester.pump();

      final addSet = find.byKey(const Key('manual_add_set'));
      for (var expected = 2; expected <= 4; expected++) {
        await tester.ensureVisible(addSet);
        await tester.pump();
        await tester.tap(addSet);
        await tester.pump();
        expect(find.text('Set $expected'), findsOneWidget);
      }

      await tester.ensureVisible(find.byKey(const Key('manual_set_reps_1')));
      await tester.pump();
      await tester.enterText(find.byKey(const Key('manual_set_reps_1')), '12');
      await tester.enterText(find.byKey(const Key('manual_set_weight_1')), '0');
      await tester.ensureVisible(find.byKey(const Key('manual_set_reps_2')));
      await tester.pump();
      await tester.enterText(find.byKey(const Key('manual_set_reps_2')), '14');
      await tester.enterText(find.byKey(const Key('manual_set_weight_2')), '0');
      await tester.ensureVisible(find.byKey(const Key('manual_set_reps_3')));
      await tester.pump();
      await tester.enterText(find.byKey(const Key('manual_set_reps_3')), '16');
      await tester.enterText(find.byKey(const Key('manual_set_weight_3')), '0');
      await tester.pump();
      // general: setup (60) + (10+12+14+16)*4 (208) + 3*120 (360) = 628s (10m 28s).
      expect(
        tester
            .widget<Text>(
              find.byKey(const Key('manual_estimated_duration_value')),
            )
            .data,
        '~10m 28s',
      );

      final removeSet2 = find.byKey(const Key('manual_set_remove_1'));
      await tester.ensureVisible(removeSet2);
      await tester.pumpAndSettle();
      await tester.tap(removeSet2);
      await tester.pumpAndSettle();

      expect(find.text('Set 1'), findsOneWidget);
      expect(find.text('Set 2'), findsOneWidget);
      expect(find.text('Set 3'), findsOneWidget);
      expect(find.text('Set 4'), findsNothing);
      expect(
        tester
            .widget<IconButton>(find.byKey(const Key('manual_set_remove_0')))
            .onPressed,
        isNotNull,
      );
      expect(
        tester
            .widget<IconButton>(find.byKey(const Key('manual_set_remove_1')))
            .onPressed,
        isNotNull,
      );
      expect(
        tester
            .widget<IconButton>(find.byKey(const Key('manual_set_remove_2')))
            .onPressed,
        isNotNull,
      );
      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('manual_set_reps_0')))
            .controller!
            .text,
        '10',
      );
      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('manual_set_reps_1')))
            .controller!
            .text,
        '14',
      );
      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('manual_set_reps_2')))
            .controller!
            .text,
        '16',
      );
      // general: setup (60) + (10+14+16)*4 (160) + 2*120 (240) = 460s (7m 40s).
      expect(
        tester
            .widget<Text>(
              find.byKey(const Key('manual_estimated_duration_value')),
            )
            .data,
        '~7m 40s',
      );

      final removeLast = find.byKey(const Key('manual_set_remove_2'));
      await Scrollable.ensureVisible(
        tester.element(removeLast),
        alignment: 0.5,
      );
      await tester.pumpAndSettle();
      expect(tester.widget<IconButton>(removeLast).onPressed, isNotNull);
      await tester.tap(removeLast);
      await tester.pumpAndSettle();

      expect(find.text('Set 1'), findsOneWidget);
      expect(find.text('Set 2'), findsOneWidget);
      expect(find.text('Set 3'), findsNothing);
      expect(
        tester
            .widget<IconButton>(find.byKey(const Key('manual_set_remove_0')))
            .onPressed,
        isNotNull,
      );
      expect(
        tester
            .widget<IconButton>(find.byKey(const Key('manual_set_remove_1')))
            .onPressed,
        isNotNull,
      );

      final removeSecond = find.byKey(const Key('manual_set_remove_1'));
      await Scrollable.ensureVisible(
        tester.element(removeSecond),
        alignment: 0.5,
      );
      await tester.pumpAndSettle();
      expect(tester.widget<IconButton>(removeSecond).onPressed, isNotNull);
      await tester.tap(removeSecond);
      await tester.pumpAndSettle();

      expect(find.text('Set 1'), findsOneWidget);
      expect(find.text('Set 2'), findsNothing);
      expect(find.byKey(const Key('manual_set_remove_0')), findsNothing);
      expect(
        tester
            .widget<Text>(
              find.byKey(const Key('manual_estimated_duration_value')),
            )
            .data,
        '~1m 40s',
      );
    },
  );

  testWidgets('manual logger enforces maxManualWorkoutSetCount (100 sets)', (
    tester,
  ) async {
    await _open(tester);
    await _openManualStrengthLogger(tester);

    final addSet = find.byKey(const Key('manual_add_set'));
    for (var count = 1; count < maxManualWorkoutSetCount; count++) {
      await tester.ensureVisible(addSet);
      await tester.pump();
      await tester.tap(addSet);
      await tester.pump();
    }

    expect(find.text('Set $maxManualWorkoutSetCount'), findsOneWidget);
    expect(find.byKey(const Key('manual_set_limit_note')), findsOneWidget);
    expect(tester.widget<OutlinedButton>(addSet).onPressed, isNull);
  });

  testWidgets('Today summary distinguishes strength and cardio records', (
    tester,
  ) async {
    final now = DateTime.now();
    final activityAt = DateTime(now.year, now.month, now.day, 10).toUtc();
    final strength = WorkoutSession(
      id: '123e4567-e89b-42d3-a456-426614174201',
      ownerId: cardioTestOwner,
      name: 'Upper Body Day',
      startedAt: activityAt,
      completedAt: activityAt,
      recordedDurationSeconds: 2400,
      isManualLog: true,
      status: WorkoutSessionStatus.completed,
    );
    final cardio = CardioActivity(
      id: '123e4567-e89b-42d3-a456-426614174202',
      ownerUserId: cardioTestOwner,
      activityType: CardioActivityType.running,
      activityAt: activityAt,
      durationSeconds: 1800,
      createdAt: activityAt,
      updatedAt: activityAt,
    );
    final dashboard = HomeDashboardRepository(
      currentUserId: () => cardioTestOwner,
      workouts: _HistorySummaryRepository([strength]),
      cardio: FakeCardioActivityRepository(initial: [cardio]),
    );
    addTearDown(dashboard.dispose);
    await _open(tester, dashboard: dashboard);
    await _openManualStrengthLogger(tester);

    expect(find.byKey(const Key('refresh_today_activity')), findsOneWidget);
    expect(find.text('Completed activities'), findsOneWidget);
    expect(find.text('Strength workouts'), findsOneWidget);
    expect(find.text('1'), findsWidgets);
    expect(find.text('Latest: Upper Body Day'), findsOneWidget);
    expect(find.text('Latest completed strength workout'), findsNothing);
    expect(find.text('Upper Body Day'), findsNothing);
    expect(find.text('Cardio activities'), findsOneWidget);
    expect(find.text('Running'), findsOneWidget);
    expect(find.text('1 activity · 30m'), findsOneWidget);
    expect(find.text('Recorded duration'), findsOneWidget);
    expect(find.text('Combined recorded duration'), findsOneWidget);
    expect(find.text('40m'), findsWidgets);
    expect(find.text('30m'), findsWidgets);
    expect(
      find.descendant(
        of: find.byKey(const Key('today_combined_duration_tile')),
        matching: find.text('1h 10m'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('today_weekly_bars')),
        matching: find.text('1h 10m'),
      ),
      findsOneWidget,
    );
    expect(
      find.text(
        'Recorded totals include cardio and active-timer or user-entered strength duration. Estimated strength duration is shown separately.',
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('manual set controls stack at narrow width and large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await _open(tester, textScale: 2);
    await _openManualStrengthLogger(tester);
    await _chooseManualExercise(tester);

    expect(find.byKey(const Key('manual_set_group_0')), findsOneWidget);
    expect(find.byKey(const Key('manual_add_set')), findsOneWidget);
    expect(find.byKey(const Key('manual_estimated_duration')), findsOneWidget);
    expect(
      find.byKey(const Key('manual_actual_duration_minutes')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Today summary shows an honest empty state when both sources are empty',
    (tester) async {
      final dashboard = HomeDashboardRepository(
        currentUserId: () => cardioTestOwner,
        workouts: _HistorySummaryRepository(const []),
        cardio: FakeCardioActivityRepository(),
      );
      addTearDown(dashboard.dispose);
      await _open(tester, dashboard: dashboard);
      await _openManualStrengthLogger(tester);

      expect(find.byKey(const Key('today_activity_empty')), findsOneWidget);
      expect(
        find.text(
          'No completed strength workouts or cardio activities recorded today.',
        ),
        findsOneWidget,
      );
      expect(find.text('Strength workouts'), findsNothing);
      expect(find.text('Cardio activities'), findsNothing);
      expect(find.text('Recorded duration'), findsNothing);
      expect(find.byKey(const Key('today_daily_bars')), findsNothing);
      expect(find.byKey(const Key('today_weekly_bars')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('activity summary stays readable on a narrow viewport', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final now = DateTime.now();
    final activityAt = DateTime(now.year, now.month, now.day, 10).toUtc();
    final strength = WorkoutSession(
      id: '123e4567-e89b-42d3-a456-426614174211',
      ownerId: cardioTestOwner,
      name: 'Morning Strength',
      startedAt: activityAt,
      completedAt: activityAt,
      recordedDurationSeconds: 1800,
      isManualLog: true,
      status: WorkoutSessionStatus.completed,
    );
    final cardio = CardioActivity(
      id: '123e4567-e89b-42d3-a456-426614174212',
      ownerUserId: cardioTestOwner,
      activityType: CardioActivityType.walking,
      activityAt: activityAt,
      durationSeconds: 1200,
      createdAt: activityAt,
      updatedAt: activityAt,
    );
    final dashboard = HomeDashboardRepository(
      currentUserId: () => cardioTestOwner,
      workouts: _HistorySummaryRepository([strength]),
      cardio: FakeCardioActivityRepository(initial: [cardio]),
    );
    addTearDown(dashboard.dispose);
    await _open(tester, dashboard: dashboard, textScale: 2);
    await tester.tap(find.text('Log Workout'));
    await tester.pumpAndSettle();

    final titleRect = tester.getRect(find.text('Today’s activity'));
    final reloadRect = tester.getRect(
      find.byKey(const Key('refresh_today_activity')),
    );
    expect(reloadRect.left, greaterThanOrEqualTo(titleRect.right - 1));
    expect(reloadRect.top, lessThan(titleRect.bottom));
    expect(find.text('Recorded duration'), findsOneWidget);
    expect(find.text('Today by activity'), findsOneWidget);
    expect(find.text('This week'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'reload button disables during loading with a single progress indicator',
    (tester) async {
      final gate = Completer<void>();
      final history = _GatedHistorySummaryRepository(gate: gate);
      final dashboard = HomeDashboardRepository(
        currentUserId: () => cardioTestOwner,
        workouts: history,
        cardio: FakeCardioActivityRepository(),
      );
      addTearDown(dashboard.dispose);

      await _open(tester, dashboard: dashboard);
      await tester.tap(find.text('Log Workout'));
      await tester.pump();
      await tester.pump();

      expect(find.byKey(const Key('today_activity_loading')), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      final loadingButton = tester.widget<IconButton>(
        find.byKey(const Key('refresh_today_activity')),
      );
      expect(loadingButton.onPressed, isNull);
      final callsWhileLoading = history.calls;
      await tester.tap(
        find.byKey(const Key('refresh_today_activity')),
        warnIfMissed: false,
      );
      await tester.pump();
      expect(history.calls, callsWhileLoading);

      gate.complete();
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('today_activity_loading')), findsNothing);
      final idleButton = tester.widget<IconButton>(
        find.byKey(const Key('refresh_today_activity')),
      );
      expect(idleButton.onPressed, isNotNull);
      await tester.tap(find.byKey(const Key('refresh_today_activity')));
      await tester.pumpAndSettle();
      expect(history.calls, greaterThan(callsWhileLoading));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'partial failure is not treated as an empty day and unavailable dashboard shows independent notices',
    (tester) async {
      final partialDashboard = HomeDashboardRepository(
        currentUserId: () => cardioTestOwner,
        workouts: _FailingHistorySummaryRepository(),
        cardio: FakeCardioActivityRepository(),
      );
      addTearDown(partialDashboard.dispose);
      await _open(tester, dashboard: partialDashboard);
      await _openManualStrengthLogger(tester);

      expect(find.byKey(const Key('today_activity_empty')), findsNothing);
      expect(
        find.byKey(const Key('today_activity_partial_error')),
        findsOneWidget,
      );
      expect(find.text('Unavailable'), findsWidgets);
      expect(find.byKey(const Key('today_weekly_bars')), findsOneWidget);
      expect(tester.takeException(), isNull);

      final unavailableDashboard = HomeDashboardRepository(
        currentUserId: () => null,
      );
      addTearDown(unavailableDashboard.dispose);
      await tester.pumpWidget(const SizedBox.shrink());
      await _open(tester, dashboard: unavailableDashboard);
      await _openManualStrengthLogger(tester);

      expect(
        find.byKey(const Key('today_activity_partial_error')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('today_activity_weekly_error')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('today_activity_partial_error')),
          matching: find.text('Retry'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('today_activity_weekly_error')),
          matching: find.text('Retry'),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Friday regression shows 10m combined recorded duration and discloses 14m estimated strength separately',
    (tester) async {
      final now = DateTime.now();
      final started = DateTime(now.year, now.month, now.day, 9).toUtc();
      final estimatedSessions = [
        for (var i = 0; i < 4; i++)
          WorkoutSession(
            id: '123e4567-e89b-42d3-a456-42661417480$i',
            ownerId: cardioTestOwner,
            name: 'Strength Exercise ${i + 1}',
            startedAt: started.add(Duration(minutes: i * 10)),
            completedAt: started.add(Duration(minutes: i * 10)),
            recordedDurationSeconds: 210,
            durationSource: WorkoutDurationSource.estimated,
            isManualLog: true,
            status: WorkoutSessionStatus.completed,
          ),
      ];
      final cardio = CardioActivity(
        id: '123e4567-e89b-42d3-a456-426614174899',
        ownerUserId: cardioTestOwner,
        activityType: CardioActivityType.running,
        activityAt: started.add(const Duration(hours: 1)),
        durationSeconds: 600,
        createdAt: started.add(const Duration(hours: 1)),
        updatedAt: started.add(const Duration(hours: 1)),
      );
      final dashboard = HomeDashboardRepository(
        currentUserId: () => cardioTestOwner,
        workouts: _HistorySummaryRepository(estimatedSessions),
        cardio: FakeCardioActivityRepository(initial: [cardio]),
      );
      addTearDown(dashboard.dispose);

      await _open(tester, dashboard: dashboard);
      await _openManualStrengthLogger(tester);

      final strengthTile = find.byKey(
        const Key('today_strength_duration_tile'),
      );
      final cardioTile = find.byKey(const Key('today_cardio_duration_tile'));
      final combinedTile = find.byKey(
        const Key('today_combined_duration_tile'),
      );
      expect(
        find.descendant(of: strengthTile, matching: find.text('Not recorded')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: strengthTile,
          matching: find.text('Est. ~14m (excluded)'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: cardioTile, matching: find.text('10m')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: combinedTile, matching: find.text('10m')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: combinedTile,
          matching: find.text('~14m est. strength excluded'),
        ),
        findsOneWidget,
      );
      expect(find.text('24m'), findsNothing);

      final dailyBars = find.byKey(const Key('today_daily_bars'));
      expect(
        find.descendant(of: dailyBars, matching: find.text('Est. ~14m')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: dailyBars, matching: find.text('Unavailable')),
        findsNothing,
      );

      final weeklyBars = find.byKey(const Key('today_weekly_bars'));
      expect(
        find.descendant(
          of: weeklyBars,
          matching: find.text('Estimated strength (excluded)'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: weeklyBars, matching: find.text('10m')),
        findsWidgets,
      );
      expect(
        find.descendant(of: weeklyBars, matching: find.text('~14m')),
        findsWidgets,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'estimated-only strength day is distinct from unavailable and empty states',
    (tester) async {
      final now = DateTime.now();
      final started = DateTime(now.year, now.month, now.day, 10).toUtc();
      final estimatedSessions = [
        for (var i = 0; i < 2; i++)
          WorkoutSession(
            id: '123e4567-e89b-42d3-a456-42661417481$i',
            ownerId: cardioTestOwner,
            name: 'Estimated Lift ${i + 1}',
            startedAt: started.add(Duration(minutes: i * 10)),
            completedAt: started.add(Duration(minutes: i * 10)),
            recordedDurationSeconds: 210,
            durationSource: WorkoutDurationSource.estimated,
            isManualLog: true,
            status: WorkoutSessionStatus.completed,
          ),
      ];
      final dashboard = HomeDashboardRepository(
        currentUserId: () => cardioTestOwner,
        workouts: _HistorySummaryRepository(estimatedSessions),
        cardio: FakeCardioActivityRepository(),
      );
      addTearDown(dashboard.dispose);

      await _open(tester, dashboard: dashboard);
      await _openManualStrengthLogger(tester);

      expect(find.byKey(const Key('today_activity_empty')), findsNothing);
      expect(find.text('Unavailable'), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(const Key('today_daily_bars')),
          matching: find.text('Est. ~7m'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('today_weekly_bars')),
          matching: find.text('~7m'),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'missing cardio source does not hide recorded strength duration',
    (tester) async {
      final now = DateTime.now();
      final started = DateTime(now.year, now.month, now.day, 8).toUtc();
      final strength = WorkoutSession(
        id: '123e4567-e89b-42d3-a456-426614174821',
        ownerId: cardioTestOwner,
        name: 'Recorded Strength',
        startedAt: started,
        completedAt: started.add(const Duration(minutes: 5)),
        recordedDurationSeconds: 300,
        durationSource: WorkoutDurationSource.userEntered,
        isManualLog: true,
        status: WorkoutSessionStatus.completed,
      );
      final dashboard = HomeDashboardRepository(
        currentUserId: () => cardioTestOwner,
        workouts: _HistorySummaryRepository([strength]),
      );
      addTearDown(dashboard.dispose);

      await _open(tester, dashboard: dashboard);
      await _openManualStrengthLogger(tester);

      final combinedTile = find.byKey(
        const Key('today_combined_duration_tile'),
      );
      expect(
        find.descendant(of: combinedTile, matching: find.text('5m')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: combinedTile,
          matching: find.text('Cardio unavailable'),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'medium viewport places combined recorded duration full width below strength and cardio',
    (tester) async {
      tester.view.physicalSize = const Size(480, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final now = DateTime.now();
      final activityAt = DateTime(now.year, now.month, now.day, 9).toUtc();
      final dashboard = HomeDashboardRepository(
        currentUserId: () => cardioTestOwner,
        workouts: _HistorySummaryRepository([
          WorkoutSession(
            id: '123e4567-e89b-42d3-a456-426614174221',
            ownerId: cardioTestOwner,
            name: 'Push Session',
            startedAt: activityAt,
            completedAt: activityAt,
            recordedDurationSeconds: 1800,
            isManualLog: true,
            status: WorkoutSessionStatus.completed,
          ),
        ]),
        cardio: FakeCardioActivityRepository(
          initial: [
            CardioActivity(
              id: '123e4567-e89b-42d3-a456-426614174222',
              ownerUserId: cardioTestOwner,
              activityType: CardioActivityType.outdoorCycling,
              activityAt: activityAt,
              durationSeconds: 900,
              createdAt: activityAt,
              updatedAt: activityAt,
            ),
          ],
        ),
      );
      addTearDown(dashboard.dispose);
      await _open(tester, dashboard: dashboard);
      await _openManualStrengthLogger(tester);

      final strengthLabelRect = tester.getRect(find.text('Strength').first);
      final cardioLabelRect = tester.getRect(find.text('Cardio').first);
      final combinedLabelRect = tester.getRect(
        find.text('Combined recorded duration'),
      );
      expect(strengthLabelRect.top, closeTo(cardioLabelRect.top, 2));
      expect(cardioLabelRect.left, greaterThan(strengthLabelRect.right));
      expect(combinedLabelRect.top, greaterThan(strengthLabelRect.bottom));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('shows the complete offline catalog and all categories', (
    tester,
  ) async {
    await _open(tester);

    expect(find.text('Exercise Library'), findsOneWidget);
    expect(find.text('56 built-in offline · 0 custom'), findsOneWidget);
    expect(find.text('56 exercises'), findsOneWidget);
    expect(find.text('Barbell Bench Press'), findsOneWidget);
    expect(find.text('Built-in'), findsNothing);
    for (final category in const [
      'all',
      'chest',
      'back',
      'shoulders',
      'biceps',
      'triceps',
      'forearms',
      'legs',
      'glutes',
      'calves',
      'core',
      'cardio',
      'full_body',
    ]) {
      expect(find.byKey(Key('exercise_category_$category')), findsOneWidget);
    }
  });

  testWidgets('exercise rows surface the catalog description and metadata', (
    tester,
  ) async {
    await _open(tester);
    final row = find.byKey(const Key('exercise_item_barbell_bench_press'));
    expect(
      find.descendant(
        of: row,
        matching: find.text(
          'A horizontal press using a barbell to train the chest.',
        ),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: row, matching: find.text('Targets Chest')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: row, matching: find.text('Intermediate')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: row, matching: find.text('Barbell, Bench')),
      findsOneWidget,
    );
  });

  testWidgets(
    'searches exercise names case-insensitively and trims whitespace',
    (tester) async {
      await _open(tester);
      await tester.enterText(
        find.byKey(const Key('exercise_search_field')),
        '  bArBeLl cUrL  ',
      );
      await tester.pumpAndSettle();

      expect(find.text('1 exercise'), findsOneWidget);
      expect(
        find.byKey(const Key('exercise_name_barbell_curl')),
        findsOneWidget,
      );
      expect(find.text('Barbell Bench Press'), findsNothing);
    },
  );

  testWidgets('searches primary muscles and equipment', (tester) async {
    await _open(tester);
    await tester.enterText(
      find.byKey(const Key('exercise_search_field')),
      'Brachialis',
    );
    await tester.pumpAndSettle();
    expect(find.text('5 exercises'), findsOneWidget);
    await _scrollLibraryUntilVisible(
      tester,
      find.byKey(const Key('exercise_name_hammer_curl')),
    );
    expect(find.text('Hammer Curl'), findsOneWidget);

    await _scrollLibraryUntilVisible(
      tester,
      find.byKey(const Key('exercise_search_field')),
    );
    await tester.enterText(
      find.byKey(const Key('exercise_search_field')),
      'Lats',
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('exercises'), findsWidgets);
    await _scrollLibraryUntilVisible(
      tester,
      find.byKey(const Key('exercise_name_lat_pulldown')),
    );
    expect(find.text('Lat Pulldown'), findsOneWidget);

    await _scrollLibraryUntilVisible(
      tester,
      find.byKey(const Key('exercise_search_field')),
    );

    await tester.enterText(
      find.byKey(const Key('exercise_search_field')),
      'hip-hinged row',
    );
    await tester.pumpAndSettle();
    expect(find.text('Barbell Bent-Over Row'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('exercise_search_field')),
      'Cable Machine',
    );
    await tester.pumpAndSettle();
    tester.testTextInput.hide();
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('exercise_library_result_count')),
      findsOneWidget,
    );
    expect(find.text('1 exercise'), findsNothing);
    expect(find.textContaining('exercises'), findsWidgets);
    final latPulldown = find.byKey(
      const Key('exercise_name_lat_pulldown'),
      skipOffstage: false,
    );
    await tester.ensureVisible(latPulldown);
    await tester.pumpAndSettle();
    expect(latPulldown, findsOneWidget);
    expect(tester.widget<Text>(latPulldown).data, 'Lat Pulldown');
  });

  testWidgets('category filters update results and selected chip state', (
    tester,
  ) async {
    await _open(tester);
    final legsChip = tester.widget<FilterChip>(
      find.byKey(const Key('exercise_category_legs')),
    );
    expect(legsChip.selected, isFalse);
    await tester.ensureVisible(find.byKey(const Key('exercise_category_legs')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('exercise_category_legs')));
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<FilterChip>(find.byKey(const Key('exercise_category_legs')))
          .selected,
      isTrue,
    );
    expect(find.text('5 exercises'), findsOneWidget);
    expect(find.text('Leg Press'), findsOneWidget);
    expect(find.text('Barbell Curl'), findsNothing);
    await tester.ensureVisible(find.byKey(const Key('exercise_category_all')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('exercise_category_all')));
    await tester.pumpAndSettle();
    expect(find.text('56 exercises'), findsOneWidget);
  });

  testWidgets(
    'tapping a selected category chip deselects back to All and switches cleanly',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        await _open(tester);
        final allChip = find.byKey(const Key('exercise_category_all'));
        final legsChip = find.byKey(const Key('exercise_category_legs'));
        final chestChip = find.byKey(const Key('exercise_category_chest'));
        final resultCount = find.byKey(
          const Key('exercise_library_result_count'),
        );

        expect(tester.widget<FilterChip>(allChip).selected, isTrue);
        expect(tester.widget<FilterChip>(legsChip).selected, isFalse);
        expect(
          tester.getSemantics(allChip).flagsCollection.isSelected.name,
          'isTrue',
        );
        expect(
          tester.getSemantics(legsChip).flagsCollection.isSelected.name,
          'isFalse',
        );
        expect(tester.widget<Text>(resultCount).data, '56 exercises');

        // Select Legs.
        await tester.ensureVisible(legsChip);
        await tester.pumpAndSettle();
        await tester.tap(legsChip);
        await tester.pumpAndSettle();

        expect(tester.widget<FilterChip>(legsChip).selected, isTrue);
        expect(tester.widget<FilterChip>(allChip).selected, isFalse);
        expect(
          tester.getSemantics(legsChip).flagsCollection.isSelected.name,
          'isTrue',
        );
        expect(
          tester.getSemantics(allChip).flagsCollection.isSelected.name,
          'isFalse',
        );
        expect(tester.widget<Text>(resultCount).data, '5 exercises');
        expect(find.text('Leg Press'), findsOneWidget);
        expect(find.text('Barbell Bench Press'), findsNothing);

        // Switch directly to Chest.
        await tester.ensureVisible(chestChip);
        await tester.pumpAndSettle();
        await tester.tap(chestChip);
        await tester.pumpAndSettle();

        expect(tester.widget<FilterChip>(chestChip).selected, isTrue);
        expect(tester.widget<FilterChip>(legsChip).selected, isFalse);
        expect(tester.widget<FilterChip>(allChip).selected, isFalse);
        expect(
          tester.getSemantics(chestChip).flagsCollection.isSelected.name,
          'isTrue',
        );
        expect(
          tester.getSemantics(legsChip).flagsCollection.isSelected.name,
          'isFalse',
        );
        expect(tester.widget<Text>(resultCount).data, '7 exercises');
        expect(find.text('Barbell Bench Press'), findsOneWidget);
        expect(find.text('Leg Press'), findsNothing);

        // Tap already-selected Chest again to deselect back to All.
        await tester.tap(chestChip);
        await tester.pumpAndSettle();

        expect(tester.widget<FilterChip>(chestChip).selected, isFalse);
        expect(tester.widget<FilterChip>(allChip).selected, isTrue);
        expect(
          tester.getSemantics(chestChip).flagsCollection.isSelected.name,
          'isFalse',
        );
        expect(
          tester.getSemantics(allChip).flagsCollection.isSelected.name,
          'isTrue',
        );
        expect(tester.widget<Text>(resultCount).data, '56 exercises');
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'search persists across category toggle and clearing search preserves category',
    (tester) async {
      await _open(tester);
      final search = find.byKey(const Key('exercise_search_field'));
      final allChip = find.byKey(const Key('exercise_category_all'));
      final chestChip = find.byKey(const Key('exercise_category_chest'));
      final bicepsChip = find.byKey(const Key('exercise_category_biceps'));
      final resultCount = find.byKey(
        const Key('exercise_library_result_count'),
      );

      await tester.enterText(search, 'cable');
      await tester.pumpAndSettle();
      tester.testTextInput.hide();
      await tester.pumpAndSettle();
      final unfilteredCableText = tester.widget<Text>(resultCount).data!;
      final unfilteredCableCount = int.parse(
        unfilteredCableText.split(' ').first,
      );
      expect(unfilteredCableCount, greaterThan(2));

      // Select Chest while keeping search query active.
      await tester.ensureVisible(chestChip);
      await tester.pumpAndSettle();
      await tester.tap(chestChip);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(search).controller!.text, 'cable');
      expect(tester.widget<FilterChip>(chestChip).selected, isTrue);
      expect(tester.widget<Text>(resultCount).data, '1 exercise');
      expect(find.text('Cable Chest Fly'), findsOneWidget);
      expect(find.text('Cable Biceps Curl'), findsNothing);

      // Switch to Biceps while keeping search query active.
      await tester.ensureVisible(bicepsChip);
      await tester.pumpAndSettle();
      await tester.tap(bicepsChip);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(search).controller!.text, 'cable');
      expect(tester.widget<FilterChip>(bicepsChip).selected, isTrue);
      expect(tester.widget<FilterChip>(chestChip).selected, isFalse);
      expect(tester.widget<Text>(resultCount).data, '1 exercise');
      expect(find.text('Cable Biceps Curl'), findsOneWidget);
      expect(find.text('Cable Chest Fly'), findsNothing);

      // Toggle off Biceps: returns to All while keeping search text active.
      await tester.tap(bicepsChip);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(search).controller!.text, 'cable');
      expect(tester.widget<FilterChip>(bicepsChip).selected, isFalse);
      expect(tester.widget<FilterChip>(allChip).selected, isTrue);
      expect(tester.widget<Text>(resultCount).data, unfilteredCableText);

      // Re-select Biceps, then clear search: Biceps remains selected.
      await tester.tap(bicepsChip);
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(resultCount).data, '1 exercise');
      await tester.ensureVisible(
        find.byKey(const Key('exercise_search_clear')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('exercise_search_clear')));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(search).controller!.text, isEmpty);
      expect(tester.widget<FilterChip>(bicepsChip).selected, isTrue);
      expect(tester.widget<FilterChip>(allChip).selected, isFalse);
      expect(tester.widget<Text>(resultCount).data, '5 exercises');
      expect(find.text('Barbell Curl'), findsOneWidget);
      expect(find.text('Cable Chest Fly'), findsNothing);
    },
  );

  testWidgets(
    'cached filtered results invalidate when custom exercises refresh',
    (tester) async {
      final repo = _ControlledExerciseRepository(
        customQueue: [
          Future.value(const ExerciseRepositorySuccess(<Exercise>[])),
          Future.value(
            ExerciseRepositorySuccess(<Exercise>[
              _testCustomExercise(
                id: '223e4567-e89b-42d3-a456-426614174088',
                name: 'Custom Spider Curl',
              ),
            ]),
          ),
        ],
      );
      var refreshVersion = 0;
      late StateSetter updateHost;

      await tester.pumpWidget(
        CardioRepositoryScope(
          repository: FakeCardioActivityRepository(),
          child: ExerciseRepositoryScope(
            repository: repo,
            child: _reducedMotionApp(
              MaterialApp(
                theme: AppTheme.light,
                home: Scaffold(
                  body: StatefulBuilder(
                    builder: (context, setHostState) {
                      updateHost = setHostState;
                      return WorkoutsPage(refreshVersion: refreshVersion);
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final search = find.byKey(const Key('exercise_search_field'));
      final bicepsChip = find.byKey(const Key('exercise_category_biceps'));
      final resultCount = find.byKey(
        const Key('exercise_library_result_count'),
      );

      await tester.enterText(search, 'spider');
      await tester.pumpAndSettle();
      await tester.ensureVisible(bicepsChip);
      await tester.pumpAndSettle();
      await tester.tap(bicepsChip);
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(resultCount).data, '0 exercises');

      updateHost(() => refreshVersion++);
      await tester.pumpAndSettle();

      expect(tester.widget<Text>(resultCount).data, '1 exercise');
      expect(find.text('Custom Spider Curl'), findsOneWidget);
      expect(tester.widget<FilterChip>(bicepsChip).selected, isTrue);
      expect(tester.widget<TextField>(search).controller!.text, 'spider');
    },
  );

  testWidgets('search and category filters combine without clearing query', (
    tester,
  ) async {
    await _open(tester);
    final search = find.byKey(const Key('exercise_search_field'));
    await tester.enterText(search, 'curl');
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const Key('exercise_category_biceps')),
    );
    await tester.tap(find.byKey(const Key('exercise_category_biceps')));
    await tester.pumpAndSettle();

    await tester.drag(
      find.byKey(const Key('exercise_library_scroll')),
      const Offset(0, 500),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(search).controller!.text, 'curl');
    expect(find.text('5 exercises'), findsOneWidget);
    expect(find.text('Barbell Curl'), findsOneWidget);
    expect(find.text('Cable Chest Fly'), findsNothing);
  });

  testWidgets('clear search and empty-result state offer useful recovery', (
    tester,
  ) async {
    await _open(tester);
    final search = find.byKey(const Key('exercise_search_field'));
    await tester.enterText(search, 'not an exercise');
    await tester.pumpAndSettle();
    expect(find.textContaining('No exercises match'), findsOneWidget);
    expect(find.byKey(const Key('exercise_search_clear')), findsOneWidget);
    await tester.tap(find.byKey(const Key('exercise_search_clear')));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(search).controller!.text, isEmpty);
    expect(find.text('56 exercises'), findsOneWidget);
  });

  testWidgets('exercise card exposes a selection callback', (tester) async {
    Exercise? selected;
    await _open(
      tester,
      onExerciseSelected: (exercise) async {
        selected = exercise;
        return null;
      },
    );
    await tester.tap(
      find.byKey(const Key('exercise_item_barbell_bench_press')),
    );
    expect(selected?.name, 'Barbell Bench Press');
  });

  testWidgets(
    'Log Workout uses inline cardio mode, removes separate cardio card, and preserves library filters',
    (tester) async {
      await tester.pumpWidget(
        CardioRepositoryScope(
          repository: FakeCardioActivityRepository(),
          child: ExerciseRepositoryScope(
            repository: const LocalExerciseRepository(),
            child: _reducedMotionApp(
              MaterialApp(
                theme: AppTheme.light,
                home: Scaffold(body: WorkoutsPage()),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final search = find.byKey(const Key('exercise_search_field'));
      await tester.enterText(search, 'curl');
      await tester.pumpAndSettle();
      final biceps = find.byKey(const Key('exercise_category_biceps'));
      await tester.ensureVisible(biceps);
      await tester.tap(biceps);
      await tester.pumpAndSettle();
      tester.testTextInput.hide();
      await tester.pumpAndSettle();
      await tester.drag(
        find.byKey(const Key('exercise_library_scroll')),
        const Offset(0, 240),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Log Workout'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Log Workout'));
      await tester.pumpAndSettle();
      expect(find.text('Strength exercise'), findsOneWidget);
      expect(find.byKey(const Key('open_cardio_logging')), findsNothing);
      expect(find.text('Log cardio activity'), findsNothing);

      await _switchLogMode(tester, 'Cardio');
      expect(find.text('Cardio activity'), findsOneWidget);
      expect(find.text('Cardio Activity'), findsOneWidget);
      expect(find.byKey(const Key('inline_cardio_exercise')), findsNothing);
      expect(
        find.byKey(const Key('inline_cardio_activity_type')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('save_inline_cardio')), findsOneWidget);

      await _switchLogMode(tester, 'Strength');
      expect(find.text('Strength exercise'), findsOneWidget);

      final library = find.descendant(
        of: find.byKey(const Key('workout_section_switcher')),
        matching: find.text('Library'),
      );
      await tester.ensureVisible(library);
      await tester.pumpAndSettle();
      await tester.tap(library);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(search).controller!.text, 'curl');
      expect(tester.widget<FilterChip>(biceps).selected, isTrue);
      expect(find.text('Barbell Curl'), findsOneWidget);
    },
  );

  testWidgets(
    'mode toggle defaults to Strength and preserves entered values across switches',
    (tester) async {
      final sessions = _ManualSessionRepository();
      final cardio = FakeCardioActivityRepository();
      await _open(tester, sessions: sessions, cardio: cardio);
      await _openManualStrengthLogger(tester);

      expect(find.text('Strength exercise'), findsOneWidget);
      expect(
        find.byKey(const Key('inline_cardio_activity_type')),
        findsNothing,
      );

      await tester.enterText(find.byKey(const Key('manual_set_reps_0')), '12');
      await tester.enterText(
        find.byKey(const Key('manual_set_weight_0')),
        '50',
      );

      await _switchLogMode(tester, 'Cardio');
      expect(find.text('Cardio activity'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('inline_cardio_duration_minutes')),
        '25',
      );
      await tester.enterText(
        find.byKey(const Key('inline_cardio_notes')),
        'Steady',
      );

      await _switchLogMode(tester, 'Strength');
      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('manual_set_reps_0')))
            .controller!
            .text,
        '12',
      );
      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('manual_set_weight_0')))
            .controller!
            .text,
        '50',
      );

      await _switchLogMode(tester, 'Cardio');
      expect(
        tester
            .widget<TextFormField>(
              find.byKey(const Key('inline_cardio_duration_minutes')),
            )
            .controller!
            .text,
        '25',
      );
      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('inline_cardio_notes')))
            .controller!
            .text,
        'Steady',
      );
      expect(sessions.saveCalls, 0);
      expect(cardio.createCalls, 0);
    },
  );

  testWidgets(
    'inline cardio lists all supported activity types and validates required duration',
    (tester) async {
      final cardio = FakeCardioActivityRepository();
      await _open(tester, cardio: cardio);
      await _openManualStrengthLogger(tester);
      await _switchLogMode(tester, 'Cardio');

      for (final type in CardioActivityTypes.all) {
        await _selectUnifiedCardioActivity(tester, type.label);
      }
      expect(CardioActivityTypes.all.length, 12);

      // Default 0h 0m 0s is rejected.
      final saveButton = find.byKey(const Key('save_inline_cardio'));
      await tester.ensureVisible(saveButton);
      await tester.pumpAndSettle();
      await tester.tap(saveButton);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('inline_cardio_duration_error')),
        findsOneWidget,
      );
      expect(find.text('Enter a positive duration.'), findsOneWidget);
      expect(cardio.createCalls, 0);

      // Out-of-range minutes/seconds rejected.
      await tester.enterText(
        find.byKey(const Key('inline_cardio_duration_minutes')),
        '75',
      );
      await tester.tap(saveButton);
      await tester.pumpAndSettle();
      expect(find.text('Use 0 to 59 minutes.'), findsOneWidget);
      expect(cardio.createCalls, 0);
    },
  );

  testWidgets(
    'inline cardio saves without forcing optional distance or calories',
    (tester) async {
      final cardio = FakeCardioActivityRepository();
      await _open(tester, cardio: cardio);
      await _openManualStrengthLogger(tester);
      await _switchLogMode(tester, 'Cardio');

      await _selectUnifiedCardioActivity(
        tester,
        CardioActivityType.jumpRope.label,
      );

      final minutesField = find.byKey(
        const Key('inline_cardio_duration_minutes'),
      );
      await tester.ensureVisible(minutesField);
      await tester.enterText(minutesField, '15');
      final secondsField = find.byKey(
        const Key('inline_cardio_duration_seconds'),
      );
      await tester.ensureVisible(secondsField);
      await tester.enterText(secondsField, '30');

      final saveButton = find.byKey(const Key('save_inline_cardio'));
      await tester.ensureVisible(saveButton);
      await tester.pumpAndSettle();
      await tester.tap(saveButton);
      await tester.pumpAndSettle();

      expect(cardio.createCalls, 1);
      final saved = cardio.activities.single;
      expect(saved.activityType, CardioActivityType.jumpRope);
      expect(saved.exerciseReference?.isCustom, isFalse);
      expect(saved.exerciseReference?.exerciseId, 'jump_rope');
      expect(saved.exerciseNameSnapshot, 'Jump Rope');
      expect(saved.durationSeconds, 930);
      expect(saved.distanceKm, isNull);
      expect(saved.caloriesBurnedKcal, isNull);
      expect(saved.title, isNull);
      expect(saved.notes, isNull);
    },
  );

  testWidgets(
    'inline cardio saves activity, resets form, and refreshes Today\'s Activity summaries',
    (tester) async {
      final cardio = FakeCardioActivityRepository();
      final dashboard = HomeDashboardRepository(
        currentUserId: () => cardioTestOwner,
        workouts: _HistorySummaryRepository(const []),
        cardio: cardio,
      );
      addTearDown(dashboard.dispose);
      await _open(tester, cardio: cardio, dashboard: dashboard);
      await _openManualStrengthLogger(tester);
      expect(find.byKey(const Key('today_activity_empty')), findsOneWidget);
      final analyticsCallsBeforeSave = cardio.analyticsCalls;

      await _switchLogMode(tester, 'Cardio');
      await _selectUnifiedCardioActivity(
        tester,
        CardioActivityType.swimming.label,
      );
      for (final entry in {
        'inline_cardio_duration_hours': '1',
        'inline_cardio_duration_minutes': '5',
        'inline_cardio_duration_seconds': '10',
        'inline_cardio_calories': '420',
        'inline_cardio_distance_km': '2.5',
        'inline_cardio_title': 'Lap swim',
        'inline_cardio_notes': 'Felt smooth',
      }.entries) {
        final field = find.byKey(Key(entry.key));
        await tester.ensureVisible(field);
        await tester.enterText(field, entry.value);
      }

      final saveButton = find.byKey(const Key('save_inline_cardio'));
      await tester.ensureVisible(saveButton);
      await tester.pumpAndSettle();
      await tester.tap(saveButton);
      await tester.pumpAndSettle();

      expect(cardio.createCalls, 1);
      final saved = cardio.activities.single;
      expect(saved.activityType, CardioActivityType.swimming);
      expect(saved.exerciseReference, isNull);
      expect(saved.exerciseNameSnapshot, isNull);
      expect(saved.durationSeconds, 3910);
      expect(saved.caloriesBurnedKcal, 420);
      expect(saved.distanceKm, 2.5);
      expect(saved.title, 'Lap swim');
      expect(saved.notes, 'Felt smooth');
      expect(
        find.text('Cardio activity logged · Swimming (1h 5m 10s)'),
        findsOneWidget,
      );

      // Form resets to Running and default empty/zero fields.
      expect(
        tester
            .widget<DropdownButtonFormField<String>>(
              find.byKey(const Key('inline_cardio_activity_type')),
            )
            .initialValue,
        'type:running',
      );
      expect(
        tester
            .widget<TextFormField>(
              find.byKey(const Key('inline_cardio_duration_hours')),
            )
            .controller!
            .text,
        '0',
      );
      expect(
        tester
            .widget<TextFormField>(
              find.byKey(const Key('inline_cardio_duration_minutes')),
            )
            .controller!
            .text,
        '0',
      );
      expect(
        tester
            .widget<TextFormField>(
              find.byKey(const Key('inline_cardio_duration_seconds')),
            )
            .controller!
            .text,
        '0',
      );
      expect(
        tester
            .widget<TextFormField>(
              find.byKey(const Key('inline_cardio_calories')),
            )
            .controller!
            .text,
        isEmpty,
      );
      expect(
        tester
            .widget<TextFormField>(
              find.byKey(const Key('inline_cardio_distance_km')),
            )
            .controller!
            .text,
        isEmpty,
      );
      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('inline_cardio_title')))
            .controller!
            .text,
        isEmpty,
      );
      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('inline_cardio_notes')))
            .controller!
            .text,
        isEmpty,
      );

      // Today's Activity refreshed.
      expect(cardio.analyticsCalls, greaterThan(analyticsCallsBeforeSave));
      expect(find.byKey(const Key('today_activity_empty')), findsNothing);
    },
  );

  testWidgets(
    'inline cardio failed save retains entered values and shows error',
    (tester) async {
      final cardio = FakeCardioActivityRepository()
        ..createFailure = CardioFailureKind.unavailable;
      await _open(tester, cardio: cardio);
      await _openManualStrengthLogger(tester);
      await _switchLogMode(tester, 'Cardio');

      for (final entry in {
        'inline_cardio_duration_minutes': '30',
        'inline_cardio_calories': '280',
        'inline_cardio_distance_km': '4.2',
        'inline_cardio_notes': 'Keep me on retry',
      }.entries) {
        final field = find.byKey(Key(entry.key));
        await tester.ensureVisible(field);
        await tester.enterText(field, entry.value);
      }

      final saveButton = find.byKey(const Key('save_inline_cardio'));
      await tester.ensureVisible(saveButton);
      await tester.pumpAndSettle();
      await tester.tap(saveButton);
      await tester.pumpAndSettle();

      expect(cardio.createCalls, 1);
      expect(cardio.activities, isEmpty);
      expect(find.byKey(const Key('inline_cardio_error')), findsOneWidget);
      expect(
        tester
            .widget<TextFormField>(
              find.byKey(const Key('inline_cardio_duration_minutes')),
            )
            .controller!
            .text,
        '30',
      );
      expect(
        tester
            .widget<TextFormField>(
              find.byKey(const Key('inline_cardio_calories')),
            )
            .controller!
            .text,
        '280',
      );
      expect(
        tester
            .widget<TextFormField>(
              find.byKey(const Key('inline_cardio_distance_km')),
            )
            .controller!
            .text,
        '4.2',
      );
      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('inline_cardio_notes')))
            .controller!
            .text,
        'Keep me on retry',
      );
    },
  );

  testWidgets(
    'inline cardio prevents duplicate submissions while save is in flight',
    (tester) async {
      final gate = Completer<void>();
      final cardio = FakeCardioActivityRepository()..createGate = gate;
      await _open(tester, cardio: cardio);
      await _openManualStrengthLogger(tester);
      await _switchLogMode(tester, 'Cardio');

      await tester.enterText(
        find.byKey(const Key('inline_cardio_duration_minutes')),
        '20',
      );
      final saveButton = find.byKey(const Key('save_inline_cardio'));
      await tester.ensureVisible(saveButton);
      await tester.pumpAndSettle();
      await tester.tap(saveButton);
      await tester.pump();
      await tester.tap(saveButton, warnIfMissed: false);
      await tester.pump();

      expect(cardio.createCalls, 1);
      gate.complete();
      await tester.pumpAndSettle();
      expect(cardio.createCalls, 1);
      expect(cardio.activities.length, 1);
    },
  );

  testWidgets(
    'inline cardio shows unavailable state when repository is missing',
    (tester) async {
      await _open(tester, cardio: null);
      await _openManualStrengthLogger(tester);
      await _switchLogMode(tester, 'Cardio');

      expect(
        find.byKey(const Key('inline_cardio_unavailable')),
        findsOneWidget,
      );
      expect(
        find.text(
          'Cardio logging is unavailable until services are configured.',
        ),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const Key('save_inline_cardio')),
        warnIfMissed: false,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'strength mode distinguishes custom and duplicate-name exercises and saves stable reference',
    (tester) async {
      final gateway = _ConfigurableLibraryGateway(
        rows: [
          _customExerciseRow(
            id: '223e4567-e89b-42d3-a456-426614174011',
            name: 'Barbell Bench Press',
            categoryId: 'chest',
            type: 'strength',
          ),
        ],
      );
      final repository = LocalExerciseRepository(customGateway: gateway);
      final sessions = _ManualSessionRepository();
      await _open(tester, repository: repository, sessions: sessions);
      await _openManualStrengthLogger(tester);

      final bodyPart = find.byKey(const Key('manual_body_part'));
      await tester.ensureVisible(bodyPart);
      await tester.pumpAndSettle();
      await tester.tap(bodyPart);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Chest').last);
      await tester.pumpAndSettle();

      final exerciseField = find.byKey(const Key('manual_exercise'));
      await tester.ensureVisible(exerciseField);
      await tester.pumpAndSettle();
      await tester.tap(exerciseField);
      await tester.pumpAndSettle();

      // Both built-in and custom Barbell Bench Press appear as distinct entries.
      expect(find.text('Barbell Bench Press'), findsNWidgets(2));
      expect(find.text('Built-in'), findsWidgets);
      expect(find.text('Custom'), findsWidgets);

      // Select the custom entry (rendered after built-ins).
      await tester.tap(find.text('Barbell Bench Press').last);
      await tester.pumpAndSettle();
      expect(find.text('Custom exercise from your library'), findsOneWidget);

      final loadBasis = find.byKey(const Key('manual_load_basis'));
      await tester.ensureVisible(loadBasis);
      await tester.pumpAndSettle();
      await tester.tap(loadBasis);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Total').last);
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('manual_set_reps_0')), '10');
      await tester.enterText(
        find.byKey(const Key('manual_set_weight_0')),
        '60',
      );
      final save = find.byKey(const Key('save_manual_workout'));
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();

      expect(sessions.saveCalls, 1);
      final draft = sessions.savedDraft!;
      expect(draft.exercise.isCustom, isTrue);
      expect(draft.exercise.exerciseId, '223e4567-e89b-42d3-a456-426614174011');
      expect(draft.exercise.ownerUserId, cardioTestOwner);
      expect(draft.exerciseName, 'Barbell Bench Press');
      final savedSet = draft.sets.single;
      expect(savedSet.repetitions, 10);
      expect(savedSet.loadType, WorkoutLoadType.mass);
      expect(savedSet.loadValue, 60);
      expect(savedSet.loadUnit, WorkoutLoadUnit.kg);
      expect(savedSet.loadBasis, WorkoutLoadBasis.total);
      expect(savedSet.weightKg, 60);
    },
  );

  testWidgets(
    'log workout surfaces custom exercise load failure and retries reliably',
    (tester) async {
      final gateway = _ConfigurableLibraryGateway(
        failReads: true,
        rows: [
          _customExerciseRow(
            id: '223e4567-e89b-42d3-a456-426614174012',
            name: 'Incline Ring Row',
            categoryId: 'back',
            type: 'strength',
          ),
          _customExerciseRow(
            id: '223e4567-e89b-42d3-a456-426614174013',
            name: 'Assault Air Bike',
            categoryId: 'cardio',
            type: 'cardio',
          ),
        ],
      );
      final repository = LocalExerciseRepository(customGateway: gateway);
      await _open(tester, repository: repository);
      await _openManualStrengthLogger(tester);

      expect(
        find.byKey(const Key('workout_log_custom_exercise_error')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('workout_log_custom_exercise_retry')),
        findsOneWidget,
      );

      // Retry succeeds and custom exercises appear in Strength and Cardio.
      gateway.failReads = false;
      final retryButton = find.byKey(
        const Key('workout_log_custom_exercise_retry'),
      );
      await _scrollLoggingAndTap(tester, retryButton);
      expect(
        find.byKey(const Key('workout_log_custom_exercise_error')),
        findsNothing,
      );

      final exerciseField = find.byKey(const Key('manual_exercise'));
      await _scrollLoggingAndTap(tester, exerciseField);
      final menuScrollable = find.descendant(
        of: find.byType(ListView),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Scrollable &&
              widget.axisDirection == AxisDirection.down,
        ),
      );
      expect(menuScrollable, findsOneWidget);
      final inclineRingRow = find.text('Incline Ring Row');
      await tester.scrollUntilVisible(
        inclineRingRow,
        200,
        scrollable: menuScrollable,
      );
      await tester.pumpAndSettle();
      expect(inclineRingRow, findsOneWidget);
      await Scrollable.ensureVisible(
        tester.element(inclineRingRow),
        alignment: 0.5,
      );
      await tester.pumpAndSettle();
      expect(find.text('Assault Air Bike'), findsNothing);
      await tester.tap(inclineRingRow);
      await tester.pumpAndSettle();

      await _switchLogMode(tester, 'Cardio');
      final cardioActivityField = find.byKey(
        const Key('inline_cardio_activity_type'),
      );
      await _scrollLoggingAndTap(tester, cardioActivityField);
      final cardioMenuScrollable = find.descendant(
        of: find.byType(ListView),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Scrollable &&
              widget.axisDirection == AxisDirection.down,
        ),
      );
      expect(cardioMenuScrollable, findsOneWidget);
      final airBike = find.descendant(
        of: find.byType(ListView),
        matching: find.text('Assault Air Bike'),
      );
      if (airBike.evaluate().isEmpty) {
        await tester.scrollUntilVisible(
          airBike,
          200,
          scrollable: cardioMenuScrollable,
        );
        await tester.pumpAndSettle();
      }
      expect(airBike, findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(ListView),
          matching: find.text('Incline Ring Row'),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byType(ListView),
          matching: find.text('Barbell Bench Press'),
        ),
        findsNothing,
      );
    },
  );

  testWidgets(
    'cardio mode links built-in and custom library exercises and preserves unlinked quick log',
    (tester) async {
      final gateway = _ConfigurableLibraryGateway(
        rows: [
          _customExerciseRow(
            id: '223e4567-e89b-42d3-a456-426614174014',
            name: 'Ski Erg Intervals',
            categoryId: 'cardio',
            type: 'cardio',
          ),
        ],
      );
      final repository = LocalExerciseRepository(customGateway: gateway);
      final cardio = FakeCardioActivityRepository();
      await _open(tester, repository: repository, cardio: cardio);
      await _openManualStrengthLogger(tester);
      await _switchLogMode(tester, 'Cardio');

      expect(find.byKey(const Key('inline_cardio_exercise')), findsNothing);
      expect(find.text('Cardio Activity'), findsOneWidget);

      // 1. Select canonical built-in cardio option -> maps activity type & saves built-in reference.
      await _selectUnifiedCardioActivity(
        tester,
        CardioActivityType.stationaryCycling.label,
      );
      expect(
        find.text('Built-in library exercise · "Stationary Bike".'),
        findsOneWidget,
      );
      await tester.enterText(
        find.byKey(const Key('inline_cardio_duration_minutes')),
        '20',
      );
      final saveButton = find.byKey(const Key('save_inline_cardio'));
      await tester.ensureVisible(saveButton);
      await tester.pumpAndSettle();
      await tester.tap(saveButton);
      await tester.pumpAndSettle();

      expect(cardio.activities, hasLength(1));
      final builtInSaved = cardio.activities.last;
      expect(builtInSaved.activityType, CardioActivityType.stationaryCycling);
      expect(builtInSaved.exerciseReference?.isCustom, isFalse);
      expect(builtInSaved.exerciseReference?.exerciseId, 'stationary_bike');
      expect(builtInSaved.exerciseNameSnapshot, 'Stationary Bike');

      // 2. Select custom cardio exercise -> saves custom reference, ownerUserId, and snapshot.
      await _selectUnifiedCardioActivity(tester, 'Ski Erg Intervals');
      expect(
        find.text('Custom library exercise · "Ski Erg Intervals".'),
        findsOneWidget,
      );
      await tester.enterText(
        find.byKey(const Key('inline_cardio_duration_minutes')),
        '15',
      );
      await tester.ensureVisible(saveButton);
      await tester.pumpAndSettle();
      await tester.tap(saveButton);
      await tester.pumpAndSettle();

      expect(cardio.activities, hasLength(2));
      final customSaved = cardio.activities.last;
      expect(customSaved.activityType, CardioActivityType.other);
      expect(customSaved.exerciseReference?.isCustom, isTrue);
      expect(
        customSaved.exerciseReference?.exerciseId,
        '223e4567-e89b-42d3-a456-426614174014',
      );
      expect(customSaved.exerciseReference?.ownerUserId, cardioTestOwner);
      expect(customSaved.exerciseNameSnapshot, 'Ski Erg Intervals');

      // 3. Quick-log Other fallback stays available without a linked library exercise.
      await _selectUnifiedCardioActivity(
        tester,
        CardioActivityType.other.label,
      );
      expect(
        find.text(
          'Quick-log fallback for unlisted or one-off cardio activities.',
        ),
        findsOneWidget,
      );
      await tester.enterText(
        find.byKey(const Key('inline_cardio_duration_minutes')),
        '10',
      );
      await _scrollLoggingAndTap(tester, saveButton);

      expect(cardio.activities, hasLength(3));
      final quickOther = cardio.activities.last;
      expect(quickOther.activityType, CardioActivityType.other);
      expect(quickOther.exerciseReference, isNull);
      expect(quickOther.exerciseNameSnapshot, isNull);

      // 4. General activity type remains unlinked.
      await _selectUnifiedCardioActivity(
        tester,
        CardioActivityType.running.label,
      );
      expect(
        find.text('Quick-log activity without a linked library exercise.'),
        findsOneWidget,
      );
      await tester.enterText(
        find.byKey(const Key('inline_cardio_duration_minutes')),
        '12',
      );
      await _scrollLoggingAndTap(tester, saveButton);

      expect(cardio.activities, hasLength(4));
      final quickRunning = cardio.activities.last;
      expect(quickRunning.activityType, CardioActivityType.running);
      expect(quickRunning.exerciseReference, isNull);
      expect(quickRunning.exerciseNameSnapshot, isNull);
    },
  );

  testWidgets(
    'cardio mode renders unified Cardio Activity selector cleanly when custom exercises load empty',
    (tester) async {
      final gateway = _ConfigurableLibraryGateway(rows: const []);
      final repository = LocalExerciseRepository(customGateway: gateway);
      await _open(
        tester,
        repository: repository,
        cardio: FakeCardioActivityRepository(),
      );
      await _openManualStrengthLogger(tester);
      await _switchLogMode(tester, 'Cardio');

      expect(find.byKey(const Key('inline_cardio_exercise')), findsNothing);
      expect(find.text('Library exercise (optional)'), findsNothing);
      expect(find.text('Cardio Activity'), findsOneWidget);
      expect(
        find.text('Quick-log activity without a linked library exercise.'),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('workout_log_custom_exercise_error')),
        findsNothing,
      );
    },
  );

  testWidgets(
    'strength workflow excludes Cardio from body-part selection while preserving strength and bodyweight exercises',
    (tester) async {
      final gateway = _ConfigurableLibraryGateway(
        rows: [
          _customExerciseRow(
            id: '223e4567-e89b-42d3-a456-426614174015',
            name: 'Cardio Sled Strength',
            categoryId: 'cardio',
            type: 'strength',
          ),
          _customExerciseRow(
            id: '223e4567-e89b-42d3-a456-426614174016',
            name: 'Weighted Pull-Up',
            categoryId: 'back',
            type: 'strength',
          ),
          _customExerciseRow(
            id: '223e4567-e89b-42d3-a456-426614174017',
            name: 'Echo Bike Sprint',
            categoryId: 'cardio',
            type: 'cardio',
          ),
        ],
      );
      final repository = LocalExerciseRepository(customGateway: gateway);
      final sessions = _ManualSessionRepository();
      await _open(tester, repository: repository, sessions: sessions);
      await _openManualStrengthLogger(tester);

      // Body part dropdown must never expose Cardio.
      final bodyPartField = find.byKey(const Key('manual_body_part'));
      await _scrollLoggingAndTap(tester, bodyPartField);
      final bodyPartMenu = find.descendant(
        of: find.byType(ListView),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Scrollable &&
              widget.axisDirection == AxisDirection.down,
        ),
      );
      expect(bodyPartMenu, findsOneWidget);
      final cardioCategory = find.descendant(
        of: find.byType(ListView),
        matching: find.text('Cardio'),
      );
      if (cardioCategory.evaluate().isEmpty) {
        await tester.drag(bodyPartMenu, const Offset(0, -600));
        await tester.pumpAndSettle();
      }
      expect(cardioCategory, findsNothing);

      // Select Chest -> Strength and Bodyweight remain available, Cardio exercises stay excluded.
      await tester.drag(bodyPartMenu, const Offset(0, 1200));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(ListView),
          matching: find.text('Chest'),
        ),
      );
      await tester.pumpAndSettle();

      await _scrollLoggingAndTap(
        tester,
        find.byKey(const Key('manual_exercise')),
      );
      expect(
        find.descendant(
          of: find.byType(ListView),
          matching: find.text('Barbell Bench Press'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(ListView),
          matching: find.text('Push-Up'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(ListView),
          matching: find.text('Stationary Bike'),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byType(ListView),
          matching: find.text('Echo Bike Sprint'),
        ),
        findsNothing,
      );
      await tester.tap(
        find.descendant(
          of: find.byType(ListView),
          matching: find.text('Push-Up'),
        ),
      );
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'unified Cardio Activity selector deduplicates overlapping options, omits Built-in badges, keeps Custom badge, and handles narrow enlarged layout',
    (tester) async {
      tester.view.physicalSize = const Size(320, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final gateway = _ConfigurableLibraryGateway(
        rows: [
          _customExerciseRow(
            id: '223e4567-e89b-42d3-a456-426614174018',
            name: 'Incline Treadmill Sprint',
            categoryId: 'cardio',
            type: 'cardio',
          ),
        ],
      );
      final repository = LocalExerciseRepository(customGateway: gateway);
      final cardio = FakeCardioActivityRepository();
      await _open(
        tester,
        repository: repository,
        cardio: cardio,
        textScale: 2.0,
      );
      await _openManualStrengthLogger(tester);
      await _switchLogMode(tester, 'Cardio');

      await _scrollLoggingAndTap(
        tester,
        find.byKey(const Key('inline_cardio_activity_type')),
      );
      final menuScrollable = find.descendant(
        of: find.byType(ListView),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Scrollable &&
              widget.axisDirection == AxisDirection.down,
        ),
      );
      expect(menuScrollable, findsOneWidget);

      final expectedLabelsOnce = [
        for (final type in CardioActivityTypes.all) type.label,
        'Incline Treadmill Sprint',
      ];
      const removedDuplicateLabels = [
        'Treadmill Brisk Walk',
        'Stationary Bike',
        'Rowing Machine',
        'Jump Rope',
      ];
      for (final label in expectedLabelsOnce) {
        final match = find.descendant(
          of: find.byType(ListView),
          matching: find.text(label),
        );
        if (match.evaluate().isEmpty) {
          await tester.drag(menuScrollable, const Offset(0, 2000));
          await tester.pumpAndSettle();
        }
        if (match.evaluate().isEmpty) {
          await tester.scrollUntilVisible(
            match,
            180,
            scrollable: menuScrollable,
          );
          await tester.pumpAndSettle();
        }
        expect(match, findsOneWidget);
      }
      for (final duplicateLabel in removedDuplicateLabels) {
        expect(
          find.descendant(
            of: find.byType(ListView),
            matching: find.text(duplicateLabel),
          ),
          findsNothing,
        );
      }
      // Consistent dropdown labels: no 'Built-in' badge, visible 'Custom' badge.
      expect(
        find.descendant(
          of: find.byType(ListView),
          matching: find.text('Built-in'),
        ),
        findsNothing,
      );
      final customBadge = find.descendant(
        of: find.byType(ListView),
        matching: find.text('Custom'),
      );
      if (customBadge.evaluate().isEmpty) {
        await tester.scrollUntilVisible(
          customBadge,
          180,
          scrollable: menuScrollable,
        );
        await tester.pumpAndSettle();
      }
      expect(customBadge, findsOneWidget);

      // Select consolidated Jump rope from narrow layout and verify canonical link.
      final jumpRopeOption = find.descendant(
        of: find.byType(ListView),
        matching: find.text(CardioActivityType.jumpRope.label),
      );
      if (jumpRopeOption.evaluate().isEmpty) {
        await tester.drag(menuScrollable, const Offset(0, 2000));
        await tester.pumpAndSettle();
      }
      if (jumpRopeOption.evaluate().isEmpty) {
        await tester.scrollUntilVisible(
          jumpRopeOption,
          180,
          scrollable: menuScrollable,
        );
        await tester.pumpAndSettle();
      }
      await Scrollable.ensureVisible(
        tester.element(jumpRopeOption),
        alignment: 0.5,
      );
      await tester.pumpAndSettle();
      await tester.tap(jumpRopeOption);
      await tester.pumpAndSettle();
      expect(
        find.text('Built-in library exercise · "Jump Rope".'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'consolidated built-in cardio options save canonical references while unlinked types and custom cardio stay accurate',
    (tester) async {
      final gateway = _ConfigurableLibraryGateway(
        rows: [
          _customExerciseRow(
            id: '223e4567-e89b-42d3-a456-426614174019',
            name: 'Trail Stair Sprint',
            categoryId: 'cardio',
            type: 'cardio',
          ),
          _customExerciseRow(
            id: '223e4567-e89b-42d3-a456-426614174020',
            name: 'Air Bike Sprint',
            categoryId: 'cardio',
            type: 'cardio',
          ),
          _customExerciseRow(
            id: '223e4567-e89b-42d3-a456-426614174021',
            name: 'Air Bike Sprint',
            categoryId: 'cardio',
            type: 'cardio',
          ),
          _customExerciseRow(
            id: '223e4567-e89b-42d3-a456-426614174022',
            name: 'Bodyweight Sled Push',
            categoryId: 'legs',
            type: 'bodyweight',
          ),
        ],
      );
      final repository = LocalExerciseRepository(customGateway: gateway);
      final cardio = FakeCardioActivityRepository();
      await _open(tester, repository: repository, cardio: cardio);
      await _openManualStrengthLogger(tester);
      await _switchLogMode(tester, 'Cardio');

      // Verify general Treadmill remains unlinked without exposing Treadmill Brisk Walk.
      await _selectUnifiedCardioActivity(
        tester,
        CardioActivityType.treadmill.label,
      );
      expect(
        tester
            .widget<DropdownButtonFormField<String>>(
              find.byKey(const Key('inline_cardio_activity_type')),
            )
            .initialValue,
        'type:treadmill',
      );
      expect(
        find.text('Quick-log activity without a linked library exercise.'),
        findsOneWidget,
      );
      await tester.enterText(
        find.byKey(const Key('inline_cardio_duration_minutes')),
        '20',
      );
      await _scrollLoggingAndTap(
        tester,
        find.byKey(const Key('save_inline_cardio')),
      );
      final savedTreadmill = cardio.activities.last;
      expect(savedTreadmill.activityType, CardioActivityType.treadmill);
      expect(savedTreadmill.exerciseReference, isNull);
      expect(savedTreadmill.exerciseNameSnapshot, isNull);

      const canonicalCases =
          <({CardioActivityType type, String exerciseId, String snapshot})>[
            (
              type: CardioActivityType.stationaryCycling,
              exerciseId: 'stationary_bike',
              snapshot: 'Stationary Bike',
            ),
            (
              type: CardioActivityType.rowing,
              exerciseId: 'rowing_machine',
              snapshot: 'Rowing Machine',
            ),
            (
              type: CardioActivityType.jumpRope,
              exerciseId: 'jump_rope',
              snapshot: 'Jump Rope',
            ),
          ];

      for (final item in canonicalCases) {
        await _selectUnifiedCardioActivity(tester, item.type.label);
        expect(
          find.text('Built-in library exercise · "${item.snapshot}".'),
          findsOneWidget,
        );
        await tester.enterText(
          find.byKey(const Key('inline_cardio_duration_minutes')),
          '15',
        );
        await _scrollLoggingAndTap(
          tester,
          find.byKey(const Key('save_inline_cardio')),
        );
        final saved = cardio.activities.last;
        expect(saved.activityType, item.type);
        expect(saved.exerciseReference?.isCustom, isFalse);
        expect(saved.exerciseReference?.exerciseId, item.exerciseId);
        expect(saved.exerciseNameSnapshot, item.snapshot);
      }

      // Open dropdown to verify multiple custom cardio exercises, disambiguated
      // duplicate custom names, exclusion of custom bodyweight exercises, and
      // absence of duplicate Treadmill Brisk Walk option.
      await _scrollLoggingAndTap(
        tester,
        find.byKey(const Key('inline_cardio_activity_type')),
      );
      expect(
        find.descendant(
          of: find.byType(ListView),
          matching: find.text('Treadmill Brisk Walk'),
        ),
        findsNothing,
      );
      final menuScrollable = find.descendant(
        of: find.byType(ListView),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Scrollable &&
              widget.axisDirection == AxisDirection.down,
        ),
      );
      final otherOption = find.descendant(
        of: find.byType(ListView),
        matching: find.text(CardioActivityType.other.label),
      );
      await tester.scrollUntilVisible(
        otherOption,
        200,
        scrollable: menuScrollable,
      );
      await tester.pumpAndSettle();

      final duplicateAirBike = find.descendant(
        of: find.byType(ListView),
        matching: find.text('Air Bike Sprint'),
      );
      await Scrollable.ensureVisible(
        tester.element(duplicateAirBike.first),
        alignment: 0.5,
      );
      await tester.pumpAndSettle();
      expect(duplicateAirBike, findsNWidgets(2));
      expect(
        find.descendant(
          of: find.byType(ListView),
          matching: find.text('Trail Stair Sprint'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(ListView),
          matching: find.text('Cardio · #4020'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(ListView),
          matching: find.text('Cardio · #4021'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(ListView),
          matching: find.text('Bodyweight Sled Push'),
        ),
        findsNothing,
      );
      await tester.tap(duplicateAirBike.first);
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('inline_cardio_duration_minutes')),
        '18',
      );
      await _scrollLoggingAndTap(
        tester,
        find.byKey(const Key('save_inline_cardio')),
      );
      final savedCustom = cardio.activities.last;
      expect(savedCustom.activityType, CardioActivityType.other);
      expect(savedCustom.exerciseReference?.isCustom, isTrue);
      expect(
        savedCustom.exerciseReference?.exerciseId,
        '223e4567-e89b-42d3-a456-426614174020',
      );
      expect(savedCustom.exerciseReference?.ownerUserId, cardioTestOwner);
      expect(savedCustom.exerciseNameSnapshot, 'Air Bike Sprint');
    },
  );

  testWidgets(
    'custom Cardio exercise created via Exercise Library appears in Log Workout Cardio Activity and saves',
    (tester) async {
      final gateway = _MutableLibraryGateway();
      final repository = LocalExerciseRepository(customGateway: gateway);
      final cardio = FakeCardioActivityRepository();
      await _open(tester, repository: repository, cardio: cardio);

      // Select Cardio filter in Library and create a custom exercise without
      // having to manually change the Exercise type dropdown.
      final cardioChip = find.byKey(const Key('exercise_category_cardio'));
      await tester.ensureVisible(cardioChip);
      await tester.tap(cardioChip);
      await tester.pumpAndSettle();

      final addButtonOffstage = find.byKey(
        const Key('add_custom_exercise'),
        skipOffstage: false,
      );
      await Scrollable.ensureVisible(
        tester.element(addButtonOffstage),
        alignment: 0.5,
      );
      await tester.pumpAndSettle();
      final addButton = find.byKey(const Key('add_custom_exercise'));
      expect(addButton, findsOneWidget);
      await tester.tap(addButton);
      await tester.pumpAndSettle();

      // Category pre-selects Cardio and automatically sets Exercise type = Cardio.
      expect(
        tester
            .widget<DropdownButtonFormField<ExerciseType>>(
              find.byKey(const Key('custom_exercise_type')),
            )
            .initialValue,
        ExerciseType.cardio,
      );

      await tester.enterText(
        find.byKey(const Key('custom_exercise_name')),
        'Harbor Sprint Intervals',
      );
      await tester.ensureVisible(
        find.byKey(const Key('custom_exercise_description')),
      );
      await tester.enterText(
        find.byKey(const Key('custom_exercise_description')),
        'Short all-out cardio intervals followed by easy recovery.',
      );
      await tester.ensureVisible(
        find.byKey(const Key('custom_exercise_primary_muscles')),
      );
      await tester.enterText(
        find.byKey(const Key('custom_exercise_primary_muscles')),
        'Cardiovascular',
      );
      await tester.ensureVisible(
        find.byKey(const Key('custom_exercise_instruction_1')),
      );
      await tester.enterText(
        find.byKey(const Key('custom_exercise_instruction_1')),
        'Warm up for five minutes at an easy pace.',
      );
      await tester.ensureVisible(
        find.byKey(const Key('custom_exercise_instruction_2')),
      );
      await tester.enterText(
        find.byKey(const Key('custom_exercise_instruction_2')),
        'Alternate 30 seconds hard with 60 seconds recovery.',
      );
      // Clear focus so EditableText's delayed _showCaretOnScreen callback does
      // not scroll the form back up and push Save below the viewport.
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();

      final formScrollView = find.byKey(const Key('exercise_form_scroll'));
      final formScrollable = find.descendant(
        of: formScrollView,
        matching: find.byElementPredicate((element) {
          final widget = element.widget;
          if (widget is! Scrollable ||
              widget.axisDirection != AxisDirection.down) {
            return false;
          }
          var isNested = false;
          element.visitAncestorElements((ancestor) {
            if (ancestor.widget.key == const Key('exercise_form_scroll')) {
              return false;
            }
            if (ancestor.widget is Scrollable ||
                ancestor.widget is EditableText) {
              isNested = true;
              return false;
            }
            return true;
          });
          return !isNested;
        }),
      );
      expect(formScrollable, findsOneWidget);

      final formSave = find.byKey(const Key('custom_exercise_save'));
      await tester.scrollUntilVisible(
        formSave,
        200,
        scrollable: formScrollable,
      );
      await Scrollable.ensureVisible(tester.element(formSave), alignment: 0.5);
      await tester.pumpAndSettle();

      final formViewportRect = tester.getRect(formScrollView);
      final saveRect = tester.getRect(formSave);
      expect(saveRect.top, greaterThanOrEqualTo(formViewportRect.top - 0.01));
      expect(
        saveRect.bottom,
        lessThanOrEqualTo(formViewportRect.bottom + 0.01),
      );
      expect(saveRect.left, greaterThanOrEqualTo(0));
      expect(saveRect.right, lessThanOrEqualTo(800));
      expect(saveRect.top, greaterThanOrEqualTo(0));
      expect(saveRect.bottom, lessThanOrEqualTo(600));

      await tester.tap(formSave);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('exercise_form_scroll')), findsNothing);
      expect(find.byKey(const Key('exercise_library_scroll')), findsOneWidget);

      final libraryScrollable = find.descendant(
        of: find.byKey(const Key('exercise_library_scroll')),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Scrollable &&
              widget.axisDirection == AxisDirection.down,
        ),
      );
      expect(libraryScrollable, findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Harbor Sprint Intervals'),
        200,
        scrollable: libraryScrollable,
      );
      await tester.pumpAndSettle();
      expect(find.text('Harbor Sprint Intervals'), findsOneWidget);

      await Scrollable.ensureVisible(
        tester.element(
          find.byKey(
            const Key('workout_section_switcher'),
            skipOffstage: false,
          ),
        ),
        alignment: 0.5,
      );
      await tester.pumpAndSettle();
      await _openManualStrengthLogger(tester);
      await _switchLogMode(tester, 'Cardio');

      await _selectUnifiedCardioActivity(tester, 'Harbor Sprint Intervals');
      expect(
        find.text('Custom library exercise · "Harbor Sprint Intervals".'),
        findsOneWidget,
      );
      await tester.enterText(
        find.byKey(const Key('inline_cardio_duration_minutes')),
        '22',
      );
      await _scrollLoggingAndTap(
        tester,
        find.byKey(const Key('save_inline_cardio')),
      );

      expect(cardio.activities, hasLength(1));
      final saved = cardio.activities.single;
      expect(saved.activityType, CardioActivityType.other);
      expect(saved.exerciseReference?.isCustom, isTrue);
      expect(saved.exerciseReference?.ownerUserId, cardioTestOwner);
      expect(saved.exerciseNameSnapshot, 'Harbor Sprint Intervals');
    },
  );

  testWidgets('custom exercises appear and filters include their data', (
    tester,
  ) async {
    final repository = LocalExerciseRepository(
      customGateway: _LibraryGateway(),
    );
    await _open(tester, repository: repository);
    expect(find.text('56 built-in offline · 1 custom'), findsOneWidget);
    expect(find.text('57 exercises'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('exercise_search_field')),
      'harbor pulley',
    );
    await tester.pumpAndSettle();
    expect(find.text('Kneeling Cable Curl'), findsOneWidget);
    expect(find.text('1 exercise'), findsOneWidget);
    expect(find.text('Custom'), findsOneWidget);
    final biceps = find.byKey(const Key('exercise_category_biceps'));
    await tester.ensureVisible(biceps);
    await tester.tap(biceps);
    await tester.pumpAndSettle();
    expect(find.text('Kneeling Cable Curl'), findsOneWidget);
    final legs = find.byKey(const Key('exercise_category_legs'));
    await tester.ensureVisible(legs);
    await tester.tap(legs);
    await tester.pumpAndSettle();
    expect(find.text('Kneeling Cable Curl'), findsNothing);
  });

  testWidgets(
    'destination refresh preserves library filters and last good data',
    (tester) async {
      final gateway = _LibraryGateway();
      final repository = LocalExerciseRepository(customGateway: gateway);
      final refreshVersion = ValueNotifier(0);
      addTearDown(refreshVersion.dispose);
      await tester.pumpWidget(
        ValueListenableBuilder<int>(
          valueListenable: refreshVersion,
          builder: (context, version, _) => ExerciseRepositoryScope(
            repository: repository,
            child: _reducedMotionApp(
              MaterialApp(
                theme: AppTheme.light,
                home: Scaffold(body: WorkoutsPage(refreshVersion: version)),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final search = find.byKey(const Key('exercise_search_field'));
      await tester.enterText(search, 'harbor pulley');
      await tester.pumpAndSettle();
      final biceps = find.byKey(const Key('exercise_category_biceps'));
      await tester.ensureVisible(biceps);
      await tester.tap(biceps);
      await tester.pumpAndSettle();
      expect(find.text('Kneeling Cable Curl'), findsOneWidget);

      gateway.failReads = true;
      refreshVersion.value++;
      await tester.pumpAndSettle();

      expect(find.text('Kneeling Cable Curl'), findsOneWidget);
      expect(find.text('1 exercise'), findsOneWidget);
      expect(
        tester.widget<TextField>(search).controller!.text,
        'harbor pulley',
      );
      expect(tester.widget<FilterChip>(biceps).selected, isTrue);
      expect(
        find.text(
          'Custom exercises are temporarily unavailable. Built-in exercises remain available offline.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Supabase'), findsNothing);
      expect(find.byKey(const Key('custom_exercise_retry')), findsOneWidget);
      gateway.failReads = false;
      await tester.tap(find.byKey(const Key('custom_exercise_retry')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('custom_exercise_load_error')), findsNothing);
      expect(find.text('Kneeling Cable Curl'), findsOneWidget);
    },
  );

  testWidgets('returning from Add exercise retains the library filters', (
    tester,
  ) async {
    await _open(tester);
    final search = find.byKey(const Key('exercise_search_field'));
    await tester.enterText(search, 'curl');
    await tester.pumpAndSettle();
    final biceps = find.byKey(const Key('exercise_category_biceps'));
    await tester.ensureVisible(biceps);
    await tester.tap(biceps);
    await tester.pumpAndSettle();

    tester.testTextInput.hide();
    await tester.pumpAndSettle();
    await tester.drag(
      find.byKey(const Key('exercise_library_scroll')),
      const Offset(0, 500),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('add_custom_exercise')));
    await tester.pumpAndSettle();
    expect(find.text('Add exercise'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(tester.widget<TextField>(search).controller!.text, 'curl');
    expect(tester.widget<FilterChip>(biceps).selected, isTrue);
    expect(find.text('Barbell Curl'), findsOneWidget);
  });

  testWidgets(
    'cancelling Add exercise and viewing built-in details do not refetch custom exercises',
    (tester) async {
      final gateway = _LibraryGateway();
      final repository = LocalExerciseRepository(customGateway: gateway);
      await _open(
        tester,
        repository: repository,
        onExerciseSelected: (_) async => null,
      );
      expect(gateway.selectCalls, 1);

      // Cancel Add exercise via back navigation.
      await tester.tap(find.byKey(const Key('add_custom_exercise')));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(gateway.selectCalls, 1);

      // Open a built-in exercise detail callback.
      await tester.tap(
        find.byKey(const Key('exercise_item_barbell_bench_press')),
      );
      await tester.pumpAndSettle();
      expect(gateway.selectCalls, 1);
    },
  );

  testWidgets(
    'saving a new custom exercise and returning from custom details refresh the library',
    (tester) async {
      final repo = _ControlledExerciseRepository();
      final initialCustom = _testCustomExercise(
        id: '223e4567-e89b-42d3-a456-426614174011',
        name: 'Initial Custom Curl',
      );
      final updatedCustom = _testCustomExercise(
        id: initialCustom.id,
        name: 'Edited Custom Curl',
      );
      final createdCustom = _testCustomExercise(
        id: '223e4567-e89b-42d3-a456-426614174012',
        name: 'Saved Harbor Row',
      );
      repo.nextCustomResult = ExerciseRepositorySuccess([initialCustom]);
      bool? nextDetailResult;
      await _open(
        tester,
        repository: repo,
        onExerciseSelected: (_) async => nextDetailResult,
      );
      expect(repo.customCalls, 1);
      await tester.enterText(
        find.byKey(const Key('exercise_search_field')),
        'Custom Curl',
      );
      await tester.pumpAndSettle();
      expect(find.text('Initial Custom Curl'), findsOneWidget);

      // Returning null (unmodified) does not refetch.
      nextDetailResult = null;
      await tester.tap(find.byKey(Key('exercise_item_${initialCustom.id}')));
      await tester.pumpAndSettle();
      expect(repo.customCalls, 1);
      expect(find.text('Initial Custom Curl'), findsOneWidget);

      // Returning false does not refetch.
      nextDetailResult = false;
      await tester.tap(find.byKey(Key('exercise_item_${initialCustom.id}')));
      await tester.pumpAndSettle();
      expect(repo.customCalls, 1);
      expect(find.text('Initial Custom Curl'), findsOneWidget);

      // Returning true after editing refreshes the library.
      nextDetailResult = true;
      repo.nextCustomResult = ExerciseRepositorySuccess([updatedCustom]);
      await tester.tap(find.byKey(Key('exercise_item_${initialCustom.id}')));
      await tester.pumpAndSettle();
      expect(repo.customCalls, 2);
      expect(find.text('Edited Custom Curl'), findsOneWidget);
      expect(find.text('Initial Custom Curl'), findsNothing);

      // Returning true after deleting refreshes the library.
      repo.nextCustomResult = const ExerciseRepositorySuccess(<Exercise>[]);
      await tester.tap(find.byKey(Key('exercise_item_${updatedCustom.id}')));
      await tester.pumpAndSettle();
      expect(repo.customCalls, 3);
      expect(find.text('Edited Custom Curl'), findsNothing);

      // Clear search, save a new custom exercise, and confirm refresh.
      await tester.tap(find.byKey(const Key('exercise_search_clear')));
      await tester.pumpAndSettle();
      repo.createdExercise = createdCustom;
      repo.nextCustomResult = ExerciseRepositorySuccess([
        updatedCustom,
        createdCustom,
      ]);
      await tester.tap(find.byKey(const Key('add_custom_exercise')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('custom_exercise_name')),
        'Saved Harbor Row',
      );
      await tester.enterText(
        find.byKey(const Key('custom_exercise_description')),
        'A controlled row saved in the custom library.',
      );
      await tester.ensureVisible(
        find.byKey(const Key('custom_exercise_primary_muscles')),
      );
      await tester.enterText(
        find.byKey(const Key('custom_exercise_primary_muscles')),
        'Back',
      );
      await tester.ensureVisible(
        find.byKey(const Key('custom_exercise_instruction_1')),
      );
      await tester.enterText(
        find.byKey(const Key('custom_exercise_instruction_1')),
        'Brace your torso.',
      );
      await tester.ensureVisible(
        find.byKey(const Key('custom_exercise_instruction_2')),
      );
      await tester.enterText(
        find.byKey(const Key('custom_exercise_instruction_2')),
        'Pull with control.',
      );
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      final formScrollView = find.byKey(const Key('exercise_form_scroll'));
      final formScrollable = find.descendant(
        of: formScrollView,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Scrollable &&
              widget.axisDirection == AxisDirection.down,
        ),
      );
      final saveButton = find.byKey(const Key('custom_exercise_save'));
      await tester.scrollUntilVisible(
        saveButton,
        200,
        scrollable: formScrollable.first,
      );
      await tester.pumpAndSettle();
      await tester.tap(saveButton);
      await tester.pumpAndSettle();

      expect(repo.customCalls, 4);
      await tester.enterText(
        find.byKey(const Key('exercise_search_field')),
        'Saved Harbor Row',
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('exercise_form_scroll')), findsNothing);

      final createdName = find.byKey(Key('exercise_name_${createdCustom.id}'));

      expect(createdName, findsOneWidget);
      expect(tester.widget<Text>(createdName).data, 'Saved Harbor Row');
    },
  );

  testWidgets(
    'detail route returning null or false does not mark other sections stale while true does',
    (tester) async {
      final customExercise = _testCustomExercise(
        id: '223e4567-e89b-42d3-a456-426614174055',
        name: 'Stale Check Curl',
      );
      final repo = _ControlledExerciseRepository(
        nextCustomResult: ExerciseRepositorySuccess([customExercise]),
      );
      bool? nextDetailResult;
      await _open(
        tester,
        repository: repo,
        onExerciseSelected: (_) async => nextDetailResult,
      );
      expect(repo.customCalls, 1);

      final switcher = find.byKey(const Key('workout_section_switcher'));
      final logTab = find.descendant(
        of: switcher,
        matching: find.text('Log Workout'),
      );
      final libraryTab = find.descendant(
        of: switcher,
        matching: find.text('Library'),
      );

      // Visit Log Workout once so _loggingVisited becomes true.
      await tester.tap(logTab);
      await tester.pumpAndSettle();
      final baselineCalls = repo.customCalls;

      await tester.tap(libraryTab);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('exercise_search_field')),
        'Stale Check Curl',
      );
      await tester.pumpAndSettle();

      // Returning null neither refreshes Library nor marks Log Workout stale.
      nextDetailResult = null;
      await tester.tap(find.byKey(Key('exercise_item_${customExercise.id}')));
      await tester.pumpAndSettle();
      expect(repo.customCalls, baselineCalls);
      await tester.tap(logTab);
      await tester.pumpAndSettle();
      expect(repo.customCalls, baselineCalls);

      // Returning false neither refreshes Library nor marks Log Workout stale.
      await tester.tap(libraryTab);
      await tester.pumpAndSettle();
      nextDetailResult = false;
      await tester.tap(find.byKey(Key('exercise_item_${customExercise.id}')));
      await tester.pumpAndSettle();
      expect(repo.customCalls, baselineCalls);
      await tester.tap(logTab);
      await tester.pumpAndSettle();
      expect(repo.customCalls, baselineCalls);

      // Built-in detail returning true still does not refresh custom exercises.
      await tester.tap(libraryTab);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('exercise_search_clear')));
      await tester.pumpAndSettle();
      nextDetailResult = true;
      await tester.tap(
        find.byKey(const Key('exercise_item_barbell_bench_press')),
      );
      await tester.pumpAndSettle();
      expect(repo.customCalls, baselineCalls);

      // Returning true from custom detail refreshes Library and marks Log Workout stale.
      await tester.enterText(
        find.byKey(const Key('exercise_search_field')),
        'Stale Check Curl',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key('exercise_item_${customExercise.id}')));
      await tester.pumpAndSettle();
      expect(repo.customCalls, baselineCalls + 1);
      await tester.tap(logTab);
      await tester.pumpAndSettle();
      expect(repo.customCalls, baselineCalls + 2);
    },
  );

  testWidgets(
    'superseded custom exercise requests cannot overwrite newer results',
    (tester) async {
      final firstLoad = Completer<ExerciseRepositoryResult<List<Exercise>>>();
      final secondLoad = Completer<ExerciseRepositoryResult<List<Exercise>>>();
      final repo = _ControlledExerciseRepository(
        builtInCategories: const [],
        builtInExercises: const [],
        customQueue: [firstLoad.future, secondLoad.future],
      );
      final refreshVersion = ValueNotifier<int>(0);
      addTearDown(refreshVersion.dispose);

      await tester.pumpWidget(
        ValueListenableBuilder<int>(
          valueListenable: refreshVersion,
          builder: (_, version, _) => ExerciseRepositoryScope(
            repository: repo,
            child: _reducedMotionApp(
              MaterialApp(
                theme: AppTheme.light,
                home: Scaffold(body: WorkoutsPage(refreshVersion: version)),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(repo.customCalls, 1);

      refreshVersion.value++;
      await tester.pump();
      expect(repo.customCalls, 2);

      // Newer request completes first.
      secondLoad.complete(
        ExerciseRepositorySuccess([
          _testCustomExercise(
            id: '223e4567-e89b-42d3-a456-426614174021',
            name: 'Newer Custom Lift',
          ),
        ]),
      );
      await tester.pumpAndSettle();
      expect(find.text('Newer Custom Lift'), findsOneWidget);

      // Superseded older request completes later and must be ignored.
      firstLoad.complete(
        ExerciseRepositorySuccess([
          _testCustomExercise(
            id: '223e4567-e89b-42d3-a456-426614174022',
            name: 'Stale Custom Lift',
          ),
        ]),
      );
      await tester.pumpAndSettle();
      expect(find.text('Newer Custom Lift'), findsOneWidget);
      expect(find.text('Stale Custom Lift'), findsNothing);
    },
  );

  testWidgets(
    'ownership mismatch and permission denied failures clear stale custom exercises',
    (tester) async {
      for (final kind in const [
        ExerciseRepositoryFailureKind.ownershipMismatch,
        ExerciseRepositoryFailureKind.permissionDenied,
      ]) {
        final repo = _ControlledExerciseRepository(
          builtInCategories: const [],
          builtInExercises: const [],
          nextCustomResult: ExerciseRepositorySuccess([
            _testCustomExercise(
              id: '223e4567-e89b-42d3-a456-426614174031',
              name: 'Private Custom Lift',
            ),
          ]),
        );
        final refreshVersion = ValueNotifier<int>(0);
        addTearDown(refreshVersion.dispose);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(
          ValueListenableBuilder<int>(
            valueListenable: refreshVersion,
            builder: (_, version, _) => ExerciseRepositoryScope(
              repository: repo,
              child: _reducedMotionApp(
                MaterialApp(
                  theme: AppTheme.light,
                  home: Scaffold(body: WorkoutsPage(refreshVersion: version)),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Private Custom Lift'), findsOneWidget);

        repo.nextCustomResult = ExerciseRepositoryFailure(kind);
        refreshVersion.value++;
        await tester.pumpAndSettle();
        expect(find.text('Private Custom Lift'), findsNothing);
        expect(
          find.byKey(const Key('custom_exercise_load_error')),
          findsOneWidget,
        );
        expect(find.textContaining('Supabase'), findsNothing);
      }
    },
  );

  testWidgets(
    'fatal catalog errors use live-region semantics and error tokens while empty search stays neutral',
    (tester) async {
      final failingRepo = _ControlledExerciseRepository(throwOnCatalog: true);
      await _open(tester, repository: failingRepo);

      final errorFinder = find.byKey(const Key('exercise_catalog_error'));
      expect(errorFinder, findsOneWidget);
      final theme = Theme.of(tester.element(errorFinder));
      expect(
        find.descendant(
          of: errorFinder,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Semantics && widget.properties.liveRegion == true,
          ),
        ),
        findsOneWidget,
      );
      final errorWell = tester.widget<Container>(
        find.descendant(of: errorFinder, matching: find.byType(Container)),
      );
      expect(
        (errorWell.decoration as BoxDecoration).color,
        theme.colorScheme.errorContainer,
      );
      final errorIcon = tester.widget<Icon>(
        find.descendant(of: errorFinder, matching: find.byType(Icon)),
      );
      expect(errorIcon.color, theme.colorScheme.onErrorContainer);
      expect(find.text('Retry'), findsOneWidget);
      expect(find.textContaining('Supabase'), findsNothing);

      // Verify ordinary empty-search state remains visually neutral.
      await tester.pumpWidget(const SizedBox.shrink());
      await _open(tester);
      await tester.enterText(
        find.byKey(const Key('exercise_search_field')),
        'xyznomatch',
      );
      await tester.pumpAndSettle();
      final emptyIcon = find.byIcon(Icons.search_off_outlined);
      expect(emptyIcon, findsOneWidget);
      final emptyWell = tester.widget<Container>(
        find.ancestor(of: emptyIcon, matching: find.byType(Container)).first,
      );
      expect(
        (emptyWell.decoration as BoxDecoration).color,
        theme.colorScheme.primaryContainer,
      );
      expect(
        tester.widget<Icon>(emptyIcon).color,
        theme.colorScheme.onPrimaryContainer,
      );
    },
  );

  testWidgets(
    'custom exercises still load and display when the built-in catalog is empty',
    (tester) async {
      final repo = _ControlledExerciseRepository(
        builtInCategories: const [],
        builtInExercises: const [],
        nextCustomResult: ExerciseRepositorySuccess([
          _testCustomExercise(
            id: '223e4567-e89b-42d3-a456-426614174041',
            name: 'Solo Custom Movement',
          ),
        ]),
      );
      await _open(tester, repository: repo);

      expect(repo.customCalls, 1);
      expect(find.text('Solo Custom Movement'), findsOneWidget);
      expect(find.text('No exercises are available yet.'), findsNothing);
    },
  );

  testWidgets('library fits a narrow viewport and follows the dark theme', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await _open(tester, themeMode: ThemeMode.dark);
    expect(find.text('Exercise Library'), findsOneWidget);
    expect(tester.takeException(), isNull);
    expect(
      Theme.of(tester.element(find.text('Exercise Library'))).brightness,
      Brightness.dark,
    );
  });

  testWidgets('library card metadata wraps at 320 px and enlarged text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await _open(tester, textScale: 2);
    final benchPress = find.byKey(
      const Key('exercise_name_barbell_bench_press'),
      skipOffstage: false,
    );
    await tester.ensureVisible(benchPress);
    await tester.pumpAndSettle();
    expect(benchPress, findsOneWidget);
    expect(tester.widget<Text>(benchPress).data, 'Barbell Bench Press');
    expect(tester.takeException(), isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'library header, search hint, and category chips use the refined layout',
    (tester) async {
      await _open(tester);

      final headingFinder = find.byKey(const Key('exercise_library_heading'));
      expect(headingFinder, findsOneWidget);
      expect(
        find.descendant(
          of: headingFinder,
          matching: find.text('Exercise Library'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: headingFinder,
          matching: find.text(
            'Browse by category or search name, muscle, or equipment.',
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: headingFinder,
          matching: find.text('56 built-in offline · 0 custom'),
        ),
        findsOneWidget,
      );
      final buttonFinder = find.descendant(
        of: headingFinder,
        matching: find.byKey(const Key('add_custom_exercise')),
      );
      expect(buttonFinder, findsOneWidget);
      final titleText = tester.widget<Text>(
        find.descendant(
          of: headingFinder,
          matching: find.text('Exercise Library'),
        ),
      );
      expect(
        titleText.style?.fontSize,
        Theme.of(tester.element(headingFinder))
            .textTheme
            .headlineSmall
            ?.fontSize,
      );
      final buttonIcon = tester.widget<Icon>(
        find.descendant(of: buttonFinder, matching: find.byIcon(Icons.add)),
      );
      expect(buttonIcon.size, 16);
      expect(tester.getSize(buttonFinder).height, greaterThanOrEqualTo(48));
      expect(
        tester
            .getSize(
              find.descendant(
                of: buttonFinder,
                matching: find.byType(Material),
              ),
            )
            .height,
        36,
      );

      final searchField = tester.widget<TextField>(
        find.byKey(const Key('exercise_search_field')),
      );
      expect(searchField.decoration?.labelText, isNull);
      expect(
        searchField.decoration?.hintText,
        'Search by name, muscle, or equipment',
      );

      const expectedChips = <(String, String)>[
        ('all', 'All'),
        ('chest', 'Chest'),
        ('back', 'Back'),
        ('shoulders', 'Shoulders'),
        ('biceps', 'Biceps'),
        ('triceps', 'Triceps'),
        ('forearms', 'Forearms'),
        ('legs', 'Legs'),
        ('glutes', 'Glutes'),
        ('calves', 'Calves'),
        ('core', 'Core'),
        ('cardio', 'Cardio'),
        ('full_body', 'Full Body'),
      ];
      for (final (id, label) in expectedChips) {
        final chip = tester.widget<FilterChip>(
          find.byKey(Key('exercise_category_$id')),
        );
        expect(chip.avatar, isNull);
        expect((chip.label as Text).data, label);
      }
    },
  );

  testWidgets(
    'library adapts category filters and alignment across responsive widths',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1;

      const cases = <({double width, bool expectWrap})>[
        (width: 320, expectWrap: false),
        (width: 360, expectWrap: false),
        (width: 393, expectWrap: false),
        (width: 719, expectWrap: false),
        (width: 720, expectWrap: true),
        (width: 840, expectWrap: true),
        (width: 1280, expectWrap: true),
      ];

      for (final testCase in cases) {
        tester.view.physicalSize = Size(testCase.width, 900);
        await _open(tester);

        final filtersFinder = find.byKey(
          const Key('exercise_category_filters'),
        );
        if (testCase.expectWrap) {
          expect(
            find.descendant(of: filtersFinder, matching: find.byType(Wrap)),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: filtersFinder,
              matching: find.byType(SingleChildScrollView),
            ),
            findsNothing,
          );
          expect(
            find.byKey(const Key('exercise_category_scroll_affordance_end')),
            findsNothing,
          );
        } else {
          expect(
            find.descendant(
              of: filtersFinder,
              matching: find.byType(SingleChildScrollView),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(of: filtersFinder, matching: find.byType(Wrap)),
            findsNothing,
          );
          expect(
            find.byKey(const Key('exercise_category_scroll_affordance_end')),
            findsOneWidget,
          );
        }

        final headingRect = tester.getRect(
          find.byKey(const Key('exercise_library_heading')),
        );
        final searchRect = tester.getRect(
          find.byKey(const Key('exercise_search_field')),
        );
        final filtersRect = tester.getRect(filtersFinder);
        final resultCountRect = tester.getRect(
          find.byKey(const Key('exercise_library_result_count')),
        );
        final firstCardRect = tester.getRect(
          find.byKey(const Key('exercise_item_barbell_bench_press')),
        );

        final expectedPadding = testCase.width < 600
            ? AppSpacing.md
            : AppSpacing.lg;
        if (testCase.width <= AppSizes.pageContentWide + expectedPadding * 2) {
          expect(headingRect.left, closeTo(expectedPadding, 0.01));
          expect(
            testCase.width - headingRect.right,
            closeTo(expectedPadding, 0.01),
          );
        } else {
          expect(headingRect.width, closeTo(AppSizes.pageContentWide, 0.01));
        }

        expect(searchRect.left, closeTo(headingRect.left, 0.01));
        expect(filtersRect.left, closeTo(headingRect.left, 0.01));
        expect(resultCountRect.left, closeTo(headingRect.left, 0.01));
        expect(firstCardRect.left, closeTo(headingRect.left, 0.01));
        expect(
          headingRect.width,
          lessThanOrEqualTo(AppSizes.pageContentWide + 0.01),
        );
        expect(
          filtersRect.width,
          lessThanOrEqualTo(AppSizes.pageContentWide + 0.01),
        );
        expect(
          resultCountRect.width,
          lessThanOrEqualTo(AppSizes.pageContentWide + 0.01),
        );
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'refined library controls handle dark theme and enlarged text cleanly',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1;

      const matrix = <({double width, ThemeMode theme, double textScale})>[
        (width: 320, theme: ThemeMode.dark, textScale: 2.0),
        (width: 390, theme: ThemeMode.dark, textScale: 1.5),
        (width: 720, theme: ThemeMode.light, textScale: 1.5),
        (width: 840, theme: ThemeMode.dark, textScale: 2.0),
        (width: 1280, theme: ThemeMode.light, textScale: 1.5),
      ];

      for (final entry in matrix) {
        tester.view.physicalSize = Size(entry.width, 900);
        await tester.pumpWidget(const SizedBox.shrink());
        await _open(tester, themeMode: entry.theme, textScale: entry.textScale);
        final scrollable = find
            .descendant(
              of: find.byKey(const Key('exercise_library_scroll')),
              matching: find.byType(Scrollable),
            )
            .first;
        final headingFinder = find.byKey(const Key('exercise_library_heading'));
        final searchFinder = find.byKey(const Key('exercise_search_field'));
        final filtersFinder = find.byKey(
          const Key('exercise_category_filters'),
        );
        final countFinder = find.byKey(
          const Key('exercise_library_result_count'),
        );

        expect(headingFinder, findsOneWidget);
        expect(searchFinder, findsOneWidget);
        await tester.scrollUntilVisible(
          filtersFinder,
          200,
          scrollable: scrollable,
        );
        await tester.pumpAndSettle();
        expect(filtersFinder, findsOneWidget);
        await tester.scrollUntilVisible(
          countFinder,
          200,
          scrollable: scrollable,
        );
        await tester.pumpAndSettle();
        expect(countFinder, findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'scroll affordances reflect scroll position and do not block chip taps',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 900);

      await _open(tester);

      final filtersFinder = find.byKey(const Key('exercise_category_filters'));
      final scrollerFinder = find.descendant(
        of: filtersFinder,
        matching: find.byType(SingleChildScrollView),
      );
      final startFade = find.byKey(
        const Key('exercise_category_scroll_affordance_start'),
      );
      final endFade = find.byKey(
        const Key('exercise_category_scroll_affordance_end'),
      );

      expect(startFade, findsNothing);
      expect(endFade, findsOneWidget);

      await tester.drag(scrollerFinder, const Offset(-200, 0));
      await tester.pumpAndSettle();
      expect(startFade, findsOneWidget);
      expect(endFade, findsOneWidget);

      final fullBody = find.byKey(const Key('exercise_category_full_body'));
      await tester.ensureVisible(fullBody);
      await tester.pumpAndSettle();
      expect(startFade, findsOneWidget);
      expect(endFade, findsNothing);

      await tester.tap(fullBody);
      await tester.pumpAndSettle();
      expect(tester.widget<FilterChip>(fullBody).selected, isTrue);

      final allChip = find.byKey(const Key('exercise_category_all'));
      await tester.ensureVisible(allChip);
      await tester.pumpAndSettle();
      expect(startFade, findsNothing);
      expect(endFade, findsOneWidget);

      await tester.tap(allChip);
      await tester.pumpAndSettle();
      expect(tester.widget<FilterChip>(allChip).selected, isTrue);
      expect(find.text('56 exercises'), findsOneWidget);
    },
  );

  testWidgets('searches secondary muscles and selects every category chip', (
    tester,
  ) async {
    await _open(tester);

    await tester.enterText(
      find.byKey(const Key('exercise_search_field')),
      'Triceps',
    );
    await tester.pumpAndSettle();
    expect(find.text('Barbell Bench Press'), findsOneWidget);

    await tester.tap(find.byKey(const Key('exercise_search_clear')));
    await tester.pumpAndSettle();

    for (final categoryId in const [
      'chest',
      'back',
      'shoulders',
      'biceps',
      'triceps',
      'forearms',
      'legs',
      'glutes',
      'calves',
      'core',
      'cardio',
      'full_body',
    ]) {
      final chipFinder = find.byKey(Key('exercise_category_$categoryId'));
      await tester.ensureVisible(chipFinder);
      await tester.pumpAndSettle();
      await tester.tap(chipFinder);
      await tester.pumpAndSettle();
      expect(tester.widget<FilterChip>(chipFinder).selected, isTrue);
    }

    final allChip = find.byKey(const Key('exercise_category_all'));
    await tester.ensureVisible(allChip);
    await tester.pumpAndSettle();
    await tester.tap(allChip);
    await tester.pumpAndSettle();
    expect(tester.widget<FilterChip>(allChip).selected, isTrue);
    expect(find.text('56 exercises'), findsOneWidget);
  });

  testWidgets(
    'exercise library header aligns heading and Add exercise across widths',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1;

      const widths = <double>[320, 360, 393, 480, 600, 720, 840, 1280];
      for (final width in widths) {
        tester.view.physicalSize = Size(width, 900);
        await _open(tester);

        final headerRect = tester.getRect(
          find.byKey(const Key('exercise_library_heading')),
        );
        final titleFinder = find.text('Exercise Library');
        final titleRect = tester.getRect(titleFinder);
        final buttonRect = tester.getRect(
          find.byKey(const Key('add_custom_exercise')),
        );
        final subtitleRect = tester.getRect(
          find.text('Browse by category or search name, muscle, or equipment.'),
        );
        final metadataRect = tester.getRect(
          find.text('56 built-in offline · 0 custom'),
        );
        final titleLineHeight =
            (tester.widget<Text>(titleFinder).style?.fontSize ?? 22) *
            (tester.widget<Text>(titleFinder).style?.height ?? 1.28);

        expect(titleRect.left, closeTo(headerRect.left, 0.01));
        expect(buttonRect.height, greaterThanOrEqualTo(48));
        if (width >= 480) {
          expect(titleRect.height, lessThan(titleLineHeight * 1.5));
        }
        final isInline =
            buttonRect.left >= titleRect.right - 0.01 &&
            (buttonRect.center.dy - titleRect.center.dy).abs() < 2.0;
        final isStacked =
            buttonRect.top >= titleRect.bottom - 0.01 &&
            (buttonRect.left - headerRect.left).abs() < 0.01;
        expect(isInline || isStacked, isTrue);
        if (isInline) {
          expect(buttonRect.right, closeTo(headerRect.right, 0.01));
        }
        expect(
          subtitleRect.top,
          greaterThanOrEqualTo(buttonRect.bottom - 0.01),
        );
        expect(subtitleRect.top, greaterThanOrEqualTo(titleRect.bottom - 0.01));
        expect(
          metadataRect.top,
          greaterThanOrEqualTo(subtitleRect.bottom - 0.01),
        );
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'custom loading and error transitions keep search, filters, and result count vertically stable',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 800);

      final loadingCompleter =
          Completer<ExerciseRepositoryResult<List<Exercise>>>();
      final repo = _ControlledExerciseRepository(
        customQueue: [loadingCompleter.future],
      );
      final refreshVersion = ValueNotifier<int>(0);
      addTearDown(refreshVersion.dispose);

      await tester.pumpWidget(
        ValueListenableBuilder<int>(
          valueListenable: refreshVersion,
          builder: (_, version, _) => ExerciseRepositoryScope(
            repository: repo,
            child: _reducedMotionApp(
              MaterialApp(
                theme: AppTheme.light,
                home: Scaffold(body: WorkoutsPage(refreshVersion: version)),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final searchFinder = find.byKey(const Key('exercise_search_field'));
      final filtersFinder = find.byKey(const Key('exercise_category_filters'));
      final countFinder = find.byKey(
        const Key('exercise_library_result_count'),
      );
      final loadingSearchTop = tester.getRect(searchFinder).top;
      final loadingFiltersTop = tester.getRect(filtersFinder).top;
      final loadingCountTop = tester.getRect(countFinder).top;
      expect(find.byType(LinearProgressIndicator), findsOneWidget);

      // Complete loading -> no vertical shift in search, filters, or result count.
      loadingCompleter.complete(const ExerciseRepositorySuccess([]));
      await tester.pumpAndSettle();
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(tester.getRect(searchFinder).top, closeTo(loadingSearchTop, 0.01));
      expect(
        tester.getRect(filtersFinder).top,
        closeTo(loadingFiltersTop, 0.01),
      );
      expect(tester.getRect(countFinder).top, closeTo(loadingCountTop, 0.01));

      // Trigger failure -> controls stay anchored and semantic error banner renders.
      repo.nextCustomResult = const ExerciseRepositoryFailure(
        ExerciseRepositoryFailureKind.unavailable,
      );
      refreshVersion.value++;
      await tester.pumpAndSettle();
      expect(tester.getRect(searchFinder).top, closeTo(loadingSearchTop, 0.01));
      expect(
        tester.getRect(filtersFinder).top,
        closeTo(loadingFiltersTop, 0.01),
      );
      expect(tester.getRect(countFinder).top, closeTo(loadingCountTop, 0.01));

      final errorText = find.byKey(const Key('custom_exercise_load_error'));
      final retryButton = find.byKey(const Key('custom_exercise_retry'));
      expect(errorText, findsOneWidget);
      expect(retryButton, findsOneWidget);
      expect(tester.getSize(retryButton).height, greaterThanOrEqualTo(48));

      final theme = Theme.of(tester.element(errorText));
      final banner = tester.widget<DecoratedBox>(
        find.ancestor(of: errorText, matching: find.byType(DecoratedBox)).first,
      );
      expect(
        (banner.decoration as BoxDecoration).color,
        theme.colorScheme.errorContainer,
      );
      expect(
        tester.widget<Text>(errorText).style?.color,
        theme.colorScheme.onErrorContainer,
      );
      expect(tester.takeException(), isNull);

      // Verify stacked retry error banner fits cleanly at 320px and 2.0x text scale.
      tester.view.physicalSize = const Size(320, 720);
      await tester.pumpWidget(const SizedBox.shrink());
      await _open(tester, repository: repo, textScale: 2.0);
      final narrowRetry = find.byKey(const Key('custom_exercise_retry'));
      await tester.scrollUntilVisible(
        narrowRetry,
        200,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('exercise_library_scroll')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      expect(narrowRetry, findsOneWidget);
      expect(tester.getSize(narrowRetry).height, greaterThanOrEqualTo(48));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'workout section switcher uses refined tonal control without icons or SegmentedButton',
    (tester) async {
      await _open(tester);

      final switcher = find.byKey(const Key('workout_section_switcher'));
      final heading = find.byKey(const Key('exercise_library_heading'));
      expect(switcher, findsOneWidget);
      expect(heading, findsOneWidget);

      expect(
        find.descendant(
          of: switcher,
          matching: find.byType(SegmentedButton<int>),
        ),
        findsNothing,
      );
      expect(
        find.descendant(of: switcher, matching: find.byType(Icon)),
        findsNothing,
      );

      final theme = Theme.of(tester.element(switcher));
      for (final label in const ['Library', 'Log Workout', 'Templates']) {
        final labelFinder = find.descendant(
          of: switcher,
          matching: find.text(label),
        );
        expect(labelFinder, findsOneWidget);

        final inkWellFinder = find.descendant(
          of: switcher,
          matching: find.ancestor(
            of: labelFinder,
            matching: find.byType(InkWell),
          ),
        );
        final tapTargetSize = tester.getSize(inkWellFinder);
        expect(tapTargetSize.width, greaterThanOrEqualTo(48));
        expect(tapTargetSize.height, greaterThanOrEqualTo(48));

        final pillFinder = find.ancestor(
          of: labelFinder,
          matching: find.byType(DecoratedBox),
        );
        final pillDecoration =
            tester.widget<DecoratedBox>(pillFinder.first).decoration
                as BoxDecoration;
        final textStyle = tester.widget<Text>(labelFinder).style;
        if (label == 'Library') {
          expect(pillDecoration.color, theme.colorScheme.primaryContainer);
          expect(textStyle?.color, theme.colorScheme.onPrimaryContainer);
          expect(textStyle?.fontWeight, FontWeight.w700);
        } else {
          expect(pillDecoration.color, Colors.transparent);
          expect(textStyle?.color, theme.colorScheme.onSurfaceVariant);
          expect(textStyle?.fontWeight, FontWeight.w500);
        }
      }

      final switcherRect = tester.getRect(switcher);
      final headingRect = tester.getRect(heading);
      expect(headingRect.top - switcherRect.bottom, closeTo(16, 0.01));
    },
  );

  testWidgets(
    'workout section switcher exposes button semantics and navigates cleanly',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        await _open(tester);

        final switcher = find.byKey(const Key('workout_section_switcher'));
        _expectSwitcherSegmentSemantics(
          tester,
          switcher,
          'Library',
          expectedSelected: true,
        );
        _expectSwitcherSegmentSemantics(
          tester,
          switcher,
          'Log Workout',
          expectedSelected: false,
        );
        _expectSwitcherSegmentSemantics(
          tester,
          switcher,
          'Templates',
          expectedSelected: false,
        );

        await tester.tap(
          find.descendant(of: switcher, matching: find.text('Log Workout')),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('workout_logging_scroll')), findsOneWidget);
        expect(find.text('Strength exercise'), findsOneWidget);
        expect(switcher, findsOneWidget);
        _expectSwitcherSegmentSemantics(
          tester,
          switcher,
          'Library',
          expectedSelected: false,
        );
        _expectSwitcherSegmentSemantics(
          tester,
          switcher,
          'Log Workout',
          expectedSelected: true,
        );
        _expectSwitcherSegmentSemantics(
          tester,
          switcher,
          'Templates',
          expectedSelected: false,
        );

        final loggingBack = find.descendant(
          of: switcher,
          matching: find.text('Library'),
        );
        await tester.ensureVisible(loggingBack);
        await tester.pumpAndSettle();
        await tester.tap(loggingBack);
        await tester.pumpAndSettle();
        expect(switcher, findsOneWidget);
        _expectSwitcherSegmentSemantics(
          tester,
          switcher,
          'Library',
          expectedSelected: true,
        );
        _expectSwitcherSegmentSemantics(
          tester,
          switcher,
          'Log Workout',
          expectedSelected: false,
        );

        await tester.tap(
          find.descendant(of: switcher, matching: find.text('Templates')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('workout_templates_heading')),
          findsOneWidget,
        );
        expect(switcher, findsOneWidget);
        expect(
          find.byKey(const Key('templates_back_to_library')),
          findsNothing,
        );
        expect(find.byKey(const Key('templates_open_logging')), findsNothing);
        _expectSwitcherSegmentSemantics(
          tester,
          switcher,
          'Library',
          expectedSelected: false,
        );
        _expectSwitcherSegmentSemantics(
          tester,
          switcher,
          'Log Workout',
          expectedSelected: false,
        );
        _expectSwitcherSegmentSemantics(
          tester,
          switcher,
          'Templates',
          expectedSelected: true,
        );

        final templatesBack = find.descendant(
          of: switcher,
          matching: find.text('Library'),
        );
        await tester.ensureVisible(templatesBack);
        await tester.pumpAndSettle();
        await tester.tap(templatesBack);
        await tester.pumpAndSettle();
        expect(switcher, findsOneWidget);
        _expectSwitcherSegmentSemantics(
          tester,
          switcher,
          'Library',
          expectedSelected: true,
        );
        _expectSwitcherSegmentSemantics(
          tester,
          switcher,
          'Templates',
          expectedSelected: false,
        );
        expect(tester.takeException(), isNull);
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'workout section switcher adapts across responsive widths without overflow',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1;

      const widths = <double>[320, 360, 390, 480, 600, 720, 840, 1280];
      for (final width in widths) {
        tester.view.physicalSize = Size(width, 900);
        await _open(tester);

        final switcher = find.byKey(const Key('workout_section_switcher'));
        final heading = find.byKey(const Key('exercise_library_heading'));
        expect(switcher, findsOneWidget);

        final track = find
            .descendant(of: switcher, matching: find.byType(DecoratedBox))
            .first;
        final trackRect = tester.getRect(track);
        final headingRect = tester.getRect(heading);
        expect(trackRect.left, closeTo(headingRect.left, 0.01));

        final segmentCentersY = <double>[];
        for (final label in const ['Library', 'Log Workout', 'Templates']) {
          final labelFinder = find.descendant(
            of: switcher,
            matching: find.text(label),
          );
          expect(labelFinder, findsOneWidget);
          final inkWellFinder = find.descendant(
            of: switcher,
            matching: find.ancestor(
              of: labelFinder,
              matching: find.byType(InkWell),
            ),
          );
          final tapSize = tester.getSize(inkWellFinder);
          expect(tapSize.width, greaterThanOrEqualTo(48));
          expect(tapSize.height, greaterThanOrEqualTo(48));
          segmentCentersY.add(tester.getRect(inkWellFinder).center.dy);
        }

        if (width >= 600) {
          expect(trackRect.width, lessThanOrEqualTo(460.01));
          expect(
            (segmentCentersY[0] - segmentCentersY[1]).abs(),
            lessThan(1.0),
          );
          expect(
            (segmentCentersY[1] - segmentCentersY[2]).abs(),
            lessThan(1.0),
          );
        } else {
          expect(trackRect.width, lessThanOrEqualTo(headingRect.width + 0.01));
        }
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'workout section switcher handles dark theme and enlarged text cleanly',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1;

      const matrix = <({double width, ThemeMode theme, double textScale})>[
        (width: 320, theme: ThemeMode.dark, textScale: 1.5),
        (width: 320, theme: ThemeMode.light, textScale: 2.0),
        (width: 390, theme: ThemeMode.dark, textScale: 2.0),
        (width: 600, theme: ThemeMode.light, textScale: 1.5),
        (width: 840, theme: ThemeMode.dark, textScale: 2.0),
        (width: 1280, theme: ThemeMode.light, textScale: 2.0),
      ];

      for (final entry in matrix) {
        tester.view.physicalSize = Size(entry.width, 900);
        await _open(tester, themeMode: entry.theme, textScale: entry.textScale);

        final switcher = find.byKey(const Key('workout_section_switcher'));
        expect(switcher, findsOneWidget);
        expect(
          Theme.of(tester.element(switcher)).brightness,
          entry.theme == ThemeMode.dark ? Brightness.dark : Brightness.light,
        );

        for (final label in const ['Library', 'Log Workout', 'Templates']) {
          final labelFinder = find.descendant(
            of: switcher,
            matching: find.text(label),
          );
          expect(labelFinder, findsOneWidget);
          final inkWellFinder = find.descendant(
            of: switcher,
            matching: find.ancestor(
              of: labelFinder,
              matching: find.byType(InkWell),
            ),
          );
          final tapSize = tester.getSize(inkWellFinder);
          expect(tapSize.width, greaterThanOrEqualTo(48));
          expect(tapSize.height, greaterThanOrEqualTo(48));
        }
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'exercise cards use inline dot-separated metadata without pill clutter or duplicate category',
    (tester) async {
      final repository = LocalExerciseRepository(
        customGateway: _LibraryGateway(),
      );
      await _open(tester, repository: repository);

      final benchRow = find.byKey(
        const Key('exercise_item_barbell_bench_press'),
      );
      expect(benchRow, findsOneWidget);
      expect(
        find.descendant(of: benchRow, matching: find.text('Targets Chest')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: benchRow, matching: find.text('Intermediate')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: benchRow, matching: find.text('Barbell, Bench')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: benchRow, matching: find.text('Built-in')),
        findsNothing,
      );
      expect(
        find.descendant(of: benchRow, matching: find.text('·')),
        findsNWidgets(2),
      );
      // Category 'Chest' duplicates 'Targets Chest' and must not repeat.
      expect(
        find.descendant(of: benchRow, matching: find.text('Chest')),
        findsNothing,
      );
      // No pill chips or boxed badges for built-in rows.
      expect(
        find.descendant(of: benchRow, matching: find.byType(DecoratedBox)),
        findsNothing,
      );

      // Distinct category and primary muscle remain visible together.
      await tester.enterText(
        find.byKey(const Key('exercise_search_field')),
        'Lat Pulldown',
      );
      await tester.pumpAndSettle();
      final latRow = find.byKey(const Key('exercise_item_lat_pulldown'));
      expect(latRow, findsOneWidget);
      expect(
        find.descendant(of: latRow, matching: find.text('Back')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: latRow, matching: find.text('Targets Lats')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: latRow, matching: find.text('Beginner')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: latRow, matching: find.text('Cable Machine')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: latRow, matching: find.text('Built-in')),
        findsNothing,
      );

      // Custom exercise keeps compact tertiary badge and omits duplicate Biceps category.
      await tester.enterText(
        find.byKey(const Key('exercise_search_field')),
        'Kneeling Cable Curl',
      );
      await tester.pumpAndSettle();
      final customRow = find.byKey(
        const Key('exercise_item_223e4567-e89b-42d3-a456-426614174001'),
      );
      expect(customRow, findsOneWidget);
      expect(
        find.descendant(of: customRow, matching: find.text('Custom')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: customRow, matching: find.text('Built-in')),
        findsNothing,
      );
      expect(
        find.descendant(of: customRow, matching: find.text('Biceps')),
        findsNothing,
      );
      expect(
        find.descendant(of: customRow, matching: find.text('Targets Biceps')),
        findsOneWidget,
      );

      final customBadges = tester.widgetList<DecoratedBox>(
        find.descendant(of: customRow, matching: find.byType(DecoratedBox)),
      );
      expect(customBadges.length, 1);
      final badgeDecoration = customBadges.single.decoration as BoxDecoration;
      final theme = Theme.of(tester.element(customRow));
      expect(badgeDecoration.color, theme.colorScheme.tertiaryContainer);
      expect(
        badgeDecoration.borderRadius,
        BorderRadius.circular(AppRadii.compact),
      );
    },
  );

  testWidgets(
    'exercise cards center chevron, expose button semantics without duplicate label, and navigate',
    (tester) async {
      Exercise? selected;
      final semantics = tester.ensureSemantics();
      try {
        await _open(
          tester,
          onExerciseSelected: (exercise) async {
            selected = exercise;
            return null;
          },
        );

        final scrollable = find
            .descendant(
              of: find.byKey(const Key('exercise_library_scroll')),
              matching: find.byType(Scrollable),
            )
            .first;
        final countFinder = find.byKey(
          const Key('exercise_library_result_count'),
        );
        await tester.scrollUntilVisible(
          countFinder,
          200,
          scrollable: scrollable,
        );
        await tester.pumpAndSettle();
        expect(tester.widget<Text>(countFinder).data, '56 exercises');

        final row = find.byKey(const Key('exercise_item_barbell_bench_press'));
        await tester.scrollUntilVisible(row, 200, scrollable: scrollable);
        await tester.ensureVisible(row);
        await tester.pumpAndSettle();

        final chevronFinder = find.descendant(
          of: row,
          matching: find.byIcon(Icons.chevron_right),
        );
        expect(chevronFinder, findsOneWidget);
        expect(tester.widget<Icon>(chevronFinder).semanticLabel, isNull);
        expect(
          (tester.getRect(chevronFinder).center.dy -
                  tester.getRect(row).center.dy)
              .abs(),
          lessThan(1.0),
        );

        final semanticsData = tester.getSemantics(row).getSemanticsData();
        expect(semanticsData.flagsCollection.isButton, isTrue);
        expect(semanticsData.hasAction(SemanticsAction.tap), isTrue);
        expect(
          semanticsData.label,
          isNot(contains('Open Barbell Bench Press')),
        );
        expect(
          RegExp('Barbell Bench Press').allMatches(semanticsData.label).length,
          1,
        );
        expect(semanticsData.label, contains('Targets Chest'));
        expect(semanticsData.label, isNot(contains('·')));

        await tester.tap(row);
        await tester.pumpAndSettle();
        expect(selected?.id, 'barbell_bench_press');
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'exercise results and inline metadata handle responsive widths, dark mode, and enlarged text',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1;

      const cases = <({double width, ThemeMode theme, double textScale})>[
        (width: 320, theme: ThemeMode.light, textScale: 1.0),
        (width: 320, theme: ThemeMode.dark, textScale: 2.0),
        (width: 390, theme: ThemeMode.light, textScale: 1.5),
        (width: 720, theme: ThemeMode.dark, textScale: 1.5),
        (width: 840, theme: ThemeMode.light, textScale: 2.0),
        (width: 1280, theme: ThemeMode.dark, textScale: 2.0),
      ];

      final repository = LocalExerciseRepository(
        customGateway: _LibraryGateway(),
      );

      for (final testCase in cases) {
        tester.view.physicalSize = Size(testCase.width, 900);
        await tester.pumpWidget(const SizedBox.shrink());
        await _open(
          tester,
          repository: repository,
          themeMode: testCase.theme,
          textScale: testCase.textScale,
        );

        final scrollable = find
            .descendant(
              of: find.byKey(const Key('exercise_library_scroll')),
              matching: find.byType(Scrollable),
            )
            .first;
        final countFinder = find.byKey(
          const Key('exercise_library_result_count'),
        );
        await tester.scrollUntilVisible(
          countFinder,
          200,
          scrollable: scrollable,
        );
        await tester.pumpAndSettle();
        expect(countFinder, findsOneWidget);
        expect(
          Theme.of(tester.element(countFinder)).brightness,
          testCase.theme == ThemeMode.dark ? Brightness.dark : Brightness.light,
        );
        final countRect = tester.getRect(countFinder);

        final benchRow = find.byKey(
          const Key('exercise_item_barbell_bench_press'),
        );
        await tester.scrollUntilVisible(benchRow, 200, scrollable: scrollable);
        await tester.pumpAndSettle();
        expect(benchRow, findsOneWidget);
        expect(
          find.descendant(
            of: benchRow,
            matching: find.byType(SingleChildScrollView),
          ),
          findsNothing,
        );

        final cardRect = tester.getRect(benchRow);
        expect(cardRect.left, closeTo(countRect.left, 0.01));
        expect(
          cardRect.width,
          lessThanOrEqualTo(AppSizes.pageContentWide + 0.01),
        );
        expect(cardRect.height, greaterThanOrEqualTo(48));
        expect(
          find.descendant(of: benchRow, matching: find.text('Targets Chest')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: benchRow, matching: find.text('Built-in')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'log workout subpage shows section switcher at top with Log Workout selected and no redundant navigation buttons',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        await _open(tester);
        await _openManualStrengthLogger(tester);

        final switcher = find.byKey(const Key('workout_section_switcher'));
        final heading = find.byKey(const Key('manual_workout_heading'));
        expect(switcher, findsOneWidget);
        expect(heading, findsOneWidget);

        // Redundant buttons below the introduction are removed.
        expect(find.byKey(const Key('logging_back_to_library')), findsNothing);
        expect(find.byKey(const Key('logging_open_templates')), findsNothing);
        expect(find.widgetWithText(OutlinedButton, 'Library'), findsNothing);
        expect(find.widgetWithText(OutlinedButton, 'Templates'), findsNothing);

        // Switcher sits directly above the heading with matching 16px gap and left alignment.
        final switcherRect = tester.getRect(switcher);
        final headingRect = tester.getRect(heading);
        expect(switcherRect.left, closeTo(headingRect.left, 0.01));
        expect(headingRect.top - switcherRect.bottom, closeTo(16, 0.01));

        // Log Workout segment is visibly and semantically selected.
        final theme = Theme.of(tester.element(switcher));
        for (final label in const ['Library', 'Log Workout', 'Templates']) {
          final labelFinder = find.descendant(
            of: switcher,
            matching: find.text(label),
          );
          expect(labelFinder, findsOneWidget);

          final pillFinder = find.ancestor(
            of: labelFinder,
            matching: find.byType(DecoratedBox),
          );
          final pillDecoration =
              tester.widget<DecoratedBox>(pillFinder.first).decoration
                  as BoxDecoration;
          final textStyle = tester.widget<Text>(labelFinder).style;
          if (label == 'Log Workout') {
            expect(pillDecoration.color, theme.colorScheme.primaryContainer);
            expect(textStyle?.color, theme.colorScheme.onPrimaryContainer);
            expect(textStyle?.fontWeight, FontWeight.w700);
          } else {
            expect(pillDecoration.color, Colors.transparent);
            expect(textStyle?.color, theme.colorScheme.onSurfaceVariant);
            expect(textStyle?.fontWeight, FontWeight.w500);
          }

          _expectSwitcherSegmentSemantics(
            tester,
            switcher,
            label,
            expectedSelected: label == 'Log Workout',
          );
        }
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'log workout subpage displays updated introductory copy without old timer text',
    (tester) async {
      await _open(tester);
      await _openManualStrengthLogger(tester);

      final heading = find.byKey(const Key('manual_workout_heading'));
      expect(heading, findsOneWidget);
      expect(
        find.descendant(of: heading, matching: find.text('Log Workout')),
        findsOneWidget,
      );

      const expectedIntro =
          'Record your completed exercise, track your performance, and keep your workout history up to date.';
      final introFinder = find.descendant(
        of: heading,
        matching: find.text(expectedIntro),
      );
      expect(introFinder, findsOneWidget);

      final theme = Theme.of(tester.element(heading));
      final introStyle = tester.widget<Text>(introFinder).style;
      expect(introStyle?.fontSize, theme.textTheme.bodyMedium?.fontSize);
      expect(introStyle?.color, theme.colorScheme.onSurfaceVariant);

      expect(
        find.text(
          'Record an exercise you have already completed. Enter actual values; no live timer is used.',
        ),
        findsNothing,
      );
      expect(find.textContaining('no live timer'), findsNothing);
    },
  );

  testWidgets(
    'log workout switcher navigates to Library and Templates and appears once per subpage',
    (tester) async {
      await _open(tester);

      final switcher = find.byKey(const Key('workout_section_switcher'));
      expect(switcher, findsOneWidget);

      // Library -> Log Workout
      await tester.tap(
        find.descendant(of: switcher, matching: find.text('Log Workout')),
      );
      await tester.pumpAndSettle();
      expect(switcher, findsOneWidget);
      expect(find.byKey(const Key('manual_workout_heading')), findsOneWidget);

      // Log Workout -> Library
      await tester.tap(
        find.descendant(of: switcher, matching: find.text('Library')),
      );
      await tester.pumpAndSettle();
      expect(switcher, findsOneWidget);
      expect(find.byKey(const Key('exercise_library_heading')), findsOneWidget);

      // Library -> Log Workout -> Templates
      await tester.tap(
        find.descendant(of: switcher, matching: find.text('Log Workout')),
      );
      await tester.pumpAndSettle();
      expect(switcher, findsOneWidget);
      await tester.tap(
        find.descendant(of: switcher, matching: find.text('Templates')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('workout_templates_heading')),
        findsOneWidget,
      );
      expect(switcher, findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'log workout switcher handles responsive widths, dark theme, and enlarged text cleanly',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1;

      const cases = <({double width, ThemeMode theme, double textScale})>[
        (width: 320, theme: ThemeMode.dark, textScale: 2.0),
        (width: 390, theme: ThemeMode.light, textScale: 1.5),
        (width: 720, theme: ThemeMode.dark, textScale: 1.5),
        (width: 1280, theme: ThemeMode.light, textScale: 2.0),
      ];

      for (final testCase in cases) {
        tester.view.physicalSize = Size(testCase.width, 900);
        await tester.pumpWidget(const SizedBox.shrink());
        await _open(
          tester,
          themeMode: testCase.theme,
          textScale: testCase.textScale,
        );
        await _openManualStrengthLogger(tester);

        final switcher = find.byKey(const Key('workout_section_switcher'));
        final heading = find.byKey(const Key('manual_workout_heading'));
        expect(switcher, findsOneWidget);
        expect(heading, findsOneWidget);

        for (final label in const ['Library', 'Log Workout', 'Templates']) {
          final labelFinder = find.descendant(
            of: switcher,
            matching: find.text(label),
          );
          expect(labelFinder, findsOneWidget);
          final inkWellFinder = find.descendant(
            of: switcher,
            matching: find.ancestor(
              of: labelFinder,
              matching: find.byType(InkWell),
            ),
          );
          final tapSize = tester.getSize(inkWellFinder);
          expect(tapSize.width, greaterThanOrEqualTo(48));
          expect(tapSize.height, greaterThanOrEqualTo(48));
        }
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'templates subpage shows section switcher at top with Templates selected, no redundant buttons, and working navigation',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        await _open(tester);

        final switcher = find.byKey(const Key('workout_section_switcher'));
        await tester.tap(
          find.descendant(of: switcher, matching: find.text('Templates')),
        );
        await tester.pumpAndSettle();

        final heading = find.byKey(const Key('workout_templates_heading'));
        expect(switcher, findsOneWidget);
        expect(heading, findsOneWidget);

        // Redundant lower navigation controls are removed.
        expect(
          find.byKey(const Key('templates_back_to_library')),
          findsNothing,
        );
        expect(find.byKey(const Key('templates_open_logging')), findsNothing);
        expect(find.widgetWithText(TextButton, 'Library'), findsNothing);
        expect(find.widgetWithText(TextButton, 'Log Workout'), findsNothing);

        // Switcher sits at the top with consistent 16px top padding, left alignment, and 16px gap above heading.
        final switcherRect = tester.getRect(switcher);
        final headingRect = tester.getRect(heading);
        expect(switcherRect.top, closeTo(16, 0.01));
        expect(switcherRect.left, closeTo(headingRect.left, 0.01));
        expect(headingRect.top - switcherRect.bottom, closeTo(16, 0.01));

        // Templates segment is visibly and semantically selected.
        final theme = Theme.of(tester.element(switcher));
        for (final label in const ['Library', 'Log Workout', 'Templates']) {
          final labelFinder = find.descendant(
            of: switcher,
            matching: find.text(label),
          );
          expect(labelFinder, findsOneWidget);

          final pillFinder = find.ancestor(
            of: labelFinder,
            matching: find.byType(DecoratedBox),
          );
          final pillDecoration =
              tester.widget<DecoratedBox>(pillFinder.first).decoration
                  as BoxDecoration;
          final textStyle = tester.widget<Text>(labelFinder).style;
          if (label == 'Templates') {
            expect(pillDecoration.color, theme.colorScheme.primaryContainer);
            expect(textStyle?.color, theme.colorScheme.onPrimaryContainer);
            expect(textStyle?.fontWeight, FontWeight.w700);
          } else {
            expect(pillDecoration.color, Colors.transparent);
            expect(textStyle?.color, theme.colorScheme.onSurfaceVariant);
            expect(textStyle?.fontWeight, FontWeight.w500);
          }

          _expectSwitcherSegmentSemantics(
            tester,
            switcher,
            label,
            expectedSelected: label == 'Templates',
          );
        }

        // Templates -> Log Workout via shared top navigation.
        await tester.tap(
          find.descendant(of: switcher, matching: find.text('Log Workout')),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('manual_workout_heading')), findsOneWidget);
        expect(switcher, findsOneWidget);

        // Log Workout -> Templates -> Library via shared top navigation.
        await tester.tap(
          find.descendant(of: switcher, matching: find.text('Templates')),
        );
        await tester.pumpAndSettle();
        expect(heading, findsOneWidget);

        await tester.tap(
          find.descendant(of: switcher, matching: find.text('Library')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('exercise_library_heading')),
          findsOneWidget,
        );
        expect(switcher, findsOneWidget);
        expect(tester.takeException(), isNull);
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'templates subpage displays updated subtitle without live-session wording',
    (tester) async {
      await _open(tester);
      final switcher = find.byKey(const Key('workout_section_switcher'));
      await tester.tap(
        find.descendant(of: switcher, matching: find.text('Templates')),
      );
      await tester.pumpAndSettle();

      final heading = find.byKey(const Key('workout_templates_heading'));
      expect(heading, findsOneWidget);
      final titleFinder = find.descendant(
        of: heading,
        matching: find.text('Workout Templates'),
      );
      expect(titleFinder, findsOneWidget);

      const expectedSubtitle =
          'Create and organize reusable workout plans so you can log routines faster.';
      final subtitleFinder = find.descendant(
        of: heading,
        matching: find.text(expectedSubtitle),
      );
      expect(subtitleFinder, findsOneWidget);

      final theme = Theme.of(tester.element(heading));
      expect(
        tester.widget<Text>(titleFinder).style?.fontSize,
        theme.textTheme.headlineSmall?.fontSize,
      );
      final subtitleStyle = tester.widget<Text>(subtitleFinder).style;
      expect(subtitleStyle?.fontSize, theme.textTheme.bodyMedium?.fontSize);
      expect(subtitleStyle?.color, theme.colorScheme.onSurfaceVariant);

      expect(
        find.text(
          'Saved plans for recording completed workouts. Templates do not start a live session.',
        ),
        findsNothing,
      );
      expect(find.textContaining('live session'), findsNothing);
    },
  );

  testWidgets(
    'templates header aligns heading and Create across widths and enlarged text without overflow',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1;

      const widths = <double>[320, 360, 390, 480, 600, 720, 840, 1280];
      for (final width in widths) {
        tester.view.physicalSize = Size(width, 900);
        await tester.pumpWidget(const SizedBox.shrink());
        await _open(tester);

        final switcher = find.byKey(const Key('workout_section_switcher'));
        await tester.tap(
          find.descendant(of: switcher, matching: find.text('Templates')),
        );
        await tester.pumpAndSettle();

        final headerRect = tester.getRect(
          find.byKey(const Key('workout_templates_heading')),
        );
        final titleFinder = find.text('Workout Templates');
        final titleRect = tester.getRect(titleFinder);
        final buttonRect = tester.getRect(
          find.byKey(const Key('create_workout_template')),
        );
        final subtitleRect = tester.getRect(
          find.text(
            'Create and organize reusable workout plans so you can log routines faster.',
          ),
        );

        expect(titleRect.left, closeTo(headerRect.left, 0.01));
        expect(buttonRect.height, greaterThanOrEqualTo(48));
        if (width >= 600) {
          expect(titleRect.right, lessThan(buttonRect.left));
          expect(buttonRect.right, closeTo(headerRect.right, 0.01));
          expect(
            (buttonRect.center.dy - titleRect.center.dy).abs(),
            lessThan(2.0),
          );
          expect(subtitleRect.top, greaterThanOrEqualTo(buttonRect.bottom));
        } else {
          expect(buttonRect.top, greaterThanOrEqualTo(titleRect.bottom));
          expect(buttonRect.left, closeTo(headerRect.left, 0.01));
          expect(subtitleRect.top, greaterThanOrEqualTo(buttonRect.bottom));
        }
        expect(subtitleRect.top, greaterThanOrEqualTo(titleRect.bottom));
        expect(tester.takeException(), isNull);
      }

      const scaledCases = <({double width, ThemeMode theme, double textScale})>[
        (width: 320, theme: ThemeMode.dark, textScale: 2.0),
        (width: 720, theme: ThemeMode.dark, textScale: 1.5),
      ];
      for (final testCase in scaledCases) {
        tester.view.physicalSize = Size(testCase.width, 900);
        await tester.pumpWidget(const SizedBox.shrink());
        await _open(
          tester,
          themeMode: testCase.theme,
          textScale: testCase.textScale,
        );

        final switcher = find.byKey(const Key('workout_section_switcher'));
        await tester.tap(
          find.descendant(of: switcher, matching: find.text('Templates')),
        );
        await tester.pumpAndSettle();

        expect(switcher, findsOneWidget);
        expect(
          find.byKey(const Key('workout_templates_heading')),
          findsOneWidget,
        );
        final createRect = tester.getRect(
          find.byKey(const Key('create_workout_template')),
        );
        expect(createRect.height, greaterThanOrEqualTo(48));
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'recent workout logs display strength entries with sets, reps, weight, duration, date/time, and delete action',
    (tester) async {
      final t1 = DateTime.utc(2026, 12, 18, 9, 30);
      final sessions = _UnifiedWorkoutLogRepository(
        initialSessions: [
          WorkoutSession(
            id: '123e4567-e89b-42d3-a456-426614174501',
            ownerId: cardioTestOwner,
            name: 'Barbell Bench Press',
            startedAt: t1,
            completedAt: t1,
            recordedDurationSeconds: 221,
            isManualLog: true,
            status: WorkoutSessionStatus.completed,
          ),
        ],
        initialExercises: [
          WorkoutSessionExercise(
            id: '123e4567-e89b-42d3-a456-426614174601',
            sessionId: '123e4567-e89b-42d3-a456-426614174501',
            exercise: WorkoutExerciseReference(
              exerciseId: 'barbell_bench_press',
              isCustom: false,
            ),
            order: 1,
            plannedSets: 3,
          ),
        ],
      );
      final sets = _UnifiedWorkoutSetRepository(
        initialSets: [
          WorkoutSet(
            id: '123e4567-e89b-42d3-a456-426614174701',
            ownerId: cardioTestOwner,
            sessionExerciseId: '123e4567-e89b-42d3-a456-426614174601',
            setNumber: 1,
            repetitions: 8,
            weightKg: 42.5,
            isCompleted: true,
            createdAt: t1,
            updatedAt: t1,
          ),
          WorkoutSet(
            id: '123e4567-e89b-42d3-a456-426614174702',
            ownerId: cardioTestOwner,
            sessionExerciseId: '123e4567-e89b-42d3-a456-426614174601',
            setNumber: 2,
            repetitions: 9,
            weightKg: 42.5,
            isCompleted: true,
            createdAt: t1,
            updatedAt: t1,
          ),
          WorkoutSet(
            id: '123e4567-e89b-42d3-a456-426614174703',
            ownerId: cardioTestOwner,
            sessionExerciseId: '123e4567-e89b-42d3-a456-426614174601',
            setNumber: 3,
            repetitions: 10,
            weightKg: 45,
            isCompleted: true,
            createdAt: t1,
            updatedAt: t1,
          ),
        ],
      );

      await _open(tester, sessions: sessions, sets: sets);
      await _openManualStrengthLogger(tester);

      final section = find.byKey(const Key('recent_workout_logs_section'));
      await tester.ensureVisible(section);
      await tester.pumpAndSettle();

      expect(find.text('Recent Workout Logs'), findsOneWidget);
      expect(
        find.text('Your saved strength and cardio activities, newest first.'),
        findsOneWidget,
      );

      final card = find.byKey(const Key('recent_workout_log_0'));
      expect(
        find.descendant(of: card, matching: find.text('Barbell Bench Press')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: card, matching: find.textContaining('Strength')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: card, matching: find.text('3 sets')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: card, matching: find.text('8–10 reps (27 total)')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: card, matching: find.text('42.5–45 kg total')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: card, matching: find.text('User-entered 3m 41s')),
        findsOneWidget,
      );

      final deleteButton = find.byKey(
        const Key(
          'recent_strength_delete_123e4567-e89b-42d3-a456-426614174501',
        ),
      );
      expect(
        tester.widget<IconButton>(deleteButton).tooltip,
        'Delete Barbell Bench Press log',
      );
      await tester.ensureVisible(deleteButton);
      await tester.pumpAndSettle();
      await tester.tap(deleteButton);
      await tester.pumpAndSettle();
      expect(find.text('Delete exercise log?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();

      expect(sessions.deleteCalls, 1);
      expect(
        find.byKey(const Key('recent_workout_logs_empty')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'recent workout logs display cardio entries and omit missing optional fields without fabricating zeros',
    (tester) async {
      final tNew = DateTime.utc(2026, 12, 18, 12, 0);
      final tOld = DateTime.utc(2026, 12, 18, 7, 15);
      final cardio = FakeCardioActivityRepository(
        initial: [
          CardioActivity(
            id: '123e4567-e89b-42d3-a456-426614174801',
            ownerUserId: cardioTestOwner,
            activityType: CardioActivityType.running,
            activityAt: tNew,
            durationSeconds: 1845,
            distanceKm: 6.5,
            caloriesBurnedKcal: 480,
            title: 'Morning Tempo',
            createdAt: tNew,
            updatedAt: tNew,
          ),
          CardioActivity(
            id: '123e4567-e89b-42d3-a456-426614174802',
            ownerUserId: cardioTestOwner,
            activityType: CardioActivityType.rowing,
            activityAt: tOld,
            durationSeconds: 900,
            distanceKm: null,
            caloriesBurnedKcal: null,
            title: null,
            createdAt: tOld,
            updatedAt: tOld,
          ),
        ],
      );

      await _open(tester, cardio: cardio);
      await _openManualStrengthLogger(tester);

      final first = find.byKey(const Key('recent_workout_log_0'));
      await tester.ensureVisible(first);
      await tester.pumpAndSettle();

      expect(
        find.descendant(of: first, matching: find.text('Morning Tempo')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: first, matching: find.textContaining('Running')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: first, matching: find.text('30m 45s')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: first, matching: find.text('6.5 km')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: first, matching: find.text('480 kcal')),
        findsOneWidget,
      );

      final second = find.byKey(const Key('recent_workout_log_1'));
      await tester.ensureVisible(second);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: second, matching: find.text('Rowing')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: second, matching: find.text('15m')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: second, matching: find.textContaining('km')),
        findsNothing,
      );
      expect(
        find.descendant(of: second, matching: find.textContaining('kcal')),
        findsNothing,
      );
    },
  );

  testWidgets(
    'recent workout logs combine strength and cardio in one unified feed sorted newest first',
    (tester) async {
      final t1 = DateTime.utc(2026, 12, 18, 6, 0);
      final t2 = DateTime.utc(2026, 12, 18, 12, 0);
      final t3 = DateTime.utc(2026, 12, 18, 16, 0);
      final t4 = DateTime.utc(2026, 12, 18, 20, 0);
      final sessions = _UnifiedWorkoutLogRepository(
        initialSessions: [
          WorkoutSession(
            id: '123e4567-e89b-42d3-a456-426614174511',
            ownerId: cardioTestOwner,
            name: 'Back Squat',
            startedAt: t3,
            completedAt: t3,
            recordedDurationSeconds: 300,
            isManualLog: true,
            status: WorkoutSessionStatus.completed,
          ),
          WorkoutSession(
            id: '123e4567-e89b-42d3-a456-426614174512',
            ownerId: cardioTestOwner,
            name: 'Overhead Press',
            startedAt: t1,
            completedAt: t1,
            recordedDurationSeconds: null,
            isManualLog: true,
            status: WorkoutSessionStatus.completed,
          ),
          WorkoutSession(
            id: '123e4567-e89b-42d3-a456-426614174513',
            ownerId: cardioTestOwner,
            name: 'Timed Push Day',
            startedAt: t4,
            completedAt: t4,
            recordedDurationSeconds: 1800,
            durationSource: WorkoutDurationSource.activeTimer,
            isManualLog: false,
            status: WorkoutSessionStatus.completed,
          ),
        ],
      );
      final cardio = FakeCardioActivityRepository(
        initial: [
          CardioActivity(
            id: '123e4567-e89b-42d3-a456-426614174811',
            ownerUserId: cardioTestOwner,
            activityType: CardioActivityType.swimming,
            activityAt: t4,
            durationSeconds: 2400,
            title: 'Evening Swim',
            createdAt: t4,
            updatedAt: t4,
          ),
          CardioActivity(
            id: '123e4567-e89b-42d3-a456-426614174812',
            ownerUserId: cardioTestOwner,
            activityType: CardioActivityType.walking,
            activityAt: t2,
            durationSeconds: 1200,
            title: 'Lunch Walk',
            createdAt: t2,
            updatedAt: t2,
          ),
        ],
      );

      await _open(tester, sessions: sessions, cardio: cardio);
      await _openManualStrengthLogger(tester);

      final log0 = find.byKey(const Key('recent_workout_log_0'));
      final log1 = find.byKey(const Key('recent_workout_log_1'));
      final log2 = find.byKey(const Key('recent_workout_log_2'));
      final log3 = find.byKey(const Key('recent_workout_log_3'));
      final log4 = find.byKey(const Key('recent_workout_log_4'));
      await tester.ensureVisible(log0);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: log0, matching: find.text('Evening Swim')),
        findsOneWidget,
      );
      await tester.ensureVisible(log1);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: log1, matching: find.text('Timed Push Day')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: log1, matching: find.text('Active timer 30m')),
        findsOneWidget,
      );
      expect(
        find.byKey(
          const Key(
            'recent_strength_delete_123e4567-e89b-42d3-a456-426614174513',
          ),
        ),
        findsNothing,
      );
      await tester.ensureVisible(log2);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: log2, matching: find.text('Back Squat')),
        findsOneWidget,
      );
      await tester.ensureVisible(log3);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: log3, matching: find.text('Lunch Walk')),
        findsOneWidget,
      );
      await tester.ensureVisible(log4);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: log4, matching: find.text('Overhead Press')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: log4, matching: find.text('Duration not recorded')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('recent_workout_log_5')), findsNothing);
    },
  );

  testWidgets(
    'recent workout logs show empty state only when both strength and cardio sources are empty',
    (tester) async {
      final sessions = _UnifiedWorkoutLogRepository();
      final cardio = FakeCardioActivityRepository();

      await _open(tester, sessions: sessions, cardio: cardio);
      await _openManualStrengthLogger(tester);

      final emptyState = find.byKey(const Key('recent_workout_logs_empty'));
      await tester.ensureVisible(emptyState);
      await tester.pumpAndSettle();

      expect(find.text('No workout logs yet'), findsOneWidget);
      expect(
        find.text(
          'Your completed strength and cardio activities will appear here.',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'recent workout logs preserve available entries and offer retry on partial source failure',
    (tester) async {
      final now = DateTime.utc(2026, 12, 18, 15, 0);
      final sessions = _UnifiedWorkoutLogRepository(
        initialSessions: [
          WorkoutSession(
            id: '123e4567-e89b-42d3-a456-426614174521',
            ownerId: cardioTestOwner,
            name: 'Barbell Row',
            startedAt: now,
            completedAt: now,
            recordedDurationSeconds: 180,
            isManualLog: true,
            status: WorkoutSessionStatus.completed,
          ),
        ],
      )..historyFailure = WorkoutFailureKind.unavailable;
      final cardio = FakeCardioActivityRepository(
        initial: [
          CardioActivity(
            id: '123e4567-e89b-42d3-a456-426614174821',
            ownerUserId: cardioTestOwner,
            activityType: CardioActivityType.running,
            activityAt: now,
            durationSeconds: 1500,
            title: 'Trail Run',
            createdAt: now,
            updatedAt: now,
          ),
        ],
      );

      await _open(tester, sessions: sessions, cardio: cardio);
      await _openManualStrengthLogger(tester);

      final partial = find.byKey(
        const Key('recent_workout_logs_partial_error'),
      );
      await tester.ensureVisible(partial);
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Strength workout logs could not be loaded. Showing available cardio activities.',
        ),
        findsOneWidget,
      );
      expect(find.text('Trail Run'), findsOneWidget);
      expect(find.text('No workout logs yet'), findsNothing);

      // Recover strength, fail cardio.
      sessions.historyFailure = null;
      cardio.listFailure = CardioFailureKind.unavailable;
      await tester.tap(
        find.descendant(of: partial, matching: find.text('Retry')),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(
        find.byKey(const Key('recent_workout_logs_partial_error')),
      );
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Cardio activities could not be loaded. Showing available strength logs.',
        ),
        findsOneWidget,
      );
      expect(find.text('Barbell Row'), findsOneWidget);
      expect(find.text('No workout logs yet'), findsNothing);
    },
  );

  testWidgets(
    'recent workout logs retry recovers from full failure and never masks failures as empty',
    (tester) async {
      final now = DateTime.utc(2026, 12, 18, 14, 0);
      final sessions = _UnifiedWorkoutLogRepository(
        initialSessions: [
          WorkoutSession(
            id: '123e4567-e89b-42d3-a456-426614174531',
            ownerId: cardioTestOwner,
            name: 'Romanian Deadlift',
            startedAt: now,
            completedAt: now,
            recordedDurationSeconds: 240,
            isManualLog: true,
            status: WorkoutSessionStatus.completed,
          ),
        ],
      )..historyFailure = WorkoutFailureKind.unavailable;
      final cardio = FakeCardioActivityRepository()
        ..listFailure = CardioFailureKind.unavailable;

      await _open(tester, sessions: sessions, cardio: cardio);
      await _openManualStrengthLogger(tester);

      final error = find.byKey(const Key('recent_workout_logs_error'));
      await tester.ensureVisible(error);
      await tester.pumpAndSettle();
      expect(
        find.text('Recent workout logs could not be loaded.'),
        findsOneWidget,
      );
      expect(find.text('No workout logs yet'), findsNothing);

      sessions.historyFailure = null;
      cardio.listFailure = null;
      await tester.tap(
        find.descendant(of: error, matching: find.text('Retry')),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('recent_workout_logs_error')), findsNothing);
      expect(find.text('Romanian Deadlift'), findsOneWidget);
    },
  );

  testWidgets(
    'tapping a cardio recent log opens details and refreshes after edit or delete',
    (tester) async {
      final now = DateTime.utc(2026, 12, 18, 10, 0);
      final cardio = FakeCardioActivityRepository(
        initial: [
          CardioActivity(
            id: '123e4567-e89b-42d3-a456-426614174831',
            ownerUserId: cardioTestOwner,
            activityType: CardioActivityType.outdoorCycling,
            activityAt: now,
            durationSeconds: 2700,
            distanceKm: 18.5,
            caloriesBurnedKcal: 520,
            title: 'River Ride',
            createdAt: now,
            updatedAt: now,
          ),
        ],
      );

      await _open(tester, cardio: cardio);
      await _openManualStrengthLogger(tester);

      final card = find.byKey(const Key('recent_workout_log_0'));
      await tester.ensureVisible(card);
      await tester.pumpAndSettle();
      await tester.tap(card);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('cardio_details_title')), findsOneWidget);
      expect(find.text('River Ride'), findsOneWidget);

      await tester.tap(find.byKey(const Key('edit_cardio_detail')));
      await tester.pumpAndSettle();
      final distanceField = find.byKey(const Key('cardio_distance_km'));
      await tester.ensureVisible(distanceField);
      await tester.enterText(distanceField, '21.4');
      final saveForm = find.byKey(const Key('save_cardio_activity'));
      await tester.ensureVisible(saveForm);
      await tester.pumpAndSettle();
      await tester.tap(saveForm);
      await tester.pumpAndSettle();

      expect(find.text('Cardio activity updated.'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      final updatedCard = find.byKey(const Key('recent_workout_log_0'));
      await tester.ensureVisible(updatedCard);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: updatedCard, matching: find.text('21.4 km')),
        findsOneWidget,
      );

      await tester.tap(updatedCard);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('delete_cardio_detail')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirm_delete_cardio_detail')));
      await tester.pumpAndSettle();

      expect(find.text('Cardio activity deleted.'), findsOneWidget);
      await tester.ensureVisible(
        find.byKey(const Key('recent_workout_logs_empty')),
      );
      await tester.pumpAndSettle();
      expect(find.text('No workout logs yet'), findsOneWidget);
    },
  );

  testWidgets(
    'saving strength and inline cardio logs immediately refreshes recent workout logs',
    (tester) async {
      var tick = DateTime.utc(2026, 12, 18, 17, 0);
      DateTime nextTick() {
        tick = tick.add(const Duration(minutes: 5));
        return tick;
      }

      final sessions = _UnifiedWorkoutLogRepository(clock: nextTick);
      final sets = _UnifiedWorkoutSetRepository();
      sessions.attachedSetRepository = sets;
      final cardio = FakeCardioActivityRepository(clock: nextTick);

      await _open(tester, sessions: sessions, sets: sets, cardio: cardio);
      await _openManualStrengthLogger(tester);

      await _chooseManualExercise(tester);
      await _enterManualSets(tester);
      final saveStrength = find.byKey(const Key('save_manual_workout'));
      await tester.ensureVisible(saveStrength);
      await tester.pumpAndSettle();
      await tester.tap(saveStrength);
      await tester.pumpAndSettle();

      final strengthLog = find.byKey(const Key('recent_workout_log_0'));
      await tester.ensureVisible(strengthLog);
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: strengthLog,
          matching: find.text('Barbell Bench Press'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: strengthLog, matching: find.text('3 sets')),
        findsOneWidget,
      );

      await _switchLogMode(tester, 'Cardio');
      final minutes = find.byKey(const Key('inline_cardio_duration_minutes'));
      await tester.ensureVisible(minutes);
      await tester.enterText(minutes, '25');
      final title = find.byKey(const Key('inline_cardio_title'));
      await tester.ensureVisible(title);
      await tester.enterText(title, 'Cooldown Jog');
      final saveCardio = find.byKey(const Key('save_inline_cardio'));
      await tester.ensureVisible(saveCardio);
      await tester.pumpAndSettle();
      await tester.tap(saveCardio);
      await tester.pumpAndSettle();

      final newest = find.byKey(const Key('recent_workout_log_0'));
      await tester.ensureVisible(newest);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: newest, matching: find.text('Cooldown Jog')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: newest, matching: find.text('25m')),
        findsOneWidget,
      );
      final older = find.byKey(const Key('recent_workout_log_1'));
      await tester.ensureVisible(older);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: older, matching: find.text('Barbell Bench Press')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'recent workout logs handle unavailable set metadata, narrow dark mode, and enlarged text cleanly',
    (tester) async {
      tester.view.physicalSize = const Size(320, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final t1 = DateTime.utc(2026, 12, 18, 11, 0);
      final t2 = DateTime.utc(2026, 12, 18, 13, 0);
      final sessions = _UnifiedWorkoutLogRepository(
        initialSessions: [
          WorkoutSession(
            id: '123e4567-e89b-42d3-a456-426614174541',
            ownerId: cardioTestOwner,
            name: 'Incline Dumbbell Press',
            startedAt: t1,
            completedAt: t1,
            recordedDurationSeconds: 180,
            isManualLog: true,
            status: WorkoutSessionStatus.completed,
          ),
        ],
        initialExercises: [
          WorkoutSessionExercise(
            id: '123e4567-e89b-42d3-a456-426614174641',
            sessionId: '123e4567-e89b-42d3-a456-426614174541',
            exercise: WorkoutExerciseReference(
              exerciseId: 'incline_dumbbell_press',
              isCustom: false,
            ),
            order: 1,
            plannedSets: 3,
          ),
        ],
      );
      final sets = _UnifiedWorkoutSetRepository()
        ..setsFailure = WorkoutFailureKind.unavailable;
      final cardio = FakeCardioActivityRepository(
        initial: [
          CardioActivity(
            id: '123e4567-e89b-42d3-a456-426614174841',
            ownerUserId: cardioTestOwner,
            activityType: CardioActivityType.elliptical,
            activityAt: t2,
            durationSeconds: 1800,
            distanceKm: 3.75,
            caloriesBurnedKcal: 260,
            title: 'Afternoon Elliptical',
            createdAt: t2,
            updatedAt: t2,
          ),
        ],
      );

      await _open(
        tester,
        sessions: sessions,
        sets: sets,
        cardio: cardio,
        themeMode: ThemeMode.dark,
        textScale: 2.0,
      );
      await _openManualStrengthLogger(tester);

      await tester.ensureVisible(
        find.byKey(const Key('recent_workout_logs_section')),
      );
      await tester.pumpAndSettle();

      expect(find.text('Afternoon Elliptical'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('recent_workout_log_1')));
      await tester.pumpAndSettle();
      expect(find.text('Incline Dumbbell Press'), findsOneWidget);
      expect(find.text('Set details unavailable'), findsOneWidget);
      expect(
        find.byKey(const Key('recent_workout_logs_metadata_error')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('recent_workout_logs_metadata_retry')),
        findsOneWidget,
      );
      expect(find.textContaining('0 sets'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'recent workout logs preserve linked custom and built-in cardio identities and Other fallback without duplicates',
    (tester) async {
      final t3 = DateTime.utc(2026, 12, 18, 16, 0);
      final t2 = DateTime.utc(2026, 12, 18, 15, 0);
      final t1 = DateTime.utc(2026, 12, 18, 14, 0);
      final cardio = FakeCardioActivityRepository(
        initial: [
          CardioActivity(
            id: '123e4567-e89b-42d3-a456-426614174881',
            ownerUserId: cardioTestOwner,
            activityType: CardioActivityType.treadmill,
            activityAt: t3,
            durationSeconds: 1800,
            distanceKm: 3.2,
            exerciseReference: WorkoutExerciseReference(
              exerciseId: '223e4567-e89b-42d3-a456-426614174999',
              isCustom: true,
              ownerUserId: cardioTestOwner,
            ),
            exerciseNameSnapshot: 'Deleted Hill Walk',
            createdAt: t3,
            updatedAt: t3,
          ),
          CardioActivity(
            id: '123e4567-e89b-42d3-a456-426614174882',
            ownerUserId: cardioTestOwner,
            activityType: CardioActivityType.jumpRope,
            activityAt: t2,
            durationSeconds: 600,
            exerciseReference: WorkoutExerciseReference(
              exerciseId: 'jump_rope',
              isCustom: false,
            ),
            exerciseNameSnapshot: 'Jump Rope',
            createdAt: t2,
            updatedAt: t2,
          ),
          CardioActivity(
            id: '123e4567-e89b-42d3-a456-426614174883',
            ownerUserId: cardioTestOwner,
            activityType: CardioActivityType.other,
            activityAt: t1,
            durationSeconds: 900,
            createdAt: t1,
            updatedAt: t1,
          ),
        ],
      );

      // Library gateway has no matching custom exercise, simulating rename/delete.
      await _open(
        tester,
        sessions: _UnifiedWorkoutLogRepository(),
        cardio: cardio,
        repository: LocalExerciseRepository(
          customGateway: _ConfigurableLibraryGateway(),
        ),
      );
      await _openManualStrengthLogger(tester);

      final customLog = find.byKey(const Key('recent_workout_log_0'));
      await tester.ensureVisible(customLog);
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: customLog,
          matching: find.text('Deleted Hill Walk'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: customLog,
          matching: find.textContaining('Cardio · Custom · Treadmill'),
        ),
        findsOneWidget,
      );

      final builtInLog = find.byKey(const Key('recent_workout_log_1'));
      await tester.ensureVisible(builtInLog);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: builtInLog, matching: find.text('Jump Rope')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: builtInLog,
          matching: find.textContaining('Cardio · Built-in'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: builtInLog,
          matching: find.textContaining('Jump rope'),
        ),
        findsNothing,
      );

      final otherLog = find.byKey(const Key('recent_workout_log_2'));
      await tester.ensureVisible(otherLog);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: otherLog, matching: find.text('Other')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: otherLog, matching: find.textContaining('Custom')),
        findsNothing,
      );
      expect(
        find.descendant(
          of: otherLog,
          matching: find.textContaining('Built-in'),
        ),
        findsNothing,
      );
    },
  );

  testWidgets(
    'pinned shared SectionSwitcher stays visible while Workouts headings scroll away and desktop widths align to 840px',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      final semantics = tester.ensureSemantics();
      try {
        final created = DateTime.utc(2026, 4, 1);
        final templates = _CountingTemplateRepository([
          for (var i = 0; i < 6; i++)
            WorkoutTemplate(
              id: '123e4567-e89b-42d3-a456-4266141741${i.toString().padLeft(2, '0')}',
              ownerId: cardioTestOwner,
              name: 'Template Plan $i',
              createdAt: created,
              updatedAt: created,
              exercises: [
                WorkoutTemplateExercise(
                  id: '123e4567-e89b-42d3-a456-4266141742${i.toString().padLeft(2, '0')}',
                  templateId:
                      '123e4567-e89b-42d3-a456-4266141741${i.toString().padLeft(2, '0')}',
                  exercise: WorkoutExerciseReference(
                    exerciseId: 'barbell_bench_press',
                    isCustom: false,
                  ),
                  order: 1,
                  plannedSets: 3,
                  targetRepetitions: 8,
                  targetWeightKg: 40,
                ),
              ],
            ),
        ]);
        final sessions = _UnifiedWorkoutLogRepository();
        await tester.pumpWidget(
          ExerciseRepositoryScope(
            repository: const LocalExerciseRepository(),
            child: WorkoutRepositoryScope(
              repositories: WorkoutRepositories(
                templates: templates,
                sessions: sessions,
              ),
              child: _reducedMotionApp(
                MaterialApp(
                  theme: AppTheme.light,
                  home: const Scaffold(body: WorkoutsPage()),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final switcher = find.byKey(const Key('workout_section_switcher'));
        expect(find.byType(SectionSwitcher), findsOneWidget);
        final initialSwitcherRect = tester.getRect(switcher);
        final libraryHeading = find.byKey(
          const Key('exercise_library_heading'),
        );
        final libraryHeadingRect = tester.getRect(libraryHeading);
        expect(
          libraryHeadingRect.left,
          closeTo(initialSwitcherRect.left, 0.01),
        );
        expect(
          libraryHeadingRect.width,
          closeTo(AppSizes.pageContentWide, 0.01),
        );
        expect(
          libraryHeadingRect.top - initialSwitcherRect.bottom,
          closeTo(AppSpacing.md, 0.01),
        );
        expect(
          tester
              .getSemantics(find.bySemanticsLabel('Exercise Library'))
              .getSemanticsData()
              .flagsCollection
              .isHeader,
          isTrue,
        );

        await tester.drag(
          find.byKey(const Key('exercise_library_scroll')),
          const Offset(0, -400),
        );
        await tester.pumpAndSettle();
        expect(
          tester.getRect(switcher).top,
          closeTo(initialSwitcherRect.top, 0.01),
        );
        expect(libraryHeading, findsNothing);

        await _openManualStrengthLogger(tester);
        final loggingHeading = find.byKey(const Key('manual_workout_heading'));
        final loggingHeadingRect = tester.getRect(loggingHeading);
        expect(
          loggingHeadingRect.left,
          closeTo(initialSwitcherRect.left, 0.01),
        );
        expect(
          loggingHeadingRect.width,
          closeTo(AppSizes.pageContentWide, 0.01),
        );
        expect(
          loggingHeadingRect.top - initialSwitcherRect.bottom,
          closeTo(AppSpacing.md, 0.01),
        );
        await tester.drag(
          find.byKey(const Key('workout_logging_scroll')),
          const Offset(0, -400),
        );
        await tester.pumpAndSettle();
        expect(
          tester.getRect(switcher).top,
          closeTo(initialSwitcherRect.top, 0.01),
        );
        expect(
          tester.getRect(loggingHeading).top,
          lessThan(loggingHeadingRect.top - 100),
        );

        await tester.tap(
          find.descendant(of: switcher, matching: find.text('Templates')),
        );
        await tester.pumpAndSettle();
        final templatesHeading = find.byKey(
          const Key('workout_templates_heading'),
        );
        final templatesHeadingRect = tester.getRect(templatesHeading);
        expect(
          templatesHeadingRect.left,
          closeTo(initialSwitcherRect.left, 0.01),
        );
        expect(
          templatesHeadingRect.width,
          closeTo(AppSizes.pageContentWide, 0.01),
        );
        expect(
          templatesHeadingRect.top - initialSwitcherRect.bottom,
          closeTo(AppSpacing.md, 0.01),
        );
        expect(
          tester
              .getSemantics(find.bySemanticsLabel('Workout Templates'))
              .getSemanticsData()
              .flagsCollection
              .isHeader,
          isTrue,
        );
        await tester.drag(
          find.byKey(const Key('workout_templates_scroll')),
          const Offset(0, -400),
        );
        await tester.pumpAndSettle();
        expect(
          tester.getRect(switcher).top,
          closeTo(initialSwitcherRect.top, 0.01),
        );
        expect(templatesHeading, findsNothing);
        expect(tester.takeException(), isNull);
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'Workouts lazily mounts visited sections and refreshes only the active or revisited stale tab',
    (tester) async {
      final gateway = _ConfigurableLibraryGateway();
      final exerciseRepository = LocalExerciseRepository(
        customGateway: gateway,
      );
      final sessions = _UnifiedWorkoutLogRepository();
      final templates = _CountingTemplateRepository(const []);
      final refreshVersion = ValueNotifier<int>(0);
      addTearDown(refreshVersion.dispose);

      await tester.pumpWidget(
        ValueListenableBuilder<int>(
          valueListenable: refreshVersion,
          builder: (context, version, _) => ExerciseRepositoryScope(
            repository: exerciseRepository,
            child: WorkoutRepositoryScope(
              repositories: WorkoutRepositories(
                templates: templates,
                sessions: sessions,
              ),
              child: _reducedMotionApp(
                MaterialApp(
                  theme: AppTheme.light,
                  home: Scaffold(body: WorkoutsPage(refreshVersion: version)),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Only Library initializes on first mount.
      expect(gateway.selectCalls, 1);
      expect(sessions.historyCalls, 0);
      expect(templates.listCalls, 0);

      final switcher = find.byKey(const Key('workout_section_switcher'));
      await _openManualStrengthLogger(tester);
      expect(gateway.selectCalls, 2);
      expect(sessions.historyCalls, 1);
      expect(templates.listCalls, 0);

      await tester.tap(
        find.descendant(of: switcher, matching: find.text('Templates')),
      );
      await tester.pumpAndSettle();
      expect(gateway.selectCalls, 2);
      expect(sessions.historyCalls, 1);
      expect(templates.listCalls, 1);

      // Revisiting already-mounted tabs without refresh avoids duplicate loads.
      await tester.tap(
        find.descendant(of: switcher, matching: find.text('Library')),
      );
      await tester.pumpAndSettle();
      await _openManualStrengthLogger(tester);
      await tester.tap(
        find.descendant(of: switcher, matching: find.text('Templates')),
      );
      await tester.pumpAndSettle();
      expect(gateway.selectCalls, 2);
      expect(sessions.historyCalls, 1);
      expect(templates.listCalls, 1);

      // Refresh while on Library updates only Library; hidden visited tabs defer refresh.
      await tester.tap(
        find.descendant(of: switcher, matching: find.text('Library')),
      );
      await tester.pumpAndSettle();
      refreshVersion.value++;
      await tester.pumpAndSettle();
      expect(gateway.selectCalls, 3);
      expect(sessions.historyCalls, 1);
      expect(templates.listCalls, 1);

      // Returning to stale visited tabs refreshes each one once.
      await _openManualStrengthLogger(tester);
      expect(gateway.selectCalls, 4);
      expect(templates.listCalls, 1);

      await tester.tap(
        find.descendant(of: switcher, matching: find.text('Templates')),
      );
      await tester.pumpAndSettle();
      expect(templates.listCalls, 2);
      expect(gateway.selectCalls, 4);
    },
  );

  testWidgets(
    'Workouts preserves Library, Log Workout, and Templates state and template handoff across switches',
    (tester) async {
      final created = DateTime.utc(2026, 4, 1);
      final template = WorkoutTemplate(
        id: '123e4567-e89b-42d3-a456-426614174300',
        ownerId: cardioTestOwner,
        name: 'Chest Strength Plan',
        createdAt: created,
        updatedAt: created,
        exercises: [
          WorkoutTemplateExercise(
            id: '123e4567-e89b-42d3-a456-426614174301',
            templateId: '123e4567-e89b-42d3-a456-426614174300',
            exercise: WorkoutExerciseReference(
              exerciseId: 'barbell_bench_press',
              isCustom: false,
            ),
            order: 1,
            plannedSets: 3,
            targetRepetitions: 8,
            targetWeightKg: 40,
          ),
        ],
      );
      final templates = _CountingTemplateRepository([
        template,
        for (var i = 1; i < 6; i++)
          WorkoutTemplate(
            id: '123e4567-e89b-42d3-a456-42661417431$i',
            ownerId: cardioTestOwner,
            name: 'Extra Template $i',
            createdAt: created,
            updatedAt: created,
            exercises: [
              WorkoutTemplateExercise(
                id: '123e4567-e89b-42d3-a456-42661417441$i',
                templateId: '123e4567-e89b-42d3-a456-42661417431$i',
                exercise: WorkoutExerciseReference(
                  exerciseId: 'barbell_bench_press',
                  isCustom: false,
                ),
                order: 1,
                plannedSets: 2,
                targetRepetitions: 10,
                targetWeightKg: 30,
              ),
            ],
          ),
      ]);
      final sessions = _UnifiedWorkoutLogRepository();
      await tester.pumpWidget(
        ExerciseRepositoryScope(
          repository: const LocalExerciseRepository(),
          child: WorkoutRepositoryScope(
            repositories: WorkoutRepositories(
              templates: templates,
              sessions: sessions,
            ),
            child: _reducedMotionApp(
              MaterialApp(
                theme: AppTheme.light,
                home: const Scaffold(body: WorkoutsPage()),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Scroll full Library list so saved offset is guaranteed > 0.
      final libraryScrollable = find.descendant(
        of: find.byKey(const Key('exercise_library_scroll')),
        matching: find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        ),
      );
      await tester.drag(
        find.byKey(const Key('exercise_library_scroll')),
        const Offset(0, -320),
      );
      await tester.pumpAndSettle();
      final savedLibraryOffset = tester
          .state<ScrollableState>(libraryScrollable)
          .position
          .pixels;
      expect(savedLibraryOffset, greaterThan(0));

      // Enter unsaved input in Log Workout.
      await _openManualStrengthLogger(tester);
      final repsField = find.byKey(const Key('manual_set_reps_0'));
      await tester.enterText(repsField, '12');
      await tester.pumpAndSettle();

      // Scroll Templates.
      final switcher = find.byKey(const Key('workout_section_switcher'));
      await tester.tap(
        find.descendant(of: switcher, matching: find.text('Templates')),
      );
      await tester.pumpAndSettle();
      final templatesScrollable = find.descendant(
        of: find.byKey(const Key('workout_templates_scroll')),
        matching: find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        ),
      );
      await tester.drag(
        find.byKey(const Key('workout_templates_scroll')),
        const Offset(0, -240),
      );
      await tester.pumpAndSettle();
      final savedTemplatesOffset = tester
          .state<ScrollableState>(templatesScrollable)
          .position
          .pixels;
      expect(savedTemplatesOffset, greaterThan(0));

      // Return to Library: scroll offset is preserved; then verify search + category persist too.
      await tester.tap(
        find.descendant(of: switcher, matching: find.text('Library')),
      );
      await tester.pumpAndSettle();
      expect(
        tester.state<ScrollableState>(libraryScrollable).position.pixels,
        closeTo(savedLibraryOffset, 0.01),
      );
      tester.state<ScrollableState>(libraryScrollable).position.jumpTo(0);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('exercise_search_field')),
        'press',
      );
      await tester.pumpAndSettle();
      final chestChip = find.byKey(const Key('exercise_category_chest'));
      await tester.ensureVisible(chestChip);
      await tester.tap(chestChip);
      await tester.pumpAndSettle();

      // Return to Log Workout: unsaved form input is preserved.
      await _openManualStrengthLogger(tester);
      expect(tester.widget<TextFormField>(repsField).controller?.text, '12');

      // Return to Library: search query and category filter are preserved.
      await tester.tap(
        find.descendant(of: switcher, matching: find.text('Library')),
      );
      await tester.pumpAndSettle();
      // ensureVisible(chestChip) scrolls the first sliver above the viewport;
      // return to the top so the search field is mounted before inspecting it.
      tester.state<ScrollableState>(libraryScrollable).position.jumpTo(0);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('exercise_search_field')))
            .controller
            ?.text,
        'press',
      );
      expect(tester.widget<FilterChip>(chestChip).selected, isTrue);

      // Return to Templates: scroll offset is preserved, then Log from Template hands off.
      await tester.tap(
        find.descendant(of: switcher, matching: find.text('Templates')),
      );
      await tester.pumpAndSettle();
      expect(
        tester.state<ScrollableState>(templatesScrollable).position.pixels,
        closeTo(savedTemplatesOffset, 0.01),
      );
      final logTemplateButton = find.byKey(
        Key('log_workout_template_${template.id}'),
      );
      await tester.ensureVisible(logTemplateButton);
      await tester.pumpAndSettle();
      await tester.tap(logTemplateButton);
      await tester.pumpAndSettle();
      expect(find.text('Chest Strength Plan'), findsOneWidget);
      expect(find.byKey(const Key('template_log_exercise_0')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Workouts scroll-under divider tracks active section and ignores inactive sections',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;

      final created = DateTime.utc(2026, 4, 1);
      final templates = _CountingTemplateRepository([
        for (var i = 0; i < 6; i++)
          WorkoutTemplate(
            id: '123e4567-e89b-42d3-a456-42661417451$i',
            ownerId: cardioTestOwner,
            name: 'Divider Template $i',
            createdAt: created,
            updatedAt: created,
            exercises: [
              WorkoutTemplateExercise(
                id: '123e4567-e89b-42d3-a456-42661417461$i',
                templateId: '123e4567-e89b-42d3-a456-42661417451$i',
                exercise: WorkoutExerciseReference(
                  exerciseId: 'barbell_bench_press',
                  isCustom: false,
                ),
                order: 1,
                plannedSets: 3,
                targetRepetitions: 8,
                targetWeightKg: 40,
              ),
            ],
          ),
      ]);
      final sessions = _UnifiedWorkoutLogRepository();
      await tester.pumpWidget(
        ExerciseRepositoryScope(
          repository: const LocalExerciseRepository(),
          child: WorkoutRepositoryScope(
            repositories: WorkoutRepositories(
              templates: templates,
              sessions: sessions,
            ),
            child: _reducedMotionApp(
              MaterialApp(
                theme: AppTheme.light,
                home: const Scaffold(body: WorkoutsPage()),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final switcher = find.byKey(const Key('workout_section_switcher'));
      final divider = find.byKey(const Key('workout_section_switcher_divider'));
      final initialSwitcherRect = tester.getRect(switcher);
      expect(divider, findsNothing);

      // Scrolling Library displays divider without moving SectionSwitcher.
      await tester.drag(
        find.byKey(const Key('exercise_library_scroll')),
        const Offset(0, -320),
      );
      await tester.pumpAndSettle();
      expect(divider, findsOneWidget);
      expect(tester.getRect(switcher), initialSwitcherRect);

      // Switching to Log Workout (at top) hides divider immediately.
      await _openManualStrengthLogger(tester);
      expect(divider, findsNothing);

      // Scrolling inactive Library programmatically does not affect Log Workout's divider.
      final libraryScrollable = find.descendant(
        of: find.byKey(
          const Key('exercise_library_scroll'),
          skipOffstage: false,
        ),
        matching: find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          skipOffstage: false,
        ),
      );
      tester.state<ScrollableState>(libraryScrollable.first).position.jumpTo(0);
      await tester.pumpAndSettle();
      expect(divider, findsNothing);

      // Scrolling Log Workout shows divider; returning to top hides it.
      await tester.drag(
        find.byKey(const Key('workout_logging_scroll')),
        const Offset(0, -320),
      );
      await tester.pumpAndSettle();
      expect(divider, findsOneWidget);
      tester
          .state<ScrollableState>(_loggingScrollable().first)
          .position
          .jumpTo(0);
      await tester.pumpAndSettle();
      expect(divider, findsNothing);

      // Switching to Templates reflects its own scroll position independently.
      await tester.tap(
        find.descendant(of: switcher, matching: find.text('Templates')),
      );
      await tester.pumpAndSettle();
      expect(divider, findsNothing);
      await tester.drag(
        find.byKey(const Key('workout_templates_scroll')),
        const Offset(0, -320),
      );
      await tester.pumpAndSettle();
      expect(divider, findsOneWidget);

      await tester.tap(
        find.descendant(of: switcher, matching: find.text('Library')),
      );
      await tester.pumpAndSettle();
      expect(divider, findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Workouts falls back to scrolling SectionSwitcher on wrapped width and short height while preserving tab state',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;

      final textScale = ValueNotifier<double>(1.0);
      addTearDown(textScale.dispose);

      final created = DateTime.utc(2026, 4, 1);
      final templates = _CountingTemplateRepository([
        for (var i = 0; i < 6; i++)
          WorkoutTemplate(
            id: '123e4567-e89b-42d3-a456-42661417471$i',
            ownerId: cardioTestOwner,
            name: 'Fallback Template $i',
            createdAt: created,
            updatedAt: created,
            exercises: [
              WorkoutTemplateExercise(
                id: '123e4567-e89b-42d3-a456-42661417481$i',
                templateId: '123e4567-e89b-42d3-a456-42661417471$i',
                exercise: WorkoutExerciseReference(
                  exerciseId: 'barbell_bench_press',
                  isCustom: false,
                ),
                order: 1,
                plannedSets: 3,
                targetRepetitions: 8,
                targetWeightKg: 40,
              ),
            ],
          ),
      ]);
      final sessions = _UnifiedWorkoutLogRepository();
      await tester.pumpWidget(
        ValueListenableBuilder<double>(
          valueListenable: textScale,
          builder: (context, scale, _) => ExerciseRepositoryScope(
            repository: const LocalExerciseRepository(),
            child: WorkoutRepositoryScope(
              repositories: WorkoutRepositories(
                templates: templates,
                sessions: sessions,
              ),
              child: _reducedMotionApp(
                MaterialApp(
                  theme: AppTheme.light,
                  builder: (context, child) => MediaQuery(
                    data: MediaQuery.of(context)
                        .copyWith(textScaler: TextScaler.linear(scale)),
                    child: child!,
                  ),
                  home: const Scaffold(body: WorkoutsPage()),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Seed state in all three sections while pinned.
      await tester.enterText(
        find.byKey(const Key('exercise_search_field')),
        'press',
      );
      await tester.pumpAndSettle();
      await _openManualStrengthLogger(tester);
      final repsField = find.byKey(const Key('manual_set_reps_0'));
      await tester.enterText(repsField, '15');
      await tester.pumpAndSettle();
      final switcher = find.byKey(const Key('workout_section_switcher'));
      await tester.tap(
        find.descendant(of: switcher, matching: find.text('Templates')),
      );
      await tester.pumpAndSettle();
      await tester.drag(
        find.byKey(const Key('workout_templates_scroll')),
        const Offset(0, -240),
      );
      await tester.pumpAndSettle();
      final templatesScrollable = find.descendant(
        of: find.byKey(const Key('workout_templates_scroll')),
        matching: find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        ),
      );
      final savedTemplatesOffset = tester
          .state<ScrollableState>(templatesScrollable)
          .position
          .pixels;
      expect(savedTemplatesOffset, greaterThan(0));

      // Switch to Library and force wrapped width (320px at 2.0x text scale).
      await tester.tap(
        find.descendant(of: switcher, matching: find.text('Library')),
      );
      await tester.pumpAndSettle();
      final divider = find.byKey(const Key('workout_section_switcher_divider'));
      tester.view.physicalSize = const Size(320, 900);
      textScale.value = 2.0;
      await tester.pumpAndSettle();
      expect(find.byType(SectionSwitcher, skipOffstage: false), findsOneWidget);
      expect(divider, findsNothing);
      expect(
        find.ancestor(
          of: switcher,
          matching: find.byKey(const Key('exercise_library_scroll')),
        ),
        findsOneWidget,
      );
      expect(
        tester.getRect(find.byKey(const Key('exercise_library_heading'))).top,
        greaterThan(tester.getRect(switcher).bottom),
      );
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('exercise_search_field')))
            .controller
            ?.text,
        'press',
      );

      // Force constrained height (1280x280 at 1.0x text scale) -> fallback mode.
      tester.view.physicalSize = const Size(1280, 280);
      textScale.value = 1.0;
      await tester.pumpAndSettle();
      expect(find.byType(SectionSwitcher, skipOffstage: false), findsOneWidget);
      expect(divider, findsNothing);
      expect(
        find.ancestor(
          of: switcher,
          matching: find.byKey(const Key('exercise_library_scroll')),
        ),
        findsOneWidget,
      );

      // Resize back to 1280x900 -> pinned mode restored with all tab state intact.
      tester.view.physicalSize = const Size(1280, 900);
      await tester.pumpAndSettle();
      expect(find.byType(SectionSwitcher, skipOffstage: false), findsOneWidget);
      expect(
        find.ancestor(
          of: switcher,
          matching: find.byKey(const Key('exercise_library_scroll')),
        ),
        findsNothing,
      );
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('exercise_search_field')))
            .controller
            ?.text,
        'press',
      );

      await _openManualStrengthLogger(tester);
      expect(tester.widget<TextFormField>(repsField).controller?.text, '15');

      await tester.tap(
        find.descendant(of: switcher, matching: find.text('Templates')),
      );
      await tester.pumpAndSettle();
      expect(
        tester.state<ScrollableState>(templatesScrollable).position.pixels,
        closeTo(savedTemplatesOffset, 0.01),
      );
      expect(divider, findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Workouts viewport-height fallback uses bounded body height around 333px and preserves state across short-tall-short resizes',
    (tester) async {
      // With a 56px AppBar, physical heights 388 and 389 yield 332px and 333px body heights.
      tester.view.physicalSize = const Size(1280, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ExerciseRepositoryScope(
          repository: const LocalExerciseRepository(),
          child: WorkoutRepositoryScope(
            repositories: WorkoutRepositories(
              templates: _UnusedTemplateRepository(),
              sessions: _UnifiedWorkoutLogRepository(),
            ),
            child: _reducedMotionApp(
              MaterialApp(
                theme: AppTheme.light,
                home: Scaffold(
                  appBar: AppBar(title: const Text('FitTrack')),
                  body: const WorkoutsPage(),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final switcher = find.byKey(const Key('workout_section_switcher'));
      final divider = find.byKey(const Key('workout_section_switcher_divider'));

      // Tall viewport (544px body) keeps single-row switcher pinned.
      expect(find.byType(SectionSwitcher, skipOffstage: false), findsOneWidget);
      expect(
        find.ancestor(
          of: switcher,
          matching: find.byKey(const Key('exercise_library_scroll')),
        ),
        findsNothing,
      );
      expect(tester.getSize(switcher).height, closeTo(48, 0.5));

      // Seed Library search + scroll offset and Log Workout unsaved form input.
      await tester.enterText(
        find.byKey(const Key('exercise_search_field')),
        'press',
      );
      await tester.pumpAndSettle();
      await tester.drag(
        find.byKey(const Key('exercise_library_scroll')),
        const Offset(0, -120),
      );
      await tester.pumpAndSettle();
      final libraryScrollable = find.descendant(
        of: find.byKey(const Key('exercise_library_scroll')),
        matching: find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        ),
      );
      final savedLibraryOffset = tester
          .state<ScrollableState>(libraryScrollable.first)
          .position
          .pixels;
      expect(savedLibraryOffset, greaterThan(0));

      await _openManualStrengthLogger(tester);
      final repsField = find.byKey(const Key('manual_set_reps_0'));
      await tester.enterText(repsField, '11');
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(of: switcher, matching: find.text('Library')),
      );
      await tester.pumpAndSettle();

      // Short bounded body (332px < 333px) activates normal-scrolling fallback.
      tester.view.physicalSize = const Size(1280, 388);
      await tester.pumpAndSettle();
      expect(find.byType(SectionSwitcher, skipOffstage: false), findsOneWidget);
      expect(
        find.ancestor(
          of: switcher,
          matching: find.byKey(const Key('exercise_library_scroll')),
        ),
        findsOneWidget,
      );
      expect(divider, findsNothing);
      expect(
        tester.state<ScrollableState>(libraryScrollable.first).position.pixels,
        closeTo(savedLibraryOffset, 0.5),
      );
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('exercise_search_field')))
            .controller
            ?.text,
        'press',
      );

      // Resize short -> tall (333px body height == threshold) restores pinned single-row bar.
      tester.view.physicalSize = const Size(1280, 389);
      await tester.pumpAndSettle();
      expect(find.byType(SectionSwitcher, skipOffstage: false), findsOneWidget);
      expect(
        find.ancestor(
          of: switcher,
          matching: find.byKey(const Key('exercise_library_scroll')),
        ),
        findsNothing,
      );
      expect(tester.getSize(switcher).height, closeTo(48, 0.5));
      expect(divider, findsOneWidget);
      expect(
        tester.state<ScrollableState>(libraryScrollable.first).position.pixels,
        closeTo(savedLibraryOffset, 0.5),
      );

      // Resize tall -> short (332px body height) returns to fallback with all state preserved.
      tester.view.physicalSize = const Size(1280, 388);
      await tester.pumpAndSettle();
      expect(find.byType(SectionSwitcher, skipOffstage: false), findsOneWidget);
      expect(
        find.ancestor(
          of: switcher,
          matching: find.byKey(const Key('exercise_library_scroll')),
        ),
        findsOneWidget,
      );
      expect(divider, findsNothing);
      expect(
        tester.state<ScrollableState>(libraryScrollable.first).position.pixels,
        closeTo(savedLibraryOffset, 0.5),
      );
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('exercise_search_field')))
            .controller
            ?.text,
        'press',
      );

      // Unsaved Log Workout input survives all height transitions.
      await tester.ensureVisible(switcher);
      await tester.pumpAndSettle();
      await _openManualStrengthLogger(tester);
      expect(tester.widget<TextFormField>(repsField).controller?.text, '11');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'manual logger applies explicit catalog defaults, previews lb per-hand kg total, and refuses inferred basis',
    (tester) async {
      final sessions = _ManualSessionRepository();
      await _open(tester, sessions: sessions);
      await _openManualStrengthLogger(tester);

      // Select Chest -> Cable Chest Fly (no catalog load default — basis must stay unset).
      final bodyPart = find.byKey(const Key('manual_body_part'));
      await tester.ensureVisible(bodyPart);
      await tester.pumpAndSettle();
      await tester.tap(bodyPart);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Chest').last);
      await tester.pumpAndSettle();

      final exerciseField = find.byKey(const Key('manual_exercise'));
      await tester.ensureVisible(exerciseField);
      await tester.pumpAndSettle();
      await tester.tap(exerciseField);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cable Chest Fly').last);
      await tester.pumpAndSettle();

      expect(
        tester
            .widget<DropdownButtonFormField<WorkoutLoadBasis>>(
              find.byKey(const Key('manual_load_basis')),
            )
            .initialValue,
        isNull,
      );
      await tester.enterText(find.byKey(const Key('manual_set_reps_0')), '10');
      await tester.enterText(
        find.byKey(const Key('manual_set_weight_0')),
        '15',
      );
      final saveButton = find.byKey(const Key('save_manual_workout'));
      await tester.ensureVisible(saveButton);
      await tester.pumpAndSettle();
      await tester.tap(saveButton);
      await tester.pumpAndSettle();
      expect(sessions.saveCalls, 0);
      expect(find.text('Select Total or Per hand load basis.'), findsOneWidget);

      // Select Incline Dumbbell Chest Press (catalog default: mass, perHand).
      await tester.ensureVisible(exerciseField);
      await tester.pumpAndSettle();
      await tester.tap(exerciseField);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Incline Dumbbell Chest Press').last);
      await tester.pumpAndSettle();

      expect(
        tester
            .widget<DropdownButtonFormField<WorkoutLoadBasis>>(
              find.byKey(const Key('manual_load_basis')),
            )
            .initialValue,
        WorkoutLoadBasis.perHand,
      );

      // Switch unit to lb and verify canonical total external mass preview.
      final unitField = find.byKey(const Key('manual_weight_unit'));
      await tester.ensureVisible(unitField);
      await tester.pumpAndSettle();
      await tester.tap(unitField);
      await tester.pumpAndSettle();
      await tester.tap(find.text('lb').last);
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('manual_set_weight_0')),
        '25',
      );
      await tester.pump();
      expect(
        find.text('Canonical total external mass: 22.68 kg'),
        findsOneWidget,
      );

      await tester.ensureVisible(saveButton);
      await tester.pumpAndSettle();
      await tester.tap(saveButton);
      await tester.pumpAndSettle();

      expect(sessions.saveCalls, 1);
      final savedSet = sessions.savedDraft!.sets.single;
      expect(savedSet.loadType, WorkoutLoadType.mass);
      expect(savedSet.loadValue, 25);
      expect(savedSet.loadUnit, WorkoutLoadUnit.lb);
      expect(savedSet.loadBasis, WorkoutLoadBasis.perHand);
      expect(savedSet.weightKg, 22.68);
      expect(
        sessions.savedDraft?.durationSource,
        WorkoutDurationSource.estimated,
      );
    },
  );

  testWidgets(
    'manual logger saves plate count, resistance level, and bodyweight without fabricated kg',
    (tester) async {
      final sessions = _ManualSessionRepository();
      await _open(tester, sessions: sessions);
      await _openManualStrengthLogger(tester);
      await _chooseManualExercise(tester);

      // Switch to Plate count and save.
      final loadType = find.byKey(const Key('manual_load_type'));
      await tester.ensureVisible(loadType);
      await tester.pumpAndSettle();
      await tester.tap(loadType);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Plate count').last);
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('manual_set_reps_0')), '12');
      await tester.enterText(find.byKey(const Key('manual_set_weight_0')), '4');
      final saveButton = find.byKey(const Key('save_manual_workout'));
      await tester.ensureVisible(saveButton);
      await tester.pumpAndSettle();
      await tester.tap(saveButton);
      await tester.pumpAndSettle();

      expect(sessions.saveCalls, 1);
      final plateSet = sessions.savedDraft!.sets.single;
      expect(plateSet.loadType, WorkoutLoadType.plateCount);
      expect(plateSet.loadValue, 4);
      expect(plateSet.loadUnit, WorkoutLoadUnit.plate);
      expect(plateSet.loadBasis, WorkoutLoadBasis.notApplicable);
      expect(plateSet.weightKg, isNull);

      // Select Push-Up (catalog default: bodyweight) and save without external mass.
      final bodyPart = find.byKey(const Key('manual_body_part'));
      await tester.ensureVisible(bodyPart);
      await tester.pumpAndSettle();
      await tester.tap(bodyPart);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Chest').last);
      await tester.pumpAndSettle();

      final exerciseField = find.byKey(const Key('manual_exercise'));
      await tester.ensureVisible(exerciseField);
      await tester.pumpAndSettle();
      await tester.tap(exerciseField);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Push-Up').last);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('manual_set_bodyweight_0')), findsOneWidget);
      expect(find.byKey(const Key('manual_set_weight_0')), findsNothing);
      await tester.enterText(find.byKey(const Key('manual_set_reps_0')), '15');
      await tester.ensureVisible(saveButton);
      await tester.pumpAndSettle();
      await tester.tap(saveButton);
      await tester.pumpAndSettle();

      expect(sessions.saveCalls, 2);
      final bwSet = sessions.savedDraft!.sets.single;
      expect(bwSet.loadType, WorkoutLoadType.bodyweight);
      expect(bwSet.loadUnit, WorkoutLoadUnit.none);
      expect(bwSet.loadBasis, WorkoutLoadBasis.notApplicable);
      expect(bwSet.weightKg, isNull);

      // Switch to Resistance level and save without kg.
      await tester.ensureVisible(bodyPart);
      await tester.pumpAndSettle();
      await tester.tap(bodyPart);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Chest').last);
      await tester.pumpAndSettle();
      await tester.ensureVisible(exerciseField);
      await tester.pumpAndSettle();
      await tester.tap(exerciseField);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cable Chest Fly').last);
      await tester.pumpAndSettle();

      await tester.ensureVisible(loadType);
      await tester.pumpAndSettle();
      await tester.tap(loadType);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Resistance level').last);
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('manual_set_reps_0')), '10');
      await tester.enterText(find.byKey(const Key('manual_set_weight_0')), '7');
      await tester.ensureVisible(saveButton);
      await tester.pumpAndSettle();
      await tester.tap(saveButton);
      await tester.pumpAndSettle();

      expect(sessions.saveCalls, 3);
      final levelSet = sessions.savedDraft!.sets.single;
      expect(levelSet.loadType, WorkoutLoadType.resistanceLevel);
      expect(levelSet.loadValue, 7);
      expect(levelSet.loadUnit, WorkoutLoadUnit.level);
      expect(levelSet.loadBasis, WorkoutLoadBasis.notApplicable);
      expect(levelSet.weightKg, isNull);
    },
  );

  testWidgets('inline cardio submission disables repeat save while pending', (
    tester,
  ) async {
    final cardio = FakeCardioActivityRepository()
      ..createGate = Completer<void>();
    await _open(tester, cardio: cardio);
    await _openManualStrengthLogger(tester);
    await _switchLogMode(tester, 'Cardio');

    final minutes = find.byKey(const Key('inline_cardio_duration_minutes'));
    await tester.ensureVisible(minutes);
    await tester.pump();
    await tester.enterText(minutes, '10');
    final calories = find.byKey(const Key('inline_cardio_calories'));
    await tester.ensureVisible(calories);
    await tester.pump();
    await tester.enterText(calories, '20');
    final distance = find.byKey(const Key('inline_cardio_distance_km'));
    await tester.ensureVisible(distance);
    await tester.pump();
    await tester.enterText(distance, '2');

    final save = find.byKey(const Key('save_inline_cardio'));
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pump();

    expect(cardio.createCalls, 1);
    expect(find.text('Saving activity…'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(
            find.descendant(of: save, matching: find.byType(FilledButton)),
          )
          .onPressed,
      isNull,
    );

    await tester.tap(save, warnIfMissed: false);
    await tester.pump();
    expect(cardio.createCalls, 1);

    cardio.createGate!.complete();
    await tester.pumpAndSettle();
    expect(cardio.createCalls, 1);
    expect(cardio.activities, hasLength(1));
    expect(find.textContaining('Cardio activity logged'), findsOneWidget);
    expect(tester.widget<TextFormField>(minutes).controller!.text, '0');
    expect(tester.widget<TextFormField>(calories).controller!.text, isEmpty);
    expect(tester.widget<TextFormField>(distance).controller!.text, isEmpty);
  });

  testWidgets(
    'inline cardio save failure preserves entered values and clears error on retry success',
    (tester) async {
      final cardio = FakeCardioActivityRepository()
        ..createFailure = CardioFailureKind.unavailable;
      await _open(tester, cardio: cardio);
      await _openManualStrengthLogger(tester);
      await _switchLogMode(tester, 'Cardio');

      final minutes = find.byKey(const Key('inline_cardio_duration_minutes'));
      await tester.ensureVisible(minutes);
      await tester.pump();
      await tester.enterText(minutes, '10');
      final calories = find.byKey(const Key('inline_cardio_calories'));
      await tester.ensureVisible(calories);
      await tester.pump();
      await tester.enterText(calories, '20');
      final distance = find.byKey(const Key('inline_cardio_distance_km'));
      await tester.ensureVisible(distance);
      await tester.pump();
      await tester.enterText(distance, '2');

      final save = find.byKey(const Key('save_inline_cardio'));
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();

      expect(cardio.createCalls, 1);
      expect(
        tester.widget<Text>(find.byKey(const Key('inline_cardio_error'))).data,
        'Cardio activities are temporarily unavailable. Your entries are still here; please try again.',
      );
      expect(tester.widget<TextFormField>(minutes).controller!.text, '10');
      expect(tester.widget<TextFormField>(calories).controller!.text, '20');
      expect(tester.widget<TextFormField>(distance).controller!.text, '2');

      cardio.createFailure = null;
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();

      expect(cardio.createCalls, 2);
      expect(cardio.activities, hasLength(1));
      expect(find.byKey(const Key('inline_cardio_error')), findsNothing);
      expect(tester.widget<TextFormField>(minutes).controller!.text, '0');
      expect(tester.widget<TextFormField>(calories).controller!.text, isEmpty);
      expect(tester.widget<TextFormField>(distance).controller!.text, isEmpty);
    },
  );

  testWidgets(
    'switching to Cardio during pending strength save completes without error and resets strength form',
    (tester) async {
      final sessions = _ManualSessionRepository()..saveGate = Completer<void>();
      await _open(tester, sessions: sessions);
      await _openManualStrengthLogger(tester);
      await _chooseManualExercise(tester);
      await _enterManualSets(tester);

      final save = find.byKey(const Key('save_manual_workout'));
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pump();
      expect(sessions.saveCalls, 1);

      final cardioSegment = find.descendant(
        of: find.byKey(const Key('workout_log_mode_toggle')),
        matching: find.text('Cardio'),
      );
      await Scrollable.ensureVisible(
        tester.element(cardioSegment),
        alignment: 0.5,
      );
      await tester.pump();
      await tester.tap(cardioSegment);
      await tester.pump();

      sessions.saveGate!.complete();
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Exercise logged · Estimated 10m 45s'), findsOneWidget);

      await _switchLogMode(tester, 'Strength');
      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('manual_set_reps_0')))
            .controller!
            .text,
        isEmpty,
      );
      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('manual_set_weight_0')))
            .controller!
            .text,
        isEmpty,
      );
    },
  );

  testWidgets(
    'unexpected thrown error restores save button and preserves entries for strength and cardio',
    (tester) async {
      final sessions = _ThrowingManualSessionRepository();
      final cardio = _ThrowingCardioRepository();
      await _open(tester, sessions: sessions, cardio: cardio);
      await _openManualStrengthLogger(tester);
      await _chooseManualExercise(tester);
      await _enterManualSets(tester);

      final strengthSave = find.byKey(const Key('save_manual_workout'));
      await tester.ensureVisible(strengthSave);
      await tester.pumpAndSettle();
      await tester.tap(strengthSave);
      await tester.pumpAndSettle();

      expect(sessions.saveCalls, 1);
      expect(
        find.text(
          'The workout could not be saved. Your entries are still here; retry when available.',
        ),
        findsOneWidget,
      );
      expect(
        tester
            .widget<FilledButton>(
              find.descendant(
                of: strengthSave,
                matching: find.byType(FilledButton),
              ),
            )
            .onPressed,
        isNotNull,
      );
      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('manual_set_reps_0')))
            .controller!
            .text,
        '8',
      );
      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('manual_set_weight_0')))
            .controller!
            .text,
        '42.5',
      );

      await _switchLogMode(tester, 'Cardio');
      final minutes = find.byKey(const Key('inline_cardio_duration_minutes'));
      await tester.ensureVisible(minutes);
      await tester.pump();
      await tester.enterText(minutes, '10');
      final calories = find.byKey(const Key('inline_cardio_calories'));
      await tester.ensureVisible(calories);
      await tester.pump();
      await tester.enterText(calories, '20');
      final distance = find.byKey(const Key('inline_cardio_distance_km'));
      await tester.ensureVisible(distance);
      await tester.pump();
      await tester.enterText(distance, '2');

      final cardioSave = find.byKey(const Key('save_inline_cardio'));
      await tester.ensureVisible(cardioSave);
      await tester.pumpAndSettle();
      await tester.tap(cardioSave);
      await tester.pumpAndSettle();

      expect(cardio.createCalls, 1);
      expect(find.byKey(const Key('inline_cardio_error')), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.descendant(
                of: cardioSave,
                matching: find.byType(FilledButton),
              ),
            )
            .onPressed,
        isNotNull,
      );
      expect(tester.widget<TextFormField>(minutes).controller!.text, '10');
      expect(tester.widget<TextFormField>(calories).controller!.text, '20');
      expect(tester.widget<TextFormField>(distance).controller!.text, '2');
    },
  );

  testWidgets(
    'post-save history refresh failure after successful manual strength save keeps form cleared',
    (tester) async {
      final sessions = _UnifiedWorkoutLogRepository()
        ..historyFailure = WorkoutFailureKind.unavailable;
      await _open(tester, sessions: sessions);
      await _openManualStrengthLogger(tester);
      await _chooseManualExercise(tester);
      await _enterManualSets(tester);

      final initialHistoryCalls = sessions.historyCalls;
      final save = find.byKey(const Key('save_manual_workout'));
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(sessions.sessions, hasLength(1));
      expect(sessions.historyCalls, greaterThan(initialHistoryCalls));
      expect(find.text('Exercise logged · Estimated 10m 45s'), findsOneWidget);
      expect(
        find.textContaining('The workout could not be saved.'),
        findsNothing,
      );
      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('manual_set_reps_0')))
            .controller!
            .text,
        isEmpty,
      );
      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('manual_set_weight_0')))
            .controller!
            .text,
        isEmpty,
      );
    },
  );

  testWidgets(
    'disposing logging page while manual strength save is pending does not throw',
    (tester) async {
      final sessions = _ManualSessionRepository()..saveGate = Completer<void>();
      await _open(tester, sessions: sessions);
      await _openManualStrengthLogger(tester);
      await _chooseManualExercise(tester);
      await _enterManualSets(tester);

      final save = find.byKey(const Key('save_manual_workout'));
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pump();
      expect(sessions.saveCalls, 1);

      await tester.pumpWidget(const SizedBox.shrink());
      sessions.saveGate!.complete();
      await tester.pump();

      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Log Workout forms omit redundant Library buttons while preserving top-level Library navigation',
    (tester) async {
      await _open(tester);
      await _openManualStrengthLogger(tester);

      expect(find.byKey(const Key('strength_manage_in_library')), findsNothing);
      expect(find.text('Create or edit exercises in Library'), findsNothing);
      await _chooseManualExercise(tester);
      expect(find.text('Barbell Bench Press'), findsOneWidget);

      await _switchLogMode(tester, 'Cardio');

      expect(find.byKey(const Key('cardio_manage_in_library')), findsNothing);
      expect(find.text('Create or edit exercises in Library'), findsNothing);
      expect(
        find.byKey(const Key('inline_cardio_activity_type')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('save_inline_cardio')), findsOneWidget);

      final library = find.descendant(
        of: find.byKey(const Key('workout_section_switcher')),
        matching: find.text('Library'),
      );
      await tester.ensureVisible(library);
      await tester.pumpAndSettle();
      await tester.tap(library);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('exercise_search_field')), findsOneWidget);
    },
  );

  testWidgets(
    'manual Strength optional actual duration validates, preserves across modes, saves userEntered, and clears on success',
    (tester) async {
      final sessions = _ManualSessionRepository();
      await _open(tester, sessions: sessions);
      await _openManualStrengthLogger(tester);
      await _chooseManualExercise(tester);
      await _enterManualSets(tester);

      final durationField = find.byKey(
        const Key('manual_actual_duration_minutes'),
      );
      await tester.ensureVisible(durationField);
      await tester.pumpAndSettle();
      expect(find.text('Actual duration (minutes, optional)'), findsOneWidget);

      final save = find.byKey(const Key('save_manual_workout'));
      for (final badValue in ['0', '-5', 'abc', '12.5']) {
        await tester.ensureVisible(durationField);
        await tester.pumpAndSettle();
        await tester.enterText(durationField, badValue);
        await tester.ensureVisible(save);
        await tester.pumpAndSettle();
        await tester.tap(save);
        await tester.pumpAndSettle();
        expect(sessions.saveCalls, 0);
        expect(
          find.text('Enter a positive whole number of minutes.'),
          findsOneWidget,
        );
      }

      await tester.ensureVisible(durationField);
      await tester.pumpAndSettle();
      await tester.enterText(durationField, '1441');
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(sessions.saveCalls, 0);
      expect(
        find.text('Maximum duration is 1,440 minutes (24 hours).'),
        findsOneWidget,
      );

      await tester.ensureVisible(durationField);
      await tester.pumpAndSettle();
      await tester.enterText(durationField, '45');

      // Draft survives switching between Strength and Cardio modes.
      await _switchLogMode(tester, 'Cardio');
      await _switchLogMode(tester, 'Strength');
      expect(
        tester.widget<TextFormField>(durationField).controller!.text,
        '45',
      );

      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();

      expect(sessions.saveCalls, 1);
      expect(sessions.savedDraft?.recordedDurationSeconds, 45 * 60);
      expect(
        sessions.savedDraft?.durationSource,
        WorkoutDurationSource.userEntered,
      );
      expect(find.text('Exercise logged · User-entered 45m'), findsOneWidget);
      expect(
        tester.widget<TextFormField>(durationField).controller!.text,
        isEmpty,
      );
    },
  );

  testWidgets(
    'manual Strength optional actual duration accepts 1,440 minute boundary',
    (tester) async {
      final sessions = _ManualSessionRepository();
      await _open(tester, sessions: sessions);
      await _openManualStrengthLogger(tester);
      await _chooseManualExercise(tester);
      await _enterManualSets(tester);

      final durationField = find.byKey(
        const Key('manual_actual_duration_minutes'),
      );
      await tester.ensureVisible(durationField);
      await tester.pumpAndSettle();
      await tester.enterText(durationField, '1440');

      final save = find.byKey(const Key('save_manual_workout'));
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();

      expect(sessions.saveCalls, 1);
      expect(sessions.savedDraft?.recordedDurationSeconds, 1440 * 60);
      expect(
        sessions.savedDraft?.durationSource,
        WorkoutDurationSource.userEntered,
      );
      expect(find.text('Exercise logged · User-entered 24h'), findsOneWidget);
    },
  );

  testWidgets(
    'recent workout logs include completed manual and active-timer sessions while excluding unfinished and abandoned sessions',
    (tester) async {
      final t1 = DateTime.utc(2026, 12, 18, 9, 0);
      final t2 = DateTime.utc(2026, 12, 18, 10, 0);
      final t3 = DateTime.utc(2026, 12, 18, 11, 0);
      final t4 = DateTime.utc(2026, 12, 18, 12, 0);
      final sessions = _UnifiedWorkoutLogRepository(
        ignoreStatusFilterInHistory: true,
        initialSessions: [
          WorkoutSession(
            id: '123e4567-e89b-42d3-a456-426614174701',
            ownerId: cardioTestOwner,
            name: 'Completed Manual Bench',
            startedAt: t1,
            completedAt: t1,
            recordedDurationSeconds: 420,
            durationSource: WorkoutDurationSource.estimated,
            isManualLog: true,
            status: WorkoutSessionStatus.completed,
          ),
          WorkoutSession(
            id: '123e4567-e89b-42d3-a456-426614174702',
            ownerId: cardioTestOwner,
            name: 'Completed Active Timer Upper',
            startedAt: t2,
            completedAt: t2.add(const Duration(minutes: 42)),
            recordedDurationSeconds: 2520,
            durationSource: WorkoutDurationSource.activeTimer,
            isManualLog: false,
            status: WorkoutSessionStatus.completed,
          ),
          WorkoutSession(
            id: '123e4567-e89b-42d3-a456-426614174703',
            ownerId: cardioTestOwner,
            name: 'Abandoned Pull Session',
            startedAt: t3,
            abandonedAt: t3.add(const Duration(minutes: 10)),
            isManualLog: false,
            status: WorkoutSessionStatus.abandoned,
          ),
          WorkoutSession(
            id: '123e4567-e89b-42d3-a456-426614174704',
            ownerId: cardioTestOwner,
            name: 'Unfinished Leg Session',
            startedAt: t4,
            isManualLog: false,
            status: WorkoutSessionStatus.unfinished,
          ),
        ],
      );

      await _open(tester, sessions: sessions);
      await _openManualStrengthLogger(tester);

      await tester.ensureVisible(
        find.byKey(const Key('recent_workout_logs_section')),
      );
      await tester.pumpAndSettle();

      expect(find.text('Completed Active Timer Upper'), findsOneWidget);
      expect(find.text('Active timer 42m'), findsOneWidget);
      expect(find.text('Completed Manual Bench'), findsOneWidget);
      expect(find.text('Estimated 7m'), findsOneWidget);
      expect(find.text('Abandoned Pull Session'), findsNothing);
      expect(find.text('Unfinished Leg Session'), findsNothing);
      expect(
        find.byKey(
          const Key(
            'recent_strength_delete_123e4567-e89b-42d3-a456-426614174701',
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(
          const Key(
            'recent_strength_delete_123e4567-e89b-42d3-a456-426614174702',
          ),
        ),
        findsNothing,
      );
    },
  );

  testWidgets(
    'recent workout logs preserve deterministic id tie-breaking and retain up to 50 mixed completed sessions',
    (tester) async {
      final base = DateTime.utc(2026, 12, 18, 12, 0);
      final sessionsList = <WorkoutSession>[
        for (var i = 0; i < 50; i++)
          WorkoutSession(
            id: '123e4567-e89b-42d3-a456-426614174${(100 + i).toString().padLeft(3, '0')}',
            ownerId: cardioTestOwner,
            name: i.isEven ? 'Timer Workout $i' : 'Manual Workout $i',
            // Force identical timestamp on the two newest entries to verify id tie-break.
            startedAt: i >= 48
                ? base.add(const Duration(hours: 1))
                : base.subtract(Duration(minutes: 50 - i)),
            completedAt: i >= 48
                ? base.add(const Duration(hours: 1))
                : base.subtract(Duration(minutes: 50 - i)),
            recordedDurationSeconds: 600,
            durationSource: i.isEven
                ? WorkoutDurationSource.activeTimer
                : WorkoutDurationSource.userEntered,
            isManualLog: i.isOdd,
            status: WorkoutSessionStatus.completed,
          ),
      ];
      final sessions = _UnifiedWorkoutLogRepository(
        initialSessions: sessionsList,
      );

      await _open(tester, sessions: sessions);
      await _openManualStrengthLogger(tester);

      expect(sessions.lastHistoryLimit, 50);
      final log0 = find.byKey(const Key('recent_workout_log_0'));
      final log1 = find.byKey(const Key('recent_workout_log_1'));
      await tester.ensureVisible(log0);
      await tester.pumpAndSettle();
      // Higher ID (...149 -> Manual Workout 49) comes before (...148 -> Timer Workout 48) on tie.
      expect(
        find.descendant(of: log0, matching: find.text('Manual Workout 49')),
        findsOneWidget,
      );
      await tester.ensureVisible(log1);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: log1, matching: find.text('Timer Workout 48')),
        findsOneWidget,
      );
      // Verify all 50 completed sessions are retained without post-fetch manual filtering truncation.
      final log49 = find.byKey(const Key('recent_workout_log_49'));
      await tester.scrollUntilVisible(
        log49,
        400,
        scrollable: _loggingScrollable(),
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: log49, matching: find.text('Timer Workout 0')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'recent workout logs disclose set metadata failures accessibly and retry metadata without refetching sessions or cardio',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        final now = DateTime.utc(2026, 12, 18, 13, 0);
        const sessionId = '123e4567-e89b-42d3-a456-426614174711';
        const exerciseId = '123e4567-e89b-42d3-a456-426614174712';
        const setId = '123e4567-e89b-42d3-a456-426614174713';
        final sessions = _UnifiedWorkoutLogRepository(
          initialSessions: [
            WorkoutSession(
              id: sessionId,
              ownerId: cardioTestOwner,
              name: 'Barbell Squat',
              startedAt: now,
              completedAt: now,
              recordedDurationSeconds: 900,
              durationSource: WorkoutDurationSource.userEntered,
              isManualLog: true,
              status: WorkoutSessionStatus.completed,
            ),
          ],
          initialExercises: [
            WorkoutSessionExercise(
              id: exerciseId,
              sessionId: sessionId,
              exercise: WorkoutExerciseReference(
                exerciseId: 'barbell_squat',
                isCustom: false,
              ),
              order: 1,
              plannedSets: 1,
            ),
          ],
        );
        final sets = _UnifiedWorkoutSetRepository(
          initialSets: [
            WorkoutSet(
              id: setId,
              ownerId: cardioTestOwner,
              sessionExerciseId: exerciseId,
              setNumber: 1,
              repetitions: 5,
              weightKg: 100,
              loadType: WorkoutLoadType.mass,
              loadValue: 100,
              loadUnit: WorkoutLoadUnit.kg,
              loadBasis: WorkoutLoadBasis.total,
              isCompleted: true,
              createdAt: now,
              updatedAt: now,
            ),
          ],
        )..setsFailure = WorkoutFailureKind.unavailable;
        final cardio = FakeCardioActivityRepository();

        await _open(tester, sessions: sessions, sets: sets, cardio: cardio);
        await _openManualStrengthLogger(tester);

        final errorBanner = find.byKey(
          const Key('recent_workout_logs_metadata_error'),
        );
        await tester.ensureVisible(errorBanner);
        await tester.pumpAndSettle();

        expect(find.text('Barbell Squat'), findsOneWidget);
        expect(find.text('User-entered 15m'), findsOneWidget);
        expect(find.text('Set details unavailable'), findsOneWidget);
        expect(find.textContaining('0 sets'), findsNothing);
        expect(
          find.byKey(const Key('recent_strength_delete_$sessionId')),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel('Retry loading set details'),
          findsOneWidget,
        );

        final historyCallsBeforeRetry = sessions.historyCalls;
        final cardioCallsBeforeRetry = cardio.listCalls;
        final exerciseCallsBeforeRetry = sessions.exercisesForSessionsCalls;

        sets.setsFailure = null;
        await tester.tap(
          find.byKey(const Key('recent_workout_logs_metadata_retry')),
        );
        await tester.pumpAndSettle();

        expect(sessions.historyCalls, historyCallsBeforeRetry);
        expect(cardio.listCalls, cardioCallsBeforeRetry);
        expect(
          sessions.exercisesForSessionsCalls,
          exerciseCallsBeforeRetry + 1,
        );
        expect(
          find.byKey(const Key('recent_workout_logs_metadata_error')),
          findsNothing,
        );
        expect(find.text('Set details unavailable'), findsNothing);
        expect(find.text('1 set'), findsOneWidget);
        expect(find.text('5 reps'), findsOneWidget);
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'recent workout logs preserve successful sessions during partial non-batch set metadata failure and recover failed sessions on retry',
    (tester) async {
      final t1 = DateTime.utc(2026, 12, 18, 12, 0);
      final t2 = DateTime.utc(2026, 12, 18, 14, 0);
      const okSessionId = '123e4567-e89b-42d3-a456-426614174721';
      const okExerciseId = '123e4567-e89b-42d3-a456-426614174722';
      const okSetId = '123e4567-e89b-42d3-a456-426614174723';
      const failSessionId = '123e4567-e89b-42d3-a456-426614174724';
      const failExerciseId = '123e4567-e89b-42d3-a456-426614174725';
      const failSetId = '123e4567-e89b-42d3-a456-426614174726';

      final sessions = _UnifiedWorkoutLogRepository(
        initialSessions: [
          WorkoutSession(
            id: okSessionId,
            ownerId: cardioTestOwner,
            name: 'Deadlift',
            startedAt: t2,
            completedAt: t2,
            recordedDurationSeconds: 600,
            durationSource: WorkoutDurationSource.userEntered,
            isManualLog: true,
            status: WorkoutSessionStatus.completed,
          ),
          WorkoutSession(
            id: failSessionId,
            ownerId: cardioTestOwner,
            name: 'Front Squat',
            startedAt: t1,
            completedAt: t1,
            recordedDurationSeconds: 480,
            durationSource: WorkoutDurationSource.estimated,
            isManualLog: true,
            status: WorkoutSessionStatus.completed,
          ),
        ],
        initialExercises: [
          WorkoutSessionExercise(
            id: okExerciseId,
            sessionId: okSessionId,
            exercise: WorkoutExerciseReference(
              exerciseId: 'deadlift',
              isCustom: false,
            ),
            order: 1,
            plannedSets: 1,
          ),
          WorkoutSessionExercise(
            id: failExerciseId,
            sessionId: failSessionId,
            exercise: WorkoutExerciseReference(
              exerciseId: 'front_squat',
              isCustom: false,
            ),
            order: 1,
            plannedSets: 1,
          ),
        ],
      );
      final sets = _NonBatchWorkoutSetRepository(
        failingExerciseIds: {failExerciseId},
        initialSets: [
          WorkoutSet(
            id: okSetId,
            ownerId: cardioTestOwner,
            sessionExerciseId: okExerciseId,
            setNumber: 1,
            repetitions: 5,
            weightKg: 140,
            loadType: WorkoutLoadType.mass,
            loadValue: 140,
            loadUnit: WorkoutLoadUnit.kg,
            loadBasis: WorkoutLoadBasis.total,
            isCompleted: true,
            createdAt: t2,
            updatedAt: t2,
          ),
          WorkoutSet(
            id: failSetId,
            ownerId: cardioTestOwner,
            sessionExerciseId: failExerciseId,
            setNumber: 1,
            repetitions: 6,
            weightKg: 80,
            loadType: WorkoutLoadType.mass,
            loadValue: 80,
            loadUnit: WorkoutLoadUnit.kg,
            loadBasis: WorkoutLoadBasis.total,
            isCompleted: true,
            createdAt: t1,
            updatedAt: t1,
          ),
        ],
      );

      await _open(tester, sessions: sessions, sets: sets);
      await _openManualStrengthLogger(tester);

      final log0 = find.byKey(const Key('recent_workout_log_0'));
      final log1 = find.byKey(const Key('recent_workout_log_1'));
      await tester.ensureVisible(log0);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: log0, matching: find.text('Deadlift')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: log0, matching: find.text('1 set')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: log0,
          matching: find.text('Set details unavailable'),
        ),
        findsNothing,
      );

      await tester.ensureVisible(log1);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: log1, matching: find.text('Front Squat')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: log1,
          matching: find.text('Set details unavailable'),
        ),
        findsOneWidget,
      );

      sets.failingExerciseIds.clear();
      sets.listSetsCalls = 0;
      await tester.ensureVisible(
        find.byKey(const Key('recent_workout_logs_metadata_retry')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const Key('recent_workout_logs_metadata_retry')),
      );
      await tester.pumpAndSettle();

      // Only the failed session's exercise was retried.
      expect(sets.listSetsCalls, 1);
      expect(
        find.byKey(const Key('recent_workout_logs_metadata_error')),
        findsNothing,
      );
      await tester.ensureVisible(log1);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: log1, matching: find.text('6 reps')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'stale metadata retry responses are discarded after a newer recent logs refresh',
    (tester) async {
      final t1 = DateTime.utc(2026, 12, 18, 12, 0);
      final t2 = DateTime.utc(2026, 12, 18, 16, 0);
      const sessionId = '123e4567-e89b-42d3-a456-426614174731';
      const exerciseId = '123e4567-e89b-42d3-a456-426614174732';
      const setId = '123e4567-e89b-42d3-a456-426614174733';

      final sessions = _UnifiedWorkoutLogRepository(
        initialSessions: [
          WorkoutSession(
            id: sessionId,
            ownerId: cardioTestOwner,
            name: 'Older Press',
            startedAt: t1,
            completedAt: t1,
            recordedDurationSeconds: 300,
            durationSource: WorkoutDurationSource.userEntered,
            isManualLog: true,
            status: WorkoutSessionStatus.completed,
          ),
        ],
        initialExercises: [
          WorkoutSessionExercise(
            id: exerciseId,
            sessionId: sessionId,
            exercise: WorkoutExerciseReference(
              exerciseId: 'overhead_press',
              isCustom: false,
            ),
            order: 1,
            plannedSets: 1,
          ),
        ],
      );
      final sets = _UnifiedWorkoutSetRepository(
        initialSets: [
          WorkoutSet(
            id: setId,
            ownerId: cardioTestOwner,
            sessionExerciseId: exerciseId,
            setNumber: 1,
            repetitions: 12,
            weightKg: 30,
            loadType: WorkoutLoadType.mass,
            loadValue: 30,
            loadUnit: WorkoutLoadUnit.kg,
            loadBasis: WorkoutLoadBasis.total,
            isCompleted: true,
            createdAt: t1,
            updatedAt: t1,
          ),
        ],
      )..setsFailure = WorkoutFailureKind.unavailable;
      final cardio = FakeCardioActivityRepository(clock: () => t2);

      await _open(tester, sessions: sessions, sets: sets, cardio: cardio);
      await _openManualStrengthLogger(tester);

      final retryBtn = find.byKey(
        const Key('recent_workout_logs_metadata_retry'),
      );
      await tester.ensureVisible(retryBtn);
      await tester.pumpAndSettle();

      // Start metadata retry gated behind a Completer that will resolve with failure AFTER a newer refresh succeeds.
      final staleCompleter = Completer<WorkoutResult<List<WorkoutSet>>>();
      sets.nextBatchResult = staleCompleter;
      sets.setsFailure = null;
      await tester.tap(retryBtn);
      await tester.pump();
      expect(find.text('Retrying set details…'), findsOneWidget);

      // Save an inline cardio workout, triggering _loadRecent() while metadata retry is in-flight.
      await _switchLogMode(tester, 'Cardio');
      final minutes = find.byKey(const Key('inline_cardio_duration_minutes'));
      await tester.ensureVisible(minutes);
      await tester.enterText(minutes, '20');
      final title = find.byKey(const Key('inline_cardio_title'));
      await tester.ensureVisible(title);
      await tester.enterText(title, 'Fresh Jog');
      final saveCardio = find.byKey(const Key('save_inline_cardio'));
      await tester.ensureVisible(saveCardio);
      await tester.pumpAndSettle();
      await tester.tap(saveCardio);
      await tester.pumpAndSettle();

      // Complete stale retry with failure now; newer state must remain intact without reverting to failure.
      staleCompleter.complete(
        const WorkoutFailure(WorkoutFailureKind.unavailable),
      );
      await tester.pumpAndSettle();

      expect(find.text('Fresh Jog'), findsOneWidget);
      expect(find.text('Older Press'), findsOneWidget);
      expect(find.text('12 reps'), findsOneWidget);
      expect(find.text('Set details unavailable'), findsNothing);
      expect(
        find.byKey(const Key('recent_workout_logs_metadata_error')),
        findsNothing,
      );
      expect(find.text('Retrying set details…'), findsNothing);
    },
  );

  testWidgets(
    'completed strength session with zero exercises renders cleanly without metadata error or 0 sets',
    (tester) async {
      final now = DateTime.utc(2026, 12, 18, 11, 0);
      final sessions = _UnifiedWorkoutLogRepository(
        initialSessions: [
          WorkoutSession(
            id: '123e4567-e89b-42d3-a456-426614174739',
            ownerId: cardioTestOwner,
            name: 'Empty Active Timer Session',
            startedAt: now,
            completedAt: now.add(const Duration(minutes: 10)),
            recordedDurationSeconds: 600,
            durationSource: WorkoutDurationSource.activeTimer,
            isManualLog: false,
            status: WorkoutSessionStatus.completed,
          ),
        ],
      );
      final sets = _UnifiedWorkoutSetRepository();

      await _open(tester, sessions: sessions, sets: sets);
      await _openManualStrengthLogger(tester);

      await tester.ensureVisible(find.byKey(const Key('recent_workout_log_0')));
      await tester.pumpAndSettle();

      expect(find.text('Empty Active Timer Session'), findsOneWidget);
      expect(find.text('Active timer 10m'), findsOneWidget);
      expect(find.text('Set details unavailable'), findsNothing);
      expect(find.textContaining('0 sets'), findsNothing);
      expect(
        find.byKey(const Key('recent_workout_logs_metadata_error')),
        findsNothing,
      );
    },
  );

  testWidgets(
    'returning from unmodified strength or cardio details skips redundant refresh, while updated and deleted strength results refresh',
    (tester) async {
      final t1 = DateTime.utc(2026, 12, 18, 10, 0);
      const sessionId = '123e4567-e89b-42d3-a456-426614174741';
      const exerciseId = '123e4567-e89b-42d3-a456-426614174742';
      const setId = '123e4567-e89b-42d3-a456-426614174743';
      const cardioId = '123e4567-e89b-42d3-a456-426614174744';

      final initialSession = WorkoutSession(
        id: sessionId,
        ownerId: cardioTestOwner,
        name: 'Incline Bench',
        startedAt: t1,
        completedAt: t1,
        recordedDurationSeconds: 900,
        durationSource: WorkoutDurationSource.userEntered,
        isManualLog: true,
        status: WorkoutSessionStatus.completed,
      );
      final sessions = _UnifiedWorkoutLogRepository(
        initialSessions: [initialSession],
        initialExercises: [
          WorkoutSessionExercise(
            id: exerciseId,
            sessionId: sessionId,
            exercise: WorkoutExerciseReference(
              exerciseId: 'barbell_bench_press',
              isCustom: false,
            ),
            order: 1,
            plannedSets: 1,
          ),
        ],
      );
      final sets = _UnifiedWorkoutSetRepository(
        initialSets: [
          WorkoutSet(
            id: setId,
            ownerId: cardioTestOwner,
            sessionExerciseId: exerciseId,
            setNumber: 1,
            repetitions: 8,
            weightKg: 60,
            loadType: WorkoutLoadType.mass,
            loadValue: 60,
            loadUnit: WorkoutLoadUnit.kg,
            loadBasis: WorkoutLoadBasis.total,
            isCompleted: true,
            createdAt: t1,
            updatedAt: t1,
          ),
        ],
      );
      final cardio = FakeCardioActivityRepository(
        initial: [
          CardioActivity(
            id: cardioId,
            ownerUserId: cardioTestOwner,
            activityType: CardioActivityType.running,
            activityAt: t1.subtract(const Duration(hours: 1)),
            durationSeconds: 1200,
            title: 'Easy Shakeout',
            createdAt: t1.subtract(const Duration(hours: 1)),
            updatedAt: t1.subtract(const Duration(hours: 1)),
          ),
        ],
      );
      final summaryWorkouts = _CountingSummaryWorkoutsRepository([
        initialSession,
      ]);
      final dashboard = HomeDashboardRepository(
        currentUserId: () => cardioTestOwner,
        workouts: summaryWorkouts,
        cardio: cardio,
      );
      addTearDown(dashboard.dispose);

      await _open(
        tester,
        sessions: sessions,
        sets: sets,
        cardio: cardio,
        dashboard: dashboard,
      );
      await _openManualStrengthLogger(tester);

      final historyBeforeBack = sessions.historyCalls;
      final summaryBeforeBack = summaryWorkouts.calls;
      final cardioListBeforeBack = cardio.listCalls;

      // 1. Open and return from unmodified Strength details page.
      final strengthCard = find.byKey(const Key('recent_workout_log_0'));
      await tester.ensureVisible(strengthCard);
      await tester.pumpAndSettle();
      await tester.tap(strengthCard);
      await tester.pumpAndSettle();
      expect(find.byType(WorkoutSessionDetailsPage), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(sessions.historyCalls, historyBeforeBack);
      expect(summaryWorkouts.calls, summaryBeforeBack);
      expect(cardio.listCalls, cardioListBeforeBack);

      // 2. Open and return from unmodified Cardio details page.
      final cardioCard = find.byKey(const Key('recent_workout_log_1'));
      await tester.ensureVisible(cardioCard);
      await tester.pumpAndSettle();
      await tester.tap(cardioCard);
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(sessions.historyCalls, historyBeforeBack);
      expect(summaryWorkouts.calls, summaryBeforeBack);
      expect(cardio.listCalls, cardioListBeforeBack);

      // 3. Open Strength details and pop with WorkoutSessionDetailsResult.updated.
      await tester.ensureVisible(strengthCard);
      await tester.pumpAndSettle();
      await tester.tap(strengthCard);
      await tester.pumpAndSettle();

      final updatedSession = WorkoutSession(
        id: sessionId,
        ownerId: cardioTestOwner,
        name: 'Incline Bench Updated',
        startedAt: t1,
        completedAt: t1,
        recordedDurationSeconds: 900,
        durationSource: WorkoutDurationSource.userEntered,
        isManualLog: true,
        status: WorkoutSessionStatus.completed,
      );
      sessions.sessions[0] = updatedSession;
      Navigator.of(tester.element(find.byType(WorkoutSessionDetailsPage)))
          .pop(WorkoutSessionDetailsResult.updated(updatedSession));
      await tester.pumpAndSettle();

      expect(find.text('Workout updated.'), findsOneWidget);
      expect(sessions.historyCalls, historyBeforeBack + 1);
      expect(summaryWorkouts.calls, greaterThan(summaryBeforeBack));
      expect(find.text('Incline Bench Updated'), findsOneWidget);

      // Dismiss snackbar before checking next snackbar.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      // 4. Open Strength details and pop with WorkoutSessionDetailsResult.deleted.
      final historyBeforeDeleteResult = sessions.historyCalls;
      final summaryBeforeDeleteResult = summaryWorkouts.calls;
      await tester.ensureVisible(find.byKey(const Key('recent_workout_log_0')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('recent_workout_log_0')));
      await tester.pumpAndSettle();

      sessions.sessions.clear();
      Navigator.of(tester.element(find.byType(WorkoutSessionDetailsPage)))
          .pop(WorkoutSessionDetailsResult.deleted(updatedSession));
      await tester.pumpAndSettle();

      expect(find.text('Workout deleted.'), findsOneWidget);
      expect(sessions.historyCalls, historyBeforeDeleteResult + 1);
      expect(summaryWorkouts.calls, greaterThan(summaryBeforeDeleteResult));
      expect(find.text('Incline Bench Updated'), findsNothing);
    },
  );

  testWidgets(
    'strength deletion failure classifies error kinds, prevents duplicate concurrent deletes, and keeps workout until delete succeeds',
    (tester) async {
      final now = DateTime.utc(2026, 12, 18, 15, 0);
      const sessionId = '123e4567-e89b-42d3-a456-426614174751';
      final sessions = _UnifiedWorkoutLogRepository(
        initialSessions: [
          WorkoutSession(
            id: sessionId,
            ownerId: cardioTestOwner,
            name: 'Cable Row',
            startedAt: now,
            completedAt: now,
            recordedDurationSeconds: 480,
            durationSource: WorkoutDurationSource.userEntered,
            isManualLog: true,
            status: WorkoutSessionStatus.completed,
          ),
        ],
      );

      await _open(tester, sessions: sessions);
      await _openManualStrengthLogger(tester);

      final deleteButton = find.byKey(
        const Key('recent_strength_delete_$sessionId'),
      );
      await tester.ensureVisible(deleteButton);
      await tester.pumpAndSettle();

      // 1. Permission / ownership failure shows classified message and keeps item.
      sessions.deleteFailure = WorkoutFailureKind.permissionDenied;
      await tester.tap(deleteButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete').last);
      await tester.pumpAndSettle();

      expect(
        find.text('This exercise log is not available to the active account.'),
        findsOneWidget,
      );
      expect(find.text('Cable Row'), findsOneWidget);
      expect(sessions.deleteCalls, 1);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      // 2. Concurrent delete guard: gate delete in-flight and verify button disables & prevents re-tap.
      sessions.deleteFailure = WorkoutFailureKind.unavailable;
      sessions.deleteGate = Completer<void>();
      await tester.tap(deleteButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete').last);
      await tester.pump();

      expect(tester.widget<IconButton>(deleteButton).onPressed, isNull);
      await tester.tap(deleteButton, warnIfMissed: false);
      await tester.pump();
      expect(sessions.deleteCalls, 2);

      sessions.deleteGate!.complete();
      sessions.deleteGate = null;
      await tester.pumpAndSettle();

      expect(
        find.text(
          'The exercise log could not be deleted right now. Please try again.',
        ),
        findsOneWidget,
      );
      expect(find.text('Cable Row'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      // 3. Conflict and unexpected-throw failures classify clearly while keeping the card.
      sessions.deleteFailure = WorkoutFailureKind.conflict;
      await tester.tap(deleteButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete').last);
      await tester.pumpAndSettle();

      expect(
        find.text(
          'This exercise log changed elsewhere. Refresh and try again.',
        ),
        findsOneWidget,
      );
      expect(find.text('Cable Row'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      sessions.deleteFailure = null;
      sessions.throwOnDelete = true;
      await tester.tap(deleteButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete').last);
      await tester.pumpAndSettle();

      expect(
        find.text(
          'The exercise log could not be deleted right now. Please try again.',
        ),
        findsOneWidget,
      );
      expect(find.text('Cable Row'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      // 4. Successful delete removes the log and refreshes the list.
      sessions.throwOnDelete = false;
      sessions.deleteFailure = null;
      await tester.tap(deleteButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete').last);
      await tester.pumpAndSettle();

      expect(find.text('Exercise log deleted.'), findsOneWidget);
      expect(find.text('Cable Row'), findsNothing);
      expect(find.text('No workout logs yet'), findsOneWidget);
    },
  );

  testWidgets(
    'Prompt 7: Log Workout responsive padding, pinned switcher alignment, and no-overflow layout across 320/360/400/720/840 widths and 200% text scaling',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1;

      final now = DateTime.now();
      final todayStart = DateTime(now.year, now.month, now.day, 9).toUtc();
      final yesterdayStart = todayStart.subtract(const Duration(days: 1));
      final seededSessions = [
        WorkoutSession(
          id: '123e4567-e89b-42d3-a456-426614174710',
          ownerId: cardioTestOwner,
          name: 'Incline Dumbbell Bench Press With Extra Long Exercise Title',
          startedAt: todayStart,
          completedAt: todayStart.add(const Duration(minutes: 14)),
          recordedDurationSeconds: 840,
          durationSource: WorkoutDurationSource.estimated,
          isManualLog: true,
          status: WorkoutSessionStatus.completed,
        ),
        WorkoutSession(
          id: '123e4567-e89b-42d3-a456-426614174711',
          ownerId: cardioTestOwner,
          name: 'Barbell Squat',
          startedAt: yesterdayStart,
          completedAt: yesterdayStart.add(const Duration(minutes: 30)),
          recordedDurationSeconds: 1800,
          durationSource: WorkoutDurationSource.userEntered,
          isManualLog: true,
          status: WorkoutSessionStatus.completed,
        ),
      ];
      final sessions = _UnifiedWorkoutLogRepository(
        initialSessions: seededSessions,
        initialExercises: [
          WorkoutSessionExercise(
            id: '123e4567-e89b-42d3-a456-426614174712',
            sessionId: '123e4567-e89b-42d3-a456-426614174710',
            exercise: WorkoutExerciseReference(
              exerciseId: 'incline_dumbbell_bench_press',
              isCustom: false,
            ),
            order: 1,
            plannedSets: 3,
          ),
        ],
      );
      final sets = _UnifiedWorkoutSetRepository(
        initialSets: [
          for (var i = 0; i < 3; i++)
            WorkoutSet(
              id: '123e4567-e89b-42d3-a456-42661417472$i',
              ownerId: cardioTestOwner,
              sessionExerciseId: '123e4567-e89b-42d3-a456-426614174712',
              setNumber: i + 1,
              repetitions: 10,
              weightKg: 40,
              loadType: WorkoutLoadType.mass,
              loadValue: 20,
              loadUnit: WorkoutLoadUnit.kg,
              loadBasis: WorkoutLoadBasis.perHand,
              isCompleted: true,
              createdAt: todayStart,
              updatedAt: todayStart,
            ),
        ],
      );
      sessions.attachedSetRepository = sets;
      final cardio = FakeCardioActivityRepository(
        initial: [
          CardioActivity(
            id: '123e4567-e89b-42d3-a456-426614174719',
            ownerUserId: cardioTestOwner,
            activityType: CardioActivityType.running,
            activityAt: todayStart.add(const Duration(minutes: 40)),
            durationSeconds: 1200,
            distanceKm: 3.5,
            caloriesBurnedKcal: 260,
            createdAt: todayStart,
            updatedAt: todayStart,
          ),
        ],
      );
      final dashboard = HomeDashboardRepository(
        currentUserId: () => cardioTestOwner,
        workouts: sessions,
        cardio: cardio,
      );
      addTearDown(dashboard.dispose);

      const matrix = <({double width, double textScale, bool expectWide})>[
        (width: 320, textScale: 2.0, expectWide: false),
        (width: 360, textScale: 1.0, expectWide: false),
        (width: 400, textScale: 1.0, expectWide: false),
        (width: 720, textScale: 1.0, expectWide: true),
        (width: 840, textScale: 1.0, expectWide: true),
        (width: 840, textScale: 2.0, expectWide: true),
      ];

      for (final entry in matrix) {
        tester.view.physicalSize = Size(entry.width, 900);
        await tester.pumpWidget(const SizedBox.shrink());
        await _open(
          tester,
          sessions: sessions,
          sets: sets,
          cardio: cardio,
          dashboard: dashboard,
          textScale: entry.textScale,
        );
        await _openManualStrengthLogger(tester);

        final heading = find.byKey(const Key('manual_workout_heading'));
        final switcher = find.byKey(const Key('workout_section_switcher'));
        final headingRect = tester.getRect(heading);
        final expectedPadding = entry.width < 600
            ? AppSpacing.md
            : AppSpacing.lg;
        if (entry.width <= AppSizes.pageContentWide + expectedPadding * 2) {
          expect(headingRect.left, closeTo(expectedPadding, 0.01));
          expect(
            entry.width - headingRect.right,
            closeTo(expectedPadding, 0.01),
          );
        }
        expect(
          headingRect.width,
          lessThanOrEqualTo(AppSizes.pageContentWide + 0.01),
        );
        expect(tester.getRect(switcher).left, closeTo(headingRect.left, 0.01));

        // Verify strength set row and load/unit/basis stacking behavior.
        final unitFinder = find.byKey(const Key('manual_weight_unit'));
        final basisFinder = find.byKey(const Key('manual_load_basis'));
        await _scrollLoggingAndTap(
          tester,
          find.byKey(const Key('manual_add_set')),
        );
        await Scrollable.ensureVisible(tester.element(unitFinder));
        await tester.pumpAndSettle();
        final unitRect = tester.getRect(unitFinder);
        final basisRect = tester.getRect(basisFinder);
        final repsRect = tester.getRect(
          find.byKey(const Key('manual_set_reps_0')),
        );
        final weightRect = tester.getRect(
          find.byKey(const Key('manual_set_weight_0')),
        );
        if (entry.width < 422 || entry.textScale >= 1.5) {
          expect(basisRect.top, greaterThanOrEqualTo(unitRect.bottom - 1));
          expect(weightRect.top, greaterThanOrEqualTo(repsRect.bottom - 1));
        } else {
          expect(basisRect.left, greaterThan(unitRect.right));
          expect(weightRect.left, greaterThan(repsRect.right));
        }

        // Remove set icon button preserves 48x48 accessible touch target.
        final removeSetSize = tester.getSize(
          find.byKey(const Key('manual_set_remove_0')),
        );
        expect(removeSetSize.width, greaterThanOrEqualTo(AppSizes.iconButton));
        expect(removeSetSize.height, greaterThanOrEqualTo(AppSizes.iconButton));

        // Verify Recent Workout Log card preserves 48x48 delete button and clean wrap.
        final deleteFinder = find.byKey(
          const Key(
            'recent_strength_delete_123e4567-e89b-42d3-a456-426614174710',
          ),
        );
        await tester.scrollUntilVisible(
          deleteFinder,
          250,
          scrollable: _loggingScrollable(),
        );
        await tester.pumpAndSettle();
        final deleteSize = tester.getSize(deleteFinder);
        expect(deleteSize.width, greaterThanOrEqualTo(AppSizes.iconButton));
        expect(deleteSize.height, greaterThanOrEqualTo(AppSizes.iconButton));

        // Switch to Cardio and validate H/M/S layout.
        await _switchLogMode(tester, 'Cardio');
        final hoursFinder = find.byKey(
          const Key('inline_cardio_duration_hours'),
        );
        final minutesFinder = find.byKey(
          const Key('inline_cardio_duration_minutes'),
        );
        final secondsFinder = find.byKey(
          const Key('inline_cardio_duration_seconds'),
        );
        await Scrollable.ensureVisible(tester.element(hoursFinder));
        await tester.pumpAndSettle();
        final hoursRect = tester.getRect(hoursFinder);
        final minutesRect = tester.getRect(minutesFinder);
        final secondsRect = tester.getRect(secondsFinder);
        if (entry.width < 430 || entry.textScale > 1.28) {
          expect(minutesRect.top, greaterThanOrEqualTo(hoursRect.bottom - 1));
          expect(secondsRect.top, greaterThanOrEqualTo(minutesRect.bottom - 1));
        } else {
          expect(minutesRect.left, greaterThan(hoursRect.right));
          expect(secondsRect.left, greaterThan(minutesRect.right));
        }

        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'Prompt 7: template logging stacks actual set fields cleanly at 320px 2.0x text scale and 400px without overflow',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1;

      const templateId = '123e4567-e89b-42d3-a456-426614174730';
      final created = DateTime.utc(2026, 4, 1);
      final template = WorkoutTemplate(
        id: templateId,
        ownerId: cardioTestOwner,
        name: 'Upper Power Routine',
        createdAt: created,
        updatedAt: created,
        exercises: [
          WorkoutTemplateExercise(
            id: '123e4567-e89b-42d3-a456-426614174731',
            templateId: templateId,
            exercise: WorkoutExerciseReference(
              exerciseId: 'barbell_bench_press',
              isCustom: false,
            ),
            order: 1,
            plannedSets: 3,
            targetRepetitions: 8,
            targetWeightKg: 60,
          ),
        ],
      );

      for (final scenario
          in <({double width, double textScale, bool stackFields})>[
            (width: 320, textScale: 2.0, stackFields: true),
            (width: 400, textScale: 1.0, stackFields: true),
            (width: 840, textScale: 1.0, stackFields: false),
          ]) {
        tester.view.physicalSize = Size(scenario.width, 900);
        final sessions = _UnifiedWorkoutLogRepository();
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              theme: AppTheme.light,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(scenario.textScale)),
                child: child!,
              ),
              home: Scaffold(
                body: WorkoutLoggingPage(
                  key: ValueKey(
                    'template_responsive_${scenario.width}_${scenario.textScale}',
                  ),
                  exercises: const LocalExerciseRepository(),
                  sessions: sessions,
                  history: sessions,
                  cardio: null,
                  dashboard: null,
                  template: template,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await _scrollLoggingAndTap(
          tester,
          find.byKey(const Key('template_add_actual_set_0')),
        );
        final repsFinder = find.byKey(const Key('template_set_reps_0_0'));
        final weightFinder = find.byKey(const Key('template_set_weight_0_0'));
        await Scrollable.ensureVisible(tester.element(weightFinder));
        await tester.pumpAndSettle();

        final repsRect = tester.getRect(repsFinder);
        final weightRect = tester.getRect(weightFinder);
        if (scenario.stackFields) {
          expect(weightRect.top, greaterThanOrEqualTo(repsRect.bottom - 1));
        } else {
          expect(weightRect.left, greaterThan(repsRect.right));
        }
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'Prompt 7: Weekly chart semantics expose unambiguous weekday names and preserve estimated vs recorded vs unavailable vs empty states',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        // Use a deterministic mid-week local clock so today and yesterday share the same Mon–Sun week.
        final fixedNow = DateTime(2026, 12, 16, 12);
        final todayLocal = DateTime(
          fixedNow.year,
          fixedNow.month,
          fixedNow.day,
        );
        final weekdayNames = const [
          'Monday',
          'Tuesday',
          'Wednesday',
          'Thursday',
          'Friday',
          'Saturday',
          'Sunday',
        ];
        final todayWeekdayName = weekdayNames[todayLocal.weekday - 1];
        final yesterdayWeekdayName =
            weekdayNames[todayLocal.subtract(const Duration(days: 1)).weekday -
                1];

        final todayUtc = DateTime(
          fixedNow.year,
          fixedNow.month,
          fixedNow.day,
          10,
        ).toUtc();
        final yesterdayUtc = todayUtc.subtract(const Duration(days: 1));
        final sessions = _UnifiedWorkoutLogRepository(
          clock: () => fixedNow,
          initialSessions: [
            WorkoutSession(
              id: '123e4567-e89b-42d3-a456-426614174740',
              ownerId: cardioTestOwner,
              name: 'Estimated Lift',
              startedAt: todayUtc,
              completedAt: todayUtc,
              recordedDurationSeconds: 600,
              durationSource: WorkoutDurationSource.estimated,
              isManualLog: true,
              status: WorkoutSessionStatus.completed,
            ),
            WorkoutSession(
              id: '123e4567-e89b-42d3-a456-426614174741',
              ownerId: cardioTestOwner,
              name: 'Timed Lift',
              startedAt: yesterdayUtc,
              completedAt: yesterdayUtc,
              recordedDurationSeconds: 1800,
              durationSource: WorkoutDurationSource.activeTimer,
              isManualLog: false,
              status: WorkoutSessionStatus.completed,
            ),
          ],
        );
        final cardio = FakeCardioActivityRepository(clock: () => fixedNow);
        final dashboard = HomeDashboardRepository(
          currentUserId: () => cardioTestOwner,
          workouts: sessions,
          cardio: cardio,
          clock: () => fixedNow,
        );
        addTearDown(dashboard.dispose);

        await _open(
          tester,
          sessions: sessions,
          cardio: cardio,
          dashboard: dashboard,
        );
        await _openManualStrengthLogger(tester);

        expect(
          find.bySemanticsLabel(
            '$todayWeekdayName: no recorded duration; estimated strength: ~10m',
          ),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel('$yesterdayWeekdayName recorded activity: 30m'),
          findsOneWidget,
        );
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'Prompt 7: Cardio errors expose liveRegion semantics and inline Retry buttons expose contextual labels with 48dp height',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        final sessions = _UnifiedWorkoutLogRepository()
          ..historyFailure = WorkoutFailureKind.unavailable;
        final sets = _UnifiedWorkoutSetRepository();
        final cardio = FakeCardioActivityRepository()
          ..createFailure = CardioFailureKind.unavailable
          ..listFailure = CardioFailureKind.unavailable;
        final dashboard = HomeDashboardRepository(
          currentUserId: () => cardioTestOwner,
          workouts: _FailingHistorySummaryRepository(),
          cardio: cardio,
        );
        addTearDown(dashboard.dispose);

        await _open(
          tester,
          sessions: sessions,
          sets: sets,
          cardio: cardio,
          dashboard: dashboard,
        );
        await _openManualStrengthLogger(tester);

        final retrySummariesButton = find.bySemanticsLabel(
          'Retry loading activity summaries',
        );
        expect(retrySummariesButton, findsWidgets);
        final retryRecentButton = find.bySemanticsLabel(
          'Retry loading recent workout logs',
        );
        await tester.scrollUntilVisible(
          retryRecentButton,
          250,
          scrollable: _loggingScrollable(),
        );
        await tester.pumpAndSettle();
        expect(retryRecentButton, findsOneWidget);
        expect(
          tester.getSize(retryRecentButton).height,
          greaterThanOrEqualTo(AppSizes.minimumTapTarget),
        );

        // Trigger cardio duration and create errors and verify liveRegion flags.
        await _switchLogMode(tester, 'Cardio');
        await _scrollLoggingAndTap(
          tester,
          find.byKey(const Key('save_inline_cardio')),
        );
        final durationError = find.byKey(
          const Key('inline_cardio_duration_error'),
        );
        expect(durationError, findsOneWidget);
        expect(
          tester.getSemantics(durationError).flagsCollection.isLiveRegion,
          isTrue,
        );

        await tester.enterText(
          find.byKey(const Key('inline_cardio_duration_minutes')),
          '20',
        );
        await _scrollLoggingAndTap(
          tester,
          find.byKey(const Key('save_inline_cardio')),
        );
        final createError = find.byKey(const Key('inline_cardio_error'));
        expect(createError, findsOneWidget);
        expect(
          tester.getSemantics(createError).flagsCollection.isLiveRegion,
          isTrue,
        );
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'Prompt 7: typing reps and weight updates estimated duration and canonical preview without rebuilding the outer logging page',
    (tester) async {
      var outerBuildCount = 0;
      final sessions = _UnifiedWorkoutLogRepository();
      final sets = _UnifiedWorkoutSetRepository();
      final cardio = FakeCardioActivityRepository();
      final dashboard = HomeDashboardRepository(
        currentUserId: () => cardioTestOwner,
        workouts: sessions,
        cardio: cardio,
      );
      addTearDown(dashboard.dispose);

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: WorkoutLoggingPage(
                exercises: const LocalExerciseRepository(),
                sessions: sessions,
                sets: sets,
                history: sessions,
                cardio: cardio,
                dashboard: dashboard,
                sectionSwitcher: Builder(
                  builder: (_) {
                    outerBuildCount++;
                    return const SizedBox.shrink();
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Choose an exercise and switch to lb + Per hand.
      await _chooseManualExercise(tester);
      final unitField = find.byKey(const Key('manual_weight_unit'));
      await Scrollable.ensureVisible(tester.element(unitField));
      await tester.pumpAndSettle();
      await tester.tap(unitField);
      await tester.pumpAndSettle();
      await tester.tap(find.text('lb').last);
      await tester.pumpAndSettle();

      final basisField = find.byKey(const Key('manual_load_basis'));
      await Scrollable.ensureVisible(tester.element(basisField));
      await tester.pumpAndSettle();
      await tester.tap(basisField);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Per hand').last);
      await tester.pumpAndSettle();

      expect(
        tester
            .widget<Text>(
              find.byKey(const Key('manual_estimated_duration_value')),
            )
            .data,
        'Enter valid sets to estimate',
      );
      final buildsBeforeTyping = outerBuildCount;

      await tester.enterText(find.byKey(const Key('manual_set_reps_0')), '10');
      await tester.enterText(
        find.byKey(const Key('manual_set_weight_0')),
        '25',
      );
      await tester.pump();

      expect(
        tester
            .widget<Text>(
              find.byKey(const Key('manual_estimated_duration_value')),
            )
            .data,
        startsWith('~'),
      );
      expect(
        find.text('Canonical total external mass: 22.68 kg'),
        findsOneWidget,
      );
      expect(outerBuildCount, buildsBeforeTyping);
    },
  );

  group('canonical completed-exercise counting in Workout Logging', () {
    WorkoutSession makeSession({
      required String id,
      required String name,
      required DateTime startedAt,
      WorkoutSessionStatus status = WorkoutSessionStatus.completed,
      int? durationSeconds = 1800,
      bool isManualLog = false,
    }) {
      final isCompleted = status == WorkoutSessionStatus.completed;
      final effectiveDuration = isCompleted ? durationSeconds : null;
      return WorkoutSession(
        id: id,
        ownerId: cardioTestOwner,
        name: name,
        startedAt: startedAt,
        completedAt: isCompleted
            ? startedAt.add(Duration(seconds: durationSeconds ?? 600))
            : null,
        recordedDurationSeconds: effectiveDuration,
        durationSource: effectiveDuration == null
            ? WorkoutDurationSource.none
            : WorkoutDurationSource.userEntered,
        isManualLog: isManualLog,
        status: status,
      );
    }

    WorkoutSessionExercise makeExercise({
      required String id,
      required String sessionId,
      required String exerciseId,
      required int order,
      int plannedSets = 3,
    }) => WorkoutSessionExercise(
      id: id,
      sessionId: sessionId,
      exercise: WorkoutExerciseReference(
        exerciseId: exerciseId,
        isCustom: false,
      ),
      order: order,
      plannedSets: plannedSets,
    );

    WorkoutSet makeSet({
      required String id,
      required String sessionExerciseId,
      required int setNumber,
      required DateTime timestamp,
      int repetitions = 10,
      double? weightKg = 50,
      bool isCompleted = true,
    }) => WorkoutSet(
      id: id,
      ownerId: cardioTestOwner,
      sessionExerciseId: sessionExerciseId,
      setNumber: setNumber,
      repetitions: repetitions,
      weightKg: weightKg,
      loadType: weightKg == null
          ? WorkoutLoadType.bodyweight
          : WorkoutLoadType.mass,
      loadValue: weightKg,
      loadUnit: weightKg == null ? null : WorkoutLoadUnit.kg,
      loadBasis: weightKg == null ? null : WorkoutLoadBasis.total,
      isCompleted: isCompleted,
      createdAt: timestamp,
      updatedAt: timestamp,
    );

    testWidgets(
      '1 completed template session with 5 completed exercises shows 1 workout, 5 completed exercises, and 5 exercises on recent log',
      (tester) async {
        final semantics = tester.ensureSemantics();
        try {
          final now = DateTime.now();
          final today = DateTime(now.year, now.month, now.day, 9).toUtc();
          const sessionId = '123e4567-e89b-42d3-a456-426614175001';
          const exerciseIds = [
            '123e4567-e89b-42d3-a456-426614175011',
            '123e4567-e89b-42d3-a456-426614175012',
            '123e4567-e89b-42d3-a456-426614175013',
            '123e4567-e89b-42d3-a456-426614175014',
            '123e4567-e89b-42d3-a456-426614175015',
          ];
          const catalogIds = [
            'barbell_bench_press',
            'barbell_squat',
            'barbell_row',
            'overhead_press',
            'romanian_deadlift',
          ];

          final sessions = _UnifiedWorkoutLogRepository(
            initialSessions: [
              makeSession(
                id: sessionId,
                name: 'Full Body Template',
                startedAt: today,
              ),
            ],
            initialExercises: [
              for (var i = 0; i < 5; i++)
                makeExercise(
                  id: exerciseIds[i],
                  sessionId: sessionId,
                  exerciseId: catalogIds[i],
                  order: i + 1,
                ),
            ],
          );
          final sets = _UnifiedWorkoutSetRepository(
            initialSets: [
              for (var i = 0; i < 5; i++)
                makeSet(
                  id: '123e4567-e89b-42d3-a456-42661417502${i + 1}',
                  sessionExerciseId: exerciseIds[i],
                  setNumber: 1,
                  timestamp: today,
                  repetitions: 10,
                  weightKg: 40,
                ),
            ],
          );
          sessions.attachedSetRepository = sets;
          final cardio = FakeCardioActivityRepository();
          final dashboard = HomeDashboardRepository(
            currentUserId: () => cardioTestOwner,
            workouts: sessions,
            cardio: cardio,
          );
          addTearDown(dashboard.dispose);

          await _open(
            tester,
            sessions: sessions,
            sets: sets,
            cardio: cardio,
            dashboard: dashboard,
          );
          await _openManualStrengthLogger(tester);

          final workoutsCard = find.byKey(
            const Key('today_strength_workouts_card'),
          );
          final exercisesCard = find.byKey(
            const Key('today_completed_exercises_card'),
          );
          final cardioCard = find.byKey(
            const Key('today_cardio_activities_card'),
          );

          expect(
            find.descendant(of: workoutsCard, matching: find.text('1')),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: exercisesCard,
              matching: find.text('Completed exercises'),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(of: exercisesCard, matching: find.text('5')),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: exercisesCard,
              matching: find.text('Strength exercises today.'),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(of: cardioCard, matching: find.text('0')),
            findsOneWidget,
          );
          expect(
            tester.getSemantics(exercisesCard).label,
            'Completed exercises: 5. Strength exercises today.',
          );

          final recentCard = find.byKey(const Key('recent_workout_log_0'));
          await tester.scrollUntilVisible(
            recentCard,
            250,
            scrollable: _loggingScrollable(),
          );
          await tester.pumpAndSettle();

          expect(
            find.descendant(
              of: recentCard,
              matching: find.text('Full Body Template'),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(of: recentCard, matching: find.text('5 exercises')),
            findsOneWidget,
          );
          expect(
            find.descendant(of: recentCard, matching: find.text('5 sets')),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: recentCard,
              matching: find.text('2000 kg volume'),
            ),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        } finally {
          semantics.dispose();
        }
      },
    );

    testWidgets(
      '5 planned exercises with only 3 completed counts 3 completed exercises and excludes incomplete-only and unset exercises',
      (tester) async {
        final now = DateTime.now();
        final today = DateTime(now.year, now.month, now.day, 10).toUtc();
        const sessionId = '123e4567-e89b-42d3-a456-426614175101';
        const exerciseIds = [
          '123e4567-e89b-42d3-a456-426614175111',
          '123e4567-e89b-42d3-a456-426614175112',
          '123e4567-e89b-42d3-a456-426614175113',
          '123e4567-e89b-42d3-a456-426614175114',
          '123e4567-e89b-42d3-a456-426614175115',
        ];
        const catalogIds = [
          'barbell_bench_press',
          'barbell_squat',
          'barbell_row',
          'overhead_press',
          'romanian_deadlift',
        ];

        final sessions = _UnifiedWorkoutLogRepository(
          initialSessions: [
            makeSession(
              id: sessionId,
              name: 'Partial Template Session',
              startedAt: today,
            ),
          ],
          initialExercises: [
            for (var i = 0; i < 5; i++)
              makeExercise(
                id: exerciseIds[i],
                sessionId: sessionId,
                exerciseId: catalogIds[i],
                order: i + 1,
              ),
          ],
        );
        final sets = _UnifiedWorkoutSetRepository(
          initialSets: [
            // Exercises 0, 1, 2 each have a completed set.
            for (var i = 0; i < 3; i++)
              makeSet(
                id: '123e4567-e89b-42d3-a456-42661417512${i + 1}',
                sessionExerciseId: exerciseIds[i],
                setNumber: 1,
                timestamp: today,
                repetitions: 8,
                weightKg: 60,
                isCompleted: true,
              ),
            // Exercise 3 has only incomplete sets -> excluded.
            makeSet(
              id: '123e4567-e89b-42d3-a456-426614175124',
              sessionExerciseId: exerciseIds[3],
              setNumber: 1,
              timestamp: today,
              repetitions: 12,
              weightKg: 100,
              isCompleted: false,
            ),
            // Exercise 4 has no sets at all -> excluded.
          ],
        );
        sessions.attachedSetRepository = sets;
        final cardio = FakeCardioActivityRepository();
        final dashboard = HomeDashboardRepository(
          currentUserId: () => cardioTestOwner,
          workouts: sessions,
          cardio: cardio,
        );
        addTearDown(dashboard.dispose);

        await _open(
          tester,
          sessions: sessions,
          sets: sets,
          cardio: cardio,
          dashboard: dashboard,
        );
        await _openManualStrengthLogger(tester);

        expect(
          find.descendant(
            of: find.byKey(const Key('today_strength_workouts_card')),
            matching: find.text('1'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('today_completed_exercises_card')),
            matching: find.text('3'),
          ),
          findsOneWidget,
        );

        final recentCard = find.byKey(const Key('recent_workout_log_0'));
        await tester.scrollUntilVisible(
          recentCard,
          250,
          scrollable: _loggingScrollable(),
        );
        await tester.pumpAndSettle();

        expect(
          find.descendant(of: recentCard, matching: find.text('3 exercises')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: recentCard, matching: find.text('3 sets')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: recentCard,
            matching: find.text('24 reps (8/set)'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: recentCard, matching: find.text('60 kg total')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: recentCard,
            matching: find.text('1440 kg volume'),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '1 completed session with 0 completed exercises shows 1 workout, 0 completed exercises, and 0 exercises without 0 sets',
      (tester) async {
        final now = DateTime.now();
        final today = DateTime(now.year, now.month, now.day, 11).toUtc();
        const sessionId = '123e4567-e89b-42d3-a456-426614175201';
        const exerciseId = '123e4567-e89b-42d3-a456-426614175211';

        final sessions = _UnifiedWorkoutLogRepository(
          initialSessions: [
            makeSession(
              id: sessionId,
              name: 'Unchecked Sets Session',
              startedAt: today,
            ),
          ],
          initialExercises: [
            makeExercise(
              id: exerciseId,
              sessionId: sessionId,
              exerciseId: 'barbell_bench_press',
              order: 1,
            ),
          ],
        );
        final sets = _UnifiedWorkoutSetRepository(
          initialSets: [
            makeSet(
              id: '123e4567-e89b-42d3-a456-426614175221',
              sessionExerciseId: exerciseId,
              setNumber: 1,
              timestamp: today,
              repetitions: 10,
              weightKg: 80,
              isCompleted: false,
            ),
          ],
        );
        sessions.attachedSetRepository = sets;
        final cardio = FakeCardioActivityRepository();
        final dashboard = HomeDashboardRepository(
          currentUserId: () => cardioTestOwner,
          workouts: sessions,
          cardio: cardio,
        );
        addTearDown(dashboard.dispose);

        await _open(
          tester,
          sessions: sessions,
          sets: sets,
          cardio: cardio,
          dashboard: dashboard,
        );
        await _openManualStrengthLogger(tester);

        expect(find.byKey(const Key('today_activity_empty')), findsNothing);
        expect(
          find.descendant(
            of: find.byKey(const Key('today_strength_workouts_card')),
            matching: find.text('1'),
          ),
          findsOneWidget,
        );
        final exercisesCard = find.byKey(
          const Key('today_completed_exercises_card'),
        );
        expect(
          find.descendant(of: exercisesCard, matching: find.text('0')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: exercisesCard,
            matching: find.text('None completed today.'),
          ),
          findsOneWidget,
        );

        final recentCard = find.byKey(const Key('recent_workout_log_0'));
        await tester.scrollUntilVisible(
          recentCard,
          250,
          scrollable: _loggingScrollable(),
        );
        await tester.pumpAndSettle();

        expect(
          find.descendant(of: recentCard, matching: find.text('0 exercises')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: recentCard,
            matching: find.textContaining('0 sets'),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: recentCard,
            matching: find.textContaining('kg volume'),
          ),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'multiple completed sets and incomplete sets for 1 exercise count as 1 exercise and exclude incomplete sets from reps, load, and volume',
      (tester) async {
        final now = DateTime.now();
        final today = DateTime(now.year, now.month, now.day, 12).toUtc();
        const sessionId = '123e4567-e89b-42d3-a456-426614175301';
        const exerciseId = '123e4567-e89b-42d3-a456-426614175311';
        final completedSet1 = makeSet(
          id: '123e4567-e89b-42d3-a456-426614175321',
          sessionExerciseId: exerciseId,
          setNumber: 1,
          timestamp: today,
          repetitions: 10,
          weightKg: 50,
          isCompleted: true,
        );
        final completedSet2 = makeSet(
          id: '123e4567-e89b-42d3-a456-426614175322',
          sessionExerciseId: exerciseId,
          setNumber: 2,
          timestamp: today,
          repetitions: 10,
          weightKg: 50,
          isCompleted: true,
        );
        final incompleteSet = makeSet(
          id: '123e4567-e89b-42d3-a456-426614175323',
          sessionExerciseId: exerciseId,
          setNumber: 3,
          timestamp: today,
          repetitions: 20,
          weightKg: 200,
          isCompleted: false,
        );

        final sessions = _UnifiedWorkoutLogRepository(
          initialSessions: [
            makeSession(
              id: sessionId,
              name: 'Bench Press Focus',
              startedAt: today,
            ),
          ],
          initialExercises: [
            makeExercise(
              id: exerciseId,
              sessionId: sessionId,
              exerciseId: 'barbell_bench_press',
              order: 1,
            ),
          ],
        );
        final sets = _UnifiedWorkoutSetRepository(
          initialSets: [
            completedSet1,
            // Duplicate set row simulates duplicate join rows; must deduplicate.
            completedSet1,
            completedSet2,
            // Incomplete set with huge reps and load must be completely excluded.
            incompleteSet,
          ],
        );
        sessions.attachedSetRepository = sets;
        final cardio = FakeCardioActivityRepository();
        final dashboard = HomeDashboardRepository(
          currentUserId: () => cardioTestOwner,
          workouts: sessions,
          cardio: cardio,
        );
        addTearDown(dashboard.dispose);

        await _open(
          tester,
          sessions: sessions,
          sets: sets,
          cardio: cardio,
          dashboard: dashboard,
        );
        await _openManualStrengthLogger(tester);

        expect(
          find.descendant(
            of: find.byKey(const Key('today_completed_exercises_card')),
            matching: find.text('1'),
          ),
          findsOneWidget,
        );

        final recentCard = find.byKey(const Key('recent_workout_log_0'));
        await tester.scrollUntilVisible(
          recentCard,
          250,
          scrollable: _loggingScrollable(),
        );
        await tester.pumpAndSettle();

        expect(
          find.descendant(of: recentCard, matching: find.text('1 exercise')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: recentCard, matching: find.text('2 sets')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: recentCard,
            matching: find.text('20 reps (10/set)'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: recentCard, matching: find.text('50 kg total')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: recentCard,
            matching: find.text('1000 kg volume'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: recentCard, matching: find.textContaining('200')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'repeated instances of the same exercise identity with distinct session-exercise IDs count separately',
      (tester) async {
        final now = DateTime.now();
        final today = DateTime(now.year, now.month, now.day, 13).toUtc();
        const sessionId = '123e4567-e89b-42d3-a456-426614175401';
        const firstBenchId = '123e4567-e89b-42d3-a456-426614175411';
        const secondBenchId = '123e4567-e89b-42d3-a456-426614175412';

        final sessions = _UnifiedWorkoutLogRepository(
          initialSessions: [
            makeSession(
              id: sessionId,
              name: 'Double Bench Block',
              startedAt: today,
            ),
          ],
          initialExercises: [
            makeExercise(
              id: firstBenchId,
              sessionId: sessionId,
              exerciseId: 'barbell_bench_press',
              order: 1,
            ),
            makeExercise(
              id: secondBenchId,
              sessionId: sessionId,
              exerciseId: 'barbell_bench_press',
              order: 2,
            ),
          ],
        );
        final sets = _UnifiedWorkoutSetRepository(
          initialSets: [
            makeSet(
              id: '123e4567-e89b-42d3-a456-426614175421',
              sessionExerciseId: firstBenchId,
              setNumber: 1,
              timestamp: today,
              repetitions: 5,
              weightKg: 80,
            ),
            makeSet(
              id: '123e4567-e89b-42d3-a456-426614175422',
              sessionExerciseId: secondBenchId,
              setNumber: 1,
              timestamp: today,
              repetitions: 10,
              weightKg: 60,
            ),
          ],
        );
        sessions.attachedSetRepository = sets;
        final cardio = FakeCardioActivityRepository();
        final dashboard = HomeDashboardRepository(
          currentUserId: () => cardioTestOwner,
          workouts: sessions,
          cardio: cardio,
        );
        addTearDown(dashboard.dispose);

        await _open(
          tester,
          sessions: sessions,
          sets: sets,
          cardio: cardio,
          dashboard: dashboard,
        );
        await _openManualStrengthLogger(tester);

        expect(
          find.descendant(
            of: find.byKey(const Key('today_strength_workouts_card')),
            matching: find.text('1'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('today_completed_exercises_card')),
            matching: find.text('2'),
          ),
          findsOneWidget,
        );

        final recentCard = find.byKey(const Key('recent_workout_log_0'));
        await tester.scrollUntilVisible(
          recentCard,
          250,
          scrollable: _loggingScrollable(),
        );
        await tester.pumpAndSettle();

        expect(
          find.descendant(of: recentCard, matching: find.text('2 exercises')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: recentCard, matching: find.text('2 sets')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: recentCard,
            matching: find.text('1000 kg volume'),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'unfinished and abandoned sessions with completed sets are excluded while cardio stays independent',
      (tester) async {
        final now = DateTime.now();
        final today = DateTime(now.year, now.month, now.day, 14).toUtc();
        const completedId = '123e4567-e89b-42d3-a456-426614175501';
        const inProgressId = '123e4567-e89b-42d3-a456-426614175502';
        const abandonedId = '123e4567-e89b-42d3-a456-426614175503';
        const completedExId = '123e4567-e89b-42d3-a456-426614175511';
        const inProgressExId = '123e4567-e89b-42d3-a456-426614175512';
        const abandonedExId = '123e4567-e89b-42d3-a456-426614175513';

        final sessions = _UnifiedWorkoutLogRepository(
          initialSessions: [
            makeSession(
              id: completedId,
              name: 'Completed Upper',
              startedAt: today,
              status: WorkoutSessionStatus.completed,
            ),
            makeSession(
              id: inProgressId,
              name: 'Active In-Progress',
              startedAt: today.add(const Duration(minutes: 10)),
              status: WorkoutSessionStatus.unfinished,
            ),
            makeSession(
              id: abandonedId,
              name: 'Abandoned Leg Day',
              startedAt: today.add(const Duration(minutes: 20)),
              status: WorkoutSessionStatus.abandoned,
            ),
          ],
          initialExercises: [
            makeExercise(
              id: completedExId,
              sessionId: completedId,
              exerciseId: 'barbell_bench_press',
              order: 1,
            ),
            makeExercise(
              id: inProgressExId,
              sessionId: inProgressId,
              exerciseId: 'barbell_squat',
              order: 1,
            ),
            makeExercise(
              id: abandonedExId,
              sessionId: abandonedId,
              exerciseId: 'barbell_row',
              order: 1,
            ),
          ],
        );
        final sets = _UnifiedWorkoutSetRepository(
          initialSets: [
            makeSet(
              id: '123e4567-e89b-42d3-a456-426614175521',
              sessionExerciseId: completedExId,
              setNumber: 1,
              timestamp: today,
              repetitions: 8,
              weightKg: 70,
            ),
            makeSet(
              id: '123e4567-e89b-42d3-a456-426614175522',
              sessionExerciseId: inProgressExId,
              setNumber: 1,
              timestamp: today,
              repetitions: 10,
              weightKg: 100,
            ),
            makeSet(
              id: '123e4567-e89b-42d3-a456-426614175523',
              sessionExerciseId: abandonedExId,
              setNumber: 1,
              timestamp: today,
              repetitions: 10,
              weightKg: 90,
            ),
          ],
        );
        sessions.attachedSetRepository = sets;
        final cardio = FakeCardioActivityRepository(
          initial: [
            CardioActivity(
              id: '123e4567-e89b-42d3-a456-426614175531',
              ownerUserId: cardioTestOwner,
              activityType: CardioActivityType.running,
              activityAt: today.add(const Duration(minutes: 30)),
              durationSeconds: 1500,
              distanceKm: 4.5,
              caloriesBurnedKcal: 310,
              title: 'Tempo Run',
              createdAt: today,
              updatedAt: today,
            ),
          ],
        );
        final dashboard = HomeDashboardRepository(
          currentUserId: () => cardioTestOwner,
          workouts: sessions,
          cardio: cardio,
        );
        addTearDown(dashboard.dispose);

        await _open(
          tester,
          sessions: sessions,
          sets: sets,
          cardio: cardio,
          dashboard: dashboard,
        );
        await _openManualStrengthLogger(tester);

        expect(
          find.descendant(
            of: find.byKey(const Key('today_strength_workouts_card')),
            matching: find.text('1'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('today_completed_exercises_card')),
            matching: find.text('1'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('today_cardio_activities_card')),
            matching: find.text('1'),
          ),
          findsOneWidget,
        );

        final recent0 = find.byKey(const Key('recent_workout_log_0'));
        final recent1 = find.byKey(const Key('recent_workout_log_1'));
        await tester.scrollUntilVisible(
          recent1,
          250,
          scrollable: _loggingScrollable(),
        );
        await tester.pumpAndSettle();

        // Cardio stays independent and keeps its existing log card presentation.
        expect(
          find.descendant(of: recent0, matching: find.text('Tempo Run')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: recent0, matching: find.text('4.5 km')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: recent0,
            matching: find.textContaining('exercise'),
          ),
          findsNothing,
        );

        // Only the completed strength session appears in recent logs.
        expect(
          find.descendant(of: recent1, matching: find.text('Completed Upper')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: recent1, matching: find.text('1 exercise')),
          findsOneWidget,
        );
        expect(find.text('Active In-Progress'), findsNothing);
        expect(find.text('Abandoned Leg Day'), findsNothing);
        expect(find.byKey(const Key('recent_workout_log_2')), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'recent workout logs display accurate per-session completed-exercise counts across multiple sessions via non-batch fallback',
      (tester) async {
        final now = DateTime.now();
        final t1 = DateTime(now.year, now.month, now.day, 8).toUtc();
        final t2 = DateTime(now.year, now.month, now.day, 9).toUtc();
        final t3 = DateTime(now.year, now.month, now.day, 10).toUtc();
        const sessionA = '123e4567-e89b-42d3-a456-426614175601';
        const sessionB = '123e4567-e89b-42d3-a456-426614175602';
        const sessionC = '123e4567-e89b-42d3-a456-426614175603';

        final sessions = _UnifiedWorkoutLogRepository(
          initialSessions: [
            makeSession(id: sessionA, name: 'Zero Exercise Log', startedAt: t1),
            makeSession(
              id: sessionB,
              name: 'Single Exercise Log',
              startedAt: t2,
            ),
            makeSession(
              id: sessionC,
              name: 'Three Exercise Log',
              startedAt: t3,
            ),
          ],
          initialExercises: [
            makeExercise(
              id: '123e4567-e89b-42d3-a456-426614175611',
              sessionId: sessionB,
              exerciseId: 'barbell_bench_press',
              order: 1,
            ),
            makeExercise(
              id: '123e4567-e89b-42d3-a456-426614175612',
              sessionId: sessionC,
              exerciseId: 'barbell_squat',
              order: 1,
            ),
            makeExercise(
              id: '123e4567-e89b-42d3-a456-426614175613',
              sessionId: sessionC,
              exerciseId: 'barbell_row',
              order: 2,
            ),
            makeExercise(
              id: '123e4567-e89b-42d3-a456-426614175614',
              sessionId: sessionC,
              exerciseId: 'overhead_press',
              order: 3,
            ),
          ],
        );
        final nonBatchSets = _NonBatchWorkoutSetRepository(
          initialSets: [
            makeSet(
              id: '123e4567-e89b-42d3-a456-426614175621',
              sessionExerciseId: '123e4567-e89b-42d3-a456-426614175611',
              setNumber: 1,
              timestamp: t2,
            ),
            makeSet(
              id: '123e4567-e89b-42d3-a456-426614175622',
              sessionExerciseId: '123e4567-e89b-42d3-a456-426614175612',
              setNumber: 1,
              timestamp: t3,
            ),
            makeSet(
              id: '123e4567-e89b-42d3-a456-426614175623',
              sessionExerciseId: '123e4567-e89b-42d3-a456-426614175613',
              setNumber: 1,
              timestamp: t3,
            ),
            makeSet(
              id: '123e4567-e89b-42d3-a456-426614175624',
              sessionExerciseId: '123e4567-e89b-42d3-a456-426614175614',
              setNumber: 1,
              timestamp: t3,
            ),
          ],
        );
        sessions.additionalAnalyticsSets = nonBatchSets.sets;
        final cardio = FakeCardioActivityRepository();
        final dashboard = HomeDashboardRepository(
          currentUserId: () => cardioTestOwner,
          workouts: sessions,
          cardio: cardio,
        );
        addTearDown(dashboard.dispose);

        await _open(
          tester,
          sessions: sessions,
          sets: nonBatchSets,
          cardio: cardio,
          dashboard: dashboard,
        );
        await _openManualStrengthLogger(tester);

        expect(
          find.descendant(
            of: find.byKey(const Key('today_strength_workouts_card')),
            matching: find.text('3'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('today_completed_exercises_card')),
            matching: find.text('4'),
          ),
          findsOneWidget,
        );

        final log0 = find.byKey(const Key('recent_workout_log_0'));
        final log1 = find.byKey(const Key('recent_workout_log_1'));
        final log2 = find.byKey(const Key('recent_workout_log_2'));
        await tester.scrollUntilVisible(
          log2,
          250,
          scrollable: _loggingScrollable(),
        );
        await tester.pumpAndSettle();

        expect(
          find.descendant(of: log0, matching: find.text('Three Exercise Log')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: log0, matching: find.text('3 exercises')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: log1, matching: find.text('Single Exercise Log')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: log1, matching: find.text('1 exercise')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: log2, matching: find.text('Zero Exercise Log')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: log2, matching: find.text('0 exercises')),
          findsOneWidget,
        );
        expect(nonBatchSets.listSetsCalls, 4);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'analytics failure surfaces partial error and unavailable completed exercises without fabricating 0, recovers on retry, and fits narrow 2x layout',
      (tester) async {
        tester.view.physicalSize = const Size(320, 720);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final now = DateTime.now();
        final today = DateTime(now.year, now.month, now.day, 15).toUtc();
        const sessionId = '123e4567-e89b-42d3-a456-426614175701';
        const exerciseId = '123e4567-e89b-42d3-a456-426614175711';

        final sessions = _UnifiedWorkoutLogRepository(
          initialSessions: [
            makeSession(
              id: sessionId,
              name: 'Retryable Session',
              startedAt: today,
            ),
          ],
          initialExercises: [
            makeExercise(
              id: exerciseId,
              sessionId: sessionId,
              exerciseId: 'barbell_squat',
              order: 1,
            ),
          ],
        )..analyticsFailure = WorkoutFailureKind.unavailable;
        final sets = _UnifiedWorkoutSetRepository(
          initialSets: [
            makeSet(
              id: '123e4567-e89b-42d3-a456-426614175721',
              sessionExerciseId: exerciseId,
              setNumber: 1,
              timestamp: today,
            ),
          ],
        );
        sessions.attachedSetRepository = sets;
        final cardio = FakeCardioActivityRepository();
        final dashboard = HomeDashboardRepository(
          currentUserId: () => cardioTestOwner,
          workouts: sessions,
          cardio: cardio,
        );
        addTearDown(dashboard.dispose);

        await _open(
          tester,
          sessions: sessions,
          sets: sets,
          cardio: cardio,
          dashboard: dashboard,
          textScale: 2,
        );
        await _openManualStrengthLogger(tester);

        expect(find.byKey(const Key('today_activity_empty')), findsNothing);
        expect(
          find.byKey(const Key('today_activity_partial_error')),
          findsOneWidget,
        );
        final exercisesCard = find.byKey(
          const Key('today_completed_exercises_card'),
        );
        expect(
          find.descendant(
            of: exercisesCard,
            matching: find.text('Unavailable'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: exercisesCard,
            matching: find.text('Exercise records unavailable.'),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);

        // Retry recovers the canonical completed-exercise count.
        sessions.analyticsFailure = null;
        await _scrollLoggingAndTap(
          tester,
          find.descendant(
            of: find.byKey(const Key('today_activity_partial_error')),
            matching: find.text('Retry'),
          ),
        );

        expect(
          find.byKey(const Key('today_activity_partial_error')),
          findsNothing,
        );
        expect(
          find.descendant(of: exercisesCard, matching: find.text('1')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'partial analytics with 0 exercises is not misclassified as an empty day',
      (tester) async {
        final sessions = _UnifiedWorkoutLogRepository()
          ..analyticsPartial = true;
        final cardio = FakeCardioActivityRepository();
        final dashboard = HomeDashboardRepository(
          currentUserId: () => cardioTestOwner,
          workouts: sessions,
          cardio: cardio,
        );
        addTearDown(dashboard.dispose);

        await _open(
          tester,
          sessions: sessions,
          cardio: cardio,
          dashboard: dashboard,
        );
        await _openManualStrengthLogger(tester);

        expect(find.byKey(const Key('today_activity_empty')), findsNothing);
        expect(
          find.byKey(const Key('today_completed_exercises_card')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Exercise Library supports combined source, type, difficulty, equipment, and canonical muscle filters with removable chips and full reset',
      (tester) async {
        final customExercise = Exercise(
          id: '223e4567-e89b-42d3-a456-426614174404',
          name: 'Custom Landmine Press',
          categoryId: 'shoulders',
          description: 'Single-arm landmine shoulder press.',
          instructions: const ['Brace core.', 'Press up smoothly.'],
          primaryMuscles: const ['Front Deltoids'],
          secondaryMuscles: const ['Triceps', 'Core'],
          equipment: const [Equipment.barbell],
          difficulty: ExerciseDifficulty.advanced,
          type: ExerciseType.strength,
          source: ExerciseSource.custom,
          ownerUserId: _LibraryGateway._owner,
        );
        final repo = _ControlledExerciseRepository(
          nextCustomResult: ExerciseRepositorySuccess([customExercise]),
        );

        await _open(tester, repository: repo);

        // Open collapsible Filters panel.
        await _scrollLibraryAndTap(
          tester,
          find.byKey(const Key('exercise_library_more_filters')),
        );
        expect(
          find.byKey(const Key('exercise_library_advanced_filters')),
          findsOneWidget,
        );

        // Filter by Source = Custom.
        await _scrollLibraryAndTap(
          tester,
          find.byKey(const Key('exercise_filter_source_custom')),
        );
        await _scrollLibraryUntilVisible(
          tester,
          find.byKey(const Key('exercise_library_result_count')),
        );
        expect(
          tester
              .widget<Text>(find.byKey(const Key('exercise_library_result_count')))
              .data,
          '1 exercise',
        );
        await _scrollLibraryUntilVisible(
          tester,
          find.byKey(const Key('exercise_library_active_source')),
        );
        expect(
          find.byKey(const Key('exercise_library_active_source')),
          findsOneWidget,
        );
        await _scrollLibraryUntilVisible(
          tester,
          find.text('Custom Landmine Press'),
        );
        expect(find.text('Custom Landmine Press'), findsOneWidget);

        // Combine with secondary canonical MuscleGroup = Triceps -> still matches!
        await _scrollLibraryAndTap(
          tester,
          find.byKey(const Key('exercise_filter_muscle_triceps')),
        );
        await _scrollLibraryUntilVisible(
          tester,
          find.byKey(const Key('exercise_library_active_muscle')),
        );
        expect(
          find.byKey(const Key('exercise_library_active_muscle')),
          findsOneWidget,
        );
        await _scrollLibraryUntilVisible(
          tester,
          find.text('Custom Landmine Press'),
        );
        expect(find.text('Custom Landmine Press'), findsOneWidget);

        // Combine with Equipment = Dumbbell -> empty state with Show all exercises.
        await _scrollLibraryAndTap(
          tester,
          find.byKey(const Key('exercise_filter_equipment_dumbbell')),
        );
        await _scrollLibraryUntilVisible(
          tester,
          find.byKey(const Key('exercise_library_empty_state')),
        );
        expect(
          find.byKey(const Key('exercise_library_empty_state')),
          findsOneWidget,
        );
        expect(find.text('Show all exercises'), findsOneWidget);

        // Remove individual Equipment chip -> Custom Landmine Press reappears.
        final equipmentChip = find.byKey(
          const Key('exercise_library_active_equipment'),
        );
        await _scrollLibraryUntilVisible(tester, equipmentChip);
        final deleteEquipment = find.descendant(
          of: equipmentChip,
          matching: find.byTooltip('Remove equipment filter'),
        );
        await _scrollLibraryAndTap(tester, deleteEquipment);
        await _scrollLibraryUntilVisible(
          tester,
          find.byKey(const Key('exercise_library_active_source')),
        );
        expect(
          find.byKey(const Key('exercise_library_active_equipment')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('exercise_library_active_source')),
          findsOneWidget,
        );
        await _scrollLibraryUntilVisible(
          tester,
          find.text('Custom Landmine Press'),
        );
        expect(find.text('Custom Landmine Press'), findsOneWidget);

        // Reset all filters restores full catalog + custom exercise (57 total).
        await _scrollLibraryAndTap(
          tester,
          find.byKey(const Key('exercise_library_reset_all_filters')),
        );
        await _scrollLibraryUntilVisible(
          tester,
          find.byKey(const Key('exercise_library_result_count')),
        );
        expect(
          tester
              .widget<Text>(find.byKey(const Key('exercise_library_result_count')))
              .data,
          '57 exercises',
        );
        expect(
          find.byKey(const Key('exercise_library_active_filters_bar')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'Exercise Library filters by type, difficulty, and search simultaneously and renders cleanly at 320px 2.0x text scale',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await _open(tester, textScale: 2.0);
        await _scrollLibraryAndTap(
          tester,
          find.byKey(const Key('exercise_library_more_filters')),
        );

        await _scrollLibraryAndTap(
          tester,
          find.byKey(const Key('exercise_filter_type_bodyweight')),
        );

        await _scrollLibraryAndTap(
          tester,
          find.byKey(const Key('exercise_filter_difficulty_beginner')),
        );

        await _scrollLibraryUntilVisible(
          tester,
          find.byKey(const Key('exercise_library_active_type')),
        );
        expect(
          find.byKey(const Key('exercise_library_active_type')),
          findsOneWidget,
        );
        await _scrollLibraryUntilVisible(
          tester,
          find.byKey(const Key('exercise_library_active_difficulty')),
        );
        expect(
          find.byKey(const Key('exercise_library_active_difficulty')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}

void _expectSwitcherSegmentSemantics(
  WidgetTester tester,
  Finder switcher,
  String label, {
  required bool expectedSelected,
}) {
  final labelFinder = find.descendant(of: switcher, matching: find.text(label));
  expect(labelFinder, findsOneWidget);

  final semanticsWidget = tester.widget<Semantics>(
    find.descendant(
      of: switcher,
      matching: find.ancestor(
        of: labelFinder,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Semantics &&
              widget.properties.inMutuallyExclusiveGroup == true,
        ),
      ),
    ),
  );
  expect(semanticsWidget.container, isTrue);
  expect(semanticsWidget.properties.button, isTrue);
  expect(semanticsWidget.properties.selected, expectedSelected);
  expect(semanticsWidget.properties.inMutuallyExclusiveGroup, isTrue);

  final semanticsData = tester.getSemantics(labelFinder).getSemanticsData();
  expect(semanticsData.label, label);
  expect(semanticsData.flagsCollection.isButton, isTrue);
  expect(semanticsData.flagsCollection.isInMutuallyExclusiveGroup, isTrue);
  expect(semanticsData.hasAction(SemanticsAction.tap), isTrue);
}

Widget _reducedMotionApp(Widget app) => FitTrackMotionScope(
  config: const FitTrackMotionConfig(reducedMotion: true),
  child: app,
);

Future<void> _open(
  WidgetTester tester, {
  Future<bool?> Function(Exercise)? onExerciseSelected,
  ExerciseRepository? repository,
  WorkoutSessionRepository? sessions,
  WorkoutSetRepository? sets,
  CardioActivityRepository? cardio,
  HomeDashboardRepository? dashboard,
  ThemeMode themeMode = ThemeMode.light,
  double textScale = 1,
}) async {
  await tester.pumpWidget(
    CardioRepositoryScope(
      repository: cardio,
      child: ExerciseRepositoryScope(
        repository: repository ?? const LocalExerciseRepository(),
        child: WorkoutRepositoryScope(
          repositories: sessions == null
              ? null
              : WorkoutRepositories(
                  templates: _UnusedTemplateRepository(),
                  sessions: sessions,
                  sets: sets,
                ),
          child: HomeDashboardRepositoryScope(
            repository: dashboard,
            child: _reducedMotionApp(
              MaterialApp(
                theme: AppTheme.light,
                darkTheme: AppTheme.dark,
                themeMode: themeMode,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: TextScaler.linear(textScale)),
                  child: child!,
                ),
                home: Scaffold(
                  body: WorkoutsPage(onExerciseSelected: onExerciseSelected),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _openManualStrengthLogger(WidgetTester tester) async {
  await tester.tap(
    find.descendant(
      of: find.byKey(const Key('workout_section_switcher')),
      matching: find.text('Log Workout'),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _loggingScrollable() {
  const scrollKey = Key('workout_logging_scroll');
  return find.descendant(
    of: find.byKey(scrollKey),
    matching: find.byElementPredicate((element) {
      final widget = element.widget;
      if (widget is! Scrollable || widget.axisDirection != AxisDirection.down) {
        return false;
      }
      var isNested = false;
      element.visitAncestorElements((ancestor) {
        if (ancestor.widget.key == scrollKey) {
          return false;
        }
        if (ancestor.widget is Scrollable || ancestor.widget is EditableText) {
          isNested = true;
          return false;
        }
        return true;
      });
      return !isNested;
    }),
  );
}

Finder _libraryScrollable() => find
    .descendant(
      of: find.byKey(const Key('exercise_library_scroll')),
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is Scrollable && widget.axisDirection == AxisDirection.down,
      ),
    )
    .first;

Future<void> _scrollLibraryUntilVisible(
  WidgetTester tester,
  Finder target,
) async {
  await tester.pumpAndSettle();
  final scrollable = _libraryScrollable();
  expect(scrollable, findsOneWidget);
  if (target.evaluate().isEmpty) {
    final position = tester.state<ScrollableState>(scrollable).position;
    position.jumpTo(position.minScrollExtent);
    await tester.pumpAndSettle();
    if (target.evaluate().isEmpty) {
      await tester.scrollUntilVisible(target, 200, scrollable: scrollable);
      await tester.pumpAndSettle();
    }
  }
  expect(target, findsOneWidget);
  await Scrollable.ensureVisible(tester.element(target), alignment: 0.5);
  await tester.pumpAndSettle();
}

Future<void> _scrollLibraryAndTap(WidgetTester tester, Finder target) async {
  await _scrollLibraryUntilVisible(tester, target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _scrollLoggingAndTap(WidgetTester tester, Finder target) async {
  await tester.pumpAndSettle();
  final scrollable = _loggingScrollable();
  expect(scrollable, findsOneWidget);
  if (target.evaluate().isEmpty) {
    await tester.scrollUntilVisible(target, 200, scrollable: scrollable);
    await tester.pumpAndSettle();
  }
  expect(target, findsOneWidget);
  await Scrollable.ensureVisible(tester.element(target), alignment: 0.5);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _switchLogMode(WidgetTester tester, String label) async {
  final target = find.descendant(
    of: find.byKey(const Key('workout_log_mode_toggle')),
    matching: find.text(label),
  );
  await _scrollLoggingAndTap(tester, target);
}

Future<void> _selectUnifiedCardioActivity(
  WidgetTester tester,
  String label,
) async {
  final activityField = find.byKey(const Key('inline_cardio_activity_type'));
  await _scrollLoggingAndTap(tester, activityField);
  final menuScrollable = find.descendant(
    of: find.byType(ListView),
    matching: find.byWidgetPredicate(
      (widget) =>
          widget is Scrollable && widget.axisDirection == AxisDirection.down,
    ),
  );
  expect(menuScrollable, findsOneWidget);
  final option = find.descendant(
    of: find.byType(ListView),
    matching: find.text(label),
  );
  if (option.evaluate().isEmpty) {
    await tester.drag(menuScrollable, const Offset(0, 2000));
    await tester.pumpAndSettle();
  }
  if (option.evaluate().isEmpty) {
    await tester.scrollUntilVisible(option, 200, scrollable: menuScrollable);
    await tester.pumpAndSettle();
  }
  expect(option, findsOneWidget);
  await Scrollable.ensureVisible(tester.element(option), alignment: 0.5);
  await tester.pumpAndSettle();
  await tester.tap(option);
  await tester.pumpAndSettle();
}

Future<void> _chooseManualExercise(WidgetTester tester) async {
  final bodyPart = find.byKey(const Key('manual_body_part'));
  await tester.ensureVisible(bodyPart);
  await tester.pumpAndSettle();
  await tester.tap(bodyPart);
  await tester.pumpAndSettle();
  await tester.tap(find.text('Chest').last);
  await tester.pumpAndSettle();
  final exerciseField = find.byKey(const Key('manual_exercise'));
  await tester.ensureVisible(exerciseField);
  await tester.pumpAndSettle();
  await tester.tap(exerciseField);
  await tester.pumpAndSettle();
  await tester.tap(find.text('Barbell Bench Press').last);
  await tester.pumpAndSettle();
}

Future<void> _enterManualSets(WidgetTester tester) async {
  for (var index = 0; index < 3; index++) {
    if (index > 0) {
      final addSet = find.byKey(const Key('manual_add_set'));
      await tester.ensureVisible(addSet);
      await tester.pumpAndSettle();
      await tester.tap(addSet);
      await tester.pumpAndSettle();
    }
    final repetitions = find.byKey(Key('manual_set_reps_$index'));
    await tester.ensureVisible(repetitions);
    await tester.pumpAndSettle();
    await tester.enterText(repetitions, '${8 + index}');
    final weight = find.byKey(Key('manual_set_weight_$index'));
    await tester.ensureVisible(weight);
    await tester.pumpAndSettle();
    await tester.enterText(weight, '42.5');
  }
}

class _ManualSessionRepository implements WorkoutSessionRepository {
  int saveCalls = 0;
  WorkoutManualExerciseDraft? savedDraft;
  Completer<void>? saveGate;
  WorkoutFailureKind? saveFailure;

  @override
  Future<WorkoutResult<WorkoutSession>> logManualExercise(
    WorkoutManualExerciseDraft draft,
  ) async {
    saveCalls++;
    savedDraft = draft;
    await saveGate?.future;
    if (saveFailure case final failure?) {
      return WorkoutFailure(failure);
    }
    final now = DateTime.now().toUtc();
    return WorkoutSuccess(
      WorkoutSession(
        id: '123e4567-e89b-42d3-a456-426614174203',
        ownerId: cardioTestOwner,
        name: draft.exerciseName,
        startedAt: now,
        completedAt: now,
        recordedDurationSeconds: draft.recordedDurationSeconds,
        durationSource: draft.durationSource,
        isManualLog: true,
        status: WorkoutSessionStatus.completed,
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _UnusedTemplateRepository implements WorkoutTemplateRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _CountingTemplateRepository implements WorkoutTemplateRepository {
  _CountingTemplateRepository(this.values);

  final List<WorkoutTemplate> values;
  int listCalls = 0;

  @override
  Future<WorkoutResult<List<WorkoutTemplate>>> listTemplates() async {
    listCalls++;
    return WorkoutSuccess(List<WorkoutTemplate>.of(values));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _HistorySummaryRepository
    implements WorkoutHistoryRepository, WorkoutAnalyticsRepository {
  _HistorySummaryRepository(this.sessions);
  final List<WorkoutSession> sessions;

  @override
  Future<WorkoutResult<List<WorkoutSession>>> history({
    WorkoutSessionStatus? status,
    DateTime? from,
    DateTime? through,
    WorkoutSession? before,
    int limit = 20,
  }) async {
    final filtered =
        sessions.where((session) {
          if (status != null && session.status != status) return false;
          if (from != null && session.startedAt.isBefore(from)) return false;
          if (through != null && session.startedAt.isAfter(through)) {
            return false;
          }
          if (before != null) {
            final dateOrder = session.startedAt.compareTo(before.startedAt);
            if (dateOrder > 0) return false;
            if (dateOrder == 0 && session.id.compareTo(before.id) >= 0) {
              return false;
            }
          }
          return true;
        }).toList()..sort((a, b) {
          final dateOrder = b.startedAt.compareTo(a.startedAt);
          return dateOrder == 0 ? b.id.compareTo(a.id) : dateOrder;
        });
    return WorkoutSuccess(filtered.take(limit).toList());
  }

  @override
  Future<WorkoutResult<WorkoutAnalyticsData>> analytics({
    DateTime? from,
    DateTime? through,
  }) async {
    final records = <WorkoutAnalyticsRecord>[
      for (final session in sessions)
        if ((from == null || !session.startedAt.isBefore(from.toUtc())) &&
            (through == null || session.startedAt.isBefore(through.toUtc())))
          WorkoutAnalyticsRecord(session: session),
    ];
    return WorkoutSuccess(WorkoutAnalyticsData(records: records));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _GatedHistorySummaryRepository implements WorkoutHistoryRepository {
  _GatedHistorySummaryRepository({required this.gate});
  final Completer<void> gate;
  int calls = 0;

  @override
  Future<WorkoutResult<List<WorkoutSession>>> history({
    WorkoutSessionStatus? status,
    DateTime? from,
    DateTime? through,
    WorkoutSession? before,
    int limit = 20,
  }) async {
    calls++;
    await gate.future;
    return const WorkoutSuccess([]);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FailingHistorySummaryRepository implements WorkoutHistoryRepository {
  @override
  Future<WorkoutResult<List<WorkoutSession>>> history({
    WorkoutSessionStatus? status,
    DateTime? from,
    DateTime? through,
    WorkoutSession? before,
    int limit = 20,
  }) async => const WorkoutFailure(WorkoutFailureKind.unavailable);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _LibraryGateway implements CustomExerciseGateway {
  static const _owner = '123e4567-e89b-42d3-a456-426614174000';

  @override
  String? get authenticatedUserId => _owner;

  bool failReads = false;
  int selectCalls = 0;

  @override
  Future<List<ExerciseDataRow>> selectOwned(String userId) async {
    selectCalls++;
    if (failReads) throw Exception('network unavailable');
    return [
      {
        'id': '223e4567-e89b-42d3-a456-426614174001',
        'user_id': userId,
        'name': 'Kneeling Cable Curl',
        'category_id': 'biceps',
        'description': 'Harbor pulley variation for controlled curls.',
        'instructions': ['Set up at a harbor pulley.', 'Curl slowly.'],
        'primary_muscles': ['Biceps'],
        'secondary_muscles': ['Forearms'],
        'equipment': ['cable_machine'],
        'difficulty': 'beginner',
        'exercise_type': 'strength',
        'created_at': '2026-12-08T00:00:00.000Z',
        'updated_at': '2026-12-08T00:00:00.000Z',
      },
    ];
  }

  @override
  Future<ExerciseDataRow> insertOwned(
    String userId,
    ExerciseDataRow row,
  ) async => row;

  @override
  Future<ExerciseDataRow?> updateOwned(
    String userId,
    String exerciseId,
    ExerciseDataRow row,
  ) async => null;

  @override
  Future<bool> deleteOwned(String userId, String exerciseId) async => false;
}

Exercise _testCustomExercise({required String id, required String name}) =>
    Exercise(
      id: id,
      name: name,
      categoryId: 'biceps',
      description: 'Custom movement for library testing.',
      instructions: const ['Set up carefully.', 'Move with control.'],
      primaryMuscles: const ['Biceps'],
      difficulty: ExerciseDifficulty.beginner,
      type: ExerciseType.strength,
      source: ExerciseSource.custom,
      ownerUserId: _LibraryGateway._owner,
    );

class _ControlledExerciseRepository implements ExerciseRepository {
  _ControlledExerciseRepository({
    this.builtInCategories,
    this.builtInExercises,
    this.throwOnCatalog = false,
    this.nextCustomResult = const ExerciseRepositorySuccess([]),
    List<Future<ExerciseRepositoryResult<List<Exercise>>>>? customQueue,
  }) : _customQueue = customQueue ?? [];

  final List<ExerciseCategory>? builtInCategories;
  final List<Exercise>? builtInExercises;
  final bool throwOnCatalog;
  final List<Future<ExerciseRepositoryResult<List<Exercise>>>> _customQueue;
  ExerciseRepositoryResult<List<Exercise>> nextCustomResult;
  Exercise? createdExercise;
  int customCalls = 0;

  @override
  bool get canManageCustomExercises => true;

  @override
  bool canManageExercise(Exercise exercise) =>
      exercise.source == ExerciseSource.custom &&
      exercise.ownerUserId == _LibraryGateway._owner;

  @override
  List<ExerciseCategory> get categories {
    if (throwOnCatalog) throw StateError('catalog unavailable');
    return builtInCategories ?? const LocalExerciseRepository().categories;
  }

  @override
  List<Exercise> getAllBuiltInExercises() {
    if (throwOnCatalog) throw StateError('catalog unavailable');
    return builtInExercises ??
        const LocalExerciseRepository().getAllBuiltInExercises();
  }

  @override
  List<Exercise> getBuiltInExercisesByCategory(String categoryId) =>
      getAllBuiltInExercises()
          .where((exercise) => exercise.categoryId == categoryId)
          .toList();

  @override
  Exercise? getBuiltInExerciseById(String exerciseId) {
    for (final exercise in getAllBuiltInExercises()) {
      if (exercise.id == exerciseId) return exercise;
    }
    return null;
  }

  @override
  Future<ExerciseRepositoryResult<Exercise?>> getExerciseById(
    String exerciseId,
  ) async => ExerciseRepositorySuccess(getBuiltInExerciseById(exerciseId));

  @override
  Future<ExerciseRepositoryResult<List<Exercise>>> getCustomExercises() {
    customCalls++;
    if (_customQueue.isNotEmpty) {
      return _customQueue.removeAt(0);
    }
    return Future.value(nextCustomResult);
  }

  @override
  Future<ExerciseRepositoryResult<Exercise>> createCustomExercise(
    ExerciseDraft draft,
  ) async => ExerciseRepositorySuccess(
    createdExercise ??
        _testCustomExercise(
          id: '223e4567-e89b-42d3-a456-426614174099',
          name: draft.name,
        ),
  );

  @override
  Future<ExerciseRepositoryResult<Exercise>> updateCustomExercise(
    Exercise exercise,
  ) async => ExerciseRepositorySuccess(exercise);

  @override
  Future<ExerciseRepositoryResult<void>> deleteCustomExercise(
    String id,
  ) async => const ExerciseRepositorySuccess(null);
}

ExerciseDataRow _customExerciseRow({
  required String id,
  required String name,
  required String categoryId,
  required String type,
  String ownerId = cardioTestOwner,
}) => {
  'id': id,
  'user_id': ownerId,
  'name': name,
  'category_id': categoryId,
  'description': 'Custom test exercise.',
  'instructions': ['Set up with steady posture.', 'Perform with control.'],
  'primary_muscles': [type == 'cardio' ? 'Cardiovascular' : 'Primary'],
  'secondary_muscles': const <String>[],
  'equipment': [type == 'cardio' ? 'stationary_bike' : 'barbell'],
  'difficulty': 'beginner',
  'exercise_type': type,
  'created_at': '2026-12-08T00:00:00.000Z',
  'updated_at': '2026-12-08T00:00:00.000Z',
};

class _ConfigurableLibraryGateway implements CustomExerciseGateway {
  _ConfigurableLibraryGateway({this.rows = const [], this.failReads = false});

  final List<ExerciseDataRow> rows;
  bool failReads;
  int selectCalls = 0;

  @override
  String? get authenticatedUserId => cardioTestOwner;

  @override
  Future<List<ExerciseDataRow>> selectOwned(String userId) async {
    selectCalls++;
    if (failReads) throw Exception('network unavailable');
    return rows;
  }

  @override
  Future<ExerciseDataRow> insertOwned(
    String userId,
    ExerciseDataRow row,
  ) async => row;

  @override
  Future<ExerciseDataRow?> updateOwned(
    String userId,
    String exerciseId,
    ExerciseDataRow row,
  ) async => null;

  @override
  Future<bool> deleteOwned(String userId, String exerciseId) async => false;
}

class _MutableLibraryGateway implements CustomExerciseGateway {
  final List<ExerciseDataRow> _rows = [];

  @override
  String? get authenticatedUserId => cardioTestOwner;

  @override
  Future<List<ExerciseDataRow>> selectOwned(String userId) async =>
      List.unmodifiable(_rows);

  @override
  Future<ExerciseDataRow> insertOwned(
    String userId,
    ExerciseDataRow row,
  ) async {
    final stored = <String, dynamic>{
      ...row,
      'user_id': userId,
      'created_at': '2026-12-19T00:00:00.000Z',
      'updated_at': '2026-12-19T00:00:00.000Z',
    };
    _rows.add(stored);
    return stored;
  }

  @override
  Future<ExerciseDataRow?> updateOwned(
    String userId,
    String exerciseId,
    ExerciseDataRow row,
  ) async => null;

  @override
  Future<bool> deleteOwned(String userId, String exerciseId) async => false;
}

class _CountingSummaryWorkoutsRepository implements WorkoutHistoryRepository {
  _CountingSummaryWorkoutsRepository(this.sessions);

  final List<WorkoutSession> sessions;
  int calls = 0;

  @override
  Future<WorkoutResult<List<WorkoutSession>>> history({
    WorkoutSessionStatus? status,
    DateTime? from,
    DateTime? through,
    WorkoutSession? before,
    int limit = 20,
  }) async {
    calls++;
    return WorkoutSuccess(sessions.take(limit).toList());
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _UnifiedWorkoutLogRepository
    implements
        WorkoutSessionRepository,
        WorkoutHistoryRepository,
        WorkoutAnalyticsRepository {
  _UnifiedWorkoutLogRepository({
    DateTime Function()? clock,
    List<WorkoutSession> initialSessions = const [],
    List<WorkoutSessionExercise> initialExercises = const [],
    this.ignoreStatusFilterInHistory = false,
  }) : clock = clock ?? DateTime.now,
       sessions = [...initialSessions],
       exercises = [...initialExercises];

  final DateTime Function() clock;
  final List<WorkoutSession> sessions;
  final List<WorkoutSessionExercise> exercises;
  final bool ignoreStatusFilterInHistory;
  _UnifiedWorkoutSetRepository? attachedSetRepository;
  List<WorkoutSet> additionalAnalyticsSets = const [];
  WorkoutFailureKind? historyFailure;
  WorkoutFailureKind? exercisesFailure;
  WorkoutFailureKind? analyticsFailure;
  bool analyticsPartial = false;
  WorkoutFailureKind? deleteFailure;
  Completer<void>? deleteGate;
  bool throwOnDelete = false;
  int historyCalls = 0;
  int exercisesForSessionsCalls = 0;
  int analyticsCalls = 0;
  int deleteCalls = 0;
  int? lastHistoryLimit;
  int _sequence = 0;

  String _nextId(int base) =>
      '123e4567-e89b-42d3-a456-426614174${(base + _sequence++).toString().padLeft(3, '0')}';

  @override
  Future<WorkoutResult<WorkoutSession>> logManualExercise(
    WorkoutManualExerciseDraft draft,
  ) async {
    final now = clock().toUtc();
    final sessionId = _nextId(900);
    final session = WorkoutSession(
      id: sessionId,
      ownerId: cardioTestOwner,
      name: draft.exerciseName,
      startedAt: now,
      completedAt: now,
      recordedDurationSeconds: draft.recordedDurationSeconds,
      durationSource: draft.durationSource,
      isManualLog: true,
      status: WorkoutSessionStatus.completed,
    );
    final exerciseId = _nextId(950);
    final entry = WorkoutSessionExercise(
      id: exerciseId,
      sessionId: sessionId,
      exercise: draft.exercise,
      order: 1,
      plannedSets: draft.sets.length,
    );
    sessions.add(session);
    exercises.add(entry);
    final setStore = attachedSetRepository;
    if (setStore != null) {
      for (var i = 0; i < draft.sets.length; i++) {
        final setDraft = draft.sets[i];
        setStore.sets.add(
          WorkoutSet(
            id: _nextId(970),
            ownerId: cardioTestOwner,
            sessionExerciseId: exerciseId,
            setNumber: i + 1,
            repetitions: setDraft.repetitions,
            weightKg: setDraft.weightKg,
            loadType: setDraft.loadType,
            loadValue: setDraft.loadValue,
            loadUnit: setDraft.loadUnit,
            loadBasis: setDraft.loadBasis,
            isCompleted: setDraft.isCompleted,
            createdAt: now,
            updatedAt: now,
          ),
        );
      }
    }
    return WorkoutSuccess(session);
  }

  @override
  Future<WorkoutResult<void>> deleteManualExercise(String sessionId) async {
    deleteCalls++;
    await deleteGate?.future;
    if (throwOnDelete) {
      throw StateError('simulated delete throw');
    }
    if (deleteFailure case final failure?) {
      return WorkoutFailure(failure);
    }
    sessions.removeWhere((session) => session.id == sessionId);
    final removedExercises = exercises
        .where((entry) => entry.sessionId == sessionId)
        .map((entry) => entry.id)
        .toSet();
    exercises.removeWhere((entry) => entry.sessionId == sessionId);
    attachedSetRepository?.sets.removeWhere(
      (setRow) => removedExercises.contains(setRow.sessionExerciseId),
    );
    return const WorkoutSuccess(null);
  }

  @override
  Future<WorkoutResult<WorkoutSession?>> getSession(String sessionId) async {
    for (final session in sessions) {
      if (session.id == sessionId) return WorkoutSuccess(session);
    }
    return const WorkoutSuccess(null);
  }

  @override
  Future<WorkoutResult<List<WorkoutSessionExercise>>> sessionExercises(
    String sessionId,
  ) async => WorkoutSuccess(
    exercises.where((entry) => entry.sessionId == sessionId).toList(),
  );

  @override
  Future<WorkoutResult<List<WorkoutPreviousPerformance>>> previousPerformance(
    String sessionId,
  ) async => const WorkoutSuccess([]);

  @override
  Future<WorkoutResult<List<WorkoutSession>>> history({
    WorkoutSessionStatus? status,
    DateTime? from,
    DateTime? through,
    WorkoutSession? before,
    int limit = 20,
  }) async {
    historyCalls++;
    lastHistoryLimit = limit;
    if (historyFailure case final failure?) {
      return WorkoutFailure(failure);
    }
    final filtered =
        sessions.where((session) {
          if (!ignoreStatusFilterInHistory &&
              status != null &&
              session.status != status) {
            return false;
          }
          if (from != null && session.startedAt.isBefore(from.toUtc())) {
            return false;
          }
          if (through != null && session.startedAt.isAfter(through.toUtc())) {
            return false;
          }
          return true;
        }).toList()..sort((a, b) {
          final dateOrder = b.startedAt.compareTo(a.startedAt);
          return dateOrder == 0 ? b.id.compareTo(a.id) : dateOrder;
        });
    return WorkoutSuccess(filtered.take(limit).toList());
  }

  @override
  Future<WorkoutResult<List<WorkoutSessionExercise>>> exercisesForSessions(
    List<String> sessionIds,
  ) async {
    exercisesForSessionsCalls++;
    if (exercisesFailure case final failure?) {
      return WorkoutFailure(failure);
    }
    final ids = sessionIds.toSet();
    return WorkoutSuccess(
      exercises.where((entry) => ids.contains(entry.sessionId)).toList(),
    );
  }

  @override
  Future<WorkoutResult<WorkoutAnalyticsData>> analytics({
    DateTime? from,
    DateTime? through,
  }) async {
    analyticsCalls++;
    if (analyticsFailure case final failure?) {
      return WorkoutFailure(failure);
    }
    final allSets = <WorkoutSet>[
      ...?attachedSetRepository?.sets,
      ...additionalAnalyticsSets,
    ];
    final setsByExercise = <String, List<WorkoutSet>>{};
    for (final setRow in allSets) {
      setsByExercise
          .putIfAbsent(setRow.sessionExerciseId, () => [])
          .add(setRow);
    }
    final entriesBySession = <String, List<WorkoutSessionExercise>>{};
    for (final entry in exercises) {
      entriesBySession.putIfAbsent(entry.sessionId, () => []).add(entry);
    }
    final records = <WorkoutAnalyticsRecord>[];
    for (final session in sessions) {
      if (from != null && session.startedAt.isBefore(from.toUtc())) continue;
      if (through != null && !session.startedAt.isBefore(through.toUtc())) {
        continue;
      }
      final sessionEntries = entriesBySession[session.id] ?? const [];
      if (sessionEntries.isEmpty) {
        records.add(WorkoutAnalyticsRecord(session: session));
      } else {
        for (final entry in sessionEntries) {
          final entrySets = setsByExercise[entry.id] ?? const [];
          if (entrySets.isEmpty) {
            records.add(
              WorkoutAnalyticsRecord(session: session, exercise: entry),
            );
          } else {
            for (final setRow in entrySets) {
              records.add(
                WorkoutAnalyticsRecord(
                  session: session,
                  exercise: entry,
                  set: setRow,
                ),
              );
            }
          }
        }
      }
    }
    return WorkoutSuccess(
      WorkoutAnalyticsData(records: records, isPartial: analyticsPartial),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _UnifiedWorkoutSetRepository
    implements WorkoutSetRepository, WorkoutSetBatchRepository {
  _UnifiedWorkoutSetRepository({List<WorkoutSet> initialSets = const []})
    : sets = [...initialSets];

  final List<WorkoutSet> sets;
  WorkoutFailureKind? setsFailure;
  Completer<void>? setsGate;
  Completer<WorkoutResult<List<WorkoutSet>>>? nextBatchResult;

  @override
  Future<WorkoutResult<List<WorkoutSet>>> setsForExercises(
    List<String> sessionExerciseIds,
  ) async {
    final pending = nextBatchResult;
    if (pending != null) {
      nextBatchResult = null;
      return pending.future;
    }
    await setsGate?.future;
    if (setsFailure case final failure?) {
      return WorkoutFailure(failure);
    }
    final ids = sessionExerciseIds.toSet();
    return WorkoutSuccess(
      sets.where((setRow) => ids.contains(setRow.sessionExerciseId)).toList(),
    );
  }

  @override
  Future<WorkoutResult<List<WorkoutSet>>> listSets(
    String sessionExerciseId,
  ) async {
    await setsGate?.future;
    if (setsFailure case final failure?) {
      return WorkoutFailure(failure);
    }
    return WorkoutSuccess(
      sets
          .where((setRow) => setRow.sessionExerciseId == sessionExerciseId)
          .toList(),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NonBatchWorkoutSetRepository implements WorkoutSetRepository {
  _NonBatchWorkoutSetRepository({
    List<WorkoutSet> initialSets = const [],
    Set<String>? failingExerciseIds,
  }) : sets = [...initialSets],
       failingExerciseIds = failingExerciseIds ?? <String>{};

  final List<WorkoutSet> sets;
  final Set<String> failingExerciseIds;
  int listSetsCalls = 0;

  @override
  Future<WorkoutResult<List<WorkoutSet>>> listSets(
    String sessionExerciseId,
  ) async {
    listSetsCalls++;
    if (failingExerciseIds.contains(sessionExerciseId)) {
      return const WorkoutFailure(WorkoutFailureKind.unavailable);
    }
    return WorkoutSuccess(
      sets
          .where((setRow) => setRow.sessionExerciseId == sessionExerciseId)
          .toList(),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ThrowingManualSessionRepository implements WorkoutSessionRepository {
  int saveCalls = 0;

  @override
  Future<WorkoutResult<WorkoutSession>> logManualExercise(
    WorkoutManualExerciseDraft draft,
  ) async {
    saveCalls++;
    throw StateError('simulated unexpected strength save error');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ThrowingCardioRepository implements CardioActivityRepository {
  int createCalls = 0;

  @override
  Future<CardioResult<CardioActivity>> create(CardioActivityDraft draft) async {
    createCalls++;
    throw StateError('simulated unexpected cardio save error');
  }

  @override
  Future<CardioResult<List<CardioActivity>>> list({
    CardioActivityType? activityType,
    DateTime? from,
    DateTime? through,
    CardioActivity? before,
    int limit = 20,
  }) async => const CardioSuccess([]);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
