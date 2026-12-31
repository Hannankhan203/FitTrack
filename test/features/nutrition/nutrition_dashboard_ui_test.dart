import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fittrack/core/constants/app_spacing.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_iconography.dart';
import 'package:fittrack/core/theme/app_semantic_colors.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/nutrition/domain/food_category.dart';
import 'package:fittrack/features/nutrition/domain/food_item.dart';
import 'package:fittrack/features/nutrition/domain/food_page.dart';
import 'package:fittrack/features/nutrition/domain/food_provenance.dart';
import 'package:fittrack/features/nutrition/domain/food_repository.dart';
import 'package:fittrack/features/nutrition/domain/meal_entry.dart';
import 'package:fittrack/features/nutrition/domain/meal_repository.dart';
import 'package:fittrack/features/nutrition/domain/food_nutrition.dart';
import 'package:fittrack/features/nutrition/domain/nutrition_goals.dart';
import 'package:fittrack/features/nutrition/domain/nutrition_goals_repository.dart';
import 'package:fittrack/features/nutrition/presentation/daily_meals_page.dart';
import 'package:fittrack/features/nutrition/presentation/daily_nutrition_dashboard_page.dart';
import 'package:fittrack/features/nutrition/presentation/nutrition_goals_page.dart';
import 'package:fittrack/features/nutrition/presentation/nutrition_page.dart';
import 'package:fittrack/features/steps/domain/daily_steps_values.dart';
import 'package:fittrack/shared/widgets/app_card.dart';
import 'package:fittrack/shared/widgets/app_loading_indicator.dart';
import 'package:fittrack/shared/widgets/section_header.dart';
import 'package:fittrack/shared/widgets/section_switcher.dart';

const _owner = '123e4567-e89b-42d3-a456-426614174000';

void main() {
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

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
    expect(
      find.byKey(const Key('daily_nutrition_empty_log_meal')),
      findsOneWidget,
    );
    expect(find.text('Meal breakdown'), findsNothing);
    expect(find.text('Breakfast'), findsNothing);
    expect(find.text('0 entries'), findsNothing);
    expect(find.text('View meals and log food'), findsNothing);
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
    expect(find.text('2000 kcal daily goal'), findsOneWidget);
    expect(find.text('Not met'), findsOneWidget);
    expect(find.text('800 kcal remaining'), findsOneWidget);
    expect(find.text('1200 / 2000 kcal'), findsOneWidget);

    meals.entries = [_entry(1, MealType.breakfast, 2400, 25)];
    await tester.pumpWidget(
      _app(meals: meals, goals: goals, refreshVersion: 1),
    );
    await tester.pumpAndSettle();
    expect(find.text('Met'), findsOneWidget);
    expect(find.text('400 kcal over target'), findsOneWidget);
    expect(find.text('120% of goal'), findsOneWidget);
    expect(find.byIcon(Icons.warning_amber_rounded), findsNothing);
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
    'unexpected repository throws surface explicit error states instead of silent empty day',
    (tester) async {
      await tester.pumpWidget(
        _app(meals: _ThrowingMeals(), goals: _ThrowingGoals()),
      );
      await tester.pumpAndSettle();
      expect(find.text('Meal data is unavailable'), findsOneWidget);
      expect(find.text('Daily goals could not be loaded'), findsOneWidget);
      expect(find.text('No meals logged for this date'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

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
        find.widgetWithText(TextField, 'Protein'),
        '125.5',
      );
      await tester.drag(find.byType(ListView).last, const Offset(0, -500));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save goals'));
      await tester.pumpAndSettle();
      expect(find.textContaining('could not be saved'), findsOneWidget);
      expect(
        tester
            .widget<TextField>(find.widgetWithText(TextField, 'Protein'))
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
      await _enterTextVisible(
        tester,
        find.widgetWithText(TextField, 'Daily calories'),
        '2000',
      );
      await _tapVisible(
        tester,
        find.byKey(const Key('nutrition_goals_save_button')),
      );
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
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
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
        'Set daily calorie and macro targets. Leave any field blank to skip it, and set at least one.',
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'NutritionGoalsPage groups calories and macros cleanly and strips trailing .0',
    (tester) async {
      final unconfiguredGoals = _Goals();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: NutritionGoalsPage(repository: unconfiguredGoals),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Set daily calorie and macro targets. Leave any field blank to skip it, and set at least one.',
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('nutrition_goals_evaluation_note')),
        findsOneWidget,
      );
      expect(
        find.text(
          'Calories, protein, carbohydrates, and fat are daily targets: intake at or above your target is Met, and intake above target is shown neutrally.',
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('nutrition_goals_scope_note')),
        findsOneWidget,
      );
      expect(
        find.text(
          'Updates Home daily nutrition progress. Separate from Profile nutrition targets in Fitness goals & targets.',
        ),
        findsOneWidget,
      );
      expect(find.text('Up to 100,000 kcal'), findsOneWidget);
      expect(find.text('Up to 10,000 g each'), findsOneWidget);
      expect(
        find.text('Daily target. Intake at or above this is Met.'),
        findsNWidgets(4),
      );
      expect(find.textContaining('Upper limit'), findsNothing);
      expect(find.textContaining('Minimum target'), findsNothing);
      expect(find.textContaining('Within limit'), findsNothing);
      expect(
        find.byKey(const Key('nutrition_goals_unconfigured')),
        findsOneWidget,
      );
      expect(find.textContaining('(optional)'), findsNothing);
      expect(find.textContaining('Greater than 0'), findsNothing);
      expect(find.textContaining('Limits: 100,000'), findsNothing);

      final caloriesSection = find.byKey(
        const Key('nutrition_goals_calories_section'),
      );
      final macrosSection = find.byKey(
        const Key('nutrition_goals_macros_section'),
      );
      expect(caloriesSection, findsOneWidget);
      expect(macrosSection, findsOneWidget);
      expect(
        find.descendant(
          of: caloriesSection,
          matching: find.widgetWithText(TextField, 'Daily calories'),
        ),
        findsOneWidget,
      );
      for (final macro in const ['Protein', 'Carbohydrates', 'Fat']) {
        expect(
          find.descendant(
            of: macrosSection,
            matching: find.widgetWithText(TextField, macro),
          ),
          findsOneWidget,
        );
      }
      expect(find.byType(TextField), findsNWidgets(4));
      expect(find.byType(AppCard), findsNWidgets(2));
      expect(find.byType(SectionHeader), findsNWidgets(2));

      final configuredGoals = _Goals()
        ..saved = _goal(calories: 2000, protein: 125.5, carbs: 250, fat: null);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: KeyedSubtree(
            key: const ValueKey('configured'),
            child: NutritionGoalsPage(repository: configuredGoals),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('nutrition_goals_unconfigured')),
        findsNothing,
      );
      expect(
        tester
            .widget<TextField>(find.widgetWithText(TextField, 'Daily calories'))
            .controller!
            .text,
        '2000',
      );
      expect(
        tester
            .widget<TextField>(find.widgetWithText(TextField, 'Protein'))
            .controller!
            .text,
        '125.5',
      );
      expect(
        tester
            .widget<TextField>(find.widgetWithText(TextField, 'Carbohydrates'))
            .controller!
            .text,
        '250',
      );
      expect(
        tester
            .widget<TextField>(find.widgetWithText(TextField, 'Fat'))
            .controller!
            .text,
        '',
      );
    },
  );

  testWidgets(
    'NutritionGoalsPage shows loading, real retry on error, and omits retry when repository is null',
    (tester) async {
      final goals = _Goals()..blockLoad = Completer<void>();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: NutritionGoalsPage(repository: goals),
        ),
      );
      await tester.pump();
      expect(find.byKey(const Key('nutrition_goals_loading')), findsOneWidget);
      expect(find.byType(AppLoadingIndicator), findsOneWidget);

      goals.failLoad = true;
      goals.blockLoad!.complete();
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('nutrition_goals_status_card')),
        findsOneWidget,
      );
      expect(find.text('Saved goals could not be loaded.'), findsOneWidget);
      expect(find.byKey(const Key('nutrition_goals_retry')), findsOneWidget);

      goals
        ..failLoad = false
        ..blockLoad = null
        ..saved = _goal(calories: 2100);
      await tester.tap(find.byKey(const Key('nutrition_goals_retry')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(find.widgetWithText(TextField, 'Daily calories'))
            .controller!
            .text,
        '2100',
      );

      await tester.pumpWidget(
        const MaterialApp(
          home: KeyedSubtree(
            key: ValueKey('null-repo'),
            child: NutritionGoalsPage(repository: null),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Daily nutrition goals are unavailable.'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('nutrition_goals_retry')), findsNothing);
      expect(find.text('Retry'), findsNothing);
    },
  );

  testWidgets(
    'NutritionGoalsPage constrains wide forms and stays usable at 320 px and 2.0x text scale',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1;

      tester.view.physicalSize = const Size(900, 900);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: NutritionGoalsPage(repository: _Goals()),
        ),
      );
      await tester.pumpAndSettle();
      final wideSize = tester.getSize(
        find.byKey(const Key('nutrition_goals_form_content')),
      );
      expect(wideSize.width, lessThanOrEqualTo(AppSizes.pageContentCompact));
      expect(tester.takeException(), isNull);

      for (final dark in [false, true]) {
        tester.view.physicalSize = const Size(320, 780);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            darkTheme: AppTheme.dark,
            themeMode: dark ? ThemeMode.dark : ThemeMode.light,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(2.0)),
              child: child!,
            ),
            home: KeyedSubtree(
              key: ValueKey('narrow-$dark'),
              child: NutritionGoalsPage(repository: _Goals()),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final saveButton = find.byKey(const Key('nutrition_goals_save_button'));
        await tester.ensureVisible(saveButton);
        await tester.pumpAndSettle();
        expect(
          tester.getSize(saveButton).height,
          greaterThanOrEqualTo(AppSizes.minimumTapTarget),
        );
        await tester.tap(saveButton);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('nutrition_goals_error_banner')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull, reason: 'dark=$dark');
      }
    },
  );

  testWidgets(
    'NutritionGoalsPage validates lower and upper bounds per field without modifying inputs',
    (tester) async {
      final goals = _Goals();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: NutritionGoalsPage(repository: goals),
        ),
      );
      await tester.pumpAndSettle();

      final caloriesField = find.byKey(
        const Key('nutrition_goals_calories_field'),
      );
      final proteinField = find.byKey(
        const Key('nutrition_goals_protein_field'),
      );
      final carbsField = find.byKey(const Key('nutrition_goals_carbs_field'));
      final fatField = find.byKey(const Key('nutrition_goals_fat_field'));
      final saveButton = find.byKey(const Key('nutrition_goals_save_button'));

      await _enterTextVisible(tester, caloriesField, '0');
      await _enterTextVisible(tester, proteinField, '-5');
      await _enterTextVisible(tester, carbsField, '10000.1');
      await _enterTextVisible(tester, fatField, 'abc');
      await _tapVisible(tester, saveButton);
      await tester.pumpAndSettle();

      expect(goals.saveCalls, 0);
      expect(
        find.descendant(
          of: caloriesField,
          matching: find.text(
            'Daily calories must be greater than 0 and at most 100,000 kcal.',
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: proteinField,
          matching: find.text(
            'Protein must be greater than 0 and at most 10,000 g.',
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: carbsField,
          matching: find.text(
            'Carbohydrates must be greater than 0 and at most 10,000 g.',
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: fatField,
          matching: find.text(
            'Enter a number greater than 0 and at most 10,000 g.',
          ),
        ),
        findsOneWidget,
      );
      // Invalid entries remain unclamped/unmodified for user review.
      expect(
        tester.widget<TextFormField>(carbsField).controller!.text,
        '10000.1',
      );
      expect(tester.widget<TextFormField>(fatField).controller!.text, 'abc');

      await _enterTextVisible(tester, caloriesField, '100000.1');
      await _enterTextVisible(tester, proteinField, '10000');
      await _enterTextVisible(tester, carbsField, '0.1');
      await _enterTextVisible(tester, fatField, '0');
      await _tapVisible(tester, saveButton);
      await tester.pumpAndSettle();

      expect(goals.saveCalls, 0);
      expect(
        find.descendant(
          of: caloriesField,
          matching: find.text(
            'Daily calories must be greater than 0 and at most 100,000 kcal.',
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: fatField,
          matching: find.text(
            'Fat must be greater than 0 and at most 10,000 g.',
          ),
        ),
        findsOneWidget,
      );

      // Valid exact lower/upper boundary values save cleanly.
      await _enterTextVisible(tester, caloriesField, '100000');
      await _enterTextVisible(tester, fatField, '0.1');
      await _tapVisible(tester, saveButton);
      await tester.pumpAndSettle();

      expect(goals.saveCalls, 1);
      expect(goals.saved!.dailyCaloriesKcal, 100000);
      expect(goals.saved!.dailyProteinG, 10000);
      expect(goals.saved!.dailyCarbohydratesG, 0.1);
      expect(goals.saved!.dailyFatG, 0.1);
    },
  );

  testWidgets(
    'NutritionGoalsPage allows partial blanks and blocks clearing all existing goals',
    (tester) async {
      final existingGoals = _Goals()
        ..saved = _goal(calories: 2000, protein: 120);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: NutritionGoalsPage(repository: existingGoals),
        ),
      );
      await tester.pumpAndSettle();

      final caloriesField = find.byKey(
        const Key('nutrition_goals_calories_field'),
      );
      final proteinField = find.byKey(
        const Key('nutrition_goals_protein_field'),
      );
      final saveButton = find.byKey(const Key('nutrition_goals_save_button'));

      await tester.enterText(caloriesField, '');
      await tester.enterText(proteinField, '');
      await tester.ensureVisible(saveButton);
      await tester.pumpAndSettle();
      await tester.tap(saveButton);
      await tester.pumpAndSettle();

      expect(existingGoals.saveCalls, 0);
      expect(
        find.text(
          'At least one target must remain configured. Enter a goal to save.',
        ),
        findsOneWidget,
      );
      expect(existingGoals.saved!.dailyCaloriesKcal, 2000);
      expect(existingGoals.saved!.dailyProteinG, 120);

      // Keeping one target and leaving others blank saves cleanly.
      await tester.enterText(proteinField, '135');
      await tester.ensureVisible(saveButton);
      await tester.pumpAndSettle();
      await tester.tap(saveButton);
      await tester.pumpAndSettle();

      expect(existingGoals.saveCalls, 1);
      expect(existingGoals.saved!.dailyCaloriesKcal, isNull);
      expect(existingGoals.saved!.dailyProteinG, 135);
    },
  );

  testWidgets(
    'NutritionGoalsPage supports ordered keyboard traversal, final-field submit, and save locking',
    (tester) async {
      final goals = _Goals()..blockSave = Completer<void>();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: NutritionGoalsPage(repository: goals),
        ),
      );
      await tester.pumpAndSettle();

      final caloriesField = find.byKey(
        const Key('nutrition_goals_calories_field'),
      );
      final proteinField = find.byKey(
        const Key('nutrition_goals_protein_field'),
      );
      final carbsField = find.byKey(const Key('nutrition_goals_carbs_field'));
      final fatField = find.byKey(const Key('nutrition_goals_fat_field'));

      TextField innerTextField(Finder finder) => tester.widget<TextField>(
        find.descendant(of: finder, matching: find.byType(TextField)),
      );

      for (final finder in [
        caloriesField,
        proteinField,
        carbsField,
        fatField,
      ]) {
        expect(
          innerTextField(finder).keyboardType,
          const TextInputType.numberWithOptions(decimal: true, signed: false),
        );
      }
      expect(
        innerTextField(caloriesField).textInputAction,
        TextInputAction.next,
      );
      expect(
        innerTextField(proteinField).textInputAction,
        TextInputAction.next,
      );
      expect(innerTextField(carbsField).textInputAction, TextInputAction.next);
      expect(innerTextField(fatField).textInputAction, TextInputAction.done);

      await tester.enterText(caloriesField, '2100');
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pump();
      expect(innerTextField(proteinField).focusNode!.hasFocus, isTrue);

      await tester.enterText(proteinField, '150');
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pump();
      expect(innerTextField(carbsField).focusNode!.hasFocus, isTrue);

      await tester.enterText(carbsField, '220');
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pump();
      expect(innerTextField(fatField).focusNode!.hasFocus, isTrue);

      await tester.enterText(fatField, '70');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();

      expect(goals.saveCalls, 1);
      expect(find.text('Saving…'), findsOneWidget);
      for (final finder in [
        caloriesField,
        proteinField,
        carbsField,
        fatField,
      ]) {
        expect(innerTextField(finder).enabled, isFalse);
      }
      // Duplicate keyboard submit and save button taps during save are ignored.
      await tester.testTextInput.receiveAction(TextInputAction.done);
      final saveButton = find.byKey(const Key('nutrition_goals_save_button'));
      await tester.ensureVisible(saveButton);
      await tester.pump();
      await tester.tap(saveButton);
      await tester.pump();
      expect(goals.saveCalls, 1);

      goals.blockSave!.complete();
      await tester.pumpAndSettle();
      expect(goals.saved!.dailyCaloriesKcal, 2100);
      expect(goals.saved!.dailyProteinG, 150);
      expect(goals.saved!.dailyCarbohydratesG, 220);
      expect(goals.saved!.dailyFatG, 70);
    },
  );

  testWidgets(
    'NutritionGoalsPage keeps accessible field and live-region validation at 320 px and 2.0x text scale',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1;
      final semanticsHandle = tester.ensureSemantics();
      try {
        for (final dark in [false, true]) {
          tester.view.physicalSize = const Size(320, 780);
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.light,
              darkTheme: AppTheme.dark,
              themeMode: dark ? ThemeMode.dark : ThemeMode.light,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(2.0)),
                child: child!,
              ),
              home: KeyedSubtree(
                key: ValueKey('validation-a11y-$dark'),
                child: NutritionGoalsPage(repository: _Goals()),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final caloriesField = find.byKey(
            const Key('nutrition_goals_calories_field'),
          );
          final proteinField = find.byKey(
            const Key('nutrition_goals_protein_field'),
          );
          final saveButton = find.byKey(
            const Key('nutrition_goals_save_button'),
          );

          await tester.enterText(caloriesField, '100001');
          await tester.enterText(proteinField, '0');
          await tester.ensureVisible(saveButton);
          await tester.pumpAndSettle();
          expect(
            tester.getSize(saveButton).height,
            greaterThanOrEqualTo(AppSizes.minimumTapTarget),
          );
          await tester.tap(saveButton);
          await tester.pumpAndSettle();

          expect(
            find.descendant(
              of: caloriesField,
              matching: find.text(
                'Daily calories must be greater than 0 and at most 100,000 kcal.',
              ),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: proteinField,
              matching: find.text(
                'Protein must be greater than 0 and at most 10,000 g.',
              ),
            ),
            findsOneWidget,
          );
          final bannerSemantics = tester.getSemantics(
            find.byKey(const Key('nutrition_goals_error_banner')),
          );
          expect(bannerSemantics.flagsCollection.isLiveRegion, isTrue);
          expect(
            find.descendant(
              of: caloriesField,
              matching: find.bySemanticsLabel(RegExp('Daily calories')),
            ),
            findsAtLeastNWidgets(1),
          );
          expect(
            find.descendant(
              of: caloriesField,
              matching: find.bySemanticsLabel(
                RegExp('Daily calories must be greater than 0'),
              ),
            ),
            findsAtLeastNWidgets(1),
          );
          expect(
            find.descendant(
              of: proteinField,
              matching: find.bySemanticsLabel(RegExp('Protein')),
            ),
            findsAtLeastNWidgets(1),
          );
          expect(
            find.descendant(
              of: proteinField,
              matching: find.bySemanticsLabel(
                RegExp('Protein must be greater than 0'),
              ),
            ),
            findsAtLeastNWidgets(1),
          );
          expect(tester.takeException(), isNull, reason: 'dark=$dark');
        }
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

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
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('nutrition_macro_tile_protein')),
          matching: find.text('Not met'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('nutrition_macro_tile_protein')),
          matching: find.text('Met'),
        ),
        findsNothing,
      );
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
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: NutritionPage(
                repository: const _FakeFoodsRepository(),
                mealRepository: _Meals(),
                nutritionGoalsRepository: _Goals(),
              ),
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
          find.ancestor(of: segment, matching: find.byType(Semantics)).first,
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
        closeTo(390 - AppSpacing.md * 2, 0.5),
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
      expect(find.byType(ChoiceChip), findsNothing);
      await tester.enterText(find.byType(TextField), 'saved');
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('nutrition_section_meals')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('nutrition_section_foods')));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller?.text,
        'saved',
      );

      await tester.tap(find.byKey(const Key('nutrition_section_overview')));
      await tester.pumpAndSettle();
      expect(find.text('Daily energy'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'SectionSwitcher stays pinned while Nutrition heading scrolls away and tabs keep independent scroll offsets',
    (tester) async {
      tester.view.physicalSize = const Size(390, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final semantics = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              theme: AppTheme.light,
              home: Scaffold(
                appBar: AppBar(title: const Text('FitTrack')),
                body: NutritionPage(
                  repository: const _FakeFoodsRepository(),
                  mealRepository: _Meals(),
                  nutritionGoalsRepository: _Goals(),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final switcher = find.byKey(const Key('nutrition_section_switcher'));
        final heading = find.byKey(const Key('nutrition_page_heading'));
        final pinnedSwitcherRect = tester.getRect(switcher);
        final appBarRect = tester.getRect(find.byType(AppBar));
        expect(pinnedSwitcherRect.top, greaterThanOrEqualTo(appBarRect.bottom));

        Future<double> activeScrollOffset() async {
          final scrollable = find
              .descendant(
                of: find.byType(ListView).hitTestable().first,
                matching: find.byType(Scrollable),
              )
              .first;
          return tester.state<ScrollableState>(scrollable).position.pixels;
        }

        // Verify each tab shows aligned heading with headlineSmall + header semantics,
        // keeps switcher pinned when scrolling, and scrolls heading away.
        final tabExpectations = <({Key tabKey, Finder contentFinder})>[
          (
            tabKey: const Key('nutrition_section_overview'),
            contentFinder: find.byKey(const Key('daily_nutrition_date_card')),
          ),
          (
            tabKey: const Key('nutrition_section_foods'),
            contentFinder: find.text('Food Library'),
          ),
          (
            tabKey: const Key('nutrition_section_meals'),
            contentFinder: find.byKey(const Key('daily_meals_date_card')),
          ),
        ];

        final savedOffsets = <Key, double>{};
        for (final tab in tabExpectations) {
          await tester.tap(find.byKey(tab.tabKey));
          await tester.pumpAndSettle();

          expect(heading, findsOneWidget);
          final headingWidget = tester.widget<Text>(heading);
          final expectedHeadingSize = Theme.of(tester.element(heading))
              .textTheme
              .headlineSmall
              ?.fontSize;
          expect(headingWidget.style?.fontSize, expectedHeadingSize);
          expect(tester.getSemantics(heading).flagsCollection.isHeader, isTrue);

          final switcherRect = tester.getRect(switcher);
          final headingRect = tester.getRect(heading);
          final contentRect = tester.getRect(tab.contentFinder);
          expect(switcherRect.top, closeTo(pinnedSwitcherRect.top, 0.5));
          expect(headingRect.left, closeTo(switcherRect.left, 0.5));
          expect(headingRect.left, closeTo(contentRect.left, 0.5));
          expect(headingRect.top, greaterThan(switcherRect.bottom));

          final activeList = find.byType(ListView).hitTestable().first;
          final listRect = tester.getRect(activeList);
          await tester.drag(activeList, const Offset(0, -300));
          await tester.pumpAndSettle();

          final offset = await activeScrollOffset();
          expect(offset, greaterThan(0));
          savedOffsets[tab.tabKey] = offset;

          final switcherAfter = tester.getRect(switcher);
          expect(switcherAfter.top, closeTo(pinnedSwitcherRect.top, 0.5));
          expect(switcherAfter.bottom, closeTo(pinnedSwitcherRect.bottom, 0.5));
          if (heading.evaluate().isNotEmpty) {
            expect(
              tester.getRect(heading).bottom,
              lessThanOrEqualTo(listRect.top + 0.5),
            );
          }
        }

        // Switching back preserves each tab's independent scroll position.
        await tester.tap(find.byKey(const Key('nutrition_section_overview')));
        await tester.pumpAndSettle();
        expect(
          await activeScrollOffset(),
          closeTo(savedOffsets[const Key('nutrition_section_overview')]!, 0.5),
        );

        await tester.tap(find.byKey(const Key('nutrition_section_foods')));
        await tester.pumpAndSettle();
        expect(
          await activeScrollOffset(),
          closeTo(savedOffsets[const Key('nutrition_section_foods')]!, 0.5),
        );
        expect(tester.takeException(), isNull);
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'Nutrition scroll-under divider tracks active tab scroll position and ignores inactive tabs',
    (tester) async {
      tester.view.physicalSize = const Size(390, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              appBar: AppBar(title: const Text('FitTrack')),
              body: NutritionPage(
                repository: const _FakeFoodsRepository(),
                mealRepository: _Meals(),
                nutritionGoalsRepository: _Goals(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final switcher = find.byKey(const Key('nutrition_section_switcher'));
      final divider = find.byKey(
        const Key('nutrition_section_switcher_divider'),
      );
      final initialSwitcherRect = tester.getRect(switcher);
      expect(divider, findsNothing);

      // Scrolling Overview shows divider without shifting SectionSwitcher.
      final overviewList = find.byType(ListView).hitTestable().first;
      await tester.drag(overviewList, const Offset(0, -240));
      await tester.pumpAndSettle();
      expect(divider, findsOneWidget);
      expect(tester.getRect(switcher), initialSwitcherRect);

      // Switching to Foods (at top) hides divider immediately.
      await tester.tap(find.byKey(const Key('nutrition_section_foods')));
      await tester.pumpAndSettle();
      expect(divider, findsNothing);

      // Scrolling inactive Overview programmatically does not disturb Foods' divider.
      final overviewScrollable = find.descendant(
        of: find.byType(DailyNutritionDashboardPage, skipOffstage: false),
        matching: find.byType(Scrollable, skipOffstage: false),
      );
      tester
          .state<ScrollableState>(overviewScrollable.first)
          .position
          .jumpTo(0);
      await tester.pumpAndSettle();
      expect(divider, findsNothing);

      // Scrolling Foods shows divider; returning to top hides it.
      final foodsList = find.byType(ListView).hitTestable().first;
      final foodsScrollable = find.descendant(
        of: foodsList,
        matching: find.byType(Scrollable),
      );
      await tester.drag(foodsList, const Offset(0, -240));
      await tester.pumpAndSettle();
      expect(divider, findsOneWidget);
      tester.state<ScrollableState>(foodsScrollable.first).position.jumpTo(0);
      await tester.pumpAndSettle();
      expect(divider, findsNothing);

      // Returning to Overview (now at 0) keeps divider absent.
      await tester.tap(find.byKey(const Key('nutrition_section_overview')));
      await tester.pumpAndSettle();
      expect(divider, findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Nutrition falls back to scrolling SectionSwitcher on wrapped width and short height without losing state',
    (tester) async {
      tester.view.physicalSize = const Size(390, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final textScale = ValueNotifier<double>(1.0);
      addTearDown(textScale.dispose);

      await tester.pumpWidget(
        ValueListenableBuilder<double>(
          valueListenable: textScale,
          builder: (context, scale, _) => _reducedMotionApp(
            MaterialApp(
              theme: AppTheme.light,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
              home: Scaffold(
                appBar: AppBar(title: const Text('FitTrack')),
                body: NutritionPage(
                  repository: const _FakeFoodsRepository(),
                  mealRepository: _Meals(),
                  nutritionGoalsRepository: _Goals(),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final switcher = find.byKey(const Key('nutrition_section_switcher'));
      final heading = find.byKey(const Key('nutrition_page_heading'));
      final divider = find.byKey(
        const Key('nutrition_section_switcher_divider'),
      );

      await tester.tap(find.byKey(const Key('nutrition_section_foods')));
      await tester.pumpAndSettle();
      expect(find.byType(SectionSwitcher, skipOffstage: false), findsOneWidget);
      final foodsList = find.byType(ListView).hitTestable().first;
      await tester.drag(foodsList, const Offset(0, -180));
      await tester.pumpAndSettle();
      expect(divider, findsOneWidget);

      // Wrapped width (320px at 2.0x text scale) moves switcher inside active scrollable.
      tester.view.physicalSize = const Size(320, 640);
      textScale.value = 2.0;
      await tester.pumpAndSettle();
      expect(find.byType(SectionSwitcher, skipOffstage: false), findsOneWidget);
      expect(divider, findsNothing);
      expect(find.text('Food Library'), findsOneWidget);
      final wrappedFoodsList = find.byType(ListView).hitTestable().first;
      final wrappedScrollable = find.descendant(
        of: wrappedFoodsList,
        matching: find.byType(Scrollable),
      );
      tester.state<ScrollableState>(wrappedScrollable.first).position.jumpTo(0);
      await tester.pumpAndSettle();
      expect(switcher, findsOneWidget);
      expect(
        tester.getRect(heading).top,
        greaterThan(tester.getRect(switcher).bottom),
      );
      expect(
        find.ancestor(of: switcher, matching: find.byType(ListView)),
        findsOneWidget,
      );

      // Constrained height (390x300 at 1.0x) also uses normal-scrolling fallback.
      tester.view.physicalSize = const Size(390, 300);
      textScale.value = 1.0;
      await tester.pumpAndSettle();
      expect(find.byType(SectionSwitcher, skipOffstage: false), findsOneWidget);
      expect(divider, findsNothing);
      expect(
        find.ancestor(of: switcher, matching: find.byType(ListView)),
        findsOneWidget,
      );
      final shortList = find.byType(ListView).hitTestable().first;
      final shortListTop = tester.getRect(shortList).top;
      await tester.drag(shortList, const Offset(0, -180));
      await tester.pumpAndSettle();
      if (switcher.evaluate().isNotEmpty) {
        expect(
          tester.getRect(switcher).bottom,
          lessThanOrEqualTo(shortListTop + 0.5),
        );
      }

      // Resizing back to normal pinned dimensions restores pinned bar + divider + tab state.
      tester.view.physicalSize = const Size(390, 640);
      await tester.pumpAndSettle();
      expect(find.byType(SectionSwitcher, skipOffstage: false), findsOneWidget);
      expect(
        find.ancestor(of: switcher, matching: find.byType(ListView)),
        findsNothing,
      );
      expect(find.text('Food Library'), findsOneWidget);
      expect(divider, findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Nutrition viewport-height fallback uses bounded body height around 333px and preserves state across short-tall-short resizes',
    (tester) async {
      // With a 56px AppBar, physical heights 388 and 389 yield 332px and 333px body heights.
      tester.view.physicalSize = const Size(390, 388);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              appBar: AppBar(title: const Text('FitTrack')),
              body: NutritionPage(
                repository: const _FakeFoodsRepository(),
                mealRepository: _Meals(),
                nutritionGoalsRepository: _Goals(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final switcher = find.byKey(const Key('nutrition_section_switcher'));
      final divider = find.byKey(
        const Key('nutrition_section_switcher_divider'),
      );

      // Short bounded body (332px < 333px) uses normal-scrolling fallback.
      expect(find.byType(SectionSwitcher, skipOffstage: false), findsOneWidget);
      expect(
        find.ancestor(of: switcher, matching: find.byType(ListView)),
        findsOneWidget,
      );
      expect(divider, findsNothing);

      // Select Foods and scroll while in fallback mode.
      await tester.tap(find.byKey(const Key('nutrition_section_foods')));
      await tester.pumpAndSettle();
      final foodsList = find.byType(ListView).hitTestable().first;
      await tester.drag(foodsList, const Offset(0, -120));
      await tester.pumpAndSettle();
      final foodsScrollable = find.descendant(
        of: find.byType(ListView).hitTestable().first,
        matching: find.byType(Scrollable),
      );
      final savedOffset = tester
          .state<ScrollableState>(foodsScrollable.first)
          .position
          .pixels;
      expect(savedOffset, greaterThan(0));

      // Exactly 333px body height (389 - 56 AppBar) retains pinned single-row navigation.
      tester.view.physicalSize = const Size(390, 389);
      await tester.pumpAndSettle();
      expect(find.byType(SectionSwitcher, skipOffstage: false), findsOneWidget);
      expect(
        find.ancestor(of: switcher, matching: find.byType(ListView)),
        findsNothing,
      );
      expect(tester.getSize(switcher).height, closeTo(48, 0.5));
      expect(find.text('Food Library'), findsOneWidget);
      expect(
        tester.state<ScrollableState>(foodsScrollable.first).position.pixels,
        closeTo(savedOffset, 0.5),
      );
      expect(divider, findsOneWidget);

      // Resizing back to 332px body height restores fallback while keeping selection & offset.
      tester.view.physicalSize = const Size(390, 388);
      await tester.pumpAndSettle();
      expect(find.byType(SectionSwitcher, skipOffstage: false), findsOneWidget);
      expect(
        find.ancestor(of: switcher, matching: find.byType(ListView)),
        findsOneWidget,
      );
      expect(divider, findsNothing);
      expect(find.text('Food Library'), findsOneWidget);
      expect(
        tester.state<ScrollableState>(foodsScrollable.first).position.pixels,
        closeTo(savedOffset, 0.5),
      );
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
          _reducedMotionApp(
            MaterialApp(
              theme: AppTheme.light,
              home: Scaffold(
                body: NutritionPage(
                  repository: const _FakeFoodsRepository(),
                  mealRepository: meals,
                  nutritionGoalsRepository: goals,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull, reason: 'width=$width');
        expect(
          find.text('Choose date'),
          findsOneWidget,
          reason: 'width=$width',
        );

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
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.dark,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(2)),
              child: child!,
            ),
            home: Scaffold(
              body: NutritionPage(
                repository: const _FakeFoodsRepository(),
                mealRepository: meals,
                nutritionGoalsRepository: goals,
              ),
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
      final darkControlsDecoration =
          darkControlsBox.decoration as BoxDecoration;
      final darkTheme = Theme.of(
        tester.element(find.byKey(const Key('daily_nutrition_date_controls'))),
      );
      expect(
        darkControlsDecoration.color,
        darkTheme.colorScheme.surfaceContainer,
      );
      expect(darkControlsDecoration.color, isNot(darkTheme.cardTheme.color));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'macro and calorie statuses handle exact completion, below/above targets, rounding boundaries, and clean label hierarchy',
    (tester) async {
      tester.view.physicalSize = const Size(1024, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // Exact calories and protein, below-target carbs, above-target fat.
      final meals = _Meals()
        ..entries = [
          _entry(0, MealType.lunch, 2000, 120, carbs: 150, fat: 72.5),
        ];
      final goals = _Goals()
        ..saved = _goal(calories: 2000, protein: 120, carbs: 200, fat: 60);
      await tester.pumpWidget(_app(meals: meals, goals: goals));
      await tester.pumpAndSettle();

      final calorieHero = find.byKey(const ValueKey('nutrition_calorie_hero'));
      final proteinTile = find.byKey(
        const ValueKey('nutrition_macro_tile_protein'),
      );
      final carbsTile = find.byKey(
        const ValueKey('nutrition_macro_tile_carbohydrates'),
      );
      final fatTile = find.byKey(const ValueKey('nutrition_macro_tile_fat'));

      expect(find.text('2000 / 2000 kcal'), findsOneWidget);
      expect(
        find.descendant(of: calorieHero, matching: find.text('Met')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: calorieHero,
          matching: find.textContaining('over target'),
        ),
        findsNothing,
      );
      expect(find.text('100% of goal'), findsOneWidget);

      expect(find.text('120.0 / 120.0 g'), findsOneWidget);
      expect(
        find.descendant(of: proteinTile, matching: find.text('Met')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: proteinTile,
          matching: find.textContaining('over target'),
        ),
        findsNothing,
      );
      expect(find.text('0.0 g remaining'), findsNothing);

      expect(find.text('150.0 / 200.0 g'), findsOneWidget);
      expect(
        find.descendant(of: carbsTile, matching: find.text('Not met')),
        findsOneWidget,
      );
      expect(find.text('50.0 g remaining'), findsOneWidget);

      expect(find.text('72.5 / 60.0 g'), findsOneWidget);
      expect(
        find.descendant(of: fatTile, matching: find.text('Met')),
        findsOneWidget,
      );
      expect(find.text('12.5 g over target'), findsOneWidget);
      expect(find.byIcon(Icons.warning_amber_rounded), findsNothing);
      expect(find.text('Consumed'), findsNothing);
      expect(find.textContaining('Daily target:'), findsNothing);
      expect(tester.takeException(), isNull);

      // Fractional values near display rounding boundaries never disagree with domain status
      // and never emit "0 over target" or "0 remaining".
      meals.entries = [
        _entry(1, MealType.lunch, 2000.4, 119.96, carbs: 200.04, fat: 60.06),
      ];
      await tester.pumpWidget(
        _app(meals: meals, goals: goals, refreshVersion: 1),
      );
      await tester.pumpAndSettle();

      expect(find.text('2000 / 2000 kcal'), findsOneWidget);
      expect(
        find.descendant(of: calorieHero, matching: find.text('Met')),
        findsOneWidget,
      );
      expect(find.text('<1 kcal over target'), findsOneWidget);
      expect(find.text('0 kcal over target'), findsNothing);
      expect(find.text('0 kcal remaining'), findsNothing);

      expect(find.text('120.0 / 120.0 g'), findsOneWidget);
      expect(
        find.descendant(of: proteinTile, matching: find.text('Not met')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: proteinTile, matching: find.text('Met')),
        findsNothing,
      );
      expect(find.text('<0.1 g remaining'), findsOneWidget);
      expect(find.text('0.0 g remaining'), findsNothing);

      expect(find.text('200.0 / 200.0 g'), findsOneWidget);
      expect(
        find.descendant(of: carbsTile, matching: find.text('Met')),
        findsOneWidget,
      );
      expect(find.text('<0.1 g over target'), findsOneWidget);
      expect(find.text('0.0 g over target'), findsNothing);

      expect(find.text('60.1 / 60.0 g'), findsOneWidget);
      expect(
        find.descendant(of: fatTile, matching: find.text('Met')),
        findsOneWidget,
      );
      expect(find.text('0.1 g over target'), findsOneWidget);

      // Fractional just below calorie goal rounding to equal stays Not met and never emits "0 kcal remaining".
      meals.entries = [_entry(2, MealType.dinner, 1999.6, 0, carbs: 0, fat: 0)];
      await tester.pumpWidget(
        _app(meals: meals, goals: goals, refreshVersion: 2),
      );
      await tester.pumpAndSettle();

      expect(find.text('2000 / 2000 kcal'), findsOneWidget);
      expect(find.text('99% of goal'), findsOneWidget);
      expect(find.text('100% of goal'), findsNothing);
      expect(find.text('Not met'), findsNWidgets(4));
      expect(find.text('Met'), findsNothing);
      expect(find.text('<1 kcal remaining'), findsOneWidget);
      expect(find.text('0 kcal remaining'), findsNothing);
      expect(find.text('0 logged · 120.0 g remaining'), findsOneWidget);
      expect(find.text('0 logged · 200.0 g remaining'), findsOneWidget);
      expect(find.text('0 logged · 60.0 g remaining'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle_outline), findsNothing);

      // Values within kGoalComparisonEpsilon (1e-6) evaluate as exact Met with no over-target indicator.
      meals.entries = [
        _entry(
          3,
          MealType.lunch,
          2000.0000004,
          120.0000004,
          carbs: 200,
          fat: 60,
        ),
      ];
      await tester.pumpWidget(
        _app(meals: meals, goals: goals, refreshVersion: 3),
      );
      await tester.pumpAndSettle();

      expect(find.text('Met'), findsNWidgets(4));
      expect(find.textContaining('over target'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'progress bars expose single accurate semantics, cover unset and unavailable calories, and mark section headings',
    (tester) async {
      tester.view.physicalSize = const Size(1024, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final semantics = tester.ensureSemantics();
      try {
        // Configured above-target calories/protein, at-target carbs, and below-target fat.
        final meals = _Meals()
          ..entries = [
            _entry(0, MealType.lunch, 2400, 65, carbs: 200, fat: 30),
          ];
        final goals = _Goals()
          ..saved = _goal(calories: 2000, protein: 50, carbs: 200, fat: 60);
        await tester.pumpWidget(_app(meals: meals, goals: goals));
        await tester.pumpAndSettle();

        expect(
          tester
              .getSemantics(find.text('Daily energy'))
              .getSemanticsData()
              .flagsCollection
              .isHeader,
          isTrue,
        );
        expect(
          tester
              .getSemantics(find.text('Macronutrients'))
              .getSemanticsData()
              .flagsCollection
              .isHeader,
          isTrue,
        );
        expect(
          tester
              .getSemantics(
                find.text('Your logged intake compared with your daily goal.'),
              )
              .getSemanticsData()
              .flagsCollection
              .isHeader,
          isFalse,
        );

        final calorieBar = find.bySemanticsLabel(
          'Calories consumed 2400 of 2000 kilocalories, 120 percent, met, 400 kcal over target.',
        );
        expect(calorieBar, findsOneWidget);
        expect(tester.getSemantics(calorieBar).getSemanticsData().value, '');

        final proteinBar = find.bySemanticsLabel(
          'Protein 65.0 of 50.0 grams, 130 percent, met, 15.0 g over target.',
        );
        expect(proteinBar, findsOneWidget);
        expect(tester.getSemantics(proteinBar).getSemanticsData().value, '');

        final carbsBar = find.bySemanticsLabel(
          'Carbohydrates 200.0 of 200.0 grams, 100 percent, met.',
        );
        expect(carbsBar, findsOneWidget);
        expect(tester.getSemantics(carbsBar).getSemanticsData().value, '');

        final fatBar = find.bySemanticsLabel(
          'Fat 30.0 of 60.0 grams, 50 percent, not met, 30.0 g remaining.',
        );
        expect(fatBar, findsOneWidget);
        expect(tester.getSemantics(fatBar).getSemanticsData().value, '');

        // Unset goals provide accessible calorie and macro summaries.
        final unsetGoals = _Goals();
        meals.entries = [_entry(1, MealType.lunch, 350, 16, carbs: 40, fat: 8)];
        await tester.pumpWidget(
          _app(meals: meals, goals: unsetGoals, refreshVersion: 1),
        );
        await tester.pumpAndSettle();

        expect(
          find.bySemanticsLabel(
            'Calories consumed 350 kilocalories. No daily goal set.',
          ),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel('Protein consumed 16.0 grams. Target not set.'),
          findsOneWidget,
        );

        // Unavailable goals provide explicit unavailable calorie and macro summaries.
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final failedGoals = _Goals()..failLoad = true;
        await tester.pumpWidget(
          _app(meals: meals, goals: failedGoals, refreshVersion: 2),
        );
        await tester.pumpAndSettle();

        expect(
          find.bySemanticsLabel(
            'Calories consumed 350 kilocalories. Daily goal unavailable.',
          ),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel(
            'Protein consumed 16.0 grams. Target unavailable.',
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'macronutrient grid adapts across narrow, phone, 600 px, tablet, 800 px, and 2.0x text scale with equal sibling heights',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1;

      final meals = _Meals()
        ..entries = [_entry(0, MealType.lunch, 500, 45, carbs: 60, fat: 15)];
      final partialGoals = _Goals()
        ..saved = _goal(calories: 2000, protein: 120);

      // Narrow and typical phone widths stack cleanly into 1 column.
      for (final width in const [320.0, 390.0]) {
        tester.view.physicalSize = Size(width, 1000);
        await tester.pumpWidget(_app(meals: meals, goals: partialGoals));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('nutrition_macro_grid_column')),
          findsOneWidget,
          reason: 'width=$width',
        );
        expect(
          find.byKey(const ValueKey('nutrition_macro_grid_two_column')),
          findsNothing,
          reason: 'width=$width',
        );
        expect(
          find.byKey(const ValueKey('nutrition_macro_grid_row')),
          findsNothing,
          reason: 'width=$width',
        );
        final proteinRect = tester.getRect(
          find.byKey(const ValueKey('nutrition_macro_tile_protein')),
        );
        final carbsRect = tester.getRect(
          find.byKey(const ValueKey('nutrition_macro_tile_carbohydrates')),
        );
        final fatRect = tester.getRect(
          find.byKey(const ValueKey('nutrition_macro_tile_fat')),
        );
        expect(proteinRect.top, lessThan(carbsRect.top));
        expect(carbsRect.top, lessThan(fatRect.top));
        expect(tester.takeException(), isNull, reason: 'width=$width');
      }

      // 600 px intermediate width uses 2 paired equal-height top tiles + full-width Fat row below.
      tester.view.physicalSize = const Size(600, 1000);
      await tester.pumpWidget(_app(meals: meals, goals: partialGoals));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('nutrition_macro_grid_two_column')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('nutrition_macro_grid_column')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('nutrition_macro_grid_row')),
        findsNothing,
      );
      final twoColProteinRect = tester.getRect(
        find.byKey(const ValueKey('nutrition_macro_tile_protein')),
      );
      final twoColCarbsRect = tester.getRect(
        find.byKey(const ValueKey('nutrition_macro_tile_carbohydrates')),
      );
      final twoColFatRect = tester.getRect(
        find.byKey(const ValueKey('nutrition_macro_tile_fat')),
      );
      expect(twoColProteinRect.left, lessThan(twoColCarbsRect.left));
      expect(twoColProteinRect.top, closeTo(twoColCarbsRect.top, 0.5));
      expect(twoColProteinRect.height, closeTo(twoColCarbsRect.height, 0.5));
      expect(twoColFatRect.top, greaterThan(twoColProteinRect.bottom));
      expect(twoColFatRect.width, greaterThan(twoColProteinRect.width));
      expect(tester.takeException(), isNull, reason: 'width=600.0');

      // Tablet (768), 800 px, and desktop (1280) render 3 balanced equal-height tiles in one row.
      for (final width in const [768.0, 800.0, 1280.0]) {
        tester.view.physicalSize = Size(width, 900);
        await tester.pumpWidget(_app(meals: meals, goals: partialGoals));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('nutrition_macro_grid_row')),
          findsOneWidget,
          reason: 'width=$width',
        );
        final proteinRect = tester.getRect(
          find.byKey(const ValueKey('nutrition_macro_tile_protein')),
        );
        final carbsRect = tester.getRect(
          find.byKey(const ValueKey('nutrition_macro_tile_carbohydrates')),
        );
        final fatRect = tester.getRect(
          find.byKey(const ValueKey('nutrition_macro_tile_fat')),
        );
        expect(proteinRect.left, lessThan(carbsRect.left));
        expect(carbsRect.left, lessThan(fatRect.left));
        expect(proteinRect.top, closeTo(carbsRect.top, 0.5));
        expect(proteinRect.top, closeTo(fatRect.top, 0.5));
        expect(proteinRect.height, closeTo(carbsRect.height, 0.5));
        expect(proteinRect.height, closeTo(fatRect.height, 0.5));
        expect(tester.takeException(), isNull, reason: 'width=$width');
      }

      // 2.0x text scale on wide viewports collapses to 1 column in both light and dark themes.
      for (final dark in [false, true]) {
        tester.view.physicalSize = const Size(800, 1200);
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2)),
            child: KeyedSubtree(
              key: ValueKey('macro_scale_$dark'),
              child: _app(meals: meals, goals: partialGoals, dark: dark),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('nutrition_macro_grid_column')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(
          find.byKey(const ValueKey('nutrition_macro_grid_column')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'calorie goal badge adapts to normal and 2.0x text scaling without clipping or overflow',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1;

      final meals = _Meals()
        ..entries = [_entry(0, MealType.lunch, 2500, 80, carbs: 200, fat: 50)];
      final goals = _Goals()..saved = _goal(calories: 100);

      // Normal 1.0x text scale on wide viewport keeps badge inline inside hero card.
      tester.view.physicalSize = const Size(800, 900);
      await tester.pumpWidget(_app(meals: meals, goals: goals));
      await tester.pumpAndSettle();

      final heroNormal = tester.getRect(
        find.byKey(const ValueKey('nutrition_calorie_hero')),
      );
      final badgeNormal = tester.getRect(
        find.byKey(const ValueKey('nutrition_calorie_goal_badge')),
      );
      expect(find.text('2500% of goal'), findsOneWidget);
      expect(badgeNormal.right, lessThanOrEqualTo(heroNormal.right + 0.5));
      expect(tester.takeException(), isNull);

      // Enlarged 2.0x text scale stacks badge cleanly below title at narrow and medium widths.
      for (final width in const [320.0, 540.0, 800.0]) {
        for (final dark in [false, true]) {
          tester.view.physicalSize = Size(width, 1200);
          await tester.pumpWidget(
            MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(2)),
              child: KeyedSubtree(
                key: ValueKey('badge_${width}_$dark'),
                child: _app(meals: meals, goals: goals, dark: dark),
              ),
            ),
          );
          await tester.pumpAndSettle();

          await tester.scrollUntilVisible(
            find.byKey(const ValueKey('nutrition_calorie_goal_badge')),
            200,
            scrollable: find.byType(Scrollable).first,
          );
          final heroRect = tester.getRect(
            find.byKey(const ValueKey('nutrition_calorie_hero')),
          );
          final titleRect = tester.getRect(find.text('Calories consumed'));
          final badgeRect = tester.getRect(
            find.byKey(const ValueKey('nutrition_calorie_goal_badge')),
          );
          expect(badgeRect.top, greaterThanOrEqualTo(titleRect.bottom - 0.5));
          expect(badgeRect.right, lessThanOrEqualTo(heroRect.right + 0.5));
          expect(tester.takeException(), isNull);
        }
      }
    },
  );

  testWidgets(
    'empty-state card uses structured layout, accessible labeled Log a meal CTA, and adapts across widths and text scales',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1;

      final semantics = tester.ensureSemantics();
      try {
        var logMealTaps = 0;
        tester.view.physicalSize = const Size(800, 1100);
        await tester.pumpWidget(
          _app(
            meals: _Meals(),
            goals: _Goals(),
            onViewMeals: () => logMealTaps++,
          ),
        );
        await tester.pumpAndSettle();

        final emptyCard = find.byKey(
          const Key('daily_nutrition_empty_meals_card'),
        );
        final logMealButton = find.byKey(
          const Key('daily_nutrition_empty_log_meal'),
        );
        expect(emptyCard, findsOneWidget);
        expect(
          find.descendant(of: emptyCard, matching: find.byType(ListTile)),
          findsNothing,
        );
        expect(find.text('No meals logged for this date'), findsOneWidget);
        expect(
          find.text(
            'Log a meal to start tracking calories and macros for this day.',
          ),
          findsOneWidget,
        );
        expect(find.textContaining('Daily totals are zero'), findsNothing);
        expect(logMealButton, findsOneWidget);
        expect(
          find.descendant(of: logMealButton, matching: find.text('Log a meal')),
          findsOneWidget,
        );

        final wideButtonRect = tester.getRect(logMealButton);
        expect(wideButtonRect.width, greaterThanOrEqualTo(48));
        expect(wideButtonRect.height, greaterThanOrEqualTo(48));
        final logMealSemantics = find.bySemanticsLabel('Log a meal');
        expect(logMealSemantics, findsOneWidget);
        expect(
          tester
              .getSemantics(logMealSemantics)
              .getSemanticsData()
              .flagsCollection
              .isButton,
          isTrue,
        );

        await tester.tap(logMealButton);
        await tester.pumpAndSettle();
        expect(logMealTaps, 1);

        // Narrow 320 px and 2.0x text scale stack CTA below copy in both light and dark themes.
        for (final dark in [false, true]) {
          tester.view.physicalSize = const Size(320, 1200);
          await tester.pumpWidget(
            MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(2)),
              child: KeyedSubtree(
                key: ValueKey('empty_card_$dark'),
                child: _app(meals: _Meals(), goals: _Goals(), dark: dark),
              ),
            ),
          );
          await tester.pumpAndSettle();

          await tester.scrollUntilVisible(
            logMealButton,
            240,
            scrollable: find.byType(Scrollable).first,
          );
          final cardRect = tester.getRect(emptyCard);
          final titleRect = tester.getRect(
            find.text('No meals logged for this date'),
          );
          final buttonRect = tester.getRect(logMealButton);
          expect(buttonRect.top, greaterThanOrEqualTo(titleRect.bottom - 0.5));
          expect(buttonRect.right, lessThanOrEqualTo(cardRect.right + 0.5));
          expect(buttonRect.height, greaterThanOrEqualTo(48));
          expect(tester.takeException(), isNull);
        }

        // Empty-state card hides when meals exist.
        tester.view.physicalSize = const Size(800, 1100);
        await tester.pumpWidget(
          _app(
            meals: _Meals()..entries = [_entry(0, MealType.lunch, 450, 30)],
            goals: _Goals(),
          ),
        );
        await tester.pumpAndSettle();
        expect(emptyCard, findsNothing);
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'macro and calorie tiles visually distinguish normal, reached, and over-target states without color collision in light and dark themes',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1024, 950);

      for (final dark in [false, true]) {
        // Calories over target, Protein over target, Carbs reached, Fat normal (below target).
        final meals = _Meals()
          ..entries = [
            _entry(0, MealType.lunch, 2400, 140, carbs: 200, fat: 30),
          ];
        final goals = _Goals()
          ..saved = _goal(calories: 2000, protein: 120, carbs: 200, fat: 70);

        await tester.pumpWidget(
          KeyedSubtree(
            key: ValueKey('macro_cues_$dark'),
            child: _app(meals: meals, goals: goals, dark: dark),
          ),
        );
        await tester.pumpAndSettle();

        final context = tester.element(
          find.byKey(const ValueKey('nutrition_calorie_hero')),
        );
        final theme = Theme.of(context);
        final semantic = theme.extension<AppSemanticColors>()!;
        final nutritionAccent = AppIconStyle.colorFor(
          context,
          AppIconRole.nutrition,
        );

        final calorieBar = tester.widget<LinearProgressIndicator>(
          find.byKey(const ValueKey('nutrition_calories_progress_bar')),
        );
        final proteinBar = tester.widget<LinearProgressIndicator>(
          find.byKey(const ValueKey('nutrition_macro_progress_protein')),
        );
        final carbsBar = tester.widget<LinearProgressIndicator>(
          find.byKey(const ValueKey('nutrition_macro_progress_carbohydrates')),
        );
        final fatBar = tester.widget<LinearProgressIndicator>(
          find.byKey(const ValueKey('nutrition_macro_progress_fat')),
        );

        // Above-target calories & protein and exact carbs all use semantic success (never warning);
        // below-target fat keeps the neutral nutrition accent.
        expect(calorieBar.color, semantic.success);
        expect(proteinBar.color, semantic.success);
        expect(carbsBar.color, semantic.success);
        expect(fatBar.color, nutritionAccent);
        expect(fatBar.color, isNot(calorieBar.color));

        // Non-color-only checkmarks appear on all Met tiles (exact and above target),
        // never on below-target tiles, and warning icons never appear for over-target nutrition intake.
        final calorieHero = find.byKey(
          const ValueKey('nutrition_calorie_hero'),
        );
        final proteinTile = find.byKey(
          const ValueKey('nutrition_macro_tile_protein'),
        );
        final carbsTile = find.byKey(
          const ValueKey('nutrition_macro_tile_carbohydrates'),
        );
        final fatTile = find.byKey(const ValueKey('nutrition_macro_tile_fat'));
        expect(
          find.descendant(
            of: calorieHero,
            matching: find.byIcon(Icons.check_circle_outline),
          ),
          findsWidgets,
        );
        expect(find.byIcon(Icons.warning_amber_rounded), findsNothing);
        expect(find.text('400 kcal over target'), findsOneWidget);
        expect(find.text('20.0 g over target'), findsOneWidget);
        expect(
          find.descendant(
            of: proteinTile,
            matching: find.byIcon(Icons.check_circle_outline),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: carbsTile,
            matching: find.byIcon(Icons.check_circle_outline),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: fatTile,
            matching: find.byIcon(Icons.check_circle_outline),
          ),
          findsNothing,
        );

        // Supporting macro tiles omit the hero-only 4 px ColoredBox top accent bar.
        expect(
          find.descendant(
            of: proteinTile,
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is SizedBox &&
                  widget.height == 4 &&
                  widget.child is ColoredBox,
            ),
          ),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'initial load uses live-region AppLoadingIndicator, same-date refresh preserves displayed totals, and date change keeps layout with neutral placeholders',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1024, 950);

      final semantics = tester.ensureSemantics();
      try {
        final meals = _Meals()
          ..entries = [
            _entry(0, MealType.breakfast, 1200, 60, carbs: 110, fat: 25),
            _entry(
              1,
              MealType.lunch,
              500,
              30,
              carbs: 45,
              fat: 12,
              date: _today().subtract(const Duration(days: 1)),
            ),
          ];
        final goals = _Goals()
          ..saved = _goal(calories: 2000, protein: 120)
          ..blockLoad = Completer<void>();

        await tester.pumpWidget(_app(meals: meals, goals: goals));
        await tester.pump();

        // Initial load uses section AppLoadingIndicator with live-region semantics.
        final initialLoader = find.byKey(
          const Key('daily_nutrition_loading_indicator'),
        );
        expect(initialLoader, findsOneWidget);
        expect(find.byType(AppLoadingIndicator), findsOneWidget);
        expect(find.text('Loading daily nutrition…'), findsOneWidget);
        expect(
          tester
              .getSemantics(initialLoader)
              .getSemanticsData()
              .flagsCollection
              .isLiveRegion,
          isTrue,
        );
        expect(find.text('1200 / 2000 kcal'), findsNothing);

        goals.blockLoad!.complete();
        await tester.pumpAndSettle();
        expect(initialLoader, findsNothing);
        expect(find.text('1200 / 2000 kcal'), findsOneWidget);

        // Same-date refresh preserves previous totals onstage alongside a live-region inline indicator.
        goals.blockLoad = Completer<void>();
        meals.entries = [
          _entry(0, MealType.breakfast, 1500, 80, carbs: 140, fat: 30),
          meals.entries.last,
        ];
        await tester.pumpWidget(
          _app(meals: meals, goals: goals, refreshVersion: 1),
        );
        await tester.pump();

        final refreshLoader = find.byKey(
          const Key('daily_nutrition_refresh_indicator'),
        );
        expect(refreshLoader, findsOneWidget);
        expect(initialLoader, findsNothing);
        expect(find.text('Refreshing daily nutrition…'), findsOneWidget);
        expect(
          tester
              .getSemantics(refreshLoader)
              .getSemanticsData()
              .flagsCollection
              .isLiveRegion,
          isTrue,
        );
        expect(find.text('1200 / 2000 kcal'), findsOneWidget);

        goals.blockLoad!.complete();
        await tester.pumpAndSettle();
        expect(refreshLoader, findsNothing);
        expect(find.text('1500 / 2000 kcal'), findsOneWidget);

        // Date change keeps dashboard sections mounted with an inline indicator and neutral placeholders, never showing stale values.
        goals.blockLoad = Completer<void>();
        await tester.tap(find.byKey(const Key('daily_nutrition_previous_day')));
        await tester.pump();

        expect(initialLoader, findsNothing);
        expect(refreshLoader, findsOneWidget);
        expect(
          find.descendant(
            of: refreshLoader,
            matching: find.text('Loading selected date…'),
          ),
          findsOneWidget,
        );
        expect(
          tester
              .getSemantics(refreshLoader)
              .getSemanticsData()
              .flagsCollection
              .isLiveRegion,
          isTrue,
        );
        expect(find.text('Daily energy'), findsOneWidget);
        expect(find.text('Macronutrients'), findsOneWidget);
        expect(find.text('Meal breakdown'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('nutrition_calorie_hero_placeholder')),
          findsOneWidget,
        );
        expect(find.text('1500 / 2000 kcal'), findsNothing);
        expect(find.text('0 kcal'), findsNothing);

        goals.blockLoad!.complete();
        await tester.pumpAndSettle();
        expect(initialLoader, findsNothing);
        expect(refreshLoader, findsNothing);
        expect(
          find.byKey(const ValueKey('nutrition_calorie_hero_placeholder')),
          findsNothing,
        );
        expect(find.text('500 / 2000 kcal'), findsOneWidget);
        expect(tester.takeException(), isNull);
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'formats large valid values cleanly, right-aligns inline wide calorie status, and uses refined Macronutrients subtitle',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1;

      final meals = _Meals()
        ..entries = [
          _entry(0, MealType.lunch, 12500, 10000, carbs: 500, fat: 80),
        ];
      final goals = _Goals()
        ..saved = _goal(calories: 100000, protein: 10000, carbs: 1000, fat: 70);

      // Wide viewport: trailing-aligned calorie goal status + grouped 5+ digit values + refined subtitle.
      tester.view.physicalSize = const Size(900, 950);
      await tester.pumpWidget(_app(meals: meals, goals: goals));
      await tester.pumpAndSettle();

      expect(
        find.text('Logged protein, carbs, and fat against your targets.'),
        findsOneWidget,
      );
      expect(find.text('12,500 / 100,000 kcal'), findsOneWidget);
      expect(find.text('100,000 kcal daily goal'), findsOneWidget);
      expect(find.text('87,500 kcal remaining'), findsOneWidget);
      expect(find.text('10,000.0 / 10,000.0 g'), findsOneWidget);
      expect(
        tester
            .widget<Column>(
              find.byKey(const ValueKey('nutrition_calories_goal_status')),
            )
            .crossAxisAlignment,
        CrossAxisAlignment.end,
      );
      expect(tester.takeException(), isNull);

      // Narrow 320 px viewport stacks calorie status start-aligned with zero overflow on large numbers.
      tester.view.physicalSize = const Size(320, 900);
      await tester.pumpWidget(_app(meals: meals, goals: goals));
      await tester.pumpAndSettle();

      expect(
        tester
            .widget<Column>(
              find.byKey(const ValueKey('nutrition_calories_goal_status')),
            )
            .crossAxisAlignment,
        CrossAxisAlignment.start,
      );
      expect(find.text('12,500 / 100,000 kcal'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Daily Nutrition applies unified Met, Not met, neutral over-target, and zero-intake semantics across 320px/400px, 200% text scale, and both themes',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1;
      final semantics = tester.ensureSemantics();
      try {
        final goals = _Goals()
          ..saved = _goal(calories: 1900, protein: 150, carbs: 200, fat: 60);

        for (final width in [320.0, 400.0]) {
          for (final dark in [false, true]) {
            tester.view.physicalSize = Size(width, 960);

            // 611/1900 kcal -> Not met; protein 100/150 -> Not met; carbs 120/200 -> Not met; fat 75/60 -> Met + over target.
            final meals = _Meals()
              ..entries = [
                _entry(0, MealType.lunch, 611, 100, carbs: 120, fat: 75),
              ];
            await tester.pumpWidget(
              _reducedMotionApp(
                MaterialApp(
                  key: ValueKey('nutrition_unified_${width}_$dark'),
                  theme: AppTheme.light,
                  darkTheme: AppTheme.dark,
                  themeMode: dark ? ThemeMode.dark : ThemeMode.light,
                  builder: (context, child) => MediaQuery(
                    data: MediaQuery.of(context)
                        .copyWith(textScaler: const TextScaler.linear(2.0)),
                    child: child ?? const SizedBox.shrink(),
                  ),
                  home: Scaffold(
                    body: _Harness(
                      meals: meals,
                      goals: goals,
                      refreshVersion: 1,
                    ),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();

            final hero = find.byKey(const ValueKey('nutrition_calorie_hero'));
            await _ensureVisibleVertical(tester, hero);
            expect(
              find.descendant(of: hero, matching: find.text('Not met')),
              findsOneWidget,
            );
            expect(find.text('1289 kcal remaining'), findsOneWidget);
            expect(
              find.descendant(
                of: hero,
                matching: find.byIcon(Icons.check_circle_outline),
              ),
              findsNothing,
            );
            expect(
              find.bySemanticsLabel(
                'Calories consumed 611 of 1900 kilocalories, 32 percent, not met, 1289 kcal remaining.',
              ),
              findsOneWidget,
            );
            final proteinTile = find.byKey(
              const ValueKey('nutrition_macro_tile_protein'),
            );
            await _ensureVisibleVertical(tester, proteinTile);
            expect(
              find.descendant(of: proteinTile, matching: find.text('Not met')),
              findsOneWidget,
            );
            expect(find.text('50.0 g remaining'), findsOneWidget);
            final carbsTile = find.byKey(
              const ValueKey('nutrition_macro_tile_carbohydrates'),
            );
            await _ensureVisibleVertical(tester, carbsTile);
            expect(
              find.descendant(of: carbsTile, matching: find.text('Not met')),
              findsOneWidget,
            );
            expect(find.text('80.0 g remaining'), findsOneWidget);
            expect(
              find.descendant(
                of: carbsTile,
                matching: find.byIcon(Icons.check_circle_outline),
              ),
              findsNothing,
            );
            final fatTile = find.byKey(
              const ValueKey('nutrition_macro_tile_fat'),
            );
            await _ensureVisibleVertical(tester, fatTile);
            expect(
              find.descendant(of: fatTile, matching: find.text('Met')),
              findsOneWidget,
            );
            expect(find.text('15.0 g over target'), findsOneWidget);
            expect(
              find.descendant(
                of: fatTile,
                matching: find.byIcon(Icons.check_circle_outline),
              ),
              findsOneWidget,
            );
            expect(find.byIcon(Icons.warning_amber_rounded), findsNothing);
            expect(
              tester.takeException(),
              isNull,
              reason: 'unifiedNotMet width=$width dark=$dark',
            );

            // 1900/1900 kcal -> Met (no over target); protein 150/150 -> Met; carbs 0 -> Not met; fat 60/60 -> Met.
            meals.entries = [
              _entry(1, MealType.dinner, 1900, 150, carbs: 0, fat: 60),
            ];
            await tester.pumpWidget(
              _reducedMotionApp(
                MaterialApp(
                  key: ValueKey('nutrition_exact_${width}_$dark'),
                  theme: AppTheme.light,
                  darkTheme: AppTheme.dark,
                  themeMode: dark ? ThemeMode.dark : ThemeMode.light,
                  builder: (context, child) => MediaQuery(
                    data: MediaQuery.of(context)
                        .copyWith(textScaler: const TextScaler.linear(2.0)),
                    child: child ?? const SizedBox.shrink(),
                  ),
                  home: Scaffold(
                    body: _Harness(
                      meals: meals,
                      goals: goals,
                      refreshVersion: 2,
                    ),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();

            final exactHero = find.byKey(
              const ValueKey('nutrition_calorie_hero'),
            );
            await _ensureVisibleVertical(tester, exactHero);
            expect(
              find.descendant(of: exactHero, matching: find.text('Met')),
              findsOneWidget,
            );
            expect(
              find.descendant(
                of: exactHero,
                matching: find.textContaining('over target'),
              ),
              findsNothing,
            );
            final exactProteinTile = find.byKey(
              const ValueKey('nutrition_macro_tile_protein'),
            );
            await _ensureVisibleVertical(tester, exactProteinTile);
            expect(
              find.descendant(of: exactProteinTile, matching: find.text('Met')),
              findsOneWidget,
            );
            final exactCarbsTile = find.byKey(
              const ValueKey('nutrition_macro_tile_carbohydrates'),
            );
            await _ensureVisibleVertical(tester, exactCarbsTile);
            expect(
              find.descendant(
                of: exactCarbsTile,
                matching: find.text('Not met'),
              ),
              findsOneWidget,
            );
            expect(find.text('0 logged · 200.0 g remaining'), findsOneWidget);
            final exactFatTile = find.byKey(
              const ValueKey('nutrition_macro_tile_fat'),
            );
            await _ensureVisibleVertical(tester, exactFatTile);
            expect(
              find.descendant(of: exactFatTile, matching: find.text('Met')),
              findsOneWidget,
            );
            expect(
              tester.takeException(),
              isNull,
              reason: 'exact width=$width dark=$dark',
            );
          }
        }

        // Zero intake on calories, carbs, and fat stays Not met; protein above target stays Met + over target.
        tester.view.physicalSize = const Size(1024, 960);
        final zeroMeals = _Meals()
          ..entries = [_entry(2, MealType.breakfast, 0, 180, carbs: 0, fat: 0)];
        await tester.pumpWidget(_app(meals: zeroMeals, goals: goals));
        await tester.pumpAndSettle();

        expect(find.text('Not met'), findsNWidgets(3));
        expect(find.text('Met'), findsOneWidget);
        expect(find.text('0 logged · 1900 kcal remaining'), findsOneWidget);
        expect(find.text('30.0 g over target'), findsOneWidget);
        expect(find.text('0 logged · 200.0 g remaining'), findsOneWidget);
        expect(find.text('0 logged · 60.0 g remaining'), findsOneWidget);
        expect(find.textContaining('Within limit'), findsNothing);
        expect(find.text('Limit reached'), findsNothing);
        expect(find.byIcon(Icons.warning_amber_rounded), findsNothing);
        expect(tester.takeException(), isNull);
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'Daily Nutrition distinguishes no logged meals from recorded zero when goals are configured across light and dark themes',
    (tester) async {
      final goals = _Goals()
        ..saved = _goal(calories: 1900, protein: 120, carbs: 200, fat: 60);
      final semantics = tester.ensureSemantics();
      try {
        for (final dark in [false, true]) {
          await tester.pumpWidget(
            _app(meals: _Meals(), goals: goals, dark: dark),
          );
          await tester.pumpAndSettle();

          expect(find.text('No meals logged'), findsNWidgets(4));
          expect(find.text('Not met'), findsNothing);
          expect(find.text('Met'), findsNothing);
          expect(find.textContaining('0 logged'), findsNothing);
          expect(find.textContaining('remaining'), findsNothing);
          expect(find.textContaining('over target'), findsNothing);
          expect(find.byIcon(Icons.check_circle_outline), findsNothing);
          expect(find.textContaining('null'), findsNothing);
          expect(
            find.byKey(const ValueKey('nutrition_calorie_goal_badge')),
            findsNothing,
          );
          expect(find.textContaining('% of goal'), findsNothing);

          expect(find.byType(LinearProgressIndicator), findsNothing);
          expect(find.textContaining('0%'), findsNothing);

          final calorieBar = find.byKey(
            const ValueKey('nutrition_calories_progress_bar'),
          );
          expect(tester.widget(calorieBar), isA<Container>());
          expect(
            tester.getSemantics(calorieBar).label,
            contains('No meals logged.'),
          );
          for (final macroKey in const [
            ValueKey('nutrition_macro_progress_protein'),
            ValueKey('nutrition_macro_progress_carbohydrates'),
            ValueKey('nutrition_macro_progress_fat'),
          ]) {
            final macroBar = find.byKey(macroKey);
            await _ensureVisibleVertical(tester, macroBar);
            expect(tester.widget(macroBar), isA<Container>());
            expect(
              tester.getSemantics(macroBar).label,
              contains('No meals logged.'),
            );
          }
          expect(tester.takeException(), isNull);

          // Logged entry with recorded zero intake IS evaluated and renders determinate bars.
          final zeroMeals = _Meals()
            ..entries = [_entry(0, MealType.breakfast, 0, 0, carbs: 0, fat: 0)];
          await tester.pumpWidget(
            KeyedSubtree(
              key: ValueKey('recorded_zero_$dark'),
              child: _app(meals: zeroMeals, goals: goals, dark: dark),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('Not met'), findsNWidgets(4));
          expect(find.text('No meals logged'), findsNothing);
          await _ensureVisibleVertical(
            tester,
            find.byKey(const ValueKey('nutrition_calories_progress_bar')),
          );
          expect(
            tester
                .widget<LinearProgressIndicator>(
                  find.byKey(const ValueKey('nutrition_calories_progress_bar')),
                )
                .value,
            0.0,
          );
          expect(find.byType(LinearProgressIndicator), findsNWidgets(4));
          expect(tester.takeException(), isNull);
        }
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'calorie goal badge omits unevaluated empty days, preserves missing-goal copy, and renders evaluated percentages cleanly',
    (tester) async {
      final meals = _Meals();
      final configuredGoals = _Goals()..saved = _goal(calories: 2000);

      // Configured goal with zero entries never shows "null% of goal" or any percentage badge.
      await tester.pumpWidget(
        KeyedSubtree(
          key: const ValueKey('badge_empty_with_goal'),
          child: _app(meals: meals, goals: configuredGoals),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('2000 kcal daily goal'), findsOneWidget);
      expect(find.text('No meals logged'), findsOneWidget);
      expect(find.textContaining('null'), findsNothing);
      expect(find.textContaining('% of goal'), findsNothing);
      expect(
        find.byKey(const ValueKey('nutrition_calorie_goal_badge')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);

      // Unset calorie goal preserves existing missing-goal state without any badge.
      await tester.pumpWidget(
        KeyedSubtree(
          key: const ValueKey('badge_missing_goal'),
          child: _app(meals: meals, goals: _Goals()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('No daily goal set'), findsOneWidget);
      expect(
        find.text('Set a daily goal to see your remaining calories.'),
        findsOneWidget,
      );
      expect(find.textContaining('null'), findsNothing);
      expect(
        find.byKey(const ValueKey('nutrition_calorie_goal_badge')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);

      // Logged meals below target show evaluated Not met badge and percentage.
      meals.entries = [_entry(0, MealType.lunch, 1200, 40)];
      await tester.pumpWidget(
        KeyedSubtree(
          key: const ValueKey('badge_logged_not_met'),
          child: _app(meals: meals, goals: configuredGoals),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('nutrition_calorie_goal_badge')),
        findsOneWidget,
      );
      expect(find.text('60% of goal'), findsOneWidget);
      expect(find.text('Not met'), findsOneWidget);
      expect(find.text('800 kcal remaining'), findsOneWidget);
      expect(find.textContaining('null'), findsNothing);
      expect(tester.takeException(), isNull);

      // Logged meals above target preserve Met badge and over-target messaging.
      meals.entries = [_entry(1, MealType.dinner, 2400, 60)];
      await tester.pumpWidget(
        KeyedSubtree(
          key: const ValueKey('badge_logged_met'),
          child: _app(meals: meals, goals: configuredGoals),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('nutrition_calorie_goal_badge')),
        findsOneWidget,
      );
      expect(find.text('120% of goal'), findsOneWidget);
      expect(find.text('Met'), findsOneWidget);
      expect(find.text('400 kcal over target'), findsOneWidget);
      expect(find.textContaining('null'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Meal breakdown subtitle uses singular/plural entry grammar and formats meal calories with _formatDisplayNumber',
    (tester) async {
      final goals = _Goals()..saved = _goal(calories: 100000);

      // Zero entries -> omit empty Meal breakdown section in favor of empty-meals card.
      await tester.pumpWidget(
        KeyedSubtree(
          key: const ValueKey('breakdown_zero'),
          child: _app(meals: _Meals(), goals: goals),
        ),
      );
      await tester.pumpAndSettle();
      await _ensureVisibleVertical(
        tester,
        find.text('No meals logged for this date'),
      );
      expect(find.text('No meals logged for this date'), findsOneWidget);
      expect(
        find.text(
          'Log a meal to start tracking calories and macros for this day.',
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('daily_nutrition_empty_log_meal')),
        findsOneWidget,
      );
      expect(find.text('Meal breakdown'), findsNothing);
      expect(find.text('0 entries across your day'), findsNothing);
      expect(find.text('Breakfast'), findsNothing);
      expect(find.text('View meals and log food'), findsNothing);
      expect(tester.takeException(), isNull);

      // One entry -> singular "1 entry across your day" and grouped 5-digit meal calories.
      final oneMeal = _Meals()
        ..entries = [_entry(0, MealType.lunch, 12500, 100)];
      await tester.pumpWidget(
        KeyedSubtree(
          key: const ValueKey('breakdown_one'),
          child: _app(meals: oneMeal, goals: goals),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('12,500 / 100,000 kcal'), findsOneWidget);
      await _ensureVisibleVertical(
        tester,
        find.text('1 entry across your day'),
      );
      expect(find.text('1 entry across your day'), findsOneWidget);
      expect(find.text('1 entries across your day'), findsNothing);
      await _ensureVisibleVertical(tester, find.text('12,500 kcal'));
      expect(find.text('12,500 kcal'), findsOneWidget);
      expect(find.text('12500 kcal'), findsNothing);
      expect(tester.takeException(), isNull);

      // Multiple entries -> plural "2 entries across your day" and consistent calorie formatting.
      final twoMeals = _Meals()
        ..entries = [
          _entry(1, MealType.breakfast, 402, 20),
          _entry(2, MealType.lunch, 12500, 100),
        ];
      await tester.pumpWidget(
        KeyedSubtree(
          key: const ValueKey('breakdown_two'),
          child: _app(meals: twoMeals, goals: goals),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('12,902 / 100,000 kcal'), findsOneWidget);
      await _ensureVisibleVertical(
        tester,
        find.text('2 entries across your day'),
      );
      expect(find.text('2 entries across your day'), findsOneWidget);
      await _ensureVisibleVertical(tester, find.text('402 kcal'));
      expect(find.text('402 kcal'), findsOneWidget);
      await _ensureVisibleVertical(tester, find.text('12,500 kcal'));
      expect(find.text('12,500 kcal'), findsOneWidget);
      expect(find.text('12500 kcal'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  test('localCalendarDate and stepsCalendarDate preserve calendar dates across zones, leap day, and DST boundaries', () {
    final samples = [
      DateTime.utc(2026, 12, 26),
      DateTime(2026, 12, 26, 23, 59, 59),
      DateTime.utc(2024, 2, 29),
      DateTime(2026, 3, 8, 1, 30),
      DateTime(2026, 11, 1, 23, 45),
    ];
    for (final sample in samples) {
      final local = localCalendarDate(sample);
      final carrier = stepsCalendarDate(local);
      expect(local.isUtc, isFalse);
      expect(carrier.isUtc, isTrue);
      expect(local.year, sample.year);
      expect(local.month, sample.month);
      expect(local.day, sample.day);
      expect(carrier.year, sample.year);
      expect(carrier.month, sample.month);
      expect(carrier.day, sample.day);
    }
    expect(
      () => localCalendarDate(DateTime.utc(99, 12, 31)),
      throwsA(isA<DailyStepsValidationException>()),
    );
  });

  testWidgets(
    'NutritionPage rolls over selected date on resume and refresh only when viewing previous today',
    (tester) async {
      var now = DateTime(2026, 12, 26, 23, 55);
      final meals = _Meals();
      final goals = _Goals();

      Widget buildPage(int refreshVersion) => _reducedMotionApp(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: NutritionPage(
              refreshVersion: refreshVersion,
              repository: const _FakeFoodsRepository(),
              mealRepository: meals,
              nutritionGoalsRepository: goals,
              clock: () => now,
            ),
          ),
        ),
      );

      await tester.pumpWidget(buildPage(0));
      await tester.pumpAndSettle();

      final localizations = MaterialLocalizations.of(
        tester.element(find.byType(DailyNutritionDashboardPage)),
      );
      expect(find.text('Today'), findsOneWidget);
      expect(
        find.text(localizations.formatMediumDate(DateTime(2026, 12, 26))),
        findsOneWidget,
      );

      // Resume before midnight does not trigger a spurious reload or date shift.
      final requestsBeforeSameDayResume = meals.requests;
      now = DateTime(2026, 12, 26, 23, 59);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(meals.requests, requestsBeforeSameDayResume);
      expect(
        find.text(localizations.formatMediumDate(DateTime(2026, 12, 26))),
        findsOneWidget,
      );

      // Resume after midnight advances selected date when viewing previous today.
      now = DateTime(2026, 12, 27, 0, 5);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Today'), findsOneWidget);
      expect(
        find.text(localizations.formatMediumDate(DateTime(2026, 12, 27))),
        findsOneWidget,
      );

      // Refresh notification after another rollover also advances previous today.
      now = DateTime(2026, 12, 28, 0, 10);
      await tester.pumpWidget(buildPage(1));
      await tester.pumpAndSettle();
      expect(find.text('Today'), findsOneWidget);
      expect(
        find.text(localizations.formatMediumDate(DateTime(2026, 12, 28))),
        findsOneWidget,
      );

      // Explicitly selected historical date is preserved across midnight rollover.
      await tester.tap(find.byKey(const Key('daily_nutrition_previous_day')));
      await tester.pumpAndSettle();
      expect(find.text('Selected date'), findsOneWidget);
      expect(
        find.text(localizations.formatMediumDate(DateTime(2026, 12, 27))),
        findsOneWidget,
      );

      now = DateTime(2026, 12, 29, 0, 5);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      await tester.pumpWidget(buildPage(2));
      await tester.pumpAndSettle();
      expect(find.text('Selected date'), findsOneWidget);
      expect(
        find.text(localizations.formatMediumDate(DateTime(2026, 12, 27))),
        findsOneWidget,
      );
      expect(
        find.text(localizations.formatMediumDate(DateTime(2026, 12, 29))),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'DailyNutritionDashboardPage and DailyMealsPage normalize showDatePicker bounds and returned dates',
    (tester) async {
      DateTime lateEveningClock() => DateTime(2026, 12, 26, 23, 55);
      DateTime? dashboardPicked;

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: DailyNutritionDashboardPage(
                date: DateTime.utc(2026, 12, 24),
                onDateChanged: (value) => dashboardPicked = value,
                mealRepository: _Meals(),
                goalsRepository: _Goals(),
                onViewMeals: () {},
                clock: lateEveningClock,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('daily_nutrition_choose_date')));
      await tester.pumpAndSettle();
      final dashboardPicker = tester.widget<CalendarDatePicker>(
        find.byType(CalendarDatePicker),
      );
      final dashboardInitialDate = dashboardPicker.initialDate;
      expect(dashboardInitialDate, isNotNull);
      expect(dashboardInitialDate, DateTime(2026, 12, 24));
      expect(dashboardInitialDate?.isUtc, isFalse);
      expect(dashboardPicker.firstDate, DateTime(1900, 1, 1));
      expect(dashboardPicker.firstDate.isUtc, isFalse);
      expect(dashboardPicker.lastDate, DateTime(2026, 12, 26));
      expect(dashboardPicker.lastDate.isUtc, isFalse);

      await tester.tap(find.text('20'));
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(dashboardPicked, DateTime.utc(2026, 12, 20));
      expect(dashboardPicked!.isUtc, isTrue);

      DateTime? mealsPicked;
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            key: const ValueKey('meals_picker_test'),
            theme: AppTheme.light,
            home: Scaffold(
              body: DailyMealsPage(
                date: DateTime.utc(2026, 12, 24),
                onDateChanged: (value) => mealsPicked = value,
                repository: _Meals(),
                foodRepository: const _FakeFoodsRepository(),
                clock: lateEveningClock,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('daily_meals_choose_date')));
      await tester.pumpAndSettle();
      final mealsPicker = tester.widget<CalendarDatePicker>(
        find.byType(CalendarDatePicker),
      );
      final mealsInitialDate = mealsPicker.initialDate;
      expect(mealsInitialDate, isNotNull);
      expect(mealsInitialDate, DateTime(2026, 12, 24));
      expect(mealsInitialDate?.isUtc, isFalse);
      expect(mealsPicker.firstDate, DateTime(1900, 1, 1));
      expect(mealsPicker.firstDate.isUtc, isFalse);
      expect(mealsPicker.lastDate, DateTime(2026, 12, 26));
      expect(mealsPicker.lastDate.isUtc, isFalse);

      await tester.tap(find.text('19'));
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(mealsPicked, DateTime.utc(2026, 12, 19));
      expect(mealsPicked!.isUtc, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'switching to a date whose load fails surfaces error and retry recovers without leaking stale totals',
    (tester) async {
      final yesterday = _today().subtract(const Duration(days: 1));
      final meals = _FailOnceDateMeals(failingDate: yesterday)
        ..entries = [
          _entry(0, MealType.breakfast, 1200, 60),
          _entry(1, MealType.lunch, 500, 30, date: yesterday),
        ];
      final goals = _Goals()..saved = _goal(calories: 2000);

      await tester.pumpWidget(_app(meals: meals, goals: goals));
      await tester.pumpAndSettle();
      expect(find.text('1200 / 2000 kcal'), findsOneWidget);

      await tester.tap(find.byKey(const Key('daily_nutrition_previous_day')));
      await tester.pumpAndSettle();
      expect(find.text('Meal data is unavailable'), findsOneWidget);
      expect(find.text('1200 / 2000 kcal'), findsNothing);

      await tester.tap(find.byTooltip('Retry loading nutrition data'));
      await tester.pumpAndSettle();
      expect(find.text('Meal data is unavailable'), findsNothing);
      expect(find.text('500 / 2000 kcal'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'empty day retains primary Log a meal navigation while omitting empty breakdown and duplicate bottom CTA',
    (tester) async {
      var viewMealsTaps = 0;
      final meals = _Meals();
      final goals = _Goals()..saved = _goal(calories: 2000);

      await tester.pumpWidget(
        _app(meals: meals, goals: goals, onViewMeals: () => viewMealsTaps++),
      );
      await tester.pumpAndSettle();

      final logMealButton = find.byKey(
        const Key('daily_nutrition_empty_log_meal'),
      );
      await _ensureVisibleVertical(tester, logMealButton);
      expect(logMealButton, findsOneWidget);
      expect(find.text('No meals logged for this date'), findsOneWidget);
      expect(find.text('Meal breakdown'), findsNothing);
      expect(find.text('Breakfast'), findsNothing);
      expect(find.text('Lunch'), findsNothing);
      expect(find.text('Dinner'), findsNothing);
      expect(find.text('Snacks'), findsNothing);
      expect(find.text('0 entries'), findsNothing);
      expect(find.text('View meals and log food'), findsNothing);

      await tester.tap(logMealButton);
      await tester.pumpAndSettle();
      expect(viewMealsTaps, 1);

      // Logged day restores Meal breakdown and bottom CTA navigation.
      meals.entries = [_entry(0, MealType.breakfast, 420, 25)];
      await tester.pumpWidget(
        _app(
          meals: meals,
          goals: goals,
          onViewMeals: () => viewMealsTaps++,
          refreshVersion: 1,
        ),
      );
      await tester.pumpAndSettle();

      await _ensureVisibleVertical(tester, find.text('Meal breakdown'));
      expect(find.text('1 entry across your day'), findsOneWidget);
      expect(find.text('Breakfast'), findsOneWidget);
      expect(find.text('No meals logged for this date'), findsNothing);
      final viewMealsButton = find.text('View meals and log food');
      await _ensureVisibleVertical(tester, viewMealsButton);
      await tester.tap(viewMealsButton);
      await tester.pumpAndSettle();
      expect(viewMealsTaps, 2);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'editing goals refreshes dashboard only after a saved result and ignores cancel, discard, and obsolete repositories',
    (tester) async {
      final meals = _Meals();
      final goals = _Goals();

      await tester.pumpWidget(_app(meals: meals, goals: goals));
      await tester.pumpAndSettle();
      expect(find.text('Set daily goals'), findsOneWidget);

      // Back without edits returns null and does not trigger a dashboard reload.
      await tester.tap(find.byKey(const Key('daily_nutrition_goals_action')));
      await tester.pumpAndSettle();
      final loadsAfterCancelOpen = goals.loadCalls;
      final mealRequestsAfterCancelOpen = meals.requests;
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(goals.loadCalls, loadsAfterCancelOpen);
      expect(meals.requests, mealRequestsAfterCancelOpen);

      // Saving returns NutritionGoals and refreshes the dashboard to show the new target.
      await tester.tap(find.byKey(const Key('daily_nutrition_goals_action')));
      await tester.pumpAndSettle();
      final loadsAfterSaveOpen = goals.loadCalls;
      final mealRequestsAfterSaveOpen = meals.requests;
      await _enterTextVisible(
        tester,
        find.byKey(const Key('nutrition_goals_calories_field')),
        '2100',
      );
      await _tapVisible(
        tester,
        find.byKey(const Key('nutrition_goals_save_button')),
      );
      await tester.pumpAndSettle();
      expect(goals.loadCalls, loadsAfterSaveOpen + 1);
      expect(meals.requests, mealRequestsAfterSaveOpen + 1);
      expect(find.text('0 / 2100 kcal'), findsOneWidget);
      expect(find.text('2100 kcal daily goal'), findsOneWidget);
      expect(find.text('Edit daily goals'), findsOneWidget);

      // Unsaved edits discarded via Back confirmation return null and do not reload.
      await tester.tap(find.byKey(const Key('daily_nutrition_goals_action')));
      await tester.pumpAndSettle();
      final loadsAfterDiscardOpen = goals.loadCalls;
      final mealRequestsAfterDiscardOpen = meals.requests;
      await _enterTextVisible(
        tester,
        find.byKey(const Key('nutrition_goals_calories_field')),
        '2400',
      );
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('Discard changes?'), findsOneWidget);
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      expect(goals.loadCalls, loadsAfterDiscardOpen);
      expect(meals.requests, mealRequestsAfterDiscardOpen);
      expect(find.text('2100 kcal daily goal'), findsOneWidget);

      // A late save result from a replaced repository does not reload the new repository.
      final staleGoals = _Goals()..blockSave = Completer<void>();
      final replacementGoals = _Goals();
      await tester.pumpWidget(_app(meals: meals, goals: staleGoals));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('daily_nutrition_goals_action')));
      await tester.pumpAndSettle();
      await _enterTextVisible(
        tester,
        find.byKey(const Key('nutrition_goals_calories_field')),
        '1800',
      );
      await _tapVisible(
        tester,
        find.byKey(const Key('nutrition_goals_save_button')),
      );
      await tester.pump();
      expect(staleGoals.saveCalls, 1);

      await tester.pumpWidget(_app(meals: meals, goals: replacementGoals));
      await tester.pump();
      final replacementLoadsAfterSwap = replacementGoals.loadCalls;
      final mealRequestsAfterSwap = meals.requests;

      staleGoals.blockSave!.complete();
      await tester.pumpAndSettle();
      expect(replacementGoals.loadCalls, replacementLoadsAfterSwap);
      expect(meals.requests, mealRequestsAfterSwap);
      expect(find.text('Set daily goals'), findsOneWidget);
      expect(find.text('1800 kcal daily goal'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Overview cards use shared AppCard while Meal breakdown preserves Clip.antiAlias Card',
    (tester) async {
      final meals = _Meals()
        ..entries = [
          _entry(0, MealType.breakfast, 420, 24, carbs: 48, fat: 14),
        ];
      final goals = _Goals()..failLoad = true;

      await tester.pumpWidget(_app(meals: meals, goals: goals));
      await tester.pumpAndSettle();

      // Date card and goals error card sit at the top and are backed by AppCard.
      expect(
        tester.widget<AppCard>(
          find.byKey(const Key('daily_nutrition_date_card')),
        ),
        isA<AppCard>(),
      );
      final errorAppCard = tester.widget<AppCard>(
        find
            .ancestor(
              of: find.text('Daily goals could not be loaded'),
              matching: find.byType(AppCard),
            )
            .first,
      );
      expect(
        errorAppCard.color,
        Theme.of(tester.element(find.byType(DailyNutritionDashboardPage)))
            .colorScheme
            .errorContainer,
      );

      // Scroll macro tiles into view (pushed below cacheExtent by the goals error card at 800x600).
      for (final tileId in const ['protein', 'carbohydrates', 'fat']) {
        final tileFinder = find.byKey(ValueKey('nutrition_macro_tile_$tileId'));
        await _ensureVisibleVertical(tester, tileFinder);
        expect(tester.widget<AppCard>(tileFinder), isA<AppCard>());
      }

      // Meal breakdown keeps raw Card with Clip.antiAlias for InkWell clipping.
      await _ensureVisibleVertical(tester, find.text('Breakfast'));
      final breakdownCard = tester.widget<Card>(
        find
            .ancestor(of: find.text('Breakfast'), matching: find.byType(Card))
            .first,
      );
      expect(breakdownCard.clipBehavior, Clip.antiAlias);
      expect(
        find.ancestor(
          of: find.text('Breakfast'),
          matching: find.byType(AppCard),
        ),
        findsNothing,
      );

      // Empty meals card uses shared AppCard with preserved key and action.
      await tester.pumpWidget(
        KeyedSubtree(
          key: const ValueKey('overview_empty_card_surface'),
          child: _app(
            meals: _Meals(),
            goals: _Goals()..saved = _goal(calories: 2000),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _ensureVisibleVertical(
        tester,
        find.byKey(const Key('daily_nutrition_empty_meals_card')),
      );
      expect(
        tester.widget<AppCard>(
          find.byKey(const Key('daily_nutrition_empty_meals_card')),
        ),
        isA<AppCard>(),
      );
      expect(
        find.byKey(const Key('daily_nutrition_empty_log_meal')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'date summary exposes a single heading semantic label and keeps date controls independently accessible',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        await tester.pumpWidget(_app(meals: _Meals(), goals: _Goals()));
        await tester.pumpAndSettle();

        final localizations = MaterialLocalizations.of(
          tester.element(find.byType(DailyNutritionDashboardPage)),
        );
        final todayFormatted = localizations.formatMediumDate(_today());
        final summaryNode = tester.getSemantics(
          find.byKey(const Key('daily_nutrition_date_summary')),
        );
        expect(summaryNode.flagsCollection.isHeader, isTrue);
        expect(summaryNode.label, 'Today, $todayFormatted');

        // Date controls remain independently accessible.
        expect(
          find.byKey(const Key('daily_nutrition_previous_day')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('daily_nutrition_choose_date')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('daily_nutrition_next_day')),
          findsOneWidget,
        );

        // Selecting a historical date updates heading label cleanly without duplicate text.
        await tester.tap(find.byKey(const Key('daily_nutrition_previous_day')));
        await tester.pumpAndSettle();
        final yesterdayFormatted = localizations.formatMediumDate(
          _today().subtract(const Duration(days: 1)),
        );
        final historicalNode = tester.getSemantics(
          find.byKey(const Key('daily_nutrition_date_summary')),
        );
        expect(historicalNode.flagsCollection.isHeader, isTrue);
        expect(historicalNode.label, '$yesterdayFormatted, selected date');
        expect(tester.takeException(), isNull);
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'Overview horizontal gutter adapts between 16 px below 600 px and 24 px at 600 px and above',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1;

      for (final entry in const [
        (width: 320.0, expectedGutter: AppSpacing.md),
        (width: 390.0, expectedGutter: AppSpacing.md),
        (width: 600.0, expectedGutter: AppSpacing.lg),
        (width: 800.0, expectedGutter: AppSpacing.lg),
      ]) {
        tester.view.physicalSize = Size(entry.width, 900);
        await tester.pumpWidget(
          _app(meals: _Meals(), goals: _Goals()..saved = _goal(calories: 2000)),
        );
        await tester.pumpAndSettle();

        final cardRect = tester.getRect(
          find.byKey(const Key('daily_nutrition_date_card')),
        );
        expect(
          cardRect.left,
          closeTo(entry.expectedGutter, 0.5),
          reason: 'left width=${entry.width}',
        );
        expect(
          entry.width - cardRect.right,
          closeTo(entry.expectedGutter, 0.5),
          reason: 'right width=${entry.width}',
        );
        expect(tester.takeException(), isNull, reason: 'width=${entry.width}');
      }

      // 320 px at 2.0x text scale renders cleanly with 16 px gutter.
      tester.view.physicalSize = const Size(320, 900);
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
          child: KeyedSubtree(
            key: const ValueKey('gutter_320_2x'),
            child: _app(
              meals: _Meals(),
              goals: _Goals()..saved = _goal(calories: 2000, protein: 120),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final narrowCardRect = tester.getRect(
        find.byKey(const Key('daily_nutrition_date_card')),
      );
      expect(narrowCardRect.left, closeTo(AppSpacing.md, 0.5));
      expect(320 - narrowCardRect.right, closeTo(AppSpacing.md, 0.5));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    '600 px macro grid falls back to 1 column at 1.5x text scale and mirrors 2-column placeholder during date switch',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(600, 1000);

      final pendingSwitch = Completer<void>();
      final meals = _BlockSecondDateMeals(blocker: pendingSwitch)
        ..entries = [_entry(0, MealType.lunch, 500, 45, carbs: 60, fat: 15)];
      final goals = _Goals()
        ..saved = _goal(calories: 2000, protein: 120, carbs: 240, fat: 70);

      await tester.pumpWidget(_app(meals: meals, goals: goals));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('nutrition_macro_grid_two_column')),
        findsOneWidget,
      );

      // Date switch placeholder matches 2-column layout at 600 px.
      await tester.tap(find.byKey(const Key('daily_nutrition_previous_day')));
      await tester.pump();
      expect(
        find.byKey(
          const ValueKey('nutrition_macro_placeholder_grid_two_column'),
        ),
        findsOneWidget,
      );
      pendingSwitch.complete();
      await tester.pumpAndSettle();

      // At 1.5x text scale, 600 px drops back cleanly to 1 column.
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
          child: KeyedSubtree(
            key: const ValueKey('macro_600_1_5x'),
            child: _app(meals: _Meals()..entries = meals.entries, goals: goals),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('nutrition_macro_grid_column')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('nutrition_macro_grid_two_column')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'daily goals action clarifies account-wide scope via tooltip and semantic hint without changing concise labels',
    (tester) async {
      final goals = _Goals();
      await tester.pumpWidget(_app(meals: _Meals(), goals: goals));
      await tester.pumpAndSettle();

      final buttonFinder = find.byKey(
        const Key('daily_nutrition_goals_action'),
      );
      expect(find.text('Set daily goals'), findsOneWidget);

      final goalSemanticsWidget = tester.widget<Semantics>(
        find
            .ancestor(
              of: buttonFinder,
              matching: find.byWidgetPredicate(
                (w) =>
                    w is Semantics &&
                    w.properties.hint ==
                        'Account-level targets that apply to every day',
              ),
            )
            .first,
      );
      expect(
        goalSemanticsWidget.properties.hint,
        'Account-level targets that apply to every day',
      );
      final tooltipWidget = tester.widget<Tooltip>(
        find.ancestor(of: buttonFinder, matching: find.byType(Tooltip)).first,
      );
      expect(tooltipWidget.message, 'Daily goals apply to every day');
      expect(tooltipWidget.excludeFromSemantics, isTrue);

      goals.saved = _goal(calories: 2000);
      await tester.pumpWidget(
        _app(meals: _Meals(), goals: goals, refreshVersion: 1),
      );
      await tester.pumpAndSettle();
      expect(find.text('Edit daily goals'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Overview empty-day Log a meal CTA switches NutritionPage to Meals and stays hidden during loading and date switching',
    (tester) async {
      final pendingDateSwitch = Completer<void>();
      final goals = _Goals()..blockLoad = Completer<void>();
      final meals = _BlockSecondDateMeals(blocker: pendingDateSwitch);

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: NutritionPage(
                repository: const _FakeFoodsRepository(),
                mealRepository: meals,
                nutritionGoalsRepository: goals,
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // Hidden during initial load.
      expect(
        find.byKey(const Key('daily_nutrition_empty_meals_card')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('daily_nutrition_empty_log_meal')),
        findsNothing,
      );

      goals.blockLoad!.complete();
      await tester.pumpAndSettle();

      // Visible on a successfully loaded empty date.
      final emptyCard = find.byKey(
        const Key('daily_nutrition_empty_meals_card'),
      );
      final logMealButton = find.byKey(
        const Key('daily_nutrition_empty_log_meal'),
      );
      await _ensureVisibleVertical(tester, logMealButton);
      expect(emptyCard, findsOneWidget);
      expect(find.text('No meals logged for this date'), findsOneWidget);
      expect(
        find.text(
          'Log a meal to start tracking calories and macros for this day.',
        ),
        findsOneWidget,
      );

      // Hidden while switching to another date whose meals load is in flight.
      // Line 3763 scrolled down to the bottom empty-state card, which can
      // evict the date card above the ListView cache extent; scroll back up
      // before invoking _tapVisible (whose helper only scrolls downward).
      final previousDayButton = find.byKey(
        const Key('daily_nutrition_previous_day'),
      );
      if (previousDayButton.evaluate().isEmpty) {
        final verticalScrollables = find
            .byWidgetPredicate(
              (widget) => widget is Scrollable && widget.axis == Axis.vertical,
            )
            .hitTestable();
        if (verticalScrollables.evaluate().isNotEmpty) {
          await tester.scrollUntilVisible(
            previousDayButton,
            -200,
            scrollable: verticalScrollables.last,
          );
        }
      }
      await _tapVisible(tester, previousDayButton);
      await tester.pump();
      expect(emptyCard, findsNothing);
      expect(logMealButton, findsNothing);

      pendingDateSwitch.complete();
      await tester.pumpAndSettle();

      // Shown again once the historical empty date completes, and switches to Meals.
      await _ensureVisibleVertical(tester, logMealButton);
      expect(find.text('No meals logged for this date'), findsOneWidget);
      await tester.tap(logMealButton);
      await tester.pumpAndSettle();
      expect(find.byType(DailyMealsPage), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}

Widget _reducedMotionApp(Widget app) => FitTrackMotionScope(
  config: const FitTrackMotionConfig(reducedMotion: true),
  child: app,
);

Widget _app({
  required _Meals meals,
  required _Goals goals,
  VoidCallback? onViewMeals,
  bool dark = false,
  int refreshVersion = 0,
}) => _reducedMotionApp(
  MaterialApp(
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

class _FakeFoodsRepository implements FoodRepository {
  const _FakeFoodsRepository();

  static final List<FoodItem> _foods = List.generate(
    10,
    (index) => FoodItem(
      id: '123e4567-e89b-42d3-a456-${(index + 200).toString().padLeft(12, '0')}',
      englishName: 'Saved food ${index + 1}',
      category: FoodCategory.ingredients,
      description: 'Custom food fixture ${index + 1}.',
      nutrition: FoodNutrition(
        caloriesKcal: 100 + index * 10,
        proteinG: 5,
        carbohydratesG: 15,
        fatG: 3,
      ),
      servings: const [],
      isBuiltIn: false,
      ownerUserId: _owner,
      aliases: const ['saved'],
      provenance: FoodProvenance(
        sourceName: 'User provided',
        sourceReference: 'Custom food entry',
        quality: FoodDataQuality.userProvided,
        notes: 'Not independently verified.',
      ),
      createdAt: DateTime.utc(2026, 12, 18),
      updatedAt: DateTime.utc(2026, 12, 18),
    ),
  );

  @override
  Future<FoodPage> browse({
    String query = '',
    int offset = 0,
    int limit = 30,
  }) async {
    final term = query.trim().toLowerCase();
    final matching = _foods
        .where(
          (food) =>
              term.isEmpty ||
              food.englishName.toLowerCase().contains(term) ||
              food.aliases.any((alias) => alias.toLowerCase().contains(term)),
        )
        .toList();
    return FoodPage(
      foods: matching.skip(offset).take(limit).toList(),
      totalCount: matching.length,
      offset: offset,
    );
  }

  @override
  Future<FoodItem?> getById(String id) async =>
      _foods.where((food) => food.id == id).firstOrNull;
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

class _ThrowingMeals extends _Meals {
  @override
  Future<MealRepositoryResult<List<MealEntry>>> listHistory({
    required DateTime from,
    required DateTime through,
    MealType? mealType,
    MealEntry? before,
    int limit = 30,
  }) async => throw StateError('unexpected meals error');
}

class _ThrowingGoals extends _Goals {
  @override
  Future<NutritionGoalsResult<NutritionGoals?>> loadCurrent() async =>
      throw StateError('unexpected goals error');
}

class _FailOnceDateMeals extends _Meals {
  _FailOnceDateMeals({required this.failingDate});
  final DateTime failingDate;
  bool _failed = false;

  @override
  Future<MealRepositoryResult<List<MealEntry>>> listHistory({
    required DateTime from,
    required DateTime through,
    MealType? mealType,
    MealEntry? before,
    int limit = 30,
  }) async {
    if (!_failed &&
        from.year == failingDate.year &&
        from.month == failingDate.month &&
        from.day == failingDate.day) {
      _failed = true;
      return const MealRepositoryFailure(MealRepositoryFailureKind.unavailable);
    }
    return super.listHistory(
      from: from,
      through: through,
      mealType: mealType,
      before: before,
      limit: limit,
    );
  }
}

class _BlockSecondDateMeals extends _Meals {
  _BlockSecondDateMeals({required this.blocker});
  final Completer<void> blocker;
  int _calls = 0;

  @override
  Future<MealRepositoryResult<List<MealEntry>>> listHistory({
    required DateTime from,
    required DateTime through,
    MealType? mealType,
    MealEntry? before,
    int limit = 30,
  }) async {
    _calls++;
    if (_calls == 2) await blocker.future;
    return super.listHistory(
      from: from,
      through: through,
      mealType: mealType,
      before: before,
      limit: limit,
    );
  }
}

class _Goals implements NutritionGoalsRepository {
  NutritionGoals? saved;
  bool failLoad = false;
  bool failNextSave = false;
  Completer<void>? blockLoad;
  Completer<void>? blockSave;
  int loadCalls = 0;
  int saveCalls = 0;
  @override
  String? get currentUserId => _owner;
  @override
  Future<NutritionGoalsResult<NutritionGoals?>> loadCurrent() async {
    loadCalls++;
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
  double carbs = 50,
  double fat = 3,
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
      carbohydratesG: carbs,
      fatG: fat,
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

Future<void> _ensureVisibleVertical(WidgetTester tester, Finder finder) async {
  await tester.pumpAndSettle();
  if (finder.evaluate().isEmpty) {
    final verticalScrollables = find
        .byWidgetPredicate(
          (widget) => widget is Scrollable && widget.axis == Axis.vertical,
        )
        .hitTestable();
    if (verticalScrollables.evaluate().isNotEmpty) {
      await tester.scrollUntilVisible(
        finder,
        200,
        scrollable: verticalScrollables.last,
      );
    }
  }
  expect(finder, findsOneWidget);
  final targetElement = tester.element(finder);
  final targetObject = targetElement.renderObject;
  if (targetObject != null) {
    var revealObject = targetObject;
    targetElement.visitAncestorElements((ancestor) {
      if (ancestor is StatefulElement && ancestor.state is ScrollableState) {
        final scrollableState = ancestor.state as ScrollableState;
        if (scrollableState.widget.axis == Axis.vertical) {
          scrollableState.position.ensureVisible(
            revealObject,
            alignment: 0.5,
            duration: Duration.zero,
          );
          final scrollableObject = ancestor.renderObject;
          if (scrollableObject != null) {
            revealObject = scrollableObject;
          }
        }
      }
      return true;
    });
  }
  await tester.pumpAndSettle();
  expect(finder, findsOneWidget);
}

Future<void> _enterTextVisible(
  WidgetTester tester,
  Finder field,
  String text,
) async {
  await _ensureVisibleVertical(tester, field);
  expect(field.hitTestable(), findsOneWidget);
  await tester.enterText(field, text);
  await tester.pumpAndSettle();
}

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await _ensureVisibleVertical(tester, finder);
  expect(finder.hitTestable(), findsOneWidget);
  await tester.tap(finder);
}
