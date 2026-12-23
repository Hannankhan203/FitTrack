import 'dart:async';

import 'package:fittrack/core/constants/safe_integer.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/cardio/domain/cardio_activity.dart';
import 'package:fittrack/features/cardio/domain/cardio_activity_repository.dart';
import 'package:fittrack/features/cardio/presentation/cardio_activity_form_page.dart';
import 'package:fittrack/features/workouts/domain/workout_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_cardio_activity_repository.dart';

void main() {
  final now = DateTime(2026, 12, 8, 12);

  testWidgets('creates with integer duration, UTC time and nullable values', (
    tester,
  ) async {
    final repository = FakeCardioActivityRepository(clock: () => now);
    await _open(tester, repository);
    await tester.tap(find.byKey(const Key('cardio_activity_type')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Treadmill').last);
    await tester.pumpAndSettle();
    await _enter(tester, 'cardio_title', 'Lunch run');
    await _enter(tester, 'cardio_duration_hours', '1');
    await _enter(tester, 'cardio_duration_minutes', '2');
    await _enter(tester, 'cardio_duration_seconds', '3');
    await _enter(tester, 'cardio_distance_km', '4.25');
    await _enter(tester, 'cardio_calories', '0');
    await _enter(tester, 'cardio_notes', 'Easy pace');
    await _visible(tester, 'save_cardio_activity');
    await tester.tap(find.byKey(const Key('save_cardio_activity')));
    await tester.pumpAndSettle();

    expect(repository.createCalls, 1);
    final saved = repository.activities.single;
    expect(saved.activityType, CardioActivityType.treadmill);
    expect(saved.durationSeconds, 3723);
    expect(saved.activityAt.isUtc, isTrue);
    expect(saved.activityAt, now.toUtc());
    expect(saved.distanceKm, 4.25);
    expect(saved.caloriesBurnedKcal, 0);
    expect(saved.title, 'Lunch run');
    expect(saved.notes, 'Easy pace');
  });

  testWidgets('date and time pickers retain a UTC timestamp on save', (
    tester,
  ) async {
    final repository = FakeCardioActivityRepository(clock: () => now);
    await _open(tester, repository);
    await _visible(tester, 'cardio_choose_date');
    await tester.tap(find.byKey(const Key('cardio_choose_date')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await _visible(tester, 'cardio_choose_time');
    await tester.tap(find.byKey(const Key('cardio_choose_time')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await _enter(tester, 'cardio_duration_minutes', '15');
    await _visible(tester, 'save_cardio_activity');
    await tester.tap(find.byKey(const Key('save_cardio_activity')));
    await tester.pumpAndSettle();
    expect(repository.activities, hasLength(1));
    expect(repository.activities.single.activityAt.isUtc, isTrue);
  });

  testWidgets('blank optional fields stay null and zero calories stay zero', (
    tester,
  ) async {
    final repository = FakeCardioActivityRepository(clock: () => now);
    await _open(tester, repository);
    await _enter(tester, 'cardio_duration_minutes', '30');
    await _enter(tester, 'cardio_calories', '0');
    await _visible(tester, 'save_cardio_activity');
    await tester.tap(find.byKey(const Key('save_cardio_activity')));
    await tester.pumpAndSettle();
    final saved = repository.activities.single;
    expect(saved.title, isNull);
    expect(saved.distanceKm, isNull);
    expect(saved.caloriesBurnedKcal, 0);
    expect(saved.notes, isNull);
  });

  testWidgets('invalid duration, distance, calories and notes block save', (
    tester,
  ) async {
    final repository = FakeCardioActivityRepository(clock: () => now);
    await _open(tester, repository);
    await _enter(tester, 'cardio_duration_minutes', '60');
    await _enter(tester, 'cardio_distance_km', '-1');
    await _enter(tester, 'cardio_calories', '1.5');
    await _enter(tester, 'cardio_notes', 'x' * 1001);
    await _visible(tester, 'save_cardio_activity');
    await tester.tap(find.byKey(const Key('save_cardio_activity')));
    await tester.pumpAndSettle();
    expect(repository.createCalls, 0);
    expect(find.text('Use 0 to 59 minutes.'), findsOneWidget);
    expect(find.text('Distance cannot be negative.'), findsOneWidget);
    expect(find.text('Enter whole-number calories.'), findsOneWidget);
    await _visible(tester, 'cardio_notes');
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('cardio_notes')))
          .controller!
          .text
          .length,
      1000,
    );
  });

  testWidgets('hours above the safe duration limit block save', (tester) async {
    final repository = FakeCardioActivityRepository(clock: () => now);
    await _open(tester, repository);
    await _enter(
      tester,
      'cardio_duration_hours',
      '${maxSafeJavaScriptInteger ~/ 3600 + 1}',
    );
    await _visible(tester, 'save_cardio_activity');
    await tester.tap(find.byKey(const Key('save_cardio_activity')));
    await tester.pumpAndSettle();

    expect(repository.createCalls, 0);
    expect(find.text('Hours value is too large.'), findsOneWidget);
  });

  testWidgets('failed save retains entered values and allows retry', (
    tester,
  ) async {
    final repository = FakeCardioActivityRepository(clock: () => now)
      ..createFailure = CardioFailureKind.unavailable;
    await _open(tester, repository);
    await _enter(tester, 'cardio_title', 'Evening walk');
    await _enter(tester, 'cardio_duration_minutes', '20');
    await _visible(tester, 'save_cardio_activity');
    await tester.tap(find.byKey(const Key('save_cardio_activity')));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Cardio activities are temporarily unavailable. Please try again.',
      ),
      findsOneWidget,
    );
    repository.createFailure = null;
    await tester.tap(find.byKey(const Key('save_cardio_activity')));
    await tester.pumpAndSettle();
    expect(repository.createCalls, 2);
    expect(repository.activities.single.title, 'Evening walk');
  });

  testWidgets('duplicate submission is ignored while saving', (tester) async {
    final repository = FakeCardioActivityRepository(clock: () => now)
      ..createGate = Completer<void>();
    await _open(tester, repository);
    await _enter(tester, 'cardio_duration_minutes', '20');
    await _visible(tester, 'save_cardio_activity');
    final button = find.byKey(const Key('save_cardio_activity'));
    await tester.tap(button);
    await tester.pump();
    expect(repository.createCalls, 1);
    expect(tester.widget<FilledButton>(button).onPressed, isNull);
    repository.createGate!.complete();
    await tester.pumpAndSettle();
    expect(repository.activities, hasLength(1));
  });

  testWidgets('edit loads values and updates the owned record', (tester) async {
    final existing = _activity(
      id: '123e4567-e89b-42d3-a456-426614174100',
      at: now.subtract(const Duration(days: 1)),
      title: 'Morning walk',
      distance: 2.5,
      calories: 0,
      notes: 'Park loop',
    );
    final repository = FakeCardioActivityRepository(
      clock: () => now,
      initial: [existing],
    );
    await _open(tester, repository, activityId: existing.id);
    await tester.pumpAndSettle();
    expect(find.text('Morning walk'), findsOneWidget);
    expect(find.text('2.5'), findsOneWidget);
    expect(find.text('0'), findsWidgets);
    await _enter(tester, 'cardio_title', 'Updated walk');
    await _visible(tester, 'save_cardio_activity');
    await tester.tap(find.byKey(const Key('save_cardio_activity')));
    await tester.pumpAndSettle();
    expect(repository.updateCalls, 1);
    expect(repository.activities.single.title, 'Updated walk');
  });

  testWidgets('missing activity renders a safe unavailable state', (
    tester,
  ) async {
    final repository = FakeCardioActivityRepository(clock: () => now);
    await _open(
      tester,
      repository,
      activityId: '123e4567-e89b-42d3-a456-426614174100',
    );
    await tester.pumpAndSettle();
    expect(
      find.text('This cardio activity is no longer available.'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('save_cardio_activity')), findsNothing);
  });

  testWidgets(
    'editing a linked custom cardio activity preserves reference and snapshot',
    (tester) async {
      final reference = WorkoutExerciseReference(
        exerciseId: '223e4567-e89b-42d3-a456-426614174901',
        isCustom: true,
        ownerUserId: cardioTestOwner,
      );
      final existing = _activity(
        id: '123e4567-e89b-42d3-a456-426614174101',
        at: now.subtract(const Duration(days: 1)),
        title: 'Hill intervals',
        distance: 3.0,
        notes: 'Original notes',
        exerciseReference: reference,
        exerciseNameSnapshot: 'Incline Tempo Walk',
      );
      final repository = FakeCardioActivityRepository(
        clock: () => now,
        initial: [existing],
      );
      await _open(tester, repository, activityId: existing.id);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('cardio_linked_exercise_banner')),
        findsOneWidget,
      );
      expect(find.text('Incline Tempo Walk · Custom'), findsOneWidget);

      await _enter(tester, 'cardio_notes', 'Updated notes');
      await _visible(tester, 'save_cardio_activity');
      await tester.tap(find.byKey(const Key('save_cardio_activity')));
      await tester.pumpAndSettle();

      expect(repository.updateCalls, 1);
      final updated = repository.activities.single;
      expect(updated.notes, 'Updated notes');
      expect(updated.exerciseReference?.exerciseId, reference.exerciseId);
      expect(updated.exerciseReference?.isCustom, isTrue);
      expect(updated.exerciseReference?.ownerUserId, cardioTestOwner);
      expect(updated.exerciseNameSnapshot, 'Incline Tempo Walk');
    },
  );

  testWidgets(
    'clearing a linked cardio exercise removes both reference and snapshot',
    (tester) async {
      final reference = WorkoutExerciseReference(
        exerciseId: 'stationary_bike',
        isCustom: false,
      );
      final existing = _activity(
        id: '123e4567-e89b-42d3-a456-426614174102',
        at: now.subtract(const Duration(days: 1)),
        title: 'Easy spin',
        exerciseReference: reference,
        exerciseNameSnapshot: 'Stationary Bike',
      );
      final repository = FakeCardioActivityRepository(
        clock: () => now,
        initial: [existing],
      );
      await _open(tester, repository, activityId: existing.id);
      await tester.pumpAndSettle();

      expect(find.text('Stationary Bike · Built-in'), findsOneWidget);
      await tester.tap(find.byKey(const Key('clear_cardio_exercise_link')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('cardio_linked_exercise_banner')),
        findsNothing,
      );

      await _visible(tester, 'save_cardio_activity');
      await tester.tap(find.byKey(const Key('save_cardio_activity')));
      await tester.pumpAndSettle();

      final updated = repository.activities.single;
      expect(updated.exerciseReference, isNull);
      expect(updated.exerciseNameSnapshot, isNull);
      expect(updated.title, 'Easy spin');
    },
  );

  testWidgets(
    'stacks duration fields and avoids dropdown overflow on 320px viewport at 2.0x text scale',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final repository = FakeCardioActivityRepository(clock: () => now);
      await _open(tester, repository, textScale: 2.0);
      expect(tester.takeException(), isNull);

      final dropdown = find.byKey(const Key('cardio_activity_type'));
      final dropdownRect = tester.getRect(dropdown);
      expect(dropdownRect.left, greaterThanOrEqualTo(0));
      expect(dropdownRect.right, lessThanOrEqualTo(320));

      await tester.tap(dropdown);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final longOption = find.text('Stationary cycling').last;
      await tester.ensureVisible(longOption);
      await tester.pumpAndSettle();
      await tester.tap(longOption);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(tester.getRect(dropdown).right, lessThanOrEqualTo(320));

      await _visible(tester, 'cardio_duration_hours');
      await _visible(tester, 'cardio_duration_seconds');
      final hoursRect = tester.getRect(
        find.byKey(const Key('cardio_duration_hours')),
      );
      final minutesRect = tester.getRect(
        find.byKey(const Key('cardio_duration_minutes')),
      );
      final secondsRect = tester.getRect(
        find.byKey(const Key('cardio_duration_seconds')),
      );

      expect(hoursRect.right, lessThanOrEqualTo(320));
      expect(minutesRect.right, lessThanOrEqualTo(320));
      expect(secondsRect.right, lessThanOrEqualTo(320));
      expect(minutesRect.top, greaterThanOrEqualTo(hoursRect.bottom));
      expect(secondsRect.top, greaterThanOrEqualTo(minutesRect.bottom));

      await _enter(tester, 'cardio_duration_hours', '1');
      await _enter(tester, 'cardio_duration_minutes', '15');
      await _enter(tester, 'cardio_duration_seconds', '30');
      await _visible(tester, 'save_cardio_activity');
      await tester.tap(find.byKey(const Key('save_cardio_activity')));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(repository.createCalls, 1);
      final saved = repository.activities.single;
      expect(saved.activityType, CardioActivityType.stationaryCycling);
      expect(saved.durationSeconds, 4530);
    },
  );

  testWidgets(
    'keeps duration fields horizontal and dropdown usable on normal viewport at 1.0x text scale',
    (tester) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final repository = FakeCardioActivityRepository(clock: () => now);
      await _open(tester, repository, textScale: 1.0);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byKey(const Key('cardio_activity_type')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Stationary cycling').last);
      await tester.pumpAndSettle();

      await _visible(tester, 'cardio_duration_hours');
      final hoursRect = tester.getRect(
        find.byKey(const Key('cardio_duration_hours')),
      );
      final minutesRect = tester.getRect(
        find.byKey(const Key('cardio_duration_minutes')),
      );
      final secondsRect = tester.getRect(
        find.byKey(const Key('cardio_duration_seconds')),
      );

      expect((hoursRect.top - minutesRect.top).abs(), lessThan(1));
      expect((minutesRect.top - secondsRect.top).abs(), lessThan(1));
      expect(hoursRect.right, lessThan(minutesRect.left));
      expect(minutesRect.right, lessThan(secondsRect.left));

      await _enter(tester, 'cardio_duration_minutes', '25');
      await _enter(tester, 'cardio_duration_seconds', '10');
      await _visible(tester, 'save_cardio_activity');
      await tester.tap(find.byKey(const Key('save_cardio_activity')));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(repository.createCalls, 1);
      final saved = repository.activities.single;
      expect(saved.activityType, CardioActivityType.stationaryCycling);
      expect(saved.durationSeconds, 1510);
    },
  );

  testWidgets('throwing get in edit mode exits loading safely', (tester) async {
    final activity = _activity(
      id: '123e4567-e89b-42d3-a456-426614174100',
      at: now,
      title: 'Existing walk',
    );
    final repository = _ThrowingCardioFormRepository(
      clock: () => now,
      initial: [activity],
    )..throwOnGet = true;
    await _open(tester, repository, activityId: activity.id);

    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.dragUntilVisible(
      find.text(
        'Cardio activities are temporarily unavailable. Please try again.',
      ),
      find.byKey(const Key('cardio_activity_form_scroll')),
      const Offset(0, -360),
    );
    expect(
      find.text(
        'Cardio activities are temporarily unavailable. Please try again.',
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('throwing create resets saving state and retains user input', (
    tester,
  ) async {
    final repository = _ThrowingCardioFormRepository(clock: () => now)
      ..throwOnCreate = true;
    await _open(tester, repository);
    await _enter(tester, 'cardio_title', 'Evening tempo');
    await _enter(tester, 'cardio_duration_minutes', '20');
    await _visible(tester, 'save_cardio_activity');
    await tester.tap(find.byKey(const Key('save_cardio_activity')));
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Cardio activities are temporarily unavailable. Please try again.',
      ),
      findsOneWidget,
    );
    await tester.dragUntilVisible(
      find.byKey(const Key('cardio_title')),
      find.byKey(const Key('cardio_activity_form_scroll')),
      const Offset(0, 360),
    );
    final titleField = tester.widget<TextFormField>(
      find.byKey(const Key('cardio_title')),
    );
    expect(titleField.controller?.text, 'Evening tempo');
    expect(tester.takeException(), isNull);
  });
}

class _ThrowingCardioFormRepository extends FakeCardioActivityRepository {
  _ThrowingCardioFormRepository({super.clock, super.initial});

  bool throwOnGet = false;
  bool throwOnCreate = false;

  @override
  Future<CardioResult<CardioActivity?>> get(String id) async {
    if (throwOnGet) throw StateError('cardio form get crashed');
    return super.get(id);
  }

  @override
  Future<CardioResult<CardioActivity>> create(CardioActivityDraft draft) async {
    if (throwOnCreate) throw StateError('cardio form create crashed');
    return super.create(draft);
  }
}

Future<void> _open(
  WidgetTester tester,
  FakeCardioActivityRepository repository, {
  String? activityId,
  double textScale = 1.0,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: CardioActivityFormPage(
        repository: repository,
        activityId: activityId,
        clock: () => DateTime(2026, 12, 8, 12),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _enter(WidgetTester tester, String key, String value) async {
  await _visible(tester, key);
  await tester.enterText(find.byKey(Key(key)), value);
}

Future<void> _visible(WidgetTester tester, String key) async {
  if (key == 'save_cardio_activity') {
    tester.testTextInput.hide();
    await tester.pumpAndSettle();
  }
  final target = find.byKey(Key(key));
  if (target.evaluate().isEmpty) {
    await tester.dragUntilVisible(
      target,
      find.byKey(const Key('cardio_activity_form_scroll')),
      const Offset(0, -360),
    );
  } else {
    await tester.ensureVisible(target);
  }
}

CardioActivity _activity({
  required String id,
  required DateTime at,
  String? title,
  double? distance,
  int? calories,
  String? notes,
  WorkoutExerciseReference? exerciseReference,
  String? exerciseNameSnapshot,
}) => CardioActivity(
  id: id,
  ownerUserId: cardioTestOwner,
  activityType: CardioActivityType.walking,
  activityAt: at,
  durationSeconds: 1800,
  distanceKm: distance,
  caloriesBurnedKcal: calories,
  title: title,
  notes: notes,
  exerciseReference: exerciseReference,
  exerciseNameSnapshot: exerciseNameSnapshot,
  createdAt: at,
  updatedAt: at,
);
