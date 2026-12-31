import 'package:fittrack/features/hydration/domain/hydration_reminder_settings.dart';
import 'package:flutter_test/flutter_test.dart';

const _ownerMixed = '  123E4567-E89B-42D3-A456-426614174001  ';
const _ownerCanonical = '123e4567-e89b-42d3-a456-426614174001';

void main() {
  group('normalizeHydrationReminderOwner', () {
    test('normalizes valid UUIDs to lowercase and rejects invalid inputs', () {
      expect(normalizeHydrationReminderOwner(_ownerMixed), _ownerCanonical);
      expect(normalizeHydrationReminderOwner(''), isNull);
      expect(normalizeHydrationReminderOwner('   '), isNull);
      expect(normalizeHydrationReminderOwner(null), isNull);
      expect(normalizeHydrationReminderOwner('not-a-uuid'), isNull);
      expect(
        normalizeHydrationReminderOwner('123e4567-e89b-42d3-a456-42661417400z'),
        isNull,
      );
    });
  });

  group('normalizeHydrationReminderIsoDate', () {
    test('validates real calendar dates including leap years', () {
      expect(normalizeHydrationReminderIsoDate(' 2024-02-29 '), '2024-02-29');
      expect(normalizeHydrationReminderIsoDate('2026-12-30'), '2026-12-30');
      expect(normalizeHydrationReminderIsoDate('2025-02-29'), isNull);
      expect(normalizeHydrationReminderIsoDate('2026-02-30'), isNull);
      expect(normalizeHydrationReminderIsoDate('2026-13-01'), isNull);
      expect(normalizeHydrationReminderIsoDate('2026-04-31'), isNull);
      expect(normalizeHydrationReminderIsoDate('2026/12/30'), isNull);
      expect(normalizeHydrationReminderIsoDate(null), isNull);
    });
  });

  group('HydrationReminderIntervalPreset', () {
    test('supports only production 30, 60, 120, and 180 minute presets', () {
      expect(HydrationReminderIntervalPreset.productionMinutes, const <int>{
        30,
        60,
        120,
        180,
      });
      expect(
        HydrationReminderIntervalPreset.productionValues
            .map((p) => p.minutes)
            .toList(),
        const <int>[30, 60, 120, 180],
      );
      expect(HydrationReminderIntervalPreset.supportedMinutes, const <int>{
        30,
        60,
        120,
        180,
      });
      expect(HydrationReminderIntervalPreset.values, hasLength(4));
      expect(HydrationReminderIntervalPreset.isSupported(30), isTrue);
      expect(HydrationReminderIntervalPreset.isSupported(60), isTrue);
      expect(HydrationReminderIntervalPreset.isSupported(120), isTrue);
      expect(HydrationReminderIntervalPreset.isSupported(180), isTrue);
      expect(HydrationReminderIntervalPreset.isSupported(4), isFalse);
      expect(HydrationReminderIntervalPreset.isSupported(5), isFalse);
      expect(HydrationReminderIntervalPreset.isSupported(6), isFalse);
      expect(HydrationReminderIntervalPreset.isSupported(10), isFalse);
      expect(HydrationReminderIntervalPreset.isSupported(15), isFalse);
      expect(HydrationReminderIntervalPreset.isSupported(45), isFalse);
      expect(HydrationReminderIntervalPreset.isSupported(90), isFalse);
      expect(
        HydrationReminderIntervalPreset.fromMinutes(120),
        HydrationReminderIntervalPreset.every120Minutes,
      );
      expect(HydrationReminderIntervalPreset.fromMinutes(5), isNull);
      expect(HydrationReminderIntervalPreset.fromMinutes(15), isNull);
    });
  });

  group('HydrationReminderSettings', () {
    test('provides safe defaults without any default hydration goal', () {
      const settings = HydrationReminderSettings.defaults();
      expect(settings.enabled, isFalse);
      expect(settings.startMinuteOfDay, 8 * 60);
      expect(settings.endMinuteOfDay, 21 * 60);
      expect(settings.intervalMinutes, 60);
      expect(settings.pauseWhenDailyGoalReached, isTrue);
      expect(settings.scheduleRevision, 1);
      expect(settings.crossesMidnight, isFalse);
      expect(settings.windowDurationMinutes, 13 * 60);
    });

    test('supports overnight windows crossing midnight', () {
      final settings = HydrationReminderSettings(
        enabled: true,
        startMinuteOfDay: HydrationReminderSettings.minuteOfDay(22, 0),
        endMinuteOfDay: HydrationReminderSettings.minuteOfDay(6, 30),
        intervalMinutes: 120,
        pauseWhenDailyGoalReached: false,
      );
      expect(settings.crossesMidnight, isTrue);
      expect(settings.windowDurationMinutes, 8 * 60 + 30);
      expect(settings.startHour, 22);
      expect(settings.startMinute, 0);
      expect(settings.endHour, 6);
      expect(settings.endMinute, 30);
    });

    test('rejects invalid windows, equal start/end, unsupported intervals, and bad revisions', () {
      expect(
        () => HydrationReminderSettings(startMinuteOfDay: -1),
        throwsA(
          isA<HydrationReminderValidationException>().having(
            (e) => e.error,
            'error',
            HydrationReminderValidationError.invalidStartMinute,
          ),
        ),
      );
      expect(
        () => HydrationReminderSettings(endMinuteOfDay: 1440),
        throwsA(
          isA<HydrationReminderValidationException>().having(
            (e) => e.error,
            'error',
            HydrationReminderValidationError.invalidEndMinute,
          ),
        ),
      );
      expect(
        () => HydrationReminderSettings(
          startMinuteOfDay: 540,
          endMinuteOfDay: 540,
        ),
        throwsA(
          isA<HydrationReminderValidationException>().having(
            (e) => e.error,
            'error',
            HydrationReminderValidationError.equalStartAndEnd,
          ),
        ),
      );
      expect(
        () => HydrationReminderSettings(intervalMinutes: 45),
        throwsA(
          isA<HydrationReminderValidationException>().having(
            (e) => e.error,
            'error',
            HydrationReminderValidationError.unsupportedInterval,
          ),
        ),
      );
      expect(
        () => HydrationReminderSettings(scheduleRevision: 0),
        throwsA(
          isA<HydrationReminderValidationException>().having(
            (e) => e.error,
            'error',
            HydrationReminderValidationError.invalidScheduleRevision,
          ),
        ),
      );
    });

    test('round-trips channel maps and rejects malformed native maps', () {
      final settings = HydrationReminderSettings(
        enabled: true,
        startMinuteOfDay: 540,
        endMinuteOfDay: 1260,
        intervalMinutes: 180,
        pauseWhenDailyGoalReached: true,
        scheduleRevision: 4,
      );
      final snapshot = HydrationDailySnapshot(
        dateKey: '2026-12-30',
        consumedMl: 1200,
        targetMl: 2500,
      );
      final payload = settings.toSaveChannelMap(
        _ownerMixed,
        snapshot: snapshot,
      );
      expect(payload, <String, Object?>{
        'ownerUserId': _ownerCanonical,
        'enabled': true,
        'startMinuteOfDay': 540,
        'endMinuteOfDay': 1260,
        'intervalMinutes': 180,
        'pauseWhenDailyGoalReached': true,
        'dateKey': '2026-12-30',
        'consumedMl': 1200,
        'targetMl': 2500,
      });

      final parsed = HydrationReminderSettings.fromChannelMap(
        <Object?, Object?>{
          'enabled': true,
          'startMinuteOfDay': 540,
          'endMinuteOfDay': 1260,
          'intervalMinutes': 180,
          'pauseWhenDailyGoalReached': true,
          'scheduleRevision': 4,
        },
      );
      expect(parsed, settings);

      expect(
        HydrationReminderSettings.fromChannelMap(<Object?, Object?>{
          'enabled': true,
          'startMinuteOfDay': 540,
          'endMinuteOfDay': 540,
          'intervalMinutes': 60,
          'pauseWhenDailyGoalReached': true,
          'scheduleRevision': 1,
        }),
        isNull,
      );

      expect(
        HydrationReminderSettings.messageForValidationError(
          HydrationReminderValidationError.unsupportedInterval,
        ),
        'Reminder interval must be 30, 60, 120, or 180 minutes.',
      );

      // Invalid intervals (including removed 5-minute diagnostic value) are rejected in both constructor and channel parsing.
      for (final invalidInterval in const <int>[
        0,
        1,
        4,
        5,
        6,
        10,
        15,
        45,
        240,
      ]) {
        expect(
          () => HydrationReminderSettings(intervalMinutes: invalidInterval),
          throwsA(
            isA<HydrationReminderValidationException>().having(
              (e) => e.error,
              'error',
              HydrationReminderValidationError.unsupportedInterval,
            ),
          ),
        );
        expect(
          HydrationReminderSettings.fromChannelMap(<Object?, Object?>{
            'enabled': true,
            'startMinuteOfDay': 480,
            'endMinuteOfDay': 1260,
            'intervalMinutes': invalidInterval,
            'pauseWhenDailyGoalReached': true,
            'scheduleRevision': 1,
          }),
          isNull,
        );
      }

      // All four production intervals round-trip cleanly.
      for (final preset in HydrationReminderIntervalPreset.productionValues) {
        final productionSettings = settings.copyWith(
          intervalMinutes: preset.minutes,
          scheduleRevision: 6,
        );
        expect(productionSettings.intervalPreset, preset);
        final roundTripped = HydrationReminderSettings.fromChannelMap(
          <Object?, Object?>{
            'enabled': productionSettings.enabled,
            'startMinuteOfDay': productionSettings.startMinuteOfDay,
            'endMinuteOfDay': productionSettings.endMinuteOfDay,
            'intervalMinutes': productionSettings.intervalMinutes,
            'pauseWhenDailyGoalReached':
                productionSettings.pauseWhenDailyGoalReached,
            'scheduleRevision': productionSettings.scheduleRevision,
          },
        );
        expect(roundTripped, productionSettings);
      }
    });
  });

  group('HydrationDailySnapshot', () {
    test('distinguishes explicit 0 ml intake from unknown null intake', () {
      final today = DateTime(2026, 12, 30, 14, 15);
      final explicitZero = HydrationDailySnapshot.forDate(
        localDate: today,
        consumedMl: 0,
        targetMl: 2400,
      );
      expect(explicitZero.dateKey, '2026-12-30');
      expect(explicitZero.consumedMl, 0);
      expect(explicitZero.targetMl, 2400);
      expect(explicitZero.isFreshForDate('2026-12-30'), isTrue);
      expect(explicitZero.isFreshForDate('2026-12-31'), isFalse);
      expect(explicitZero.isGoalReachedForDate('2026-12-30'), isFalse);

      final unknown = HydrationDailySnapshot.forDate(
        localDate: today,
        consumedMl: null,
        targetMl: 2400,
      );
      expect(unknown.dateKey, isNull);
      expect(unknown.consumedMl, isNull);
      expect(unknown.targetMl, 2400);
      expect(unknown.isFreshForDate('2026-12-30'), isFalse);
      expect(unknown.isGoalReachedForDate('2026-12-30'), isFalse);
    });

    test('computes goal completion only for fresh same-day snapshots', () {
      final snapshot = HydrationDailySnapshot(
        dateKey: '2026-12-30',
        consumedMl: 2000,
        targetMl: 2000,
      );
      expect(snapshot.isGoalReachedForDate('2026-12-30'), isTrue);
      expect(snapshot.isGoalReachedForDate('2026-12-31'), isFalse);

      final noGoal = HydrationDailySnapshot(
        dateKey: '2026-12-30',
        consumedMl: 5000,
        targetMl: null,
      );
      expect(noGoal.isFreshForDate('2026-12-30'), isTrue);
      expect(noGoal.targetMl, isNull);
      expect(noGoal.isGoalReachedForDate('2026-12-30'), isFalse);
      expect(noGoal.toChannelMap(_ownerCanonical), const <String, Object?>{
        'ownerUserId': _ownerCanonical,
        'dateKey': '2026-12-30',
        'consumedMl': 5000,
        'targetMl': null,
      });

      final parsedNoGoal = HydrationDailySnapshot.fromChannelMap(
        const <Object?, Object?>{
          'dateKey': '2026-12-30',
          'consumedMl': 5000,
          'targetMl': null,
          'capturedAtEpochMs': 1700000000000,
        },
      );
      expect(parsedNoGoal?.targetMl, isNull);
      expect(parsedNoGoal?.consumedMl, 5000);
      expect(parsedNoGoal?.isGoalReachedForDate('2026-12-30'), isFalse);
    });

    test(
      'never accepts 0 ml as a daily goal or substitute for a missing goal',
      () {
        expect(
          () => HydrationDailySnapshot(
            dateKey: '2026-12-30',
            consumedMl: 500,
            targetMl: 0,
          ),
          throwsA(
            isA<HydrationReminderValidationException>().having(
              (e) => e.error,
              'error',
              HydrationReminderValidationError.invalidSnapshot,
            ),
          ),
        );
        expect(
          () => HydrationDailySnapshot.unknownIntake(targetMl: 0),
          throwsA(isA<HydrationReminderValidationException>()),
        );
        expect(
          HydrationDailySnapshot.fromChannelMap(const <Object?, Object?>{
            'dateKey': '2026-12-30',
            'consumedMl': 500,
            'targetMl': 0,
          }),
          isNull,
        );
      },
    );
  });

  group('HydrationNotificationPermissionSnapshot', () {
    test('fails closed when flags contradict granted status', () {
      final granted = HydrationNotificationPermissionSnapshot.fromChannelMap(
        const <Object?, Object?>{
          'status': 'granted',
          'notificationsEnabled': true,
          'channelEnabled': true,
          'runtimePermissionGranted': true,
          'canShowNotification': true,
        },
      );
      expect(granted.status, HydrationNotificationPermissionStatus.granted);
      expect(granted.canShowNotification, isTrue);

      final channelMuted =
          HydrationNotificationPermissionSnapshot.fromChannelMap(
            const <Object?, Object?>{
              'status': 'granted',
              'notificationsEnabled': true,
              'channelEnabled': false,
              'runtimePermissionGranted': true,
              'canShowNotification': true,
            },
          );
      expect(channelMuted.status, HydrationNotificationPermissionStatus.denied);
      expect(channelMuted.canShowNotification, isFalse);

      final malformed = HydrationNotificationPermissionSnapshot.fromChannelMap(
        const <Object?, Object?>{'status': 'granted'},
      );
      expect(
        malformed.status,
        HydrationNotificationPermissionStatus.unavailable,
      );
      expect(malformed.canShowNotification, isFalse);
      expect(malformed.uiState, HydrationPermissionUiState.unavailable);
    });

    test(
      'classifies all 7 notification permission and channel UI states cleanly',
      () {
        const notRequested = HydrationNotificationPermissionSnapshot(
          status: HydrationNotificationPermissionStatus.denied,
          notificationsEnabled: true,
          channelEnabled: true,
          runtimePermissionGranted: false,
          canShowNotification: false,
          hasRequestedPermission: false,
        );
        expect(
          notRequested.uiState,
          HydrationPermissionUiState.notYetRequested,
        );

        const denied = HydrationNotificationPermissionSnapshot(
          status: HydrationNotificationPermissionStatus.denied,
          notificationsEnabled: true,
          channelEnabled: true,
          runtimePermissionGranted: false,
          canShowNotification: false,
          hasRequestedPermission: true,
        );
        expect(denied.uiState, HydrationPermissionUiState.denied);

        const permanentlyDenied = HydrationNotificationPermissionSnapshot(
          status: HydrationNotificationPermissionStatus.permanentlyDenied,
          notificationsEnabled: true,
          channelEnabled: true,
          runtimePermissionGranted: false,
          canShowNotification: false,
          hasRequestedPermission: true,
        );
        expect(
          permanentlyDenied.uiState,
          HydrationPermissionUiState.permanentlyDenied,
        );

        const notificationsDisabled = HydrationNotificationPermissionSnapshot(
          status: HydrationNotificationPermissionStatus.denied,
          notificationsEnabled: false,
          channelEnabled: true,
          runtimePermissionGranted: true,
          canShowNotification: false,
        );
        expect(
          notificationsDisabled.uiState,
          HydrationPermissionUiState.notificationsDisabled,
        );

        const channelBlocked = HydrationNotificationPermissionSnapshot(
          status: HydrationNotificationPermissionStatus.denied,
          notificationsEnabled: true,
          channelEnabled: false,
          runtimePermissionGranted: true,
          canShowNotification: false,
        );
        expect(
          channelBlocked.uiState,
          HydrationPermissionUiState.channelBlocked,
        );

        const notRequired = HydrationNotificationPermissionSnapshot(
          status: HydrationNotificationPermissionStatus.notRequired,
          notificationsEnabled: true,
          channelEnabled: true,
          runtimePermissionGranted: true,
          canShowNotification: true,
        );
        expect(notRequired.uiState, HydrationPermissionUiState.granted);

        final parsedUnrequested =
            HydrationNotificationPermissionSnapshot.fromChannelMap(
              const <Object?, Object?>{
                'status': 'denied',
                'notificationsEnabled': true,
                'channelEnabled': true,
                'runtimePermissionGranted': false,
                'canShowNotification': false,
                'hasRequestedPermission': false,
              },
            );
        expect(parsedUnrequested.hasRequestedPermission, isFalse);
        expect(
          parsedUnrequested.uiState,
          HydrationPermissionUiState.notYetRequested,
        );
      },
    );

    test('parses structured channelState, notificationManagerAvailable, and errorCategory while preserving legacy compatibility', () {
      final missingChannel =
          HydrationNotificationPermissionSnapshot.fromChannelMap(
            const <Object?, Object?>{
              'status': 'granted',
              'notificationsEnabled': true,
              'channelEnabled': false,
              'channelState': 'missing',
              'runtimePermissionGranted': true,
              'canShowNotification': true,
              'hasRequestedPermission': true,
              'notificationManagerAvailable': true,
              'errorCategory': 'channel_missing',
            },
          );
      expect(missingChannel.channelState, HydrationChannelState.missing);
      expect(missingChannel.notificationManagerAvailable, isTrue);
      expect(
        missingChannel.errorCategory,
        HydrationDiagnosticErrorCategory.channelMissing,
      );
      expect(missingChannel.canShowNotification, isFalse);
      expect(missingChannel.uiState, HydrationPermissionUiState.channelMissing);

      final checkFailed =
          HydrationNotificationPermissionSnapshot.fromChannelMap(
            const <Object?, Object?>{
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
          );
      expect(checkFailed.channelState, HydrationChannelState.error);
      expect(checkFailed.notificationManagerAvailable, isTrue);
      expect(
        checkFailed.errorCategory,
        HydrationDiagnosticErrorCategory.channelCheckFailed,
      );
      expect(checkFailed.uiState, HydrationPermissionUiState.channelError);

      final managerUnavailable =
          HydrationNotificationPermissionSnapshot.fromChannelMap(
            const <Object?, Object?>{
              'status': 'denied',
              'notificationsEnabled': false,
              'channelEnabled': false,
              'channelState': 'error',
              'runtimePermissionGranted': true,
              'canShowNotification': false,
              'notificationManagerAvailable': false,
              'errorCategory': 'notification_manager_unavailable',
            },
          );
      expect(managerUnavailable.notificationManagerAvailable, isFalse);
      expect(managerUnavailable.channelState, HydrationChannelState.error);
      expect(
        managerUnavailable.errorCategory,
        HydrationDiagnosticErrorCategory.notificationManagerUnavailable,
      );
      expect(
        managerUnavailable.uiState,
        HydrationPermissionUiState.channelError,
      );

      for (final state in HydrationChannelState.values) {
        expect(HydrationChannelState.fromId(state.id), state);
      }
      expect(HydrationChannelState.fromId('unknown_state'), isNull);
    });
  });

  group('HydrationReminderSchedulingState', () {
    test('parses complete state payload safely and rejects invalid shapes', () {
      final state = HydrationReminderSchedulingState.fromChannelMap(
        const <Object?, Object?>{
          'isSchemaSupported': true,
          'hasActiveOwner': true,
          'activeOwnerUserId': _ownerCanonical,
          'settings': <String, Object?>{
            'enabled': true,
            'startMinuteOfDay': 480,
            'endMinuteOfDay': 1260,
            'intervalMinutes': 60,
            'pauseWhenDailyGoalReached': true,
            'scheduleRevision': 2,
          },
          'hydrationSnapshot': <String, Object?>{
            'dateKey': '2026-12-30',
            'consumedMl': 1500,
            'targetMl': 2500,
            'capturedAtEpochMs': 1700000000000,
          },
          'snoozeUntilEpochMs': null,
          'lastFiredSlotEpochMs': null,
          'nextPlannedTriggerEpochMs': 1700003600000,
          'permission': <String, Object?>{
            'status': 'granted',
            'notificationsEnabled': true,
            'channelEnabled': true,
            'runtimePermissionGranted': true,
            'canShowNotification': true,
          },
          'scheduleStatus': 'scheduled',
          'planStatus': 'scheduled_regular',
          'planReason': 'regular_slot_in_window',
          'shouldScheduleAlarm': true,
          'nextTriggerEpochMs': 1700003600000,
          'nextTriggerKind': 'regular',
          'isInsideActiveWindow': true,
          'isDailyGoalPaused': false,
        },
      );

      expect(state, isNotNull);
      expect(state!.isSchemaSupported, isTrue);
      expect(state.hasActiveOwner, isTrue);
      expect(state.activeOwnerUserId, _ownerCanonical);
      expect(state.settings?.intervalMinutes, 60);
      expect(state.hydrationSnapshot?.consumedMl, 1500);
      expect(state.hydrationSnapshot?.targetMl, 2500);
      expect(state.scheduleStatus, HydrationScheduleSyncStatus.scheduled);
      expect(state.planStatus, HydrationPlanStatus.scheduledRegular);
      expect(state.planReason, HydrationPlanReason.regularSlotInWindow);
      expect(state.nextTriggerKind, HydrationTriggerKind.regular);
      expect(state.isInsideActiveWindow, isTrue);
      expect(state.isDailyGoalPaused, isFalse);
      // Older native payload omitting the 7 diagnostic fields stays null safely.
      expect(state.hasPendingAlarm, isNull);
      expect(state.lastAttemptedSlotEpochMs, isNull);
      expect(state.lastDeliveryOutcome, isNull);
      expect(state.lastAlarmReceivedEpochMs, isNull);
      expect(state.lastAlarmPlannedEpochMs, isNull);
      expect(state.lastNotificationPostedEpochMs, isNull);
      expect(state.lastErrorCategory, isNull);

      expect(
        HydrationReminderSchedulingState.fromChannelMap(
          const <Object?, Object?>{'isSchemaSupported': true},
        ),
        isNull,
      );
    });

    test('parses all native diagnostic fields safely and ignores unknown or malformed values', () {
      Map<Object?, Object?> baseMap() => <Object?, Object?>{
        'isSchemaSupported': true,
        'hasActiveOwner': true,
        'activeOwnerUserId': _ownerCanonical,
        'settings': <String, Object?>{
          'enabled': true,
          'startMinuteOfDay': 480,
          'endMinuteOfDay': 1260,
          'intervalMinutes': 60,
          'pauseWhenDailyGoalReached': true,
          'scheduleRevision': 2,
        },
        'hydrationSnapshot': null,
        'snoozeUntilEpochMs': null,
        'lastFiredSlotEpochMs': 1700000000000,
        'lastAttemptedSlotEpochMs': 1700001800000,
        'nextPlannedTriggerEpochMs': 1700003600000,
        'hasPendingAlarm': true,
        'lastDeliveryOutcome': 'notification_posted',
        'lastAlarmReceivedEpochMs': 1700001800123,
        'lastAlarmPlannedEpochMs': 1700001800000,
        'lastNotificationPostedEpochMs': 1700001800456,
        'lastErrorCategory': 'channel_missing',
        'permission': <String, Object?>{
          'status': 'granted',
          'notificationsEnabled': true,
          'channelEnabled': true,
          'runtimePermissionGranted': true,
          'canShowNotification': true,
        },
        'scheduleStatus': 'scheduled',
        'planStatus': 'scheduled_regular',
        'planReason': 'regular_slot_in_window',
        'shouldScheduleAlarm': true,
        'nextTriggerEpochMs': 1700003600000,
        'nextTriggerKind': 'regular',
        'isInsideActiveWindow': true,
        'isDailyGoalPaused': false,
      };

      final first = HydrationReminderSchedulingState.fromChannelMap(baseMap());
      final second = HydrationReminderSchedulingState.fromChannelMap(baseMap());
      expect(first, isNotNull);
      expect(first, second);
      expect(first.hashCode, second.hashCode);
      expect(first!.hasPendingAlarm, isTrue);
      expect(first.lastAttemptedSlotEpochMs, 1700001800000);
      expect(
        first.lastDeliveryOutcome,
        HydrationDeliveryOutcome.notificationPosted,
      );
      expect(first.lastAlarmReceivedEpochMs, 1700001800123);
      expect(first.lastAlarmPlannedEpochMs, 1700001800000);
      expect(first.lastNotificationPostedEpochMs, 1700001800456);
      expect(
        first.lastErrorCategory,
        HydrationDiagnosticErrorCategory.channelMissing,
      );

      final different = HydrationReminderSchedulingState.fromChannelMap(
        baseMap()..['hasPendingAlarm'] = false,
      );
      expect(different, isNot(first));

      final unknownAndMalformed =
          HydrationReminderSchedulingState.fromChannelMap(
            baseMap()
              ..['hasPendingAlarm'] = 'yes'
              ..['lastAttemptedSlotEpochMs'] = -1
              ..['lastDeliveryOutcome'] = 'future_unknown_outcome'
              ..['lastAlarmReceivedEpochMs'] = '123'
              ..['lastAlarmPlannedEpochMs'] = null
              ..['lastNotificationPostedEpochMs'] = -99
              ..['lastErrorCategory'] = 'SecurityException: raw token',
          );
      expect(unknownAndMalformed, isNotNull);
      expect(unknownAndMalformed!.hasPendingAlarm, isNull);
      expect(unknownAndMalformed.lastAttemptedSlotEpochMs, isNull);
      expect(unknownAndMalformed.lastDeliveryOutcome, isNull);
      expect(unknownAndMalformed.lastAlarmReceivedEpochMs, isNull);
      expect(unknownAndMalformed.lastAlarmPlannedEpochMs, isNull);
      expect(unknownAndMalformed.lastNotificationPostedEpochMs, isNull);
      expect(unknownAndMalformed.lastErrorCategory, isNull);

      for (final outcome in HydrationDeliveryOutcome.values) {
        expect(HydrationDeliveryOutcome.fromId(outcome.id), outcome);
      }
      expect(HydrationDeliveryOutcome.values, hasLength(15));
      for (final category in HydrationDiagnosticErrorCategory.values) {
        expect(HydrationDiagnosticErrorCategory.fromId(category.id), category);
      }
      expect(HydrationDiagnosticErrorCategory.values, hasLength(17));
    });

    test('parses separated schedule/delivery diagnostics and bounded deliveryEventHistory in chronological order', () {
      final rawHistory = <Object?>[
        // Out-of-order entries, malformed item, raw error, and >20 cap check.
        'not-a-map',
        const <String, Object?>{'eventEpochMs': 0, 'outcome': 'alarm_received'},
        const <String, Object?>{
          'eventEpochMs': 1700001000000,
          'outcome': 'unknown_future_outcome',
        },
        for (var i = 0; i < 22; i++)
          <String, Object?>{
            'eventEpochMs': 1700000000000 + ((21 - i) * 60000),
            'plannedSlotEpochMs': i.isEven
                ? 1700000000000 + ((21 - i) * 60000)
                : 0,
            'outcome': i == 0
                ? 'next_alarm_schedule_failed'
                : i.isEven
                ? 'notification_posted'
                : 'suppressed_snooze_active',
            'errorCategory': i == 0
                ? 'alarm_schedule_failed'
                : 'RawException: do_not_leak',
          },
      ];

      Map<Object?, Object?> buildCompleteMap({
        List<Object?>? historyOverride,
        int? lastScheduleUpdatedEpochMs = 1700000600900,
      }) => <Object?, Object?>{
        'isSchemaSupported': true,
        'hasActiveOwner': true,
        'activeOwnerUserId': _ownerCanonical,
        'settings': const <String, Object?>{
          'enabled': true,
          'startMinuteOfDay': 480,
          'endMinuteOfDay': 1260,
          'intervalMinutes': 60,
          'pauseWhenDailyGoalReached': true,
          'scheduleRevision': 2,
        },
        'hydrationSnapshot': null,
        'snoozeUntilEpochMs': null,
        'lastFiredSlotEpochMs': 1700000000000,
        'lastAttemptedSlotEpochMs': 1700000600000,
        'lastDeliveryAttemptEpochMs': 1700000600500,
        'nextPlannedTriggerEpochMs': null,
        'hasPendingAlarm': false,
        'lastDeliveryOutcome': 'suppressed_outside_active_window',
        'lastScheduleOutcome': 'next_alarm_schedule_failed',
        'lastErrorCategory': null,
        'lastScheduleErrorCategory': 'alarm_manager_unavailable',
        'lastScheduleUpdatedEpochMs': lastScheduleUpdatedEpochMs,
        'deliveryEventHistory': historyOverride ?? rawHistory,
        'permission': const <String, Object?>{
          'status': 'granted',
          'notificationsEnabled': true,
          'channelEnabled': true,
          'channelState': 'enabled',
          'runtimePermissionGranted': true,
          'canShowNotification': true,
          'notificationManagerAvailable': true,
        },
        'scheduleStatus': 'schedule_failed',
        'planStatus': 'scheduled_regular',
        'planReason': 'regular_slot_in_window',
        'shouldScheduleAlarm': true,
        'nextTriggerEpochMs': 1700003600000,
        'nextTriggerKind': 'regular',
        'isInsideActiveWindow': true,
        'isDailyGoalPaused': false,
      };

      final state = HydrationReminderSchedulingState.fromChannelMap(
        buildCompleteMap(),
      );

      expect(state, isNotNull);
      expect(state!.lastDeliveryAttemptEpochMs, 1700000600500);
      expect(
        state.lastDeliveryOutcome,
        HydrationDeliveryOutcome.suppressedOutsideActiveWindow,
      );
      expect(
        state.lastScheduleOutcome,
        HydrationDeliveryOutcome.nextAlarmScheduleFailed,
      );
      expect(state.lastErrorCategory, isNull);
      expect(
        state.lastScheduleErrorCategory,
        HydrationDiagnosticErrorCategory.alarmManagerUnavailable,
      );
      expect(state.lastScheduleUpdatedEpochMs, 1700000600900);

      // History sorted ascending chronologically, capped to latest 20 entries, unmodifiable, and sanitized.
      expect(state.deliveryEventHistory, hasLength(20));
      for (var i = 1; i < state.deliveryEventHistory.length; i++) {
        expect(
          state.deliveryEventHistory[i].eventEpochMs,
          greaterThanOrEqualTo(state.deliveryEventHistory[i - 1].eventEpochMs),
        );
      }
      final latest = state.deliveryEventHistory.last;
      expect(latest.outcome, HydrationDeliveryOutcome.nextAlarmScheduleFailed);
      expect(
        latest.errorCategory,
        HydrationDiagnosticErrorCategory.alarmScheduleFailed,
      );
      expect(state.deliveryEventHistory[1].errorCategory, isNull);
      expect(
        () => state.deliveryEventHistory.add(latest),
        throwsUnsupportedError,
      );

      // Equality & hashCode respect both new fields and list contents.
      final duplicate = HydrationReminderSchedulingState.fromChannelMap(
        buildCompleteMap(),
      );
      final withEmptyHistory = HydrationReminderSchedulingState.fromChannelMap(
        buildCompleteMap(historyOverride: const <Object?>[]),
      );
      final withDifferentUpdateMs =
          HydrationReminderSchedulingState.fromChannelMap(
            buildCompleteMap(lastScheduleUpdatedEpochMs: 1700000600999),
          );
      expect(duplicate, state);
      expect(duplicate.hashCode, state.hashCode);
      expect(withEmptyHistory, isNotNull);
      expect(withEmptyHistory!.deliveryEventHistory, isEmpty);
      expect(withEmptyHistory, isNot(state));
      expect(withDifferentUpdateMs, isNot(state));
      expect(
        const HydrationDeliveryEvent(
          eventEpochMs: 1700001000000,
          plannedSlotEpochMs: 1700000900000,
          outcome: HydrationDeliveryOutcome.alarmScheduled,
        ),
        const HydrationDeliveryEvent(
          eventEpochMs: 1700001000000,
          plannedSlotEpochMs: 1700000900000,
          outcome: HydrationDeliveryOutcome.alarmScheduled,
        ),
      );
    });
  });
}
