import 'package:fittrack/features/workout_reminders/domain/workout_reminder_settings.dart';
import 'package:flutter_test/flutter_test.dart';

const _ownerA = '123e4567-e89b-42d3-a456-426614174001';
const _ownerB = '123e4567-e89b-42d3-a456-426614174002';

void main() {
  group('WorkoutReminderSettings & helpers', () {
    test('defaults match approved FitTrack workout reminder defaults', () {
      const defaults = WorkoutReminderSettings.defaults();

      expect(defaults.masterEnabled, isFalse);
      expect(defaults.startMinuteOfDay, 9 * 60);
      expect(defaults.endMinuteOfDay, 20 * 60);
      expect(defaults.remindersPerDay, 3);
      expect(defaults.minSpacingMinutes, 90);
      expect(defaults.weekdays, isEmpty);
      expect(defaults.scheduleHistory, isEmpty);
      expect(defaults.scheduleRevision, 1);
      expect(defaults.isValid, isTrue);
      expect(defaults.windowDurationMinutes, 11 * 60);
      expect(defaults.maxPossibleSlots, (11 * 60 ~/ 90) + 1);
      expect(
        formatWorkoutReminderMinuteOfDay(defaults.startMinuteOfDay),
        '09:00',
      );
      expect(
        formatWorkoutReminderMinuteOfDay(defaults.endMinuteOfDay),
        '20:00',
      );
    });

    test(
      'validates time window, reminder count, spacing, weekdays, and revision',
      () {
        expect(
          WorkoutReminderSettings.validateFields(
            startMinuteOfDay: 1200,
            endMinuteOfDay: 1200,
            remindersPerDay: 3,
          ),
          contains(WorkoutSettingsValidationError.invalidTimeWindow),
        );
        expect(
          WorkoutReminderSettings.validateFields(
            startMinuteOfDay: -1,
            endMinuteOfDay: 1200,
            remindersPerDay: 3,
          ),
          contains(WorkoutSettingsValidationError.invalidTimeWindow),
        );
        expect(
          WorkoutReminderSettings.validateFields(
            startMinuteOfDay: 540,
            endMinuteOfDay: 1440,
            remindersPerDay: 3,
          ),
          contains(WorkoutSettingsValidationError.invalidTimeWindow),
        );

        expect(
          WorkoutReminderSettings.validateFields(
            startMinuteOfDay: 540,
            endMinuteOfDay: 1200,
            remindersPerDay: 0,
          ),
          contains(WorkoutSettingsValidationError.invalidRemindersPerDay),
        );
        expect(
          WorkoutReminderSettings.validateFields(
            startMinuteOfDay: 540,
            endMinuteOfDay: 1200,
            remindersPerDay: 13,
          ),
          contains(WorkoutSettingsValidationError.invalidRemindersPerDay),
        );

        expect(
          WorkoutReminderSettings.validateFields(
            startMinuteOfDay: 540,
            endMinuteOfDay: 1200,
            remindersPerDay: 3,
            minSpacingMinutes: 14,
          ),
          contains(WorkoutSettingsValidationError.invalidMinSpacing),
        );
        expect(
          WorkoutReminderSettings.validateFields(
            startMinuteOfDay: 540,
            endMinuteOfDay: 1200,
            remindersPerDay: 3,
            minSpacingMinutes: 721,
          ),
          contains(WorkoutSettingsValidationError.invalidMinSpacing),
        );

        expect(
          WorkoutReminderSettings.validateFields(
            startMinuteOfDay: 540,
            endMinuteOfDay: 1200,
            remindersPerDay: 3,
            weekdays: const <int>[1, 8],
          ),
          contains(WorkoutSettingsValidationError.invalidWeekday),
        );

        expect(
          WorkoutReminderSettings.validateFields(
            startMinuteOfDay: 540,
            endMinuteOfDay: 1200,
            remindersPerDay: 3,
            scheduleRevision: 0,
          ),
          contains(WorkoutSettingsValidationError.invalidScheduleRevision),
        );

        expect(
          () => WorkoutReminderSettings(
            startMinuteOfDay: 900,
            endMinuteOfDay: 800,
          ),
          throwsA(isA<WorkoutReminderValidationException>()),
        );
      },
    );

    test('computes dynamic effective maximum capped at 12 and enforces window capacity in validation and channel parsing', () {
      expect(WorkoutReminderSettings.effectiveMaxRemindersForWindow(-1, 90), 0);
      expect(WorkoutReminderSettings.effectiveMaxRemindersForWindow(90, 0), 0);
      expect(
        WorkoutReminderSettings.effectiveMaxRemindersForWindow(90, -15),
        0,
      );
      expect(WorkoutReminderSettings.effectiveMaxRemindersForWindow(90, 90), 2);
      expect(
        WorkoutReminderSettings.effectiveMaxRemindersForWindow(450, 90),
        6,
      );
      expect(
        WorkoutReminderSettings.effectiveMaxRemindersForWindow(660, 90),
        8,
      );
      expect(
        WorkoutReminderSettings.effectiveMaxRemindersForWindow(990, 90),
        12,
      );
      expect(WorkoutReminderSettings.maxSlotsForWindow(1439, 90), 16);
      expect(
        WorkoutReminderSettings.effectiveMaxRemindersForWindow(1439, 90),
        12,
      );

      final defaultWindow = const WorkoutReminderSettings.defaults();
      expect(defaultWindow.effectiveMaxRemindersPerDay, 8);
      expect(defaultWindow.effectiveRemindersPerDay, 3);

      final fullDay = WorkoutReminderSettings(
        startMinuteOfDay: 0,
        endMinuteOfDay: 1439,
        remindersPerDay: 12,
      );
      expect(fullDay.maxPossibleSlots, 16);
      expect(fullDay.effectiveMaxRemindersPerDay, 12);
      expect(fullDay.effectiveRemindersPerDay, 12);
      expect(fullDay.isValid, isTrue);

      final wideEnoughForTwelve = WorkoutReminderSettings(
        startMinuteOfDay: 360,
        endMinuteOfDay: 1350, // 06:00 - 22:30 (990 min)
        remindersPerDay: 12,
      );
      expect(wideEnoughForTwelve.effectiveMaxRemindersPerDay, 12);
      expect(wideEnoughForTwelve.isValid, isTrue);

      // Boundary windows: 1 and exact effective maximum accepted; max + 1 rejected.
      const boundaryCases = <({int start, int end, int expectedMax})>[
        (start: 540, end: 630, expectedMax: 2), // 90m -> 2
        (start: 540, end: 990, expectedMax: 6), // 450m -> 6
        (start: 540, end: 1200, expectedMax: 8), // 660m -> 8
        (start: 360, end: 1350, expectedMax: 12), // 990m -> 12
        (start: 0, end: 1439, expectedMax: 12), // 1439m (raw 16) -> 12
      ];
      for (final boundary in boundaryCases) {
        expect(
          WorkoutReminderSettings(
            startMinuteOfDay: boundary.start,
            endMinuteOfDay: boundary.end,
            remindersPerDay: 1,
          ).isValid,
          isTrue,
        );
        expect(
          WorkoutReminderSettings(
            startMinuteOfDay: boundary.start,
            endMinuteOfDay: boundary.end,
            remindersPerDay: boundary.expectedMax,
          ).isValid,
          isTrue,
        );
        expect(
          WorkoutReminderSettings.validateFields(
            startMinuteOfDay: boundary.start,
            endMinuteOfDay: boundary.end,
            remindersPerDay: boundary.expectedMax + 1,
          ),
          equals(const <WorkoutSettingsValidationError>[
            WorkoutSettingsValidationError.invalidRemindersPerDay,
          ]),
        );
      }

      final oversizedDraft = WorkoutReminderSettings(
        startMinuteOfDay: 540,
        endMinuteOfDay: 1200, // 09:00 - 20:00 (max 8)
        remindersPerDay: 12,
        allowInvalid: true,
      );
      expect(oversizedDraft.effectiveMaxRemindersPerDay, 8);
      expect(oversizedDraft.effectiveRemindersPerDay, 8);
      expect(
        oversizedDraft.validate(),
        equals(const <WorkoutSettingsValidationError>[
          WorkoutSettingsValidationError.invalidRemindersPerDay,
        ]),
      );

      expect(
        WorkoutReminderSettings.validateFields(
          startMinuteOfDay: 540,
          endMinuteOfDay: 600, // 60 min -> max 1
          remindersPerDay: 2,
        ),
        equals(const <WorkoutSettingsValidationError>[
          WorkoutSettingsValidationError.invalidRemindersPerDay,
        ]),
      );

      // Invalid window or spacing must not add a misleading count error when count is in 1..12.
      expect(
        WorkoutReminderSettings.validateFields(
          startMinuteOfDay: 1200,
          endMinuteOfDay: 1200,
          remindersPerDay: 12,
        ),
        equals(const <WorkoutSettingsValidationError>[
          WorkoutSettingsValidationError.invalidTimeWindow,
        ]),
      );
      expect(
        WorkoutReminderSettings.validateFields(
          startMinuteOfDay: 540,
          endMinuteOfDay: 600,
          remindersPerDay: 12,
          minSpacingMinutes: 0,
        ),
        equals(const <WorkoutSettingsValidationError>[
          WorkoutSettingsValidationError.invalidMinSpacing,
        ]),
      );

      // fromChannelMap rejects oversized count for window, accepts normalized settings.
      expect(
        WorkoutReminderSettings.fromChannelMap(const <Object?, Object?>{
          'masterEnabled': true,
          'startMinuteOfDay': 540,
          'endMinuteOfDay': 1200,
          'remindersPerDay': 9,
          'minSpacingMinutes': 90,
          'weekdays': <Object?>[1, 3, 5],
          'scheduleHistory': <Object?>[],
          'scheduleRevision': 2,
        }),
        isNull,
      );
      expect(
        WorkoutReminderSettings.fromChannelMap(const <Object?, Object?>{
          'masterEnabled': true,
          'startMinuteOfDay': 540,
          'endMinuteOfDay': 1200,
          'remindersPerDay': 8,
          'minSpacingMinutes': 90,
          'weekdays': <Object?>[1, 3, 5],
          'scheduleHistory': <Object?>[],
          'scheduleRevision': 2,
        })?.remindersPerDay,
        8,
      );
      expect(
        WorkoutReminderSettings.fromChannelMap(const <Object?, Object?>{
          'masterEnabled': true,
          'startMinuteOfDay': 540,
          'endMinuteOfDay': 600,
          'remindersPerDay': 1,
          'minSpacingMinutes': 90,
          'weekdays': <Object?>[1],
          'scheduleHistory': <Object?>[],
          'scheduleRevision': 2,
        })?.remindersPerDay,
        1,
      );
    });

    test(
      'resolves effective-dated weekday schedules across Monday boundaries',
      () {
        final history = <WorkoutWeekdayScheduleEntry>[
          WorkoutWeekdayScheduleEntry(
            effectiveFromDateKey: '2026-12-28', // next Monday
            weekdays: const <int>[2, 4, 6],
          ),
          WorkoutWeekdayScheduleEntry(
            effectiveFromDateKey: '2026-12-21', // current Monday
            weekdays: const <int>[1, 3, 5],
          ),
        ];

        final settings = WorkoutReminderSettings(
          masterEnabled: true,
          weekdays: const <int>[1, 3, 5],
          scheduleHistory: history,
          scheduleRevision: 2,
        );

        expect(settings.resolvedWeekdaysForDate('2026-12-20'), isEmpty);
        expect(settings.resolvedWeekdaysForDate('2026-12-23'), {1, 3, 5});
        expect(settings.resolvedWeekdaysForDate('2026-12-27'), {1, 3, 5});
        expect(settings.resolvedWeekdaysForDate('2026-12-28'), {2, 4, 6});
        expect(
          settings.isDateScheduled('2026-12-28', DateTime.tuesday),
          isTrue,
        );
        expect(
          settings.isDateScheduled('2026-12-28', DateTime.monday),
          isFalse,
        );

        // Duplicate effective dates fail schedule history normalization.
        expect(
          WorkoutEffectiveScheduleResolver.normalizeHistory(
            <WorkoutWeekdayScheduleEntry>[
              WorkoutWeekdayScheduleEntry(
                effectiveFromDateKey: '2026-12-28',
                weekdays: const <int>[1],
              ),
              WorkoutWeekdayScheduleEntry(
                effectiveFromDateKey: '2026-12-28',
                weekdays: const <int>[2],
              ),
            ],
          ),
          isNull,
        );
      },
    );

    test(
      'date and weekday label helpers reject impossible dates and invalid days',
      () {
        expect(normalizeWorkoutReminderIsoDate(' 2026-12-30 '), '2026-12-30');
        expect(normalizeWorkoutReminderIsoDate('2026-02-29'), isNull);
        expect(normalizeWorkoutReminderIsoDate('2024-02-29'), '2024-02-29');
        expect(normalizeWorkoutReminderIsoDate('2026-13-01'), isNull);
        expect(
          normalizeWorkoutReminderOwner('  ${_ownerA.toUpperCase()} '),
          _ownerA,
        );
        expect(normalizeWorkoutReminderOwner('not-a-uuid'), isNull);

        expect(workoutReminderWeekdayLabel(DateTime.monday), 'Monday');
        expect(workoutReminderWeekdayShortLabel(DateTime.sunday), 'Sun');
        expect(() => workoutReminderWeekdayLabel(0), throwsArgumentError);
      },
    );

    test('completion snapshot authoritativeness respects owner, date, and completion bit', () {
      final completed = WorkoutReminderDailyCompletionSnapshot(
        ownerUserId: _ownerA.toUpperCase(),
        dateKey: '2026-12-30',
        completed: true,
        capturedAtEpochMs: 1735550000000,
      );
      expect(completed.ownerUserId, _ownerA);
      expect(completed.isAuthoritativeFor(_ownerA, '2026-12-30'), isTrue);
      expect(completed.isAuthoritativeFor(_ownerB, '2026-12-30'), isFalse);
      expect(completed.isAuthoritativeFor(_ownerA, '2026-12-31'), isFalse);

      final notCompleted = WorkoutReminderDailyCompletionSnapshot(
        ownerUserId: _ownerA,
        dateKey: '2026-12-30',
        completed: false,
        capturedAtEpochMs: 1735550000000,
      );
      expect(notCompleted.isAuthoritativeFor(_ownerA, '2026-12-30'), isFalse);
      expect(notCompleted.matchesOwnerAndDate(_ownerA, '2026-12-30'), isTrue);
    });

    test(
      'permission snapshot fails closed when channel is missing or disabled',
      () {
        final blocked = WorkoutNotificationPermissionSnapshot.fromChannelMap(
          const <Object?, Object?>{
            'status': 'granted',
            'notificationsEnabled': true,
            'channelEnabled': false,
            'runtimePermissionGranted': true,
            'canShowNotification': true,
            'channelState': 'missing',
            'notificationManagerAvailable': true,
            'hasRequestedPermission': true,
          },
        );
        expect(blocked.canShowNotification, isFalse);
        expect(blocked.status, WorkoutReminderPermissionStatus.denied);
        expect(blocked.uiState, WorkoutPermissionUiState.channelMissing);

        final invalid = WorkoutNotificationPermissionSnapshot.fromChannelMap(
          const <Object?, Object?>{'status': 'unknown'},
        );
        expect(invalid.status, WorkoutReminderPermissionStatus.unavailable);
        expect(invalid.uiState, WorkoutPermissionUiState.unavailable);
      },
    );

    test('state and destination parsing validate structure and allow error payloads when enabled', () {
      final rawState = <Object?, Object?>{
        'ok': false,
        'isSchemaSupported': true,
        'hasActiveOwner': true,
        'activeOwnerUserId': _ownerA,
        'scheduleStatus': 'schedule_failed',
        'hasPendingAlarm': false,
        'planReason': 'slot_today',
        'isTodayScheduled': true,
        'isCompletedToday': false,
        'errorCategory': 'alarm_schedule_failed',
        'settings': <Object?, Object?>{
          'masterEnabled': true,
          'startMinuteOfDay': 540,
          'endMinuteOfDay': 1200,
          'remindersPerDay': 3,
          'minSpacingMinutes': 90,
          'weekdays': <Object?>[1, 3, 5],
          'scheduleHistory': <Object?>[],
          'scheduleRevision': 4,
        },
        'permission': const <Object?, Object?>{
          'status': 'granted',
          'notificationsEnabled': true,
          'channelEnabled': true,
          'runtimePermissionGranted': true,
          'canShowNotification': true,
        },
      };

      expect(WorkoutReminderState.fromChannelMap(rawState), isNull);
      final parsedErrorState = WorkoutReminderState.fromChannelMap(
        rawState,
        allowErrorPayload: true,
      );
      expect(parsedErrorState, isNotNull);
      expect(
        parsedErrorState!.scheduleStatus,
        WorkoutScheduleSyncStatus.scheduleFailed,
      );
      expect(parsedErrorState.errorCategory, 'alarm_schedule_failed');
      expect(parsedErrorState.settings?.weekdays, {1, 3, 5});

      expect(
        WorkoutNotificationDestination.fromChannelValue(
          const <Object?, Object?>{'destination': 'workouts'},
        ),
        const WorkoutNotificationDestination(destination: 'workouts'),
      );
      expect(
        WorkoutNotificationDestination.fromChannelValue(
          const <Object?, Object?>{'destination': 'hydration'},
        ),
        isNull,
      );
    });
  });
}
