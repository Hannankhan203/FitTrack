import 'package:fittrack/core/constants/safe_integer.dart';
import 'package:fittrack/features/cardio/domain/cardio_activity.dart';
import 'package:flutter_test/flutter_test.dart';

const activityId = '123e4567-e89b-42d3-a456-426614174001';
const ownerId = '123e4567-e89b-42d3-a456-426614174002';
final activityAt = DateTime.utc(2026, 12, 8, 9, 30);
final createdAt = DateTime.utc(2026, 12, 8, 10);

CardioActivity _activity({
  CardioActivityType type = CardioActivityType.running,
  double? distanceKm = 5.25,
  int? calories = 0,
  String? title = '  Morning run ',
  String? notes = '  Easy pace  ',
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
  });
}
