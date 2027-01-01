import 'workout_reminder_settings.dart';

/// Sanitized native bridge and persistence failure categories for workout and
/// cardio reminder operations.
enum WorkoutReminderFailureKind {
  unsupportedPlatform,
  unavailable,
  invalidOwner,
  ownerMismatch,
  invalidSettings,
  invalidSnapshot,
  invalidArguments,
  schedulingFailed,
  storageError,
  unexpected,
}

sealed class WorkoutReminderResult<T> {
  const WorkoutReminderResult();
}

final class WorkoutReminderSuccess<T> extends WorkoutReminderResult<T> {
  const WorkoutReminderSuccess(this.value);

  final T value;
}

final class WorkoutReminderFailure<T> extends WorkoutReminderResult<T> {
  const WorkoutReminderFailure(
    this.kind, {
    this.state,
    this.validationErrors = const <WorkoutSettingsValidationError>[],
    this.storeStatus,
    this.errorCode,
    this.message,
  });

  final WorkoutReminderFailureKind kind;
  final WorkoutReminderState? state;
  final List<WorkoutSettingsValidationError> validationErrors;
  final String? storeStatus;
  final String? errorCode;
  final String? message;
}

/// Platform-independent repository contract for native Gym and Cardio Reminder
/// scheduling, effective-dated weekday synchronization, completion snapshot
/// updates, OS notification permissions, owner isolation, and notification tap
/// routing.
abstract interface class WorkoutReminderRepository {
  bool get isSupported;

  /// Activates [ownerUserId] natively, isolating transient runtime state from
  /// any prior user while preserving dormant per-owner preferences and
  /// rescheduling active reminders for that owner.
  Future<WorkoutReminderResult<WorkoutReminderState>> activateOwner(
    String ownerUserId,
  );

  /// Clears active owner state and cancels pending workout alarms and active
  /// notifications while preserving dormant per-owner preferences on disk.
  Future<WorkoutReminderResult<WorkoutReminderState>> signOut();

  /// Reads the active owner's persisted settings, runtime state, and permission
  /// snapshot without prompting for OS permissions.
  Future<WorkoutReminderResult<WorkoutReminderState>> getSettings({
    String? ownerUserId,
  });

  /// Persists reminder timing, frequency, master switch, and selected weekdays
  /// (plus optional [scheduleHistory]) and reconciles the native schedule.
  Future<WorkoutReminderResult<WorkoutReminderState>> saveSettings({
    required String ownerUserId,
    required WorkoutReminderSettings settings,
    bool includeScheduleHistory = false,
  });

  /// Updates only the master toggle while preserving all saved timing,
  /// frequency, spacing, and weekday settings natively.
  Future<WorkoutReminderResult<WorkoutReminderState>> setMasterEnabled({
    required String ownerUserId,
    required bool masterEnabled,
  });

  /// Synchronizes the owner's training weekday selection and/or full
  /// effective-dated [scheduleHistory] from Tracking Preferences and
  /// reconciles native scheduling.
  Future<WorkoutReminderResult<WorkoutReminderState>> syncWeekdaySchedule({
    required String ownerUserId,
    Set<int>? weekdays,
    String? effectiveFromDateKey,
    List<WorkoutWeekdayScheduleEntry>? scheduleHistory,
  });

  /// Synchronizes an authoritative daily completion snapshot for [ownerUserId]
  /// on `snapshot.dateKey`, suppressing remaining reminders today when
  /// `completed == true`.
  Future<WorkoutReminderResult<WorkoutReminderState>> syncCompletionSnapshot({
    required String ownerUserId,
    required WorkoutReminderDailyCompletionSnapshot snapshot,
  });

  /// Cancels any pending native workout reminder alarm and active notification.
  Future<WorkoutReminderResult<WorkoutReminderState>> cancelPendingReminders();

  /// Reads notification permission and Android channel state without prompting.
  Future<WorkoutReminderResult<WorkoutNotificationPermissionSnapshot>>
  getNotificationPermissionStatus();

  /// Triggers an OS permission prompt strictly for an explicit user action.
  Future<WorkoutReminderResult<WorkoutNotificationPermissionSnapshot>>
  requestNotificationPermission();

  /// Opens the Android notification settings page for FitTrack.
  Future<WorkoutReminderResult<bool>> openNotificationSettings();

  /// Consumes any buffered cold-start notification tap destination.
  Future<WorkoutNotificationDestination?> consumePendingDestination();

  /// Registers or clears the warm-start notification destination listener.
  void setDestinationHandler(
    void Function(WorkoutNotificationDestination destination)? handler,
  );
}
