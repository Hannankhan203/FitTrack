import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/fitness_profile.dart';
import '../domain/fitness_profile_repository.dart';
import '../domain/fitness_targets.dart';
import '../domain/fitness_targets_repository.dart';
import '../domain/personal_profile.dart';
import '../domain/profile_data_result.dart';
import '../domain/profile_values.dart';
import '../domain/profile_repository.dart';
import 'profile_table_gateway.dart';

abstract class _SupabaseOwnedRepository<T> {
  const _SupabaseOwnedRepository(this._gateway, this._table);

  final ProfileTableGateway _gateway;
  final String _table;

  T decode(ProfileDataRow row);

  ProfileDataRow encode(T value);

  String ownerId(T value);

  DateTime? updatedAt(T value);

  String? get currentUserId => _currentUserId();

  Future<ProfileDataResult<T?>> load() async {
    final userId = _currentUserId();
    if (userId == null) {
      return const ProfileDataFailure(ProfileFailureKind.unauthenticated);
    }
    try {
      final row = await _gateway.selectOwned(_table, userId);
      if (_currentUserId() != userId) {
        return const ProfileDataFailure(ProfileFailureKind.unauthenticated);
      }
      if (row == null) {
        return const ProfileDataSuccess(null);
      }
      final decoded = decode(row);
      if (!_sameOwner(ownerId(decoded), userId)) {
        return const ProfileDataFailure(ProfileFailureKind.ownershipMismatch);
      }
      return ProfileDataSuccess(decoded);
    } on ProfileGatewayException catch (error) {
      return ProfileDataFailure(_mapGatewayFailure(error.kind));
    } on ProfileValidationException {
      return const ProfileDataFailure(ProfileFailureKind.invalidData);
    } on FormatException {
      return const ProfileDataFailure(ProfileFailureKind.invalidData);
    } on Object {
      return const ProfileDataFailure(ProfileFailureKind.unexpected);
    }
  }

  Future<ProfileDataResult<T>> save(T value) async {
    final userId = _currentUserId();
    if (userId == null) {
      return const ProfileDataFailure(ProfileFailureKind.unauthenticated);
    }
    if (!_sameOwner(ownerId(value), userId)) {
      return const ProfileDataFailure(ProfileFailureKind.ownershipMismatch);
    }
    try {
      final values = encode(value)
        ..remove('created_at')
        ..remove('updated_at')
        ..['user_id'] = userId;
      final row = await _gateway.saveOwned(
        _table,
        userId,
        values,
        expectedUpdatedAt: updatedAt(value),
      );
      if (_currentUserId() != userId) {
        return const ProfileDataFailure(ProfileFailureKind.unauthenticated);
      }
      final decoded = decode(row);
      if (!_sameOwner(ownerId(decoded), userId)) {
        return const ProfileDataFailure(ProfileFailureKind.ownershipMismatch);
      }
      return ProfileDataSuccess(decoded);
    } on ProfileGatewayException catch (error) {
      return ProfileDataFailure(_mapGatewayFailure(error.kind));
    } on ProfileValidationException {
      return const ProfileDataFailure(ProfileFailureKind.invalidData);
    } on FormatException {
      return const ProfileDataFailure(ProfileFailureKind.invalidData);
    } on Object {
      return const ProfileDataFailure(ProfileFailureKind.unexpected);
    }
  }

  bool _sameOwner(String left, String right) =>
      left.trim().toLowerCase() == right.trim().toLowerCase();

  String? _currentUserId() {
    final value = _gateway.authenticatedUserId;
    if (value == null || value.trim().isEmpty) return null;
    try {
      return profileUuid(value);
    } on ProfileValidationException {
      return null;
    }
  }

  ProfileFailureKind _mapGatewayFailure(ProfileGatewayFailureKind kind) =>
      switch (kind) {
        ProfileGatewayFailureKind.permissionDenied =>
          ProfileFailureKind.permissionDenied,
        ProfileGatewayFailureKind.invalidData => ProfileFailureKind.invalidData,
        ProfileGatewayFailureKind.unavailable => ProfileFailureKind.unavailable,
        ProfileGatewayFailureKind.conflict => ProfileFailureKind.conflict,
      };
}

class SupabaseProfileRepository
    extends _SupabaseOwnedRepository<PersonalProfile>
    implements ProfileRepository {
  SupabaseProfileRepository(SupabaseClient client)
    : this.withGateway(SupabaseProfileTableGateway(client));

  const SupabaseProfileRepository.withGateway(ProfileTableGateway gateway)
    : super(gateway, 'profiles');

  @override
  PersonalProfile decode(ProfileDataRow row) => PersonalProfile.fromJson(row);

  @override
  ProfileDataRow encode(PersonalProfile value) => value.toJson();

  @override
  String ownerId(PersonalProfile value) => value.userId;

  @override
  DateTime? updatedAt(PersonalProfile value) => value.updatedAt;

  @override
  Future<ProfileDataResult<PersonalProfile?>> loadCurrentProfile() => load();

  @override
  Future<ProfileDataResult<PersonalProfile>> saveProfile(
    PersonalProfile profile,
  ) => save(profile);
}

class SupabaseFitnessProfileRepository
    extends _SupabaseOwnedRepository<FitnessProfile>
    implements FitnessProfileRepository {
  SupabaseFitnessProfileRepository(SupabaseClient client)
    : this.withGateway(SupabaseProfileTableGateway(client));

  const SupabaseFitnessProfileRepository.withGateway(
    ProfileTableGateway gateway,
  ) : super(gateway, 'fitness_profiles');

  @override
  FitnessProfile decode(ProfileDataRow row) => FitnessProfile.fromJson(row);

  @override
  ProfileDataRow encode(FitnessProfile value) => value.toJson();

  @override
  String ownerId(FitnessProfile value) => value.userId;

  @override
  DateTime? updatedAt(FitnessProfile value) => value.updatedAt;

  @override
  Future<ProfileDataResult<FitnessProfile?>> loadCurrentFitnessProfile() =>
      load();

  @override
  Future<ProfileDataResult<FitnessProfile>> saveFitnessProfile(
    FitnessProfile profile,
  ) => save(profile);
}

class SupabaseFitnessTargetsRepository
    extends _SupabaseOwnedRepository<FitnessTargets>
    implements FitnessTargetsRepository {
  SupabaseFitnessTargetsRepository(SupabaseClient client)
    : this.withGateway(SupabaseProfileTableGateway(client));

  const SupabaseFitnessTargetsRepository.withGateway(
    ProfileTableGateway gateway,
  ) : super(gateway, 'fitness_targets');

  @override
  FitnessTargets decode(ProfileDataRow row) => FitnessTargets.fromJson(row);

  @override
  ProfileDataRow encode(FitnessTargets value) => value.toJson();

  @override
  String ownerId(FitnessTargets value) => value.userId;

  @override
  DateTime? updatedAt(FitnessTargets value) => value.updatedAt;

  @override
  Future<ProfileDataResult<FitnessTargets?>> loadCurrentFitnessTargets() =>
      load();

  @override
  Future<ProfileDataResult<FitnessTargets>> saveFitnessTargets(
    FitnessTargets targets,
  ) => save(targets);
}
