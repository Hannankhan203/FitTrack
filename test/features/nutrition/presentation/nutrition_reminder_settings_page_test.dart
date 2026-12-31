import 'dart:async';

import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/nutrition/domain/meal_entry.dart';
import 'package:fittrack/features/nutrition/domain/nutrition_reminder_repository.dart';
import 'package:fittrack/features/nutrition/domain/nutrition_reminder_settings.dart';
import 'package:fittrack/features/nutrition/presentation/nutrition_reminder_controller.dart';
import 'package:fittrack/features/nutrition/presentation/nutrition_reminder_scope.dart';
import 'package:fittrack/features/nutrition/presentation/nutrition_reminder_settings_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_nutrition_reminder_repository.dart';

const _owner = '123e4567-e89b-42d3-a456-426614174021';

Widget _wrapPage({
  NutritionReminderController? controller,
  bool provideViaScope = true,
  ThemeData? theme,
  double textScale = 1.0,
  Widget? child,
}) {
  final page =
      child ??
      NutritionReminderSettingsPage(
        controller: provideViaScope ? null : controller,
      );
  final app = MaterialApp(
    theme: theme ?? AppTheme.light,
    builder: (context, content) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        alwaysUse24HourFormat: true,
        disableAnimations: true,
        textScaler: TextScaler.linear(textScale),
      ),
      child: content!,
    ),
    home: page,
  );
  if (provideViaScope && controller != null) {
    return NutritionReminderScope(controller: controller, child: app);
  }
  return app;
}

void main() {
  group('NutritionReminderSettingsPage', () {
    testWidgets(
      'shows initial loading card while owner state is loading, then renders loaded defaults without requesting permission',
      (tester) async {
        final repo = FakeNutritionReminderRepository();
        final gate =
            Completer<NutritionReminderResult<NutritionReminderState>>();
        repo.activateGate = gate;

        final controller = NutritionReminderController(repository: repo);
        addTearDown(controller.dispose);

        final syncFuture = controller.syncOwner(_owner);

        await tester.pumpWidget(_wrapPage(controller: controller));
        await tester.pump();

        expect(
          find.byKey(const Key('nutrition_reminder_loading_card')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('nutrition_reminder_master_card')),
          findsNothing,
        );
        expect(repo.requestPermissionCalls, 0);

        repo.activateGate = null;
        repo
          ..activeOwnerUserId = _owner
          ..preservedSettingsByOwner[_owner] =
              NutritionReminderSettings.defaults();
        gate.complete(
          NutritionReminderSuccess<NutritionReminderState>(
            repo.buildState(owner: _owner),
          ),
        );
        await syncFuture;
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('nutrition_reminder_loading_card')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('nutrition_reminder_master_card')),
          findsOneWidget,
        );
        expect(
          tester
              .widget<SwitchListTile>(
                find.byKey(const Key('nutrition_reminder_master_switch')),
              )
              .value,
          isFalse,
        );
        expect(
          find.text(
            'Turn on Nutrition reminders above to edit or activate these alerts. Your saved preferences are kept.',
          ),
          findsOneWidget,
        );

        for (final meal in MealType.values) {
          final window = NutritionMealTimeWindow.forMeal(meal);
          final expectedTime = formatNutritionMinuteOfDay(
            window.defaultMinuteOfDay,
          );
          final expectedWindow =
              'Allowed ${formatNutritionMinuteOfDay(window.minMinuteOfDay)}–${formatNutritionMinuteOfDay(window.maxMinuteOfDay)}';

          expect(
            tester
                .widget<Switch>(
                  find.byKey(Key('nutrition_reminder_switch_${meal.id}')),
                )
                .value,
            isTrue,
          );
          expect(
            tester
                .widget<Switch>(
                  find.byKey(Key('nutrition_reminder_switch_${meal.id}')),
                )
                .onChanged,
            isNull,
          );
          expect(
            tester
                .widget<OutlinedButton>(
                  find.byKey(Key('nutrition_reminder_time_${meal.id}')),
                )
                .onPressed,
            isNull,
          );
          expect(
            find.descendant(
              of: find.byKey(Key('nutrition_reminder_time_${meal.id}')),
              matching: find.text(expectedTime),
            ),
            findsOneWidget,
          );
          expect(
            tester
                .widget<Text>(
                  find.byKey(Key('nutrition_reminder_window_${meal.id}')),
                )
                .data,
            expectedWindow,
          );
        }
        expect(repo.requestPermissionCalls, 0);
      },
    );

    testWidgets(
      'toggles master switch on and off while preserving individual meal preferences',
      (tester) async {
        final repo = FakeNutritionReminderRepository();
        final controller = NutritionReminderController(repository: repo);
        addTearDown(controller.dispose);
        await controller.syncOwner(_owner);

        await tester.pumpWidget(_wrapPage(controller: controller));
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const Key('nutrition_reminder_master_switch')),
        );
        await tester.pumpAndSettle();

        expect(repo.setMasterEnabledCalls, 1);
        expect(repo.masterEnabledLog.single.masterEnabled, isTrue);
        expect(controller.settings.masterEnabled, isTrue);
        expect(
          find.byKey(const Key('nutrition_reminder_save_success')),
          findsOneWidget,
        );
        expect(find.text('Nutrition reminders turned on.'), findsOneWidget);
        expect(
          find.text('Choose which meals send reminders and when.'),
          findsOneWidget,
        );

        for (final meal in MealType.values) {
          expect(
            tester
                .widget<Switch>(
                  find.byKey(Key('nutrition_reminder_switch_${meal.id}')),
                )
                .onChanged,
            isNotNull,
          );
          expect(
            tester
                .widget<OutlinedButton>(
                  find.byKey(Key('nutrition_reminder_time_${meal.id}')),
                )
                .onPressed,
            isNotNull,
          );
        }

        // Disable lunch individually, then toggle master off and back on.
        await tester.ensureVisible(
          find.byKey(const Key('nutrition_reminder_switch_lunch')),
        );
        await tester.tap(
          find.byKey(const Key('nutrition_reminder_switch_lunch')),
        );
        await tester.pumpAndSettle();

        expect(repo.updateMealConfigCalls, 1);
        expect(controller.settings.lunch.enabled, isFalse);
        expect(find.text('Lunch reminder turned off.'), findsOneWidget);

        await tester.ensureVisible(
          find.byKey(const Key('nutrition_reminder_master_switch')),
        );
        await tester.tap(
          find.byKey(const Key('nutrition_reminder_master_switch')),
        );
        await tester.pumpAndSettle();

        expect(controller.settings.masterEnabled, isFalse);
        expect(controller.settings.lunch.enabled, isFalse);
        expect(controller.settings.breakfast.enabled, isTrue);
        expect(
          find.text(
            'Nutrition reminders turned off. Your meal times are saved.',
          ),
          findsOneWidget,
        );

        await tester.tap(
          find.byKey(const Key('nutrition_reminder_master_switch')),
        );
        await tester.pumpAndSettle();

        expect(controller.settings.masterEnabled, isTrue);
        expect(controller.settings.lunch.enabled, isFalse);
        expect(controller.settings.breakfast.enabled, isTrue);
      },
    );

    testWidgets(
      'time picker enforces approved window options, supports cancel without saving, and persists confirmed selection',
      (tester) async {
        final repo = FakeNutritionReminderRepository();
        repo.preservedSettingsByOwner[_owner] =
            NutritionReminderSettings.defaults(masterEnabled: true);
        final controller = NutritionReminderController(repository: repo);
        addTearDown(controller.dispose);
        await controller.syncOwner(_owner);

        await tester.pumpWidget(_wrapPage(controller: controller));
        await tester.pumpAndSettle();

        final breakfastTrigger = find.byKey(
          const Key('nutrition_reminder_time_breakfast'),
        );
        await tester.ensureVisible(breakfastTrigger);
        await tester.tap(breakfastTrigger);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('nutrition_time_picker_dialog_breakfast')),
          findsOneWidget,
        );
        expect(find.text('Breakfast reminder time'), findsOneWidget);

        // Out-of-window and off-increment times must not be offered.
        expect(
          find.byKey(const Key('nutrition_time_option_285')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('nutrition_time_option_485')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('nutrition_time_option_675')),
          findsNothing,
        );

        // Cancel leaves settings unchanged.
        await tester.tap(find.byKey(const Key('nutrition_time_picker_cancel')));
        await tester.pumpAndSettle();
        expect(repo.updateMealConfigCalls, 0);
        expect(controller.settings.breakfast.minuteOfDay, 8 * 60);

        // Re-open, select 08:30 (510), and confirm.
        await tester.tap(breakfastTrigger);
        await tester.pumpAndSettle();
        final option510 = find.byKey(const Key('nutrition_time_option_510'));
        await tester.ensureVisible(option510);
        await tester.tap(option510);
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('nutrition_time_picker_confirm')),
        );
        await tester.pumpAndSettle();

        expect(repo.updateMealConfigCalls, 1);
        expect(repo.updatedMealsLog.single.mealType, MealType.breakfast);
        expect(repo.updatedMealsLog.single.minuteOfDay, 510);
        expect(controller.settings.breakfast.minuteOfDay, 510);
        expect(
          find.text('Breakfast reminder updated to 08:30.'),
          findsOneWidget,
        );
      },
    );

    testWidgets('time picker dialog rejects an out-of-window time on confirm', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrapPage(
          child: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                key: const Key('open_invalid_picker'),
                onPressed: () => showNutritionMealTimePickerDialog(
                  context: context,
                  mealType: MealType.breakfast,
                  initialMinuteOfDay: 14 * 60, // Outside 05:00–11:00 window
                ),
                child: const Text('Open picker'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('open_invalid_picker')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('nutrition_time_picker_dialog_breakfast')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('nutrition_time_picker_confirm')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('nutrition_time_picker_validation_error')),
        findsOneWidget,
      );
      expect(
        find.text('Breakfast reminder time must be between 05:00 and 11:00.'),
        findsOneWidget,
      );
      // Dialog remains open because validation rejected confirmation.
      expect(
        find.byKey(const Key('nutrition_time_picker_dialog_breakfast')),
        findsOneWidget,
      );
    });

    testWidgets(
      'displays permission states and requests permission only on explicit user tap',
      (tester) async {
        final repo =
            FakeNutritionReminderRepository(
                permission: const NutritionNotificationPermissionSnapshot(
                  status: NutritionNotificationPermissionStatus.denied,
                  notificationsEnabled: true,
                  channelEnabled: true,
                  runtimePermissionGranted: false,
                  canShowNotification: false,
                  hasRequestedPermission: false,
                  channelState: NutritionChannelState.enabled,
                ),
              )
              ..permissionAfterRequest =
                  const NutritionNotificationPermissionSnapshot(
                    status: NutritionNotificationPermissionStatus.granted,
                    notificationsEnabled: true,
                    channelEnabled: true,
                    runtimePermissionGranted: true,
                    canShowNotification: true,
                    hasRequestedPermission: true,
                    channelState: NutritionChannelState.enabled,
                  );

        final controller = NutritionReminderController(repository: repo);
        addTearDown(controller.dispose);
        await controller.syncOwner(_owner);

        await tester.pumpWidget(_wrapPage(controller: controller));
        await tester.pumpAndSettle();

        expect(repo.requestPermissionCalls, 0);
        expect(find.text('Notification permission needed'), findsOneWidget);
        expect(
          find.byKey(const Key('nutrition_permission_allow_button')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('nutrition_permission_open_settings_button')),
          findsNothing,
        );

        await tester.tap(
          find.byKey(const Key('nutrition_permission_allow_button')),
        );
        await tester.pumpAndSettle();

        expect(repo.requestPermissionCalls, 1);
        expect(find.text('Notifications allowed'), findsOneWidget);
        expect(
          find.byKey(const Key('nutrition_permission_allow_button')),
          findsNothing,
        );

        // Permanently denied / blocked shows Open notification settings action.
        repo.permission = const NutritionNotificationPermissionSnapshot(
          status: NutritionNotificationPermissionStatus.permanentlyDenied,
          notificationsEnabled: true,
          channelEnabled: true,
          runtimePermissionGranted: false,
          canShowNotification: false,
          hasRequestedPermission: true,
          channelState: NutritionChannelState.enabled,
        );
        await controller.refreshPermission();
        await tester.pumpAndSettle();

        expect(find.text('Notifications blocked in settings'), findsOneWidget);
        expect(
          find.byKey(const Key('nutrition_permission_open_settings_button')),
          findsOneWidget,
        );

        repo.openNotificationSettingsResult = false;
        await tester.tap(
          find.byKey(const Key('nutrition_permission_open_settings_button')),
        );
        await tester.pumpAndSettle();

        expect(repo.openNotificationSettingsCalls, 1);
        expect(
          find.text(
            'Unable to open Android notification settings on this device.',
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'shows saving progress indicator during in-flight mutation and surfaces scheduling failure feedback',
      (tester) async {
        final repo = FakeNutritionReminderRepository();
        final controller = NutritionReminderController(repository: repo);
        addTearDown(controller.dispose);
        await controller.syncOwner(_owner);

        await tester.pumpWidget(_wrapPage(controller: controller));
        await tester.pumpAndSettle();

        final gate =
            Completer<NutritionReminderResult<NutritionReminderState>>();
        repo.masterGate = gate;

        await tester.tap(
          find.byKey(const Key('nutrition_reminder_master_switch')),
        );
        await tester.pump();

        expect(
          find.byKey(const Key('nutrition_reminder_saving_indicator')),
          findsOneWidget,
        );
        expect(
          tester
              .widget<SwitchListTile>(
                find.byKey(const Key('nutrition_reminder_master_switch')),
              )
              .onChanged,
          isNull,
        );

        repo.masterGate = null;
        repo
          ..activeOwnerUserId = _owner
          ..preservedSettingsByOwner[_owner] =
              NutritionReminderSettings.defaults(masterEnabled: true);
        gate.complete(
          NutritionReminderFailure<NutritionReminderState>(
            NutritionReminderFailureKind.schedulingFailed,
            state: repo.buildState(
              owner: _owner,
              scheduleStatusOverride:
                  NutritionScheduleSyncStatus.scheduleFailed,
              hasPendingAlarmOverride: false,
              mealScheduleStatusOverrides:
                  const <MealType, NutritionScheduleSyncStatus>{
                    MealType.breakfast:
                        NutritionScheduleSyncStatus.scheduleFailed,
                  },
            ),
            message: 'Alarm scheduling failed for breakfast.',
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('nutrition_reminder_saving_indicator')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('nutrition_reminder_error_banner')),
          findsOneWidget,
        );
        expect(
          find.text('Alarm scheduling failed for breakfast.'),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('nutrition_reminder_meal_error_breakfast')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'renders signed-out, unsupported-platform, and unsupported-schema states safely',
      (tester) async {
        // Signed-out state
        final signedOutRepo = FakeNutritionReminderRepository();
        final signedOutController = NutritionReminderController(
          repository: signedOutRepo,
        );
        addTearDown(signedOutController.dispose);
        await signedOutController.syncOwner(null);

        await tester.pumpWidget(_wrapPage(controller: signedOutController));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('nutrition_reminder_signed_out_banner')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('nutrition_reminder_master_card')),
          findsOneWidget,
        );
        expect(
          tester
              .widget<SwitchListTile>(
                find.byKey(const Key('nutrition_reminder_master_switch')),
              )
              .onChanged,
          isNull,
        );

        // Unsupported platform state
        final unsupportedRepo = FakeNutritionReminderRepository(
          isSupported: false,
        );
        final unsupportedController = NutritionReminderController(
          repository: unsupportedRepo,
        );
        addTearDown(unsupportedController.dispose);
        await unsupportedController.syncOwner(_owner);

        await tester.pumpWidget(
          _wrapPage(controller: unsupportedController, provideViaScope: false),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('nutrition_reminder_unavailable_banner')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('nutrition_reminder_master_card')),
          findsNothing,
        );

        // Unsupported schema state
        final badSchemaRepo = FakeNutritionReminderRepository(
          isSchemaSupported: false,
        );
        final badSchemaController = NutritionReminderController(
          repository: badSchemaRepo,
        );
        addTearDown(badSchemaController.dispose);
        await badSchemaController.syncOwner(_owner);

        await tester.pumpWidget(_wrapPage(controller: badSchemaController));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('nutrition_reminder_unsupported_schema_banner')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('nutrition_reminder_master_card')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'exposes accessible semantics and renders without overflow on narrow screens and large text scale',
      (tester) async {
        tester.view.physicalSize = const Size(320, 740);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final semanticsHandle = tester.ensureSemantics();
        try {
          final repo = FakeNutritionReminderRepository();
          repo.preservedSettingsByOwner[_owner] =
              NutritionReminderSettings.defaults(masterEnabled: true);
          final controller = NutritionReminderController(repository: repo);
          addTearDown(controller.dispose);
          await controller.syncOwner(_owner);

          await tester.pumpWidget(
            _wrapPage(
              controller: controller,
              theme: AppTheme.dark,
              textScale: 1.6,
            ),
          );
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);

          final masterSemantics = tester.getSemantics(
            find.descendant(
              of: find.byKey(const Key('nutrition_reminder_master_card')),
              matching: find.byWidgetPredicate(
                (widget) =>
                    widget is Semantics &&
                    widget.properties.label == 'Nutrition reminders',
              ),
            ),
          );
          expect(masterSemantics.label, contains('Nutrition reminders'));

          for (final meal in MealType.values) {
            final timeFinder = find.byKey(
              Key('nutrition_reminder_time_${meal.id}'),
            );
            await tester.ensureVisible(timeFinder);
            await tester.pumpAndSettle();

            final timeSemantics = tester.getSemantics(
              find.ancestor(
                of: timeFinder,
                matching: find.byWidgetPredicate(
                  (widget) =>
                      widget is Semantics &&
                      (widget.properties.label?.startsWith(
                            '${meal.label} reminder time,',
                          ) ??
                          false),
                ),
              ),
            );
            expect(timeSemantics.flagsCollection.isButton, isTrue);
            expect(
              timeSemantics.label,
              contains('${meal.label} reminder time'),
            );
          }

          expect(tester.takeException(), isNull);
        } finally {
          semanticsHandle.dispose();
        }
      },
    );
  });
}
