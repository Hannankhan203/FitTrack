import 'package:fittrack/features/workout_reminders/data/method_channel_workout_reminder_service.dart';
import 'package:fittrack/features/workout_reminders/domain/workout_reminder_repository.dart';
import 'package:fittrack/features/workout_reminders/domain/workout_reminder_settings.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _ownerA = '123e4567-e89b-42d3-a456-426614174001';
const _ownerB = '123e4567-e89b-42d3-a456-426614174002';

Map<String, Object?> _nativeStatePayload({
  String? owner = _ownerA,
  String scheduleStatus = 'scheduled',
  bool hasPendingAlarm = true,
  String planReason = 'slot_today',
  bool isTodayScheduled = true,
  bool isCompletedToday = false,
  int? nextTriggerEpochMs = 1735560000000,
  String? nextTriggerDateKey = '2026-12-30',
  bool masterEnabled = true,
  List<int> weekdays = const <int>[1, 3, 5],
  List<Map<String, Object?>> scheduleHistory = const <Map<String, Object?>>[],
  Map<String, Object?>? completionSnapshot,
  bool isSchemaSupported = true,
}) => <String, Object?>{
  'ok': true,
  'isSchemaSupported': isSchemaSupported,
  'hasActiveOwner': owner != null,
  'activeOwnerUserId': owner,
  'scheduleStatus': scheduleStatus,
  'hasPendingAlarm': hasPendingAlarm,
  'planReason': planReason,
  'nextTriggerEpochMs': nextTriggerEpochMs,
  'nextTriggerDateKey': nextTriggerDateKey,
  'isTodayScheduled': isTodayScheduled,
  'isCompletedToday': isCompletedToday,
  'settings': owner == null
      ? null
      : <String, Object?>{
          'masterEnabled': masterEnabled,
          'startMinuteOfDay': 540,
          'endMinuteOfDay': 1200,
          'remindersPerDay': 3,
          'minSpacingMinutes': 90,
          'weekdays': weekdays,
          'scheduleHistory': scheduleHistory,
          'scheduleRevision': 2,
        },
  'runtimeState': <String, Object?>{
    'lastFiredDateKey': null,
    'lastFiredSlotEpochMs': null,
    'nextPlannedTriggerEpochMs': nextTriggerEpochMs,
    'lastScheduledRevision': 2,
    'dailySlotsDateKey': '2026-12-30',
    'dailySlotsEpochMs': <int>[1735560000000, 1735570000000],
    'completionSnapshot': ?completionSnapshot,
  },
  'permission': const <String, Object?>{
    'status': 'granted',
    'notificationsEnabled': true,
    'channelEnabled': true,
    'runtimePermissionGranted': true,
    'canShowNotification': true,
    'hasRequestedPermission': true,
    'channelState': 'enabled',
    'notificationManagerAvailable': true,
  },
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel(
    MethodChannelWorkoutReminderService.methodChannelName,
  );
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
  });

  group('MethodChannelWorkoutReminderService', () {
    test('serializes settings, weekday schedule, completion snapshot, and control methods to Kotlin contract', () async {
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return switch (call.method) {
          'getNotificationPermissionStatus' ||
          'requestNotificationPermission' => const <String, Object?>{
            'status': 'granted',
            'notificationsEnabled': true,
            'channelEnabled': true,
            'runtimePermissionGranted': true,
            'canShowNotification': true,
            'hasRequestedPermission': true,
            'channelState': 'enabled',
            'notificationManagerAvailable': true,
          },
          'openNotificationSettings' => true,
          'consumePendingDestination' => const <String, Object?>{
            'destination': 'workouts',
          },
          'signOut' => _nativeStatePayload(
            owner: null,
            scheduleStatus: 'cancelled',
            hasPendingAlarm: false,
            planReason: 'no_active_owner',
            isTodayScheduled: false,
            nextTriggerEpochMs: null,
            nextTriggerDateKey: null,
          ),
          _ => _nativeStatePayload(
            completionSnapshot: <String, Object?>{
              'ownerUserId': _ownerA,
              'dateKey': '2026-12-30',
              'completed': true,
              'capturedAtEpochMs': 1735550000000,
            },
          ),
        };
      });

      final service = MethodChannelWorkoutReminderService(
        methodChannel: channel,
        isAndroidOverride: true,
      );

      final activated = await service.activateOwner(
        '  ${_ownerA.toUpperCase()}  ',
      );
      expect(activated, isA<WorkoutReminderSuccess<WorkoutReminderState>>());
      expect(calls.last.method, 'activateOwner');
      expect(calls.last.arguments, const <String, Object?>{
        'ownerUserId': _ownerA,
      });

      final settings = WorkoutReminderSettings(
        masterEnabled: true,
        startMinuteOfDay: 540,
        endMinuteOfDay: 1200,
        remindersPerDay: 3,
        minSpacingMinutes: 90,
        weekdays: const <int>[5, 1, 3],
        scheduleHistory: <WorkoutWeekdayScheduleEntry>[
          WorkoutWeekdayScheduleEntry(
            effectiveFromDateKey: '2026-12-28',
            weekdays: const <int>[1, 3, 5],
          ),
        ],
      );

      final saved = await service.saveSettings(
        ownerUserId: _ownerA,
        settings: settings,
        includeScheduleHistory: true,
      );
      expect(saved, isA<WorkoutReminderSuccess<WorkoutReminderState>>());
      expect(calls.last.method, 'saveSettings');
      expect(calls.last.arguments, <String, Object?>{
        'ownerUserId': _ownerA,
        'masterEnabled': true,
        'startMinuteOfDay': 540,
        'endMinuteOfDay': 1200,
        'remindersPerDay': 3,
        'minSpacingMinutes': 90,
        'weekdays': const <int>[1, 3, 5],
        'scheduleHistory': const <Map<String, Object?>>[
          <String, Object?>{
            'effectiveFromDateKey': '2026-12-28',
            'weekdays': <int>[1, 3, 5],
          },
        ],
      });

      await service.setMasterEnabled(
        ownerUserId: _ownerA,
        masterEnabled: false,
      );
      expect(calls.last.method, 'setMasterEnabled');
      expect(calls.last.arguments, const <String, Object?>{
        'ownerUserId': _ownerA,
        'masterEnabled': false,
      });

      await service.syncWeekdaySchedule(
        ownerUserId: _ownerA,
        weekdays: const <int>{2, 4},
        effectiveFromDateKey: '2027-01-04',
        scheduleHistory: <WorkoutWeekdayScheduleEntry>[
          WorkoutWeekdayScheduleEntry(
            effectiveFromDateKey: '2026-12-28',
            weekdays: const <int>[1, 3, 5],
          ),
          WorkoutWeekdayScheduleEntry(
            effectiveFromDateKey: '2027-01-04',
            weekdays: const <int>[2, 4],
          ),
        ],
      );
      expect(calls.last.method, 'syncWeekdaySchedule');
      expect(calls.last.arguments, <String, Object?>{
        'ownerUserId': _ownerA,
        'weekdays': const <int>[2, 4],
        'effectiveFromDateKey': '2027-01-04',
        'scheduleHistory': const <Map<String, Object?>>[
          <String, Object?>{
            'effectiveFromDateKey': '2026-12-28',
            'weekdays': <int>[1, 3, 5],
          },
          <String, Object?>{
            'effectiveFromDateKey': '2027-01-04',
            'weekdays': <int>[2, 4],
          },
        ],
      });

      final snapshot = WorkoutReminderDailyCompletionSnapshot(
        ownerUserId: _ownerA,
        dateKey: '2026-12-30',
        completed: true,
        capturedAtEpochMs: 1735550000000,
      );
      await service.syncCompletionSnapshot(
        ownerUserId: _ownerA,
        snapshot: snapshot,
      );
      expect(calls.last.method, 'syncCompletionSnapshot');
      expect(calls.last.arguments, const <String, Object?>{
        'ownerUserId': _ownerA,
        'dateKey': '2026-12-30',
        'completed': true,
        'capturedAtEpochMs': 1735550000000,
      });

      await service.cancelPendingReminders();
      expect(calls.last.method, 'cancelPendingReminders');

      await service.getSettings(ownerUserId: _ownerA);
      expect(calls.last.method, 'getSettings');
      expect(calls.last.arguments, const <String, Object?>{
        'ownerUserId': _ownerA,
      });

      final permissionStatus = await service.getNotificationPermissionStatus();
      expect(
        permissionStatus,
        isA<WorkoutReminderSuccess<WorkoutNotificationPermissionSnapshot>>(),
      );
      expect(calls.last.method, 'getNotificationPermissionStatus');

      final requested = await service.requestNotificationPermission();
      expect(
        requested,
        isA<WorkoutReminderSuccess<WorkoutNotificationPermissionSnapshot>>(),
      );
      expect(calls.last.method, 'requestNotificationPermission');

      final opened = await service.openNotificationSettings();
      expect(
        opened,
        isA<WorkoutReminderSuccess<bool>>().having(
          (r) => r.value,
          'value',
          isTrue,
        ),
      );
      expect(calls.last.method, 'openNotificationSettings');

      final coldDest = await service.consumePendingDestination();
      expect(
        coldDest,
        const WorkoutNotificationDestination(destination: 'workouts'),
      );

      final signedOut = await service.signOut();
      expect(signedOut, isA<WorkoutReminderSuccess<WorkoutReminderState>>());
      expect(calls.last.method, 'signOut');
    });

    test('maps PlatformException codes and preserves partial state on scheduling_failed', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'saveSettings':
            throw PlatformException(
              code: 'scheduling_failed',
              message: 'AlarmManager denied',
              details: <String, Object?>{
                ..._nativeStatePayload(
                  scheduleStatus: 'schedule_failed',
                  hasPendingAlarm: false,
                  nextTriggerEpochMs: null,
                  nextTriggerDateKey: null,
                ),
                'ok': false,
                'errorCategory': 'alarm_schedule_failed',
              },
            );
          case 'syncWeekdaySchedule':
            throw PlatformException(
              code: 'invalid_settings',
              message: 'Bad weekday',
              details: const <String, Object?>{
                'validationErrors': <String>['invalid_weekday'],
                'storeStatus': 'ready',
              },
            );
          case 'getSettings':
            throw PlatformException(code: 'storage_error', message: 'Corrupt');
          case 'syncCompletionSnapshot':
            throw PlatformException(
              code: 'invalid_snapshot',
              message: 'Bad snapshot',
            );
          default:
            return null;
        }
      });

      final service = MethodChannelWorkoutReminderService(
        methodChannel: channel,
        isAndroidOverride: true,
      );

      final schedFailure = await service.saveSettings(
        ownerUserId: _ownerA,
        settings: const WorkoutReminderSettings.defaults(masterEnabled: true),
      );
      expect(
        schedFailure,
        isA<WorkoutReminderFailure<WorkoutReminderState>>()
            .having(
              (f) => f.kind,
              'kind',
              WorkoutReminderFailureKind.schedulingFailed,
            )
            .having(
              (f) => f.state?.scheduleStatus,
              'scheduleStatus',
              WorkoutScheduleSyncStatus.scheduleFailed,
            )
            .having(
              (f) => f.state?.errorCategory,
              'errorCategory',
              'alarm_schedule_failed',
            ),
      );

      final invalidSettings = await service.syncWeekdaySchedule(
        ownerUserId: _ownerA,
        weekdays: const <int>{1, 3},
      );
      expect(
        invalidSettings,
        isA<WorkoutReminderFailure<WorkoutReminderState>>()
            .having(
              (f) => f.kind,
              'kind',
              WorkoutReminderFailureKind.invalidSettings,
            )
            .having(
              (f) => f.validationErrors,
              'validationErrors',
              const <WorkoutSettingsValidationError>[
                WorkoutSettingsValidationError.invalidWeekday,
              ],
            )
            .having((f) => f.storeStatus, 'storeStatus', 'ready'),
      );

      final storageError = await service.getSettings();
      expect(
        storageError,
        isA<WorkoutReminderFailure<WorkoutReminderState>>().having(
          (f) => f.kind,
          'kind',
          WorkoutReminderFailureKind.storageError,
        ),
      );

      final badSnapshot = await service.syncCompletionSnapshot(
        ownerUserId: _ownerA,
        snapshot: WorkoutReminderDailyCompletionSnapshot(
          ownerUserId: _ownerA,
          dateKey: '2026-12-30',
          completed: true,
        ),
      );
      expect(
        badSnapshot,
        isA<WorkoutReminderFailure<WorkoutReminderState>>().having(
          (f) => f.kind,
          'kind',
          WorkoutReminderFailureKind.invalidSnapshot,
        ),
      );
    });

    test('validates inputs client-side and handles MissingPluginException, malformed payloads, and non-Android', () async {
      final service = MethodChannelWorkoutReminderService(
        methodChannel: channel,
        isAndroidOverride: true,
      );

      // MissingPluginException maps to unavailable without fabricating success.
      final missing = await service.activateOwner(_ownerA);
      expect(
        missing,
        isA<WorkoutReminderFailure<WorkoutReminderState>>().having(
          (f) => f.kind,
          'kind',
          WorkoutReminderFailureKind.unavailable,
        ),
      );

      // Pre-validation guards against invalid owner, owner mismatch, empty schedule sync.
      final invalidOwner = await service.activateOwner('invalid');
      expect(
        invalidOwner,
        isA<WorkoutReminderFailure<WorkoutReminderState>>().having(
          (f) => f.kind,
          'kind',
          WorkoutReminderFailureKind.invalidOwner,
        ),
      );

      final mismatchSnapshot = await service.syncCompletionSnapshot(
        ownerUserId: _ownerA,
        snapshot: WorkoutReminderDailyCompletionSnapshot(
          ownerUserId: _ownerB,
          dateKey: '2026-12-30',
          completed: true,
        ),
      );
      expect(
        mismatchSnapshot,
        isA<WorkoutReminderFailure<WorkoutReminderState>>().having(
          (f) => f.kind,
          'kind',
          WorkoutReminderFailureKind.ownerMismatch,
        ),
      );

      final noScheduleArgs = await service.syncWeekdaySchedule(
        ownerUserId: _ownerA,
      );
      expect(
        noScheduleArgs,
        isA<WorkoutReminderFailure<WorkoutReminderState>>().having(
          (f) => f.kind,
          'kind',
          WorkoutReminderFailureKind.invalidArguments,
        ),
      );

      // Malformed payload -> unexpected failure, never success.
      messenger.setMockMethodCallHandler(channel, (call) async {
        return <String, Object?>{'invalid': true};
      });
      final malformed = await service.getSettings();
      expect(
        malformed,
        isA<WorkoutReminderFailure<WorkoutReminderState>>().having(
          (f) => f.kind,
          'kind',
          WorkoutReminderFailureKind.unexpected,
        ),
      );

      // Unsupported schema -> storageError carrying state.
      messenger.setMockMethodCallHandler(channel, (call) async {
        return _nativeStatePayload(isSchemaSupported: false);
      });
      final unsupportedSchema = await service.getSettings();
      expect(
        unsupportedSchema,
        isA<WorkoutReminderFailure<WorkoutReminderState>>()
            .having(
              (f) => f.kind,
              'kind',
              WorkoutReminderFailureKind.storageError,
            )
            .having(
              (f) => f.state?.isSchemaSupported,
              'isSchemaSupported',
              isFalse,
            ),
      );

      // Non-Android platform fails fast with unsupportedPlatform.
      final nonAndroid = MethodChannelWorkoutReminderService(
        methodChannel: channel,
        isAndroidOverride: false,
      );
      expect(nonAndroid.isSupported, isFalse);
      final unsupported = await nonAndroid.activateOwner(_ownerA);
      expect(
        unsupported,
        isA<WorkoutReminderFailure<WorkoutReminderState>>().having(
          (f) => f.kind,
          'kind',
          WorkoutReminderFailureKind.unsupportedPlatform,
        ),
      );
    });

    test(
      'forwards warm-start onOpenDestination events for workouts only',
      () async {
        final service = MethodChannelWorkoutReminderService(
          methodChannel: channel,
          isAndroidOverride: true,
        );
        final received = <WorkoutNotificationDestination>[];
        service.setDestinationHandler(received.add);

        const codec = StandardMethodCodec();
        await messenger.handlePlatformMessage(
          MethodChannelWorkoutReminderService.methodChannelName,
          codec.encodeMethodCall(
            const MethodCall('onOpenDestination', <String, Object?>{
              'destination': 'workouts',
            }),
          ),
          (_) {},
        );
        await messenger.handlePlatformMessage(
          MethodChannelWorkoutReminderService.methodChannelName,
          codec.encodeMethodCall(
            const MethodCall('onOpenDestination', <String, Object?>{
              'destination': 'other',
            }),
          ),
          (_) {},
        );

        expect(received, const <WorkoutNotificationDestination>[
          WorkoutNotificationDestination(destination: 'workouts'),
        ]);
        service.setDestinationHandler(null);
      },
    );
  });
}
