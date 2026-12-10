import 'package:flutter/widgets.dart';

import 'appearance_controller.dart';

class AppearanceControllerScope
    extends InheritedNotifier<AppearanceController> {
  const AppearanceControllerScope({
    required AppearanceController controller,
    required super.child,
    super.key,
  }) : super(notifier: controller);

  static AppearanceController? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<AppearanceControllerScope>()
      ?.notifier;

  static AppearanceController of(BuildContext context) =>
      maybeOf(context) ??
      (throw FlutterError('AppearanceControllerScope not found in context.'));
}
