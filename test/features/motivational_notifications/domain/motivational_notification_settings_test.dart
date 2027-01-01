import 'package:fittrack/features/motivational_notifications/domain/motivational_notification_settings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('MotivationalNotificationSettings', () {
    test('defaults match native Kotlin defaults and are valid', () {
      const settings = MotivationalNotificationSettings.defaults();
      expect(settings.enabled, isFalse);
      expect(settings.startMinuteOfDay, 9 * 60);
      expect(settings.endMinuteOfDay, 20 * 60);
      expect(settings.notificationsPerDay, 3);
      expect(settings.minSpacingMinutes, 90);
      expect(settings.scheduleRevision, 1);
      expect(settings.windowDurationMinutes, 660);
      expect(settings.effectiveMaxNotificationsPerDay, 8);
      expect(settings.isValid, isTrue);
      expect(settings.validate(), isEmpty);
    });

    test('dynamic capacity follows min(12, floor(window / spacing) + 1)', () {
      expect(
        MotivationalNotificationSettings.effectiveMaxNotificationsForWindow(
          0,
          90,
        ),
        0,
      );
      expect(
        MotivationalNotificationSettings.effectiveMaxNotificationsForWindow(
          90,
          90,
        ),
        2,
      );
      expect(
        MotivationalNotificationSettings.effectiveMaxNotificationsForWindow(
          450,
          90,
        ),
        6,
      );
      expect(
        MotivationalNotificationSettings.effectiveMaxNotificationsForWindow(
          660,
          90,
        ),
        8,
      );
      expect(
        MotivationalNotificationSettings.effectiveMaxNotificationsForWindow(
          990,
          90,
        ),
        12,
      );
      expect(MotivationalNotificationSettings.maxSlotsForWindow(1439, 90), 16);
      expect(
        MotivationalNotificationSettings.effectiveMaxNotificationsForWindow(
          1439,
          90,
        ),
        12,
      );
    });

    test('validates same-day window, dynamic count, spacing, and revision', () {
      const invertedWindow = MotivationalNotificationSettings(
        startMinuteOfDay: 18 * 60,
        endMinuteOfDay: 9 * 60,
        notificationsPerDay: 2,
      );
      expect(
        invertedWindow.validate(),
        contains(MotivationalSettingsValidationError.invalidTimeWindow),
      );

      const exceedingCapacity = MotivationalNotificationSettings(
        startMinuteOfDay: 9 * 60,
        endMinuteOfDay: 10 * 60 + 30, // 90 min -> max 2
        notificationsPerDay: 3,
        minSpacingMinutes: 90,
      );
      expect(
        exceedingCapacity.validate(),
        equals(const <MotivationalSettingsValidationError>[
          MotivationalSettingsValidationError.invalidNotificationsPerDay,
        ]),
      );

      const badSpacing = MotivationalNotificationSettings(
        minSpacingMinutes: 10,
        scheduleRevision: 0,
      );
      expect(
        badSpacing.validate(),
        containsAll(const <MotivationalSettingsValidationError>[
          MotivationalSettingsValidationError.invalidMinSpacing,
          MotivationalSettingsValidationError.invalidScheduleRevision,
        ]),
      );
    });

    test('copyWith, equality, and channel round-trip preserve all fields', () {
      const original = MotivationalNotificationSettings(
        enabled: true,
        startMinuteOfDay: 8 * 60,
        endMinuteOfDay: 21 * 60,
        notificationsPerDay: 4,
        minSpacingMinutes: 120,
        scheduleRevision: 3,
      );
      final map = original.toChannelMap();
      final decoded = MotivationalNotificationSettings.fromChannelMap(map);
      expect(decoded, equals(original));
      expect(original.copyWith(enabled: false).enabled, isFalse);
      expect(original.toSaveArguments(ownerUserId: 'abc'), <String, Object?>{
        'ownerUserId': 'abc',
        'enabled': true,
        'startMinuteOfDay': 480,
        'endMinuteOfDay': 1260,
        'notificationsPerDay': 4,
        'minSpacingMinutes': 120,
      });
    });

    test('normalizes owner UUIDs, date keys, and destinations strictly', () {
      expect(
        normalizeMotivationalNotificationOwner(
          '  123E4567-E89B-42D3-A456-426614174001  ',
        ),
        '123e4567-e89b-42d3-a456-426614174001',
      );
      expect(normalizeMotivationalNotificationOwner('not-a-uuid'), isNull);
      expect(
        normalizeMotivationalNotificationDateKey('2026-12-31'),
        '2026-12-31',
      );
      expect(normalizeMotivationalNotificationDateKey('2026-02-29'), isNull);
      expect(formatMotivationalNotificationMinuteOfDay(540), '09:00');
      expect(formatMotivationalNotificationMinuteOfDay(1439), '23:59');

      final parsed = MotivationalNotificationDestination.fromChannelValue(
        const <String, Object?>{'destination': 'motivation'},
      );
      expect(parsed?.isMotivation, isTrue);
      expect(
        MotivationalNotificationDestination.fromChannelValue(
          const <String, Object?>{'destination': 'workouts'},
        ),
        isNull,
      );
    });

    test('decodes state, permission, and runtime maps safely', () {
      final state = MotivationalNotificationState.fromChannelMap(
        const <String, Object?>{
          'ok': true,
          'isSchemaSupported': true,
          'hasActiveOwner': true,
          'activeOwnerUserId': '123e4567-e89b-42d3-a456-426614174001',
          'scheduleStatus': 'scheduled',
          'hasPendingAlarm': true,
          'planReason': 'slot_today',
          'nextTriggerEpochMs': 1700000000000,
          'nextTriggerDateKey': '2026-12-31',
          'settings': <String, Object?>{
            'enabled': true,
            'startMinuteOfDay': 540,
            'endMinuteOfDay': 1200,
            'notificationsPerDay': 3,
            'minSpacingMinutes': 90,
            'effectiveMaxNotificationsPerDay': 8,
            'scheduleRevision': 2,
          },
          'runtimeState': <String, Object?>{
            'lastFiredDateKey': '2026-12-30',
            'lastFiredSlotEpochMs': 1699990000000,
            'nextPlannedTriggerEpochMs': 1700000000000,
            'lastScheduledRevision': 2,
            'dailySlotsDateKey': '2026-12-31',
            'dailySlotsEpochMs': <int>[1700000000000, 1700006000000],
            'recentMessageIds': <String>['consistency_01', 'hydration_02'],
            'lastDeliveredCategory': 'hydration',
            'lastDeliveredDateKey': '2026-12-30',
          },
          'permission': <String, Object?>{
            'status': 'granted',
            'notificationsEnabled': true,
            'channelEnabled': true,
            'channelState': 'enabled',
            'runtimePermissionGranted': true,
            'canShowNotification': true,
            'hasRequestedPermission': true,
            'notificationManagerAvailable': true,
            'errorCategory': null,
          },
          'errorCategory': null,
        },
      );
      expect(state, isNotNull);
      expect(state!.scheduleStatus, MotivationalScheduleSyncStatus.scheduled);
      expect(state.planReason, MotivationalPlanReason.slotToday);
      expect(
        state.runtimeState.lastDeliveredCategory,
        MotivationalCategory.hydration,
      );
      expect(state.permission.isGranted, isTrue);
      expect(
        MotivationalNotificationState.fromChannelMap(const <String, Object?>{
          'ok': true,
        }),
        isNull,
      );
    });
  });
}
