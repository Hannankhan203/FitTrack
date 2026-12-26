import 'dart:async';

import 'package:fittrack/core/constants/app_spacing.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_colors.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/hydration/domain/hydration_entry.dart';
import 'package:fittrack/features/hydration/domain/hydration_goal.dart';
import 'package:fittrack/features/hydration/domain/hydration_repository.dart';
import 'package:fittrack/features/hydration/domain/hydration_values.dart';
import 'package:fittrack/features/hydration/presentation/hydration_history_page.dart';
import 'package:fittrack/features/hydration/presentation/hydration_page.dart';
import 'package:fittrack/features/hydration/presentation/hydration_repository_scope.dart';
import 'package:fittrack/features/home/presentation/home_page.dart';
import 'package:fittrack/features/home/domain/home_dashboard_repository.dart';
import 'package:fittrack/shared/widgets/app_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_hydration_repository.dart';

Widget _reducedMotionApp(Widget app) => FitTrackMotionScope(
  config: const FitTrackMotionConfig(reducedMotion: true),
  child: app,
);

Widget _themedApp(
  FakeHydrationRepository repository, {
  ThemeMode mode = ThemeMode.light,
  double textScale = 1.0,
}) => _reducedMotionApp(
  MaterialApp(
    theme: AppTheme.light,
    darkTheme: AppTheme.dark,
    themeMode: mode,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(textScale)),
      child: child!,
    ),
    home: HydrationPage(
      entryRepository: repository.entryRepository,
      goalRepository: repository.goalRepository,
    ),
  ),
);

Widget _app(
  FakeHydrationRepository repository, {
  ThemeMode mode = ThemeMode.light,
}) => _reducedMotionApp(
  MaterialApp(
    theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal)),
    darkTheme: ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: Colors.teal,
        brightness: Brightness.dark,
      ),
    ),
    themeMode: mode,
    home: HydrationPage(
      entryRepository: repository.entryRepository,
      goalRepository: repository.goalRepository,
    ),
  ),
);

void main() {
  late FakeHydrationRepository repository;

  setUp(() => repository = FakeHydrationRepository());

  Future<void> scrollTo(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
  }

  testWidgets('shows loading then distinct empty state and unset goal', (
    tester,
  ) async {
    await tester.pumpWidget(_app(repository));
    expect(find.byKey(const Key('hydration_loading')), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('0 ml'), findsOneWidget);
    expect(find.text('0 entries'), findsOneWidget);
    await scrollTo(tester, find.byKey(const Key('hydration_empty')));
    expect(find.byKey(const Key('hydration_empty')), findsOneWidget);
    expect(find.text('Not set'), findsOneWidget);
  });

  testWidgets(
    'loads entries and goal and shows persisted total and local time',
    (tester) async {
      final instant = DateTime.now().subtract(const Duration(hours: 2));
      final today = DateTime.now();
      repository.records.add(
        HydrationEntry(
          id: '123e4567-e89b-42d3-a456-426614174011',
          userId: hydrationUiOwner,
          amountMl: 350,
          consumedDate: today,
          consumedAt: instant,
          createdAt: instant.toUtc(),
          updatedAt: instant.toUtc(),
        ),
      );
      repository.goal = HydrationGoal(
        userId: hydrationUiOwner,
        targetMl: 2200,
        createdAt: hydrationUiNow,
        updatedAt: hydrationUiNow,
      );
      await tester.pumpWidget(_app(repository));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('hydration_total')), findsOneWidget);
      expect(find.text('350 ml'), findsNWidgets(3));
      expect(find.text('1 entry'), findsOneWidget);
      expect(find.text('350 of 2200 ml goal'), findsOneWidget);
      expect(find.textContaining('Recorded at '), findsOneWidget);
    },
  );

  testWidgets('preset selection and custom amount create a persisted entry', (
    tester,
  ) async {
    await tester.pumpWidget(_app(repository));
    await tester.pumpAndSettle();
    await scrollTo(tester, find.byKey(const Key('hydration_preset_350')));
    await tester.tap(find.byKey(const Key('hydration_preset_350')));
    await tester.pump();
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('hydration_amount_input')))
          .controller!
          .text,
      '350',
    );
    await scrollTo(tester, find.byKey(const Key('hydration_preset_750')));
    await tester.tap(find.byKey(const Key('hydration_preset_750')));
    await scrollTo(tester, find.byKey(const Key('hydration_add_entry')));
    await tester.tap(find.byKey(const Key('hydration_add_entry')));
    await tester.pumpAndSettle();
    expect(repository.records.single.amountMl, 750);
    expect(find.text('750 ml'), findsNWidgets(3));
    expect(find.text('Water intake logged.'), findsOneWidget);
  });

  testWidgets(
    'custom value validation rejects empty, fractional, zero and excessive values',
    (tester) async {
      await tester.pumpWidget(_app(repository));
      await tester.pumpAndSettle();
      await scrollTo(tester, find.byKey(const Key('hydration_preset_350')));
      for (final amount in [150, 250, 350, 500, 750]) {
        expect(find.byKey(Key('hydration_preset_$amount')), findsOneWidget);
      }
      final field = find.byKey(const Key('hydration_amount_input'));
      await scrollTo(tester, field);
      for (final value in ['', '1.5', '0', '5001']) {
        await tester.enterText(field, value);
        await scrollTo(tester, find.byKey(const Key('hydration_add_entry')));
        await tester.tap(find.byKey(const Key('hydration_add_entry')));
        await tester.pump();
        expect(
          find.text('Enter a whole amount from 1 to 5,000 ml.'),
          findsOneWidget,
        );
        expect(repository.records, isEmpty);
      }
      await tester.enterText(field, '-2');
      await scrollTo(tester, find.byKey(const Key('hydration_add_entry')));
      await tester.tap(find.byKey(const Key('hydration_add_entry')));
      await tester.pump();
      expect(repository.records, isEmpty);
    },
  );

  testWidgets(
    'failed create preserves input, shows safe retry, and prevents duplicate requests',
    (tester) async {
      repository.writeEntryFailure = HydrationFailureKind.unavailable;
      await tester.pumpWidget(_app(repository));
      await tester.pumpAndSettle();
      await scrollTo(tester, find.byKey(const Key('hydration_amount_input')));
      await tester.enterText(
        find.byKey(const Key('hydration_amount_input')),
        '425',
      );
      await scrollTo(tester, find.byKey(const Key('hydration_add_entry')));
      await tester.tap(find.byKey(const Key('hydration_add_entry')));
      await tester.pumpAndSettle();
      expect(repository.createCalls, 1);
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('hydration_amount_input')))
            .controller!
            .text,
        '425',
      );
      expect(
        find.text('Hydration is temporarily unavailable. Please retry.'),
        findsOneWidget,
      );
      repository.writeEntryFailure = null;
      await tester.tap(find.byKey(const Key('hydration_add_entry')));
      await tester.pumpAndSettle();
      expect(repository.records.single.amountMl, 425);
    },
  );

  testWidgets('duplicate entry submissions are ignored while saving', (
    tester,
  ) async {
    final gate = Completer<void>();
    repository.entryCreateGate = gate;
    await tester.pumpWidget(_app(repository));
    await tester.pumpAndSettle();
    await scrollTo(tester, find.byKey(const Key('hydration_amount_input')));
    await tester.enterText(
      find.byKey(const Key('hydration_amount_input')),
      '300',
    );
    await scrollTo(tester, find.byKey(const Key('hydration_add_entry')));
    await tester.tap(find.byKey(const Key('hydration_add_entry')));
    await tester.pump();
    expect(repository.createCalls, 1);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('hydration_add_entry')))
          .onPressed,
      isNull,
    );
    gate.complete();
    await tester.pumpAndSettle();
    expect(repository.createCalls, 1);
  });

  testWidgets(
    'date arrows select previous day and never advance beyond today',
    (tester) async {
      await tester.pumpWidget(_app(repository));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('hydration_previous_day')));
      await tester.pumpAndSettle();
      expect(repository.lastEntryDraft, isNull);
      expect(
        tester
            .widget<IconButton>(find.byKey(const Key('hydration_next_day')))
            .onPressed,
        isNotNull,
      );
      await tester.tap(find.byKey(const Key('hydration_next_day')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<IconButton>(find.byKey(const Key('hydration_next_day')))
            .onPressed,
        isNull,
      );
    },
  );

  testWidgets(
    'entry update preserves ID, date and consumption time; conflict is shown',
    (tester) async {
      final now = DateTime.now();
      final entry = HydrationEntry(
        id: '123e4567-e89b-42d3-a456-426614174011',
        userId: hydrationUiOwner,
        amountMl: 250,
        consumedDate: now,
        consumedAt: now,
        createdAt: now,
        updatedAt: now,
      );
      repository.records.add(entry);
      await tester.pumpWidget(_app(repository));
      await tester.pumpAndSettle();
      await scrollTo(tester, find.byTooltip('Manage 250 ml entry'));
      await tester.tap(find.byTooltip('Manage 250 ml entry'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit amount'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('hydration_dialog_amount')),
        '400',
      );
      await tester.tap(find.byKey(const Key('hydration_dialog_save')));
      await tester.pumpAndSettle();
      expect(repository.records.single.id, entry.id);
      expect(repository.records.single.consumedDate, entry.consumedDate);
      expect(repository.records.single.consumedAt, entry.consumedAt);
      expect(repository.records.single.amountMl, 400);
      expect(repository.lastEntryDraft!.consumedDate, entry.consumedDate);
      expect(repository.lastEntryDraft!.consumedAt, entry.consumedAt);
    },
  );

  testWidgets('delete asks confirmation and refreshes list after success', (
    tester,
  ) async {
    final now = DateTime.now();
    repository.records.add(
      HydrationEntry(
        id: '123e4567-e89b-42d3-a456-426614174011',
        userId: hydrationUiOwner,
        amountMl: 250,
        consumedDate: now,
        consumedAt: now,
        createdAt: now,
        updatedAt: now,
      ),
    );
    await tester.pumpWidget(_app(repository));
    await tester.pumpAndSettle();
    await scrollTo(tester, find.byTooltip('Manage 250 ml entry'));
    await tester.tap(find.byTooltip('Manage 250 ml entry'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete').last);
    await tester.pumpAndSettle();
    expect(find.text('Delete water entry?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(repository.deleteCalls, 0);
    await tester.tap(find.byTooltip('Manage 250 ml entry'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete').last);
    await tester.pumpAndSettle();
    expect(repository.records, isEmpty);
    expect(find.byKey(const Key('hydration_empty')), findsOneWidget);
  });

  testWidgets(
    'stale entry update reports conflict and retains the edit amount',
    (tester) async {
      final now = DateTime.now();
      repository.records.add(
        HydrationEntry(
          id: '123e4567-e89b-42d3-a456-426614174011',
          userId: hydrationUiOwner,
          amountMl: 250,
          consumedDate: now,
          consumedAt: now,
          createdAt: now,
          updatedAt: now,
        ),
      );
      repository.editEntryFailure = HydrationFailureKind.conflict;
      await tester.pumpWidget(_app(repository));
      await tester.pumpAndSettle();
      await scrollTo(tester, find.byTooltip('Manage 250 ml entry'));
      await tester.tap(find.byTooltip('Manage 250 ml entry'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit amount'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('hydration_dialog_amount')),
        '450',
      );
      await scrollTo(tester, find.byKey(const Key('hydration_dialog_save')));
      await tester.tap(find.byKey(const Key('hydration_dialog_save')));
      await tester.pumpAndSettle();
      expect(repository.records.single.amountMl, 250);
      expect(
        repository.records.single.id,
        '123e4567-e89b-42d3-a456-426614174011',
      );
      expect(repository.updateCalls, 1);
      expect(
        find.text('This item changed elsewhere. Refresh and try again.'),
        findsOneWidget,
      );
      await scrollTo(tester, find.byTooltip('Manage 250 ml entry'));
      await tester.tap(find.byTooltip('Manage 250 ml entry'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit amount'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('hydration_dialog_amount')))
            .controller!
            .text,
        '450',
      );
    },
  );

  testWidgets('delete failure is recoverable and entry stays visible', (
    tester,
  ) async {
    final now = DateTime.now();
    repository.records.add(
      HydrationEntry(
        id: '123e4567-e89b-42d3-a456-426614174011',
        userId: hydrationUiOwner,
        amountMl: 250,
        consumedDate: now,
        consumedAt: now,
        createdAt: now,
        updatedAt: now,
      ),
    );
    repository.deleteEntryFailure = HydrationFailureKind.unavailable;
    await tester.pumpWidget(_app(repository));
    await tester.pumpAndSettle();
    await scrollTo(tester, find.byTooltip('Manage 250 ml entry'));
    await tester.tap(find.byTooltip('Manage 250 ml entry'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete').last);
    await tester.pumpAndSettle();
    expect(repository.records, hasLength(1));
    expect(
      find.text('Hydration is temporarily unavailable. Please retry.'),
      findsOneWidget,
    );
  });

  testWidgets('goal create, update, boundaries and failed retry', (
    tester,
  ) async {
    await tester.pumpWidget(_app(repository));
    await tester.pumpAndSettle();
    await scrollTo(tester, find.byKey(const Key('hydration_manage_goal')));
    await tester.tap(find.byKey(const Key('hydration_manage_goal')));
    await tester.pumpAndSettle();
    final field = find.byKey(const Key('hydration_dialog_amount'));
    expect(
      tester.widget<TextField>(field).decoration?.helperText,
      'Enter a whole number from 1 to 15,000 ml.',
    );
    await tester.enterText(field, '0');
    await scrollTo(tester, find.byKey(const Key('hydration_dialog_save')));
    await tester.tap(find.byKey(const Key('hydration_dialog_save')));
    await tester.pump();
    expect(
      tester.widget<TextField>(field).decoration?.errorText,
      'Enter a whole amount from 1 to 15,000 ml.',
    );
    await tester.enterText(field, '15001');
    await scrollTo(tester, find.byKey(const Key('hydration_dialog_save')));
    await tester.tap(find.byKey(const Key('hydration_dialog_save')));
    await tester.pump();
    expect(
      tester.widget<TextField>(field).decoration?.errorText,
      'Enter a whole amount from 1 to 15,000 ml.',
    );
    await tester.enterText(field, '2600');
    await scrollTo(tester, find.byKey(const Key('hydration_dialog_save')));
    repository.writeGoalFailure = HydrationFailureKind.unavailable;
    await tester.tap(find.byKey(const Key('hydration_dialog_save')));
    await tester.pumpAndSettle();
    expect(repository.goal, isNull);
    expect(find.byKey(const Key('hydration_dialog_amount')), findsOneWidget);
    expect(find.byKey(const Key('hydration_goal_error')), findsOneWidget);
    expect(
      find.text('Hydration is temporarily unavailable. Please retry.'),
      findsOneWidget,
    );
    expect(tester.widget<TextField>(field).controller!.text, '2600');
    // Failed saves preserve the editor value and do not mutate the stored goal.
    expect(repository.goalCreateCalls, 1);
    // Retry directly from the still-open goal dialog.
    repository.writeGoalFailure = null;
    await tester.enterText(field, '15000');
    await scrollTo(tester, find.byKey(const Key('hydration_dialog_save')));
    await tester.tap(find.byKey(const Key('hydration_dialog_save')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('hydration_dialog_amount')), findsNothing);
    expect(repository.goal?.targetMl, 15000);
    expect(find.text('15000 ml'), findsOneWidget);
    await tester.tap(find.byKey(const Key('hydration_manage_goal')));
    await tester.pumpAndSettle();
    await scrollTo(tester, find.byKey(const Key('hydration_dialog_amount')));
    await tester.enterText(
      find.byKey(const Key('hydration_dialog_amount')),
      '2200',
    );
    await scrollTo(tester, find.byKey(const Key('hydration_dialog_save')));
    repository.writeGoalFailure = HydrationFailureKind.conflict;
    await tester.tap(find.byKey(const Key('hydration_dialog_save')));
    await tester.pumpAndSettle();
    expect(repository.goal?.targetMl, 15000);
    expect(find.byKey(const Key('hydration_dialog_amount')), findsOneWidget);
    expect(find.byKey(const Key('hydration_goal_error')), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('hydration_dialog_amount')))
          .controller!
          .text,
      '2200',
    );
    repository.writeGoalFailure = null;
    await scrollTo(tester, find.byKey(const Key('hydration_dialog_save')));
    await tester.tap(find.byKey(const Key('hydration_dialog_save')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('hydration_dialog_amount')), findsNothing);
    expect(repository.goal?.targetMl, 2200);
    expect(repository.goalUpdateCalls, 2);
  });

  testWidgets('goal duplicate submissions are blocked while saving', (
    tester,
  ) async {
    final gate = Completer<void>();
    repository.goalSaveGate = gate;
    await tester.pumpWidget(_app(repository));
    await tester.pumpAndSettle();
    await scrollTo(tester, find.byKey(const Key('hydration_manage_goal')));
    await tester.tap(find.byKey(const Key('hydration_manage_goal')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('hydration_dialog_amount')),
      '2000',
    );
    await scrollTo(tester, find.byKey(const Key('hydration_dialog_save')));
    await tester.tap(find.byKey(const Key('hydration_dialog_save')));
    await tester.pump();
    expect(repository.goalCreateCalls, 1);
    expect(find.byKey(const Key('hydration_goal_saving')), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('hydration_dialog_amount')))
          .enabled,
      isFalse,
    );
    await tester.tap(find.byKey(const Key('hydration_dialog_save')));
    await tester.pump();
    expect(repository.goalCreateCalls, 1);
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('hydration_dialog_amount')), findsNothing);
    expect(repository.goal?.targetMl, 2000);
    expect(repository.goalCreateCalls, 1);
  });

  testWidgets(
    'goal read failure stays distinct and does not block entry logging',
    (tester) async {
      repository.readGoalFailure = HydrationFailureKind.unavailable;
      await tester.pumpWidget(_app(repository));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('hydration_goal_load_error')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('hydration_load_error')), findsNothing);
      expect(find.byKey(const Key('hydration_empty')), findsOneWidget);
      expect(find.byKey(const Key('hydration_add_entry')), findsOneWidget);
      repository.readGoalFailure = null;
      await tester.tap(find.byKey(const Key('hydration_refresh')));
      await tester.pumpAndSettle();
      expect(find.text('Not set'), findsOneWidget);
    },
  );

  testWidgets('entry read failure is not rendered as an empty day', (
    tester,
  ) async {
    repository.readEntriesFailure = HydrationFailureKind.unavailable;
    await tester.pumpWidget(_app(repository));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('hydration_load_error')), findsOneWidget);
    expect(find.byKey(const Key('hydration_empty')), findsNothing);
  });

  testWidgets('supports dark appearance and narrow scrolling', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(_app(repository, mode: ThemeMode.dark));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('hydration_scroll')), findsOneWidget);
    expect(tester.takeException(), isNull);
    expect(
      Theme.of(tester.element(find.text('Add water'))).brightness,
      Brightness.dark,
    );
  });

  testWidgets('Home opens hydration in the existing shell', (tester) async {
    await tester.pumpWidget(
      _reducedMotionApp(
        MaterialApp(
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          home: HydrationRepositoryScope(
            entries: repository.entryRepository,
            goals: repository.goalRepository,
            child: Scaffold(
              body: HomePage(dashboardRepository: _homeDashboard(repository)),
            ),
          ),
        ),
      ),
    );
    await _pumpSettleSafe(tester);
    await tester.ensureVisible(find.byKey(const Key('home_overview_water')));
    await _pumpSettleSafe(tester);
    await tester.tap(find.byKey(const Key('home_overview_water')));
    await tester.pumpAndSettle();
    expect(find.text('Hydration'), findsOneWidget);
    expect(find.byKey(const Key('hydration_total')), findsOneWidget);
  });

  testWidgets('history pages persisted days and opens an existing date', (
    tester,
  ) async {
    final today = DateTime.now();
    final yesterday = today.subtract(const Duration(days: 1));
    for (final values in [
      ('123e4567-e89b-42d3-a456-426614174031', today, 250),
      ('123e4567-e89b-42d3-a456-426614174032', yesterday, 400),
      ('123e4567-e89b-42d3-a456-426614174033', yesterday, 300),
    ]) {
      repository.records.add(
        HydrationEntry(
          id: values.$1,
          userId: hydrationUiOwner,
          amountMl: values.$3,
          consumedDate: values.$2,
          consumedAt: hydrationUiNow,
          createdAt: hydrationUiNow,
          updatedAt: hydrationUiNow,
        ),
      );
    }
    await tester.pumpWidget(_app(repository));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('hydration_open_history')));
    await tester.pumpAndSettle();
    expect(find.text('700 ml · 2 entries'), findsOneWidget);
    expect(find.text('250 ml · 1 entry'), findsOneWidget);
    await tester.tap(
      find.byKey(
        Key('hydration_history_day_${formatHydrationDate(yesterday)}'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('700 ml'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Home hydration summary refreshes after a logged entry', (
    tester,
  ) async {
    await tester.pumpWidget(
      _reducedMotionApp(
        MaterialApp(
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          home: HydrationRepositoryScope(
            entries: repository.entryRepository,
            goals: repository.goalRepository,
            child: Scaffold(
              body: HomePage(dashboardRepository: _homeDashboard(repository)),
            ),
          ),
        ),
      ),
    );
    await _pumpSettleSafe(tester);
    expect(find.text('No water logged'), findsWidgets);
    await tester.ensureVisible(find.byKey(const Key('home_overview_water')));
    await _pumpSettleSafe(tester);
    await tester.tap(find.byKey(const Key('home_overview_water')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('hydration_preset_250')));
    await tester.tap(find.byKey(const Key('hydration_preset_250')));
    await tester.ensureVisible(find.byKey(const Key('hydration_add_entry')));
    await tester.tap(find.byKey(const Key('hydration_add_entry')));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await _pumpSettleSafe(tester);
    expect(find.text('250 ml'), findsWidgets);
  });

  testWidgets(
    'history filters dates, loads the next bounded page, and retries',
    (tester) async {
      final today = DateTime.now();
      for (var i = 0; i < 31; i++) {
        final day = today.subtract(Duration(days: i % 10));
        final suffix = (100 + i).toString().padLeft(12, '0');
        repository.records.add(
          HydrationEntry(
            id: '123e4567-e89b-42d3-a456-$suffix',
            userId: hydrationUiOwner,
            amountMl: 100 + i,
            consumedDate: day,
            consumedAt: hydrationUiNow.add(Duration(minutes: i)),
            createdAt: hydrationUiNow,
            updatedAt: hydrationUiNow,
          ),
        );
      }
      await tester.pumpWidget(_app(repository));
      await tester.pumpAndSettle();
      repository.readHistoryFailure = HydrationFailureKind.unavailable;
      await tester.tap(find.byKey(const Key('hydration_open_history')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('hydration_history_error')), findsOneWidget);
      repository.readHistoryFailure = null;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('All'));
      await tester.pumpAndSettle();
      expect(repository.historyCalls, greaterThanOrEqualTo(3));
      expect(repository.records, hasLength(31));
      expect(repository.lastHistoryPageLength, 30);
      expect(find.byKey(const Key('hydration_history_empty')), findsNothing);
      expect(find.byKey(const Key('hydration_history_error')), findsNothing);
      expect(find.byKey(const Key('hydration_history_loading')), findsNothing);
      await tester.drag(
        find.byKey(const Key('hydration_history_list')),
        const Offset(0, -10000),
      );
      await tester.pumpAndSettle();
      expect(find.text('Load more'), findsOneWidget);
      await tester.ensureVisible(
        find.byKey(const Key('hydration_history_load_more')),
      );
      await tester.tap(find.byKey(const Key('hydration_history_load_more')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('hydration_history_load_more')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'summary card uses explicit water blue container contrast, track color, and remaining or exceeded progress',
    (tester) async {
      for (final mode in [ThemeMode.light, ThemeMode.dark]) {
        final theme = mode == ThemeMode.light ? AppTheme.light : AppTheme.dark;
        final scheme = theme.colorScheme;
        final waterContainer = AppColors.dataBlueContainerOf(theme.brightness);
        final waterForeground = AppColors.onDataBlueContainerOf(
          theme.brightness,
        );
        final today = DateTime.now();
        final repo = FakeHydrationRepository()
          ..goal = HydrationGoal(
            userId: hydrationUiOwner,
            targetMl: 2200,
            createdAt: hydrationUiNow,
            updatedAt: hydrationUiNow,
          )
          ..records.add(
            HydrationEntry(
              id: '123e4567-e89b-42d3-a456-426614174041',
              userId: hydrationUiOwner,
              amountMl: 600,
              consumedDate: today,
              consumedAt: hydrationUiNow,
              createdAt: hydrationUiNow,
              updatedAt: hydrationUiNow,
            ),
          );

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(_themedApp(repo, mode: mode));
        await tester.pumpAndSettle();

        final summaryCard = tester.widget<AppCard>(
          find.ancestor(
            of: find.byKey(const Key('hydration_total')),
            matching: find.byType(AppCard),
          ),
        );
        expect(summaryCard.color, waterContainer);
        expect(summaryCard.color, isNot(scheme.primaryContainer));
        expect(
          tester.widget<Text>(find.text('Water consumed')).style?.color,
          waterForeground,
        );
        expect(
          tester
              .widget<Text>(find.byKey(const Key('hydration_total')))
              .style
              ?.color,
          waterForeground,
        );
        expect(
          tester.widget<Text>(find.text('600 of 2200 ml goal')).style?.color,
          waterForeground,
        );
        expect(
          tester
              .widget<Text>(find.byKey(const Key('hydration_goal_not_met')))
              .data,
          'Not met',
        );
        expect(
          tester
              .widget<Text>(find.byKey(const Key('hydration_goal_remaining')))
              .data,
          '1600 ml remaining',
        );
        expect(
          tester
              .widget<Text>(find.byKey(const Key('hydration_goal_remaining')))
              .style
              ?.color,
          waterForeground,
        );
        expect(find.byKey(const Key('hydration_goal_achieved')), findsNothing);
        expect(
          find.byKey(const Key('hydration_goal_over_target')),
          findsNothing,
        );

        final progressBar = tester.widget<LinearProgressIndicator>(
          find.byKey(const Key('hydration_summary_progress')),
        );
        expect(
          progressBar.backgroundColor,
          waterForeground.withValues(alpha: 0.24),
        );
        expect(progressBar.backgroundColor, isNot(waterContainer));
        expect(
          progressBar.semanticsLabel,
          'Water goal progress: 600 of 2200 ml, not met, 1600 ml remaining',
        );

        // Exact goal reached.
        repo.records.add(
          HydrationEntry(
            id: '123e4567-e89b-42d3-a456-426614174042',
            userId: hydrationUiOwner,
            amountMl: 1600,
            consumedDate: today,
            consumedAt: hydrationUiNow,
            createdAt: hydrationUiNow,
            updatedAt: hydrationUiNow,
          ),
        );
        await tester.tap(find.byKey(const Key('hydration_refresh')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('hydration_goal_not_met')), findsNothing);
        expect(find.byKey(const Key('hydration_goal_remaining')), findsNothing);
        expect(
          tester
              .widget<Text>(find.byKey(const Key('hydration_goal_achieved')))
              .data,
          'Met',
        );
        expect(
          find.byKey(const Key('hydration_goal_over_target')),
          findsNothing,
        );
        expect(
          tester
              .widget<LinearProgressIndicator>(
                find.byKey(const Key('hydration_summary_progress')),
              )
              .semanticsLabel,
          'Water goal progress: 2200 of 2200 ml, met',
        );

        // Goal exceeded.
        repo.records.add(
          HydrationEntry(
            id: '123e4567-e89b-42d3-a456-426614174043',
            userId: hydrationUiOwner,
            amountMl: 350,
            consumedDate: today,
            consumedAt: hydrationUiNow,
            createdAt: hydrationUiNow,
            updatedAt: hydrationUiNow,
          ),
        );
        await tester.tap(find.byKey(const Key('hydration_refresh')));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<Text>(find.byKey(const Key('hydration_goal_achieved')))
              .data,
          'Met',
        );
        expect(
          tester
              .widget<Text>(find.byKey(const Key('hydration_goal_over_target')))
              .data,
          '350 ml over target',
        );
        expect(
          tester
              .widget<LinearProgressIndicator>(
                find.byKey(const Key('hydration_summary_progress')),
              )
              .value,
          1.0,
        );
        expect(
          tester
              .widget<LinearProgressIndicator>(
                find.byKey(const Key('hydration_summary_progress')),
              )
              .semanticsLabel,
          'Water goal progress: 2550 of 2200 ml, met, 350 ml over target',
        );
      }
    },
  );

  testWidgets(
    'displays valid-range guidance, goal retry, and live-region error banners',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        // Goal load failure uses errorContainer banner with retry and liveRegion.
        repository.readGoalFailure = HydrationFailureKind.unavailable;
        await tester.pumpWidget(_themedApp(repository));
        await tester.pumpAndSettle();
        expect(find.text('Recommended range: 1–15,000 ml'), findsOneWidget);
        expect(
          tester
              .widget<TextField>(
                find.byKey(const Key('hydration_amount_input')),
              )
              .decoration
              ?.helperText,
          'Enter a whole number from 1 to 5,000 ml.',
        );
        expect(
          tester
              .getSemantics(find.byKey(const Key('hydration_goal_load_error')))
              .flagsCollection
              .isLiveRegion,
          isTrue,
        );
        repository.readGoalFailure = null;
        await scrollTo(tester, find.byKey(const Key('hydration_goal_retry')));
        await tester.tap(find.byKey(const Key('hydration_goal_retry')));
        await tester.pumpAndSettle();
        expect(find.text('Not set'), findsOneWidget);

        // Entry save failure renders live-region error banner.
        repository.writeEntryFailure = HydrationFailureKind.unavailable;
        await scrollTo(tester, find.byKey(const Key('hydration_amount_input')));
        await tester.enterText(
          find.byKey(const Key('hydration_amount_input')),
          '300',
        );
        await scrollTo(tester, find.byKey(const Key('hydration_add_entry')));
        await tester.tap(find.byKey(const Key('hydration_add_entry')));
        await tester.pumpAndSettle();
        expect(
          tester
              .getSemantics(find.byKey(const Key('hydration_entry_error')))
              .flagsCollection
              .isLiveRegion,
          isTrue,
        );
        repository.writeEntryFailure = null;

        // Goal save failure inside open dialog renders live-region error banner.
        await scrollTo(tester, find.byKey(const Key('hydration_manage_goal')));
        await tester.tap(find.byKey(const Key('hydration_manage_goal')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('hydration_dialog_amount')),
          '2400',
        );
        repository.writeGoalFailure = HydrationFailureKind.unavailable;
        await tester.tap(find.byKey(const Key('hydration_dialog_save')));
        await tester.pumpAndSettle();
        expect(
          tester
              .getSemantics(find.byKey(const Key('hydration_goal_error')))
              .flagsCollection
              .isLiveRegion,
          isTrue,
        );
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        // Entries load failure renders live-region error card.
        repository.readEntriesFailure = HydrationFailureKind.unavailable;
        await tester.tap(find.byKey(const Key('hydration_refresh')));
        await tester.pumpAndSettle();
        final loadSemantics = find.ancestor(
          of: find.byKey(const Key('hydration_load_error')),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Semantics && (widget.properties.liveRegion ?? false),
          ),
        );
        expect(loadSemantics, findsWidgets);
        expect(
          tester.getSemantics(loadSemantics.first).flagsCollection.isLiveRegion,
          isTrue,
        );
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets('all hydration and history targets meet 48x48 minimum size', (
    tester,
  ) async {
    expect(
      AppTheme.light.textButtonTheme.style?.minimumSize?.resolve({}),
      const Size(AppSizes.minimumTapTarget, AppSizes.buttonHeight),
    );
    expect(
      AppTheme.dark.textButtonTheme.style?.minimumSize?.resolve({}),
      const Size(AppSizes.minimumTapTarget, AppSizes.buttonHeight),
    );

    final today = DateTime.now();
    for (var i = 0; i < 35; i++) {
      final day = today.subtract(Duration(days: i));
      final suffix = (200 + i).toString().padLeft(12, '0');
      repository.records.add(
        HydrationEntry(
          id: '123e4567-e89b-42d3-a456-$suffix',
          userId: hydrationUiOwner,
          amountMl: 250,
          consumedDate: day,
          consumedAt: hydrationUiNow,
          createdAt: hydrationUiNow,
          updatedAt: hydrationUiNow,
        ),
      );
    }

    await tester.pumpWidget(_themedApp(repository));
    await tester.pumpAndSettle();

    void expectMinTarget(Finder finder) {
      final size = tester.getSize(finder);
      expect(size.width, greaterThanOrEqualTo(AppSizes.minimumTapTarget));
      expect(size.height, greaterThanOrEqualTo(AppSizes.minimumTapTarget));
    }

    for (final key in const [
      Key('hydration_open_history'),
      Key('hydration_refresh'),
      Key('hydration_previous_day'),
      Key('hydration_select_date'),
      Key('hydration_next_day'),
      Key('hydration_manage_goal'),
      Key('hydration_add_entry'),
    ]) {
      await scrollTo(tester, find.byKey(key));
      expectMinTarget(find.byKey(key));
    }

    await scrollTo(tester, find.byKey(const Key('hydration_manage_goal')));
    await tester.tap(find.byKey(const Key('hydration_manage_goal')));
    await tester.pumpAndSettle();
    expectMinTarget(find.byKey(const Key('hydration_dialog_save')));
    expectMinTarget(
      find.ancestor(of: find.text('Cancel'), matching: find.byType(TextButton)),
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('hydration_open_history')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('hydration_history_grouped_surface')),
      findsOneWidget,
    );
    for (final days in const [7, 30, 90, 0]) {
      expectMinTarget(find.byKey(Key('hydration_history_range_$days')));
    }
    expectMinTarget(
      find.byKey(Key('hydration_history_day_${formatHydrationDate(today)}')),
    );
    await tester.tap(find.byKey(const Key('hydration_history_range_0')));
    await tester.pumpAndSettle();
    await tester.drag(
      find.byKey(const Key('hydration_history_list')),
      const Offset(0, -10000),
    );
    await tester.pumpAndSettle();
    await scrollTo(
      tester,
      find.byKey(const Key('hydration_history_load_more')),
    );
    expectMinTarget(find.byKey(const Key('hydration_history_load_more')));
  });

  testWidgets(
    '320px viewport with 2.0x text scaling renders cleanly in light and dark themes',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final today = DateTime.now();
      for (final mode in [ThemeMode.light, ThemeMode.dark]) {
        final repo = FakeHydrationRepository()
          ..goal = HydrationGoal(
            userId: hydrationUiOwner,
            targetMl: 2000,
            createdAt: hydrationUiNow,
            updatedAt: hydrationUiNow,
          )
          ..records.addAll([
            HydrationEntry(
              id: '123e4567-e89b-42d3-a456-426614174051',
              userId: hydrationUiOwner,
              amountMl: 500,
              consumedDate: today,
              consumedAt: hydrationUiNow,
              createdAt: hydrationUiNow,
              updatedAt: hydrationUiNow,
            ),
            HydrationEntry(
              id: '123e4567-e89b-42d3-a456-426614174052',
              userId: hydrationUiOwner,
              amountMl: 750,
              consumedDate: today.subtract(const Duration(days: 1)),
              consumedAt: hydrationUiNow,
              createdAt: hydrationUiNow,
              updatedAt: hydrationUiNow,
            ),
          ]);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(_themedApp(repo, mode: mode, textScale: 2.0));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await tester.drag(
          find.byKey(const Key('hydration_scroll')),
          const Offset(0, -1000),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await scrollTo(tester, find.byKey(const Key('hydration_manage_goal')));
        await tester.tap(find.byKey(const Key('hydration_manage_goal')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('hydration_open_history')));
        await tester.pumpAndSettle();
        expect(find.byType(HydrationHistoryPage), findsOneWidget);
        expect(
          find.byKey(const Key('hydration_history_grouped_surface')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('hydration_history_range_7')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'unexpected repository throws clear loading and saving states without trapping goal dialog',
    (tester) async {
      // Load throw shows explicit load error card instead of hanging spinner.
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: HydrationPage(
              entryRepository: _ThrowingHydrationEntries(throwOnRead: true),
              goalRepository: _ThrowingHydrationGoals(throwOnRead: true),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('hydration_loading')), findsNothing);
      expect(find.byKey(const Key('hydration_load_error')), findsOneWidget);

      // Write throws recover cleanly for both entries and goal modal dialog.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: HydrationPage(
              entryRepository: _ThrowingHydrationEntries(throwOnWrite: true),
              goalRepository: _ThrowingHydrationGoals(throwOnWrite: true),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await scrollTo(tester, find.byKey(const Key('hydration_preset_250')));
      await tester.tap(find.byKey(const Key('hydration_preset_250')));
      await scrollTo(tester, find.byKey(const Key('hydration_add_entry')));
      await tester.tap(find.byKey(const Key('hydration_add_entry')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('hydration_entry_error')), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('hydration_add_entry')))
            .onPressed,
        isNotNull,
      );

      await scrollTo(tester, find.byKey(const Key('hydration_manage_goal')));
      await tester.tap(find.byKey(const Key('hydration_manage_goal')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('hydration_dialog_amount')),
        '2000',
      );
      await tester.tap(find.byKey(const Key('hydration_dialog_save')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('hydration_goal_error')), findsOneWidget);
      expect(find.byKey(const Key('hydration_goal_saving')), findsNothing);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('hydration_dialog_amount')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'HydrationPage distinguishes missing entries from recorded intake and suppresses goal status when goal is unavailable',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        for (final mode in [ThemeMode.light, ThemeMode.dark]) {
          final repo = FakeHydrationRepository()
            ..goal = HydrationGoal(
              userId: hydrationUiOwner,
              targetMl: 2000,
              createdAt: hydrationUiNow,
              updatedAt: hydrationUiNow,
            );

          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpWidget(_themedApp(repo, mode: mode));
          await tester.pumpAndSettle();

          expect(
            tester
                .widget<Text>(
                  find.byKey(const Key('hydration_goal_no_entries')),
                )
                .data,
            'No water logged',
          );
          expect(find.byKey(const Key('hydration_goal_not_met')), findsNothing);
          expect(
            find.byKey(const Key('hydration_goal_achieved')),
            findsNothing,
          );
          expect(
            find.byKey(const Key('hydration_goal_over_target')),
            findsNothing,
          );
          expect(find.textContaining('remaining'), findsNothing);
          final progressBar = tester.widget<LinearProgressIndicator>(
            find.byKey(const Key('hydration_summary_progress')),
          );
          expect(progressBar.value, 0);
          expect(progressBar.semanticsLabel, isNull);
          expect(progressBar.semanticsValue, isNull);
          final semanticsNode = tester.getSemantics(
            find.bySemanticsLabel(
              'Water goal progress: no water logged of 2000 ml, no water logged',
            ),
          );
          expect(
            semanticsNode.label,
            'Water goal progress: no water logged of 2000 ml, no water logged',
          );
          expect(semanticsNode.value, isEmpty);

          // Goal unavailable suppresses completion status without hiding logging.
          repo.readGoalFailure = HydrationFailureKind.unavailable;
          await tester.tap(find.byKey(const Key('hydration_refresh')));
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('hydration_goal_load_error')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('hydration_summary_progress')),
            findsNothing,
          );
          expect(find.byKey(const Key('hydration_goal_not_met')), findsNothing);
          expect(
            find.byKey(const Key('hydration_goal_achieved')),
            findsNothing,
          );
          expect(
            find.byKey(const Key('hydration_goal_over_target')),
            findsNothing,
          );
        }
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'HydrationHistoryPage uses unified Met, Not met, and neutral over-target wording while omitting unrecorded days',
    (tester) async {
      final today = DateTime.now();
      final dayExact = today.subtract(const Duration(days: 1));
      final dayAbove = today.subtract(const Duration(days: 2));
      repository.goal = HydrationGoal(
        userId: hydrationUiOwner,
        targetMl: 2000,
        createdAt: hydrationUiNow,
        updatedAt: hydrationUiNow,
      );
      repository.records.addAll([
        HydrationEntry(
          id: '123e4567-e89b-42d3-a456-426614174061',
          userId: hydrationUiOwner,
          amountMl: 1200,
          consumedDate: today,
          consumedAt: hydrationUiNow,
          createdAt: hydrationUiNow,
          updatedAt: hydrationUiNow,
        ),
        HydrationEntry(
          id: '123e4567-e89b-42d3-a456-426614174062',
          userId: hydrationUiOwner,
          amountMl: 2000,
          consumedDate: dayExact,
          consumedAt: hydrationUiNow,
          createdAt: hydrationUiNow,
          updatedAt: hydrationUiNow,
        ),
        HydrationEntry(
          id: '123e4567-e89b-42d3-a456-426614174063',
          userId: hydrationUiOwner,
          amountMl: 2350,
          consumedDate: dayAbove,
          consumedAt: hydrationUiNow,
          createdAt: hydrationUiNow,
          updatedAt: hydrationUiNow,
        ),
      ]);

      await tester.pumpWidget(_themedApp(repository));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('hydration_open_history')));
      await tester.pumpAndSettle();

      expect(
        find.text('1200 ml · 1 entry · Not met · 800 ml remaining'),
        findsOneWidget,
      );
      expect(find.text('2000 ml · 1 entry · Met'), findsOneWidget);
      expect(
        find.text('2350 ml · 1 entry · Met · 350 ml over target'),
        findsOneWidget,
      );
      expect(find.textContaining('Goal achieved'), findsNothing);
      final missingDay = today.subtract(const Duration(days: 3));
      expect(
        find.byKey(
          Key('hydration_history_day_${formatHydrationDate(missingDay)}'),
        ),
        findsNothing,
      );
    },
  );
}

HomeDashboardRepository _homeDashboard(FakeHydrationRepository repository) =>
    HomeDashboardRepository(
      currentUserId: () => hydrationUiOwner,
      hydrationEntries: repository.entryRepository,
      hydrationGoals: repository.goalRepository,
    );

Future<void> _pumpSettleSafe(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump();
}

class _ThrowingHydrationEntries implements HydrationEntryRepository {
  _ThrowingHydrationEntries({
    this.throwOnRead = false,
    this.throwOnWrite = false,
  });
  final bool throwOnRead;
  final bool throwOnWrite;

  @override
  Future<HydrationResult<HydrationEntry>> create(
    HydrationEntryDraft draft,
  ) async {
    if (throwOnWrite) throw StateError('unexpected create error');
    return const HydrationFailure(HydrationFailureKind.unavailable);
  }

  @override
  Future<HydrationResult<void>> delete(
    String id, {
    required DateTime expectedUpdatedAt,
  }) async {
    if (throwOnWrite) throw StateError('unexpected delete error');
    return const HydrationFailure(HydrationFailureKind.unavailable);
  }

  @override
  Future<HydrationResult<List<HydrationEntry>>> getForDate(
    DateTime date,
  ) async {
    if (throwOnRead) throw StateError('unexpected read error');
    return const HydrationSuccess(<HydrationEntry>[]);
  }

  @override
  Future<HydrationResult<List<HydrationEntry>>> listHistory({
    DateTime? from,
    DateTime? through,
    DateTime? beforeDate,
    String? beforeId,
    int limit = 30,
  }) async {
    if (throwOnRead) throw StateError('unexpected history error');
    return const HydrationSuccess(<HydrationEntry>[]);
  }

  @override
  Future<HydrationResult<int>> totalForDate(DateTime date) async =>
      const HydrationSuccess(0);

  @override
  Future<HydrationResult<HydrationEntry>> update(
    String id,
    HydrationEntryDraft draft, {
    required DateTime expectedUpdatedAt,
  }) async {
    if (throwOnWrite) throw StateError('unexpected update error');
    return const HydrationFailure(HydrationFailureKind.unavailable);
  }
}

class _ThrowingHydrationGoals implements HydrationGoalRepository {
  _ThrowingHydrationGoals({
    this.throwOnRead = false,
    this.throwOnWrite = false,
  });
  final bool throwOnRead;
  final bool throwOnWrite;

  @override
  Future<HydrationResult<HydrationGoal>> create(
    HydrationGoalDraft draft,
  ) async {
    if (throwOnWrite) throw StateError('unexpected goal create error');
    return const HydrationFailure(HydrationFailureKind.unavailable);
  }

  @override
  Future<HydrationResult<HydrationGoal?>> getCurrent() async {
    if (throwOnRead) throw StateError('unexpected goal read error');
    return const HydrationSuccess(null);
  }

  @override
  Future<HydrationResult<HydrationGoal>> update(
    HydrationGoalDraft draft, {
    required DateTime expectedUpdatedAt,
  }) async {
    if (throwOnWrite) throw StateError('unexpected goal update error');
    return const HydrationFailure(HydrationFailureKind.unavailable);
  }
}
