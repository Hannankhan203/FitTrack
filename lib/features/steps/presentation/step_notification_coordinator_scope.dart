import 'package:flutter/widgets.dart';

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
}
