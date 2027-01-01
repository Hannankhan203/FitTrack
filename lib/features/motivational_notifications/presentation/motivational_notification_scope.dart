import 'package:flutter/widgets.dart';

import '../domain/motivational_notification_settings.dart';
import 'motivational_notification_controller.dart';

/// Inherited scope exposing the app-level [MotivationalNotificationController].
class MotivationalNotificationScope
    extends InheritedNotifier<MotivationalNotificationController> {
  const MotivationalNotificationScope({
    required MotivationalNotificationController controller,
    required super.child,
    super.key,
  }) : super(notifier: controller);

  static MotivationalNotificationController? maybeOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<MotivationalNotificationScope>()
          ?.notifier;

  static MotivationalNotificationController of(BuildContext context) =>
      maybeOf(context) ??
      (throw FlutterError(
        'MotivationalNotificationScope not found in context.',
      ));

  static MotivationalNotificationSettings? settingsOf(BuildContext context) =>
      maybeOf(context)?.settings;

  static MotivationalNotificationPermissionSnapshot? permissionOf(
    BuildContext context,
  ) => maybeOf(context)?.permission;

  static MotivationalNotificationState? stateOf(BuildContext context) =>
      maybeOf(context)?.notificationState;
}
