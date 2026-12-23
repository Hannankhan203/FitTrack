import 'package:fittrack/features/cardio/data/cardio_activity_gateway.dart';
import 'package:fittrack/features/cardio/data/supabase_cardio_activity_repository.dart';
import 'package:fittrack/features/cardio/domain/cardio_activity.dart';
import 'package:fittrack/features/cardio/domain/cardio_activity_repository.dart';
import 'package:fittrack/features/cardio/domain/cardio_analytics.dart';
import 'package:fittrack/features/workouts/domain/workout_models.dart';
import 'package:flutter_test/flutter_test.dart';

const ownerId = '123e4567-e89b-42d3-a456-426614174010';
const foreignId = '123e4567-e89b-42d3-a456-426614174011';
const activityId = '123e4567-e89b-42d3-a456-426614174012';
const anotherId = '123e4567-e89b-42d3-a456-426614174013';
const customExerciseId = '123e4567-e89b-42d3-a456-426614174015';
final now = DateTime.utc(2026, 12, 8, 12);

class _FakeGateway implements CardioActivityGateway {
  @override
  String? authenticatedUserId = ownerId;
  final rows = <String, CardioDataRow>{};
  final ownerArguments = <String>[];
  int insertCalls = 0;
  String? lastInsertedOwnerId;
  CardioDataRow? lastInsertedValues;
  CardioDataRow? insertResponseOverride;
  CardioDataRow? aggregateResult;
  Object? failure;
  bool switchUserAfterNextCall = false;

  void _before(String userId) {
    ownerArguments.add(userId);
    final error = failure;
    if (error != null) throw error;
  }

  void _after() {
    if (switchUserAfterNextCall) {
      authenticatedUserId = foreignId;
      switchUserAfterNextCall = false;
    }
  }

  CardioDataRow _persist(String userId, String id, CardioDataRow values) => {
    ...values,
    'id': id,
    'owner_user_id': userId,
    'created_at': now.toIso8601String(),
    'updated_at': now.toIso8601String(),
  };

  @override
  Future<CardioDataRow> insertOwned(
    String ownerId,
    CardioDataRow values,
  ) async {
    insertCalls++;
    lastInsertedOwnerId = ownerId;
    lastInsertedValues = Map.of(values);
    _before(ownerId);
    final override = insertResponseOverride;
    if (override != null) {
      _after();
      return Map.of(override);
    }
    final row = _persist(ownerId, activityId, values);
    rows[activityId] = row;
    _after();
    return Map.of(row);
  }

  @override
  Future<CardioDataRow?> selectOwned(String ownerId, String id) async {
    _before(ownerId);
    final row = rows[id];
    _after();
    return row?['owner_user_id'] == ownerId ? Map.of(row!) : null;
  }

  @override
  Future<CardioDataRow?> updateOwned(
    String ownerId,
    String id,
    CardioDataRow values,
  ) async {
    _before(ownerId);
    final current = rows[id];
    if (current == null || current['owner_user_id'] != ownerId) {
      _after();
      return null;
    }
    final updated = {
      ...current,
      ...values,
      'updated_at': now.add(const Duration(minutes: 1)).toIso8601String(),
    };
    rows[id] = updated;
    _after();
    return Map.of(updated);
  }

  @override
  Future<bool> deleteOwned(String ownerId, String id) async {
    _before(ownerId);
    final owned = rows[id]?['owner_user_id'] == ownerId;
    if (owned) rows.remove(id);
    _after();
    return owned;
  }

  @override
  Future<CardioDataRow> aggregateOwned(
    String ownerId, {
    DateTime? from,
    DateTime? through,
  }) async {
    _before(ownerId);
    _after();
    return aggregateResult ??
        {
          'activity_count': 1,
          'duration_seconds': 120,
          'distance_recorded_count': 1,
          'distance_value': 0,
          'calories_recorded_count': 0,
          'calories_value': 0,
          'by_type': [
            {
              'activity_type_id': 'running',
              'activity_count': 1,
              'duration_seconds': 120,
              'distance_recorded_count': 1,
              'distance_value': 0,
              'calories_recorded_count': 0,
              'calories_value': 0,
            },
          ],
        };
  }

  @override
  Future<List<CardioDataRow>> selectPage(
    String ownerId, {
    CardioActivityType? activityType,
    DateTime? from,
    DateTime? through,
    DateTime? before,
    String? beforeId,
    required int limit,
  }) async {
    _before(ownerId);
    final records =
        rows.values.where((row) => row['owner_user_id'] == ownerId).where((
          row,
        ) {
          if (activityType != null &&
              row['activity_type_id'] != activityType.id) {
            return false;
          }
          final date = DateTime.parse(row['activity_at'] as String).toUtc();
          if (from != null && date.isBefore(from.toUtc())) return false;
          if (through != null && !date.isBefore(through.toUtc())) return false;
          if (before != null && beforeId != null) {
            if (date.isAfter(before.toUtc())) return false;
            if (date.isAtSameMomentAs(before.toUtc()) &&
                (row['id'] as String).compareTo(beforeId) >= 0) {
              return false;
            }
          }
          return true;
        }).toList()..sort((a, b) {
          final date = DateTime.parse(b['activity_at'] as String)
              .compareTo(DateTime.parse(a['activity_at'] as String));
          return date != 0
              ? date
              : (b['id'] as String).compareTo(a['id'] as String);
        });
    _after();
    return records.take(limit).map(Map<String, dynamic>.of).toList();
  }
}

CardioActivityDraft _draft({
  CardioActivityType type = CardioActivityType.running,
  DateTime? date,
  String? title,
  int calories = 0,
  WorkoutExerciseReference? exerciseReference,
  String? exerciseNameSnapshot,
}) => CardioActivityDraft(
  activityType: type,
  activityAt: date ?? now,
  durationSeconds: 1200,
  distanceKm: 3.5,
  caloriesBurnedKcal: calories,
  title: title,
  exerciseReference: exerciseReference,
  exerciseNameSnapshot: exerciseNameSnapshot,
);

void main() {
  late _FakeGateway gateway;
  late SupabaseCardioActivityRepository repository;

  setUp(() {
    gateway = _FakeGateway();
    repository = SupabaseCardioActivityRepository(gateway);
  });

  test('create, get, update and delete use session ownership', () async {
    final created = await repository.create(_draft(title: 'First entry'));
    expect(created, isA<CardioSuccess<CardioActivity>>());
    final value = (created as CardioSuccess<CardioActivity>).value;
    expect(value.ownerUserId, ownerId);
    expect(gateway.rows[activityId]?['owner_user_id'], ownerId);

    final loaded = await repository.get(value.id);
    expect((loaded as CardioSuccess<CardioActivity?>).value?.id, activityId);
    final updated = await repository.update(
      value.id,
      _draft(type: CardioActivityType.walking, title: 'Updated'),
    );
    expect(
      (updated as CardioSuccess<CardioActivity>).value.activityType,
      CardioActivityType.walking,
    );
    expect(await repository.delete(value.id), isA<CardioSuccess<void>>());
    expect(gateway.rows, isEmpty);
    expect(gateway.ownerArguments, everyElement(ownerId));
  });

  test('missing and foreign-owned records do not leak', () async {
    expect(
      (await repository.get(
        activityId,
      ) as CardioSuccess<CardioActivity?>).value,
      isNull,
    );
    gateway.rows[activityId] = {
      ..._draft().toDatabaseJson(),
      'id': activityId,
      'owner_user_id': foreignId,
      'created_at': now.toIso8601String(),
      'updated_at': now.toIso8601String(),
    };
    expect(
      (await repository.get(
        activityId,
      ) as CardioSuccess<CardioActivity?>).value,
      isNull,
    );
    expect(
      (await repository.update(activityId, _draft()) as CardioFailure).kind,
      CardioFailureKind.notFound,
    );
    expect(
      (await repository.delete(activityId) as CardioFailure).kind,
      CardioFailureKind.notFound,
    );
  });

  test(
    'date-bounded list is newest first and stable across equal times',
    () async {
      gateway.rows[activityId] = gateway._persist(
        ownerId,
        activityId,
        _draft().toDatabaseJson(),
      );
      gateway.rows[anotherId] = gateway._persist(
        ownerId,
        anotherId,
        _draft().toDatabaseJson(),
      );
      gateway.rows['123e4567-e89b-42d3-a456-426614174014'] = gateway._persist(
        foreignId,
        '123e4567-e89b-42d3-a456-426614174014',
        _draft(date: now.add(const Duration(days: 1))).toDatabaseJson(),
      );

      final result = await repository.list(
        from: now.subtract(const Duration(days: 1)),
        through: now.add(const Duration(days: 1)),
        limit: 10,
      );

      final values = (result as CardioSuccess<List<CardioActivity>>).value;
      expect(values.map((entry) => entry.ownerUserId), everyElement(ownerId));
      expect(values.map((entry) => entry.id), [anotherId, activityId]);
    },
  );

  test(
    'activity type filters are passed through and exclude other types',
    () async {
      gateway.rows[activityId] = gateway._persist(
        ownerId,
        activityId,
        _draft().toDatabaseJson(),
      );
      gateway.rows[anotherId] = gateway._persist(
        ownerId,
        anotherId,
        _draft(type: CardioActivityType.walking).toDatabaseJson(),
      );

      final result = await repository.list(
        activityType: CardioActivityType.walking,
      );
      final values = (result as CardioSuccess<List<CardioActivity>>).value;
      expect(values.map((entry) => entry.id), [anotherId]);
      expect(values.single.activityType, CardioActivityType.walking);
    },
  );

  test('invalid cursor and range return typed validation failures', () async {
    final foreign = CardioActivity(
      id: activityId,
      ownerUserId: foreignId,
      activityType: CardioActivityType.walking,
      activityAt: now,
      durationSeconds: 60,
      createdAt: now,
      updatedAt: now,
    );
    expect(
      (await repository.list(before: foreign) as CardioFailure).kind,
      CardioFailureKind.ownershipMismatch,
    );
    expect(
      (await repository.list(from: now, through: now) as CardioFailure).kind,
      CardioFailureKind.invalidData,
    );
    expect(
      (await repository.list(limit: 101) as CardioFailure).kind,
      CardioFailureKind.invalidData,
    );
  });

  test(
    'analytics uses authenticated owner and decodes nullable metrics safely',
    () async {
      gateway.aggregateResult = {
        'activity_count': 2,
        'duration_seconds': 900,
        'distance_recorded_count': 1,
        'distance_value': 0,
        'calories_recorded_count': 2,
        'calories_value': 0,
        'by_type': [
          {
            'activity_type_id': 'running',
            'activity_count': 2,
            'duration_seconds': 900,
            'distance_recorded_count': 1,
            'distance_value': 0,
            'calories_recorded_count': 2,
            'calories_value': 0,
          },
        ],
      };
      final result = await repository.analytics(
        from: now.subtract(const Duration(days: 7)),
        through: now,
      );
      expect(result, isA<CardioSuccess>());
      final value = (result as CardioSuccess<CardioAnalytics>).value;
      expect(value.activityCount, 2);
      expect(value.durationSeconds, 900);
      expect(value.distance.value, 0);
      expect(value.distance.recordedCount, 1);
      expect(value.distance.isCompleteFor(2), isFalse);
      expect(value.calories.recordedCount, 2);
      expect(gateway.ownerArguments.last, ownerId);
    },
  );

  test('invalid analytics payload and session changes are sanitized', () async {
    gateway.aggregateResult = {
      'activity_count': 2,
      'duration_seconds': 1,
      'distance_recorded_count': 3,
      'distance_value': 2,
      'calories_recorded_count': 0,
      'calories_value': 0,
      'by_type': [],
    };
    expect(
      (await repository.analytics() as CardioFailure).kind,
      CardioFailureKind.invalidData,
    );
    gateway.switchUserAfterNextCall = true;
    expect(
      (await repository.analytics() as CardioFailure).kind,
      CardioFailureKind.ownershipMismatch,
    );
  });

  test(
    'gateway errors remain typed and raw messages are not exposed',
    () async {
      gateway.failure = const CardioGatewayException(
        CardioGatewayFailureKind.permissionDenied,
      );
      expect(
        (await repository.create(_draft()) as CardioFailure).kind,
        CardioFailureKind.permissionDenied,
      );
      gateway.failure = const CardioGatewayException(
        CardioGatewayFailureKind.unavailable,
      );
      expect(
        (await repository.list() as CardioFailure).kind,
        CardioFailureKind.unavailable,
      );
    },
  );

  test('session change during an async write rejects the result', () async {
    gateway.switchUserAfterNextCall = true;
    expect(
      (await repository.create(_draft()) as CardioFailure).kind,
      CardioFailureKind.ownershipMismatch,
    );
  });

  test('unauthenticated operations fail without gateway calls', () async {
    gateway.authenticatedUserId = null;
    expect(
      (await repository.list() as CardioFailure).kind,
      CardioFailureKind.unauthenticated,
    );
    expect(gateway.ownerArguments, isEmpty);
  });

  test('legacy rows without reference columns remain readable', () async {
    gateway.rows[activityId] = {
      'id': activityId,
      'owner_user_id': ownerId,
      'activity_type_id': 'other',
      'activity_at': now.toIso8601String(),
      'duration_seconds': 900,
      'distance_km': null,
      'calories_burned_kcal': null,
      'title': 'Quick log',
      'notes': null,
      'created_at': now.toIso8601String(),
      'updated_at': now.toIso8601String(),
    };
    final result = await repository.get(activityId);
    final activity = (result as CardioSuccess<CardioActivity?>).value!;
    expect(activity.activityType, CardioActivityType.other);
    expect(activity.exerciseReference, isNull);
    expect(activity.exerciseNameSnapshot, isNull);
  });

  test(
    'creates, retrieves, replaces, and clears built-in and custom references',
    () async {
      final builtInRef = WorkoutExerciseReference(
        exerciseId: 'stationary_bike',
        isCustom: false,
      );
      final customRef = WorkoutExerciseReference(
        exerciseId: customExerciseId,
        isCustom: true,
        ownerUserId: ownerId,
      );

      final createdBuiltIn = await repository.create(
        _draft(
          type: CardioActivityType.stationaryCycling,
          exerciseReference: builtInRef,
          exerciseNameSnapshot: 'Stationary Bike',
        ),
      );
      final builtInActivity =
          (createdBuiltIn as CardioSuccess<CardioActivity>).value;
      expect(builtInActivity.exerciseReference?.exerciseId, 'stationary_bike');
      expect(builtInActivity.exerciseReference?.isCustom, isFalse);
      expect(builtInActivity.exerciseNameSnapshot, 'Stationary Bike');
      expect(gateway.rows[activityId]?['exercise_source'], 'built_in');
      expect(gateway.rows[activityId]?['exercise_owner_id'], isNull);

      final updatedCustom = await repository.update(
        builtInActivity.id,
        _draft(
          type: CardioActivityType.other,
          exerciseReference: customRef,
          exerciseNameSnapshot: 'Assault Bike Sprint',
        ),
      );
      final customActivity =
          (updatedCustom as CardioSuccess<CardioActivity>).value;
      expect(customActivity.activityType, CardioActivityType.other);
      expect(customActivity.exerciseReference?.exerciseId, customExerciseId);
      expect(customActivity.exerciseReference?.isCustom, isTrue);
      expect(customActivity.exerciseReference?.ownerUserId, ownerId);
      expect(customActivity.exerciseNameSnapshot, 'Assault Bike Sprint');

      // Historical custom-linked rows stay readable without querying custom_exercises.
      final loadedCustom = (await repository.get(
        customActivity.id,
      ) as CardioSuccess<CardioActivity?>).value!;
      expect(loadedCustom.exerciseReference?.exerciseId, customExerciseId);
      expect(loadedCustom.exerciseNameSnapshot, 'Assault Bike Sprint');

      final preservedCustom = await repository.update(
        customActivity.id,
        _draft(
          type: CardioActivityType.other,
          title: 'Edited title',
          exerciseReference: customRef,
          exerciseNameSnapshot: 'Assault Bike Sprint',
        ),
      );
      expect(
        (preservedCustom as CardioSuccess<CardioActivity>)
            .value
            .exerciseNameSnapshot,
        'Assault Bike Sprint',
      );

      final cleared = await repository.update(
        customActivity.id,
        _draft(type: CardioActivityType.other),
      );
      final clearedActivity = (cleared as CardioSuccess<CardioActivity>).value;
      expect(clearedActivity.exerciseReference, isNull);
      expect(clearedActivity.exerciseNameSnapshot, isNull);
      expect(gateway.rows[activityId]?['exercise_id'], isNull);
      expect(gateway.rows[activityId]?['exercise_source'], isNull);
      expect(gateway.rows[activityId]?['exercise_owner_id'], isNull);
      expect(gateway.rows[activityId]?['exercise_name_snapshot'], isNull);
    },
  );

  test('rejects foreign custom ownership before gateway writes', () async {
    final foreignRef = WorkoutExerciseReference(
      exerciseId: customExerciseId,
      isCustom: true,
      ownerUserId: foreignId,
    );
    final createFailure = await repository.create(
      _draft(
        type: CardioActivityType.other,
        exerciseReference: foreignRef,
        exerciseNameSnapshot: 'Foreign Cardio',
      ),
    );
    expect(
      (createFailure as CardioFailure).kind,
      CardioFailureKind.ownershipMismatch,
    );
    expect(gateway.ownerArguments, isEmpty);

    gateway.rows[activityId] = gateway._persist(
      ownerId,
      activityId,
      _draft().toDatabaseJson(),
    );
    final updateFailure = await repository.update(
      activityId,
      _draft(
        type: CardioActivityType.other,
        exerciseReference: foreignRef,
        exerciseNameSnapshot: 'Foreign Cardio',
      ),
    );
    expect(
      (updateFailure as CardioFailure).kind,
      CardioFailureKind.ownershipMismatch,
    );
    expect(gateway.ownerArguments, isEmpty);
  });

  test(
    'rejects unknown and non-cardio built-in references on write and read',
    () async {
      final unknownBuiltIn = WorkoutExerciseReference(
        exerciseId: 'unknown_cardio_move',
        isCustom: false,
      );
      final strengthBuiltIn = WorkoutExerciseReference(
        exerciseId: 'barbell_bench_press',
        isCustom: false,
      );

      expect(
        (await repository.create(
          _draft(
            type: CardioActivityType.other,
            exerciseReference: unknownBuiltIn,
            exerciseNameSnapshot: 'Unknown',
          ),
        ) as CardioFailure).kind,
        CardioFailureKind.invalidData,
      );
      expect(
        (await repository.create(
          _draft(
            type: CardioActivityType.other,
            exerciseReference: strengthBuiltIn,
            exerciseNameSnapshot: 'Barbell Bench Press',
          ),
        ) as CardioFailure).kind,
        CardioFailureKind.invalidData,
      );
      expect(gateway.ownerArguments, isEmpty);

      gateway.rows[activityId] = {
        ..._draft(
          type: CardioActivityType.other,
          exerciseReference: strengthBuiltIn,
          exerciseNameSnapshot: 'Barbell Bench Press',
        ).toDatabaseJson(),
        'id': activityId,
        'owner_user_id': ownerId,
        'created_at': now.toIso8601String(),
        'updated_at': now.toIso8601String(),
      };
      expect(
        (await repository.get(activityId) as CardioFailure).kind,
        CardioFailureKind.invalidData,
      );
    },
  );

  test('maps database rejection of invalid custom reference cleanly', () async {
    final customRef = WorkoutExerciseReference(
      exerciseId: customExerciseId,
      isCustom: true,
      ownerUserId: ownerId,
    );
    gateway.failure = const CardioGatewayException(
      CardioGatewayFailureKind.invalidData,
    );
    expect(
      (await repository.create(
        _draft(
          type: CardioActivityType.other,
          exerciseReference: customRef,
          exerciseNameSnapshot: 'Non-cardio Custom',
        ),
      ) as CardioFailure).kind,
      CardioFailureKind.invalidData,
    );
  });

  test(
    'stationary bike 10 min / 20 kcal / 2 km sends exact cardio_activities insert payload',
    () async {
      final draft = CardioActivityDraft(
        activityType: CardioActivityType.stationaryCycling,
        activityAt: now,
        durationSeconds: 600,
        distanceKm: 2,
        caloriesBurnedKcal: 20,
        exerciseReference: WorkoutExerciseReference(
          exerciseId: 'stationary_bike',
          isCustom: false,
        ),
        exerciseNameSnapshot: 'Stationary Bike',
      );

      final result = await repository.create(draft);
      expect(result, isA<CardioSuccess<CardioActivity>>());
      expect(gateway.insertCalls, 1);
      expect(gateway.lastInsertedOwnerId, ownerId);
      expect(gateway.lastInsertedValues, {
        'activity_type_id': 'stationary_cycling',
        'title': null,
        'activity_at': now.toIso8601String(),
        'duration_seconds': 600,
        'distance_km': 2.0,
        'calories_burned_kcal': 20,
        'notes': null,
        'exercise_id': 'stationary_bike',
        'exercise_source': 'built_in',
        'exercise_owner_id': null,
        'exercise_name_snapshot': 'Stationary Bike',
      });

      final saved = (result as CardioSuccess<CardioActivity>).value;
      expect(saved.activityType, CardioActivityType.stationaryCycling);
      expect(saved.durationSeconds, 600);
      expect(saved.distanceKm, 2.0);
      expect(saved.caloriesBurnedKcal, 20);
      expect(saved.exerciseReference?.exerciseId, 'stationary_bike');
      expect(saved.exerciseReference?.isCustom, isFalse);
      expect(saved.exerciseReference?.ownerUserId, isNull);
      expect(saved.exerciseNameSnapshot, 'Stationary Bike');
    },
  );

  test(
    'decodeCardioActivityRow accepts single object and one-element array responses',
    () {
      final row = <String, dynamic>{
        'id': activityId,
        'owner_user_id': ownerId,
        'activity_type_id': 'stationary_cycling',
        'duration_seconds': 600,
        'distance_km': 2.0,
        'calories_burned_kcal': 20,
      };

      expect(
        SupabaseCardioActivityGateway.decodeCardioActivityRow(row),
        equals(row),
      );
      expect(
        SupabaseCardioActivityGateway.decodeCardioActivityRow([row]),
        equals(row),
      );
    },
  );

  test(
    'decodeCardioActivityRow rejects empty, multi-element, null, and malformed payloads with invalidData',
    () {
      final row = <String, dynamic>{'id': activityId, 'owner_user_id': ownerId};
      final invalidPayloads = <Object?>[
        null,
        const <Object?>[],
        <Object?>[row, row],
        'unexpected',
        42,
        const <Object?>[null],
        const <Object?>['unexpected'],
        <Object?, Object?>{1: 'non-string-key'},
        <Object?>[
          <Object?, Object?>{1: 'non-string-key'},
        ],
      ];

      for (final payload in invalidPayloads) {
        expect(
          () => SupabaseCardioActivityGateway.decodeCardioActivityRow(payload),
          throwsA(
            isA<CardioGatewayException>().having(
              (error) => error.kind,
              'failure kind',
              CardioGatewayFailureKind.invalidData,
            ),
          ),
        );
      }
    },
  );

  test(
    'mapPostgrestCode maps known SQL errors and keeps schema-cache codes unavailable',
    () {
      expect(
        SupabaseCardioActivityGateway.mapPostgrestCode('42501'),
        CardioGatewayFailureKind.permissionDenied,
      );
      expect(
        SupabaseCardioActivityGateway.mapPostgrestCode('23505'),
        CardioGatewayFailureKind.conflict,
      );
      expect(
        SupabaseCardioActivityGateway.mapPostgrestCode('23503'),
        CardioGatewayFailureKind.notFound,
      );
      expect(
        SupabaseCardioActivityGateway.mapPostgrestCode('22P02'),
        CardioGatewayFailureKind.invalidData,
      );
      expect(
        SupabaseCardioActivityGateway.mapPostgrestCode('23514'),
        CardioGatewayFailureKind.invalidData,
      );
      expect(
        SupabaseCardioActivityGateway.mapPostgrestCode('PGRST204'),
        CardioGatewayFailureKind.unavailable,
      );
      expect(
        SupabaseCardioActivityGateway.mapPostgrestCode('PGRST205'),
        CardioGatewayFailureKind.unavailable,
      );
      expect(
        SupabaseCardioActivityGateway.mapPostgrestCode('PGRST116'),
        CardioGatewayFailureKind.unavailable,
      );
      expect(
        SupabaseCardioActivityGateway.mapPostgrestCode('42703'),
        CardioGatewayFailureKind.unavailable,
      );
      expect(
        SupabaseCardioActivityGateway.mapPostgrestCode('42P01'),
        CardioGatewayFailureKind.unavailable,
      );
      expect(
        SupabaseCardioActivityGateway.mapPostgrestCode('57014'),
        CardioGatewayFailureKind.unavailable,
      );
      expect(
        SupabaseCardioActivityGateway.mapPostgrestCode(null),
        CardioGatewayFailureKind.unavailable,
      );
    },
  );

  test(
    'malformed returned row fails as invalidData and insert failure does not retry',
    () async {
      final draft = CardioActivityDraft(
        activityType: CardioActivityType.stationaryCycling,
        activityAt: now,
        durationSeconds: 600,
        distanceKm: 2,
        caloriesBurnedKcal: 20,
        exerciseReference: WorkoutExerciseReference(
          exerciseId: 'stationary_bike',
          isCustom: false,
        ),
        exerciseNameSnapshot: 'Stationary Bike',
      );

      gateway.insertResponseOverride = {'id': activityId};
      final malformed = await repository.create(draft);
      expect(malformed, isA<CardioFailure<CardioActivity>>());
      expect(
        (malformed as CardioFailure<CardioActivity>).kind,
        CardioFailureKind.invalidData,
      );
      expect(gateway.insertCalls, 1);

      gateway.insertResponseOverride = null;
      gateway.failure = const CardioGatewayException(
        CardioGatewayFailureKind.unavailable,
      );
      final unavailable = await repository.create(draft);
      expect(unavailable, isA<CardioFailure<CardioActivity>>());
      expect(
        (unavailable as CardioFailure<CardioActivity>).kind,
        CardioFailureKind.unavailable,
      );
      expect(gateway.insertCalls, 2);
      expect(gateway.rows, isEmpty);
    },
  );

  test(
    'accepts mixed-case owner UUIDs and maps StateError gateway throws to unexpected',
    () async {
      final draft = CardioActivityDraft(
        activityType: CardioActivityType.stationaryCycling,
        activityAt: now,
        durationSeconds: 600,
        distanceKm: 2,
        caloriesBurnedKcal: 20,
        exerciseReference: WorkoutExerciseReference(
          exerciseId: 'stationary_bike',
          isCustom: false,
        ),
        exerciseNameSnapshot: 'Stationary Bike',
      );
      gateway.authenticatedUserId = ownerId.toUpperCase();
      gateway.insertResponseOverride = {
        ...draft.toDatabaseJson(ownerId),
        'id': activityId,
        'owner_user_id': ownerId,
        'created_at': now.toIso8601String(),
        'updated_at': now.toIso8601String(),
      };

      final created = await repository.create(draft);
      expect(created, isA<CardioSuccess<CardioActivity>>());

      gateway.insertResponseOverride = null;
      gateway.failure = StateError('unexpected cardio driver error');
      final failed = await repository.create(draft);
      expect(failed, isA<CardioFailure<CardioActivity>>());
      expect(
        (failed as CardioFailure<CardioActivity>).kind,
        CardioFailureKind.unexpected,
      );
      expect(gateway.insertCalls, 2);
    },
  );
}
