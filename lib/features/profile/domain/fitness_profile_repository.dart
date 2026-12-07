import 'fitness_profile.dart';
import 'profile_data_result.dart';

abstract interface class FitnessProfileRepository {
  String? get currentUserId;

  Future<ProfileDataResult<FitnessProfile?>> loadCurrentFitnessProfile();

  Future<ProfileDataResult<FitnessProfile>> saveFitnessProfile(
    FitnessProfile profile,
  );
}
