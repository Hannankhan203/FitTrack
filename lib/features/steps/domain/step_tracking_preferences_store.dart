enum StepTrackingPreferenceFailureKind {
  invalidOwner,
  storageUnavailable,
}

sealed class StepTrackingPreferenceResult<T> {
  const StepTrackingPreferenceResult();
}

final class StepTrackingPreferenceSuccess<T>
    extends StepTrackingPreferenceResult<T> {
  const StepTrackingPreferenceSuccess(this.value);
  final T value;
}

final class StepTrackingPreferenceFailure<T>
    extends StepTrackingPreferenceResult<T> {
  const StepTrackingPreferenceFailure(this.kind);
  final StepTrackingPreferenceFailureKind kind;
}

/// Owner-scoped persistence contract for the user's explicit opt-in to
/// foreground automatic step tracking.
///
/// Accounts must remain isolated: an unset or new account always defaults to
/// disabled (`false`) and never inherits another account's preference.
abstract interface class StepTrackingPreferencesStore {
  Future<StepTrackingPreferenceResult<bool>> loadEnabled({
    required String ownerUserId,
  });

  Future<StepTrackingPreferenceResult<void>> setEnabled({
    required String ownerUserId,
    required bool enabled,
  });

  Future<StepTrackingPreferenceResult<void>> clear({
    required String ownerUserId,
  });
}
