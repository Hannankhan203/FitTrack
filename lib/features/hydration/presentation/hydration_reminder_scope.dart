import 'dart:async';

import 'package:flutter/widgets.dart';

import '../domain/hydration_goal.dart';
import 'hydration_reminder_controller.dart';

/// Inherited scope exposing the app-level [HydrationReminderController].
class HydrationReminderScope
    extends InheritedNotifier<HydrationReminderController> {
  const HydrationReminderScope({
    required HydrationReminderController controller,
    required super.child,
    super.key,
  }) : super(notifier: controller);

  static HydrationReminderController? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<HydrationReminderScope>()
      ?.notifier;

  static HydrationReminderController of(BuildContext context) =>
      maybeOf(context) ??
      (throw FlutterError('HydrationReminderScope not found in context.'));

  /// Triggers an asynchronous hydration progress/goal snapshot sync if a
  /// [HydrationReminderScope] is mounted above [context].
  ///
  /// Uses [BuildContext.getInheritedWidgetOfExactType] so it is safe to invoke
  /// from async mutation handlers without registering build dependencies, and
  /// acts as a safe no-op in isolated widget tests.
  static void syncProgressIfPresent(
    BuildContext context, {
    int? knownTotalMl,
    DateTime? knownTotalDate,
    HydrationGoal? knownGoal,
    bool hasKnownGoal = false,
  }) {
    if (!context.mounted) return;
    final controller = context
        .getInheritedWidgetOfExactType<HydrationReminderScope>()
        ?.notifier;
    if (controller == null) return;
    unawaited(
      controller.syncHydrationProgress(
        knownTotalMl: knownTotalMl,
        knownTotalDate: knownTotalDate,
        knownGoal: knownGoal,
        hasKnownGoal: hasKnownGoal,
      ),
    );
  }
}
