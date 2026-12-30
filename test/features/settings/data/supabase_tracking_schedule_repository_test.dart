import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/features/progress/domain/tracking_schedule.dart';
import 'package:fittrack/features/settings/data/supabase_tracking_schedule_repository.dart';
import 'package:fittrack/features/settings/data/tracking_schedule_gateway.dart';
import 'package:fittrack/features/settings/domain/tracking_schedule_preference.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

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

    test('saves and loads all three schedule types for Training across effective dates', () async {
      final gateway = _FakeTrackingScheduleGateway(userId: userA);
      addTearDown(gateway.dispose);
      final repository = SupabaseTrackingScheduleRepository(gateway);
      final week1 = DateTime.utc(2026, 12, 7);
      final week2 = DateTime.utc(2026, 12, 14);
      final week3 = DateTime.utc(2026, 12, 28);

      final fixed = await repository.savePreference(
        category: TrackingScheduleCategory.training,
        schedule: FixedWeekdaysTrackingSchedule(
          weekdays: const {1, 3, 5},
          effectiveFrom: week1,
        ),
        effectiveFrom: week1,
      );
      final flexible = await repository.savePreference(
        category: TrackingScheduleCategory.training,
        schedule: FlexibleWeeklyTrackingSchedule(
          daysPerWeek: 6,
          effectiveFrom: week2,
        ),
        effectiveFrom: week2,
      );
      final unconfigured = await repository.savePreference(
        category: TrackingScheduleCategory.training,
        schedule: UnconfiguredTrackingSchedule.fromDate(week3),
        effectiveFrom: week3,
      );

      expect(fixed, isA<TrackingScheduleSuccess<TrackingScheduleEntry>>());
      expect(flexible, isA<TrackingScheduleSuccess<TrackingScheduleEntry>>());
      expect(
        unconfigured,
        isA<TrackingScheduleSuccess<TrackingScheduleEntry>>(),
      );
      expect(gateway.insertCalls, 3);

      final loaded = await repository.loadHistory();
      final history =
          (loaded as TrackingScheduleSuccess<TrackingScheduleHistory>).value;
      expect(
        history.resolveForDate(TrackingScheduleCategory.training, week1),
        FixedWeekdaysTrackingSchedule(
          weekdays: const {1, 3, 5},
          effectiveFrom: week1,
        ),
      );
      expect(
        history.resolveForDate(TrackingScheduleCategory.training, week2),
        FlexibleWeeklyTrackingSchedule(daysPerWeek: 6, effectiveFrom: week2),
      );
      expect(
        history.resolveForDate(TrackingScheduleCategory.training, week3),
        UnconfiguredTrackingSchedule.fromDate(week3),
      );
      for (final category in [
        TrackingScheduleCategory.nutrition,
        TrackingScheduleCategory.steps,
        TrackingScheduleCategory.hydration,
        TrackingScheduleCategory.weight,
      ]) {
        expect(
          history.resolveForDate(category, week3),
          const UnconfiguredTrackingSchedule(),
        );
      }
    });

    test('rejects writes and clears for all non-training categories without calling insertPreference', () async {
      final gateway = _FakeTrackingScheduleGateway(userId: userA);
      addTearDown(gateway.dispose);
      final repository = SupabaseTrackingScheduleRepository(gateway);
      final effective = DateTime.utc(2026, 12, 28);

      final rejectedCategories = <TrackingScheduleCategory>[
        TrackingScheduleCategory.nutrition,
        TrackingScheduleCategory.steps,
        TrackingScheduleCategory.hydration,
        TrackingScheduleCategory.weight,
      ];

      for (final category in rejectedCategories) {
        final flexibleAttempt = await repository.savePreference(
          category: category,
          schedule: FlexibleWeeklyTrackingSchedule(
            daysPerWeek: 5,
            effectiveFrom: effective,
          ),
          effectiveFrom: effective,
        );
        expect(
          flexibleAttempt,
          isA<TrackingScheduleFailure<TrackingScheduleEntry>>(),
          reason: 'flexible save must be rejected for ${category.storageKey}',
        );
        expect(
          (flexibleAttempt as TrackingScheduleFailure<TrackingScheduleEntry>)
              .kind,
          TrackingScheduleFailureKind.invalidData,
          reason: 'flexible save failure kind for ${category.storageKey}',
        );

        final fixedAttempt = await repository.savePreference(
          category: category,
          schedule: FixedWeekdaysTrackingSchedule(
            weekdays: const {DateTime.monday, DateTime.wednesday},
            effectiveFrom: effective,
          ),
          effectiveFrom: effective,
        );
        expect(
          fixedAttempt,
          isA<TrackingScheduleFailure<TrackingScheduleEntry>>(),
          reason: 'fixed save must be rejected for ${category.storageKey}',
        );
        expect(
          (fixedAttempt as TrackingScheduleFailure<TrackingScheduleEntry>)
              .kind,
          TrackingScheduleFailureKind.invalidData,
          reason: 'fixed save failure kind for ${category.storageKey}',
        );

        final clearAttempt = await repository.clearPreference(
          category: category,
          effectiveFrom: effective,
        );
        expect(
          clearAttempt,
          isA<TrackingScheduleFailure<TrackingScheduleEntry>>(),
          reason: 'clear must be rejected for ${category.storageKey}',
        );
        expect(
          (clearAttempt as TrackingScheduleFailure<TrackingScheduleEntry>)
              .kind,
          TrackingScheduleFailureKind.invalidData,
          reason: 'clear failure kind for ${category.storageKey}',
        );
      }

      expect(gateway.insertCalls, 0);
    });

    test('decodes dormant historical rows for all five categories without breaking loadHistory', () async {
      final gateway = _FakeTrackingScheduleGateway(userId: userA);
      addTearDown(gateway.dispose);
      final repository = SupabaseTrackingScheduleRepository(gateway);
      const timestamp = '2026-12-01T10:00:00.000Z';
      final effective = DateTime.utc(2026, 12, 7);
      final nextWeek = DateTime.utc(2026, 12, 28);

      gateway.seedRow({
        'id': '323e4567-e89b-42d3-a456-426614174011',
        'user_id': userA,
        'category': 'training',
        'schedule_kind': 'fixed_weekdays',
        'days_per_week': null,
        'weekdays': [1, 3, 5],
        'effective_from': '2026-12-07',
        'created_at': timestamp,
        'updated_at': timestamp,
      });
      gateway.seedRow({
        'id': '323e4567-e89b-42d3-a456-426614174012',
        'user_id': userA,
        'category': 'nutrition',
        'schedule_kind': 'flexible_weekly',
        'days_per_week': 5,
        'weekdays': null,
        'effective_from': '2026-12-07',
        'created_at': timestamp,
        'updated_at': timestamp,
      });
      gateway.seedRow({
        'id': '323e4567-e89b-42d3-a456-426614174013',
        'user_id': userA,
        'category': 'steps',
        'schedule_kind': 'fixed_weekdays',
        'days_per_week': null,
        'weekdays': [1, 2, 3, 4, 5],
        'effective_from': '2026-12-07',
        'created_at': timestamp,
        'updated_at': timestamp,
      });
      gateway.seedRow({
        'id': '323e4567-e89b-42d3-a456-426614174014',
        'user_id': userA,
        'category': 'hydration',
        'schedule_kind': 'flexible_weekly',
        'days_per_week': 6,
        'weekdays': null,
        'effective_from': '2026-12-07',
        'created_at': timestamp,
        'updated_at': timestamp,
      });
      gateway.seedRow({
        'id': '323e4567-e89b-42d3-a456-426614174015',
        'user_id': userA,
        'category': 'weight',
        'schedule_kind': 'unconfigured',
        'days_per_week': null,
        'weekdays': null,
        'effective_from': '2026-12-07',
        'created_at': timestamp,
        'updated_at': timestamp,
      });

      final loaded = await repository.loadHistory();
      expect(loaded, isA<TrackingScheduleSuccess<TrackingScheduleHistory>>());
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
          daysPerWeek: 5,
          effectiveFrom: effective,
        ),
      );
      expect(
        history.resolveForDate(TrackingScheduleCategory.steps, effective),
        FixedWeekdaysTrackingSchedule(
          weekdays: const {1, 2, 3, 4, 5},
          effectiveFrom: effective,
        ),
      );
      expect(
        history.resolveForDate(TrackingScheduleCategory.hydration, effective),
        FlexibleWeeklyTrackingSchedule(
          daysPerWeek: 6,
          effectiveFrom: effective,
        ),
      );
      expect(
        history.resolveForDate(TrackingScheduleCategory.weight, effective),
        UnconfiguredTrackingSchedule.fromDate(effective),
      );

      // Saving a new Training entry continues working alongside dormant rows.
      final newTraining = await repository.savePreference(
        category: TrackingScheduleCategory.training,
        schedule: FlexibleWeeklyTrackingSchedule(
          daysPerWeek: 4,
          effectiveFrom: nextWeek,
        ),
        effectiveFrom: nextWeek,
      );
      expect(
        newTraining,
        isA<TrackingScheduleSuccess<TrackingScheduleEntry>>(),
      );
    });

    test('rejects overwriting an existing effective-dated entry and preserves original values', () async {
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
          (loaded as TrackingScheduleSuccess<TrackingScheduleHistory>).value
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
    });

    test('inserts a new entry for a different effective date without rewriting earlier history', () async {
      final gateway = _FakeTrackingScheduleGateway(userId: userA);
      addTearDown(gateway.dispose);
      final repository = SupabaseTrackingScheduleRepository(gateway);
      final week1 = DateTime.utc(2026, 12, 7);
      final week4 = DateTime.utc(2026, 12, 28);

      final first = await repository.savePreference(
        category: TrackingScheduleCategory.training,
        schedule: FlexibleWeeklyTrackingSchedule(
          daysPerWeek: 5,
          effectiveFrom: week1,
        ),
        effectiveFrom: week1,
      );
      final second = await repository.savePreference(
        category: TrackingScheduleCategory.training,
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
      final entries = history.entriesFor(TrackingScheduleCategory.training);
      expect(entries, hasLength(2));
      expect(
        entries.first,
        (first as TrackingScheduleSuccess<TrackingScheduleEntry>).value,
      );
      expect(
        entries.last,
        (second as TrackingScheduleSuccess<TrackingScheduleEntry>).value,
      );
    });

    test('clearing appends an effective-dated unconfigured entry without deleting history', () async {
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
        FlexibleWeeklyTrackingSchedule(daysPerWeek: 4, effectiveFrom: week1),
      );
      expect(
        history.resolveForDate(TrackingScheduleCategory.training, week4),
        UnconfiguredTrackingSchedule.fromDate(week4),
      );
    });

    test('enforces user ownership and isolates accounts', () async {
      final gateway = _FakeTrackingScheduleGateway(userId: userA);
      addTearDown(gateway.dispose);
      final repository = SupabaseTrackingScheduleRepository(gateway);
      final effective = DateTime.utc(2026, 12, 28);

      await repository.savePreference(
        category: TrackingScheduleCategory.training,
        schedule: FlexibleWeeklyTrackingSchedule(
          daysPerWeek: 2,
          effectiveFrom: effective,
        ),
        effectiveFrom: effective,
      );

      gateway.setUser(userB);
      final userBHistory = await repository.loadHistory();
      expect(
        (userBHistory as TrackingScheduleSuccess<TrackingScheduleHistory>).value
            .entriesFor(TrackingScheduleCategory.training),
        isEmpty,
      );

      // User B can insert their own row on the same category and date.
      final userBSave = await repository.savePreference(
        category: TrackingScheduleCategory.training,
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
          'category': 'training',
          'schedule_kind': 'flexible_weekly',
          'days_per_week': 2,
          'weekdays': null,
          'effective_from': '2026-12-28',
          'created_at': '2026-12-23T10:00:00.000Z',
          'updated_at': '2026-12-23T10:00:00.000Z',
        },
      ]);
      final leaked = await repository.loadHistory();
      expect(leaked, isA<TrackingScheduleFailure<TrackingScheduleHistory>>());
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

      final loadResult = await repository.loadHistory();
      expect(
        loadResult,
        isA<TrackingScheduleFailure<TrackingScheduleHistory>>(),
      );
      expect(
        (loadResult as TrackingScheduleFailure<TrackingScheduleHistory>).kind,
        TrackingScheduleFailureKind.unauthenticated,
      );
      final clearResult = await repository.clearPreference(
        category: TrackingScheduleCategory.training,
        effectiveFrom: DateTime.utc(2026, 12, 28),
      );
      expect(
        clearResult,
        isA<TrackingScheduleFailure<TrackingScheduleEntry>>(),
      );
      expect(
        (clearResult as TrackingScheduleFailure<TrackingScheduleEntry>).kind,
        TrackingScheduleFailureKind.unauthenticated,
      );
      expect(gateway.insertCalls, 0);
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

    test('SupabaseTrackingScheduleGateway.mapPostgrestCode classifies PostgREST and PostgreSQL codes accurately', () {
      expect(
        SupabaseTrackingScheduleGateway.mapPostgrestCode('PGRST205'),
        TrackingScheduleGatewayFailureKind.unavailable,
      );
      expect(
        SupabaseTrackingScheduleGateway.mapPostgrestCode('42P01'),
        TrackingScheduleGatewayFailureKind.unavailable,
      );
      expect(
        SupabaseTrackingScheduleGateway.mapPostgrestCode('42501'),
        TrackingScheduleGatewayFailureKind.permissionDenied,
      );
      expect(
        SupabaseTrackingScheduleGateway.mapPostgrestCode('23505'),
        TrackingScheduleGatewayFailureKind.conflict,
      );
      expect(
        SupabaseTrackingScheduleGateway.mapPostgrestCode('22P02'),
        TrackingScheduleGatewayFailureKind.invalidData,
      );
      expect(
        SupabaseTrackingScheduleGateway.mapPostgrestCode('23514'),
        TrackingScheduleGatewayFailureKind.invalidData,
      );
      expect(
        SupabaseTrackingScheduleGateway.mapPostgrestCode('57014'),
        TrackingScheduleGatewayFailureKind.unavailable,
      );
      expect(
        SupabaseTrackingScheduleGateway.mapPostgrestCode(null),
        TrackingScheduleGatewayFailureKind.unavailable,
      );
    });

    test('SupabaseTrackingScheduleGateway _guard rejects non-session owners, classifies PostgrestException and non-Postgrest errors, and keeps user messages sanitized', () async {
      final client = SupabaseClient(
        'https://fittrack-test.supabase.co',
        'test-publishable-key',
      );
      addTearDown(client.dispose);
      final liveGateway = SupabaseTrackingScheduleGateway(client);

      for (final call in <Future<Object?> Function()>[
        () => liveGateway.selectHistory(userA),
        () => liveGateway.insertPreference(userA, const {
          'category': 'training',
          'schedule_kind': 'flexible_weekly',
          'days_per_week': 3,
          'weekdays': null,
          'effective_from': '2026-12-28',
        }),
      ]) {
        await expectLater(
          call(),
          throwsA(
            isA<TrackingScheduleGatewayException>().having(
              (error) => error.kind,
              'failure kind',
              TrackingScheduleGatewayFailureKind.permissionDenied,
            ),
          ),
        );
      }

      PostgrestException pgError(String message, [String? code]) =>
          PostgrestException(message: message, code: code);

      final cases =
          <
            ({
              String label,
              Object error,
              TrackingScheduleGatewayFailureKind gatewayKind,
              TrackingScheduleFailureKind repositoryKind,
              List<String> leakedFragments,
            })
          >[
            (
              label: 'PGRST205 missing schema-cache relation',
              error: pgError(
                "Could not find the table 'public.tracking_schedule_preferences' in the schema cache",
                'PGRST205',
              ),
              gatewayKind: TrackingScheduleGatewayFailureKind.unavailable,
              repositoryKind: TrackingScheduleFailureKind.unavailable,
              leakedFragments: const [
                'PGRST205',
                'tracking_schedule_preferences',
                'public.',
                'schema cache',
              ],
            ),
            (
              label: '42P01 undefined table',
              error: pgError(
                'relation "public.tracking_schedule_preferences" does not exist',
                '42P01',
              ),
              gatewayKind: TrackingScheduleGatewayFailureKind.unavailable,
              repositoryKind: TrackingScheduleFailureKind.unavailable,
              leakedFragments: const [
                '42P01',
                'tracking_schedule_preferences',
                'does not exist',
              ],
            ),
            (
              label: '42501 permission denied',
              error: pgError(
                'new row violates row-level security policy for table "tracking_schedule_preferences"',
                '42501',
              ),
              gatewayKind: TrackingScheduleGatewayFailureKind.permissionDenied,
              repositoryKind: TrackingScheduleFailureKind.permissionDenied,
              leakedFragments: const [
                '42501',
                'row-level security',
                'tracking_schedule_preferences',
              ],
            ),
            (
              label: '23505 unique conflict',
              error: pgError(
                'duplicate key value violates unique constraint "tracking_schedule_preferences_owner_category_date_unique"',
                '23505',
              ),
              gatewayKind: TrackingScheduleGatewayFailureKind.conflict,
              repositoryKind: TrackingScheduleFailureKind.conflict,
              leakedFragments: const [
                '23505',
                'duplicate key',
                'tracking_schedule_preferences_owner_category_date_unique',
              ],
            ),
            (
              label: '22P02 invalid text representation',
              error: pgError(
                'invalid input syntax for type date: "not-a-date"',
                '22P02',
              ),
              gatewayKind: TrackingScheduleGatewayFailureKind.invalidData,
              repositoryKind: TrackingScheduleFailureKind.invalidData,
              leakedFragments: const ['22P02', 'invalid input syntax'],
            ),
            (
              label: '23514 check constraint violation',
              error: pgError(
                'new row for relation "tracking_schedule_preferences" violates check constraint "tracking_schedule_preferences_days_range"',
                '23514',
              ),
              gatewayKind: TrackingScheduleGatewayFailureKind.invalidData,
              repositoryKind: TrackingScheduleFailureKind.invalidData,
              leakedFragments: const [
                '23514',
                'check constraint',
                'tracking_schedule_preferences_days_range',
              ],
            ),
            (
              label: 'generic/unknown PostgrestException code',
              error: pgError(
                'canceling statement due to statement timeout',
                '57014',
              ),
              gatewayKind: TrackingScheduleGatewayFailureKind.unavailable,
              repositoryKind: TrackingScheduleFailureKind.unavailable,
              leakedFragments: const ['57014', 'statement timeout'],
            ),
            (
              label: 'null PostgrestException code',
              error: pgError('unexpected postgrest proxy HTML failure'),
              gatewayKind: TrackingScheduleGatewayFailureKind.unavailable,
              repositoryKind: TrackingScheduleFailureKind.unavailable,
              leakedFragments: const ['postgrest', 'proxy HTML'],
            ),
            (
              label: 'non-Postgrest exception',
              error: StateError(
                'PostgreSQL socket closed for public.tracking_schedule_preferences',
              ),
              gatewayKind: TrackingScheduleGatewayFailureKind.unavailable,
              repositoryKind: TrackingScheduleFailureKind.unavailable,
              leakedFragments: const [
                'PostgreSQL',
                'socket closed',
                'tracking_schedule_preferences',
              ],
            ),
          ];

      final fakeGateway = _FakeTrackingScheduleGateway(userId: userA);
      addTearDown(fakeGateway.dispose);
      final repository = SupabaseTrackingScheduleRepository(fakeGateway);

      for (final entry in cases) {
        late TrackingScheduleGatewayException caught;
        try {
          await liveGateway.guardForTest<void>(() async => throw entry.error);
          fail('Expected TrackingScheduleGatewayException for ${entry.label}');
        } on TrackingScheduleGatewayException catch (gatewayException) {
          caught = gatewayException;
        }

        expect(
          caught.kind,
          entry.gatewayKind,
          reason: 'gateway mapping for ${entry.label}',
        );

        fakeGateway.nextError = caught;
        final repoResult = await repository.loadHistory();
        expect(
          repoResult,
          isA<TrackingScheduleFailure<TrackingScheduleHistory>>(),
          reason: 'repository load failure for ${entry.label}',
        );
        final failure =
            repoResult as TrackingScheduleFailure<TrackingScheduleHistory>;
        expect(
          failure.kind,
          entry.repositoryKind,
          reason: 'repository kind for ${entry.label}',
        );
        expect(
          failure.userMessage,
          TrackingScheduleFailure<void>(entry.repositoryKind).userMessage,
          reason: 'sanitized userMessage for ${entry.label}',
        );
        for (final fragment in entry.leakedFragments) {
          expect(
            failure.userMessage.toLowerCase(),
            isNot(contains(fragment.toLowerCase())),
            reason: 'userMessage must not leak "$fragment" for ${entry.label}',
          );
        }

        fakeGateway.nextError = caught;
        final saveResult = await repository.savePreference(
          category: TrackingScheduleCategory.training,
          schedule: FlexibleWeeklyTrackingSchedule(
            daysPerWeek: 3,
            effectiveFrom: DateTime.utc(2026, 12, 28),
          ),
          effectiveFrom: DateTime.utc(2026, 12, 28),
        );
        expect(
          saveResult,
          isA<TrackingScheduleFailure<TrackingScheduleEntry>>(),
          reason: 'repository save failure for ${entry.label}',
        );
        expect(
          (saveResult as TrackingScheduleFailure<TrackingScheduleEntry>).kind,
          entry.repositoryKind,
          reason: 'repository save kind for ${entry.label}',
        );
      }
    });
  });
}

class _FakeTrackingScheduleGateway implements TrackingScheduleGateway {
  _FakeTrackingScheduleGateway({required this._userId});

  String? _userId;
  final StreamController<String?> _authChanges =
      StreamController<String?>.broadcast();
  final List<TrackingScheduleDataRow> _rows = [];
  List<TrackingScheduleDataRow>? _overrideRows;
  TrackingScheduleGatewayException? nextError;
  Future<void>? pendingOperation;
  int insertCalls = 0;
  int _idCounter = 1;

  void seedRow(TrackingScheduleDataRow row) {
    _rows.add(Map<String, dynamic>.from(row));
  }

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
    insertCalls++;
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
