import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/cardio/domain/cardio_activity.dart';
import 'package:fittrack/features/cardio/domain/cardio_activity_repository.dart';
import 'package:fittrack/features/cardio/presentation/cardio_section_page.dart';

import '../support/fake_cardio_activity_repository.dart';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('shows unavailable and empty states with a create entry point', (
    tester,
  ) async {
    await tester.pumpWidget(MaterialApp(home: CardioSectionPage()));
    expect(find.text('Cardio recording is unavailable'), findsOneWidget);
    expect(find.byKey(const Key('log_cardio_activity')), findsOneWidget);

    final repository = FakeCardioActivityRepository();
    await _open(tester, repository);
    expect(find.text('No cardio activities yet'), findsOneWidget);
  });

  testWidgets('loads and deletes latest activity only after confirmation', (
    tester,
  ) async {
    final activity = _activity();
    final repository = FakeCardioActivityRepository(initial: [activity]);
    await _open(tester, repository);
    expect(find.text('Latest activity'), findsOneWidget);
    expect(find.text('Easy run'), findsOneWidget);
    expect(find.textContaining('5.2 km'), findsOneWidget);
    await tester.tap(find.byKey(const Key('delete_latest_cardio')));
    await tester.pumpAndSettle();
    expect(repository.deleteCalls, 0);
    expect(find.text('Delete cardio activity?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('confirm_delete_cardio_activity')));
    await tester.pumpAndSettle();
    expect(repository.deleteCalls, 1);
    expect(find.text('No cardio activities yet'), findsOneWidget);
  });

  testWidgets('delete failure keeps the item and exposes a sanitized retry', (
    tester,
  ) async {
    final repository = FakeCardioActivityRepository(initial: [_activity()])
      ..deleteFailure = CardioFailureKind.unavailable;
    await _open(tester, repository);
    await tester.tap(find.byKey(const Key('delete_latest_cardio')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm_delete_cardio_activity')));
    await tester.pumpAndSettle();
    expect(find.text('Easy run'), findsOneWidget);
    expect(
      find.text('Cardio activities are temporarily unavailable. Please retry.'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('cardio_delete_error')), findsOneWidget);
    expect(find.byKey(const Key('delete_latest_cardio')), findsOneWidget);
  });

  testWidgets(
    'uses the selected theme and stays scrollable on narrow screens',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          themeMode: ThemeMode.dark,
          home: CardioSectionPage(
            repository: FakeCardioActivityRepository(initial: [_activity()]),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('cardio_section_scroll')), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(
        Theme.of(tester.element(find.text('Cardio activities'))).brightness,
        Brightness.dark,
      );
    },
  );
}

Future<void> _open(
  WidgetTester tester,
  FakeCardioActivityRepository repository,
) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      home: CardioSectionPage(
        key: ValueKey(repository),
        repository: repository,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

CardioActivity _activity() => CardioActivity(
  id: '123e4567-e89b-42d3-a456-426614174100',
  ownerUserId: cardioTestOwner,
  activityType: CardioActivityType.running,
  activityAt: DateTime.utc(2026, 12, 7, 10),
  durationSeconds: 2100,
  distanceKm: 5.2,
  caloriesBurnedKcal: 250,
  title: 'Easy run',
  notes: 'Park route',
  createdAt: DateTime.utc(2026, 12, 7, 10),
  updatedAt: DateTime.utc(2026, 12, 7, 10),
);
