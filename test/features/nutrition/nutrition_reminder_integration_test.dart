import 'dart:async';

import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/features/nutrition/data/method_channel_nutrition_reminder_service.dart';
import 'package:fittrack/features/nutrition/domain/meal_entry.dart';
import 'package:fittrack/features/nutrition/domain/nutrition_reminder_repository.dart';
import 'package:fittrack/features/nutrition/domain/nutrition_reminder_settings.dart';
import 'package:fittrack/features/nutrition/presentation/nutrition_reminder_controller.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../fakes/fake_auth_repository.dart';
import 'support/fake_nutrition_reminder_repository.dart';

const _ownerA = '11111111-2222-3333-4444-555555555555';
const _ownerB = 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee';

Map<String, Object?> _nativePermissionMap({
  String status = 'granted',
  bool notificationsEnabled = true,
  bool channelEnabled = true,
  bool runtimePermissionGranted = true,
  bool canShowNotification = true,
  String channelState = 'enabled',
  bool notificationManagerAvailable = true,
  String? errorCategory,
}) => <String, Object?>{
  'status': status,
  'notificationsEnabled': notificationsEnabled,
  'channelEnabled': channelEnabled,
  'runtimePermissionGranted': runtimePermissionGranted,
  'canShowNotification': canShowNotification,
  'hasRequestedPermission': true,
  'channelState': channelState,
  'notificationManagerAvailable': notificationManagerAvailable,
  'errorCategory': errorCategory,
};

Map<String, Object?> _nativeStateMap({
  bool ok = true,
  bool isSchemaSupported = true,
  bool hasActiveOwner = true,
  String? activeOwnerUserId = _ownerA,
  String scheduleStatus = 'cancelled',
  bool hasAnyPendingAlarm = false,
  bool masterEnabled = false,
}) {
  final settingsMap = activeOwnerUserId == null
      ? null
      : <String, Object?>{
          'masterEnabled': masterEnabled,
          'scheduleRevision': 2,
          'meals': <String, Object?>{
            for (final meal in MealType.values)
              meal.id: <String, Object?>{
                'enabled': true,
                'minuteOfDay': NutritionMealTimeWindow.forMeal(meal)
                    .defaultMinuteOfDay,
              },
          },
        };
  return <String, Object?>{
    'ok': ok,
    'isSchemaSupported': isSchemaSupported,
    'hasActiveOwner': hasActiveOwner,
    'activeOwnerUserId': activeOwnerUserId,
    'scheduleStatus': scheduleStatus,
    'hasAnyPendingAlarm': hasAnyPendingAlarm,
    'settings': settingsMap,
    'meals': <String, Object?>{
      for (final meal in MealType.values)
        meal.id: <String, Object?>{
          'mealType': meal.id,
          'enabled': true,
          'minuteOfDay': NutritionMealTimeWindow.forMeal(meal)
              .defaultMinuteOfDay,
          'isActive': masterEnabled,
          'shouldScheduleAlarm': masterEnabled,
          'planReason': masterEnabled ? 'scheduled_today' : 'master_disabled',
          'scheduleStatus': scheduleStatus,
          'hasPendingAlarm': hasAnyPendingAlarm,
        },
    },
    'permission': _nativePermissionMap(),
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Nutrition reminder domain validation and parsing', () {
    test('enforces approved meal windows, increments, and defaults', () {
      expect(
        NutritionMealTimeWindow.forMeal(MealType.breakfast).minMinuteOfDay,
        300,
      );
      expect(
        NutritionMealTimeWindow.forMeal(MealType.breakfast).maxMinuteOfDay,
        660,
      );
      expect(
        NutritionMealTimeWindow.forMeal(MealType.breakfast).defaultMinuteOfDay,
        480,
      );

      expect(
        NutritionMealTimeWindow.forMeal(MealType.lunch).minMinuteOfDay,
        660,
      );
      expect(
        NutritionMealTimeWindow.forMeal(MealType.lunch).maxMinuteOfDay,
        900,
      );
      expect(
        NutritionMealTimeWindow.forMeal(MealType.lunch).defaultMinuteOfDay,
        750,
      );

      expect(
        NutritionMealTimeWindow.forMeal(MealType.dinner).minMinuteOfDay,
        1020,
      );
      expect(
        NutritionMealTimeWindow.forMeal(MealType.dinner).maxMinuteOfDay,
        1380,
      );
      expect(
        NutritionMealTimeWindow.forMeal(MealType.dinner).defaultMinuteOfDay,
        1140,
      );

      expect(
        NutritionMealTimeWindow.forMeal(MealType.snacks).minMinuteOfDay,
        840,
      );
      expect(
        NutritionMealTimeWindow.forMeal(MealType.snacks).maxMinuteOfDay,
        1140,
      );
      expect(
        NutritionMealTimeWindow.forMeal(MealType.snacks).defaultMinuteOfDay,
        990,
      );

      final defaults = NutritionReminderSettings.defaults();
      expect(defaults.masterEnabled, isFalse);
      for (final meal in MealType.values) {
        expect(defaults.configFor(meal).enabled, isTrue);
      }

      expect(
        NutritionMealReminderConfig.validate(
          mealType: MealType.breakfast,
          minuteOfDay: 300,
        ),
        isNull,
      );
      expect(
        NutritionMealReminderConfig.validate(
          mealType: MealType.breakfast,
          minuteOfDay: 660,
        ),
        isNull,
      );
      expect(
        NutritionMealReminderConfig.validate(
          mealType: MealType.breakfast,
          minuteOfDay: 285,
        ),
        NutritionReminderValidationError.timeOutsideWindow,
      );
      expect(
        NutritionMealReminderConfig.validate(
          mealType: MealType.lunch,
          minuteOfDay: 755,
        ),
        NutritionReminderValidationError.timeInvalidIncrement,
      );
      expect(
        NutritionMealReminderConfig.validate(
          mealType: MealType.dinner,
          minuteOfDay: 1440,
        ),
        NutritionReminderValidationError.invalidMinuteOfDay,
      );
    });

    test('validates owner UUIDs, leap-year ISO dates, contradictory permissions, ok=false, and destinations', () {
      expect(
        normalizeNutritionReminderOwner(' ${_ownerA.toUpperCase()} '),
        _ownerA,
      );
      expect(normalizeNutritionReminderOwner('user@example.com'), isNull);
      expect(normalizeNutritionReminderOwner('Jane Doe'), isNull);
      expect(normalizeNutritionReminderOwner('   '), isNull);

      expect(normalizeNutritionReminderIsoDate('2024-02-29'), '2024-02-29');
      expect(normalizeNutritionReminderIsoDate('2026-02-29'), isNull);
      expect(normalizeNutritionReminderIsoDate('2026-13-01'), isNull);

      final downgraded = NutritionNotificationPermissionSnapshot.fromChannelMap(
        _nativePermissionMap(
          status: 'granted',
          channelEnabled: false,
          channelState: 'disabled',
          canShowNotification: true,
        ),
      );
      expect(downgraded.status, NutritionNotificationPermissionStatus.denied);
      expect(downgraded.canShowNotification, isFalse);

      expect(
        NutritionReminderState.fromChannelMap(_nativeStateMap(ok: false)),
        isNull,
      );
      expect(
        NutritionReminderState.fromChannelMap(
          _nativeStateMap(ok: false, scheduleStatus: 'schedule_failed'),
          allowErrorPayload: true,
        ),
        isNotNull,
      );

      final dest = NutritionNotificationDestination.fromChannelValue(
        <String, Object?>{'destination': 'nutrition', 'mealType': 'DINNER'},
      );
      expect(dest?.isNutrition, isTrue);
      expect(dest?.mealType, MealType.dinner);
      expect(
        NutritionNotificationDestination.fromChannelValue(<String, Object?>{
          'destination': 'hydration',
        }),
        isNull,
      );
    });
  });

  group('MethodChannelNutritionReminderService', () {
    const channel = MethodChannel(
      MethodChannelNutritionReminderService.methodChannelName,
    );

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('maps method arguments, scheduling_failed partial state, MissingPluginException, and non-Android', () async {
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            if (call.method ==
                MethodChannelNutritionReminderService.methodSetMasterEnabled) {
              throw PlatformException(
                code:
                    MethodChannelNutritionReminderService.errorSchedulingFailed,
                message: 'Alarm failed',
                details: _nativeStateMap(
                  ok: false,
                  scheduleStatus: 'schedule_failed',
                  masterEnabled: true,
                ),
              );
            }
            return _nativeStateMap();
          });

      final service = MethodChannelNutritionReminderService(
        methodChannel: channel,
        isAndroidOverride: true,
      );

      // Local validation prevents invalid native invocation
      final invalidMeal = await service.updateMealConfig(
        ownerUserId: _ownerA,
        mealType: MealType.breakfast,
        enabled: true,
        minuteOfDay: 1000,
      );
      expect(
        invalidMeal,
        isA<NutritionReminderFailure<NutritionReminderState>>(),
      );
      expect(calls, isEmpty);

      final schedFail = await service.setMasterEnabled(
        ownerUserId: _ownerA,
        masterEnabled: true,
      );
      expect(
        schedFail,
        isA<NutritionReminderFailure<NutritionReminderState>>(),
      );
      final failure =
          schedFail as NutritionReminderFailure<NutritionReminderState>;
      expect(failure.kind, NutritionReminderFailureKind.schedulingFailed);
      expect(failure.state, isNotNull);
      expect(failure.state!.settings?.masterEnabled, isTrue);

      // MissingPluginException maps to unavailable
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            throw MissingPluginException();
          });
      final missingRes = await service.activateOwner(_ownerA);
      expect(
        (missingRes as NutritionReminderFailure<NutritionReminderState>).kind,
        NutritionReminderFailureKind.unavailable,
      );

      // Non-Android returns unsupportedPlatform without calling channel
      final iosService = MethodChannelNutritionReminderService(
        methodChannel: channel,
        isAndroidOverride: false,
      );
      final iosRes = await iosService.activateOwner(_ownerA);
      expect(
        (iosRes as NutritionReminderFailure<NutritionReminderState>).kind,
        NutritionReminderFailureKind.unsupportedPlatform,
      );
    });
  });

  group('NutritionReminderController', () {
    test('guards owner switching, auth unavailable, non-UUID userId, and destination deduplication', () async {
      final repo = FakeNutritionReminderRepository();
      final authRepo = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
        initialUserId: _ownerA,
      );
      final auth = AuthSessionController(authRepo);
      await auth.start();
      final controller = NutritionReminderController(repository: repo);
      controller.bindAuthController(auth);
      addTearDown(() async {
        controller.dispose();
        auth.dispose();
        await authRepo.changes.close();
      });

      await controller.syncOwner(_ownerA);
      expect(controller.activeOwnerUserId, _ownerA);

      // Transient auth unavailable preserves active owner
      authRepo.emitSession(AuthSessionStatus.unavailable);
      await Future<void>.delayed(Duration.zero);
      expect(controller.activeOwnerUserId, _ownerA);

      // Non-UUID userId treated as signed out
      authRepo.emitSession(
        AuthSessionStatus.authenticated,
        userId: 'not-a-uuid@example.com',
      );
      await Future<void>.delayed(Duration.zero);
      expect(controller.activeOwnerUserId, isNull);

      // Stale activate response from ownerA must not overwrite ownerB
      final gateA =
          Completer<NutritionReminderResult<NutritionReminderState>>();
      repo.activateGate = gateA;
      final syncA = controller.syncOwner(_ownerA);
      repo.activateGate = null;
      final syncB = controller.syncOwner(_ownerB);
      gateA.complete(NutritionReminderSuccess(repo.buildState(owner: _ownerA)));
      await Future.wait(<Future<void>>[syncA, syncB]);
      expect(controller.activeOwnerUserId, _ownerB);

      // Destination listener deduplicates and enforces expected owner
      await controller.startDestinationListening();
      const dinnerDest = NutritionNotificationDestination(
        destination: NutritionNotificationDestination.destinationNutrition,
        mealType: MealType.dinner,
      );
      var notifications = 0;
      controller.addListener(() => notifications++);
      repo.destinationHandler?.call(dinnerDest);
      repo.destinationHandler?.call(dinnerDest);
      expect(notifications, 1);
      expect(
        controller.takePendingDestinationIfReady(expectedOwnerUserId: _ownerA),
        isNull,
      );
      expect(
        controller.takePendingDestinationIfReady(expectedOwnerUserId: _ownerB),
        dinnerDest,
      );
      expect(controller.pendingDestination, isNull);
    });

    test('requestPermission surfaces post-grant activateOwner scheduling failure while keeping granted snapshot', () async {
      final repo = FakeNutritionReminderRepository()
        ..permission = const NutritionNotificationPermissionSnapshot(
          status: NutritionNotificationPermissionStatus.denied,
          notificationsEnabled: true,
          channelEnabled: true,
          runtimePermissionGranted: false,
          canShowNotification: false,
          hasRequestedPermission: false,
          channelState: NutritionChannelState.enabled,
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

      await controller.syncOwner(_ownerA);
      await controller.setMasterEnabled(true);

      // Force next activateOwner (triggered post-grant) to fail without attached state
      final failingActivate =
          Completer<NutritionReminderResult<NutritionReminderState>>()
            ..complete(
              const NutritionReminderFailure<NutritionReminderState>(
                NutritionReminderFailureKind.schedulingFailed,
                message: 'Could not re-arm alarms',
              ),
            );
      repo.activateGate = failingActivate;

      final permResult = await controller.requestPermission();
      repo.activateGate = null;

      expect(
        permResult,
        isA<
          NutritionReminderSuccess<NutritionNotificationPermissionSnapshot>
        >(),
      );
      expect(controller.permission.canShowNotification, isTrue);
      expect(
        controller.lastErrorKind,
        NutritionReminderFailureKind.schedulingFailed,
      );
      expect(controller.errorMessage, 'Could not re-arm alarms');
    });

    test(
      'coalesces handleAppResumed and safely ignores calls after dispose',
      () async {
        final repo = FakeNutritionReminderRepository();
        final controller = NutritionReminderController(repository: repo);
        await controller.syncOwner(_ownerA);
        final callsBefore = repo.getSettingsCalls;

        await Future.wait(<Future<void>>[
          controller.handleAppResumed(),
          controller.handleAppResumed(),
        ]);
        expect(repo.getSettingsCalls, callsBefore + 1);

        controller.dispose();
        await controller.syncOwner(_ownerB);
        await controller.handleAppResumed();
        expect(controller.isDisposed, isTrue);
      },
    );
  });
}
