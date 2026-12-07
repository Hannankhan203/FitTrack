import 'fitness_targets.dart';
import 'profile_data_result.dart';

abstract interface class FitnessTargetsRepository {
  String? get currentUserId;

  Future<ProfileDataResult<FitnessTargets?>> loadCurrentFitnessTargets();

  Future<ProfileDataResult<FitnessTargets>> saveFitnessTargets(
    FitnessTargets targets,
  );
}
