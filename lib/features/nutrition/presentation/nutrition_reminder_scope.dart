import 'package:flutter/widgets.dart';

import 'nutrition_reminder_controller.dart';

/// Inherited scope exposing the app-level [NutritionReminderController].
class NutritionReminderScope
    extends InheritedNotifier<NutritionReminderController> {
  const NutritionReminderScope({
    required NutritionReminderController controller,
    required super.child,
    super.key,
  }) : super(notifier: controller);

  static NutritionReminderController? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<NutritionReminderScope>()
      ?.notifier;

  static NutritionReminderController of(BuildContext context) =>
      maybeOf(context) ??
      (throw FlutterError('NutritionReminderScope not found in context.'));
}
