import 'package:fittrack/core/constants/app_spacing.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_semantic_colors.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/progress/domain/goal_completion_analytics.dart';
import 'package:fittrack/features/progress/domain/progress_analytics_range.dart';
import 'package:fittrack/features/progress/presentation/progress_goal_completion_section.dart';
import 'package:fittrack/shared/widgets/app_card.dart';
import 'package:fittrack/shared/widgets/section_header.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'daily targets show eligible-day rates and current-target caveat',
    (tester) async {
      final today = DateTime.now();
      final date = DateTime.utc(today.year, today.month, today.day);
      await tester.pumpWidget(
        _app(
          nutrition: _nutrition(
            targets: {
              DailyProgressGoalMetric.calories: 2000,
              DailyProgressGoalMetric.protein: 100,
              DailyProgressGoalMetric.carbohydrates: null,
              DailyProgressGoalMetric.fat: null,
            },
            days: {
              DailyProgressGoalMetric.calories: [
                DailyGoalObservation(date: date, actual: 2200),
                DailyGoalObservation(
                  date: date.subtract(const Duration(days: 2)),
                  actual: 0,
                ),
              ],
              DailyProgressGoalMetric.protein: [
                DailyGoalObservation(date: date, actual: 80),
              ],
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('30 days vs current targets'),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('goal_completion_overview_note')),
        findsOneWidget,
      );
      expect(
        find.text(
          'Adherence measures how often recorded days met their goals. Days without recorded data are excluded.',
        ),
        findsOneWidget,
      );
      expect(
        find.text('0 of 2 recorded days within target'),
        findsOneWidget,
      );
      expect(
        find.text(
          'Logging coverage: 2 of 30 days (7%) · 28 unrecorded (excluded)',
        ),
        findsOneWidget,
      );
      expect(
        tester
            .widget<Text>(
              find.byKey(const Key('goal_completion_calories_adherence_rate')),
            )
            .data,
        '0%',
      );
      expect(
        find.textContaining('2,200 kcal / 2,000 kcal · Above target'),
        findsOneWidget,
      );
      expect(find.text('Not configured'), findsWidgets);
      expect(
        find.byKey(const Key('goal_completion_calories_indicator')),
        findsOneWidget,
      );
      expect(
        find.text('Targets are comparisons, not upper limits.'),
        findsNothing,
      );
    },
  );

  testWidgets('partial data retains known count and hides rates and streaks', (
    tester,
  ) async {
    final today = DateTime.now();
    await tester.pumpWidget(
      _app(
        steps: _source(
          title: 'Daily steps goal',
          partial: true,
          targets: {DailyProgressGoalMetric.steps: 8000},
          days: {
            DailyProgressGoalMetric.steps: [
              DailyGoalObservation(date: today, actual: 9000),
            ],
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('At least 1 of 1 recorded day on target · partial history'),
      findsOneWidget,
    );
    expect(
      find.text('Logging coverage: at least 1 of 30 days recorded · partial history'),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('goal_completion_steps_indicator')),
      findsNothing,
    );
    expect(find.textContaining('Current streak:'), findsNothing);
    expect(find.textContaining('Best streak:'), findsNothing);
  });

  testWidgets('unavailable and unset goals do not use completion colors', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        hydration: _source(
          title: 'Hydration goal',
          unavailable: true,
          targets: const {DailyProgressGoalMetric.hydration: null},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('History is unavailable'), findsOneWidget);
    expect(find.text('Hydration: not configured.'), findsOneWidget);
    expect(
      find.byKey(const Key('goal_completion_hydration_indicator')),
      findsNothing,
    );
  });

  testWidgets(
    'goal completion section renders only daily goal groups without weight goal duplication',
    (tester) async {
      await tester.pumpWidget(_app());
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('goal_completion_daily_group')),
        findsOneWidget,
      );
      expect(find.text('Nutrition goals'), findsOneWidget);
      expect(find.text('Hydration goal'), findsOneWidget);
      expect(find.text('Daily steps goal'), findsOneWidget);
      expect(
        find.byKey(const Key('goal_completion_weight_group')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('goal_completion_weight_indicator')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('goal_completion_weight_retry')),
        findsNothing,
      );
      expect(find.text('Long-term weight goal'), findsNothing);
    },
  );

  testWidgets('section supports dark theme, narrow scrolling, and semantics', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 680));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_app(dark: true));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('progress_goal_completion')), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp('Calories daily goal')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'daily bar distinguishes latest recorded day from range summary',
    (tester) async {
      final today = DateTime.now();
      final date = DateTime.utc(today.year, today.month, today.day);
      await tester.pumpWidget(
        _app(
          nutrition: _nutrition(
            targets: const {
              DailyProgressGoalMetric.calories: null,
              DailyProgressGoalMetric.protein: 100,
              DailyProgressGoalMetric.carbohydrates: null,
              DailyProgressGoalMetric.fat: null,
            },
            days: {
              DailyProgressGoalMetric.protein: [
                DailyGoalObservation(date: date, actual: 100),
                DailyGoalObservation(
                  date: date.subtract(const Duration(days: 1)),
                  actual: 20,
                ),
                DailyGoalObservation(
                  date: date.subtract(const Duration(days: 2)),
                  actual: 20,
                ),
                DailyGoalObservation(
                  date: date.subtract(const Duration(days: 3)),
                  actual: 20,
                ),
              ],
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      final adherenceLabel = tester.widget<Text>(
        find.byKey(const Key('goal_completion_protein_adherence_rate')),
      );
      expect(adherenceLabel.data, '25%');
      expect(find.text('1 of 4 recorded days on target'), findsOneWidget);
      expect(
        find.text(
          'Logging coverage: 4 of 30 days (13%) · 26 unrecorded (excluded)',
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          'Current streak: 1 day · Best streak: 1 day (consecutive qualifying days)',
        ),
        findsOneWidget,
      );
      expect(
        tester
            .widget<Text>(
              find.byKey(const Key('goal_completion_protein_latest')),
            )
            .data,
        contains('100 g / 100 g · Goal reached'),
      );
      final indicator = tester.widget<LinearProgressIndicator>(
        find.byKey(const Key('goal_completion_protein_indicator')),
      );
      expect(indicator.value, 0.25);
      expect(indicator.semanticsLabel, 'Protein recorded-day adherence');
      expect(indicator.semanticsValue, '25%');
    },
  );

  testWidgets(
    'calorie over-target clarifies threshold comparison without celebratory color',
    (tester) async {
      final semanticsHandle = tester.ensureSemantics();
      try {
        final today = DateTime.now();
        final date = DateTime.utc(today.year, today.month, today.day);
        await tester.pumpWidget(
          _app(
            nutrition: _nutrition(
              targets: const {
                DailyProgressGoalMetric.calories: 2000,
                DailyProgressGoalMetric.protein: null,
                DailyProgressGoalMetric.carbohydrates: null,
                DailyProgressGoalMetric.fat: null,
              },
              days: {
                DailyProgressGoalMetric.calories: [
                  DailyGoalObservation(date: date, actual: 2500),
                ],
              },
            ),
          ),
        );
        await tester.pumpAndSettle();
        final adherenceLabel = tester.widget<Text>(
          find.byKey(const Key('goal_completion_calories_adherence_rate')),
        );
        expect(adherenceLabel.data, '0%');
        expect(
          tester
              .widget<Text>(
                find.byKey(const Key('goal_completion_calories_latest')),
              )
              .data,
          contains('2,500 kcal / 2,000 kcal · Above target'),
        );
        expect(
          find.text('0 of 1 recorded day within target'),
          findsOneWidget,
        );
        expect(
          find.text(
            'Logging coverage: 1 of 30 days (3%) · 29 unrecorded (excluded)',
          ),
          findsOneWidget,
        );
        expect(
          find.text('Targets are comparisons, not upper limits.'),
          findsNothing,
        );
        expect(
          find.text(
            'Calories, carbs, and fat count as met when positive and at or below target. Protein, hydration, and steps count when at or above target.',
          ),
          findsOneWidget,
        );
        final indicatorFinder = find.byKey(
          const Key('goal_completion_calories_indicator'),
        );
        final indicator = tester.widget<LinearProgressIndicator>(
          indicatorFinder,
        );
        expect(indicator.color, isNull);
        expect(indicator.value, 0.0);
        expect(indicator.semanticsValue, '0%');
        expect(tester.getSemantics(indicatorFinder).value, '0%');
        expect(tester.takeException(), isNull);
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets('null onRetry hides retry actions for unavailable sources', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        hydration: _source(
          title: 'Hydration goal',
          unavailable: true,
          includeRetry: false,
          targets: const {DailyProgressGoalMetric.hydration: null},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Retry'), findsNothing);
    expect(find.byKey(const Key('goal_completion_weight_retry')), findsNothing);
  });

  testWidgets(
    'uses AppCard, SectionHeader, and flat rows without nested Cards',
    (tester) async {
      final today = DateTime.now();
      final date = DateTime.utc(today.year, today.month, today.day);
      await tester.pumpWidget(
        _app(
          steps: _source(
            title: 'Daily steps goal',
            targets: const {DailyProgressGoalMetric.steps: 8000},
            days: {
              DailyProgressGoalMetric.steps: [
                DailyGoalObservation(date: date, actual: 10000),
              ],
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      final section = find.byKey(const Key('progress_goal_completion'));
      expect(find.byType(AppCard), findsOneWidget);
      expect(
        find.descendant(of: section, matching: find.byType(Card)),
        findsOneWidget,
      );
      final header = tester.widget<SectionHeader>(
        find.descendant(of: section, matching: find.byType(SectionHeader)),
      );
      expect(header.title, 'Goal completion');
      expect(header.semanticHeader, isTrue);
      expect(find.text('100%'), findsOneWidget);
      expect(find.text('1 of 1 recorded day on target'), findsOneWidget);
      expect(
        find.text(
          'Logging coverage: 1 of 30 days (3%) · 29 unrecorded (excluded)',
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining('10,000 steps / 8,000 steps · Goal reached'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'exposes semantic headers, non-duplicate row labels, percent values, and 48x48 targets',
    (tester) async {
      final semanticsHandle = tester.ensureSemantics();
      try {
        final today = DateTime.now();
        final date = DateTime.utc(today.year, today.month, today.day);
        await tester.pumpWidget(
          _app(
            nutrition: _nutrition(
              manageLabel: 'Manage nutrition goals',
              targets: const {
                DailyProgressGoalMetric.calories: 2000,
                DailyProgressGoalMetric.protein: 100,
                DailyProgressGoalMetric.carbohydrates: null,
                DailyProgressGoalMetric.fat: null,
              },
              days: {
                DailyProgressGoalMetric.calories: [
                  DailyGoalObservation(date: date, actual: 2500),
                ],
                DailyProgressGoalMetric.protein: [
                  DailyGoalObservation(date: date, actual: 75),
                ],
              },
            ),
            hydration: _source(
              title: 'Hydration goal',
              manageLabel: 'Manage hydration goal',
              unavailable: true,
              targets: const {DailyProgressGoalMetric.hydration: 2500},
            ),
            steps: _source(
              title: 'Daily steps goal',
              manageLabel: 'Manage step goal',
              targets: const {DailyProgressGoalMetric.steps: 8000},
              days: {
                DailyProgressGoalMetric.steps: [
                  DailyGoalObservation(date: date, actual: 10000),
                ],
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        for (final heading in const [
          'Goal completion',
          'Nutrition goals',
          'Hydration goal',
          'Daily steps goal',
        ]) {
          final node = tester.getSemantics(find.bySemanticsLabel(heading));
          expect(node.flagsCollection.isHeader, isTrue);
        }

        // Single merged row summary node without duplicate child announcements.
        expect(
          find.bySemanticsLabel(RegExp('Calories daily goal')),
          findsOneWidget,
        );
        final proteinIndicator = tester.widget<LinearProgressIndicator>(
          find.byKey(const Key('goal_completion_protein_indicator')),
        );
        expect(proteinIndicator.semanticsValue, '0%');
        expect(
          tester
              .getSemantics(
                find.byKey(const Key('goal_completion_protein_indicator')),
              )
              .value,
          '0%',
        );

        // Verify all action controls meet the 48x48 minimum touch target.
        for (final buttonFinder in [
          _textButtonWithLabel('Retry'),
          _textButtonWithLabel('Manage nutrition goals'),
          _textButtonWithLabel('Manage hydration goal'),
          _textButtonWithLabel('Manage step goal'),
        ]) {
          final size = tester.getSize(buttonFinder);
          expect(size.width, greaterThanOrEqualTo(AppSizes.minimumTapTarget));
          expect(size.height, greaterThanOrEqualTo(AppSizes.minimumTapTarget));
        }
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets(
    'completed, incomplete, and above-target states use semantic theme roles',
    (tester) async {
      final today = DateTime.now();
      final date = DateTime.utc(today.year, today.month, today.day);
      for (final dark in [false, true]) {
        final expectedTheme = dark ? AppTheme.dark : AppTheme.light;
        final expectedSuccess = expectedTheme
            .extension<AppSemanticColors>()
            ?.success;
        await tester.pumpWidget(
          _app(
            dark: dark,
            nutrition: _nutrition(
              targets: const {
                DailyProgressGoalMetric.calories: 2000,
                DailyProgressGoalMetric.protein: 100,
                DailyProgressGoalMetric.carbohydrates: null,
                DailyProgressGoalMetric.fat: null,
              },
              days: {
                DailyProgressGoalMetric.calories: [
                  DailyGoalObservation(date: date, actual: 2400),
                ],
                DailyProgressGoalMetric.protein: [
                  DailyGoalObservation(date: date, actual: 60),
                ],
              },
            ),
            hydration: _source(
              title: 'Hydration goal',
              targets: const {DailyProgressGoalMetric.hydration: 2000},
              days: {
                DailyProgressGoalMetric.hydration: [
                  DailyGoalObservation(date: date, actual: 2500),
                ],
              },
            ),
            steps: _source(
              title: 'Daily steps goal',
              targets: const {DailyProgressGoalMetric.steps: 8000},
              days: {
                DailyProgressGoalMetric.steps: [
                  DailyGoalObservation(date: date, actual: 10000),
                  DailyGoalObservation(
                    date: date.subtract(const Duration(days: 1)),
                    actual: 9000,
                  ),
                ],
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        final stepsBar = tester.widget<LinearProgressIndicator>(
          find.byKey(const Key('goal_completion_steps_indicator')),
        );
        final hydrationBar = tester.widget<LinearProgressIndicator>(
          find.byKey(const Key('goal_completion_hydration_indicator')),
        );
        final proteinBar = tester.widget<LinearProgressIndicator>(
          find.byKey(const Key('goal_completion_protein_indicator')),
        );
        final caloriesBar = tester.widget<LinearProgressIndicator>(
          find.byKey(const Key('goal_completion_calories_indicator')),
        );

        expect(stepsBar.color, expectedSuccess);
        expect(hydrationBar.color, isNull);
        expect(proteinBar.color, isNull);
        expect(caloriesBar.color, isNull);
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'supports light and dark themes across 320, 360, and 840 widths and 1.0x–2.0x text scales',
    (tester) async {
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final today = DateTime.now();
      final date = DateTime.utc(today.year, today.month, today.day);

      for (final dark in [false, true]) {
        for (final width in [320.0, 360.0, 840.0]) {
          for (final textScale in [1.0, 1.5, 2.0]) {
            await tester.binding.setSurfaceSize(Size(width, 900));
            await tester.pumpWidget(
              _app(
                dark: dark,
                textScale: textScale,
                nutrition: _nutrition(
                  targets: const {
                    DailyProgressGoalMetric.calories: 2000,
                    DailyProgressGoalMetric.protein: 120,
                    DailyProgressGoalMetric.carbohydrates: 250,
                    DailyProgressGoalMetric.fat: 70,
                  },
                  days: {
                    DailyProgressGoalMetric.calories: [
                      DailyGoalObservation(date: date, actual: 2600),
                    ],
                    DailyProgressGoalMetric.protein: [
                      DailyGoalObservation(date: date, actual: 125),
                    ],
                    DailyProgressGoalMetric.carbohydrates: [
                      DailyGoalObservation(date: date, actual: 290),
                    ],
                    DailyProgressGoalMetric.fat: [
                      DailyGoalObservation(date: date, actual: 85),
                    ],
                  },
                ),
                hydration: _source(
                  title: 'Hydration goal',
                  manageLabel: 'Manage hydration goal',
                  unavailable: true,
                  targets: const {DailyProgressGoalMetric.hydration: 2500},
                ),
                steps: _source(
                  title: 'Daily steps goal',
                  manageLabel: 'Manage step goal',
                  partial: true,
                  targets: const {DailyProgressGoalMetric.steps: 10000},
                  days: {
                    DailyProgressGoalMetric.steps: [
                      DailyGoalObservation(date: date, actual: 12500),
                    ],
                  },
                ),
              ),
            );
            await tester.pumpAndSettle();
            expect(
              find.text('Targets are comparisons, not upper limits.'),
              findsNothing,
            );
            expect(
              find.text(
                'Calories, carbs, and fat count as met when positive and at or below target. Protein, hydration, and steps count when at or above target.',
              ),
              findsOneWidget,
            );
            expect(
              tester.takeException(),
              isNull,
              reason: 'dark=$dark width=$width textScale=$textScale',
            );
          }
        }
      }
    },
  );

  testWidgets('streaks format singular and plural days cleanly', (
    tester,
  ) async {
    final today = DateTime.now();
    final date = DateTime.utc(today.year, today.month, today.day);
    await tester.pumpWidget(
      _app(
        steps: _source(
          title: 'Daily steps goal',
          targets: const {DailyProgressGoalMetric.steps: 8000},
          days: {
            DailyProgressGoalMetric.steps: [
              DailyGoalObservation(date: date, actual: 9000),
              DailyGoalObservation(
                date: date.subtract(const Duration(days: 1)),
                actual: 9000,
              ),
              DailyGoalObservation(
                date: date.subtract(const Duration(days: 3)),
                actual: 9000,
              ),
              DailyGoalObservation(
                date: date.subtract(const Duration(days: 4)),
                actual: 9000,
              ),
              DailyGoalObservation(
                date: date.subtract(const Duration(days: 5)),
                actual: 9000,
              ),
            ],
          },
        ),
        hydration: _source(
          title: 'Hydration goal',
          targets: const {DailyProgressGoalMetric.hydration: 2000},
          days: {
            DailyProgressGoalMetric.hydration: [
              DailyGoalObservation(
                date: date.subtract(const Duration(days: 2)),
                actual: 2500,
              ),
              DailyGoalObservation(
                date: date.subtract(const Duration(days: 3)),
                actual: 2500,
              ),
            ],
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Current streak: 2 days · Best streak: 3 days (consecutive qualifying days)',
      ),
      findsOneWidget,
    );
    expect(
      find.text('Best streak: 2 days (consecutive qualifying days)'),
      findsOneWidget,
    );
  });

  testWidgets(
    'groups daily goals and places actions in group headers without a weight group',
    (tester) async {
      final today = DateTime.now();
      final date = DateTime.utc(today.year, today.month, today.day);
      var nutritionTaps = 0;
      var hydrationTaps = 0;
      var stepsTaps = 0;

      await tester.pumpWidget(
        _app(
          nutrition: _nutrition(
            manageLabel: 'Manage nutrition goals',
            onManage: () => nutritionTaps++,
            targets: const {
              DailyProgressGoalMetric.calories: 2000,
              DailyProgressGoalMetric.protein: 100,
              DailyProgressGoalMetric.carbohydrates: null,
              DailyProgressGoalMetric.fat: null,
            },
            days: {
              DailyProgressGoalMetric.calories: [
                DailyGoalObservation(date: date, actual: 1800),
              ],
              DailyProgressGoalMetric.protein: [
                DailyGoalObservation(date: date, actual: 90),
              ],
            },
          ),
          hydration: _source(
            title: 'Hydration goal',
            manageLabel: 'Manage hydration goal',
            onManage: () => hydrationTaps++,
            targets: const {DailyProgressGoalMetric.hydration: 2500},
            days: {
              DailyProgressGoalMetric.hydration: [
                DailyGoalObservation(date: date, actual: 2000),
              ],
            },
          ),
          steps: _source(
            title: 'Daily steps goal',
            manageLabel: 'Manage step goal',
            onManage: () => stepsTaps++,
            targets: const {DailyProgressGoalMetric.steps: 8000},
            days: {
              DailyProgressGoalMetric.steps: [
                DailyGoalObservation(date: date, actual: 8000),
              ],
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      final dailyGroup = find.byKey(const Key('goal_completion_daily_group'));
      expect(dailyGroup, findsOneWidget);
      expect(
        find.byKey(const Key('goal_completion_weight_group')),
        findsNothing,
      );
      expect(
        find.descendant(of: dailyGroup, matching: find.text('Nutrition goals')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: dailyGroup, matching: find.text('Hydration goal')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: dailyGroup,
          matching: find.text('Daily steps goal'),
        ),
        findsOneWidget,
      );
      expect(find.byType(AppCard), findsOneWidget);
      expect(find.byType(Card), findsOneWidget);

      // Group actions sit in their group headers above group metric rows.
      expect(
        tester.getTopLeft(_textButtonWithLabel('Manage nutrition goals')).dy,
        lessThan(
          tester
              .getTopLeft(find.byKey(const Key('goal_completion_calories')))
              .dy,
        ),
      );
      expect(
        tester.getTopLeft(_textButtonWithLabel('Manage hydration goal')).dy,
        lessThan(
          tester
              .getTopLeft(find.byKey(const Key('goal_completion_hydration')))
              .dy,
        ),
      );
      expect(
        tester.getTopLeft(_textButtonWithLabel('Manage step goal')).dy,
        lessThan(
          tester.getTopLeft(find.byKey(const Key('goal_completion_steps'))).dy,
        ),
      );

      for (final key in const [
        Key('goal_completion_calories_indicator'),
        Key('goal_completion_hydration_indicator'),
        Key('goal_completion_steps_indicator'),
      ]) {
        final indicatorFinder = find.byKey(key);
        final indicator = tester.widget<LinearProgressIndicator>(
          indicatorFinder,
        );
        expect(indicator.minHeight, 6);
        final clip = tester.widget<ClipRRect>(
          find
              .ancestor(of: indicatorFinder, matching: find.byType(ClipRRect))
              .first,
        );
        expect(clip.borderRadius, BorderRadius.circular(AppRadii.pill));
      }

      for (final label in const [
        'Manage nutrition goals',
        'Manage hydration goal',
        'Manage step goal',
      ]) {
        final button = _textButtonWithLabel(label);
        await tester.ensureVisible(button);
        await tester.pumpAndSettle();
        await tester.tap(button);
        await tester.pumpAndSettle();
      }
      expect(nutritionTaps, 1);
      expect(hydrationTaps, 1);
      expect(stepsTaps, 1);
    },
  );

  testWidgets(
    'hides manage actions while loading and keeps 320px 2.0x actions tappable',
    (tester) async {
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        _app(
          nutrition: _nutrition(
            manageLabel: 'Manage nutrition goals',
            loading: true,
            targets: const {},
            days: const {},
          ),
          hydration: _source(
            title: 'Hydration goal',
            manageLabel: 'Manage hydration goal',
            loading: true,
          ),
          steps: _source(
            title: 'Daily steps goal',
            manageLabel: 'Manage step goal',
            loading: true,
          ),
        ),
      );
      await tester.pump();
      expect(
        find.byKey(const Key('goal_completion_source_loading')),
        findsNWidgets(3),
      );
      expect(find.text('Manage nutrition goals'), findsNothing);
      expect(find.text('Manage hydration goal'), findsNothing);
      expect(find.text('Manage step goal'), findsNothing);

      final today = DateTime.now();
      final date = DateTime.utc(today.year, today.month, today.day);
      var nutritionTaps = 0;
      await tester.binding.setSurfaceSize(const Size(320, 900));
      await tester.pumpWidget(
        _app(
          textScale: 2.0,
          nutrition: _nutrition(
            manageLabel: 'Manage nutrition goals',
            onManage: () => nutritionTaps++,
            targets: const {
              DailyProgressGoalMetric.calories: 2000,
              DailyProgressGoalMetric.protein: 100,
              DailyProgressGoalMetric.carbohydrates: null,
              DailyProgressGoalMetric.fat: null,
            },
            days: {
              DailyProgressGoalMetric.calories: [
                DailyGoalObservation(date: date, actual: 2200),
              ],
            },
          ),
          hydration: _source(
            title: 'Hydration goal',
            manageLabel: 'Manage hydration goal',
            unavailable: true,
            onManage: () {},
          ),
          steps: _source(
            title: 'Daily steps goal',
            manageLabel: 'Manage step goal',
            onManage: () {},
            targets: const {DailyProgressGoalMetric.steps: 8000},
            days: {
              DailyProgressGoalMetric.steps: [
                DailyGoalObservation(date: date, actual: 8000),
              ],
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      for (final buttonFinder in [
        _textButtonWithLabel('Manage nutrition goals'),
        _textButtonWithLabel('Manage hydration goal'),
        _textButtonWithLabel('Manage step goal'),
        _textButtonWithLabel('Retry'),
      ]) {
        final size = tester.getSize(buttonFinder);
        expect(size.width, greaterThanOrEqualTo(AppSizes.minimumTapTarget));
        expect(size.height, greaterThanOrEqualTo(AppSizes.minimumTapTarget));
      }

      final manageNutrition = _textButtonWithLabel('Manage nutrition goals');
      await tester.ensureVisible(manageNutrition);
      await tester.pumpAndSettle();
      await tester.tap(manageNutrition);
      await tester.pumpAndSettle();
      expect(nutritionTaps, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'displays range adherence separately from logging coverage without penalizing unrecorded days',
    (tester) async {
      final today = DateTime.utc(2026, 12, 10);
      final observations = [
        for (var offset = 0; offset < 18; offset++)
          DailyGoalObservation(
            date: today.subtract(Duration(days: offset)),
            actual: offset < 12 ? 1900 : 2300,
          ),
      ];
      await tester.pumpWidget(
        _app(
          now: today,
          nutrition: _nutrition(
            targets: const {
              DailyProgressGoalMetric.calories: 2000,
              DailyProgressGoalMetric.protein: null,
              DailyProgressGoalMetric.carbohydrates: null,
              DailyProgressGoalMetric.fat: null,
            },
            days: {DailyProgressGoalMetric.calories: observations},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        tester
            .widget<Text>(
              find.byKey(const Key('goal_completion_calories_adherence_rate')),
            )
            .data,
        '67%',
      );
      expect(
        find.text('12 of 18 recorded days within target'),
        findsOneWidget,
      );
      expect(
        find.text(
          'Logging coverage: 18 of 30 days (60%) · 12 unrecorded (excluded)',
        ),
        findsOneWidget,
      );
      final indicator = tester.widget<LinearProgressIndicator>(
        find.byKey(const Key('goal_completion_calories_indicator')),
      );
      expect(indicator.value, closeTo(12 / 18, 1e-9));
      final latest = tester.widget<Text>(
        find.byKey(const Key('goal_completion_calories_latest')),
      );
      expect(latest.data, contains('Latest recorded day'));
      expect(latest.data, contains('1,900 kcal / 2,000 kcal · Within target'));
    },
  );

  testWidgets(
    'handles empty, full coverage, future-clipped, and all-history ranges honestly',
    (tester) async {
      final today = DateTime.utc(2026, 12, 10);

      // Empty recorded days + valid configured target: no 0%/100% or bar.
      await tester.pumpWidget(
        _app(
          now: today,
          hydration: _source(
            title: 'Hydration goal',
            targets: const {DailyProgressGoalMetric.hydration: 2000},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Target: ≥ 2 L'), findsOneWidget);
      expect(
        find.byKey(const Key('goal_completion_hydration_adherence_rate')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('goal_completion_hydration_indicator')),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('goal_completion_hydration')),
          matching: find.text(
            'Logging coverage: 0 of 30 days (0%) · 30 unrecorded (excluded)',
          ),
        ),
        findsOneWidget,
      );

      // Full logging coverage + readable hydration units.
      await tester.pumpWidget(
        _app(
          now: today,
          hydration: _source(
            title: 'Hydration goal',
            targets: const {DailyProgressGoalMetric.hydration: 2500},
            days: {
              DailyProgressGoalMetric.hydration: [
                for (var offset = 0; offset < 30; offset++)
                  DailyGoalObservation(
                    date: today.subtract(Duration(days: offset)),
                    actual: 2500,
                  ),
              ],
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Logging coverage: 30 of 30 days (100%)'),
        findsOneWidget,
      );
      expect(find.text('30 of 30 recorded days on target'), findsOneWidget);
      expect(
        tester
            .widget<Text>(
              find.byKey(const Key('goal_completion_hydration_latest')),
            )
            .data,
        contains('2.50 L / 2.50 L · Goal reached'),
      );

      // Sub-litre hydration stays in ml.
      await tester.pumpWidget(
        _app(
          now: today,
          hydration: _source(
            title: 'Hydration goal',
            targets: const {DailyProgressGoalMetric.hydration: 2000},
            days: {
              DailyProgressGoalMetric.hydration: [
                DailyGoalObservation(date: today, actual: 750),
              ],
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Text>(
              find.byKey(const Key('goal_completion_hydration_latest')),
            )
            .data,
        contains('750 ml / 2 L · Below target'),
      );

      // Unavailable hydration uses readable litre target.
      await tester.pumpWidget(
        _app(
          now: today,
          hydration: _source(
            title: 'Hydration goal',
            unavailable: true,
            targets: const {DailyProgressGoalMetric.hydration: 2000},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Hydration: target 2 L'), findsOneWidget);

      // Future-clipped empty window reports no eligible days.
      await tester.pumpWidget(
        _app(
          now: today,
          dateRange: (
            from: today.add(const Duration(days: 1)),
            through: today.add(const Duration(days: 5)),
          ),
          steps: _source(
            title: 'Daily steps goal',
            targets: const {DailyProgressGoalMetric.steps: 8000},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const Key('goal_completion_steps')),
          matching: find.text('No eligible days in this range'),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('goal_completion_steps_indicator')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('goal_completion_steps_adherence_rate')),
        findsNothing,
      );

      // All History partial never displays a fake calendar-window denominator.
      await tester.pumpWidget(
        _app(
          range: ProgressAnalyticsRange.allHistory,
          now: today,
          steps: _source(
            title: 'Daily steps goal',
            partial: true,
            targets: const {DailyProgressGoalMetric.steps: 8000},
            days: {
              DailyProgressGoalMetric.steps: [
                DailyGoalObservation(date: today, actual: 9000),
                DailyGoalObservation(
                  date: today.subtract(const Duration(days: 3)),
                  actual: 7000,
                ),
              ],
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('At least 1 of 2 recorded days on target · partial history'),
        findsOneWidget,
      );
      expect(
        find.text('Logging coverage: at least 2 days recorded · partial history'),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('goal_completion_steps_indicator')),
        findsNothing,
      );
    },
  );

  testWidgets(
    'one recorded day out of seven clarifies adherence, coverage, sample size, and latest status without overflow across themes',
    (tester) async {
      final semanticsHandle = tester.ensureSemantics();
      addTearDown(() => tester.binding.setSurfaceSize(null));
      try {
        final today = DateTime.utc(2026, 12, 24);

      for (final dark in [false, true]) {
        await tester.binding.setSurfaceSize(const Size(320, 900));
        await tester.pumpWidget(
          _app(
            range: ProgressAnalyticsRange.sevenDays,
            now: today,
            dark: dark,
            textScale: 2.0,
            nutrition: _nutrition(
              targets: const {
                DailyProgressGoalMetric.calories: 1900,
                DailyProgressGoalMetric.protein: 180,
                DailyProgressGoalMetric.carbohydrates: 200,
                DailyProgressGoalMetric.fat: 50,
              },
              days: {
                DailyProgressGoalMetric.calories: [
                  DailyGoalObservation(date: today, actual: 611),
                ],
                DailyProgressGoalMetric.protein: [
                  DailyGoalObservation(date: today, actual: 7.1),
                ],
                DailyProgressGoalMetric.carbohydrates: [
                  DailyGoalObservation(date: today, actual: 156),
                ],
                DailyProgressGoalMetric.fat: [
                  DailyGoalObservation(date: today, actual: 2.9),
                ],
              },
            ),
            hydration: _source(
              title: 'Hydration goal',
              targets: const {DailyProgressGoalMetric.hydration: 1000},
              days: {
                DailyProgressGoalMetric.hydration: [
                  DailyGoalObservation(date: today, actual: 750),
                ],
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('goal_completion_overview_note')),
          findsOneWidget,
        );

        final caloriesRow = find.byKey(const Key('goal_completion_calories'));
        expect(
          find.descendant(
            of: caloriesRow,
            matching: find.byIcon(Icons.check_circle_outline),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: caloriesRow,
            matching: find.text('of recorded days'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: caloriesRow,
            matching: find.text('Recorded-day adherence'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: caloriesRow,
            matching: find.text('1-day sample'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: caloriesRow,
            matching: find.text('1 of 1 recorded day within target'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: caloriesRow,
            matching: find.text(
              'Logging coverage: 1 of 7 days (14%) · 6 unrecorded (excluded)',
            ),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: caloriesRow,
            matching: find.text(
              'Current streak: 1 day · Best streak: 1 day (1 recorded day so far; consecutive qualifying days)',
            ),
          ),
          findsOneWidget,
        );
        expect(
          tester
              .widget<Text>(
                find.byKey(const Key('goal_completion_calories_latest')),
              )
              .data,
          contains('611 kcal / 1,900 kcal · Within target'),
        );
        final caloriesBar = tester.widget<LinearProgressIndicator>(
          find.byKey(const Key('goal_completion_calories_indicator')),
        );
        expect(caloriesBar.value, 1.0);
        expect(caloriesBar.color, isNull);
        expect(caloriesBar.semanticsLabel, 'Calories recorded-day adherence');
        expect(
          find.bySemanticsLabel(
            RegExp(r'100% of recorded days \(recorded-day adherence\)'),
          ),
          findsNWidgets(3),
        );

        final proteinRow = find.byKey(const Key('goal_completion_protein'));
        expect(
          find.descendant(
            of: proteinRow,
            matching: find.text('0 of 1 recorded day on target'),
          ),
          findsOneWidget,
        );
        expect(
          tester
              .widget<Text>(
                find.byKey(const Key('goal_completion_protein_latest')),
              )
              .data,
          contains('7.1 g / 180 g · Below target'),
        );

        expect(
          tester
              .widget<Text>(
                find.byKey(const Key('goal_completion_carbohydrates_latest')),
              )
              .data,
          contains('156 g / 200 g · Within target'),
        );
        expect(
          tester
              .widget<Text>(
                find.byKey(const Key('goal_completion_fat_latest')),
              )
              .data,
          contains('2.9 g / 50 g · Within target'),
        );
        expect(
          tester
              .widget<Text>(
                find.byKey(const Key('goal_completion_hydration_latest')),
              )
              .data,
          contains('750 ml / 1 L · Below target'),
        );
        expect(tester.takeException(), isNull);
      }
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets(
    'multiple recorded days show full-adherence success semantics and accurate calendar-consecutive streaks',
    (tester) async {
      final today = DateTime.utc(2026, 12, 24);
      final expectedSuccess = AppTheme.light
          .extension<AppSemanticColors>()
          ?.success;

      await tester.pumpWidget(
        _app(
          range: ProgressAnalyticsRange.sevenDays,
          now: today,
          nutrition: _nutrition(
            targets: const {
              DailyProgressGoalMetric.calories: 2000,
              DailyProgressGoalMetric.protein: 120,
              DailyProgressGoalMetric.carbohydrates: null,
              DailyProgressGoalMetric.fat: null,
            },
            days: {
              DailyProgressGoalMetric.calories: [
                DailyGoalObservation(date: today, actual: 1850),
                DailyGoalObservation(
                  date: today.subtract(const Duration(days: 1)),
                  actual: 1950,
                ),
                DailyGoalObservation(
                  date: today.subtract(const Duration(days: 3)),
                  actual: 1700,
                ),
                DailyGoalObservation(
                  date: today.subtract(const Duration(days: 4)),
                  actual: 1800,
                ),
              ],
              DailyProgressGoalMetric.protein: [
                DailyGoalObservation(date: today, actual: 130),
                DailyGoalObservation(
                  date: today.subtract(const Duration(days: 1)),
                  actual: 125,
                ),
                DailyGoalObservation(
                  date: today.subtract(const Duration(days: 2)),
                  actual: 120,
                ),
                DailyGoalObservation(
                  date: today.subtract(const Duration(days: 3)),
                  actual: 90,
                ),
              ],
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      final caloriesRow = find.byKey(const Key('goal_completion_calories'));
      expect(
        find.descendant(
          of: caloriesRow,
          matching: find.byIcon(Icons.check_circle_outline),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: caloriesRow, matching: find.text('1-day sample')),
        findsNothing,
      );
      expect(
        find.descendant(
          of: caloriesRow,
          matching: find.text('4 of 4 recorded days within target'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: caloriesRow,
          matching: find.text(
            'Logging coverage: 4 of 7 days (57%) · 3 unrecorded (excluded)',
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: caloriesRow,
          matching: find.text(
            'Current streak: 2 days · Best streak: 2 days (consecutive qualifying days)',
          ),
        ),
        findsOneWidget,
      );
      final caloriesBar = tester.widget<LinearProgressIndicator>(
        find.byKey(const Key('goal_completion_calories_indicator')),
      );
      expect(caloriesBar.color, expectedSuccess);

      final proteinRow = find.byKey(const Key('goal_completion_protein'));
      expect(
        find.descendant(
          of: proteinRow,
          matching: find.text('3 of 4 recorded days on target'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: proteinRow,
          matching: find.text(
            'Current streak: 3 days · Best streak: 3 days (consecutive qualifying days)',
          ),
        ),
        findsOneWidget,
      );
      expect(
        tester
            .widget<Text>(
              find.byKey(const Key('goal_completion_protein_latest')),
            )
            .data,
        contains('130 g / 120 g · Goal reached'),
      );
    },
  );

  testWidgets(
    'allHistory omits fake 740,000-day denominator and shows recorded-day coverage',
    (tester) async {
      final today = DateTime.utc(2026, 12, 10);
      await tester.pumpWidget(
        _app(
          range: ProgressAnalyticsRange.allHistory,
          now: today,
          nutrition: _nutrition(
            targets: const {
              DailyProgressGoalMetric.calories: 2000,
              DailyProgressGoalMetric.protein: null,
              DailyProgressGoalMetric.carbohydrates: null,
              DailyProgressGoalMetric.fat: null,
            },
            days: {
              DailyProgressGoalMetric.calories: [
                DailyGoalObservation(
                  date: DateTime.utc(2024, 2, 1),
                  actual: 1850,
                ),
                DailyGoalObservation(date: today, actual: 1900),
              ],
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      final caloriesRow = find.byKey(const Key('goal_completion_calories'));
      expect(
        find.descendant(of: caloriesRow, matching: find.text('100%')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: caloriesRow,
          matching: find.text('2 of 2 recorded days within target'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: caloriesRow,
          matching: find.text('Logging coverage: 2 days recorded'),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('740'), findsNothing);
      expect(find.textContaining('unrecorded (excluded)'), findsNothing);
    },
  );

  testWidgets(
    'unauthenticated source hides stale targets, zero-day counts, and manage or retry buttons',
    (tester) async {
      await tester.pumpWidget(
        _app(
          range: ProgressAnalyticsRange.thirtyDays,
          nutrition: _source(
            title: 'Nutrition goals',
            manageLabel: 'Manage nutrition goals',
            unauthenticated: true,
            targetUnavailable: true,
            targets: const {
              DailyProgressGoalMetric.calories: 2000,
              DailyProgressGoalMetric.protein: 150,
              DailyProgressGoalMetric.carbohydrates: 200,
              DailyProgressGoalMetric.fat: 60,
            },
          ),
          hydration: _source(
            title: 'Hydration goal',
            manageLabel: 'Manage hydration goal',
            unauthenticated: true,
            targets: const {DailyProgressGoalMetric.hydration: 2000},
          ),
          steps: _source(
            title: 'Daily steps goal',
            manageLabel: 'Manage step goal',
            unauthenticated: true,
            targets: const {DailyProgressGoalMetric.steps: 8000},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Sign in to view goal completion.'), findsNWidgets(3));
      expect(find.text('No recorded days'), findsNothing);
      expect(find.text('Target unavailable'), findsNothing);
      expect(find.textContaining('0 of 30 days'), findsNothing);
      expect(find.text('Retry'), findsNothing);
      expect(find.text('Manage nutrition goals'), findsNothing);
      expect(find.text('Manage hydration goal'), findsNothing);
      expect(find.text('Manage step goal'), findsNothing);
    },
  );

  testWidgets(
    'uses explicit now and dateRange for coverage and streak calculations',
    (tester) async {
      final snapshotDay = DateTime.utc(2026, 6, 15);
      await tester.pumpWidget(
        _app(
          range: ProgressAnalyticsRange.sevenDays,
          now: snapshotDay,
          dateRange: (
            from: snapshotDay.subtract(const Duration(days: 6)),
            through: snapshotDay,
          ),
          hydration: _source(
            title: 'Hydration goal',
            targets: const {DailyProgressGoalMetric.hydration: 2000},
            days: {
              DailyProgressGoalMetric.hydration: [
                DailyGoalObservation(date: snapshotDay, actual: 2200),
              ],
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      final row = find.byKey(const Key('goal_completion_hydration'));
      expect(
        find.descendant(
          of: row,
          matching: find.text('1 of 1 recorded day on target'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: row,
          matching: find.text(
            'Logging coverage: 1 of 7 days (14%) · 6 unrecorded (excluded)',
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: row,
          matching: find.text(
            'Current streak: 1 day · Best streak: 1 day (1 recorded day so far; consecutive qualifying days)',
          ),
        ),
        findsOneWidget,
      );
    },
  );
}

Widget _app({
  ProgressAnalyticsRange range = ProgressAnalyticsRange.thirtyDays,
  DateTime? now,
  ({DateTime from, DateTime through})? dateRange,
  DailyGoalSourceSnapshot? nutrition,
  DailyGoalSourceSnapshot? hydration,
  DailyGoalSourceSnapshot? steps,
  bool dark = false,
  double textScale = 1.0,
}) => FitTrackMotionScope(
  config: const FitTrackMotionConfig(reducedMotion: true),
  child: MaterialApp(
    theme: AppTheme.light,
    darkTheme: AppTheme.dark,
    themeMode: dark ? ThemeMode.dark : ThemeMode.light,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(textScale)),
      child: child ?? const SizedBox.shrink(),
    ),
    home: Scaffold(
      body: SingleChildScrollView(
        child: ProgressGoalCompletionSection(
          range: range,
          now: now,
          dateRange: dateRange,
          nutrition:
              nutrition ??
              _source(
                title: 'Nutrition goals',
                targets: const {
                  DailyProgressGoalMetric.calories: null,
                  DailyProgressGoalMetric.protein: null,
                  DailyProgressGoalMetric.carbohydrates: null,
                  DailyProgressGoalMetric.fat: null,
                },
              ),
          hydration:
              hydration ??
              _source(
                title: 'Hydration goal',
                targets: const {DailyProgressGoalMetric.hydration: null},
              ),
          steps:
              steps ??
              _source(
                title: 'Daily steps goal',
                targets: const {DailyProgressGoalMetric.steps: null},
              ),
        ),
      ),
    ),
  ),
);

DailyGoalSourceSnapshot _nutrition({
  String manageLabel = 'Manage goals',
  bool loading = false,
  VoidCallback? onManage,
  required Map<DailyProgressGoalMetric, double?> targets,
  required Map<DailyProgressGoalMetric, Iterable<DailyGoalObservation>> days,
}) => _source(
  title: 'Nutrition goals',
  manageLabel: manageLabel,
  loading: loading,
  onManage: onManage,
  targets: targets,
  days: days,
);

Finder _textButtonWithLabel(String label) => find.ancestor(
  of: find.text(label),
  matching: find.byWidgetPredicate((widget) => widget is TextButton),
);

DailyGoalSourceSnapshot _source({
  required String title,
  String manageLabel = 'Manage goals',
  Map<DailyProgressGoalMetric, double?> targets = const {},
  Map<DailyProgressGoalMetric, Iterable<DailyGoalObservation>> days = const {},
  bool loading = false,
  bool unauthenticated = false,
  bool partial = false,
  bool unavailable = false,
  bool targetUnavailable = false,
  bool includeRetry = true,
  VoidCallback? onManage,
}) => DailyGoalSourceSnapshot(
  title: title,
  manageLabel: manageLabel,
  loading: loading,
  unauthenticated: unauthenticated,
  unavailable: unavailable,
  targetUnavailable: targetUnavailable,
  partial: partial,
  targets: targets,
  days: days,
  onRetry: includeRetry ? () {} : null,
  onManage: onManage ?? () {},
);
