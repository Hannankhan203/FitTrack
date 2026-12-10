import 'dart:async';

import 'package:fittrack/features/progress/domain/activity_history.dart';
import 'package:fittrack/features/progress/domain/progress_analytics_range.dart';
import 'package:fittrack/features/progress/presentation/progress_activity_history_section.dart';
import 'package:fittrack/features/progress/data/progress_activity_history_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _owner = '123e4567-e89b-42d3-a456-426614174000';

void main() {
  testWidgets(
    'category filters show only matching entries and open source callback',
    (tester) async {
      final repository = _HistoryRepository(_result());
      ProgressActivity? opened;
      await tester.pumpWidget(
        _app(repository, onOpen: (activity) => opened = activity),
      );
      await tester.pumpAndSettle();
      expect(find.text('Evening walk'), findsOneWidget);
      expect(find.text('Roti / Chapati'), findsOneWidget);
      expect(find.textContaining('30 days'), findsOneWidget);

      final stepsFilter = find.byKey(const Key('activity_filter_steps'));
      await tester.ensureVisible(stepsFilter);
      await tester.tap(stepsFilter);
      await tester.pumpAndSettle();
      expect(find.text('Daily steps'), findsOneWidget);
      expect(find.text('Roti / Chapati'), findsNothing);
      await tester.ensureVisible(
        find.byKey(const Key('progress_activity_steps:step-id')),
      );
      await tester.tap(
        find.byKey(const Key('progress_activity_steps:step-id')),
      );
      expect(opened?.category, ProgressActivityCategory.steps);
    },
  );

  testWidgets('late owner response clears stale activity rows', (tester) async {
    final repository = _HistoryRepository(_result())..pending = Completer();
    await tester.pumpWidget(_app(repository));
    await tester.pump();
    repository.currentUserId = '123e4567-e89b-42d3-a456-426614174010';
    repository.pending!.complete(_result());
    await tester.pumpAndSettle();
    expect(find.text('Evening walk'), findsNothing);
    expect(
      find.text('Activity history changed accounts. Retry to reload.'),
      findsOneWidget,
    );
  });

  testWidgets(
    'empty and partial source states remain distinct in dark narrow layout',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        _app(
          _HistoryRepository(
            ActivityHistoryResult(
              activities: const [],
              sources: const {
                ProgressActivityCategory.cardio: ActivitySourceState.partial,
                ProgressActivityCategory.steps: ActivitySourceState.empty,
              },
            ),
          ),
          dark: true,
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('progress_activity_partial')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('progress_activity_empty')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}

Widget _app(
  ProgressActivityHistoryRepository repository, {
  ValueChanged<ProgressActivity>? onOpen,
  bool dark = false,
}) => MaterialApp(
  theme: ThemeData(colorSchemeSeed: Colors.teal, useMaterial3: true),
  darkTheme: ThemeData(
    colorSchemeSeed: Colors.teal,
    brightness: Brightness.dark,
    useMaterial3: true,
  ),
  themeMode: dark ? ThemeMode.dark : ThemeMode.light,
  home: Scaffold(
    body: SingleChildScrollView(
      child: ProgressActivityHistorySection(
        repository: repository,
        range: ProgressAnalyticsRange.thirtyDays,
        onOpenActivity: onOpen ?? (_) {},
      ),
    ),
  ),
);

ActivityHistoryResult _result() {
  final day = DateTime.utc(2026, 12, 9);
  return ActivityHistoryResult(
    activities: [
      ProgressActivity(
        category: ProgressActivityCategory.steps,
        recordId: 'step-id',
        calendarDate: day,
        title: 'Daily steps',
        description: '8,000 steps · manual',
      ),
      ProgressActivity(
        category: ProgressActivityCategory.nutrition,
        recordId: 'meal-id',
        calendarDate: day,
        title: 'Roti / Chapati',
        description: 'Lunch · 300 kcal · 100 g',
      ),
      ProgressActivity(
        category: ProgressActivityCategory.cardio,
        recordId: 'cardio-id',
        calendarDate: day,
        occurredAt: DateTime.utc(2026, 12, 9, 14),
        title: 'Evening walk',
        description: '30 min · 2 km',
      ),
    ],
    sources: const {
      ProgressActivityCategory.steps: ActivitySourceState.loaded,
      ProgressActivityCategory.nutrition: ActivitySourceState.loaded,
      ProgressActivityCategory.cardio: ActivitySourceState.loaded,
    },
  );
}

class _HistoryRepository implements ProgressActivityHistoryRepository {
  _HistoryRepository(this.result);
  final ActivityHistoryResult result;
  @override
  String? currentUserId = _owner;
  Completer<ActivityHistoryResult>? pending;
  @override
  Future<ActivityHistoryResult> load(ProgressAnalyticsRange range) async =>
      pending == null ? result : pending!.future;
}
