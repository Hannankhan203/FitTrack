import 'package:flutter/widgets.dart';

import 'tracking_preferences_controller.dart';

class TrackingPreferencesControllerScope
    extends InheritedNotifier<TrackingPreferencesController> {
  const TrackingPreferencesControllerScope({
    required TrackingPreferencesController controller,
    required super.child,
    super.key,
  }) : super(notifier: controller);

  static TrackingPreferencesController? maybeOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<
            TrackingPreferencesControllerScope
          >()
          ?.notifier;
}
