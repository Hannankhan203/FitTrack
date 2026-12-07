import 'personal_profile.dart';
import 'profile_data_result.dart';

abstract interface class ProfileRepository {
  String? get currentUserId;

  Future<ProfileDataResult<PersonalProfile?>> loadCurrentProfile();

  Future<ProfileDataResult<PersonalProfile>> saveProfile(
    PersonalProfile profile,
  );
}
