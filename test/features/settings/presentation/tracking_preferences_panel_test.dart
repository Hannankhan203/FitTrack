import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/features/auth/presentation/auth_repository_scope.dart';
import 'package:fittrack/features/progress/domain/tracking_schedule.dart';
import 'package:fittrack/features/settings/domain/tracking_schedule_preference.dart';
import 'package:fittrack/features/settings/presentation/settings_page.dart';
import 'package:fittrack/features/settings/presentation/tracking_preferences_controller.dart';
import 'package:fittrack/features/settings/presentation/tracking_preferences_controller_scope.dart';
import 'package:fittrack/features/settings/presentation/tracking_preferences_panel.dart';

import '../../../fakes/fake_auth_repository.dart';

void main() {
  const userA = '123e4567-e89b-42d3-a456-426614174001';
  const userB = '123e4567-e89b-42d3-a456-426614174002';

  group('TrackingPreferencesPanel', () {
    testWidgets(
      'displays effective date before saving for non-Monday and Monday clocks',
      (tester) async {
        // Wednesday -> takes effect next Monday (2026-12-28).
        final wedRepo = _FakeTrackingScheduleRepository(userId: userA);
        final wedController = TrackingPreferencesController(
          wedRepo,
          clock: () => DateTime(2026, 12, 23),
        );
        addTearDown(() {
          wedController.dispose();
          wedRepo.dispose();
        });
        await wedController.load();

        await tester.pumpWidget(_wrapPanel(wedController));
        await tester.pumpAndSettle();

        expect(
          find.text(
            'Saves apply next Monday (2026-12-28). This week stays unchanged.',
          ),
          findsOneWidget,
        );

        // Monday -> takes effect today (2026-12-28).
        final monRepo = _FakeTrackingScheduleRepository(userId: userA);
        final monController = TrackingPreferencesController(
          monRepo,
          clock: () => DateTime(2026, 12, 28),
        );
        addTearDown(() {
          monController.dispose();
          monRepo.dispose();
        });
        await monController.load();

        await tester.pumpWidget(_wrapPanel(monController));
        await tester.pumpAndSettle();

        expect(find.text('Saves apply today (2026-12-28).'), findsOneWidget);
      },
    );

    testWidgets(
      'renders only the Training card with Training-specific copy and omits removed categories',
      (tester) async {
        final repo = _FakeTrackingScheduleRepository(userId: userA);
        final controller = TrackingPreferencesController(
          repo,
          clock: () => DateTime(2026, 12, 23),
        );
        addTearDown(() {
          controller.dispose();
          repo.dispose();
        });
        await controller.load();

        await tester.pumpWidget(_wrapPanel(controller));
        await tester.pumpAndSettle();

        expect(
          find.text(
            'Set your weekly strength and cardio schedule, or leave it unset.',
          ),
          findsOneWidget,
        );
        expect(find.byKey(const Key('tracking_training_card')), findsOneWidget);
        expect(
          find.byKey(const Key('tracking_training_mode_unconfigured')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('tracking_training_mode_flexible')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('tracking_training_mode_fixed')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('tracking_training_save')), findsOneWidget);
        expect(
          find.byKey(const Key('tracking_training_clear')),
          findsOneWidget,
        );

        for (final removed in ['nutrition', 'steps', 'hydration', 'weight']) {
          expect(
            find.byKey(Key('tracking_${removed}_card')),
            findsNothing,
            reason: '$removed card must not be rendered',
          );
          expect(find.byKey(Key('tracking_${removed}_save')), findsNothing);
          expect(find.byKey(Key('tracking_${removed}_clear')), findsNothing);
        }
        expect(find.text('Nutrition'), findsNothing);
        expect(find.text('Steps'), findsNothing);
        expect(find.text('Hydration'), findsNothing);
        expect(find.text('Weight'), findsNothing);
      },
    );

    testWidgets(
      'supports Training selection, empty weekday validation, saving, locked-date notice, and clearing',
      (tester) async {
        final repo = _FakeTrackingScheduleRepository(userId: userA);
        final controller = TrackingPreferencesController(
          repo,
          clock: () => DateTime(2026, 12, 23), // Wednesday -> 2026-12-28
        );
        addTearDown(() {
          controller.dispose();
          repo.dispose();
        });
        await controller.load();

        await tester.pumpWidget(_wrapPanel(controller));
        await tester.pumpAndSettle();

        // Training: switch to Specific days with 0 selected -> blocked.
        await tester.ensureVisible(
          find.byKey(const Key('tracking_training_mode_fixed')),
        );
        await tester.tap(find.byKey(const Key('tracking_training_mode_fixed')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('tracking_training_validation')),
          findsOneWidget,
        );
        expect(
          tester
              .widget<FilledButton>(
                find.byKey(const Key('tracking_training_save')),
              )
              .onPressed,
          isNull,
        );

        // Select Mon, Wed, Fri and save.
        await tester.tap(find.byKey(const Key('tracking_training_weekday_1')));
        await tester.tap(find.byKey(const Key('tracking_training_weekday_3')));
        await tester.tap(find.byKey(const Key('tracking_training_weekday_5')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('tracking_training_validation')),
          findsNothing,
        );
        await tester.tap(find.byKey(const Key('tracking_training_save')));
        await tester.pumpAndSettle();

        expect(repo.savedEntries, hasLength(1));
        expect(
          find.byKey(const Key('tracking_training_success')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('tracking_training_pending_summary')),
          findsOneWidget,
        );
        expect(
          controller.latestSavedScheduleFor(TrackingScheduleCategory.training),
          FixedWeekdaysTrackingSchedule(
            weekdays: const {1, 3, 5},
            effectiveFrom: DateTime.utc(2026, 12, 28),
          ),
        );

        // Clear Training -> preserves locked 2026-12-28 entry and inserts
        // an unconfigured entry on the next open Monday (2027-01-04).
        expect(
          find.byKey(const Key('tracking_training_locked_date_notice')),
          findsOneWidget,
        );
        await tester.ensureVisible(
          find.byKey(const Key('tracking_training_clear')),
        );
        await tester.tap(find.byKey(const Key('tracking_training_clear')));
        await tester.pumpAndSettle();

        expect(repo.savedEntries, hasLength(2));
        expect(
          controller.history.resolveForDate(
            TrackingScheduleCategory.training,
            DateTime.utc(2026, 12, 28),
          ),
          FixedWeekdaysTrackingSchedule(
            weekdays: const {1, 3, 5},
            effectiveFrom: DateTime.utc(2026, 12, 28),
          ),
        );
        expect(
          controller.latestSavedScheduleFor(TrackingScheduleCategory.training),
          UnconfiguredTrackingSchedule.fromDate(DateTime.utc(2027, 1, 4)),
        );

        // Days per week remains configurable and advances to the next open Monday (2027-01-11).
        await tester.ensureVisible(
          find.byKey(const Key('tracking_training_mode_flexible')),
        );
        await tester.tap(
          find.byKey(const Key('tracking_training_mode_flexible')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('tracking_training_days_4')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('tracking_training_save')));
        await tester.pumpAndSettle();

        expect(repo.savedEntries, hasLength(3));
        expect(
          controller.latestSavedScheduleFor(TrackingScheduleCategory.training),
          FlexibleWeeklyTrackingSchedule(
            daysPerWeek: 4,
            effectiveFrom: DateTime.utc(2027, 1, 11),
          ),
        );
      },
    );

    testWidgets(
      'shows loading, load error, retry, save error, and success states',
      (tester) async {
        final pendingLoad = Completer<void>();
        final repo = _FakeTrackingScheduleRepository(userId: userA)
          ..pendingLoad = pendingLoad.future
          ..nextLoadFailure = TrackingScheduleFailureKind.unavailable;
        final controller = TrackingPreferencesController(
          repo,
          clock: () => DateTime(2026, 12, 23),
        );
        addTearDown(() {
          controller.dispose();
          repo.dispose();
        });

        final loadFuture = controller.load();
        await tester.pumpWidget(_wrapPanel(controller));
        await tester.pump();
        expect(
          find.byKey(const Key('tracking_preferences_loading')),
          findsOneWidget,
        );

        pendingLoad.complete();
        await loadFuture;
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('tracking_preferences_load_error')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('tracking_preferences_retry')),
          findsOneWidget,
        );

        // Retry succeeds and shows only the Training card.
        await tester.tap(find.byKey(const Key('tracking_preferences_retry')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('tracking_training_card')), findsOneWidget);
        expect(find.byKey(const Key('tracking_steps_card')), findsNothing);

        // Save failure on Training shows inline error without mutating saved state.
        repo.nextSaveFailure = TrackingScheduleFailureKind.unavailable;
        await tester.ensureVisible(
          find.byKey(const Key('tracking_training_mode_flexible')),
        );
        await tester.tap(
          find.byKey(const Key('tracking_training_mode_flexible')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('tracking_training_days_4')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('tracking_training_save')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('tracking_training_error')),
          findsOneWidget,
        );
        expect(
          controller.activeScheduleFor(TrackingScheduleCategory.training),
          const UnconfiguredTrackingSchedule(),
        );

        // Saving again succeeds and replaces the error banner with success copy.
        await tester.tap(find.byKey(const Key('tracking_training_save')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('tracking_training_error')), findsNothing);
        expect(
          find.byKey(const Key('tracking_training_success')),
          findsOneWidget,
        );
        expect(
          controller.latestSavedScheduleFor(TrackingScheduleCategory.training),
          FlexibleWeeklyTrackingSchedule(
            daysPerWeek: 4,
            effectiveFrom: DateTime.utc(2026, 12, 28),
          ),
        );
      },
    );

    testWidgets(
      'clears stale Training and dormant history state when authenticated user switches accounts',
      (tester) async {
        final repo = _FakeTrackingScheduleRepository(userId: userA);
        await repo.savePreference(
          category: TrackingScheduleCategory.training,
          schedule: FlexibleWeeklyTrackingSchedule(
            daysPerWeek: 4,
            effectiveFrom: DateTime.utc(2026, 12, 7),
          ),
          effectiveFrom: DateTime.utc(2026, 12, 7),
        );
        repo.seedEntry(
          userId: userA,
          category: TrackingScheduleCategory.hydration,
          schedule: FlexibleWeeklyTrackingSchedule(
            daysPerWeek: 7,
            effectiveFrom: DateTime.utc(2026, 12, 7),
          ),
        );
        final controller = TrackingPreferencesController(
          repo,
          clock: () => DateTime(2026, 12, 23),
        );
        addTearDown(() {
          controller.dispose();
          repo.dispose();
        });
        await controller.load();

        await tester.pumpWidget(_wrapPanel(controller));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('tracking_training_card')), findsOneWidget);
        expect(find.byKey(const Key('tracking_hydration_card')), findsNothing);
        expect(
          controller.activeScheduleFor(TrackingScheduleCategory.training),
          FlexibleWeeklyTrackingSchedule(
            daysPerWeek: 4,
            effectiveFrom: DateTime.utc(2026, 12, 7),
          ),
        );
        expect(
          controller.activeScheduleFor(TrackingScheduleCategory.hydration),
          FlexibleWeeklyTrackingSchedule(
            daysPerWeek: 7,
            effectiveFrom: DateTime.utc(2026, 12, 7),
          ),
        );

        repo.setUser(userB);
        await tester.pumpAndSettle();
        expect(
          controller.activeScheduleFor(TrackingScheduleCategory.training),
          const UnconfiguredTrackingSchedule(),
        );
        expect(
          controller.activeScheduleFor(TrackingScheduleCategory.hydration),
          const UnconfiguredTrackingSchedule(),
        );
      },
    );

    testWidgets('renders cleanly on narrow screen in light and dark themes', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final repo = _FakeTrackingScheduleRepository(userId: userA);
      final controller = TrackingPreferencesController(
        repo,
        clock: () => DateTime(2026, 12, 23),
      );
      addTearDown(() {
        controller.dispose();
        repo.dispose();
      });
      await controller.load();

      for (final theme in [AppTheme.light, AppTheme.dark]) {
        await tester.pumpWidget(_wrapPanel(controller, theme: theme));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('tracking_preferences_panel')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('tracking_training_card')), findsOneWidget);
        for (final removed in ['nutrition', 'steps', 'hydration', 'weight']) {
          expect(find.byKey(Key('tracking_${removed}_card')), findsNothing);
        }
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets(
      'SettingsPage integrates TrackingPreferencesPanel only when signed in and preserves exact 3 dividers',
      (tester) async {
        final auth = FakeAuthRepository(
          initialStatus: AuthSessionStatus.authenticated,
          initialUserId: userA,
        );
        final session = AuthSessionController(auth);
        await session.start();
        final repo = _FakeTrackingScheduleRepository(userId: userA);
        final controller = TrackingPreferencesController(
          repo,
          clock: () => DateTime(2026, 12, 23),
        );
        addTearDown(() {
          controller.dispose();
          repo.dispose();
          session.dispose();
          auth.changes.close();
        });
        await controller.load();

        await tester.pumpWidget(
          AuthRepositoryScope(
            repository: auth,
            sessionController: session,
            child: TrackingPreferencesControllerScope(
              controller: controller,
              child: FitTrackMotionScope(
                config: const FitTrackMotionConfig(reducedMotion: true),
                child: MaterialApp(
                  theme: AppTheme.light,
                  home: SettingsPage(onEditProfile: () {}),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('tracking_preferences_panel')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('settings_privacy_information')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('settings_change_password')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('settings_edit_profile')), findsOneWidget);
        expect(
          find.byKey(const Key('settings_fitness_targets')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('settings_nutrition_goals')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('settings_weight_management')),
          findsOneWidget,
        );
        final dividers = tester
            .widgetList<Divider>(
              find.descendant(
                of: find.byType(SettingsPage),
                matching: find.byType(Divider),
              ),
            )
            .toList();
        expect(dividers, hasLength(3));
        for (final divider in dividers) {
          expect(divider.indent, 56);
        }

        // Signed-out hides TrackingPreferencesPanel.
        auth.emitSession(AuthSessionStatus.unauthenticated);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('tracking_preferences_panel')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('settings_signed_out_message')),
          findsOneWidget,
        );
      },
    );
  });

  group('TrackingPreferencesController non-configurable category guards', () {
    const nonConfigurable = <TrackingScheduleCategory>[
      TrackingScheduleCategory.nutrition,
      TrackingScheduleCategory.steps,
      TrackingScheduleCategory.hydration,
      TrackingScheduleCategory.weight,
    ];

    test('rejects draft mutations, saves, and clears for all four removed categories without touching repository', () async {
      final repo = _FakeTrackingScheduleRepository(userId: userA);
      final dormantDate = DateTime.utc(2026, 12, 7);
      for (final category in nonConfigurable) {
        repo.seedEntry(
          userId: userA,
          category: category,
          schedule: FlexibleWeeklyTrackingSchedule(
            daysPerWeek: 5,
            effectiveFrom: dormantDate,
          ),
        );
      }
      final controller = TrackingPreferencesController(
        repo,
        clock: () => DateTime(2026, 12, 23),
      );
      addTearDown(() {
        controller.dispose();
        repo.dispose();
      });
      await controller.load();

      var notifications = 0;
      controller.addListener(() => notifications++);

      for (final category in nonConfigurable) {
        final originalDraft = controller.draftFor(category);
        final originalSchedule = controller.activeScheduleFor(category);

        controller.selectKind(category, TrackingScheduleKind.fixedWeekdays);
        controller.setDaysPerWeek(category, 2);
        controller.toggleWeekday(category, DateTime.monday);

        final saved = await controller.saveCategory(category);
        final cleared = await controller.clearCategory(category);

        expect(
          saved,
          isFalse,
          reason: 'saveCategory for ${category.storageKey}',
        );
        expect(
          cleared,
          isFalse,
          reason: 'clearCategory for ${category.storageKey}',
        );
        expect(controller.draftFor(category).kind, originalDraft.kind);
        expect(
          controller.draftFor(category).daysPerWeek,
          originalDraft.daysPerWeek,
        );
        expect(controller.draftFor(category).weekdays, originalDraft.weekdays);
        expect(controller.hasUnsavedChanges(category), isFalse);
        expect(controller.errorFor(category), isNull);
        expect(controller.successFor(category), isNull);
        expect(controller.activeScheduleFor(category), originalSchedule);
      }

      expect(notifications, 0);
      expect(repo.saveCalls, 0);
      expect(repo.clearCalls, 0);
    });

    test('keeps Training mutations, saves, clears, and account-switch isolation intact', () async {
      final repo = _FakeTrackingScheduleRepository(userId: userA);
      final controller = TrackingPreferencesController(
        repo,
        clock: () => DateTime(2026, 12, 23),
      );
      addTearDown(() {
        controller.dispose();
        repo.dispose();
      });
      await controller.load();

      controller.selectKind(
        TrackingScheduleCategory.training,
        TrackingScheduleKind.fixedWeekdays,
      );
      controller.toggleWeekday(
        TrackingScheduleCategory.training,
        DateTime.monday,
      );
      controller.toggleWeekday(
        TrackingScheduleCategory.training,
        DateTime.wednesday,
      );
      final savedFixed = await controller.saveCategory(
        TrackingScheduleCategory.training,
      );
      expect(savedFixed, isTrue);
      expect(repo.saveCalls, 1);
      expect(
        controller.latestSavedScheduleFor(TrackingScheduleCategory.training),
        FixedWeekdaysTrackingSchedule(
          weekdays: const {DateTime.monday, DateTime.wednesday},
          effectiveFrom: DateTime.utc(2026, 12, 28),
        ),
      );

      final cleared = await controller.clearCategory(
        TrackingScheduleCategory.training,
      );
      expect(cleared, isTrue);
      expect(repo.clearCalls, 1);
      expect(
        controller.latestSavedScheduleFor(TrackingScheduleCategory.training),
        UnconfiguredTrackingSchedule.fromDate(DateTime.utc(2027, 1, 4)),
      );

      controller.setDaysPerWeek(TrackingScheduleCategory.training, 4);
      expect(
        controller.draftFor(TrackingScheduleCategory.training).daysPerWeek,
        4,
      );
      expect(
        controller.hasUnsavedChanges(TrackingScheduleCategory.training),
        isTrue,
      );

      repo.setUser(userB);
      await Future<void>.delayed(Duration.zero);
      expect(
        controller.latestSavedScheduleFor(TrackingScheduleCategory.training),
        const UnconfiguredTrackingSchedule(),
      );
      expect(
        controller.hasUnsavedChanges(TrackingScheduleCategory.training),
        isFalse,
      );
    });

    test(
      'saveTrainingWeekdays updates canonical Monday-effective training schedule and validates inputs cleanly',
      () async {
        final wednesday = DateTime(2026, 12, 23); // Next Mon: 2026-12-28.
        final repo = _FakeTrackingScheduleRepository(userId: userA);
        final controller = TrackingPreferencesController(
          repo,
          clock: () => wednesday,
        );
        addTearDown(() {
          controller.dispose();
          repo.dispose();
        });

        // Refuses uninitialized saves.
        expect(await controller.saveTrainingWeekdays({1, 3}), isFalse);

        // Refuses when load failed.
        repo.nextLoadFailure = TrackingScheduleFailureKind.unavailable;
        await controller.load();
        expect(controller.loadError, isNotNull);
        expect(await controller.saveTrainingWeekdays({1, 3}), isFalse);
        expect(repo.saveCalls, 0);

        await controller.load(force: true);
        expect(controller.loadError, isNull);

        // Rejects invalid ISO weekdays.
        expect(await controller.saveTrainingWeekdays({0, 8}), isFalse);
        expect(repo.saveCalls, 0);

        // Saves fixed weekdays effective next Monday (2026-12-28).
        expect(await controller.saveTrainingWeekdays({1, 3, 5}), isTrue);
        expect(
          controller.pendingEntryFor(TrackingScheduleCategory.training)
              ?.schedule,
          FixedWeekdaysTrackingSchedule(
            weekdays: const {1, 3, 5},
            effectiveFrom: DateTime.utc(2026, 12, 28),
          ),
        );

        // Empty set clears via UnconfiguredTrackingSchedule on next open Monday (2027-01-04).
        expect(await controller.saveTrainingWeekdays(<int>{}), isTrue);
        expect(repo.clearCalls, 1);
        expect(
          controller.pendingEntryFor(TrackingScheduleCategory.training)
              ?.schedule,
          UnconfiguredTrackingSchedule.fromDate(DateTime.utc(2027, 1, 4)),
        );
      },
    );
  });
}

Widget _wrapPanel(
  TrackingPreferencesController controller, {
  ThemeData? theme,
}) => TrackingPreferencesControllerScope(
  controller: controller,
  child: MaterialApp(
    theme: theme ?? AppTheme.light,
    home: const Scaffold(
      body: SingleChildScrollView(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: TrackingPreferencesPanel(),
        ),
      ),
    ),
  ),
);

class _FakeTrackingScheduleRepository
    implements TrackingSchedulePreferencesRepository {
  _FakeTrackingScheduleRepository({required this._userId});

  String? _userId;
  final StreamController<String?> _authChanges =
      StreamController<String?>.broadcast();
  final List<TrackingScheduleEntry> savedEntries = [];
  Future<void>? pendingLoad;
  TrackingScheduleFailureKind? nextLoadFailure;
  TrackingScheduleFailureKind? nextSaveFailure;
  int saveCalls = 0;
  int clearCalls = 0;
  int _idCounter = 1;

  void seedEntry({
    required String userId,
    required TrackingScheduleCategory category,
    required TrackingSchedule schedule,
  }) {
    final now = DateTime.utc(2026, 12, 23, 12);
    final suffix = (_idCounter++).toString().padLeft(12, '0');
    savedEntries.add(
      TrackingScheduleEntry(
        id: '523e4567-e89b-42d3-a456-$suffix',
        userId: userId,
        category: category,
        schedule: schedule,
        createdAt: now,
        updatedAt: now,
      ),
    );
  }

  void setUser(String? userId) {
    _userId = userId;
    _authChanges.add(userId);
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
    if (pendingLoad case final pending?) {
      pendingLoad = null;
      await pending;
    }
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
    final owner = _userId;
    if (owner == null) {
      return const TrackingScheduleFailure(
        TrackingScheduleFailureKind.unauthenticated,
      );
    }
    if (!category.isConfigurable) {
      return const TrackingScheduleFailure(
        TrackingScheduleFailureKind.invalidData,
      );
    }
    if (nextSaveFailure case final failure?) {
      nextSaveFailure = null;
      return TrackingScheduleFailure(failure);
    }
    final now = DateTime.utc(2026, 12, 23, 12);
    final suffix = (_idCounter++).toString().padLeft(12, '0');
    final entry = TrackingScheduleEntry(
      id: '523e4567-e89b-42d3-a456-$suffix',
      userId: owner,
      category: category,
      schedule: schedule,
      createdAt: now,
      updatedAt: now,
    );
    final hasDuplicate = savedEntries.any(
      (existing) =>
          existing.userId == owner &&
          existing.category == category &&
          existing.effectiveFrom == entry.effectiveFrom,
    );
    if (hasDuplicate) {
      return const TrackingScheduleFailure(
        TrackingScheduleFailureKind.conflict,
      );
    }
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
