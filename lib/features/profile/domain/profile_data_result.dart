enum ProfileFailureKind {
  unauthenticated,
  ownershipMismatch,
  permissionDenied,
  unavailable,
  invalidData,
  conflict,
  unexpected,
}

sealed class ProfileDataResult<T> {
  const ProfileDataResult();
}

final class ProfileDataSuccess<T> extends ProfileDataResult<T> {
  const ProfileDataSuccess(this.value);

  /// A nullable value represents a successful read with no saved row.
  final T value;
}

final class ProfileDataFailure<T> extends ProfileDataResult<T> {
  const ProfileDataFailure(this.kind);

  final ProfileFailureKind kind;
}
