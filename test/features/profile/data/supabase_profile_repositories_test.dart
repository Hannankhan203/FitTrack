import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:fittrack/features/profile/data/profile_table_gateway.dart';
import 'package:fittrack/features/profile/data/supabase_profile_repositories.dart';
import 'package:fittrack/features/profile/domain/fitness_profile.dart';
import 'package:fittrack/features/profile/domain/fitness_targets.dart';
import 'package:fittrack/features/profile/domain/personal_profile.dart';
import 'package:fittrack/features/profile/domain/profile_data_result.dart';
import 'package:fittrack/features/profile/domain/profile_values.dart';

const _userId = '123e4567-e89b-42d3-a456-426614174000';
const _otherUserId = '123e4567-e89b-42d3-a456-426614174001';

void main() {
  test(
    'Supabase profile gateway rejects a non-session owner before access',
    () async {
      final client = SupabaseClient(
        'https://fittrack-test.supabase.co',
        'test-publishable-key',
      );
      addTearDown(client.dispose);
      final gateway = SupabaseProfileTableGateway(client);

      await expectLater(
        gateway.selectOwned('profiles', _userId),
        throwsA(
          isA<ProfileGatewayException>().having(
            (error) => error.kind,
            'failure kind',
            ProfileGatewayFailureKind.permissionDenied,
          ),
        ),
      );
      await expectLater(
        gateway.saveOwned('profiles', _userId, {'full_name': 'Unauthorized'}),
        throwsA(
          isA<ProfileGatewayException>().having(
            (error) => error.kind,
            'failure kind',
            ProfileGatewayFailureKind.permissionDenied,
          ),
        ),
      );
    },
  );

  test(
    'loads and saves a profile using only the authenticated user ID',
    () async {
      final gateway = _FakeProfileTableGateway(_userId);
      final repository = SupabaseProfileRepository.withGateway(gateway);
      final profile = PersonalProfile(
        userId: _userId,
        fullName: 'Alex Morgan',
        preferredMeasurementUnit: MeasurementSystem.metric,
      );

      final saved = await repository.saveProfile(profile);

      expect(repository.currentUserId, _userId);
      expect(saved, isA<ProfileDataSuccess<PersonalProfile>>());
      expect(gateway.lastTable, 'profiles');
      expect(gateway.lastUserId, _userId);
      expect(gateway.lastValues?['user_id'], _userId);
      expect(gateway.lastValues?.containsKey('created_at'), isFalse);
      expect(gateway.lastValues?.containsKey('updated_at'), isFalse);
      final loaded = await repository.loadCurrentProfile();
      expect(loaded, isA<ProfileDataSuccess<PersonalProfile?>>());
      expect(
        (loaded as ProfileDataSuccess<PersonalProfile?>).value?.fullName,
        'Alex Morgan',
      );
      expect(gateway.lastUserId, _userId);
    },
  );

  test('returns a successful empty result for a missing profile', () async {
    final repository = SupabaseProfileRepository.withGateway(
      _FakeProfileTableGateway(_userId),
    );

    final result = await repository.loadCurrentProfile();

    expect(result, isA<ProfileDataSuccess<PersonalProfile?>>());
    expect((result as ProfileDataSuccess<PersonalProfile?>).value, isNull);
  });

  test(
    'returns a successful empty result for missing fitness targets',
    () async {
      final repository = SupabaseFitnessTargetsRepository.withGateway(
        _FakeProfileTableGateway(_userId),
      );

      final result = await repository.loadCurrentFitnessTargets();

      expect(result, isA<ProfileDataSuccess<FitnessTargets?>>());
      expect((result as ProfileDataSuccess<FitnessTargets?>).value, isNull);
    },
  );

  test('loads and saves fitness profile and targets', () async {
    final gateway = _FakeProfileTableGateway(_userId);
    final fitnessRepository = SupabaseFitnessProfileRepository.withGateway(
      gateway,
    );
    final targetRepository = SupabaseFitnessTargetsRepository.withGateway(
      gateway,
    );

    final fitnessProfile = FitnessProfile(
      userId: _userId,
      preferredWeightUnit: WeightUnit.kg,
      activityLevel: ActivityLevel.lightlyActive,
      goalCategory: FitnessGoalCategory.improveGeneralFitness,
    );
    final fitnessResult = await fitnessRepository.saveFitnessProfile(
      fitnessProfile,
    );
    expect(fitnessResult, isA<ProfileDataSuccess<FitnessProfile>>());
    expect(gateway.lastTable, 'fitness_profiles');

    final targets = FitnessTargets(
      userId: _userId,
      dailyCalorieTarget: 2000,
      dailyProteinTargetGrams: 120,
      dailyCarbohydrateTargetGrams: 200,
      dailyFatTargetGrams: 60,
    );
    final targetResult = await targetRepository.saveFitnessTargets(targets);
    expect(targetResult, isA<ProfileDataSuccess<FitnessTargets>>());
    expect(gateway.lastTable, 'fitness_targets');
    expect(gateway.lastValues?['user_id'], _userId);
  });

  test('rejects a model owned by another user without writing it', () async {
    final gateway = _FakeProfileTableGateway(_userId);
    final repository = SupabaseProfileRepository.withGateway(gateway);
    final otherProfile = PersonalProfile(
      userId: _otherUserId,
      fullName: 'Taylor Morgan',
      preferredMeasurementUnit: MeasurementSystem.imperial,
    );

    final result = await repository.saveProfile(otherProfile);

    expect(result, isA<ProfileDataFailure<PersonalProfile>>());
    expect(
      (result as ProfileDataFailure<PersonalProfile>).kind,
      ProfileFailureKind.ownershipMismatch,
    );
    expect(gateway.upsertCalls, 0);
  });

  test('requires an authenticated UUID before reading or writing', () async {
    final gateway = _FakeProfileTableGateway(null);
    final repository = SupabaseProfileRepository.withGateway(gateway);
    final profile = PersonalProfile(
      userId: _userId,
      fullName: 'Alex Morgan',
      preferredMeasurementUnit: MeasurementSystem.metric,
    );

    final read = await repository.loadCurrentProfile();
    final save = await repository.saveProfile(profile);

    expect(
      (read as ProfileDataFailure<PersonalProfile?>).kind,
      ProfileFailureKind.unauthenticated,
    );
    expect(
      (save as ProfileDataFailure<PersonalProfile>).kind,
      ProfileFailureKind.unauthenticated,
    );
    expect(gateway.selectCalls, 0);
    expect(gateway.upsertCalls, 0);
  });

  test(
    'discards an in-flight profile read after the authenticated owner changes',
    () async {
      final gateway = _FakeProfileTableGateway(_userId);
      final completion = Completer<ProfileDataRow?>();
      gateway.selectCompletion = completion;
      final repository = SupabaseProfileRepository.withGateway(gateway);
      final pending = repository.loadCurrentProfile();
      gateway.userId = _otherUserId;
      completion.complete(null);

      final result = await pending;
      expect(result, isA<ProfileDataFailure<PersonalProfile?>>());
      expect(
        (result as ProfileDataFailure<PersonalProfile?>).kind,
        ProfileFailureKind.unauthenticated,
      );
    },
  );

  test('maps permission failures and malformed stored rows safely', () async {
    final deniedGateway = _FakeProfileTableGateway(_userId)
      ..failure = const ProfileGatewayException(
        ProfileGatewayFailureKind.permissionDenied,
      );
    final deniedRepository = SupabaseProfileRepository.withGateway(
      deniedGateway,
    );
    final denied = await deniedRepository.loadCurrentProfile();
    expect(
      (denied as ProfileDataFailure<PersonalProfile?>).kind,
      ProfileFailureKind.permissionDenied,
    );

    final invalidGateway = _FakeProfileTableGateway(_userId)
      ..record = {'user_id': _userId, 'full_name': 'Missing required fields'};
    final invalidRepository = SupabaseProfileRepository.withGateway(
      invalidGateway,
    );
    final invalid = await invalidRepository.loadCurrentProfile();
    expect(
      (invalid as ProfileDataFailure<PersonalProfile?>).kind,
      ProfileFailureKind.invalidData,
    );
  });

  test('maps database constraint failures to invalid data', () async {
    final gateway = _FakeProfileTableGateway(_userId)
      ..failure = const ProfileGatewayException(
        ProfileGatewayFailureKind.invalidData,
      );
    final repository = SupabaseProfileRepository.withGateway(gateway);

    final result = await repository.loadCurrentProfile();

    expect(
      (result as ProfileDataFailure<PersonalProfile?>).kind,
      ProfileFailureKind.invalidData,
    );
  });

  test(
    'refuses to overwrite a record whose updated timestamp changed',
    () async {
      final latest = DateTime.utc(2026, 12, 8, 12);
      final expected = DateTime.utc(2026, 12, 8, 11);
      final gateway = _FakeProfileTableGateway(_userId)
        ..recordTable = 'profiles'
        ..record = {
          'user_id': _userId,
          'full_name': 'Latest value',
          'preferred_measurement_unit': 'metric',
          'created_at': DateTime.utc(2026, 12, 7).toIso8601String(),
          'updated_at': latest.toIso8601String(),
        };
      final repository = SupabaseProfileRepository.withGateway(gateway);
      final stale = PersonalProfile(
        userId: _userId,
        fullName: 'Stale edit',
        preferredMeasurementUnit: MeasurementSystem.metric,
        createdAt: DateTime.utc(2026, 12, 7),
        updatedAt: expected,
      );

      final result = await repository.saveProfile(stale);

      expect(result, isA<ProfileDataFailure<PersonalProfile>>());
      expect(
        (result as ProfileDataFailure<PersonalProfile>).kind,
        ProfileFailureKind.conflict,
      );
      expect(gateway.record?['full_name'], 'Latest value');
    },
  );

  test(
    'rejects a foreign-owner row returned by load or save',
    () async {
      final foreignRow = <String, dynamic>{
        'user_id': _otherUserId,
        'full_name': 'Other User',
        'preferred_measurement_unit': 'metric',
        'created_at': '2026-12-08T00:00:00.000Z',
        'updated_at': '2026-12-08T00:00:00.000Z',
      };
      final gateway = _FakeProfileTableGateway(_userId)
        ..recordTable = 'profiles'
        ..record = foreignRow
        ..returnForeignOwnerRows = true;
      final repository = SupabaseProfileRepository.withGateway(gateway);

      final loaded = await repository.loadCurrentProfile();
      expect(
        (loaded as ProfileDataFailure<PersonalProfile?>).kind,
        ProfileFailureKind.ownershipMismatch,
      );

      final profile = PersonalProfile(
        userId: _userId,
        fullName: 'Alex Morgan',
        preferredMeasurementUnit: MeasurementSystem.metric,
      );
      final saved = await repository.saveProfile(profile);
      expect(
        (saved as ProfileDataFailure<PersonalProfile>).kind,
        ProfileFailureKind.ownershipMismatch,
      );
    },
  );

  test(
    'maps unexpected non-Exception throws from the gateway to unexpected',
    () async {
      final gateway = _FakeProfileTableGateway(_userId)
        ..failure = StateError('unexpected failure');
      final repository = SupabaseProfileRepository.withGateway(gateway);

      final loaded = await repository.loadCurrentProfile();
      expect(
        (loaded as ProfileDataFailure<PersonalProfile?>).kind,
        ProfileFailureKind.unexpected,
      );

      final profile = PersonalProfile(
        userId: _userId,
        fullName: 'Alex Morgan',
        preferredMeasurementUnit: MeasurementSystem.metric,
      );
      final saved = await repository.saveProfile(profile);
      expect(
        (saved as ProfileDataFailure<PersonalProfile>).kind,
        ProfileFailureKind.unexpected,
      );
    },
  );

  test(
    'treats mixed-case UUID owner IDs as the same authenticated owner',
    () async {
      expect(
        SupabaseProfileTableGateway.isSameOwner(_userId.toUpperCase(), _userId),
        isTrue,
      );
      expect(
        SupabaseProfileTableGateway.isSameOwner(
          ' $_userId ',
          _userId.toUpperCase(),
        ),
        isTrue,
      );
      expect(
        SupabaseProfileTableGateway.isSameOwner(_userId, _otherUserId),
        isFalse,
      );
      expect(
        SupabaseProfileTableGateway.isSameOwner(null, _userId),
        isFalse,
      );

      final gateway = _FakeProfileTableGateway(_userId.toUpperCase())
        ..returnForeignOwnerRows = true
        ..recordTable = 'profiles'
        ..record = {
          'user_id': _userId,
          'full_name': 'Alex Morgan',
          'preferred_measurement_unit': 'metric',
          'created_at': '2026-12-08T00:00:00.000Z',
          'updated_at': '2026-12-08T00:00:00.000Z',
        };
      final repository = SupabaseProfileRepository.withGateway(gateway);

      final loaded = await repository.loadCurrentProfile();
      expect(loaded, isA<ProfileDataSuccess<PersonalProfile?>>());
      expect(
        (loaded as ProfileDataSuccess<PersonalProfile?>).value?.fullName,
        'Alex Morgan',
      );
    },
  );
}

class _FakeProfileTableGateway implements ProfileTableGateway {
  _FakeProfileTableGateway(this.userId);

  String? userId;
  @override
  String? get authenticatedUserId => userId;

  ProfileDataRow? record;
  String? recordTable;
  Object? failure;
  bool returnForeignOwnerRows = false;
  String? lastTable;
  String? lastUserId;
  ProfileDataRow? lastValues;
  int selectCalls = 0;
  int upsertCalls = 0;
  Completer<ProfileDataRow?>? selectCompletion;

  @override
  Future<ProfileDataRow?> selectOwned(String table, String userId) async {
    selectCalls++;
    lastTable = table;
    lastUserId = userId;
    if (failure case final error?) throw error;
    if (selectCompletion case final completion?) return completion.future;
    if (recordTable != null && recordTable != table) return null;
    if (!returnForeignOwnerRows && record?['user_id'] != userId) return null;
    return record;
  }

  @override
  Future<ProfileDataRow> saveOwned(
    String table,
    String userId,
    ProfileDataRow values, {
    DateTime? expectedUpdatedAt,
  }) async {
    upsertCalls++;
    lastTable = table;
    lastUserId = userId;
    if (failure case final error?) throw error;
    if (returnForeignOwnerRows && record != null) {
      lastValues = Map.of(values);
      return record!;
    }
    if (recordTable != null && recordTable != table) record = null;
    if (expectedUpdatedAt != null) {
      final currentTimestamp = DateTime.tryParse(
        record?['updated_at'] as String? ?? '',
      );
      if (currentTimestamp?.toUtc() != expectedUpdatedAt.toUtc()) {
        throw const ProfileGatewayException(ProfileGatewayFailureKind.conflict);
      }
    } else if (record?['user_id'] == userId) {
      throw const ProfileGatewayException(ProfileGatewayFailureKind.conflict);
    }
    lastValues = Map.of(values);
    record = {
      ...values,
      'user_id': userId,
      'created_at': '2026-12-08T00:00:00.000Z',
      'updated_at': '2026-12-08T00:00:00.000Z',
    };
    recordTable = table;
    return record!;
  }
}
