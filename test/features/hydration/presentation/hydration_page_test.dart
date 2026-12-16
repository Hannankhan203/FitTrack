import 'dart:async';

import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/hydration/domain/hydration_entry.dart';
import 'package:fittrack/features/hydration/domain/hydration_goal.dart';
import 'package:fittrack/features/hydration/domain/hydration_repository.dart';
import 'package:fittrack/features/hydration/domain/hydration_values.dart';
import 'package:fittrack/features/hydration/presentation/hydration_page.dart';
import 'package:fittrack/features/hydration/presentation/hydration_repository_scope.dart';
import 'package:fittrack/features/home/presentation/home_page.dart';
import 'package:fittrack/features/home/domain/home_dashboard_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_hydration_repository.dart';

Widget _app(
  FakeHydrationRepository repository, {
  ThemeMode mode = ThemeMode.light,
}) => MaterialApp(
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
    await tester.tap(find.byKey(const Key('hydration_preset_350')));
    await tester.pump();
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('hydration_amount_input')))
          .controller!
          .text,
      '350',
    );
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
    await tester.enterText(field, '0');
    await scrollTo(tester, find.byKey(const Key('hydration_dialog_save')));
    await tester.tap(find.byKey(const Key('hydration_dialog_save')));
    await tester.pump();
    expect(
      tester.widget<TextField>(field).decoration?.errorText,
      'Enter a whole amount from 1 to 15000 ml.',
    );
    await tester.enterText(field, '15001');
    await scrollTo(tester, find.byKey(const Key('hydration_dialog_save')));
    await tester.tap(find.byKey(const Key('hydration_dialog_save')));
    await tester.pump();
    expect(
      tester.widget<TextField>(field).decoration?.errorText,
      'Enter a whole amount from 1 to 15000 ml.',
    );
    await tester.enterText(field, '2600');
    await scrollTo(tester, find.byKey(const Key('hydration_dialog_save')));
    repository.writeGoalFailure = HydrationFailureKind.unavailable;
    await tester.tap(find.byKey(const Key('hydration_dialog_save')));
    await tester.pumpAndSettle();
    expect(repository.goal, isNull);
    expect(find.byKey(const Key('hydration_goal_error')), findsOneWidget);
    // Failed saves preserve the editor value and do not mutate the stored goal.
    expect(repository.goalCreateCalls, 1);
    // Retry from the goal form; the previous failed value is retained.
    repository.writeGoalFailure = null;
    await tester.tap(find.byKey(const Key('hydration_manage_goal')));
    await tester.pumpAndSettle();
    await scrollTo(tester, find.byKey(const Key('hydration_dialog_amount')));
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('hydration_dialog_amount')))
          .controller!
          .text,
      '2600',
    );
    await tester.enterText(
      find.byKey(const Key('hydration_dialog_amount')),
      '15000',
    );
    await scrollTo(tester, find.byKey(const Key('hydration_dialog_save')));
    await tester.tap(find.byKey(const Key('hydration_dialog_save')));
    await tester.pumpAndSettle();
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
    expect(find.byKey(const Key('hydration_goal_error')), findsOneWidget);
    repository.writeGoalFailure = null;
    await tester.tap(find.byKey(const Key('hydration_manage_goal')));
    await tester.pumpAndSettle();
    await scrollTo(tester, find.byKey(const Key('hydration_dialog_amount')));
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('hydration_dialog_amount')))
          .controller!
          .text,
      '2200',
    );
    await scrollTo(tester, find.byKey(const Key('hydration_dialog_save')));
    await tester.tap(find.byKey(const Key('hydration_dialog_save')));
    await tester.pumpAndSettle();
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
    gate.complete();
    await tester.pumpAndSettle();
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
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('home_open_hydration')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('home_open_hydration')));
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
    );
    await tester.pumpAndSettle();
    expect(find.text('No water logged'), findsWidgets);
    await tester.ensureVisible(find.byKey(const Key('home_open_hydration')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('home_open_hydration')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('hydration_preset_250')));
    await tester.tap(find.byKey(const Key('hydration_preset_250')));
    await tester.ensureVisible(find.byKey(const Key('hydration_add_entry')));
    await tester.tap(find.byKey(const Key('hydration_add_entry')));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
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
}

HomeDashboardRepository _homeDashboard(FakeHydrationRepository repository) =>
    HomeDashboardRepository(
      currentUserId: () => hydrationUiOwner,
      hydrationEntries: repository.entryRepository,
      hydrationGoals: repository.goalRepository,
    );
