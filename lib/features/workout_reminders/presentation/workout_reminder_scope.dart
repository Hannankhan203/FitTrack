import 'package:flutter/widgets.dart';

import '../domain/workout_reminder_repository.dart';
import '../domain/workout_reminder_settings.dart';
import 'workout_reminder_controller.dart';

/// Inherited scope exposing the app-level [WorkoutReminderController].
class WorkoutReminderScope
    extends InheritedNotifier<WorkoutReminderController> {
  const WorkoutReminderScope({
    required WorkoutReminderController controller,
    required super.child,
    super.key,
  }) : super(notifier: controller);

  static WorkoutReminderController? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<WorkoutReminderScope>()
      ?.notifier;

  static WorkoutReminderController of(BuildContext context) =>
      maybeOf(context) ??
      (throw FlutterError('WorkoutReminderScope not found in context.'));

  static WorkoutReminderSettings? settingsOf(BuildContext context) =>
      maybeOf(context)?.settings;

  static WorkoutNotificationPermissionSnapshot? permissionOf(
    BuildContext context,
  ) => maybeOf(context)?.permission;

  static WorkoutReminderState? stateOf(BuildContext context) =>
      maybeOf(context)?.reminderState;

  /// Triggers an asynchronous workout/cardio completion sync if a
  /// [WorkoutReminderScope] is mounted above [context].
  ///
  /// Uses [BuildContext.getInheritedWidgetOfExactType] so it is safe to call
  /// from event/mutation handlers without registering build dependencies, and
  /// acts as a safe no-op in isolated widget tests.
  static Future<WorkoutReminderResult<WorkoutReminderState>?>
  syncCompletionIfPresent(
    BuildContext context, {
    String? ownerUserId,
    DateTime? localDate,
    String? dateKey,
    bool? knownCompleted,
    Future<bool?> Function(String ownerUserId, String dateKey)? completionQuery,
    int? capturedAtEpochMs,
  }) {
    if (!context.mounted) {
      return Future<WorkoutReminderResult<WorkoutReminderState>?>.value(null);
    }
    final controller = context
        .getInheritedWidgetOfExactType<WorkoutReminderScope>()
        ?.notifier;
    if (controller == null) {
      return Future<WorkoutReminderResult<WorkoutReminderState>?>.value(null);
    }
    return controller.syncCompletionIfPresent(
      ownerUserId: ownerUserId,
      localDate: localDate,
      dateKey: dateKey,
      knownCompleted: knownCompleted,
      completionQuery: completionQuery,
      capturedAtEpochMs: capturedAtEpochMs,
    );
  }
}
