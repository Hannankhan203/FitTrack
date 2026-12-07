import 'fitness_profile_repository.dart';
import 'fitness_targets_repository.dart';
import 'profile_repository.dart';

class ProfileDataRepositories {
  const ProfileDataRepositories({
    required this.profile,
    required this.fitnessProfile,
    required this.fitnessTargets,
  });

  final ProfileRepository profile;
  final FitnessProfileRepository fitnessProfile;
  final FitnessTargetsRepository fitnessTargets;
}
