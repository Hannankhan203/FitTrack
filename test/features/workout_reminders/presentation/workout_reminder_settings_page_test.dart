import 'dart:async';

import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/progress/domain/tracking_schedule.dart';
import 'package:fittrack/features/settings/domain/tracking_schedule_preference.dart';
import 'package:fittrack/features/settings/presentation/tracking_preferences_controller.dart';
import 'package:fittrack/features/settings/presentation/tracking_preferences_controller_scope.dart';
import 'package:fittrack/features/workout_reminders/domain/workout_reminder_repository.dart';
import 'package:fittrack/features/workout_reminders/domain/workout_reminder_settings.dart';
import 'package:fittrack/features/workout_reminders/presentation/workout_reminder_controller.dart';
import 'package:fittrack/features/workout_reminders/presentation/workout_reminder_scope.dart';
import 'package:fittrack/features/workout_reminders/presentation/workout_reminder_settings_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_workout_reminder_repository.dart';

const _ownerA = '123e4567-e89b-42d3-a456-426614174031';
const _ownerB = '123e4567-e89b-42d3-a456-426614174032';

class _FakeTrackingScheduleRepository
    implements TrackingSchedulePreferencesRepository {
  _FakeTrackingScheduleRepository({this._userId, DateTime? seedTimestamp})
    : _seedTimestamp = seedTimestamp ?? DateTime.utc(2026, 12, 23, 12);

  final StreamController<String?> _authChanges =
      StreamController<String?>.broadcast();
  final DateTime _seedTimestamp;
  final String? _userId;
  final List<TrackingScheduleEntry> savedEntries = <TrackingScheduleEntry>[];
  Completer<TrackingScheduleResult<TrackingScheduleEntry>>? saveGate;
  TrackingScheduleFailureKind? nextLoadFailure;
  TrackingScheduleFailureKind? nextSaveFailure;
  int saveCalls = 0;
  int clearCalls = 0;
  int _idCounter = 1;

  void seedEntry({
    required String userId,
    required TrackingSchedule schedule,
    TrackingScheduleCategory category = TrackingScheduleCategory.training,
  }) {
    final suffix = (_idCounter++).toString().padLeft(12, '0');
    savedEntries.add(
      TrackingScheduleEntry(
        id: '523e4567-e89b-42d3-a456-$suffix',
        userId: userId,
        category: category,
        schedule: schedule,
        createdAt: _seedTimestamp,
        updatedAt: _seedTimestamp,
      ),
    );
  }

  void dispose() {
    _authChanges.close();
  }

  @override
  String? get currentUserId => _userId;

  @override
  Stream<String?> get authenticatedUserChanges => _authChanges.stream;

  @override
  Future<TrackingScheduleResult<TrackingScheduleHistory>> loadHistory() async {
    final owner = _userId;
    if (owner == null) {
      return const TrackingScheduleFailure(
        TrackingScheduleFailureKind.unauthenticated,
      );
    }
    if (nextLoadFailure case final failure?) {
      nextLoadFailure = null;
      return TrackingScheduleFailure(failure);
    }
    return TrackingScheduleSuccess(
      TrackingScheduleHistory.fromEntries(
        savedEntries.where((entry) => entry.userId == owner),
      ),
    );
  }

  @override
  Future<TrackingScheduleResult<TrackingScheduleEntry>> savePreference({
    required TrackingScheduleCategory category,
    required TrackingSchedule schedule,
    required DateTime effectiveFrom,
  }) async {
    saveCalls++;
    final gate = saveGate;
    if (gate != null) {
      return gate.future;
    }
    final owner = _userId;
    if (owner == null) {
      return const TrackingScheduleFailure(
        TrackingScheduleFailureKind.unauthenticated,
      );
    }
    if (nextSaveFailure case final failure?) {
      nextSaveFailure = null;
      return TrackingScheduleFailure(failure);
    }
    final hasDuplicate = savedEntries.any(
      (existing) =>
          existing.userId == owner &&
          existing.category == category &&
          existing.effectiveFrom == effectiveFrom,
    );
    if (hasDuplicate) {
      return const TrackingScheduleFailure(
        TrackingScheduleFailureKind.conflict,
      );
    }
    final suffix = (_idCounter++).toString().padLeft(12, '0');
    final entry = TrackingScheduleEntry(
      id: '523e4567-e89b-42d3-a456-$suffix',
      userId: owner,
      category: category,
      schedule: schedule,
      createdAt: _seedTimestamp,
      updatedAt: _seedTimestamp,
    );
    savedEntries.add(entry);
    return TrackingScheduleSuccess(entry);
  }

  @override
  Future<TrackingScheduleResult<TrackingScheduleEntry>> clearPreference({
    required TrackingScheduleCategory category,
    required DateTime effectiveFrom,
  }) {
    clearCalls++;
    return savePreference(
      category: category,
      schedule: UnconfiguredTrackingSchedule.fromDate(effectiveFrom),
      effectiveFrom: effectiveFrom,
    );
  }
}

Widget _wrapPage({
  WorkoutReminderController? controller,
  TrackingPreferencesController? trackingController,
  bool provideViaScope = true,
  ThemeData? theme,
  double textScale = 1.0,
}) {
  final page = WorkoutReminderSettingsPage(
    controller: provideViaScope ? null : controller,
    trackingController: provideViaScope ? null : trackingController,
  );
  Widget home = page;
  if (provideViaScope && trackingController != null) {
    home = TrackingPreferencesControllerScope(
      controller: trackingController,
      child: home,
    );
  }
  if (provideViaScope && controller != null) {
    home = WorkoutReminderScope(controller: controller, child: home);
  }
  return FitTrackMotionScope(
    config: const FitTrackMotionConfig(reducedMotion: true),
    child: MaterialApp(
      theme: theme ?? AppTheme.light,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          alwaysUse24HourFormat: true,
          disableAnimations: true,
          textScaler: TextScaler.linear(textScale),
        ),
        child: child!,
      ),
      home: home,
    ),
  );
}

Future<void> _setTimeViaPicker(
  WidgetTester tester, {
  required Key triggerKey,
  required int hour,
  required int minute,
}) async {
  await tester.ensureVisible(find.byKey(triggerKey));
  await tester.tap(find.byKey(triggerKey));
  await tester.pumpAndSettle();

  await tester.tap(find.byIcon(Icons.keyboard_outlined));
  await tester.pumpAndSettle();

  final fields = find.byType(TextFormField);
  expect(fields, findsNWidgets(2));
  await tester.enterText(fields.at(0), hour.toString().padLeft(2, '0'));
  await tester.enterText(fields.at(1), minute.toString().padLeft(2, '0'));
  await tester.tap(find.text('OK'));
  await tester.pumpAndSettle();
}

void main() {
  group('WorkoutReminderSettingsPage', () {
    testWidgets(
      'shows initial loading card, then renders defaults cleanly without requesting permission',
      (tester) async {
        final now = DateTime(2026, 12, 30, 10, 0); // Wednesday
        final repo = FakeWorkoutReminderRepository(now: () => now);
        final gate =
            Completer<WorkoutReminderResult<WorkoutReminderState>>();
        repo.activateGate = gate;

        final trackingRepo = _FakeTrackingScheduleRepository(userId: _ownerA);
        final trackingController = TrackingPreferencesController(
          trackingRepo,
          clock: () => now,
        );
        await trackingController.load();

        final controller = WorkoutReminderController(
          repository: repo,
          now: () => now,
        )..bindTrackingPreferencesController(trackingController);
        addTearDown(() {
          controller.dispose();
          trackingController.dispose();
          trackingRepo.dispose();
        });

        final syncFuture = controller.syncOwner(_ownerA);
        await tester.pumpWidget(
          _wrapPage(
            controller: controller,
            trackingController: trackingController,
          ),
        );
        await tester.pump();

        expect(
          find.byKey(const Key('workout_reminder_loading_card')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('workout_reminder_master_card')),
          findsNothing,
        );
        expect(repo.requestPermissionCalls, 0);

        repo.activateGate = null;
        repo
          ..activeOwnerUserId = _ownerA
          ..preservedSettingsByOwner[_ownerA] =
              const WorkoutReminderSettings.defaults();
        gate.complete(
          WorkoutReminderSuccess<WorkoutReminderState>(
            repo.buildState(owner: _ownerA),
          ),
        );
        await syncFuture;
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('workout_reminder_loading_card')),
          findsNothing,
        );
        expect(
          tester
              .widget<SwitchListTile>(
                find.byKey(const Key('workout_reminder_master_switch')),
              )
              .value,
          isFalse,
        );
        for (var isoDay = DateTime.monday; isoDay <= DateTime.sunday; isoDay++) {
          expect(
            tester
                .widget<FilterChip>(
                  find.byKey(Key('workout_reminder_weekday_$isoDay')),
                )
                .selected,
            isFalse,
          );
        }
        expect(
          find.byKey(const Key('workout_reminder_empty_weekdays_note')),
          findsOneWidget,
        );
        expect(find.text('09:00'), findsOneWidget);
        expect(find.text('20:00'), findsOneWidget);
        expect(find.text('3 reminders per day'), findsOneWidget);
        expect(repo.requestPermissionCalls, 0);
      },
    );

    testWidgets(
      'renders signed-out, platform-unavailable, and unsupported-schema notices cleanly',
      (tester) async {
        final signedOutController = WorkoutReminderController(
          repository: FakeWorkoutReminderRepository(),
        );
        addTearDown(signedOutController.dispose);
        await signedOutController.syncOwner(null);

        await tester.pumpWidget(_wrapPage(controller: signedOutController));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('workout_reminder_signed_out_banner')),
          findsOneWidget,
        );

        final unsupportedController = WorkoutReminderController(
          repository: FakeWorkoutReminderRepository(isSupported: false),
        );
        addTearDown(unsupportedController.dispose);
        await unsupportedController.syncOwner(_ownerA);

        await tester.pumpWidget(_wrapPage(controller: unsupportedController));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('workout_reminder_unavailable_banner')),
          findsOneWidget,
        );

        final badSchemaController = WorkoutReminderController(
          repository: FakeWorkoutReminderRepository(isSchemaSupported: false),
        );
        addTearDown(badSchemaController.dispose);
        await badSchemaController.syncOwner(_ownerA);

        await tester.pumpWidget(_wrapPage(controller: badSchemaController));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('workout_reminder_unsupported_schema_banner')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'persists selected weekdays through canonical TrackingScheduleCategory.training with Monday-effective sync',
      (tester) async {
        final wednesday = DateTime(2026, 12, 30, 10, 0); // Next Mon: 2027-01-04
        final trackingRepo = _FakeTrackingScheduleRepository(userId: _ownerA);
        final trackingController = TrackingPreferencesController(
          trackingRepo,
          clock: () => wednesday,
        );
        await trackingController.load();

        final reminderRepo = FakeWorkoutReminderRepository(
          now: () => wednesday,
        );
        final controller = WorkoutReminderController(
          repository: reminderRepo,
          now: () => wednesday,
        )..bindTrackingPreferencesController(trackingController);
        addTearDown(() {
          controller.dispose();
          trackingController.dispose();
          trackingRepo.dispose();
        });

        await controller.syncOwner(_ownerA);

        await tester.pumpWidget(
          _wrapPage(
            controller: controller,
            trackingController: trackingController,
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.textContaining('Weekday changes take effect Monday, 2027-01-04'),
          findsOneWidget,
        );

        await tester.ensureVisible(
          find.byKey(const Key('workout_reminder_master_switch')),
        );
        await tester.tap(
          find.byKey(const Key('workout_reminder_master_switch')),
        );
        await tester.pumpAndSettle();

        for (final day in [DateTime.monday, DateTime.wednesday, DateTime.friday]) {
          await tester.ensureVisible(
            find.byKey(Key('workout_reminder_weekday_$day')),
          );
          await tester.tap(find.byKey(Key('workout_reminder_weekday_$day')));
          await tester.pumpAndSettle();
        }

        await tester.ensureVisible(
          find.byKey(const Key('workout_reminder_save')),
        );
        await tester.tap(find.byKey(const Key('workout_reminder_save')));
        await tester.pumpAndSettle();

        expect(trackingRepo.saveCalls, 1);
        final savedEntry = trackingRepo.savedEntries.single;
        expect(savedEntry.category, TrackingScheduleCategory.training);
        expect(savedEntry.effectiveFrom, DateTime.utc(2027, 1, 4));
        expect(
          savedEntry.schedule,
          FixedWeekdaysTrackingSchedule(
            weekdays: const {1, 3, 5},
            effectiveFrom: DateTime.utc(2027, 1, 4),
          ),
        );

        // Synced to native WorkoutReminderRepository & effective-dated history.
        expect(reminderRepo.syncWeekdayScheduleCalls, greaterThanOrEqualTo(1));
        expect(controller.settings.masterEnabled, isTrue);
        expect(
          controller.settings.resolvedWeekdaysForDate('2026-12-30'),
          isEmpty,
        );
        expect(
          controller.settings.resolvedWeekdaysForDate('2027-01-04'),
          equals({1, 3, 5}),
        );
        expect(
          find.byKey(const Key('workout_reminder_save_success')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('workout_reminder_pending_schedule_note')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'preserves existing unconfigured and flexible schedules when saving timing settings without touching weekdays, and clears fixed weekdays cleanly',
      (tester) async {
        final monday = DateTime(2026, 12, 28, 9, 0);
        final trackingRepo = _FakeTrackingScheduleRepository(userId: _ownerA)
          ..seedEntry(
            userId: _ownerA,
            schedule: FlexibleWeeklyTrackingSchedule(
              daysPerWeek: 3,
              effectiveFrom: DateTime.utc(2026, 12, 21),
            ),
          );
        final trackingController = TrackingPreferencesController(
          trackingRepo,
          clock: () => monday,
        );
        await trackingController.load();

        final reminderRepo = FakeWorkoutReminderRepository(now: () => monday);
        final controller = WorkoutReminderController(
          repository: reminderRepo,
          now: () => monday,
        )..bindTrackingPreferencesController(trackingController);
        addTearDown(() {
          controller.dispose();
          trackingController.dispose();
          trackingRepo.dispose();
        });
        await controller.syncOwner(_ownerA);

        await tester.pumpWidget(
          _wrapPage(
            controller: controller,
            trackingController: trackingController,
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('workout_reminder_flexible_note')),
          findsOneWidget,
        );

        // Increase reminder count without selecting any weekday -> Flexible schedule stays untouched.
        await tester.ensureVisible(
          find.byKey(const Key('workout_reminder_count_increment')),
        );
        await tester.tap(
          find.byKey(const Key('workout_reminder_count_increment')),
        );
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.byKey(const Key('workout_reminder_save')),
        );
        await tester.tap(find.byKey(const Key('workout_reminder_save')));
        await tester.pumpAndSettle();

        expect(trackingRepo.saveCalls, 0);
        expect(
          trackingController.activeScheduleFor(
            TrackingScheduleCategory.training,
          ),
          isA<FlexibleWeeklyTrackingSchedule>(),
        );
        expect(controller.settings.remindersPerDay, 4);

        // Now select Monday, save fixed schedule, then unselect Monday to clear back to Unconfigured.
        await tester.ensureVisible(
          find.byKey(const Key('workout_reminder_weekday_1')),
        );
        await tester.tap(find.byKey(const Key('workout_reminder_weekday_1')));
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const Key('workout_reminder_save')),
        );
        await tester.tap(find.byKey(const Key('workout_reminder_save')));
        await tester.pumpAndSettle();

        expect(trackingRepo.saveCalls, 1);
        expect(
          trackingController.latestSavedScheduleFor(
            TrackingScheduleCategory.training,
          ),
          isA<FixedWeekdaysTrackingSchedule>(),
        );

        // Today (2026-12-28) now has a saved immutable entry, so clearing targets next Monday (2027-01-04).
        await tester.ensureVisible(
          find.byKey(const Key('workout_reminder_weekday_1')),
        );
        await tester.tap(find.byKey(const Key('workout_reminder_weekday_1')));
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const Key('workout_reminder_save')),
        );
        await tester.tap(find.byKey(const Key('workout_reminder_save')));
        await tester.pumpAndSettle();

        expect(trackingRepo.clearCalls, 1);
        expect(
          trackingController.pendingEntryFor(
            TrackingScheduleCategory.training,
          )?.schedule,
          isA<UnconfiguredTrackingSchedule>(),
        );
      },
    );

    testWidgets(
      'rejects equal or inverted/overnight time windows, enforces dynamic count capacity up to 12, and saves valid time & count settings',
      (tester) async {
        final now = DateTime(2026, 12, 28, 9, 0);
        final reminderRepo = FakeWorkoutReminderRepository(now: () => now)
          ..preservedSettingsByOwner[_ownerA] = WorkoutReminderSettings(
            masterEnabled: true,
            weekdays: const {1, 3},
          );
        final controller = WorkoutReminderController(
          repository: reminderRepo,
          now: () => now,
        );
        addTearDown(controller.dispose);
        await controller.syncOwner(_ownerA);

        await tester.pumpWidget(_wrapPage(controller: controller));
        await tester.pumpAndSettle();

        // Equal start/end window (09:00 and 09:00) -> validation error, save blocked, count preserved and locked.
        await _setTimeViaPicker(
          tester,
          triggerKey: const Key('workout_reminder_end_time'),
          hour: 9,
          minute: 0,
        );
        expect(
          find.byKey(const Key('workout_reminder_window_error')),
          findsOneWidget,
        );
        expect(find.text('3 reminders per day'), findsOneWidget);
        expect(
          find.text(
            'Choose valid start and end hours above to set your daily reminder count.',
          ),
          findsOneWidget,
        );
        expect(
          tester
              .widget<IconButton>(
                find.byKey(const Key('workout_reminder_count_decrement')),
              )
              .onPressed,
          isNull,
        );
        expect(
          tester
              .widget<IconButton>(
                find.byKey(const Key('workout_reminder_count_increment')),
              )
              .onPressed,
          isNull,
        );
        expect(
          tester
              .widget<FilledButton>(
                find.descendant(
                  of: find.byKey(const Key('workout_reminder_save')),
                  matching: find.byType(FilledButton),
                ),
              )
              .onPressed,
          isNull,
        );

        // Inverted overnight window (21:00 -> 09:00) -> still invalid on workout reminders.
        await _setTimeViaPicker(
          tester,
          triggerKey: const Key('workout_reminder_start_time'),
          hour: 21,
          minute: 0,
        );
        expect(
          find.byKey(const Key('workout_reminder_window_error')),
          findsOneWidget,
        );
        expect(find.text('3 reminders per day'), findsOneWidget);
        expect(reminderRepo.saveSettingsCalls, 0);

        // Narrow valid same-day window (10:00 -> 11:00) auto-adjusts count from 3 to 1.
        await _setTimeViaPicker(
          tester,
          triggerKey: const Key('workout_reminder_start_time'),
          hour: 10,
          minute: 0,
        );
        await _setTimeViaPicker(
          tester,
          triggerKey: const Key('workout_reminder_end_time'),
          hour: 11,
          minute: 0,
        );
        expect(
          find.byKey(const Key('workout_reminder_window_error')),
          findsNothing,
        );
        expect(find.text('1 reminder per day'), findsOneWidget);
        expect(
          find.byKey(const Key('workout_reminder_count_adjusted_note')),
          findsOneWidget,
        );
        expect(
          find.text(
            "You've reached the maximum of 1 reminder for these hours.",
          ),
          findsOneWidget,
        );
        expect(
          tester
              .widget<IconButton>(
                find.byKey(const Key('workout_reminder_count_decrement')),
              )
              .onPressed,
          isNull,
        );
        expect(
          tester
              .widget<IconButton>(
                find.byKey(const Key('workout_reminder_count_increment')),
              )
              .onPressed,
          isNull,
        );

        // Extending to 06:00 -> 22:30 (990 min) allows stepping all the way to 12.
        await _setTimeViaPicker(
          tester,
          triggerKey: const Key('workout_reminder_start_time'),
          hour: 6,
          minute: 0,
        );
        await _setTimeViaPicker(
          tester,
          triggerKey: const Key('workout_reminder_end_time'),
          hour: 22,
          minute: 30,
        );
        expect(
          find.byKey(const Key('workout_reminder_count_adjusted_note')),
          findsNothing,
        );
        expect(
          find.text('You can set up to 12 reminders during these hours.'),
          findsOneWidget,
        );

        await tester.ensureVisible(
          find.byKey(const Key('workout_reminder_count_increment')),
        );
        for (var i = 0; i < 11; i++) {
          await tester.tap(
            find.byKey(const Key('workout_reminder_count_increment')),
          );
        }
        await tester.pumpAndSettle();
        expect(find.text('12 reminders per day'), findsOneWidget);
        expect(
          find.text(
            "You've reached the maximum of 12 reminders for these hours.",
          ),
          findsOneWidget,
        );
        expect(
          tester
              .widget<IconButton>(
                find.byKey(const Key('workout_reminder_count_increment')),
              )
              .onPressed,
          isNull,
        );

        // Step down to 2 reminders in 10:00..18:00 window and save.
        for (var i = 0; i < 10; i++) {
          await tester.tap(
            find.byKey(const Key('workout_reminder_count_decrement')),
          );
        }
        await tester.pumpAndSettle();
        await _setTimeViaPicker(
          tester,
          triggerKey: const Key('workout_reminder_start_time'),
          hour: 10,
          minute: 0,
        );
        await _setTimeViaPicker(
          tester,
          triggerKey: const Key('workout_reminder_end_time'),
          hour: 18,
          minute: 0,
        );

        await tester.ensureVisible(
          find.byKey(const Key('workout_reminder_save')),
        );
        await tester.tap(find.byKey(const Key('workout_reminder_save')));
        await tester.pumpAndSettle();

        expect(reminderRepo.saveSettingsCalls, 1);
        expect(controller.settings.startMinuteOfDay, 10 * 60);
        expect(controller.settings.endMinuteOfDay, 18 * 60);
        expect(controller.settings.remindersPerDay, 2);
      },
    );

    testWidgets(
      'preserves last confirmed settings on native failure, prevents duplicate in-flight saves, and handles explicit permissions + resume + owner isolation',
      (tester) async {
        final now = DateTime(2026, 12, 28, 9, 0);
        final reminderRepo = FakeWorkoutReminderRepository(
          now: () => now,
          permission: const WorkoutNotificationPermissionSnapshot(
            status: WorkoutReminderPermissionStatus.denied,
            notificationsEnabled: true,
            channelEnabled: true,
            runtimePermissionGranted: false,
            canShowNotification: false,
            hasRequestedPermission: false,
          ),
        )..preservedSettingsByOwner[_ownerA] = WorkoutReminderSettings(
          masterEnabled: true,
          remindersPerDay: 3,
          weekdays: const {1, 3},
        );

        final controller = WorkoutReminderController(
          repository: reminderRepo,
          now: () => now,
        );
        addTearDown(controller.dispose);
        await controller.syncOwner(_ownerA);

        await tester.pumpWidget(_wrapPage(controller: controller));
        await tester.pumpAndSettle();

        // Explicit permission prompt only after button tap.
        expect(reminderRepo.requestPermissionCalls, 0);
        expect(
          find.byKey(const Key('workout_permission_allow_button')),
          findsOneWidget,
        );
        reminderRepo.permissionAfterRequest =
            const WorkoutNotificationPermissionSnapshot(
              status: WorkoutReminderPermissionStatus.permanentlyDenied,
              notificationsEnabled: true,
              channelEnabled: true,
              runtimePermissionGranted: false,
              canShowNotification: false,
              hasRequestedPermission: true,
            );
        await tester.tap(
          find.byKey(const Key('workout_permission_allow_button')),
        );
        await tester.pumpAndSettle();
        expect(reminderRepo.requestPermissionCalls, 1);
        expect(find.text('Notifications blocked in settings'), findsOneWidget);

        await tester.tap(
          find.byKey(const Key('workout_permission_open_settings_button')),
        );
        await tester.pumpAndSettle();
        expect(reminderRepo.openNotificationSettingsCalls, 1);

        // Save error preserves last confirmed count = 3 and guards against overlapping taps.
        final saveGate =
            Completer<WorkoutReminderResult<WorkoutReminderState>>();
        reminderRepo.saveGate = saveGate;

        await tester.ensureVisible(
          find.byKey(const Key('workout_reminder_count_increment')),
        );
        await tester.tap(
          find.byKey(const Key('workout_reminder_count_increment')),
        );
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.byKey(const Key('workout_reminder_save')),
        );
        await tester.tap(find.byKey(const Key('workout_reminder_save')));
        await tester.pump();
        await tester.tap(
          find.byKey(const Key('workout_reminder_save')),
          warnIfMissed: false,
        );
        await tester.pump();

        expect(reminderRepo.saveSettingsCalls, 1);

        reminderRepo.saveGate = null;
        saveGate.complete(
          const WorkoutReminderFailure<WorkoutReminderState>(
            WorkoutReminderFailureKind.storageError,
          ),
        );
        await tester.pumpAndSettle();

        expect(controller.settings.remindersPerDay, 3);
        expect(
          find.byKey(const Key('workout_reminder_error_banner')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('workout_reminder_save_success')),
          findsNothing,
        );

        // Owner switch clears transient error banner and loads new owner's saved state.
        reminderRepo.preservedSettingsByOwner[_ownerB] =
            WorkoutReminderSettings(
              masterEnabled: false,
              startMinuteOfDay: 8 * 60,
              endMinuteOfDay: 17 * 60,
              remindersPerDay: 2,
              weekdays: const {2, 4},
            );
        await controller.syncOwner(_ownerB);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('workout_reminder_error_banner')),
          findsNothing,
        );
        expect(find.text('08:00'), findsOneWidget);
        expect(find.text('17:00'), findsOneWidget);
        expect(find.text('2 reminders per day'), findsOneWidget);
      },
    );

    testWidgets(
      'remains accessible and free of overflow on narrow viewports with dark theme and enlarged text',
      (tester) async {
        tester.view.physicalSize = const Size(320, 568);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final now = DateTime(2026, 12, 30, 10, 0);
        final trackingRepo = _FakeTrackingScheduleRepository(userId: _ownerA);
        final trackingController = TrackingPreferencesController(
          trackingRepo,
          clock: () => now,
        );
        await trackingController.load();

        final reminderRepo = FakeWorkoutReminderRepository(now: () => now);
        final controller = WorkoutReminderController(
          repository: reminderRepo,
          now: () => now,
        )..bindTrackingPreferencesController(trackingController);
        addTearDown(() {
          controller.dispose();
          trackingController.dispose();
          trackingRepo.dispose();
        });
        await controller.syncOwner(_ownerA);

        await tester.pumpWidget(
          _wrapPage(
            controller: controller,
            trackingController: trackingController,
            theme: AppTheme.dark,
            textScale: 2.0,
          ),
        );
        await tester.pumpAndSettle();

        await tester.drag(
          find.byKey(const Key('workout_reminder_settings_scroll')),
          const Offset(0, -600),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('workout_reminder_save')), findsOneWidget);
      },
    );
  });
}
