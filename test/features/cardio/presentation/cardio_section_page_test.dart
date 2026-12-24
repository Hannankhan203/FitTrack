import 'dart:async';

import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/cardio/domain/cardio_activity.dart';
import 'package:fittrack/features/cardio/domain/cardio_activity_repository.dart';
import 'package:fittrack/features/cardio/presentation/cardio_section_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_cardio_activity_repository.dart';

void main() {
  testWidgets('shows unavailable and empty history with a create action', (
    tester,
  ) async {
    await tester.pumpWidget(
      _reducedMotionApp(const MaterialApp(home: CardioSectionPage())),
    );
    expect(find.text('Cardio history is unavailable'), findsOneWidget);

    final repository = FakeCardioActivityRepository();
    await _open(tester, repository);
    expect(find.text('No cardio activities yet'), findsOneWidget);
    expect(find.byKey(const Key('log_cardio_activity')), findsOneWidget);
  });

  testWidgets('shows initial loading before the first page resolves', (
    tester,
  ) async {
    final repository = FakeCardioActivityRepository()
      ..listGate = Completer<void>();
    await tester.pumpWidget(
      _reducedMotionApp(
        MaterialApp(home: CardioSectionPage(repository: repository)),
      ),
    );
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    repository.listGate!.complete();
    await tester.pumpAndSettle();
    expect(find.text('No cardio activities yet'), findsOneWidget);
  });

  testWidgets('pages newest first and preserves items on page failure', (
    tester,
  ) async {
    final repository = FakeCardioActivityRepository(
      initial: [for (var i = 0; i < 25; i++) _activity(i)],
    );
    await _open(tester, repository);
    await _historyVisible(tester, 'Run 24');
    await _historyVisible(tester, 'Run 5');
    expect(find.text('Run 24'), findsNothing);
    expect(find.text('Run 5'), findsOneWidget);
    expect(repository.listQueries.single.limit, 21);
    expect(repository.listQueries.single.before, isNull);

    repository
      ..listFailure = CardioFailureKind.unavailable
      ..failListOnCall = 2;
    await _historyVisible(tester, 'Load more');
    await tester.tap(find.byKey(const Key('load_more_cardio')));
    await tester.pumpAndSettle();
    expect(repository.listCalls, 2);
    expect(find.text('Run 5'), findsOneWidget);
    expect(find.text('Run 4'), findsNothing);
    expect(find.textContaining('temporarily unavailable'), findsOneWidget);
    expect(find.byKey(const Key('retry_cardio_load_more')), findsOneWidget);
    expect(repository.listQueries.last.before?.title, 'Run 5');

    repository.listFailure = null;
    await _historyKeyVisible(tester, const Key('retry_cardio_load_more'));
    await tester.tap(find.byKey(const Key('retry_cardio_load_more')));
    await tester.pumpAndSettle();
    await _historyVisible(tester, 'Run 4');
    expect(find.text('Run 4'), findsOneWidget);
    await _historyVisible(tester, 'Run 0');
    expect(find.text('Run 0'), findsOneWidget);
    expect(find.byKey(const Key('load_more_cardio')), findsNothing);
  });

  testWidgets('type filter resets pagination and is sent to the repository', (
    tester,
  ) async {
    final repository = FakeCardioActivityRepository(
      initial: [
        _activity(0, type: CardioActivityType.walking),
        _activity(1, type: CardioActivityType.running),
      ],
    );
    await _open(tester, repository);
    await tester.tap(find.byKey(const Key('cardio_history_type_filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Walking').last);
    await tester.pumpAndSettle();

    expect(find.text('Walking'), findsWidgets);
    expect(find.text('Run 1'), findsNothing);
    expect(find.text('Run 0'), findsOneWidget);
    expect(
      repository.listQueries.last.activityType,
      CardioActivityType.walking,
    );
    expect(repository.listQueries.last.before, isNull);
    expect(find.byKey(const Key('cardio_active_filters')), findsOneWidget);

    await tester.tap(find.byKey(const Key('clear_cardio_filters')));
    await tester.pumpAndSettle();
    expect(repository.listQueries.last.activityType, isNull);
    expect(find.text('Run 1'), findsOneWidget);
    expect(find.byKey(const Key('cardio_active_filters')), findsNothing);
  });

  testWidgets('date filters use inclusive local days converted to UTC bounds', (
    tester,
  ) async {
    final today = DateTime.now();
    final startOfDay = DateTime(today.year, today.month, today.day);
    final todayAtNoon = DateTime(
      today.year,
      today.month,
      today.day,
      12,
    ).toUtc();
    final yesterday = todayAtNoon.subtract(const Duration(days: 1));
    final repository = FakeCardioActivityRepository(
      initial: [
        _activity(0, type: CardioActivityType.walking, at: yesterday),
        _activity(1, type: CardioActivityType.walking, at: todayAtNoon),
        _activity(2, type: CardioActivityType.running, at: todayAtNoon),
      ],
    );
    await _open(tester, repository);
    await tester.tap(find.byKey(const Key('cardio_history_type_filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Walking').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('cardio_start_date_filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('cardio_end_date_filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    expect(repository.listQueries.last.from, startOfDay.toUtc());
    expect(
      repository.listQueries.last.through,
      DateTime(startOfDay.year, startOfDay.month, startOfDay.day + 1).toUtc(),
    );
    expect(
      repository.listQueries.last.activityType,
      CardioActivityType.walking,
    );
    expect(find.text('Run 1'), findsOneWidget);
    expect(find.text('Run 0'), findsNothing);
    expect(find.text('Run 2'), findsNothing);

    await tester.tap(find.byTooltip('Refresh cardio history'));
    await tester.pumpAndSettle();
    expect(repository.listQueries.last.from, startOfDay.toUtc());
    expect(
      repository.listQueries.last.through,
      DateTime(startOfDay.year, startOfDay.month, startOfDay.day + 1).toUtc(),
    );
    expect(
      repository.listQueries.last.activityType,
      CardioActivityType.walking,
    );
  });

  testWidgets('rejects an end date earlier than the selected start date', (
    tester,
  ) async {
    final repository = FakeCardioActivityRepository();
    await _open(tester, repository);
    await tester.tap(find.byKey(const Key('cardio_start_date_filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('cardio_end_date_filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.edit_outlined));
    await tester.pumpAndSettle();
    final yesterday = DateTime.now().subtract(const Duration(days: 1));
    final formatted = MaterialLocalizations.of(
      tester.element(find.text('Cardio history')),
    ).formatCompactDate(yesterday);
    await tester.enterText(find.byType(TextField).last, formatted);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    expect(
      find.text('End date cannot be earlier than the start date.'),
      findsOneWidget,
    );
    expect(repository.listQueries.last.through, isNull);
  });

  testWidgets('details route opens and back returns to history list', (
    tester,
  ) async {
    final repository = FakeCardioActivityRepository(initial: [_activity(0)]);
    await _open(tester, repository);
    await tester.tap(
      find.byKey(Key('cardio_history_item_${repository.activities.single.id}')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Activity details'), findsOneWidget);
    expect(find.text('Run 0'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(find.text('Cardio history'), findsOneWidget);
    expect(find.text('Run 0'), findsOneWidget);
  });

  testWidgets('load-more requests cannot overlap and refresh resets cursor', (
    tester,
  ) async {
    final repository = FakeCardioActivityRepository(
      initial: [for (var i = 0; i < 25; i++) _activity(i)],
    );
    await _open(tester, repository);
    repository.listGate = Completer<void>();
    await _historyVisible(tester, 'Load more');
    await tester.tap(find.byKey(const Key('load_more_cardio')));
    await tester.pump();
    expect(repository.listCalls, 2);
    expect(find.byKey(const Key('load_more_cardio')), findsNothing);
    repository.listGate!.complete();
    await tester.pumpAndSettle();

    repository.listGate = null;
    await tester.tap(find.byTooltip('Refresh cardio history'));
    await tester.pumpAndSettle();
    expect(repository.listQueries.last.before, isNull);
    expect(repository.listCalls, 3);
  });

  testWidgets('supports dark theme and narrow layouts without overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      _reducedMotionApp(
        MaterialApp(
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          themeMode: ThemeMode.dark,
          home: CardioSectionPage(
            repository: FakeCardioActivityRepository(initial: [_activity(0)]),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('cardio_history_scroll')), findsOneWidget);
    expect(tester.takeException(), isNull);
    expect(
      Theme.of(tester.element(find.text('Cardio history'))).brightness,
      Brightness.dark,
    );
  });
}

Widget _reducedMotionApp(Widget app) => FitTrackMotionScope(
  config: const FitTrackMotionConfig(reducedMotion: true),
  child: app,
);

Future<void> _open(
  WidgetTester tester,
  FakeCardioActivityRepository repository,
) async {
  await tester.pumpWidget(
    _reducedMotionApp(
      MaterialApp(
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        home: CardioSectionPage(
          key: ValueKey(repository),
          repository: repository,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _historyVisible(WidgetTester tester, String text) async {
  final target = find.text(text);
  if (target.evaluate().isEmpty) {
    await tester.dragUntilVisible(
      target,
      find.byKey(const Key('cardio_history_scroll')),
      const Offset(0, -320),
    );
  } else {
    await tester.ensureVisible(target);
  }
}

Future<void> _historyKeyVisible(WidgetTester tester, Key key) async {
  final target = find.byKey(key);
  if (target.evaluate().isEmpty) {
    await tester.dragUntilVisible(
      target,
      find.byKey(const Key('cardio_history_scroll')),
      const Offset(0, -320),
    );
  } else {
    await tester.ensureVisible(target);
  }
  await tester.pumpAndSettle();
}

CardioActivity _activity(
  int index, {
  CardioActivityType type = CardioActivityType.running,
  DateTime? at,
}) {
  final timestamp = at ?? DateTime.utc(2026, 1, 1).add(Duration(days: index));
  final suffix = (100 + index).toString();
  return CardioActivity(
    id: '123e4567-e89b-42d3-a456-426614174$suffix',
    ownerUserId: cardioTestOwner,
    activityType: type,
    activityAt: timestamp,
    durationSeconds: 1800 + index,
    distanceKm: index == 0 ? 0 : null,
    caloriesBurnedKcal: index == 0 ? 0 : null,
    title: 'Run $index',
    notes: index == 0 ? 'Test notes' : null,
    createdAt: timestamp,
    updatedAt: timestamp,
  );
}
