import 'dart:async';

import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/progress/domain/activity_history.dart';
import 'package:fittrack/features/progress/domain/progress_analytics_range.dart';
import 'package:fittrack/features/progress/presentation/progress_activity_history_section.dart';
import 'package:fittrack/features/progress/data/progress_activity_history_repository.dart';
import 'package:fittrack/shared/widgets/section_header.dart';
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
      expect(
        find.text(
          'Partial history loaded: Cardio activities. Results may be incomplete.',
        ),
        findsOneWidget,
      );
      expect(find.text('No activities recorded in this date range.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'all eight category filters wrap without horizontal scroll at 320px with primary three first',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final repository = _HistoryRepository(_result());

      await tester.pumpWidget(_app(repository));
      await tester.pumpAndSettle();

      final sectionFinder = find.byKey(
        const Key('progress_activity_history_section'),
      );
      expect(
        find.descendant(
          of: sectionFinder,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is SingleChildScrollView &&
                widget.scrollDirection == Axis.horizontal,
          ),
        ),
        findsNothing,
      );
      expect(
        find.descendant(of: sectionFinder, matching: find.byType(Wrap)),
        findsOneWidget,
      );

      final chips = tester
          .widgetList<ChoiceChip>(
            find.descendant(
              of: sectionFinder,
              matching: find.byType(ChoiceChip),
            ),
          )
          .toList();
      expect(chips, hasLength(8));
      expect(
        chips.map((chip) => chip.key).toList(),
        [
          for (final category in ProgressActivityCategory.values)
            Key('activity_filter_${category.name}'),
        ],
      );
      expect(chips[0].key, const Key('activity_filter_all'));
      expect(chips[1].key, const Key('activity_filter_workouts'));
      expect(chips[2].key, const Key('activity_filter_cardio'));
      expect(ProgressActivityCategory.cardio.label, 'Cardio activities');
      expect(find.text('Cardio activities (1)'), findsOneWidget);

      for (final category in ProgressActivityCategory.values) {
        final chipFinder = find.byKey(Key('activity_filter_${category.name}'));
        expect(chipFinder, findsOneWidget);
        final rect = tester.getRect(chipFinder);
        expect(rect.left, greaterThanOrEqualTo(0));
        expect(rect.right, lessThanOrEqualTo(320));
        final chip = tester.widget<ChoiceChip>(chipFinder);
        expect(chip.materialTapTargetSize, MaterialTapTargetSize.padded);
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'category counts reflect loaded records, omit unavailable sources, mark partial sources, and update on range change without extra filter queries',
    (tester) async {
      final sevenDayResult = _result();
      final thirtyDayResult = ActivityHistoryResult(
        activities: [
          ...sevenDayResult.activities,
          ProgressActivity(
            category: ProgressActivityCategory.workouts,
            recordId: 'workout-1',
            calendarDate: DateTime.utc(2026, 12, 8),
            occurredAt: DateTime.utc(2026, 12, 8, 9),
            title: 'Upper body',
            description: 'Completed workout · recorded 45 min',
          ),
        ],
        sources: const {
          ProgressActivityCategory.workouts: ActivitySourceState.loaded,
          ProgressActivityCategory.cardio: ActivitySourceState.partial,
          ProgressActivityCategory.steps: ActivitySourceState.loaded,
          ProgressActivityCategory.hydration: ActivitySourceState.unavailable,
          ProgressActivityCategory.nutrition: ActivitySourceState.loaded,
          ProgressActivityCategory.weight: ActivitySourceState.empty,
          ProgressActivityCategory.photos: ActivitySourceState.empty,
        },
      );
      final repository = _HistoryRepository(thirtyDayResult)
        ..byRange[ProgressAnalyticsRange.sevenDays] = sevenDayResult;

      await tester.pumpWidget(
        _app(repository, range: ProgressAnalyticsRange.thirtyDays),
      );
      await tester.pumpAndSettle();

      expect(repository.loadCalls, 1);
      expect(find.text('All activities (4+)'), findsOneWidget);
      expect(find.text('Strength workouts (1)'), findsOneWidget);
      expect(find.text('Cardio activities (1+)'), findsOneWidget);
      expect(find.text('Steps (1)'), findsOneWidget);
      expect(find.text('Nutrition (1)'), findsOneWidget);
      expect(find.text('Weight (0)'), findsOneWidget);
      expect(find.text('Progress photos (0)'), findsOneWidget);
      expect(find.text('Hydration'), findsOneWidget);
      expect(find.textContaining('Hydration ('), findsNothing);

      // Switching categories filters in memory without reloading.
      await tester.tap(find.byKey(const Key('activity_filter_cardio')));
      await tester.pumpAndSettle();
      expect(repository.loadCalls, 1);

      // Changing the selected range reloads and updates counts.
      await tester.pumpWidget(
        _app(repository, range: ProgressAnalyticsRange.sevenDays),
      );
      await tester.pumpAndSettle();
      expect(repository.loadCalls, 2);
      expect(find.text('All activities (3)'), findsOneWidget);
      expect(find.text('Strength workouts (0)'), findsOneWidget);
      expect(find.text('Cardio activities (1)'), findsOneWidget);
    },
  );

  testWidgets(
    'uses SectionHeader and single outer Card with flat divided rows',
    (tester) async {
      final repository = _HistoryRepository(_result());
      await tester.pumpWidget(_app(repository));
      await tester.pumpAndSettle();

      final sectionFinder = find.byKey(
        const Key('progress_activity_history_section'),
      );
      expect(
        find.descendant(
          of: sectionFinder,
          matching: find.byType(SectionHeader),
        ),
        findsOneWidget,
      );
      expect(find.text('Activity history'), findsOneWidget);
      expect(find.text('Recorded activity · 30 days'), findsOneWidget);

      // Exactly one Card (the outer section card) — no nested row Cards.
      expect(find.byType(Card), findsOneWidget);

      // Three same-day activities => two subtle Dividers between adjacent rows.
      expect(
        find.descendant(of: sectionFinder, matching: find.byType(Divider)),
        findsNWidgets(2),
      );
      expect(
        find.descendant(of: sectionFinder, matching: find.byType(ListTile)),
        findsNWidgets(3),
      );
    },
  );

  testWidgets(
    'partial, unavailable, and category-specific empty states remain clear and distinct',
    (tester) async {
      final repository = _HistoryRepository(
        ActivityHistoryResult(
          activities: const [],
          sources: const {
            ProgressActivityCategory.workouts: ActivitySourceState.empty,
            ProgressActivityCategory.cardio: ActivitySourceState.empty,
            ProgressActivityCategory.steps: ActivitySourceState.empty,
            ProgressActivityCategory.hydration: ActivitySourceState.unavailable,
            ProgressActivityCategory.nutrition: ActivitySourceState.partial,
            ProgressActivityCategory.weight: ActivitySourceState.empty,
            ProgressActivityCategory.photos: ActivitySourceState.empty,
          },
        ),
      );

      await tester.pumpWidget(_app(repository));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('progress_activity_partial')),
        findsOneWidget,
      );
      expect(
        find.text(
          'Partial history loaded: Nutrition. Results may be incomplete.',
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('progress_activity_sources_unavailable')),
        findsOneWidget,
      );
      expect(find.text('Unavailable right now: Hydration.'), findsOneWidget);

      final noticeRect = tester.getRect(
        find.byKey(const Key('progress_activity_sources_unavailable')),
      );
      final emptyFinder = find.byKey(const Key('progress_activity_empty'));
      final emptyRect = tester.getRect(emptyFinder);
      expect(emptyRect.top - noticeRect.bottom, greaterThanOrEqualTo(12));

      // Empty Cardio category shows category-specific empty text without unavailable notice.
      await tester.tap(find.byKey(const Key('activity_filter_cardio')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('progress_activity_sources_unavailable')),
        findsNothing,
      );
      expect(
        find.text('No cardio activities recorded in this date range.'),
        findsOneWidget,
      );

      // Empty Strength workouts category shows category-specific empty text.
      await tester.tap(find.byKey(const Key('activity_filter_workouts')));
      await tester.pumpAndSettle();
      expect(
        find.text('No strength workouts recorded in this date range.'),
        findsOneWidget,
      );

      // Unavailable Hydration category shows unavailable notice & message, not empty message.
      await tester.tap(find.byKey(const Key('activity_filter_hydration')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('progress_activity_sources_unavailable')),
        findsOneWidget,
      );
      expect(
        find.text('Hydration history is unavailable right now.'),
        findsOneWidget,
      );
      final emptyText = tester.widget<Text>(emptyFinder);
      expect(emptyText.style?.color, AppTheme.light.colorScheme.onSurfaceVariant);
    },
  );
}

Widget _app(
  ProgressActivityHistoryRepository repository, {
  ProgressAnalyticsRange range = ProgressAnalyticsRange.thirtyDays,
  ValueChanged<ProgressActivity>? onOpen,
  bool dark = false,
}) => MaterialApp(
  theme: AppTheme.light,
  darkTheme: AppTheme.dark,
  themeMode: dark ? ThemeMode.dark : ThemeMode.light,
  home: Scaffold(
    body: SingleChildScrollView(
      child: ProgressActivityHistorySection(
        repository: repository,
        range: range,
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
  final Map<ProgressAnalyticsRange, ActivityHistoryResult> byRange = {};
  int loadCalls = 0;
  @override
  String? currentUserId = _owner;
  Completer<ActivityHistoryResult>? pending;
  @override
  Future<ActivityHistoryResult> load(ProgressAnalyticsRange range) async {
    loadCalls++;
    return pending == null ? (byRange[range] ?? result) : pending!.future;
  }
}
