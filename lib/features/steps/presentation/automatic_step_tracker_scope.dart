import 'package:flutter/widgets.dart';

import 'automatic_step_tracker_controller.dart';

/// Inherited scope exposing the app-level [AutomaticStepTrackerController].
///
/// Mirrors FitTrack's existing controller-scope pattern
/// (`AppearanceControllerScope`, `NotificationPreferencesControllerScope`).
class AutomaticStepTrackerScope
    extends InheritedNotifier<AutomaticStepTrackerController> {
  const AutomaticStepTrackerScope({
    required AutomaticStepTrackerController controller,
    required super.child,
    super.key,
  }) : super(notifier: controller);

  static AutomaticStepTrackerController? maybeOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<AutomaticStepTrackerScope>()
          ?.notifier;

  static AutomaticStepTrackerController of(BuildContext context) =>
      maybeOf(context) ??
      (throw FlutterError('AutomaticStepTrackerScope not found in context.'));
}
