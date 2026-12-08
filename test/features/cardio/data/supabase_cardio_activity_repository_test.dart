import 'package:fittrack/features/cardio/data/cardio_activity_gateway.dart';
import 'package:fittrack/features/cardio/data/supabase_cardio_activity_repository.dart';
import 'package:fittrack/features/cardio/domain/cardio_activity.dart';
import 'package:fittrack/features/cardio/domain/cardio_activity_repository.dart';
import 'package:fittrack/features/cardio/domain/cardio_analytics.dart';
import 'package:flutter_test/flutter_test.dart';

const ownerId = '123e4567-e89b-42d3-a456-426614174010';
const foreignId = '123e4567-e89b-42d3-a456-426614174011';
const activityId = '123e4567-e89b-42d3-a456-426614174012';
const anotherId = '123e4567-e89b-42d3-a456-426614174013';
final now = DateTime.utc(2026, 12, 8, 12);

class _FakeGateway implements CardioActivityGateway {
  @override
  String? authenticatedUserId = ownerId;
  final rows = <String, CardioDataRow>{};
  final ownerArguments = <String>[];
  CardioDataRow? aggregateResult;
  CardioGatewayException? failure;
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
    _before(ownerId);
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
}) => CardioActivityDraft(
  activityType: type,
  activityAt: date ?? now,
  durationSeconds: 1200,
  distanceKm: 3.5,
  caloriesBurnedKcal: calories,
  title: title,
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
}
