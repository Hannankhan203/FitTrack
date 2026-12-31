import 'meal_entry.dart';
import 'nutrition_reminder_settings.dart';

/// Sanitized native bridge and persistence failure categories for Nutrition
/// Meal Reminder operations.
enum NutritionReminderFailureKind {
  unsupportedPlatform,
  unavailable,
  invalidOwner,
  ownerMismatch,
  invalidMealType,
  invalidSettings,
  invalidArguments,
  schedulingFailed,
  storageError,
  unexpected,
}

sealed class NutritionReminderResult<T> {
  const NutritionReminderResult();
}

final class NutritionReminderSuccess<T> extends NutritionReminderResult<T> {
  const NutritionReminderSuccess(this.value);

  final T value;
}

final class NutritionReminderFailure<T> extends NutritionReminderResult<T> {
  const NutritionReminderFailure(
    this.kind, {
    this.state,
    this.validationError,
    this.mealType,
    this.storeStatus,
    this.errorCode,
    this.message,
  });

  final NutritionReminderFailureKind kind;
  final NutritionReminderState? state;
  final NutritionReminderValidationError? validationError;
  final MealType? mealType;
  final String? storeStatus;
  final String? errorCode;
  final String? message;
}

/// Platform-independent repository contract for the native Android Nutrition
/// Meal Reminder system.
abstract interface class NutritionReminderRepository {
  bool get isSupported;

  Future<NutritionReminderResult<NutritionReminderState>> activateOwner(
    String ownerUserId,
  );

  Future<NutritionReminderResult<NutritionReminderState>> getSettings({
    String? ownerUserId,
  });

  Future<NutritionReminderResult<NutritionReminderState>> saveSettings({
    required String ownerUserId,
    required NutritionReminderSettings settings,
  });

  Future<NutritionReminderResult<NutritionReminderState>> setMasterEnabled({
    required String ownerUserId,
    required bool masterEnabled,
  });

  Future<NutritionReminderResult<NutritionReminderState>> updateMealConfig({
    required String ownerUserId,
    required MealType mealType,
    required bool enabled,
    required int minuteOfDay,
  });

  Future<NutritionReminderResult<NutritionReminderState>> signOut();

  Future<NutritionReminderResult<NutritionNotificationPermissionSnapshot>>
  getNotificationPermissionStatus();

  /// Triggers an OS notification permission prompt **only** for explicit user
  /// interaction. Never called automatically during startup.
  Future<NutritionReminderResult<NutritionNotificationPermissionSnapshot>>
  requestNotificationPermission();

  Future<NutritionReminderResult<bool>> openNotificationSettings();

  Future<NutritionNotificationDestination?> consumePendingDestination();

  void setDestinationHandler(
    void Function(NutritionNotificationDestination destination)? handler,
  );
}
