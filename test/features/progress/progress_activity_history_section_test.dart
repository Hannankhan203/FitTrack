import 'dart:async';

import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/cardio/domain/cardio_activity.dart';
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
      expect(
        find.text('No activities recorded in this date range.'),
        findsOneWidget,
      );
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
      expect(chips.map((chip) => chip.key).toList(), [
        for (final category in ProgressActivityCategory.values)
          Key('activity_filter_${category.name}'),
      ]);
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
      expect(
        emptyText.style?.color,
        AppTheme.light.colorScheme.onSurfaceVariant,
      );
    },
  );

  testWidgets(
    'cardio rows use subtype-specific icons with safe fallback when subtype is missing',
    (tester) async {
      final day = DateTime.utc(2026, 12, 9);
      final repository = _HistoryRepository(
        ActivityHistoryResult(
          activities: [
            ProgressActivity(
              category: ProgressActivityCategory.cardio,
              recordId: 'swim-1',
              calendarDate: day,
              occurredAt: DateTime.utc(2026, 12, 9, 10),
              title: 'Pool laps',
              description: '30 min · 1.5 km',
              cardioType: CardioActivityType.swimming,
            ),
            ProgressActivity(
              category: ProgressActivityCategory.cardio,
              recordId: 'cycle-1',
              calendarDate: day,
              occurredAt: DateTime.utc(2026, 12, 9, 9),
              title: 'Morning ride',
              description: '45 min · 15 km',
              cardioType: CardioActivityType.outdoorCycling,
            ),
            ProgressActivity(
              category: ProgressActivityCategory.cardio,
              recordId: 'other-1',
              calendarDate: day,
              occurredAt: DateTime.utc(2026, 12, 9, 8),
              title: 'Agility drills',
              description: '45s · 0 kcal manually recorded',
              cardioType: CardioActivityType.other,
            ),
            ProgressActivity(
              category: ProgressActivityCategory.cardio,
              recordId: 'missing-type-1',
              calendarDate: day,
              occurredAt: DateTime.utc(2026, 12, 9, 7),
              title: 'Legacy cardio',
              description: '20 min',
            ),
          ],
          sources: const {
            ProgressActivityCategory.cardio: ActivitySourceState.loaded,
          },
        ),
      );

      await tester.pumpWidget(_app(repository));
      await tester.pumpAndSettle();

      Icon leadingIcon(String id) => tester.widget<Icon>(
        find
            .descendant(
              of: find.byKey(Key('progress_activity_cardio:$id')),
              matching: find.byType(Icon),
            )
            .first,
      );

      expect(leadingIcon('swim-1').icon, Icons.pool_rounded);
      expect(leadingIcon('cycle-1').icon, Icons.pedal_bike_rounded);
      expect(leadingIcon('other-1').icon, Icons.favorite_outline_rounded);
      expect(leadingIcon('missing-type-1').icon, Icons.directions_run);
    },
  );

  testWidgets(
    'weight row uses neutral theme icon color in both light and dark themes',
    (tester) async {
      final day = DateTime.utc(2026, 12, 9);
      final repository = _HistoryRepository(
        ActivityHistoryResult(
          activities: [
            ProgressActivity(
              category: ProgressActivityCategory.weight,
              recordId: 'weight-1',
              calendarDate: day,
              title: 'Body weight',
              description: '75.2 kg',
            ),
          ],
          sources: const {
            ProgressActivityCategory.weight: ActivitySourceState.loaded,
          },
        ),
      );

      await tester.pumpWidget(_app(repository, dark: false));
      await tester.pumpAndSettle();
      final lightIcon = tester.widget<Icon>(
        find
            .descendant(
              of: find.byKey(const Key('progress_activity_weight:weight-1')),
              matching: find.byType(Icon),
            )
            .first,
      );
      expect(lightIcon.icon, Icons.monitor_weight_outlined);
      expect(lightIcon.color, AppTheme.light.colorScheme.onSurfaceVariant);
      expect(lightIcon.color, isNot(AppTheme.light.colorScheme.error));

      await tester.pumpWidget(_app(repository, dark: true));
      await tester.pumpAndSettle();
      final darkIcon = tester.widget<Icon>(
        find
            .descendant(
              of: find.byKey(const Key('progress_activity_weight:weight-1')),
              matching: find.byType(Icon),
            )
            .first,
      );
      expect(darkIcon.color, AppTheme.dark.colorScheme.onSurfaceVariant);
      expect(darkIcon.color, isNot(AppTheme.dark.colorScheme.error));
    },
  );

  testWidgets(
    'filters, date headers, activity rows, and show more meet accessibility semantics and tap targets',
    (tester) async {
      final semanticsHandle = tester.ensureSemantics();
      try {
        final day = DateTime.utc(2026, 12, 9);
        final activities = [
          ProgressActivity(
            category: ProgressActivityCategory.cardio,
            recordId: 'cardio-1',
            calendarDate: day,
            occurredAt: DateTime.utc(2026, 12, 9, 14),
            title: 'Evening walk',
            description: '30 min · 2 km · 120 kcal manually recorded',
            cardioType: CardioActivityType.walking,
          ),
          for (var i = 0; i < 31; i++)
            ProgressActivity(
              category: ProgressActivityCategory.steps,
              recordId: 'step-$i',
              calendarDate: day.subtract(Duration(days: i + 1)),
              title: 'Daily steps $i',
              description: '8,000 steps',
            ),
        ];
        final repository = _HistoryRepository(
          ActivityHistoryResult(
            activities: activities,
            sources: const {
              ProgressActivityCategory.cardio: ActivitySourceState.partial,
              ProgressActivityCategory.steps: ActivitySourceState.loaded,
            },
          ),
        );

        await tester.pumpWidget(_app(repository));
        await tester.pumpAndSettle();

        // Category chip exposes selected state and partial count semantics.
        final cardioFilter = find.byKey(const Key('activity_filter_cardio'));
        await tester.tap(cardioFilter);
        await tester.pumpAndSettle();
        final chipSemantics = tester.getSemantics(cardioFilter);
        expect(chipSemantics.flagsCollection.isButton, isTrue);
        expect(chipSemantics.flagsCollection.isSelected.name, 'isTrue');
        expect(
          chipSemantics.label,
          'Cardio activities, 1 loaded, partial history',
        );

        // Date heading exposes header semantics.
        final dateLabel = MaterialLocalizations.of(
          tester.element(find.byType(ProgressActivityHistorySection)),
        ).formatMediumDate(day);
        final headingFinder = find.bySemanticsLabel(dateLabel);
        expect(headingFinder, findsOneWidget);
        final headingSemantics = tester.getSemantics(headingFinder);
        expect(headingSemantics.flagsCollection.isHeader, isTrue);

        // Activity row exposes single semantic button with full details and navigation hint.
        final rowSemanticsFinder = find.bySemanticsLabel(
          RegExp('Evening walk'),
        );
        expect(rowSemanticsFinder, findsOneWidget);
        final rowSemantics = tester.getSemantics(rowSemanticsFinder);
        expect(rowSemantics.flagsCollection.isButton, isTrue);
        expect(rowSemantics.label, contains('Cardio activities'));
        expect(rowSemantics.label, contains('Evening walk'));
        expect(
          rowSemantics.label,
          contains('30 min · 2 km · 120 kcal manually recorded'),
        );
        expect(rowSemantics.hint, 'Open cardio activity details');

        // Show more / Show less cap initial rows at 10, expand by 15, and collapse cleanly.
        await tester.tap(find.byKey(const Key('activity_filter_all')));
        await tester.pumpAndSettle();
        final sectionFinder = find.byKey(
          const Key('progress_activity_history_section'),
        );
        expect(
          find.descendant(of: sectionFinder, matching: find.byType(ListTile)),
          findsNWidgets(10),
        );
        expect(
          find.byKey(const Key('progress_activity_show_less')),
          findsNothing,
        );
        final showMore = find.byKey(const Key('progress_activity_load_more'));
        expect(find.text('Show more (22 remaining)'), findsOneWidget);
        await tester.ensureVisible(showMore);
        await tester.pumpAndSettle();
        expect(tester.getSize(showMore).height, greaterThanOrEqualTo(48));
        expect(tester.getSize(showMore).width, greaterThanOrEqualTo(48));

        await tester.tap(showMore);
        await tester.pumpAndSettle();
        expect(
          find.descendant(of: sectionFinder, matching: find.byType(ListTile)),
          findsNWidgets(25),
        );
        expect(find.text('Show more (7 remaining)'), findsOneWidget);
        final showLess = find.byKey(const Key('progress_activity_show_less'));
        expect(showLess, findsOneWidget);
        await tester.ensureVisible(showLess);
        await tester.pumpAndSettle();
        expect(tester.getSize(showLess).height, greaterThanOrEqualTo(48));
        expect(tester.getSize(showLess).width, greaterThanOrEqualTo(48));

        await tester.tap(showLess);
        await tester.pumpAndSettle();
        expect(
          find.descendant(of: sectionFinder, matching: find.byType(ListTile)),
          findsNWidgets(10),
        );
        expect(find.text('Show more (22 remaining)'), findsOneWidget);
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets(
    'activity rows wrap long metadata cleanly at 320px and 360px with 1.5x text scale',
    (tester) async {
      final day = DateTime.utc(2026, 12, 9);
      const longTitle =
          'Tempo progression trail running session with hill repeats';
      const longDescription =
          'Built-in · Running · 1h 12m 45s · 12.5 km · 640 kcal manually recorded';
      final repository = _HistoryRepository(
        ActivityHistoryResult(
          activities: [
            ProgressActivity(
              category: ProgressActivityCategory.cardio,
              recordId: 'long-1',
              calendarDate: day,
              occurredAt: DateTime.utc(2026, 12, 9, 17, 30),
              title: longTitle,
              description: longDescription,
              cardioType: CardioActivityType.running,
            ),
          ],
          sources: const {
            ProgressActivityCategory.cardio: ActivitySourceState.loaded,
          },
        ),
      );

      for (final width in const [320.0, 360.0]) {
        await tester.binding.setSurfaceSize(Size(width, 900));
        await tester.pumpWidget(
          _app(repository, textScaler: const TextScaler.linear(1.5)),
        );
        await tester.pumpAndSettle();

        final rowFinder = find.byKey(
          const Key('progress_activity_cardio:long-1'),
        );
        final tile = tester.widget<ListTile>(rowFinder);
        final subtitleText = tile.subtitle as Text;
        expect(subtitleText.maxLines, isNull);
        expect(subtitleText.softWrap, isTrue);
        expect(find.textContaining(longDescription), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
      addTearDown(() => tester.binding.setSurfaceSize(null));
    },
  );

  testWidgets(
    'non-interactive hydration rows hide affordances and do not open callbacks',
    (tester) async {
      final semanticsHandle = tester.ensureSemantics();
      try {
        final day = DateTime.utc(2026, 12, 9);
        ProgressActivity? opened;
        final repository = _HistoryRepository(
          ActivityHistoryResult(
            activities: [
              ProgressActivity(
                category: ProgressActivityCategory.hydration,
                recordId: 'hyd-1',
                calendarDate: day,
                title: 'Water logged',
                description: '500 ml · 1 entry',
              ),
            ],
            sources: const {
              ProgressActivityCategory.hydration: ActivitySourceState.loaded,
            },
          ),
        );

        await tester.pumpWidget(
          _app(
            repository,
            onOpen: (activity) => opened = activity,
            nonInteractiveCategories: const {
              ProgressActivityCategory.hydration,
            },
          ),
        );
        await tester.pumpAndSettle();

        final rowFinder = find.byKey(
          const Key('progress_activity_hydration:hyd-1'),
        );
        final tile = tester.widget<ListTile>(rowFinder);
        expect(tile.onTap, isNull);
        expect(tile.trailing, isNull);
        final rowSemantics = tester.getSemantics(
          find.bySemanticsLabel(RegExp('Water logged')),
        );
        expect(rowSemantics.flagsCollection.isButton, isFalse);
        expect(rowSemantics.hint, isEmpty);

        await tester.tap(rowFinder);
        await tester.pumpAndSettle();
        expect(opened, isNull);
        expect(tester.takeException(), isNull);
      } finally {
        semanticsHandle.dispose();
      }
    },
  );
}

Widget _app(
  ProgressActivityHistoryRepository repository, {
  ProgressAnalyticsRange range = ProgressAnalyticsRange.thirtyDays,
  ValueChanged<ProgressActivity>? onOpen,
  Set<ProgressActivityCategory> nonInteractiveCategories = const {},
  bool dark = false,
  TextScaler? textScaler,
}) => FitTrackMotionScope(
  config: const FitTrackMotionConfig(reducedMotion: true),
  child: MaterialApp(
    theme: AppTheme.light,
    darkTheme: AppTheme.dark,
    themeMode: dark ? ThemeMode.dark : ThemeMode.light,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: textScaler ?? MediaQuery.textScalerOf(context)),
      child: child!,
    ),
    home: Scaffold(
      body: SingleChildScrollView(
        child: ProgressActivityHistorySection(
          repository: repository,
          range: range,
          nonInteractiveCategories: nonInteractiveCategories,
          onOpenActivity: onOpen ?? (_) {},
        ),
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
