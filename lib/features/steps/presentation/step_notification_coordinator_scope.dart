import 'dart:async';

import 'package:flutter/widgets.dart';

import 'automatic_step_tracker_scope.dart';
import 'step_notification_coordinator.dart';

/// Inherited scope exposing the app-level [StepNotificationCoordinator].
///
/// Mirrors FitTrack's existing controller-scope pattern
/// (`AutomaticStepTrackerScope`, `NotificationPreferencesControllerScope`).
class StepNotificationCoordinatorScope
    extends InheritedNotifier<StepNotificationCoordinator> {
  const StepNotificationCoordinatorScope({
    required StepNotificationCoordinator coordinator,
    required super.child,
    super.key,
  }) : super(notifier: coordinator);

  static StepNotificationCoordinator? maybeOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<
            StepNotificationCoordinatorScope
          >()
          ?.notifier;

  static StepNotificationCoordinator of(BuildContext context) =>
      maybeOf(context) ??
      (throw FlutterError(
        'StepNotificationCoordinatorScope not found in context.',
      ));

  /// Refreshes owner-scoped profile and weight notification metrics if a
  /// coordinator or tracker scope is present above [context].
  ///
  /// Uses [BuildContext.getInheritedWidgetOfExactType] so it is safe to invoke
  /// from asynchronous save or delete handlers without registering build
  /// dependencies. No-op in isolated widget trees without step tracking.
  static void refreshMetricsIfPresent(BuildContext context) {
    if (!context.mounted) return;
    final coordinator = context
        .getInheritedWidgetOfExactType<StepNotificationCoordinatorScope>()
        ?.notifier;
    if (coordinator != null) {
      unawaited(coordinator.refreshMetrics());
      return;
    }
    final tracker = context
        .getInheritedWidgetOfExactType<AutomaticStepTrackerScope>()
        ?.notifier;
    if (tracker != null) {
      unawaited(tracker.refreshNotificationMetrics());
    }
  }
}
