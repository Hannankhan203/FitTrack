import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/core/constants/app_spacing.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/nutrition/data/pakistani_food_catalog.dart';
import 'package:fittrack/features/nutrition/domain/meal_entry.dart';
import 'package:fittrack/features/nutrition/domain/meal_repository.dart';
import 'package:fittrack/features/nutrition/domain/food_nutrition.dart';
import 'package:fittrack/features/nutrition/domain/nutrition_goals.dart';
import 'package:fittrack/features/nutrition/domain/nutrition_goals_repository.dart';
import 'package:fittrack/features/nutrition/presentation/daily_nutrition_dashboard_page.dart';
import 'package:fittrack/features/nutrition/presentation/nutrition_page.dart';
import 'package:fittrack/shared/widgets/section_switcher.dart';

const _owner = '123e4567-e89b-42d3-a456-426614174000';

void main() {
  testWidgets('empty day and no goals have explicit zero and unset states', (
    tester,
  ) async {
    await tester.pumpWidget(_app(meals: _Meals(), goals: _Goals()));
    await tester.pumpAndSettle();
    expect(find.text('0 kcal'), findsOneWidget);
    expect(find.text('No daily goal set'), findsOneWidget);
    expect(find.text('Target not set'), findsNWidgets(3));
    await tester.drag(find.byType(ListView).last, const Offset(0, -900));
    await tester.pumpAndSettle();
    expect(find.text('No meals logged for this date'), findsOneWidget);
    expect(find.text('Breakfast'), findsOneWidget);
    expect(find.text('0 entries'), findsNWidgets(4));
  });

  testWidgets(
    'shows exact consumed totals with partial goals and opens meal section callback',
    (tester) async {
      final meals = _Meals()
        ..entries = [
          _entry(0, MealType.lunch, 301.5, 20.25),
          _entry(1, MealType.lunch, 100, 5.5),
        ];
      final goals = _Goals()..saved = _goal(calories: 400, protein: 50);
      var viewMeals = 0;
      await tester.pumpWidget(
        _app(meals: meals, goals: goals, onViewMeals: () => viewMeals++),
      );
      await tester.pumpAndSettle();
      expect(find.text('402 / 400 kcal'), findsOneWidget);
      expect(find.text('25.8 / 50.0 g'), findsOneWidget);
      expect(find.text('Target not set'), findsNWidgets(2));
      await tester.drag(find.byType(ListView).last, const Offset(0, -900));
      await tester.pumpAndSettle();
      expect(find.textContaining('2 entries'), findsNWidgets(2));
      await tester.tap(find.text('View meals and log food'));
      expect(viewMeals, 1);
    },
  );

  testWidgets('date arrows navigate backward and never allow a future date', (
    tester,
  ) async {
    await tester.pumpWidget(_app(meals: _Meals(), goals: _Goals()));
    await tester.pumpAndSettle();
    expect(_buttonWithIcon(tester, Icons.chevron_right).onPressed, isNull);
    await tester.tap(find.byTooltip('Previous day'));
    await tester.pumpAndSettle();
    final selectedDate = _today().subtract(const Duration(days: 1));
    final formattedDate = MaterialLocalizations.of(
      tester.element(find.byType(DailyNutritionDashboardPage)),
    ).formatMediumDate(selectedDate);
    expect(find.text(formattedDate), findsOneWidget);
    expect(_buttonWithIcon(tester, Icons.chevron_right).onPressed, isNotNull);
  });

  testWidgets('all configured targets display progress for every nutrient', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        meals: _Meals()..entries = [_entry(0, MealType.breakfast, 300, 25)],
        goals: _Goals()
          ..saved = _goal(calories: 2000, protein: 120, carbs: 240, fat: 70),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('300 / 2000 kcal'), findsOneWidget);
    expect(find.text('25.0 / 120.0 g'), findsOneWidget);
    expect(find.text('50.0 / 240.0 g'), findsOneWidget);
    expect(find.text('3.0 / 70.0 g'), findsOneWidget);
    expect(find.text('Goal not set'), findsNothing);
  });

  testWidgets('calorie goal states show remaining and over-target amounts', (
    tester,
  ) async {
    final meals = _Meals()..entries = [_entry(0, MealType.breakfast, 1200, 25)];
    final goals = _Goals()..saved = _goal(calories: 2000);
    await tester.pumpWidget(_app(meals: meals, goals: goals));
    await tester.pumpAndSettle();
    expect(find.text('800 kcal remaining'), findsOneWidget);
    expect(find.text('1200 / 2000 kcal'), findsOneWidget);

    meals.entries = [_entry(1, MealType.breakfast, 2400, 25)];
    await tester.pumpWidget(
      _app(meals: meals, goals: goals, refreshVersion: 1),
    );
    await tester.pumpAndSettle();
    expect(find.text('400 kcal over goal'), findsOneWidget);
    expect(find.text('120% of goal'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('goal load failure is shown as unavailable rather than unset', (
    tester,
  ) async {
    final goals = _Goals()..failLoad = true;
    await tester.pumpWidget(
      _app(
        meals: _Meals()..entries = [_entry(0, MealType.lunch, 350, 16)],
        goals: goals,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Daily goals could not be loaded'), findsOneWidget);
    expect(find.text('Manage daily goals'), findsOneWidget);
    expect(find.text('Daily goal unavailable'), findsOneWidget);
    expect(find.text('350 kcal'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Protein'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Target unavailable'), findsNWidgets(3));
    expect(find.text('Target not set'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'late response for an older date cannot replace the selected date',
    (tester) async {
      final meals = _Meals();
      final pending = Completer<MealRepositoryResult<List<MealEntry>>>();
      meals.firstRequest = pending;
      meals.entries = [
        _entry(0, MealType.breakfast, 900, 30),
        _entry(
          1,
          MealType.lunch,
          123.5,
          8,
          date: _today().subtract(const Duration(days: 1)),
        ),
      ];
      await tester.pumpWidget(
        _app(meals: meals, goals: _Goals()..saved = _goal(calories: 1000)),
      );
      await tester.pump();
      await tester.tap(find.byTooltip('Previous day'));
      await tester.pumpAndSettle();
      expect(find.text('124 / 1000 kcal'), findsOneWidget);
      pending.complete(MealRepositorySuccess([meals.entries.first]));
      await tester.pumpAndSettle();
      final selectedDate = _today().subtract(const Duration(days: 1));
      final formattedDate = MaterialLocalizations.of(
        tester.element(find.byType(DailyNutritionDashboardPage)),
      ).formatMediumDate(selectedDate);
      expect(find.text(formattedDate), findsOneWidget);
      expect(find.text('124 / 1000 kcal'), findsOneWidget);
      expect(find.text('900 / 1000 kcal'), findsNothing);
    },
  );

  testWidgets(
    'goal editing keeps input after safe save failure and can retry',
    (tester) async {
      final goals = _Goals()..failNextSave = true;
      await tester.pumpWidget(_app(meals: _Meals(), goals: goals));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Set daily goals'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Daily protein (optional)'),
        '125.5',
      );
      await tester.drag(find.byType(ListView).last, const Offset(0, -500));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save goals'));
      await tester.pumpAndSettle();
      expect(find.textContaining('could not be saved'), findsOneWidget);
      expect(
        tester
            .widget<TextField>(
              find.widgetWithText(TextField, 'Daily protein (optional)'),
            )
            .controller!
            .text,
        '125.5',
      );
      await tester.drag(find.byType(ListView).last, const Offset(0, -500));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save goals'));
      await tester.pumpAndSettle();
      expect(goals.saved!.dailyProteinG, 125.5);
      expect(find.text('Daily nutrition goals'), findsNothing);
    },
  );

  testWidgets(
    'goal save ignores duplicate submissions while the request is pending',
    (tester) async {
      final goals = _Goals()..blockSave = Completer<void>();
      await tester.pumpWidget(_app(meals: _Meals(), goals: goals));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Set daily goals'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Daily calories (optional)'),
        '2000',
      );
      await tester.drag(find.byType(ListView).last, const Offset(0, -500));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save goals'));
      await tester.pump();
      expect(goals.saveCalls, 1);
      expect(find.text('Saving…'), findsOneWidget);
      await tester.tap(find.text('Saving…'));
      await tester.pump();
      expect(goals.saveCalls, 1);
      goals.blockSave!.complete();
      await tester.pumpAndSettle();
      expect(goals.saved!.dailyCaloriesKcal, 2000);
    },
  );

  testWidgets('dashboard and goal form render on narrow dark screens', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(_app(meals: _Meals(), goals: _Goals(), dark: true));
    await tester.pumpAndSettle();
    expect(find.text('Today'), findsOneWidget);
    expect(find.text('Set daily goals'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('nutrition_calorie_hero')),
      findsOneWidget,
    );
    expect(find.text('Protein'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Set daily goals'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Choose what you want to track. Targets are never generated automatically.',
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('overview hierarchy stays readable at 320 px and enlarged text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    for (final dark in [false, true]) {
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
          child: KeyedSubtree(
            key: ValueKey(dark),
            child: _app(
              dark: dark,
              meals: _Meals()
                ..entries = [
                  _entry(0, MealType.lunch, 402, 25.75),
                  _entry(1, MealType.breakfast, 198, 14.25),
                ],
              goals: _Goals()
                ..saved = _goal(calories: 500, protein: 50, carbs: 60, fat: 25),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('600 / 500 kcal'), findsOneWidget);
      final proteinProgress = find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            widget.properties.label?.startsWith('Protein 40.0 of 50.0') == true,
      );
      await tester.scrollUntilVisible(
        proteinProgress,
        180,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        find.textContaining('40.0 / 50.0 g', findRichText: true),
        findsOneWidget,
      );
      expect(proteinProgress, findsOneWidget);
      expect(find.text('Goal reached'), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.scrollUntilVisible(
        find.text('Meal breakdown'),
        260,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('2 entries across your day'), findsOneWidget);
      await tester.drag(find.byType(ListView).first, const Offset(0, -180));
      await tester.pumpAndSettle();
      expect(find.text('1 entry'), findsNWidgets(2));
      expect(find.text('402 kcal'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets(
    'Nutrition uses segmented SectionSwitcher above Nutrition heading and preserves IndexedStack state',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: NutritionPage(
              repository: const BuiltInFoodRepository(),
              mealRepository: _Meals(),
              nutritionGoalsRepository: _Goals(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final switcher = find.byKey(const Key('nutrition_section_switcher'));
      final heading = find.byKey(const Key('nutrition_page_heading'));
      expect(switcher, findsOneWidget);
      expect(find.byType(SectionSwitcher), findsOneWidget);
      expect(
        find.descendant(of: switcher, matching: find.byType(ChoiceChip)),
        findsNothing,
      );
      expect(heading, findsOneWidget);
      expect(find.text('Daily nutrition'), findsNothing);

      final switcherRect = tester.getRect(switcher);
      final headingRect = tester.getRect(heading);
      expect(switcherRect.bottom, lessThan(headingRect.top));

      for (final key in const [
        Key('nutrition_section_overview'),
        Key('nutrition_section_foods'),
        Key('nutrition_section_meals'),
      ]) {
        final segment = find.byKey(key);
        expect(segment, findsOneWidget);
        expect(tester.getRect(segment).height, greaterThanOrEqualTo(48));
        final semantics = tester.widget<Semantics>(
          find
              .ancestor(of: segment, matching: find.byType(Semantics))
              .first,
        );
        expect(semantics.properties.button, isTrue);
        expect(semantics.properties.inMutuallyExclusiveGroup, isTrue);
        expect(
          semantics.properties.selected,
          key == const Key('nutrition_section_overview'),
        );
      }

      // Compact viewport uses full content-width track.
      final compactTrack = find
          .descendant(of: switcher, matching: find.byType(DecoratedBox))
          .first;
      expect(
        tester.getRect(compactTrack).width,
        closeTo(390 - AppSpacing.lg * 2, 0.5),
      );

      // Wide desktop viewport caps track at 460 px and aligns to start.
      tester.view.physicalSize = const Size(1024, 800);
      await tester.pumpAndSettle();
      final wideTrack = find
          .descendant(of: switcher, matching: find.byType(DecoratedBox))
          .first;
      final wideTrackRect = tester.getRect(wideTrack);
      final wideHeadingRect = tester.getRect(heading);
      expect(wideTrackRect.width, lessThanOrEqualTo(460.5));
      expect(wideTrackRect.left, closeTo(wideHeadingRect.left, 0.5));

      // IndexedStack preserves Foods search state when switching across tabs.
      await tester.tap(find.byKey(const Key('nutrition_section_foods')));
      await tester.pumpAndSettle();
      expect(find.text('Food Library'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'All Foods'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'banana');
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('nutrition_section_meals')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('nutrition_section_foods')));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller?.text,
        'banana',
      );

      await tester.tap(find.byKey(const Key('nutrition_section_overview')));
      await tester.pumpAndSettle();
      expect(find.text('Daily energy'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'date card avoids Manage daily goals loading flash, shows Today with date, keeps Choose date labeled, and spaces Overview sections',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final goals = _Goals()..blockLoad = Completer<void>();
      final meals = _Meals();

      await tester.pumpWidget(_app(meals: meals, goals: goals));
      await tester.pump();

      // While initial load is in flight, button stays neutral and never flashes error copy.
      expect(find.text('Daily goals'), findsOneWidget);
      expect(find.text('Manage daily goals'), findsNothing);

      goals.blockLoad!.complete();
      await tester.pumpAndSettle();

      expect(find.text('Set daily goals'), findsOneWidget);
      expect(find.text('Today'), findsOneWidget);
      final expectedTodayDate = MaterialLocalizations.of(
        tester.element(find.byType(DailyNutritionDashboardPage)),
      ).formatMediumDate(_today());
      expect(
        tester
            .widget<Text>(
              find.byKey(const Key('daily_nutrition_date_subtitle')),
            )
            .data,
        expectedTodayDate,
      );
      expect(find.text('Daily nutrition'), findsNothing);
      expect(
        find.byKey(const Key('daily_nutrition_choose_date')),
        findsOneWidget,
      );
      expect(find.text('Choose date'), findsOneWidget);

      // Stacked narrow phone layout aligns goal button to start and separates cards cleanly.
      final dateCardRect = tester.getRect(
        find.byKey(const Key('daily_nutrition_date_card')),
      );
      final dateSummaryRect = tester.getRect(
        find.byKey(const Key('daily_nutrition_date_summary')),
      );
      final goalActionRect = tester.getRect(
        find.byKey(const Key('daily_nutrition_goals_action')),
      );
      final dailyEnergyRect = tester.getRect(find.text('Daily energy'));
      expect(goalActionRect.height, greaterThanOrEqualTo(48));
      expect(goalActionRect.left, closeTo(dateSummaryRect.left, 0.5));
      expect(
        dailyEnergyRect.top,
        greaterThanOrEqualTo(dateCardRect.bottom + AppSpacing.md - 0.5),
      );

      // Configured goals switch label cleanly to Edit daily goals.
      goals.blockLoad = null;
      goals.saved = _goal(calories: 2000);
      await tester.pumpWidget(
        _app(meals: meals, goals: goals, refreshVersion: 1),
      );
      await tester.pumpAndSettle();
      expect(find.text('Edit daily goals'), findsOneWidget);

      // Switching goalsRepository while loading resets to neutral Daily goals instead of leaking prior state.
      final switchedGoals = _Goals()..blockLoad = Completer<void>();
      await tester.pumpWidget(
        _app(meals: meals, goals: switchedGoals, refreshVersion: 2),
      );
      await tester.pump();
      expect(find.text('Daily goals'), findsOneWidget);
      expect(find.text('Edit daily goals'), findsNothing);
      switchedGoals.blockLoad!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Set daily goals'), findsOneWidget);

      // Previous day updates date summary and enables Next day.
      await tester.tap(find.byKey(const Key('daily_nutrition_previous_day')));
      await tester.pumpAndSettle();
      final yesterday = _today().subtract(const Duration(days: 1));
      final formattedYesterday = MaterialLocalizations.of(
        tester.element(find.byType(DailyNutritionDashboardPage)),
      ).formatMediumDate(yesterday);
      expect(find.text(formattedYesterday), findsOneWidget);
      expect(find.text('Selected date'), findsOneWidget);
      expect(
        tester
            .widget<IconButton>(
              find.byKey(const Key('daily_nutrition_next_day')),
            )
            .onPressed,
        isNotNull,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Overview date card adapts across 320, 390, 768, and 1280 px, 2.0x text scale, and dark theme',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1;

      final goals = _Goals()..saved = _goal(calories: 2100, protein: 140);
      final meals = _Meals()
        ..entries = [_entry(0, MealType.breakfast, 450, 32)];

      for (final width in const [320.0, 390.0, 768.0, 1280.0]) {
        tester.view.physicalSize = Size(width, 900);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: NutritionPage(
                repository: const BuiltInFoodRepository(),
                mealRepository: meals,
                nutritionGoalsRepository: goals,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull, reason: 'width=$width');
        expect(find.text('Choose date'), findsOneWidget, reason: 'width=$width');

        final cardRect = tester.getRect(
          find.byKey(const Key('daily_nutrition_date_card')),
        );
        final summaryRect = tester.getRect(
          find.byKey(const Key('daily_nutrition_date_summary')),
        );
        final goalsRect = tester.getRect(
          find.byKey(const Key('daily_nutrition_goals_action')),
        );
        final chooseRect = tester.getRect(
          find.byKey(const Key('daily_nutrition_choose_date')),
        );

        expect(goalsRect.height, greaterThanOrEqualTo(48));
        expect(chooseRect.height, greaterThanOrEqualTo(48));
        expect(goalsRect.right, lessThanOrEqualTo(cardRect.right + 0.5));
        expect(chooseRect.right, lessThanOrEqualTo(cardRect.right + 0.5));
        if (width >= 768) {
          expect(goalsRect.left, greaterThanOrEqualTo(summaryRect.right - 0.5));
        }
      }

      // Narrow 320 px dark theme at 2.0x text scale stays readable with no overflow.
      tester.view.physicalSize = const Size(320, 900);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: Scaffold(
            body: NutritionPage(
              repository: const BuiltInFoodRepository(),
              mealRepository: meals,
              nutritionGoalsRepository: goals,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Nutrition'), findsOneWidget);
      expect(find.text('Today'), findsOneWidget);
      expect(find.text('Choose date'), findsOneWidget);
      expect(find.text('Edit daily goals'), findsOneWidget);
      final darkControlsBox = tester.widget<DecoratedBox>(
        find.byKey(const Key('daily_nutrition_date_controls')),
      );
      final darkControlsDecoration = darkControlsBox.decoration as BoxDecoration;
      final darkTheme = Theme.of(
        tester.element(find.byKey(const Key('daily_nutrition_date_controls'))),
      );
      expect(darkControlsDecoration.color, darkTheme.colorScheme.surfaceContainer);
      expect(darkControlsDecoration.color, isNot(darkTheme.cardTheme.color));
      expect(tester.takeException(), isNull);
    },
  );
}

Widget _app({
  required _Meals meals,
  required _Goals goals,
  VoidCallback? onViewMeals,
  bool dark = false,
  int refreshVersion = 0,
}) => MaterialApp(
  theme: AppTheme.light,
  darkTheme: AppTheme.dark,
  themeMode: dark ? ThemeMode.dark : ThemeMode.light,
  home: Scaffold(
    body: _Harness(
      meals: meals,
      goals: goals,
      onViewMeals: onViewMeals,
      refreshVersion: refreshVersion,
    ),
  ),
);

class _Harness extends StatefulWidget {
  const _Harness({
    required this.meals,
    required this.goals,
    this.onViewMeals,
    this.refreshVersion = 0,
  });
  final _Meals meals;
  final _Goals goals;
  final VoidCallback? onViewMeals;
  final int refreshVersion;
  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> {
  late DateTime date = _today();
  @override
  Widget build(BuildContext context) => DailyNutritionDashboardPage(
    date: date,
    onDateChanged: (value) => setState(() => date = value),
    mealRepository: widget.meals,
    goalsRepository: widget.goals,
    onViewMeals: widget.onViewMeals ?? () {},
    refreshVersion: widget.refreshVersion,
  );
}

class _Meals implements MealRepository {
  List<MealEntry> entries = [];
  Completer<MealRepositoryResult<List<MealEntry>>>? firstRequest;
  int requests = 0;
  @override
  String? get currentUserId => _owner;
  @override
  Future<MealRepositoryResult<MealEntry>> add(MealEntryDraft draft) async =>
      throw UnimplementedError();
  @override
  Future<MealRepositoryResult<void>> delete(
    String id, {
    DateTime? expectedUpdatedAt,
  }) async => const MealRepositorySuccess(null);
  @override
  Future<MealRepositoryResult<List<MealEntry>>> listForDate(
    DateTime date, {
    MealType? mealType,
    int limit = 100,
  }) {
    requests++;
    if (requests == 1 && firstRequest != null) return firstRequest!.future;
    return Future.value(
      MealRepositorySuccess(
        entries
            .where(
              (entry) =>
                  entry.calendarDate.year == date.year &&
                  entry.calendarDate.month == date.month &&
                  entry.calendarDate.day == date.day &&
                  (mealType == null || entry.mealType == mealType),
            )
            .toList(),
      ),
    );
  }

  @override
  Future<MealRepositoryResult<List<MealEntry>>> listHistory({
    required DateTime from,
    required DateTime through,
    MealType? mealType,
    MealEntry? before,
    int limit = 30,
  }) {
    requests++;
    if (requests == 1 && firstRequest != null) return firstRequest!.future;
    final page =
        entries.where((entry) {
          final inRange =
              _compareDateParts(entry.calendarDate, from) >= 0 &&
              _compareDateParts(entry.calendarDate, through) <= 0;
          if (!inRange || (mealType != null && entry.mealType != mealType)) {
            return false;
          }
          if (before == null) return true;
          final dateOrder = entry.calendarDate.compareTo(before.calendarDate);
          if (dateOrder != 0) return dateOrder < 0;
          final timeOrder = entry.createdAt.compareTo(before.createdAt);
          if (timeOrder != 0) return timeOrder < 0;
          return entry.id.compareTo(before.id) < 0;
        }).toList()..sort((a, b) {
          final dateOrder = b.calendarDate.compareTo(a.calendarDate);
          if (dateOrder != 0) return dateOrder;
          final timeOrder = b.createdAt.compareTo(a.createdAt);
          return timeOrder != 0 ? timeOrder : b.id.compareTo(a.id);
        });
    return Future.value(MealRepositorySuccess(page.take(limit).toList()));
  }

  @override
  Future<MealRepositoryResult<MealEntry>> update(
    String id,
    MealEntryDraft draft, {
    DateTime? expectedUpdatedAt,
  }) async => throw UnimplementedError();
}

class _Goals implements NutritionGoalsRepository {
  NutritionGoals? saved;
  bool failLoad = false;
  bool failNextSave = false;
  Completer<void>? blockLoad;
  Completer<void>? blockSave;
  int saveCalls = 0;
  @override
  String? get currentUserId => _owner;
  @override
  Future<NutritionGoalsResult<NutritionGoals?>> loadCurrent() async {
    if (blockLoad != null) await blockLoad!.future;
    return failLoad
        ? const NutritionGoalsFailure(NutritionGoalsFailureKind.unavailable)
        : NutritionGoalsSuccess(saved);
  }
  @override
  Future<NutritionGoalsResult<NutritionGoals>> save(
    NutritionGoalsDraft draft, {
    DateTime? expectedUpdatedAt,
  }) async {
    saveCalls++;
    if (blockSave != null) await blockSave!.future;
    if (failNextSave) {
      failNextSave = false;
      return const NutritionGoalsFailure(NutritionGoalsFailureKind.unavailable);
    }
    saved = _goal(
      calories: draft.dailyCaloriesKcal,
      protein: draft.dailyProteinG,
      carbs: draft.dailyCarbohydratesG,
      fat: draft.dailyFatG,
    );
    return NutritionGoalsSuccess(saved!);
  }
}

NutritionGoals _goal({
  double? calories,
  double? protein,
  double? carbs,
  double? fat,
}) {
  final now = DateTime.now().toUtc();
  return NutritionGoals(
    userId: _owner,
    dailyCaloriesKcal: calories,
    dailyProteinG: protein,
    dailyCarbohydratesG: carbs,
    dailyFatG: fat,
    createdAt: now,
    updatedAt: now,
  );
}

MealEntry _entry(
  int index,
  MealType type,
  double calories,
  double protein, {
  DateTime? date,
}) {
  final now = DateTime.now().toUtc();
  return MealEntry(
    id: '123e4567-e89b-42d3-a456-${(index + 16).toString().padLeft(12, '0')}',
    ownerUserId: _owner,
    foodId: 'naan-plain',
    foodName: 'Naan',
    mealType: type,
    calendarDate: date ?? _today(),
    quantityGrams: 100,
    nutrition: FoodNutrition(
      caloriesKcal: calories,
      proteinG: protein,
      carbohydratesG: 50,
      fatG: 3,
    ),
    createdAt: now,
    updatedAt: now,
  );
}

DateTime _today() {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day);
}

int _compareDateParts(DateTime a, DateTime b) {
  final year = a.year.compareTo(b.year);
  if (year != 0) return year;
  final month = a.month.compareTo(b.month);
  return month != 0 ? month : a.day.compareTo(b.day);
}

IconButton _buttonWithIcon(WidgetTester tester, IconData icon) => tester.widget(
  find.ancestor(of: find.byIcon(icon), matching: find.byType(IconButton)).first,
);
