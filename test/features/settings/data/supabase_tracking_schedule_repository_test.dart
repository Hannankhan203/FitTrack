import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/features/progress/domain/tracking_schedule.dart';
import 'package:fittrack/features/settings/data/supabase_tracking_schedule_repository.dart';
import 'package:fittrack/features/settings/data/tracking_schedule_gateway.dart';
import 'package:fittrack/features/settings/domain/tracking_schedule_preference.dart';

void main() {
  const userA = '123e4567-e89b-42d3-a456-426614174001';
  const userB = '123e4567-e89b-42d3-a456-426614174002';

  group('SupabaseTrackingScheduleRepository', () {
    test('returns unconfigured history when user has no stored rows', () async {
      final gateway = _FakeTrackingScheduleGateway(userId: userA);
      addTearDown(gateway.dispose);
      final repository = SupabaseTrackingScheduleRepository(gateway);

      final result = await repository.loadHistory();
      expect(result, isA<TrackingScheduleSuccess<TrackingScheduleHistory>>());
      final history =
          (result as TrackingScheduleSuccess<TrackingScheduleHistory>).value;
      for (final category in TrackingScheduleCategory.values) {
        expect(history.entriesFor(category), isEmpty);
        expect(
          history.resolveForDate(category, DateTime.utc(2026, 12, 28)),
          const UnconfiguredTrackingSchedule(),
        );
      }
    });

    test('saves and loads all three schedule types independently', () async {
      final gateway = _FakeTrackingScheduleGateway(userId: userA);
      addTearDown(gateway.dispose);
      final repository = SupabaseTrackingScheduleRepository(gateway);
      final effective = DateTime.utc(2026, 12, 28);

      final training = await repository.savePreference(
        category: TrackingScheduleCategory.training,
        schedule: FixedWeekdaysTrackingSchedule(
          weekdays: const {1, 3, 5},
          effectiveFrom: effective,
        ),
        effectiveFrom: effective,
      );
      final nutrition = await repository.savePreference(
        category: TrackingScheduleCategory.nutrition,
        schedule: FlexibleWeeklyTrackingSchedule(
          daysPerWeek: 6,
          effectiveFrom: effective,
        ),
        effectiveFrom: effective,
      );
      final steps = await repository.savePreference(
        category: TrackingScheduleCategory.steps,
        schedule: UnconfiguredTrackingSchedule.fromDate(effective),
        effectiveFrom: effective,
      );

      expect(training, isA<TrackingScheduleSuccess<TrackingScheduleEntry>>());
      expect(nutrition, isA<TrackingScheduleSuccess<TrackingScheduleEntry>>());
      expect(steps, isA<TrackingScheduleSuccess<TrackingScheduleEntry>>());

      final loaded = await repository.loadHistory();
      final history =
          (loaded as TrackingScheduleSuccess<TrackingScheduleHistory>).value;
      expect(
        history.resolveForDate(TrackingScheduleCategory.training, effective),
        FixedWeekdaysTrackingSchedule(
          weekdays: const {1, 3, 5},
          effectiveFrom: effective,
        ),
      );
      expect(
        history.resolveForDate(TrackingScheduleCategory.nutrition, effective),
        FlexibleWeeklyTrackingSchedule(
          daysPerWeek: 6,
          effectiveFrom: effective,
        ),
      );
      expect(
        history.resolveForDate(TrackingScheduleCategory.steps, effective),
        UnconfiguredTrackingSchedule.fromDate(effective),
      );
      expect(
        history.resolveForDate(TrackingScheduleCategory.hydration, effective),
        const UnconfiguredTrackingSchedule(),
      );
      expect(
        history.resolveForDate(TrackingScheduleCategory.weight, effective),
        const UnconfiguredTrackingSchedule(),
      );
    });

    test(
      'rejects overwriting an existing effective-dated entry and preserves original values',
      () async {
        final gateway = _FakeTrackingScheduleGateway(userId: userA);
        addTearDown(gateway.dispose);
        final repository = SupabaseTrackingScheduleRepository(gateway);
        final effective = DateTime.utc(2026, 12, 28);

        final original = await repository.savePreference(
          category: TrackingScheduleCategory.training,
          schedule: FixedWeekdaysTrackingSchedule(
            weekdays: const {1, 3, 5},
            effectiveFrom: effective,
          ),
          effectiveFrom: effective,
        );
        expect(original, isA<TrackingScheduleSuccess<TrackingScheduleEntry>>());

        // Attempt to overwrite the same (category, effective_from) with a new config.
        final overwriteAttempt = await repository.savePreference(
          category: TrackingScheduleCategory.training,
          schedule: FlexibleWeeklyTrackingSchedule(
            daysPerWeek: 2,
            effectiveFrom: effective,
          ),
          effectiveFrom: effective,
        );
        expect(
          overwriteAttempt,
          isA<TrackingScheduleFailure<TrackingScheduleEntry>>(),
        );
        expect(
          (overwriteAttempt as TrackingScheduleFailure<TrackingScheduleEntry>)
              .kind,
          TrackingScheduleFailureKind.conflict,
        );

        // Attempt to repeat identical save for the same upcoming Monday.
        final duplicateAttempt = await repository.savePreference(
          category: TrackingScheduleCategory.training,
          schedule: FixedWeekdaysTrackingSchedule(
            weekdays: const {1, 3, 5},
            effectiveFrom: effective,
          ),
          effectiveFrom: effective,
        );
        expect(
          duplicateAttempt,
          isA<TrackingScheduleFailure<TrackingScheduleEntry>>(),
        );
        expect(
          (duplicateAttempt as TrackingScheduleFailure<TrackingScheduleEntry>)
              .kind,
          TrackingScheduleFailureKind.conflict,
        );

        // Verify original record and effective date were never modified.
        final loaded = await repository.loadHistory();
        final entries =
            (loaded as TrackingScheduleSuccess<TrackingScheduleHistory>)
                .value
                .entriesFor(TrackingScheduleCategory.training);
        expect(entries, hasLength(1));
        expect(entries.single.effectiveFrom, effective);
        expect(
          entries.single.schedule,
          FixedWeekdaysTrackingSchedule(
            weekdays: const {1, 3, 5},
            effectiveFrom: effective,
          ),
        );
      },
    );

    test(
      'inserts a new entry for a different effective date without rewriting earlier history',
      () async {
        final gateway = _FakeTrackingScheduleGateway(userId: userA);
        addTearDown(gateway.dispose);
        final repository = SupabaseTrackingScheduleRepository(gateway);
        final week1 = DateTime.utc(2026, 12, 7);
        final week4 = DateTime.utc(2026, 12, 28);

        final first = await repository.savePreference(
          category: TrackingScheduleCategory.nutrition,
          schedule: FlexibleWeeklyTrackingSchedule(
            daysPerWeek: 5,
            effectiveFrom: week1,
          ),
          effectiveFrom: week1,
        );
        final second = await repository.savePreference(
          category: TrackingScheduleCategory.nutrition,
          schedule: FixedWeekdaysTrackingSchedule(
            weekdays: const {1, 2, 3, 4, 5},
            effectiveFrom: week4,
          ),
          effectiveFrom: week4,
        );

        expect(first, isA<TrackingScheduleSuccess<TrackingScheduleEntry>>());
        expect(second, isA<TrackingScheduleSuccess<TrackingScheduleEntry>>());

        final loaded = await repository.loadHistory();
        final history =
            (loaded as TrackingScheduleSuccess<TrackingScheduleHistory>).value;
        final entries = history.entriesFor(TrackingScheduleCategory.nutrition);
        expect(entries, hasLength(2));
        expect(
          entries.first,
          (first as TrackingScheduleSuccess<TrackingScheduleEntry>).value,
        );
        expect(
          entries.last,
          (second as TrackingScheduleSuccess<TrackingScheduleEntry>).value,
        );
      },
    );

    test(
      'clearing appends an effective-dated unconfigured entry without deleting history',
      () async {
        final gateway = _FakeTrackingScheduleGateway(userId: userA);
        addTearDown(gateway.dispose);
        final repository = SupabaseTrackingScheduleRepository(gateway);
        final week1 = DateTime.utc(2026, 12, 7);
        final week4 = DateTime.utc(2026, 12, 28);

        await repository.savePreference(
          category: TrackingScheduleCategory.training,
          schedule: FlexibleWeeklyTrackingSchedule(
            daysPerWeek: 4,
            effectiveFrom: week1,
          ),
          effectiveFrom: week1,
        );
        final cleared = await repository.clearPreference(
          category: TrackingScheduleCategory.training,
          effectiveFrom: week4,
        );

        expect(cleared, isA<TrackingScheduleSuccess<TrackingScheduleEntry>>());

        // Clearing the same effective date that already exists returns conflict
        // rather than overwriting the existing entry.
        final clearExistingDate = await repository.clearPreference(
          category: TrackingScheduleCategory.training,
          effectiveFrom: week1,
        );
        expect(
          clearExistingDate,
          isA<TrackingScheduleFailure<TrackingScheduleEntry>>(),
        );
        expect(
          (clearExistingDate as TrackingScheduleFailure<TrackingScheduleEntry>)
              .kind,
          TrackingScheduleFailureKind.conflict,
        );

        final loaded = await repository.loadHistory();
        final history =
            (loaded as TrackingScheduleSuccess<TrackingScheduleHistory>).value;
        final entries = history.entriesFor(TrackingScheduleCategory.training);
        expect(entries, hasLength(2));
        expect(
          history.resolveForDate(
            TrackingScheduleCategory.training,
            DateTime.utc(2026, 12, 20),
          ),
          FlexibleWeeklyTrackingSchedule(
            daysPerWeek: 4,
            effectiveFrom: week1,
          ),
        );
        expect(
          history.resolveForDate(TrackingScheduleCategory.training, week4),
          UnconfiguredTrackingSchedule.fromDate(week4),
        );
      },
    );

    test('enforces user ownership and isolates accounts', () async {
      final gateway = _FakeTrackingScheduleGateway(userId: userA);
      addTearDown(gateway.dispose);
      final repository = SupabaseTrackingScheduleRepository(gateway);
      final effective = DateTime.utc(2026, 12, 28);

      await repository.savePreference(
        category: TrackingScheduleCategory.weight,
        schedule: FlexibleWeeklyTrackingSchedule(
          daysPerWeek: 2,
          effectiveFrom: effective,
        ),
        effectiveFrom: effective,
      );

      gateway.setUser(userB);
      final userBHistory = await repository.loadHistory();
      expect(
        (userBHistory as TrackingScheduleSuccess<TrackingScheduleHistory>)
            .value
            .entriesFor(TrackingScheduleCategory.weight),
        isEmpty,
      );

      // User B can insert their own row on the same category and date.
      final userBSave = await repository.savePreference(
        category: TrackingScheduleCategory.weight,
        schedule: FlexibleWeeklyTrackingSchedule(
          daysPerWeek: 3,
          effectiveFrom: effective,
        ),
        effectiveFrom: effective,
      );
      expect(userBSave, isA<TrackingScheduleSuccess<TrackingScheduleEntry>>());

      // Simulate server returning a row owned by another user.
      gateway.overrideNextSelectRows([
        {
          'id': '323e4567-e89b-42d3-a456-426614174099',
          'user_id': userA,
          'category': 'weight',
          'schedule_kind': 'flexible_weekly',
          'days_per_week': 2,
          'weekdays': null,
          'effective_from': '2026-12-28',
          'created_at': '2026-12-23T10:00:00.000Z',
          'updated_at': '2026-12-23T10:00:00.000Z',
        },
      ]);
      final leaked = await repository.loadHistory();
      expect(
        leaked,
        isA<TrackingScheduleFailure<TrackingScheduleHistory>>(),
      );
      expect(
        (leaked as TrackingScheduleFailure<TrackingScheduleHistory>).kind,
        TrackingScheduleFailureKind.ownershipMismatch,
      );
    });

    test('rejects stale response when auth user changes mid-request', () async {
      final gateway = _FakeTrackingScheduleGateway(userId: userA);
      addTearDown(gateway.dispose);
      final repository = SupabaseTrackingScheduleRepository(gateway);
      final completer = Completer<void>();
      gateway.pendingOperation = completer.future;

      final loadFuture = repository.loadHistory();
      gateway.setUser(userB);
      completer.complete();

      final result = await loadFuture;
      expect(result, isA<TrackingScheduleFailure<TrackingScheduleHistory>>());
      expect(
        (result as TrackingScheduleFailure<TrackingScheduleHistory>).kind,
        TrackingScheduleFailureKind.ownershipMismatch,
      );
    });

    test('returns unauthenticated when no session exists', () async {
      final gateway = _FakeTrackingScheduleGateway(userId: null);
      addTearDown(gateway.dispose);
      final repository = SupabaseTrackingScheduleRepository(gateway);

      expect(
        await repository.loadHistory(),
        isA<TrackingScheduleFailure<TrackingScheduleHistory>>(),
      );
      expect(
        await repository.clearPreference(
          category: TrackingScheduleCategory.steps,
          effectiveFrom: DateTime.utc(2026, 12, 28),
        ),
        isA<TrackingScheduleFailure<TrackingScheduleEntry>>(),
      );
    });

    test('maps gateway failures accurately', () async {
      final gateway = _FakeTrackingScheduleGateway(userId: userA)
        ..nextError = const TrackingScheduleGatewayException(
          TrackingScheduleGatewayFailureKind.unavailable,
        );
      addTearDown(gateway.dispose);
      final repository = SupabaseTrackingScheduleRepository(gateway);

      final result = await repository.loadHistory();
      expect(
        (result as TrackingScheduleFailure<TrackingScheduleHistory>).kind,
        TrackingScheduleFailureKind.unavailable,
      );
    });
  });
}

class _FakeTrackingScheduleGateway implements TrackingScheduleGateway {
  _FakeTrackingScheduleGateway({required String? userId}) : _userId = userId;

  String? _userId;
  final StreamController<String?> _authChanges =
      StreamController<String?>.broadcast();
  final List<TrackingScheduleDataRow> _rows = [];
  List<TrackingScheduleDataRow>? _overrideRows;
  TrackingScheduleGatewayException? nextError;
  Future<void>? pendingOperation;
  int _idCounter = 1;

  void setUser(String? userId) {
    _userId = userId;
    _authChanges.add(userId);
  }

  void overrideNextSelectRows(List<TrackingScheduleDataRow> rows) {
    _overrideRows = rows;
  }

  void dispose() {
    _authChanges.close();
  }

  @override
  String? get authenticatedUserId => _userId;

  @override
  Stream<String?> get authenticatedUserChanges => _authChanges.stream;

  @override
  Future<List<TrackingScheduleDataRow>> selectHistory(String ownerId) async {
    if (pendingOperation case final pending?) {
      await pending;
      pendingOperation = null;
    }
    if (nextError case final error?) {
      nextError = null;
      throw error;
    }
    if (_overrideRows case final override?) {
      _overrideRows = null;
      return override;
    }
    return _rows
        .where((row) => row['user_id'] == ownerId)
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  @override
  Future<TrackingScheduleDataRow> insertPreference(
    String ownerId,
    TrackingScheduleDataRow values,
  ) async {
    if (pendingOperation case final pending?) {
      await pending;
      pendingOperation = null;
    }
    if (nextError case final error?) {
      nextError = null;
      throw error;
    }
    final duplicateExists = _rows.any(
      (row) =>
          row['user_id'] == ownerId &&
          row['category'] == values['category'] &&
          row['effective_from'] == values['effective_from'],
    );
    if (duplicateExists) {
      throw const TrackingScheduleGatewayException(
        TrackingScheduleGatewayFailureKind.conflict,
      );
    }
    final now = '2026-12-23T12:00:00.000Z';
    final suffix = (_idCounter++).toString().padLeft(12, '0');
    final inserted = {
      'id': '423e4567-e89b-42d3-a456-$suffix',
      'user_id': ownerId,
      ...values,
      'created_at': now,
      'updated_at': now,
    };
    _rows.add(inserted);
    return Map<String, dynamic>.from(inserted);
  }
}
