import 'package:fittrack/features/hydration/data/method_channel_hydration_reminder_service.dart';
import 'package:fittrack/features/hydration/domain/hydration_reminder_repository.dart';
import 'package:fittrack/features/hydration/domain/hydration_reminder_settings.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _ownerA = '123e4567-e89b-42d3-a456-426614174001';
const _ownerAMixed = ' 123E4567-E89B-42D3-A456-426614174001 ';

Map<String, Object?> _permissionMap({
  String status = 'granted',
  bool notificationsEnabled = true,
  bool channelEnabled = true,
  bool runtimePermissionGranted = true,
  bool canShowNotification = true,
}) => <String, Object?>{
  'status': status,
  'notificationsEnabled': notificationsEnabled,
  'channelEnabled': channelEnabled,
  'runtimePermissionGranted': runtimePermissionGranted,
  'canShowNotification': canShowNotification,
};

Map<String, Object?> _stateMap({
  String? owner = _ownerA,
  bool enabled = true,
  int intervalMinutes = 60,
  String scheduleStatus = 'scheduled',
  String planStatus = 'scheduled_regular',
  String planReason = 'regular_slot_in_window',
  bool shouldScheduleAlarm = true,
  int? nextTriggerEpochMs = 1700003600000,
  String? nextTriggerKind = 'regular',
  bool isDailyGoalPaused = false,
  Map<String, Object?>? snapshot,
}) => <String, Object?>{
  'isSchemaSupported': true,
  'hasActiveOwner': owner != null,
  'activeOwnerUserId': owner,
  'settings': owner == null
      ? null
      : <String, Object?>{
          'enabled': enabled,
          'startMinuteOfDay': 480,
          'endMinuteOfDay': 1260,
          'intervalMinutes': intervalMinutes,
          'pauseWhenDailyGoalReached': true,
          'scheduleRevision': 1,
        },
  'hydrationSnapshot': snapshot,
  'snoozeUntilEpochMs': null,
  'lastFiredSlotEpochMs': null,
  'nextPlannedTriggerEpochMs': nextTriggerEpochMs,
  'permission': _permissionMap(),
  'scheduleStatus': scheduleStatus,
  'planStatus': planStatus,
  'planReason': planReason,
  'shouldScheduleAlarm': shouldScheduleAlarm,
  'nextTriggerEpochMs': nextTriggerEpochMs,
  'nextTriggerKind': nextTriggerKind,
  'isInsideActiveWindow': true,
  'isDailyGoalPaused': isDailyGoalPaused,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel(
    MethodChannelHydrationReminderService.methodChannelName,
  );

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  group('MethodChannelHydrationReminderService — channel contract', () {
    test(
      'uses dedicated hydration reminder channel and serializes operations',
      () async {
        expect(
          MethodChannelHydrationReminderService.methodChannelName,
          'com.example.fittrack/hydration_reminder',
        );

        final calls = <MethodCall>[];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              calls.add(call);
              return switch (call.method) {
                'checkPermission' => _permissionMap(),
                'requestPermission' => _permissionMap(status: 'not_required'),
                'openNotificationSettings' => true,
                'activateOwner' => _stateMap(owner: _ownerA),
                'getSchedulingState' => _stateMap(owner: _ownerA),
                'saveAndActivateSettings' => _stateMap(
                  owner: _ownerA,
                  intervalMinutes: 120,
                ),
                'disableAndCancel' => _stateMap(
                  owner: _ownerA,
                  enabled: false,
                  scheduleStatus: 'cancelled',
                  planStatus: 'suppressed',
                  planReason: 'reminders_disabled',
                  shouldScheduleAlarm: false,
                  nextTriggerEpochMs: null,
                  nextTriggerKind: null,
                ),
                'syncHydrationSnapshot' => _stateMap(
                  owner: _ownerA,
                  isDailyGoalPaused: true,
                  planStatus: 'suppressed',
                  planReason: 'next_day_after_goal_reached',
                  snapshot: const <String, Object?>{
                    'dateKey': '2026-12-30',
                    'consumedMl': 2500,
                    'targetMl': 2500,
                    'capturedAtEpochMs': 1700000000000,
                  },
                ),
                'clearActiveOwner' => _stateMap(
                  owner: null,
                  scheduleStatus: 'cancelled',
                  planStatus: 'suppressed',
                  planReason: 'no_active_owner',
                  shouldScheduleAlarm: false,
                  nextTriggerEpochMs: null,
                  nextTriggerKind: null,
                ),
                'consumePendingDestination' => 'hydration',
                _ => null,
              };
            });

        final service = MethodChannelHydrationReminderService(
          isAndroidOverride: true,
        );

        final perm = await service.checkPermission();
        expect(
          perm,
          isA<
                HydrationReminderSuccess<
                  HydrationNotificationPermissionSnapshot
                >
              >()
              .having((r) => r.value.canShowNotification, 'canShow', isTrue),
        );

        final activated = await service.activateOwner(_ownerAMixed);
        expect(
          activated,
          isA<HydrationReminderSuccess<HydrationReminderSchedulingState>>()
              .having((r) => r.value.activeOwnerUserId, 'owner', _ownerA),
        );

        await service.getSchedulingState();

        final saved = await service.saveAndActivateSettings(
          ownerUserId: _ownerAMixed,
          settings: HydrationReminderSettings(
            enabled: true,
            intervalMinutes: 120,
          ),
          snapshot: HydrationDailySnapshot(
            dateKey: '2026-12-30',
            consumedMl: 750,
            targetMl: 2500,
          ),
        );
        expect(
          saved,
          isA<HydrationReminderSuccess<HydrationReminderSchedulingState>>()
              .having(
                (r) => r.value.settings?.intervalMinutes,
                'interval',
                120,
              ),
        );

        final synced = await service.syncHydrationSnapshot(
          ownerUserId: _ownerAMixed,
          snapshot: HydrationDailySnapshot(
            dateKey: '2026-12-30',
            consumedMl: 2500,
            targetMl: 2500,
          ),
        );
        expect(
          synced,
          isA<HydrationReminderSuccess<HydrationReminderSchedulingState>>()
              .having((r) => r.value.isDailyGoalPaused, 'paused', isTrue),
        );

        await service.disableAndCancel(ownerUserId: _ownerAMixed);
        await service.clearActiveOwner();
        expect(await service.consumePendingDestination(), 'hydration');

        final opened = await service.openNotificationSettings();
        expect(
          opened,
          isA<HydrationReminderSuccess<bool>>().having(
            (r) => r.value,
            'opened',
            isTrue,
          ),
        );

        // requestPermission must not be invoked unless explicitly called.
        expect(calls.where((c) => c.method == 'requestPermission'), isEmpty);

        final req = await service.requestPermission();
        expect(
          req,
          isA<
                HydrationReminderSuccess<
                  HydrationNotificationPermissionSnapshot
                >
              >()
              .having(
                (r) => r.value.status,
                'status',
                HydrationNotificationPermissionStatus.notRequired,
              ),
        );

        expect(calls[1].method, 'activateOwner');
        expect(calls[1].arguments, const <String, Object?>{
          'ownerUserId': _ownerA,
        });
        expect(calls[3].method, 'saveAndActivateSettings');
        expect(calls[3].arguments, const <String, Object?>{
          'ownerUserId': _ownerA,
          'enabled': true,
          'startMinuteOfDay': 480,
          'endMinuteOfDay': 1260,
          'intervalMinutes': 120,
          'pauseWhenDailyGoalReached': true,
          'dateKey': '2026-12-30',
          'consumedMl': 750,
          'targetMl': 2500,
        });
        expect(calls[4].method, 'syncHydrationSnapshot');
        expect(calls[4].arguments, const <String, Object?>{
          'ownerUserId': _ownerA,
          'dateKey': '2026-12-30',
          'consumedMl': 2500,
          'targetMl': 2500,
        });
      },
    );

    test('maps platform exceptions, validation errors, and scheduling_failed details', () async {
      final service = MethodChannelHydrationReminderService(
        isAndroidOverride: true,
      );

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'saveAndActivateSettings') {
              throw PlatformException(
                code: 'scheduling_failed',
                message: 'AlarmManager failure',
                details: _stateMap(
                  owner: _ownerA,
                  scheduleStatus: 'schedule_failed',
                  shouldScheduleAlarm: false,
                ),
              );
            }
            if (call.method == 'activateOwner') {
              throw PlatformException(
                code: 'invalid_settings',
                details: const <String, Object?>{
                  'validationError': 'unsupported_interval',
                },
              );
            }
            if (call.method == 'syncHydrationSnapshot') {
              throw PlatformException(code: 'owner_mismatch');
            }
            throw PlatformException(code: 'storage_error');
          });

      final schedulingFailure = await service.saveAndActivateSettings(
        ownerUserId: _ownerA,
        settings: HydrationReminderSettings(enabled: true),
      );
      expect(
        schedulingFailure,
        isA<HydrationReminderFailure<HydrationReminderSchedulingState>>()
            .having(
              (f) => f.kind,
              'kind',
              HydrationReminderFailureKind.schedulingFailed,
            )
            .having(
              (f) => f.schedulingState?.scheduleStatus,
              'attachedStatus',
              HydrationScheduleSyncStatus.scheduleFailed,
            ),
      );

      final invalidSettings = await service.activateOwner(_ownerA);
      expect(
        invalidSettings,
        isA<HydrationReminderFailure<HydrationReminderSchedulingState>>()
            .having(
              (f) => f.kind,
              'kind',
              HydrationReminderFailureKind.invalidSettings,
            )
            .having(
              (f) => f.validationError,
              'validationError',
              HydrationReminderValidationError.unsupportedInterval,
            ),
      );

      final ownerMismatch = await service.syncHydrationSnapshot(
        ownerUserId: _ownerA,
        snapshot: HydrationDailySnapshot.unknownIntake(),
      );
      expect(
        ownerMismatch,
        isA<HydrationReminderFailure<HydrationReminderSchedulingState>>()
            .having(
              (f) => f.kind,
              'kind',
              HydrationReminderFailureKind.ownerMismatch,
            ),
      );

      final storageError = await service.getSchedulingState();
      expect(
        storageError,
        isA<HydrationReminderFailure<HydrationReminderSchedulingState>>()
            .having(
              (f) => f.kind,
              'kind',
              HydrationReminderFailureKind.storageError,
            ),
      );
    });

    test('degrades safely on MissingPluginException, malformed payloads, and invalid owners', () async {
      final service = MethodChannelHydrationReminderService(
        isAndroidOverride: true,
      );

      final missingPlugin = await service.getSchedulingState();
      expect(
        missingPlugin,
        isA<HydrationReminderFailure<HydrationReminderSchedulingState>>()
            .having(
              (f) => f.kind,
              'kind',
              HydrationReminderFailureKind.unavailable,
            ),
      );

      var messengerCalled = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            messengerCalled = true;
            return 'not-a-map';
          });

      final badOwner = await service.activateOwner('not-a-uuid');
      expect(messengerCalled, isFalse);
      expect(
        badOwner,
        isA<HydrationReminderFailure<HydrationReminderSchedulingState>>()
            .having(
              (f) => f.kind,
              'kind',
              HydrationReminderFailureKind.invalidOwner,
            ),
      );

      final malformed = await service.getSchedulingState();
      expect(messengerCalled, isTrue);
      expect(
        malformed,
        isA<HydrationReminderFailure<HydrationReminderSchedulingState>>()
            .having(
              (f) => f.kind,
              'kind',
              HydrationReminderFailureKind.unexpected,
            ),
      );
      expect(await service.consumePendingDestination(), isNull);
    });

    test(
      'returns unsupportedPlatform on non-Android without invoking channel',
      () async {
        var called = false;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (_) async {
              called = true;
              return null;
            });

        final service = MethodChannelHydrationReminderService(
          isAndroidOverride: false,
        );
        expect(service.isSupported, isFalse);
        expect(
          await service.checkPermission(),
          isA<
                HydrationReminderFailure<
                  HydrationNotificationPermissionSnapshot
                >
              >()
              .having(
                (f) => f.kind,
                'kind',
                HydrationReminderFailureKind.unsupportedPlatform,
              ),
        );
        expect(
          await service.activateOwner(_ownerA),
          isA<HydrationReminderFailure<HydrationReminderSchedulingState>>()
              .having(
                (f) => f.kind,
                'kind',
                HydrationReminderFailureKind.unsupportedPlatform,
              ),
        );
        expect(await service.consumePendingDestination(), isNull);
        expect(called, isFalse);

        const unavailable = UnavailableHydrationReminderRepository();
        expect(unavailable.isSupported, isFalse);
        expect(
          await unavailable.getSchedulingState(),
          isA<HydrationReminderFailure<HydrationReminderSchedulingState>>()
              .having(
                (f) => f.kind,
                'kind',
                HydrationReminderFailureKind.unsupportedPlatform,
              ),
        );
      },
    );

    test(
      'forwards incoming warm-start onOpenDestination method calls',
      () async {
        final service = MethodChannelHydrationReminderService(
          isAndroidOverride: true,
        );
        final received = <String>[];
        service.setDestinationHandler(received.add);

        const codec = StandardMethodCodec();
        await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .handlePlatformMessage(
              MethodChannelHydrationReminderService.methodChannelName,
              codec.encodeMethodCall(
                const MethodCall('onOpenDestination', ' hydration '),
              ),
              (_) {},
            );

        expect(received, const <String>['hydration']);
        service.setDestinationHandler(null);
      },
    );

    test('serializes unconfigured goal (targetMl: null) and unknown intake without substituting 0 ml', () async {
      final recordedArgs = <Object?>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'syncHydrationSnapshot') {
              recordedArgs.add(call.arguments);
              final args = call.arguments as Map<Object?, Object?>;
              return _stateMap(
                owner: _ownerA,
                isDailyGoalPaused: false,
                snapshot: args['dateKey'] == null && args['targetMl'] == null
                    ? null
                    : <String, Object?>{
                        'dateKey': args['dateKey'],
                        'consumedMl': args['consumedMl'],
                        'targetMl': args['targetMl'],
                        'capturedAtEpochMs': 1700000000000,
                      },
              );
            }
            return _stateMap(owner: _ownerA);
          });

      final service = MethodChannelHydrationReminderService(
        isAndroidOverride: true,
      );

      final noGoalResult = await service.syncHydrationSnapshot(
        ownerUserId: _ownerA,
        snapshot: HydrationDailySnapshot(
          dateKey: '2026-12-30',
          consumedMl: 3000,
          targetMl: null,
        ),
      );
      expect(recordedArgs[0], const <String, Object?>{
        'ownerUserId': _ownerA,
        'dateKey': '2026-12-30',
        'consumedMl': 3000,
        'targetMl': null,
      });
      expect(
        noGoalResult,
        isA<HydrationReminderSuccess<HydrationReminderSchedulingState>>()
            .having(
              (r) => r.value.hydrationSnapshot?.targetMl,
              'targetMl',
              isNull,
            )
            .having((r) => r.value.isDailyGoalPaused, 'paused', isFalse),
      );

      final unknownAllResult = await service.syncHydrationSnapshot(
        ownerUserId: _ownerA,
        snapshot: HydrationDailySnapshot.unknownIntake(),
      );
      expect(recordedArgs[1], const <String, Object?>{
        'ownerUserId': _ownerA,
        'dateKey': null,
        'consumedMl': null,
        'targetMl': null,
      });
      expect(
        unknownAllResult,
        isA<HydrationReminderSuccess<HydrationReminderSchedulingState>>()
            .having((r) => r.value.hydrationSnapshot, 'snapshot', isNull)
            .having((r) => r.value.isDailyGoalPaused, 'paused', isFalse),
      );
    });

    test('parses native delivery diagnostic fields from getSchedulingState and ignores unknown identifiers', () async {
      var respondWithUnknown = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'getSchedulingState') {
              return <String, Object?>{
                ..._stateMap(
                  owner: _ownerA,
                  scheduleStatus: respondWithUnknown
                      ? 'schedule_failed'
                      : 'scheduled',
                  nextTriggerEpochMs: 1700003600000,
                ),
                'hasPendingAlarm': !respondWithUnknown,
                'lastAttemptedSlotEpochMs': 1700001800000,
                'lastDeliveryOutcome': respondWithUnknown
                    ? 'unknown_outcome'
                    : 'alarm_received',
                'lastAlarmReceivedEpochMs': 1700001800222,
                'lastAlarmPlannedEpochMs': 1700001800000,
                'lastNotificationPostedEpochMs': 1700001800333,
                'lastErrorCategory': respondWithUnknown
                    ? 'raw exception detail'
                    : 'alarm_missing',
              };
            }
            return _stateMap(owner: _ownerA);
          });

      final service = MethodChannelHydrationReminderService(
        isAndroidOverride: true,
      );

      final parsed = await service.getSchedulingState();
      expect(
        parsed,
        isA<HydrationReminderSuccess<HydrationReminderSchedulingState>>()
            .having((r) => r.value.hasPendingAlarm, 'hasPendingAlarm', isTrue)
            .having(
              (r) => r.value.lastAttemptedSlotEpochMs,
              'lastAttemptedSlotEpochMs',
              1700001800000,
            )
            .having(
              (r) => r.value.lastDeliveryOutcome,
              'lastDeliveryOutcome',
              HydrationDeliveryOutcome.alarmReceived,
            )
            .having(
              (r) => r.value.lastAlarmReceivedEpochMs,
              'lastAlarmReceivedEpochMs',
              1700001800222,
            )
            .having(
              (r) => r.value.lastAlarmPlannedEpochMs,
              'lastAlarmPlannedEpochMs',
              1700001800000,
            )
            .having(
              (r) => r.value.lastNotificationPostedEpochMs,
              'lastNotificationPostedEpochMs',
              1700001800333,
            )
            .having(
              (r) => r.value.lastErrorCategory,
              'lastErrorCategory',
              HydrationDiagnosticErrorCategory.alarmMissing,
            ),
      );

      respondWithUnknown = true;
      final degraded = await service.getSchedulingState();
      expect(
        degraded,
        isA<HydrationReminderSuccess<HydrationReminderSchedulingState>>()
            .having((r) => r.value.hasPendingAlarm, 'hasPendingAlarm', isFalse)
            .having(
              (r) => r.value.lastDeliveryOutcome,
              'lastDeliveryOutcome',
              isNull,
            )
            .having(
              (r) => r.value.lastErrorCategory,
              'lastErrorCategory',
              isNull,
            ),
      );
    });

    test('parses structured Phase 3 permission channelState/manager availability and Phase 2 separated diagnostics & history', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'checkPermission') {
              return <String, Object?>{
                'status': 'denied',
                'notificationsEnabled': true,
                'channelEnabled': false,
                'channelState': 'missing',
                'runtimePermissionGranted': true,
                'canShowNotification': false,
                'hasRequestedPermission': true,
                'notificationManagerAvailable': true,
                'errorCategory': 'channel_missing',
              };
            }
            if (call.method == 'requestPermission') {
              return <String, Object?>{
                'status': 'denied',
                'notificationsEnabled': false,
                'channelEnabled': false,
                'channelState': 'error',
                'runtimePermissionGranted': true,
                'canShowNotification': false,
                'hasRequestedPermission': true,
                'notificationManagerAvailable': false,
                'errorCategory': 'notification_manager_unavailable',
              };
            }
            if (call.method == 'getSchedulingState') {
              return <String, Object?>{
                ..._stateMap(
                  owner: _ownerA,
                  scheduleStatus: 'schedule_failed',
                  nextTriggerEpochMs: 1700003600000,
                ),
                'permission': const <String, Object?>{
                  'status': 'denied',
                  'notificationsEnabled': true,
                  'channelEnabled': false,
                  'channelState': 'error',
                  'runtimePermissionGranted': true,
                  'canShowNotification': false,
                  'hasRequestedPermission': true,
                  'notificationManagerAvailable': true,
                  'errorCategory': 'channel_check_failed',
                },
                'hasPendingAlarm': false,
                'lastDeliveryOutcome': 'suppressed_snooze_active',
                'lastDeliveryAttemptEpochMs': 1700001800900,
                'lastScheduleOutcome': 'next_alarm_schedule_failed',
                'lastScheduleErrorCategory': 'alarm_schedule_failed',
                'lastScheduleUpdatedEpochMs': 1700001801200,
                'deliveryEventHistory': const <Object?>[
                  <String, Object?>{
                    'eventEpochMs': 1700001801200,
                    'plannedSlotEpochMs': 1700003600000,
                    'outcome': 'next_alarm_schedule_failed',
                    'errorCategory': 'alarm_schedule_failed',
                  },
                  <String, Object?>{
                    'eventEpochMs': 1700000000500,
                    'plannedSlotEpochMs': 1700000000000,
                    'outcome': 'notification_posted',
                  },
                  'malformed_entry',
                ],
              };
            }
            return _stateMap(owner: _ownerA);
          });

      final service = MethodChannelHydrationReminderService(
        isAndroidOverride: true,
      );

      final missingChannel = await service.checkPermission();
      expect(
        missingChannel,
        isA<HydrationReminderSuccess<HydrationNotificationPermissionSnapshot>>()
            .having(
              (r) => r.value.channelState,
              'channelState',
              HydrationChannelState.missing,
            )
            .having(
              (r) => r.value.uiState,
              'uiState',
              HydrationPermissionUiState.channelMissing,
            )
            .having(
              (r) => r.value.errorCategory,
              'errorCategory',
              HydrationDiagnosticErrorCategory.channelMissing,
            ),
      );

      final unavailableManager = await service.requestPermission();
      expect(
        unavailableManager,
        isA<HydrationReminderSuccess<HydrationNotificationPermissionSnapshot>>()
            .having(
              (r) => r.value.notificationManagerAvailable,
              'notificationManagerAvailable',
              isFalse,
            )
            .having(
              (r) => r.value.uiState,
              'uiState',
              HydrationPermissionUiState.channelError,
            ),
      );

      final diagState = await service.getSchedulingState();
      expect(
        diagState,
        isA<HydrationReminderSuccess<HydrationReminderSchedulingState>>()
            .having(
              (r) => r.value.permission.uiState,
              'permission.uiState',
              HydrationPermissionUiState.channelError,
            )
            .having(
              (r) => r.value.lastDeliveryOutcome,
              'lastDeliveryOutcome',
              HydrationDeliveryOutcome.suppressedSnoozeActive,
            )
            .having(
              (r) => r.value.lastDeliveryAttemptEpochMs,
              'lastDeliveryAttemptEpochMs',
              1700001800900,
            )
            .having(
              (r) => r.value.lastScheduleOutcome,
              'lastScheduleOutcome',
              HydrationDeliveryOutcome.nextAlarmScheduleFailed,
            )
            .having(
              (r) => r.value.lastScheduleErrorCategory,
              'lastScheduleErrorCategory',
              HydrationDiagnosticErrorCategory.alarmScheduleFailed,
            )
            .having(
              (r) => r.value.lastScheduleUpdatedEpochMs,
              'lastScheduleUpdatedEpochMs',
              1700001801200,
            )
            .having(
              (r) => r.value.deliveryEventHistory.length,
              'deliveryEventHistory.length',
              2,
            )
            .having(
              (r) => r.value.deliveryEventHistory.first.outcome,
              'first event chronological',
              HydrationDeliveryOutcome.notificationPosted,
            )
            .having(
              (r) => r.value.deliveryEventHistory.last.outcome,
              'last event chronological',
              HydrationDeliveryOutcome.nextAlarmScheduleFailed,
            ),
      );
    });

    test('decodes all five Phase 5 native fields on save success, nullable initial state, and scheduling_failed details', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'activateOwner') {
              return <String, Object?>{
                ..._stateMap(owner: _ownerA),
                'lastDeliveryAttemptEpochMs': null,
                'lastScheduleOutcome': null,
                'lastScheduleErrorCategory': null,
                'lastScheduleUpdatedEpochMs': null,
                'deliveryEventHistory': const <Object?>[],
              };
            }
            if (call.method == 'saveAndActivateSettings') {
              final args = call.arguments as Map<Object?, Object?>;
              if (args['intervalMinutes'] == 30) {
                throw PlatformException(
                  code: 'scheduling_failed',
                  message: 'AlarmManager denied',
                  details: <String, Object?>{
                    ..._stateMap(
                      owner: _ownerA,
                      scheduleStatus: 'schedule_failed',
                      shouldScheduleAlarm: true,
                    ),
                    'hasPendingAlarm': false,
                    'lastDeliveryAttemptEpochMs': 1700001700000,
                    'lastDeliveryOutcome': 'notification_posted',
                    'lastScheduleOutcome': 'next_alarm_schedule_failed',
                    'lastScheduleErrorCategory': 'security_exception',
                    'lastScheduleUpdatedEpochMs': 1700003600000,
                    'deliveryEventHistory': const <Object?>[
                      <String, Object?>{
                        'eventEpochMs': 1700001700000,
                        'plannedSlotEpochMs': 1700001700000,
                        'outcome': 'notification_posted',
                        'errorCategory': null,
                      },
                      <String, Object?>{
                        'eventEpochMs': 1700003600000,
                        'plannedSlotEpochMs': 1700005400000,
                        'outcome': 'next_alarm_schedule_failed',
                        'errorCategory': 'security_exception',
                      },
                    ],
                  },
                );
              }
              return <String, Object?>{
                ..._stateMap(owner: _ownerA, intervalMinutes: 60),
                'hasPendingAlarm': true,
                'lastDeliveryAttemptEpochMs': null,
                'lastScheduleOutcome': 'alarm_scheduled',
                'lastScheduleErrorCategory': null,
                'lastScheduleUpdatedEpochMs': 1700003500000,
                'deliveryEventHistory': const <Object?>[
                  <String, Object?>{
                    'eventEpochMs': 1700003500000,
                    'plannedSlotEpochMs': 1700003600000,
                    'outcome': 'alarm_scheduled',
                    'errorCategory': null,
                  },
                ],
              };
            }
            return _stateMap(owner: _ownerA);
          });

      final service = MethodChannelHydrationReminderService(
        isAndroidOverride: true,
      );

      final activated = await service.activateOwner(_ownerA);
      expect(
        activated,
        isA<HydrationReminderSuccess<HydrationReminderSchedulingState>>()
            .having(
              (r) => r.value.lastDeliveryAttemptEpochMs,
              'attemptMs',
              isNull,
            )
            .having(
              (r) => r.value.lastScheduleOutcome,
              'scheduleOutcome',
              isNull,
            )
            .having(
              (r) => r.value.lastScheduleErrorCategory,
              'scheduleError',
              isNull,
            )
            .having(
              (r) => r.value.lastScheduleUpdatedEpochMs,
              'scheduleUpdated',
              isNull,
            )
            .having((r) => r.value.deliveryEventHistory, 'history', isEmpty),
      );

      final saved = await service.saveAndActivateSettings(
        ownerUserId: _ownerA,
        settings: HydrationReminderSettings(enabled: true, intervalMinutes: 60),
      );
      expect(
        saved,
        isA<HydrationReminderSuccess<HydrationReminderSchedulingState>>()
            .having(
              (r) => r.value.lastScheduleOutcome,
              'scheduleOutcome',
              HydrationDeliveryOutcome.alarmScheduled,
            )
            .having(
              (r) => r.value.lastScheduleErrorCategory,
              'scheduleError',
              isNull,
            )
            .having(
              (r) => r.value.lastScheduleUpdatedEpochMs,
              'scheduleUpdated',
              1700003500000,
            )
            .having(
              (r) => r.value.deliveryEventHistory.length,
              'historyLen',
              1,
            ),
      );

      final failedSave = await service.saveAndActivateSettings(
        ownerUserId: _ownerA,
        settings: HydrationReminderSettings(enabled: true, intervalMinutes: 30),
      );
      expect(
        failedSave,
        isA<HydrationReminderFailure<HydrationReminderSchedulingState>>()
            .having(
              (f) => f.kind,
              'kind',
              HydrationReminderFailureKind.schedulingFailed,
            )
            .having(
              (f) => f.schedulingState?.lastDeliveryAttemptEpochMs,
              'lastDeliveryAttemptEpochMs',
              1700001700000,
            )
            .having(
              (f) => f.schedulingState?.lastScheduleOutcome,
              'lastScheduleOutcome',
              HydrationDeliveryOutcome.nextAlarmScheduleFailed,
            )
            .having(
              (f) => f.schedulingState?.lastScheduleErrorCategory,
              'lastScheduleErrorCategory',
              HydrationDiagnosticErrorCategory.securityException,
            )
            .having(
              (f) => f.schedulingState?.lastScheduleUpdatedEpochMs,
              'lastScheduleUpdatedEpochMs',
              1700003600000,
            )
            .having(
              (f) => f.schedulingState?.deliveryEventHistory.length,
              'deliveryEventHistory.length',
              2,
            ),
      );
    });

    test('serializes all four production intervals and rejects five-minute interval', () async {
      final recordedCalls = <Map<Object?, Object?>>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'saveAndActivateSettings') {
              final args = Map<Object?, Object?>.from(
                call.arguments as Map<Object?, Object?>,
              );
              recordedCalls.add(args);
              return _stateMap(
                owner: _ownerA,
                intervalMinutes: args['intervalMinutes'] as int,
              );
            }
            return _stateMap(owner: _ownerA);
          });

      final service = MethodChannelHydrationReminderService(
        isAndroidOverride: true,
      );

      expect(
        () => HydrationReminderSettings(enabled: true, intervalMinutes: 5),
        throwsA(
          isA<HydrationReminderValidationException>().having(
            (e) => e.error,
            'error',
            HydrationReminderValidationError.unsupportedInterval,
          ),
        ),
      );

      for (final preset in HydrationReminderIntervalPreset.productionValues) {
        final saveResult = await service.saveAndActivateSettings(
          ownerUserId: _ownerA,
          settings: HydrationReminderSettings(
            enabled: true,
            intervalMinutes: preset.minutes,
          ),
        );
        expect(recordedCalls.last['intervalMinutes'], preset.minutes);
        expect(
          saveResult,
          isA<HydrationReminderSuccess<HydrationReminderSchedulingState>>()
              .having(
                (r) => r.value.settings?.intervalMinutes,
                'interval',
                preset.minutes,
              )
              .having(
                (r) => r.value.settings?.intervalPreset,
                'preset',
                preset,
              ),
        );
      }
      expect(recordedCalls, hasLength(4));
    });
  });
}
