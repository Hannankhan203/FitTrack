import 'package:fittrack/features/profile/domain/fitness_profile.dart';
import 'package:fittrack/features/profile/domain/fitness_profile_repository.dart';
import 'package:fittrack/features/profile/domain/fitness_targets.dart';
import 'package:fittrack/features/profile/domain/fitness_targets_repository.dart';
import 'package:fittrack/features/profile/domain/personal_profile.dart';
import 'package:fittrack/features/profile/domain/profile_data_repositories.dart';
import 'package:fittrack/features/profile/domain/profile_data_result.dart';
import 'package:fittrack/features/profile/domain/profile_repository.dart';
import 'package:fittrack/features/profile/domain/profile_values.dart';

const fakeProfileUserId = '123e4567-e89b-42d3-a456-426614174000';

class FakeProfileRepositories {
  FakeProfileRepositories({
    PersonalProfile? existingProfile,
    FitnessProfile? existingFitnessProfile,
    FitnessTargets? existingTargets,
  }) : profile = FakeProfileRepository(existingProfile),
       fitness = FakeFitnessProfileRepository(existingFitnessProfile),
       targets = FakeFitnessTargetsRepository(existingTargets);

  final FakeProfileRepository profile;
  final FakeFitnessProfileRepository fitness;
  final FakeFitnessTargetsRepository targets;

  ProfileDataRepositories get bundle => ProfileDataRepositories(
    profile: profile,
    fitnessProfile: fitness,
    fitnessTargets: targets,
  );
}

class FakeProfileRepository implements ProfileRepository {
  FakeProfileRepository(this.existingProfile);

  String? ownerUserId = fakeProfileUserId;
  PersonalProfile? existingProfile;
  int loadCalls = 0;
  int saveCalls = 0;
  final savedProfiles = <PersonalProfile>[];
  ProfileDataResult<PersonalProfile?>? loadOverride;
  final saveResults = <ProfileDataResult<PersonalProfile>>[];

  @override
  String? get currentUserId => ownerUserId;

  @override
  Future<ProfileDataResult<PersonalProfile?>> loadCurrentProfile() async {
    loadCalls++;
    return loadOverride ?? ProfileDataSuccess(existingProfile);
  }

  @override
  Future<ProfileDataResult<PersonalProfile>> saveProfile(
    PersonalProfile profile,
  ) async {
    saveCalls++;
    savedProfiles.add(profile);
    if (saveResults.isNotEmpty) return saveResults.removeAt(0);
    existingProfile = profile;
    return ProfileDataSuccess(profile);
  }
}

class FakeFitnessProfileRepository implements FitnessProfileRepository {
  FakeFitnessProfileRepository(this.existingProfile);

  String? ownerUserId = fakeProfileUserId;
  FitnessProfile? existingProfile;
  int loadCalls = 0;
  int saveCalls = 0;
  final savedProfiles = <FitnessProfile>[];
  ProfileDataResult<FitnessProfile?>? loadOverride;
  final saveResults = <ProfileDataResult<FitnessProfile>>[];

  @override
  String? get currentUserId => ownerUserId;

  @override
  Future<ProfileDataResult<FitnessProfile?>> loadCurrentFitnessProfile() async {
    loadCalls++;
    return loadOverride ?? ProfileDataSuccess(existingProfile);
  }

  @override
  Future<ProfileDataResult<FitnessProfile>> saveFitnessProfile(
    FitnessProfile profile,
  ) async {
    saveCalls++;
    savedProfiles.add(profile);
    if (saveResults.isNotEmpty) return saveResults.removeAt(0);
    existingProfile = profile;
    return ProfileDataSuccess(profile);
  }
}

class FakeFitnessTargetsRepository implements FitnessTargetsRepository {
  FakeFitnessTargetsRepository(this.existingTargets);

  String? ownerUserId = fakeProfileUserId;
  FitnessTargets? existingTargets;
  int loadCalls = 0;
  int saveCalls = 0;
  final savedTargets = <FitnessTargets>[];
  ProfileDataResult<FitnessTargets?>? loadOverride;
  final saveResults = <ProfileDataResult<FitnessTargets>>[];

  @override
  String? get currentUserId => ownerUserId;

  @override
  Future<ProfileDataResult<FitnessTargets?>> loadCurrentFitnessTargets() async {
    loadCalls++;
    return loadOverride ?? ProfileDataSuccess(existingTargets);
  }

  @override
  Future<ProfileDataResult<FitnessTargets>> saveFitnessTargets(
    FitnessTargets targets,
  ) async {
    saveCalls++;
    savedTargets.add(targets);
    if (saveResults.isNotEmpty) return saveResults.removeAt(0);
    existingTargets = targets;
    return ProfileDataSuccess(targets);
  }
}

PersonalProfile existingPersonalProfile({String fullName = 'Alex Morgan'}) =>
    PersonalProfile(
      userId: fakeProfileUserId,
      fullName: fullName,
      preferredMeasurementUnit: MeasurementSystem.metric,
      heightCm: 180,
    );

FitnessProfile existingFitnessProfile() => FitnessProfile(
  userId: fakeProfileUserId,
  currentWeightKg: 75,
  preferredWeightUnit: WeightUnit.kg,
  activityLevel: ActivityLevel.moderatelyActive,
  experienceLevel: FitnessExperience.beginner,
  goalCategory: FitnessGoalCategory.maintainWeight,
);
