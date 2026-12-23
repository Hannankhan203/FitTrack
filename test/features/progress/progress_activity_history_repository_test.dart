import 'dart:async';

import 'package:fittrack/features/cardio/domain/cardio_activity.dart';
import 'package:fittrack/features/cardio/domain/cardio_activity_repository.dart';
import 'package:fittrack/features/hydration/domain/hydration_entry.dart';
import 'package:fittrack/features/hydration/domain/hydration_repository.dart';
import 'package:fittrack/features/nutrition/domain/food_nutrition.dart';
import 'package:fittrack/features/nutrition/domain/food_validation_exception.dart';
import 'package:fittrack/features/nutrition/domain/meal_entry.dart';
import 'package:fittrack/features/nutrition/domain/meal_repository.dart';
import 'package:fittrack/features/progress/data/progress_activity_history_repository.dart';
import 'package:fittrack/features/progress/domain/activity_history.dart';
import 'package:fittrack/features/progress/domain/progress_analytics_range.dart';
import 'package:fittrack/features/progress_photos/domain/progress_photo.dart';
import 'package:fittrack/features/progress_photos/domain/progress_photo_repository.dart';
import 'package:fittrack/features/steps/domain/daily_step_record.dart';
import 'package:fittrack/features/steps/domain/daily_steps_repository.dart';
import 'package:fittrack/features/weight/domain/weight_record.dart';
import 'package:fittrack/features/weight/domain/weight_repository.dart';
import 'package:fittrack/features/workouts/domain/workout_models.dart';
import 'package:fittrack/features/workouts/domain/workout_repositories.dart';
import 'package:flutter_test/flutter_test.dart';

const _owner = '123e4567-e89b-42d3-a456-426614174000';
const _id1 = '123e4567-e89b-42d3-a456-426614174001';
const _id2 = '123e4567-e89b-42d3-a456-426614174002';

void main() {
  test(
    'merges all seven persisted sources in stable chronological order',
    () async {
      final now = DateTime.now();
      final today = DateTime.utc(now.year, now.month, now.day);
      var owner = _owner;
      final workouts = _Workouts([
        _workout(_id1, owner, now.subtract(const Duration(hours: 3))),
      ]);
      final cardio = _Cardio([
        _cardio(_id2, owner, now.subtract(const Duration(hours: 2))),
      ]);
      final steps = _Steps([_stepsRecord(_id1, owner, today)]);
      final hydration = _Hydration([
        _hydration(_id2, owner, today, now.subtract(const Duration(hours: 1))),
      ]);
      final meals = _Meals(owner, [_meal(_id1, owner, today)]);
      final weight = _Weight([_weightRecord(_id2, owner, today)]);
      final photo = _photo(_id1, owner, today);
      final repo = _repository(
        owner: () => owner,
        workouts: workouts,
        cardio: cardio,
        steps: steps,
        hydration: hydration,
        meals: meals,
        weight: weight,
        photos: _Photos([photo]),
      );

      final result = await repo.load(ProgressAnalyticsRange.sevenDays);
      expect(result.activities, hasLength(7));
      expect(result.activities.map((item) => item.category).toSet(), {
        ProgressActivityCategory.workouts,
        ProgressActivityCategory.cardio,
        ProgressActivityCategory.steps,
        ProgressActivityCategory.hydration,
        ProgressActivityCategory.nutrition,
        ProgressActivityCategory.weight,
        ProgressActivityCategory.photos,
      });
      expect(
        result.activities.first.category,
        ProgressActivityCategory.hydration,
      );
      expect(result.activities.first.occurredAt, isNotNull);
      final dateOnly = result.activities.where(
        (item) =>
            item.category == ProgressActivityCategory.steps ||
            item.category == ProgressActivityCategory.nutrition ||
            item.category == ProgressActivityCategory.weight ||
            item.category == ProgressActivityCategory.photos,
      );
      expect(dateOnly.every((item) => item.occurredAt == null), isTrue);
      expect(
        result.forCategory(ProgressActivityCategory.nutrition).single.title,
        'Saved naan',
      );
      expect(
        result.activities
            .singleWhere(
              (item) => item.category == ProgressActivityCategory.photos,
            )
            .description,
        'Private photo saved',
      );
      expect(result.sources.values, everyElement(ActivitySourceState.loaded));
    },
  );

  test(
    'date-only records dedupe by source plus ID and sort after timed events',
    () {
      final day = DateTime.utc(2026, 12, 9);
      final timed = ProgressActivity(
        category: ProgressActivityCategory.cardio,
        recordId: _id1,
        calendarDate: day,
        occurredAt: DateTime.utc(2026, 12, 9, 2),
        title: 'Run',
        description: '30 min',
      );
      final steps = ProgressActivity(
        category: ProgressActivityCategory.steps,
        recordId: _id1,
        calendarDate: day,
        title: 'Steps',
        description: '0 steps',
      );
      final result = ActivityHistoryResult(
        activities: [steps, timed, steps],
        sources: const {},
      );
      expect(result.activities, [timed, steps]);
      expect(result.forCategory(ProgressActivityCategory.steps), [steps]);
    },
  );

  test(
    'bounded pagination retains first page and marks a later failure partial',
    () async {
      final now = DateTime.now();
      var owner = _owner;
      final entries = List.generate(
        30,
        (index) => _cardio(
          _uuid(index + 20),
          owner,
          now.subtract(Duration(seconds: index + 10)),
        ),
      );
      final cardio = _Cardio(entries)..failAfterFirstPage = true;
      final result = await _repository(
        owner: () => owner,
        cardio: cardio,
      ).load(ProgressAnalyticsRange.thirtyDays);
      expect(cardio.calls, 2);
      expect(
        result.forCategory(ProgressActivityCategory.cardio),
        hasLength(30),
      );
      expect(
        result.sources[ProgressActivityCategory.cardio],
        ActivitySourceState.partial,
      );
      expect(result.isPartial, isTrue);
    },
  );

  test('repeated cursor page is stopped and retained as partial', () async {
    final now = DateTime.now();
    final rows = List.generate(
      30,
      (index) => _cardio(
        _uuid(index + 40),
        _owner,
        now.subtract(Duration(seconds: index + 5)),
      ),
    );
    final cardio = _Cardio(rows)..repeatPageOnContinuation = true;
    final result = await _repository(
      owner: () => _owner,
      cardio: cardio,
    ).load(ProgressAnalyticsRange.thirtyDays);
    expect(cardio.calls, 2);
    expect(result.forCategory(ProgressActivityCategory.cardio), hasLength(30));
    expect(
      result.sources[ProgressActivityCategory.cardio],
      ActivitySourceState.partial,
    );
  });

  test(
    'account switch during source read rejects the complete stale batch',
    () async {
      final now = DateTime.now();
      var owner = _owner;
      final cardio = _Cardio([])..blocked = Completer();
      final future = _repository(
        owner: () => owner,
        cardio: cardio,
      ).load(ProgressAnalyticsRange.thirtyDays);
      await Future<void>.delayed(Duration.zero);
      owner = '123e4567-e89b-42d3-a456-426614174010';
      cardio.blocked!.complete(CardioSuccess([_cardio(_id1, _owner, now)]));
      final result = await future;
      expect(result.stale, isTrue);
      expect(result.activities, isEmpty);
    },
  );

  test(
    'future timestamps are not included and missing sources are unavailable',
    () async {
      final now = DateTime.now();
      final future = _cardio(_id1, _owner, now.add(const Duration(days: 1)));
      final cardio = _Cardio([future])..ignoreBounds = true;
      final result = await _repository(
        owner: () => _owner,
        cardio: cardio,
      ).load(ProgressAnalyticsRange.allHistory);
      expect(result.activities, isEmpty);
      expect(
        result.sources[ProgressActivityCategory.cardio],
        ActivitySourceState.unavailable,
      );
      expect(
        result.sources[ProgressActivityCategory.steps],
        ActivitySourceState.unavailable,
      );
    },
  );

  test('workout activity descriptions distinguish recorded, estimated, saved, and unrecorded durations', () async {
    final now = DateTime.now().toUtc();
    final workouts = _Workouts([
      WorkoutSession(
        id: '123e4567-e89b-42d3-a456-426614174101',
        ownerId: _owner,
        name: 'Timed Lift',
        startedAt: now.subtract(const Duration(hours: 4)),
        completedAt: now.subtract(const Duration(hours: 3, minutes: 30)),
        recordedDurationSeconds: 1800,
        durationSource: WorkoutDurationSource.activeTimer,
        status: WorkoutSessionStatus.completed,
      ),
      WorkoutSession(
        id: '123e4567-e89b-42d3-a456-426614174102',
        ownerId: _owner,
        name: 'Estimated Lift',
        startedAt: now.subtract(const Duration(hours: 3)),
        completedAt: now.subtract(const Duration(hours: 3)),
        recordedDurationSeconds: 600,
        durationSource: WorkoutDurationSource.estimated,
        isManualLog: true,
        status: WorkoutSessionStatus.completed,
      ),
      WorkoutSession(
        id: '123e4567-e89b-42d3-a456-426614174103',
        ownerId: _owner,
        name: 'Legacy Lift',
        startedAt: now.subtract(const Duration(hours: 2)),
        completedAt: now.subtract(const Duration(hours: 1, minutes: 30)),
        recordedDurationSeconds: 1200,
        durationSource: WorkoutDurationSource.legacyUnspecified,
        status: WorkoutSessionStatus.completed,
      ),
      _workout(
        '123e4567-e89b-42d3-a456-426614174104',
        _owner,
        now.subtract(const Duration(hours: 1)),
      ),
    ]);
    final result = await _repository(
      owner: () => _owner,
      workouts: workouts,
    ).load(ProgressAnalyticsRange.sevenDays);
    final items = result.forCategory(ProgressActivityCategory.workouts);
    expect(items, hasLength(4));
    expect(
      items.map((item) => item.description),
      containsAll([
        'Completed workout · recorded 30 min',
        'Completed workout · estimated 10 min',
        'Completed workout · saved 20 min',
        'Completed workout · duration not recorded',
      ]),
    );
  });

  test('same-day hydration entries retain records when UUID and consumedAt orders disagree', () async {
    final now = DateTime.now();
    final day = DateTime(now.year, now.month, now.day - 1);
    final consumedDate = DateTime.utc(day.year, day.month, day.day);
    final earlier = DateTime(day.year, day.month, day.day, 8);
    final later = DateTime(day.year, day.month, day.day, 12);
    // Gateway orders consumedDate DESC, id DESC: _id2 precedes _id1 even
    // though _id2 has the earlier consumedAt timestamp.
    final hydration = _Hydration([
      _hydration(_id1, _owner, consumedDate, later),
      _hydration(_id2, _owner, consumedDate, earlier),
    ]);

    final result = await _repository(
      owner: () => _owner,
      hydration: hydration,
    ).load(ProgressAnalyticsRange.sevenDays);

    expect(
      result.sources[ProgressActivityCategory.hydration],
      ActivitySourceState.loaded,
    );
    final items = result.forCategory(ProgressActivityCategory.hydration);
    expect(items, hasLength(2));
    expect(items.map((item) => item.recordId).toList(), [_id1, _id2]);
  });

  test('meal entries require core calories and preserve nullable optional nutrition fields', () async {
    final now = DateTime.now();
    final today = DateTime.utc(now.year, now.month, now.day);
    final created = DateTime.utc(today.year, today.month, today.day, 12);
    final dateJson =
        '${today.year.toString().padLeft(4, '0')}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}';

    expect(
      () => MealEntry(
        id: _id1,
        ownerUserId: _owner,
        foodId: 'grilled-chicken',
        foodName: 'Grilled chicken',
        mealType: MealType.lunch,
        calendarDate: today,
        quantityGrams: 150,
        nutrition: FoodNutrition(proteinG: 32, carbohydratesG: 0, fatG: 4),
        createdAt: created,
        updatedAt: created,
      ),
      throwsA(isA<FoodValidationException>()),
    );
    expect(
      () => MealEntry.fromJson({
        'id': _id1,
        'owner_user_id': _owner,
        'food_id': 'grilled-chicken',
        'food_name_snapshot': 'Grilled chicken',
        'meal_type': 'lunch',
        'calendar_date': dateJson,
        'quantity_grams': 150,
        'calories_kcal': null,
        'protein_g': 32,
        'carbohydrates_g': 0,
        'fat_g': 4,
        'created_at': created.toIso8601String(),
        'updated_at': created.toIso8601String(),
      }),
      throwsA(isA<FoodValidationException>()),
    );

    final withoutOptionalFields = MealEntry.fromJson({
      'id': _id1,
      'owner_user_id': _owner,
      'food_id': 'grilled-chicken',
      'food_name_snapshot': 'Grilled chicken',
      'meal_type': 'lunch',
      'calendar_date': dateJson,
      'quantity_grams': 150,
      'calories_kcal': 248,
      'protein_g': 32,
      'carbohydrates_g': 0,
      'fat_g': 4,
      'fiber_g': null,
      'sugar_g': null,
      'saturated_fat_g': null,
      'created_at': created.toIso8601String(),
      'updated_at': created.toIso8601String(),
    });
    final withOptionalFields = MealEntry.fromJson({
      'id': _id2,
      'owner_user_id': _owner,
      'food_id': 'oat-bar',
      'food_name_snapshot': 'Oat bar',
      'meal_type': 'snacks',
      'calendar_date': dateJson,
      'quantity_grams': 45,
      'calories_kcal': 160.5,
      'protein_g': 4,
      'carbohydrates_g': 24,
      'fat_g': 5,
      'fiber_g': 6,
      'sugar_g': 4,
      'saturated_fat_g': 1.5,
      'created_at': created.add(const Duration(minutes: 5)).toIso8601String(),
      'updated_at': created.add(const Duration(minutes: 5)).toIso8601String(),
    });

    expect(withoutOptionalFields.nutrition.fiberG, isNull);
    expect(withoutOptionalFields.nutrition.sugarG, isNull);
    expect(withoutOptionalFields.nutrition.saturatedFatG, isNull);
    expect(withOptionalFields.nutrition.fiberG, 6);
    expect(withOptionalFields.nutrition.sugarG, 4);
    expect(withOptionalFields.nutrition.saturatedFatG, 1.5);

    final result = await _repository(
      owner: () => _owner,
      meals: _Meals(_owner, [withoutOptionalFields, withOptionalFields]),
    ).load(ProgressAnalyticsRange.sevenDays);

    expect(
      result.sources[ProgressActivityCategory.nutrition],
      ActivitySourceState.loaded,
    );
    final items = result.forCategory(ProgressActivityCategory.nutrition);
    expect(items, hasLength(2));
    final plainItem = items.singleWhere((item) => item.recordId == _id1);
    final optionalItem = items.singleWhere((item) => item.recordId == _id2);
    expect(plainItem.description, 'Lunch · 248 kcal · 150 g');
    expect(optionalItem.description, 'Snacks · 160.5 kcal · 45 g');
  });

  test('meal entry with explicit zero calories keeps 0 kcal label', () async {
    final now = DateTime.now();
    final today = DateTime.utc(now.year, now.month, now.day);
    final created = DateTime.utc(today.year, today.month, today.day, 12);
    final zeroMeal = MealEntry(
      id: _id1,
      ownerUserId: _owner,
      foodId: 'black-coffee',
      foodName: 'Black coffee',
      mealType: MealType.breakfast,
      calendarDate: today,
      quantityGrams: 240,
      nutrition: FoodNutrition(
        caloriesKcal: 0,
        proteinG: 0,
        carbohydratesG: 0,
        fatG: 0,
      ),
      createdAt: created,
      updatedAt: created,
    );

    final result = await _repository(
      owner: () => _owner,
      meals: _Meals(_owner, [zeroMeal]),
    ).load(ProgressAnalyticsRange.sevenDays);

    expect(
      result.sources[ProgressActivityCategory.nutrition],
      ActivitySourceState.loaded,
    );
    final item = result.forCategory(ProgressActivityCategory.nutrition).single;
    expect(item.description, 'Breakfast · 0 kcal · 240 g');
    expect(item.description, isNot(contains('Calories not recorded')));
  });

  test('duration formatting handles sub-minute, exact minute, multi-minute, and hour durations', () async {
    final now = DateTime.now().toUtc();
    final cardio = _Cardio([
      CardioActivity(
        id: _uuid(201),
        ownerUserId: _owner,
        activityType: CardioActivityType.jumpRope,
        activityAt: now.subtract(const Duration(hours: 6)),
        durationSeconds: 45,
        createdAt: now.subtract(const Duration(hours: 6)),
        updatedAt: now.subtract(const Duration(hours: 6)),
      ),
      CardioActivity(
        id: _uuid(202),
        ownerUserId: _owner,
        activityType: CardioActivityType.walking,
        activityAt: now.subtract(const Duration(hours: 5)),
        durationSeconds: 60,
        createdAt: now.subtract(const Duration(hours: 5)),
        updatedAt: now.subtract(const Duration(hours: 5)),
      ),
      CardioActivity(
        id: _uuid(203),
        ownerUserId: _owner,
        activityType: CardioActivityType.rowing,
        activityAt: now.subtract(const Duration(hours: 4)),
        durationSeconds: 90,
        createdAt: now.subtract(const Duration(hours: 4)),
        updatedAt: now.subtract(const Duration(hours: 4)),
      ),
      CardioActivity(
        id: _uuid(204),
        ownerUserId: _owner,
        activityType: CardioActivityType.running,
        activityAt: now.subtract(const Duration(hours: 3)),
        durationSeconds: 1800,
        createdAt: now.subtract(const Duration(hours: 3)),
        updatedAt: now.subtract(const Duration(hours: 3)),
      ),
      CardioActivity(
        id: _uuid(205),
        ownerUserId: _owner,
        activityType: CardioActivityType.hiking,
        activityAt: now.subtract(const Duration(hours: 2)),
        durationSeconds: 3675,
        createdAt: now.subtract(const Duration(hours: 2)),
        updatedAt: now.subtract(const Duration(hours: 2)),
      ),
      CardioActivity(
        id: _uuid(206),
        ownerUserId: _owner,
        activityType: CardioActivityType.outdoorCycling,
        activityAt: now.subtract(const Duration(hours: 1)),
        durationSeconds: 3600,
        createdAt: now.subtract(const Duration(hours: 1)),
        updatedAt: now.subtract(const Duration(hours: 1)),
      ),
    ]);
    final workouts = _Workouts([
      WorkoutSession(
        id: _uuid(207),
        ownerId: _owner,
        name: 'Quick core',
        startedAt: now.subtract(const Duration(minutes: 30)),
        completedAt: now.subtract(const Duration(minutes: 29)),
        recordedDurationSeconds: 45,
        durationSource: WorkoutDurationSource.activeTimer,
        status: WorkoutSessionStatus.completed,
      ),
    ]);

    final result = await _repository(
      owner: () => _owner,
      cardio: cardio,
      workouts: workouts,
    ).load(ProgressAnalyticsRange.sevenDays);

    final cardioById = {
      for (final item in result.forCategory(ProgressActivityCategory.cardio))
        item.recordId: item,
    };
    expect(cardioById[_uuid(201)]!.description, '45s');
    expect(cardioById[_uuid(201)]!.cardioType, CardioActivityType.jumpRope);
    expect(cardioById[_uuid(202)]!.description, '1 min');
    expect(cardioById[_uuid(203)]!.description, '1m 30s');
    expect(cardioById[_uuid(204)]!.description, '30 min');
    expect(cardioById[_uuid(205)]!.description, '1h 1m 15s');
    expect(cardioById[_uuid(206)]!.description, '1h 0m');
    expect(
      cardioById[_uuid(206)]!.cardioType,
      CardioActivityType.outdoorCycling,
    );
    expect(
      result.forCategory(ProgressActivityCategory.workouts).single.description,
      'Completed workout · recorded 45s',
    );
  });

  test('cardio calorie provenance preserves manually recorded values, explicit zero, and omits null', () async {
    final now = DateTime.now().toUtc();
    final cardio = _Cardio([
      CardioActivity(
        id: _uuid(211),
        ownerUserId: _owner,
        activityType: CardioActivityType.swimming,
        activityAt: now.subtract(const Duration(hours: 3)),
        durationSeconds: 1800,
        caloriesBurnedKcal: 250,
        createdAt: now.subtract(const Duration(hours: 3)),
        updatedAt: now.subtract(const Duration(hours: 3)),
      ),
      CardioActivity(
        id: _uuid(212),
        ownerUserId: _owner,
        activityType: CardioActivityType.stationaryCycling,
        activityAt: now.subtract(const Duration(hours: 2)),
        durationSeconds: 900,
        caloriesBurnedKcal: 0,
        createdAt: now.subtract(const Duration(hours: 2)),
        updatedAt: now.subtract(const Duration(hours: 2)),
      ),
      CardioActivity(
        id: _uuid(213),
        ownerUserId: _owner,
        activityType: CardioActivityType.walking,
        activityAt: now.subtract(const Duration(hours: 1)),
        durationSeconds: 600,
        createdAt: now.subtract(const Duration(hours: 1)),
        updatedAt: now.subtract(const Duration(hours: 1)),
      ),
    ]);

    final result = await _repository(
      owner: () => _owner,
      cardio: cardio,
    ).load(ProgressAnalyticsRange.sevenDays);

    final byId = {
      for (final item in result.forCategory(ProgressActivityCategory.cardio))
        item.recordId: item,
    };
    expect(
      byId[_uuid(211)]!.description,
      '30 min · 250 kcal manually recorded',
    );
    expect(byId[_uuid(212)]!.description, '15 min · 0 kcal manually recorded');
    expect(byId[_uuid(213)]!.description, '10 min');
    expect(byId[_uuid(213)]!.description, isNot(contains('kcal')));
  });

  test(
    'accepts mixed-case auth owner IDs against lowercase row owner IDs',
    () async {
      final now = DateTime.now();
      final today = DateTime.utc(now.year, now.month, now.day);
      final repo = _repository(
        owner: () => _owner.toUpperCase(),
        workouts: _Workouts([
          _workout(_id1, _owner, now.subtract(const Duration(hours: 3))),
        ]),
        cardio: _Cardio([
          _cardio(_id2, _owner, now.subtract(const Duration(hours: 2))),
        ]),
        steps: _Steps([_stepsRecord(_id1, _owner, today)]),
        hydration: _Hydration([
          _hydration(
            _id2,
            _owner,
            today,
            now.subtract(const Duration(hours: 1)),
          ),
        ]),
        meals: _Meals(_owner, [_meal(_id1, _owner, today)]),
        weight: _Weight([_weightRecord(_id2, _owner, today)]),
        photos: _Photos([_photo(_id1, _owner, today)]),
      );

      final result = await repo.load(ProgressAnalyticsRange.sevenDays);
      expect(result.isStale, isFalse);
      expect(result.hasPartialSources, isFalse);
      expect(result.activities, hasLength(7));
    },
  );
}

RepositoryProgressActivityHistory _repository({
  required String? Function() owner,
  _Workouts? workouts,
  CardioActivityRepository? cardio,
  DailyStepsRepository? steps,
  HydrationEntryRepository? hydration,
  MealRepository? meals,
  _Weight? weight,
  _Photos? photos,
}) => RepositoryProgressActivityHistory(
  ownerIdProvider: owner,
  workouts: workouts == null
      ? null
      : WorkoutRepositories(templates: _Templates(), sessions: workouts),
  cardio: cardio,
  steps: steps,
  hydration: hydration,
  meals: meals,
  weight: weight == null
      ? null
      : WeightRepositories(
          records: weight,
          goals: _WeightGoal(),
          authenticatedUserId: owner,
        ),
  photos: photos == null
      ? null
      : ProgressPhotoRepositories(
          metadata: photos,
          storage: _PhotoStorage(),
          authenticatedUserId: owner,
        ),
);

class _Templates implements WorkoutTemplateRepository {
  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Workouts implements WorkoutSessionRepository, WorkoutHistoryRepository {
  _Workouts(this.rows);
  final List<WorkoutSession> rows;
  @override
  Future<WorkoutResult<List<WorkoutSession>>> history({
    WorkoutSessionStatus? status,
    DateTime? from,
    DateTime? through,
    WorkoutSession? before,
    int limit = 20,
  }) async => WorkoutSuccess(
    (rows.where((row) {
          if (status != null && row.status != status) return false;
          if (from != null && row.startedAt.isBefore(from)) return false;
          if (through != null && row.startedAt.isAfter(through)) return false;
          if (before == null) return true;
          final time = row.startedAt.compareTo(before.startedAt);
          return time < 0 || (time == 0 && row.id.compareTo(before.id) < 0);
        }).toList()..sort((a, b) {
          final time = b.startedAt.compareTo(a.startedAt);
          return time != 0 ? time : b.id.compareTo(a.id);
        }))
        .take(limit)
        .toList(),
  );
  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Cardio implements CardioActivityRepository {
  _Cardio(this.rows);
  final List<CardioActivity> rows;
  Completer<CardioResult<List<CardioActivity>>>? blocked;
  bool failAfterFirstPage = false,
      ignoreBounds = false,
      repeatPageOnContinuation = false;
  int calls = 0;
  @override
  Future<CardioResult<List<CardioActivity>>> list({
    CardioActivityType? activityType,
    DateTime? from,
    DateTime? through,
    CardioActivity? before,
    int limit = 20,
  }) async {
    calls++;
    if (blocked != null) return blocked!.future;
    if (failAfterFirstPage && before != null) {
      return const CardioFailure(CardioFailureKind.unavailable);
    }
    if (repeatPageOnContinuation && before != null) {
      return CardioSuccess(rows.take(limit).toList());
    }
    final result =
        rows.where((row) {
          if (activityType != null && row.activityType != activityType) {
            return false;
          }
          if (ignoreBounds) return true;
          if (from != null && row.activityAt.isBefore(from)) return false;
          if (through != null && !row.activityAt.isBefore(through)) {
            return false;
          }
          if (before != null) {
            final time = row.activityAt.compareTo(before.activityAt);
            if (time != 0) return time < 0;
            return row.id.compareTo(before.id) < 0;
          }
          return true;
        }).toList()..sort((a, b) {
          final time = b.activityAt.compareTo(a.activityAt);
          return time != 0 ? time : b.id.compareTo(a.id);
        });
    return CardioSuccess(result.take(limit).toList());
  }

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Steps implements DailyStepsRepository {
  _Steps(this.rows);
  final List<DailyStepRecord> rows;
  @override
  Future<DailyStepsResult<List<DailyStepRecord>>> list({
    required DateTime from,
    required DateTime through,
    DateTime? beforeDate,
    int limit = 30,
  }) async => DailyStepsSuccess(
    (rows
            .where(
              (row) =>
                  beforeDate == null || row.calendarDate.isBefore(beforeDate),
            )
            .toList()
          ..sort((a, b) {
            final date = b.calendarDate.compareTo(a.calendarDate);
            return date != 0 ? date : b.id.compareTo(a.id);
          }))
        .take(limit)
        .toList(),
  );
  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Hydration implements HydrationEntryRepository {
  _Hydration(this.rows);
  final List<HydrationEntry> rows;
  @override
  Future<HydrationResult<List<HydrationEntry>>> listHistory({
    DateTime? from,
    DateTime? through,
    DateTime? beforeDate,
    String? beforeId,
    int limit = 30,
  }) async => HydrationSuccess(
    (rows
            .where(
              (row) =>
                  beforeDate == null ||
                  row.consumedDate.isBefore(beforeDate) ||
                  (row.consumedDate == beforeDate &&
                      beforeId != null &&
                      row.id.compareTo(beforeId) < 0),
            )
            .toList()
          ..sort((a, b) {
            final date =
                DateTime(
                  b.consumedDate.year,
                  b.consumedDate.month,
                  b.consumedDate.day,
                ).compareTo(
                  DateTime(
                    a.consumedDate.year,
                    a.consumedDate.month,
                    a.consumedDate.day,
                  ),
                );
            return date != 0 ? date : b.id.compareTo(a.id);
          }))
        .take(limit)
        .toList(),
  );
  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Meals implements MealRepository {
  _Meals(this.currentUserId, this.rows);
  @override
  final String? currentUserId;
  final List<MealEntry> rows;
  @override
  Future<MealRepositoryResult<List<MealEntry>>> listHistory({
    required DateTime from,
    required DateTime through,
    MealType? mealType,
    MealEntry? before,
    int limit = 30,
  }) async => MealRepositorySuccess(
    (rows
            .where((row) => before == null || _compareMealRows(row, before) < 0)
            .toList()
          ..sort((a, b) => _compareMealRows(b, a)))
        .take(limit)
        .toList(),
  );
  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

int _compareMealRows(MealEntry a, MealEntry b) {
  final date = a.calendarDate.compareTo(b.calendarDate);
  if (date != 0) return date;
  final created = a.createdAt.compareTo(b.createdAt);
  return created != 0 ? created : a.id.compareTo(b.id);
}

class _Weight implements WeightRecordRepository {
  _Weight(this.rows);
  final List<WeightRecord> rows;
  @override
  Future<WeightResult<List<WeightRecord>>> listHistory({
    DateTime? from,
    DateTime? through,
    DateTime? beforeDate,
    String? beforeId,
    int limit = 30,
  }) async => WeightSuccess(
    (rows
            .where(
              (row) =>
                  beforeDate == null ||
                  row.measuredOn.isBefore(beforeDate) ||
                  (row.measuredOn == beforeDate &&
                      beforeId != null &&
                      row.id.compareTo(beforeId) < 0),
            )
            .toList()
          ..sort((a, b) {
            final date = b.measuredOn.compareTo(a.measuredOn);
            return date != 0 ? date : b.id.compareTo(a.id);
          }))
        .take(limit)
        .toList(),
  );
  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _WeightGoal implements WeightGoalRepository {
  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Photos implements ProgressPhotoRepository {
  _Photos(this.rows);
  final List<ProgressPhoto> rows;
  @override
  Future<ProgressPhotoResult<ProgressPhotoPage>> page(
    ProgressPhotoFilter filter,
  ) async {
    final items =
        rows
            .where(
              (row) =>
                  (filter.from == null ||
                      !row.captureDate.isBefore(filter.from!)) &&
                  (filter.through == null ||
                      !row.captureDate.isAfter(filter.through!)),
            )
            .toList()
          ..sort((a, b) {
            final date = b.captureDate.compareTo(a.captureDate);
            return date != 0 ? date : b.id.compareTo(a.id);
          });
    return ProgressPhotoSuccess(
      ProgressPhotoPage(
        photos: items.take(filter.limit).toList(),
        hasMore: items.length > filter.limit,
        nextDate: items.length > filter.limit
            ? items[filter.limit - 1].captureDate
            : null,
        nextId: items.length > filter.limit ? items[filter.limit - 1].id : null,
      ),
    );
  }

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _PhotoStorage implements ProgressPhotoStorageRepository {
  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

WorkoutSession _workout(String id, String owner, DateTime started) =>
    WorkoutSession(
      id: id,
      ownerId: owner,
      name: 'Completed session',
      startedAt: started,
      completedAt: started.add(const Duration(minutes: 45)),
      status: WorkoutSessionStatus.completed,
    );

CardioActivity _cardio(String id, String owner, DateTime at) => CardioActivity(
  id: id,
  ownerUserId: owner,
  activityType: CardioActivityType.running,
  activityAt: at,
  durationSeconds: 1800,
  distanceKm: 5,
  caloriesBurnedKcal: 200,
  createdAt: at,
  updatedAt: at,
);

DailyStepRecord _stepsRecord(String id, String owner, DateTime date) =>
    DailyStepRecord(
      id: id,
      ownerUserId: owner,
      calendarDate: date,
      stepCount: 8000,
      source: StepRecordingSource.manual,
      createdAt: date,
      updatedAt: date,
    );

HydrationEntry _hydration(
  String id,
  String owner,
  DateTime date,
  DateTime at,
) => HydrationEntry(
  id: id,
  userId: owner,
  amountMl: 300,
  consumedDate: date,
  consumedAt: at,
  createdAt: at,
  updatedAt: at,
);

MealEntry _meal(String id, String owner, DateTime date) {
  final created = DateTime.utc(date.year, date.month, date.day, 12);
  return MealEntry(
    id: id,
    ownerUserId: owner,
    foodId: 'naan-plain',
    foodName: 'Saved naan',
    mealType: MealType.lunch,
    calendarDate: date,
    quantityGrams: 120,
    nutrition: FoodNutrition(
      caloriesKcal: 320,
      proteinG: 8,
      carbohydratesG: 60,
      fatG: 5,
    ),
    createdAt: created,
    updatedAt: created,
  );
}

WeightRecord _weightRecord(String id, String owner, DateTime date) =>
    WeightRecord(
      id: id,
      ownerUserId: owner,
      weightKg: 75,
      measuredOn: date,
      createdAt: date,
      updatedAt: date,
    );

ProgressPhoto _photo(String id, String owner, DateTime date) => ProgressPhoto(
  id: id,
  ownerUserId: owner,
  storageObjectPath: '$owner/$id.jpg',
  captureDate: date,
  createdAt: date,
  updatedAt: date,
  mimeType: 'image/jpeg',
  fileSizeBytes: 100,
  imageWidth: null,
  imageHeight: null,
  note: null,
);

String _uuid(int value) =>
    '123e4567-e89b-42d3-a456-426614174${value.toString().padLeft(3, '0')}';
