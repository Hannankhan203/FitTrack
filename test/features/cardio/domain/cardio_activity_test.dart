import 'package:fittrack/core/constants/safe_integer.dart';
import 'package:fittrack/features/cardio/domain/cardio_activity.dart';
import 'package:fittrack/features/workouts/domain/workout_models.dart';
import 'package:flutter_test/flutter_test.dart';

const activityId = '123e4567-e89b-42d3-a456-426614174001';
const ownerId = '123e4567-e89b-42d3-a456-426614174002';
const foreignOwnerId = '123e4567-e89b-42d3-a456-426614174003';
const customExerciseId = '123e4567-e89b-42d3-a456-426614174004';
final activityAt = DateTime.utc(2026, 12, 8, 9, 30);
final createdAt = DateTime.utc(2026, 12, 8, 10);

CardioActivity _activity({
  CardioActivityType type = CardioActivityType.running,
  double? distanceKm = 5.25,
  int? calories = 0,
  String? title = '  Morning run ',
  String? notes = '  Easy pace  ',
  WorkoutExerciseReference? exerciseReference,
  String? exerciseNameSnapshot,
}) => CardioActivity(
  id: activityId,
  ownerUserId: ownerId,
  activityType: type,
  activityAt: activityAt,
  durationSeconds: 1800,
  distanceKm: distanceKm,
  caloriesBurnedKcal: calories,
  title: title,
  notes: notes,
  exerciseReference: exerciseReference,
  exerciseNameSnapshot: exerciseNameSnapshot,
  createdAt: createdAt,
  updatedAt: createdAt,
);

void main() {
  test('activity serializes canonical units and round trips', () {
    final activity = _activity();
    final json = activity.toJson();
    final decoded = CardioActivity.fromJson(json);

    expect(json['activity_type_id'], 'running');
    expect(json['activity_at'], activityAt.toIso8601String());
    expect(json['duration_seconds'], 1800);
    expect(json['distance_km'], 5.25);
    expect(json['calories_burned_kcal'], 0);
    expect(json['title'], 'Morning run');
    expect(json['notes'], 'Easy pace');
    expect(decoded.activityType, CardioActivityType.running);
    expect(decoded.ownerUserId, ownerId);
    expect(decoded.caloriesBurnedKcal, 0);
  });

  test('activity type identifiers are unique and decode from stable ids', () {
    final ids = CardioActivityTypes.all.map((type) => type.id).toList();
    expect(ids, [
      'running',
      'treadmill',
      'walking',
      'outdoor_cycling',
      'stationary_cycling',
      'swimming',
      'elliptical',
      'rowing',
      'hiking',
      'stair_climbing',
      'jump_rope',
      'other',
    ]);
    expect(ids.toSet(), hasLength(ids.length));
    expect(
      CardioActivityType.fromId('stationary_cycling'),
      CardioActivityType.stationaryCycling,
    );
    expect(
      () => CardioActivityType.fromId('Stationary Cycling'),
      throwsA(isA<CardioValidationException>()),
    );
  });

  test('duration must be a positive number of integer seconds', () {
    expect(
      () => CardioActivityDraft(
        activityType: CardioActivityType.walking,
        activityAt: activityAt,
        durationSeconds: 0,
      ),
      throwsA(isA<CardioValidationException>()),
    );
    expect(
      () => CardioActivityDraft(
        activityType: CardioActivityType.walking,
        activityAt: activityAt,
        durationSeconds: -1,
      ),
      throwsA(isA<CardioValidationException>()),
    );
  });

  test('duration serialization preserves only safe JavaScript integers', () {
    final maximumDraft = CardioActivityDraft(
      activityType: CardioActivityType.walking,
      activityAt: activityAt,
      durationSeconds: maxSafeJavaScriptInteger,
    );
    expect(
      maximumDraft.toDatabaseJson()['duration_seconds'],
      maxSafeJavaScriptInteger,
    );

    final maximumActivity = CardioActivity(
      id: activityId,
      ownerUserId: ownerId,
      activityType: CardioActivityType.walking,
      activityAt: activityAt,
      durationSeconds: maxSafeJavaScriptInteger,
      createdAt: createdAt,
      updatedAt: createdAt,
    );
    expect(
      CardioActivity.fromJson(maximumActivity.toJson()).durationSeconds,
      maxSafeJavaScriptInteger,
    );

    final unsafeInteger = maxSafeJavaScriptInteger + 1;
    expect(
      () => CardioActivityDraft(
        activityType: CardioActivityType.walking,
        activityAt: activityAt,
        durationSeconds: unsafeInteger,
      ),
      throwsA(isA<CardioValidationException>()),
    );
    expect(
      () => CardioActivity(
        id: activityId,
        ownerUserId: ownerId,
        activityType: CardioActivityType.walking,
        activityAt: activityAt,
        durationSeconds: unsafeInteger,
        createdAt: createdAt,
        updatedAt: createdAt,
      ),
      throwsA(isA<CardioValidationException>()),
    );
  });

  test('distance must be finite and non-negative when supplied', () {
    for (final value in [
      -0.1,
      double.nan,
      double.infinity,
      double.negativeInfinity,
    ]) {
      expect(
        () => _activity(distanceKm: value),
        throwsA(isA<CardioValidationException>()),
      );
    }
    expect(_activity(distanceKm: 0).distanceKm, 0);
    expect(_activity(distanceKm: null).distanceKm, isNull);
  });

  test('calorie null differs from recorded zero and negative is rejected', () {
    expect(_activity(calories: null).caloriesBurnedKcal, isNull);
    expect(_activity(calories: 0).caloriesBurnedKcal, 0);
    expect(
      () => _activity(calories: -1),
      throwsA(isA<CardioValidationException>()),
    );
  });

  test('deserialization rejects a calendar date normalized by the parser', () {
    final json = _activity().toJson()..['activity_at'] = '2026-02-30T09:30:00Z';
    expect(
      () => CardioActivity.fromJson(json),
      throwsA(isA<CardioValidationException>()),
    );
  });

  test(
    'optional text is trimmed, blank becomes null, and length is bounded',
    () {
      expect(_activity(title: '   ', notes: ' ').title, isNull);
      expect(_activity(title: '  Interval session ').title, 'Interval session');
      expect(
        () => _activity(title: List.filled(101, 'x').join()),
        throwsA(isA<CardioValidationException>()),
      );
      expect(
        () => _activity(notes: List.filled(1001, 'x').join()),
        throwsA(isA<CardioValidationException>()),
      );
    },
  );

  test('draft excludes ownership and keeps nullable optional values', () {
    final draft = CardioActivityDraft(
      activityType: CardioActivityType.elliptical,
      activityAt: activityAt,
      durationSeconds: 60,
    );

    expect(draft.distanceKm, isNull);
    expect(draft.caloriesBurnedKcal, isNull);
    expect(draft.toDatabaseJson().containsKey('owner_user_id'), isFalse);
    expect(draft.toDatabaseJson()['distance_km'], isNull);
    expect(draft.toDatabaseJson()['calories_burned_kcal'], isNull);
    expect(draft.toDatabaseJson()['exercise_id'], isNull);
    expect(draft.toDatabaseJson()['exercise_source'], isNull);
    expect(draft.toDatabaseJson()['exercise_owner_id'], isNull);
    expect(draft.toDatabaseJson()['exercise_name_snapshot'], isNull);
  });

  test('legacy reference-free JSON decodes with omitted or null fields', () {
    final omitted = _activity().toJson()
      ..remove('exercise_id')
      ..remove('exercise_source')
      ..remove('exercise_owner_id')
      ..remove('exercise_name_snapshot');
    final decodedOmitted = CardioActivity.fromJson(omitted);
    expect(decodedOmitted.exerciseReference, isNull);
    expect(decodedOmitted.exerciseNameSnapshot, isNull);

    final allNull = _activity().toJson();
    expect(allNull['exercise_id'], isNull);
    expect(allNull['exercise_source'], isNull);
    expect(allNull['exercise_owner_id'], isNull);
    expect(allNull['exercise_name_snapshot'], isNull);
    final decodedNull = CardioActivity.fromJson(allNull);
    expect(decodedNull.exerciseReference, isNull);
    expect(decodedNull.exerciseNameSnapshot, isNull);
  });

  test('built-in reference and trimmed snapshot round trip', () {
    final reference = WorkoutExerciseReference(
      exerciseId: 'jump_rope',
      isCustom: false,
    );
    final activity = _activity(
      type: CardioActivityType.jumpRope,
      exerciseReference: reference,
      exerciseNameSnapshot: '  Jump Rope  ',
    );
    final json = activity.toJson();
    expect(json['exercise_id'], 'jump_rope');
    expect(json['exercise_source'], 'built_in');
    expect(json['exercise_owner_id'], isNull);
    expect(json['exercise_name_snapshot'], 'Jump Rope');

    final decoded = CardioActivity.fromJson(json);
    expect(decoded.exerciseReference?.exerciseId, 'jump_rope');
    expect(decoded.exerciseReference?.isCustom, isFalse);
    expect(decoded.exerciseReference?.ownerUserId, isNull);
    expect(decoded.exerciseNameSnapshot, 'Jump Rope');
  });

  test('custom reference requires matching owner and round trips', () {
    final reference = WorkoutExerciseReference(
      exerciseId: customExerciseId,
      isCustom: true,
      ownerUserId: ownerId,
    );
    final activity = _activity(
      type: CardioActivityType.other,
      exerciseReference: reference,
      exerciseNameSnapshot: '  Trail Sprint  ',
    );
    final json = activity.toJson();
    expect(json['activity_type_id'], 'other');
    expect(json['exercise_id'], customExerciseId);
    expect(json['exercise_source'], 'custom');
    expect(json['exercise_owner_id'], ownerId);
    expect(json['exercise_name_snapshot'], 'Trail Sprint');

    final decoded = CardioActivity.fromJson(json);
    expect(decoded.activityType, CardioActivityType.other);
    expect(decoded.exerciseReference?.exerciseId, customExerciseId);
    expect(decoded.exerciseReference?.isCustom, isTrue);
    expect(decoded.exerciseReference?.ownerUserId, ownerId);
    expect(decoded.exerciseNameSnapshot, 'Trail Sprint');

    expect(
      () => _activity(
        type: CardioActivityType.other,
        exerciseReference: WorkoutExerciseReference(
          exerciseId: customExerciseId,
          isCustom: true,
          ownerUserId: foreignOwnerId,
        ),
        exerciseNameSnapshot: 'Foreign Sprint',
      ),
      throwsA(isA<CardioValidationException>()),
    );
  });

  test('CardioActivityType.other remains valid when unlinked', () {
    final activity = _activity(type: CardioActivityType.other);
    final decoded = CardioActivity.fromJson(activity.toJson());
    expect(decoded.activityType, CardioActivityType.other);
    expect(decoded.exerciseReference, isNull);
    expect(decoded.exerciseNameSnapshot, isNull);
  });

  test('invalid and incomplete exercise references are rejected', () {
    final builtIn = WorkoutExerciseReference(
      exerciseId: 'jump_rope',
      isCustom: false,
    );
    expect(
      () => _activity(exerciseReference: builtIn, exerciseNameSnapshot: null),
      throwsA(isA<CardioValidationException>()),
    );
    expect(
      () => _activity(exerciseReference: builtIn, exerciseNameSnapshot: '   '),
      throwsA(isA<CardioValidationException>()),
    );
    expect(
      () => _activity(
        exerciseReference: builtIn,
        exerciseNameSnapshot: List.filled(101, 'a').join(),
      ),
      throwsA(isA<CardioValidationException>()),
    );
    expect(
      () => _activity(
        exerciseReference: null,
        exerciseNameSnapshot: 'Orphan snapshot',
      ),
      throwsA(isA<CardioValidationException>()),
    );

    final base = _activity().toJson();
    final invalidPayloads = <Map<String, dynamic>>[
      {...base, 'exercise_id': 'jump_rope'},
      {
        ...base,
        'exercise_id': 'jump_rope',
        'exercise_source': 'built_in',
        'exercise_name_snapshot': null,
      },
      {
        ...base,
        'exercise_id': 'jump_rope',
        'exercise_source': 'unknown',
        'exercise_name_snapshot': 'Jump Rope',
      },
      {
        ...base,
        'exercise_id': 'jump_rope',
        'exercise_source': 'built_in',
        'exercise_owner_id': ownerId,
        'exercise_name_snapshot': 'Jump Rope',
      },
      {
        ...base,
        'exercise_id': customExerciseId,
        'exercise_source': 'custom',
        'exercise_owner_id': null,
        'exercise_name_snapshot': 'Custom Cardio',
      },
      {
        ...base,
        'exercise_id': customExerciseId,
        'exercise_source': 'custom',
        'exercise_owner_id': foreignOwnerId,
        'exercise_name_snapshot': 'Custom Cardio',
      },
      {
        ...base,
        'exercise_id': 'jump_rope',
        'exercise_source': 'built_in',
        'exercise_name_snapshot': 123,
      },
      {...base, 'exercise_name_snapshot': 'Only snapshot'},
    ];
    for (final payload in invalidPayloads) {
      expect(
        () => CardioActivity.fromJson(payload),
        throwsA(isA<CardioValidationException>()),
      );
    }
  });
}
