import 'package:flutter/widgets.dart';

import 'notification_preferences_controller.dart';

class NotificationPreferencesControllerScope
    extends InheritedNotifier<NotificationPreferencesController> {
  const NotificationPreferencesControllerScope({
    required NotificationPreferencesController controller,
    required super.child,
    super.key,
  }) : super(notifier: controller);

  static NotificationPreferencesController? maybeOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<
            NotificationPreferencesControllerScope
          >()
          ?.notifier;
}
