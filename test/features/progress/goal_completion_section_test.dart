import 'package:fittrack/core/constants/app_spacing.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/progress/domain/goal_completion_analytics.dart';
import 'package:fittrack/features/progress/presentation/progress_goal_completion_section.dart';
import 'package:fittrack/shared/widgets/app_card.dart';
import 'package:fittrack/shared/widgets/section_header.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'one qualifying recorded day out of seven avoids misleading 100% completion and renders 7 day indicators',
    (tester) async {
      final semanticsHandle = tester.ensureSemantics();
      addTearDown(() => tester.binding.setSurfaceSize(null));
      try {
        final today = DateTime.utc(2026, 12, 24);
        for (final dark in [false, true]) {
          await tester.binding.setSurfaceSize(const Size(360, 900));
          await tester.pumpWidget(
            _app(
              range: GoalCompletionRange.sevenDays,
              now: today,
              dark: dark,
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

          expect(find.text('7 days vs current targets'), findsOneWidget);
          expect(
            find.byKey(const Key('goal_completion_overview_note')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('goal_completion_legend')),
            findsOneWidget,
          );

          // No full-width adherence progress bars anywhere in Goal Completion.
          expect(find.byType(LinearProgressIndicator), findsNothing);
          // No giant standalone '100%' headline and no 1-day streak noise.
          expect(find.text('100%'), findsNothing);
          expect(find.textContaining('Current streak:'), findsNothing);
          expect(find.textContaining('Best streak:'), findsNothing);
          // No redundant latest-recorded-day snapshots.
          expect(find.textContaining('Latest recorded day'), findsNothing);
          // Shared legend and concise single overview rather than per-row repetition.
          expect(find.text('Recorded-day adherence'), findsNothing);
          expect(find.text('1-day sample'), findsNothing);

          final caloriesRow = find.byKey(const Key('goal_completion_calories'));
          expect(
            find.descendant(
              of: caloriesRow,
              matching: find.text('Target: ≥ 1,900 kcal'),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: caloriesRow,
              matching: find.text('0 of 1 day met'),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: caloriesRow,
              matching: find.text('0% of recorded days'),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: caloriesRow,
              matching: find.text(
                '0 met · 1 not met · 6 unrecorded (14% of 7 days)',
              ),
            ),
            findsOneWidget,
          );

          final dayStrip = find.byKey(
            const Key('goal_completion_calories_day_indicators'),
          );
          expect(dayStrip, findsOneWidget);
          // 611/1900 kcal is below target (not met): close icon, no green check icon.
          expect(
            find.descendant(
              of: dayStrip,
              matching: find.byIcon(Icons.check_rounded),
            ),
            findsNothing,
          );
          expect(
            find.descendant(
              of: dayStrip,
              matching: find.byIcon(Icons.horizontal_rule_rounded),
            ),
            findsNothing,
          );
          expect(
            find.descendant(
              of: dayStrip,
              matching: find.byIcon(Icons.close_rounded),
            ),
            findsOneWidget,
          );
          // Legend exposes only Met, Not met, and Unrecorded (no obsolete upper-limit labels).
          expect(
            find.descendant(
              of: find.byKey(const Key('goal_completion_legend')),
              matching: find.text('Within limit'),
            ),
            findsNothing,
          );
          expect(
            find.descendant(
              of: find.byKey(const Key('goal_completion_legend')),
              matching: find.text('Exceeded'),
            ),
            findsNothing,
          );
          expect(
            find.byKey(const Key('goal_completion_threshold_notice')),
            findsNothing,
          );
          // Accessible per-day labels distinguish recorded vs unrecorded dates.
          expect(
            find.bySemanticsLabel('Calories, Dec 18: Unrecorded'),
            findsOneWidget,
          );
          expect(
            find.bySemanticsLabel('Calories, Dec 23: Unrecorded'),
            findsOneWidget,
          );
          expect(
            find.bySemanticsLabel('Calories, Dec 24: Not met'),
            findsOneWidget,
          );

          final proteinRow = find.byKey(const Key('goal_completion_protein'));
          expect(
            find.descendant(
              of: proteinRow,
              matching: find.text('0 of 1 day met'),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: proteinRow,
              matching: find.text('0% of recorded days'),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: proteinRow,
              matching: find.text(
                '0 met · 1 not met · 6 unrecorded (14% of 7 days)',
              ),
            ),
            findsOneWidget,
          );
          expect(
            find.bySemanticsLabel('Protein, Dec 24: Not met'),
            findsOneWidget,
          );

          // Consistent ml hydration units inside Goal Completion.
          expect(
            find.descendant(
              of: find.byKey(const Key('goal_completion_hydration')),
              matching: find.text('Target: ≥ 1,000 ml'),
            ),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        }
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets(
    'one above-target day and six unrecorded days counts as met with neutral independent over-target note',
    (tester) async {
      final today = DateTime.utc(2026, 12, 24);
      final semanticsHandle = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          _app(
            range: GoalCompletionRange.sevenDays,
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
                  DailyGoalObservation(date: today, actual: 2500),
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
            matching: find.text('1 of 1 day met'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: caloriesRow,
            matching: find.text('100% of recorded days'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: caloriesRow,
            matching: find.text(
              '1 met · 0 not met · 6 unrecorded (14% of 7 days)',
            ),
          ),
          findsOneWidget,
        );
        final overTarget = tester.widget<Text>(
          find.descendant(
            of: caloriesRow,
            matching: find.byKey(
              const Key('goal_completion_calories_over_target'),
            ),
          ),
        );
        expect(overTarget.data, '1 day over target');
        final strip = find.byKey(
          const Key('goal_completion_calories_day_indicators'),
        );
        expect(
          find.descendant(
            of: strip,
            matching: find.byIcon(Icons.arrow_upward_rounded),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: strip,
            matching: find.byIcon(Icons.check_rounded),
          ),
          findsOneWidget,
        );
        expect(find.bySemanticsLabel('Calories, Dec 24: Met'), findsOneWidget);
        expect(
          find.bySemanticsLabel('Calories, Dec 19: Unrecorded'),
          findsOneWidget,
        );
        final overTargetSemantics = find.bySemanticsLabel(
          RegExp(r'1 day over target'),
        );
        expect(overTargetSemantics, findsOneWidget);
        expect(
          tester.getSemantics(overTargetSemantics).label,
          allOf(
            contains('1 of 1 recorded day met'),
            contains('1 day over target.'),
            contains('1 met · 0 not met · 6 unrecorded'),
          ),
        );
        expect(find.bySemanticsLabel('1 day over target'), findsNothing);
        expect(find.byType(LinearProgressIndicator), findsNothing);
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets(
    'multiple met and missed days render mixed day indicators and concise multi-day streaks',
    (tester) async {
      final today = DateTime.utc(2026, 12, 24);
      final semanticsHandle = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          _app(
            range: GoalCompletionRange.sevenDays,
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
                  DailyGoalObservation(date: today, actual: 2000),
                  DailyGoalObservation(
                    date: today.subtract(const Duration(days: 1)),
                    actual: 2000,
                  ),
                  DailyGoalObservation(
                    date: today.subtract(const Duration(days: 3)),
                    actual: 2000,
                  ),
                  DailyGoalObservation(
                    date: today.subtract(const Duration(days: 4)),
                    actual: 2000,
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
            hydration: _source(
              title: 'Hydration goal',
              targets: const {DailyProgressGoalMetric.hydration: 2000},
              days: {
                DailyProgressGoalMetric.hydration: [
                  DailyGoalObservation(
                    date: today.subtract(const Duration(days: 2)),
                    actual: 2500,
                  ),
                  DailyGoalObservation(
                    date: today.subtract(const Duration(days: 3)),
                    actual: 2500,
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
            matching: find.text('4 of 4 days met'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: caloriesRow,
            matching: find.text(
              '4 met · 0 not met · 3 unrecorded (57% of 7 days)',
            ),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: caloriesRow,
            matching: find.text('Current streak: 2 days · Best: 2 days'),
          ),
          findsOneWidget,
        );

        final proteinRow = find.byKey(const Key('goal_completion_protein'));
        expect(
          find.descendant(
            of: proteinRow,
            matching: find.text('3 of 4 days met'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: proteinRow,
            matching: find.text('75% of recorded days'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: proteinRow,
            matching: find.text(
              '3 met · 1 not met · 3 unrecorded (57% of 7 days)',
            ),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: proteinRow,
            matching: find.text('Current streak: 3 days · Best: 3 days'),
          ),
          findsOneWidget,
        );
        final proteinStrip = find.byKey(
          const Key('goal_completion_protein_day_indicators'),
        );
        expect(
          find.descendant(
            of: proteinStrip,
            matching: find.byIcon(Icons.check_rounded),
          ),
          findsNWidgets(3),
        );
        expect(
          find.descendant(
            of: proteinStrip,
            matching: find.byIcon(Icons.close_rounded),
          ),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel('Protein, Dec 21: Not met'),
          findsOneWidget,
        );
        expect(find.bySemanticsLabel('Protein, Dec 22: Met'), findsOneWidget);
        expect(
          find.bySemanticsLabel('Protein, Dec 18: Unrecorded'),
          findsOneWidget,
        );

        // Hydration recorded in the past (no today entry): shows Best streak only.
        expect(
          find.descendant(
            of: find.byKey(const Key('goal_completion_hydration')),
            matching: find.text('Best streak: 2 days'),
          ),
          findsOneWidget,
        );
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets(
    'configured goals with no recorded days show unrecorded indicators without percentages or streaks',
    (tester) async {
      final today = DateTime.utc(2026, 12, 10);
      await tester.pumpWidget(
        _app(
          range: GoalCompletionRange.sevenDays,
          now: today,
          hydration: _source(
            title: 'Hydration goal',
            targets: const {DailyProgressGoalMetric.hydration: 2000},
          ),
        ),
      );
      await tester.pumpAndSettle();

      final hydrationRow = find.byKey(const Key('goal_completion_hydration'));
      expect(
        find.descendant(
          of: hydrationRow,
          matching: find.text('Target: ≥ 2,000 ml'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: hydrationRow,
          matching: find.text('No recorded days'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: hydrationRow,
          matching: find.text(
            '0 met · 0 not met · 7 unrecorded (0% of 7 days)',
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('goal_completion_hydration_adherence_rate')),
        findsNothing,
      );
      final dayStrip = find.byKey(
        const Key('goal_completion_hydration_day_indicators'),
      );
      expect(dayStrip, findsOneWidget);
      expect(
        find.descendant(
          of: dayStrip,
          matching: find.byIcon(Icons.check_rounded),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: dayStrip,
          matching: find.byIcon(Icons.close_rounded),
        ),
        findsNothing,
      );

      // Future-clipped empty window omits indicator strip and reports no eligible days.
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
        find.byKey(const Key('goal_completion_steps_day_indicators')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('goal_completion_steps_window_bar')),
        findsNothing,
      );
    },
  );

  testWidgets(
    '30-day layout uses compact segmented window bar with accessible labels',
    (tester) async {
      final today = DateTime.utc(2026, 12, 10);
      final semanticsHandle = tester.ensureSemantics();
      try {
        final thirtyObservations = [
          for (var offset = 0; offset < 18; offset++)
            DailyGoalObservation(
              date: today.subtract(Duration(days: offset)),
              actual: offset < 12 ? 2000 : 2300,
            ),
        ];
        await tester.pumpWidget(
          _app(
            range: GoalCompletionRange.thirtyDays,
            now: today,
            nutrition: _nutrition(
              targets: const {
                DailyProgressGoalMetric.calories: 2000,
                DailyProgressGoalMetric.protein: null,
                DailyProgressGoalMetric.carbohydrates: null,
                DailyProgressGoalMetric.fat: null,
              },
              days: {DailyProgressGoalMetric.calories: thirtyObservations},
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('30 days vs current targets'), findsOneWidget);
        expect(find.byType(LinearProgressIndicator), findsNothing);
        expect(
          find.byKey(const Key('goal_completion_calories_day_indicators')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('goal_completion_calories_window_bar')),
          findsOneWidget,
        );
        expect(find.text('18 of 18 days met'), findsOneWidget);
        expect(find.text('100% of recorded days'), findsOneWidget);
        expect(
          find.text('18 met · 0 not met · 12 unrecorded (60% of 30 days)'),
          findsOneWidget,
        );
        expect(find.text('6 days over target'), findsOneWidget);
        expect(
          find.bySemanticsLabel(
            'Calories, 30-day window: 18 met, 0 not met, 12 unrecorded.',
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets(
    '30-day segmented bar keeps 1 met, 1 missed, and 28 unrecorded days strictly proportional without minimum-width inflation',
    (tester) async {
      final today = DateTime.utc(2026, 12, 10);
      final semanticsHandle = tester.ensureSemantics();
      addTearDown(() => tester.binding.setSurfaceSize(null));
      try {
        for (final dark in [false, true]) {
          await tester.binding.setSurfaceSize(const Size(320, 900));
          await tester.pumpWidget(
            _app(
              range: GoalCompletionRange.thirtyDays,
              now: today,
              dark: dark,
              hydration: _source(
                title: 'Hydration goal',
                targets: const {DailyProgressGoalMetric.hydration: 2000},
                days: {
                  DailyProgressGoalMetric.hydration: [
                    DailyGoalObservation(date: today, actual: 2200),
                    DailyGoalObservation(
                      date: today.subtract(const Duration(days: 1)),
                      actual: 1200,
                    ),
                  ],
                },
              ),
            ),
          );
          await tester.pumpAndSettle();

          final trackWidth = tester
              .getSize(
                find.byKey(const Key('goal_completion_hydration_window_track')),
              )
              .width;
          final metWidth = tester
              .getSize(
                find.byKey(const Key('goal_completion_hydration_window_met')),
              )
              .width;
          final notMetWidth = tester
              .getSize(
                find.byKey(
                  const Key('goal_completion_hydration_window_not_met'),
                ),
              )
              .width;
          final unrecordedWidth = tester
              .getSize(
                find.byKey(
                  const Key('goal_completion_hydration_window_unrecorded'),
                ),
              )
              .width;

          expect(metWidth, closeTo(trackWidth * (1 / 30), 0.05));
          expect(notMetWidth, closeTo(trackWidth * (1 / 30), 0.05));
          expect(unrecordedWidth, closeTo(trackWidth * (28 / 30), 0.05));
          expect(metWidth, closeTo(notMetWidth, 0.05));
          expect(
            metWidth + notMetWidth + unrecordedWidth,
            closeTo(trackWidth, 0.05),
          );
          expect(
            find.bySemanticsLabel(
              'Hydration, 30-day window: 1 met, 1 not met, 28 unrecorded.',
            ),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull, reason: 'dark=$dark');
        }
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets(
    'segmented bar allocates zero visual space to categories with zero days',
    (tester) async {
      final today = DateTime.utc(2026, 12, 10);
      final semanticsHandle = tester.ensureSemantics();
      addTearDown(() => tester.binding.setSurfaceSize(null));
      try {
        await tester.binding.setSurfaceSize(const Size(360, 900));
        await tester.pumpWidget(
          _app(
            range: GoalCompletionRange.thirtyDays,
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
                  DailyGoalObservation(date: today, actual: 2400),
                ],
              },
            ),
            hydration: _source(
              title: 'Hydration goal',
              targets: const {DailyProgressGoalMetric.hydration: 2000},
              days: const {},
            ),
            steps: _source(
              title: 'Daily steps goal',
              targets: const {DailyProgressGoalMetric.steps: 8000},
              days: {
                DailyProgressGoalMetric.steps: [
                  for (var offset = 0; offset < 30; offset++)
                    DailyGoalObservation(
                      date: today.subtract(Duration(days: offset)),
                      actual: 9000,
                    ),
                ],
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1 met (over target), 0 not met, 29 unrecorded: not_met segment omitted.
        final caloriesTrack = tester
            .getSize(
              find.byKey(const Key('goal_completion_calories_window_track')),
            )
            .width;
        expect(
          tester
              .getSize(
                find.byKey(const Key('goal_completion_calories_window_met')),
              )
              .width,
          closeTo(caloriesTrack * (1 / 30), 0.05),
        );
        expect(
          find.byKey(const Key('goal_completion_calories_window_within_limit')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('goal_completion_calories_window_not_met')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('goal_completion_calories_window_exceeded')),
          findsNothing,
        );
        expect(
          tester
              .getSize(
                find.byKey(
                  const Key('goal_completion_calories_window_unrecorded'),
                ),
              )
              .width,
          closeTo(caloriesTrack * (29 / 30), 0.05),
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('goal_completion_calories')),
            matching: find.text('1 day over target'),
          ),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel(
            'Calories, 30-day window: 1 met, 0 not met, 29 unrecorded.',
          ),
          findsOneWidget,
        );

        // 0 met, 0 not met, 30 unrecorded: met and not_met segments omitted.
        final hydrationTrack = tester
            .getSize(
              find.byKey(const Key('goal_completion_hydration_window_track')),
            )
            .width;
        expect(
          find.byKey(const Key('goal_completion_hydration_window_met')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('goal_completion_hydration_window_not_met')),
          findsNothing,
        );
        expect(
          tester
              .getSize(
                find.byKey(
                  const Key('goal_completion_hydration_window_unrecorded'),
                ),
              )
              .width,
          closeTo(hydrationTrack, 0.05),
        );
        expect(
          find.bySemanticsLabel(
            'Hydration, 30-day window: 0 met, 0 not met, 30 unrecorded.',
          ),
          findsOneWidget,
        );

        // 30 met, 0 not met, 0 unrecorded: not_met and unrecorded segments omitted.
        final stepsTrack = tester
            .getSize(
              find.byKey(const Key('goal_completion_steps_window_track')),
            )
            .width;
        expect(
          find.byKey(const Key('goal_completion_steps_window_not_met')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('goal_completion_steps_window_unrecorded')),
          findsNothing,
        );
        expect(
          tester
              .getSize(
                find.byKey(const Key('goal_completion_steps_window_met')),
              )
              .width,
          closeTo(stepsTrack, 0.05),
        );
        expect(
          find.bySemanticsLabel(
            'Steps, 30-day window: 30 met, 0 not met, 0 unrecorded.',
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets(
    '30-day segmented bar renders balanced distribution equally across met, missed, and unrecorded in light and dark themes',
    (tester) async {
      final today = DateTime.utc(2026, 12, 10);
      final semanticsHandle = tester.ensureSemantics();
      addTearDown(() => tester.binding.setSurfaceSize(null));
      try {
        final balancedObservations = [
          for (var offset = 0; offset < 20; offset++)
            DailyGoalObservation(
              date: today.subtract(Duration(days: offset)),
              actual: offset < 10 ? 9000 : 3000,
            ),
        ];
        for (final dark in [false, true]) {
          await tester.binding.setSurfaceSize(const Size(360, 900));
          await tester.pumpWidget(
            _app(
              range: GoalCompletionRange.thirtyDays,
              now: today,
              dark: dark,
              steps: _source(
                title: 'Daily steps goal',
                targets: const {DailyProgressGoalMetric.steps: 8000},
                days: {DailyProgressGoalMetric.steps: balancedObservations},
              ),
            ),
          );
          await tester.pumpAndSettle();

          final trackWidth = tester
              .getSize(
                find.byKey(const Key('goal_completion_steps_window_track')),
              )
              .width;
          final metWidth = tester
              .getSize(
                find.byKey(const Key('goal_completion_steps_window_met')),
              )
              .width;
          final notMetWidth = tester
              .getSize(
                find.byKey(const Key('goal_completion_steps_window_not_met')),
              )
              .width;
          final unrecordedWidth = tester
              .getSize(
                find.byKey(
                  const Key('goal_completion_steps_window_unrecorded'),
                ),
              )
              .width;

          expect(metWidth, closeTo(trackWidth / 3, 0.05));
          expect(notMetWidth, closeTo(trackWidth / 3, 0.05));
          expect(unrecordedWidth, closeTo(trackWidth / 3, 0.05));
          expect(
            metWidth + notMetWidth + unrecordedWidth,
            closeTo(trackWidth, 0.05),
          );
          expect(
            find.bySemanticsLabel(
              'Steps, 30-day window: 10 met, 10 not met, 10 unrecorded.',
            ),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull, reason: 'dark=$dark');
        }
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets(
    'has no internal range selector, defaults to 30 days, and updates layout when rebuilt with 7 or 30 days',
    (tester) async {
      final today = DateTime.utc(2026, 12, 10);
      final steps = _source(
        title: 'Daily steps goal',
        targets: const {DailyProgressGoalMetric.steps: 8000},
        days: {
          DailyProgressGoalMetric.steps: [
            DailyGoalObservation(date: today, actual: 9000),
            DailyGoalObservation(
              date: today.subtract(const Duration(days: 14)),
              actual: 9000,
            ),
          ],
        },
      );
      Widget buildDefault() => FitTrackMotionScope(
        config: const FitTrackMotionConfig(reducedMotion: true),
        child: MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: SingleChildScrollView(
              child: ProgressGoalCompletionSection(
                now: today,
                nutrition: _source(
                  title: 'Nutrition goals',
                  targets: const {
                    DailyProgressGoalMetric.calories: null,
                    DailyProgressGoalMetric.protein: null,
                    DailyProgressGoalMetric.carbohydrates: null,
                    DailyProgressGoalMetric.fat: null,
                  },
                ),
                hydration: _source(
                  title: 'Hydration goal',
                  targets: const {DailyProgressGoalMetric.hydration: null},
                ),
                steps: steps,
              ),
            ),
          ),
        ),
      );

      await tester.pumpWidget(buildDefault());
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('goal_completion_range_selector')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('goal_completion_range_sevenDays')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('goal_completion_range_thirtyDays')),
        findsNothing,
      );
      expect(find.byType(ChoiceChip), findsNothing);
      expect(find.text('90 days'), findsNothing);
      expect(find.text('All history'), findsNothing);
      expect(find.text('30 days vs current targets'), findsOneWidget);
      expect(
        find.byKey(const Key('goal_completion_steps_window_bar')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('goal_completion_steps_day_indicators')),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('goal_completion_steps')),
          matching: find.text(
            '2 met · 0 not met · 28 unrecorded (7% of 30 days)',
          ),
        ),
        findsOneWidget,
      );

      await tester.pumpWidget(
        _app(range: GoalCompletionRange.sevenDays, now: today, steps: steps),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('goal_completion_range_selector')),
        findsNothing,
      );
      expect(find.byType(ChoiceChip), findsNothing);
      expect(find.text('7 days vs current targets'), findsOneWidget);
      expect(
        find.byKey(const Key('goal_completion_steps_day_indicators')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('goal_completion_steps_window_bar')),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('goal_completion_steps')),
          matching: find.text(
            '1 met · 0 not met · 6 unrecorded (14% of 7 days)',
          ),
        ),
        findsOneWidget,
      );

      await tester.pumpWidget(
        _app(range: GoalCompletionRange.thirtyDays, now: today, steps: steps),
      );
      await tester.pumpAndSettle();

      expect(find.text('30 days vs current targets'), findsOneWidget);
      expect(
        find.byKey(const Key('goal_completion_steps_window_bar')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('goal_completion_steps_day_indicators')),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('goal_completion_steps')),
          matching: find.text(
            '2 met · 0 not met · 28 unrecorded (7% of 30 days)',
          ),
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets('clamps oversized custom dateRange to 30-day maximum window', (
    tester,
  ) async {
    final today = DateTime.utc(2026, 12, 10);
    await tester.pumpWidget(
      _app(
        range: GoalCompletionRange.thirtyDays,
        now: today,
        dateRange: (
          from: today.subtract(const Duration(days: 89)),
          through: today,
        ),
        steps: _source(
          title: 'Daily steps goal',
          targets: const {DailyProgressGoalMetric.steps: 8000},
          days: {
            DailyProgressGoalMetric.steps: [
              DailyGoalObservation(date: today, actual: 9000),
              DailyGoalObservation(
                date: today.subtract(const Duration(days: 29)),
                actual: 9000,
              ),
              // Day 30 (31st calendar day back) must fall outside the clamped 30-day window.
              DailyGoalObservation(
                date: today.subtract(const Duration(days: 30)),
                actual: 9000,
              ),
            ],
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    final stepsRow = find.byKey(const Key('goal_completion_steps'));
    expect(
      find.descendant(
        of: stepsRow,
        matching: find.text(
          '2 met · 0 not met · 28 unrecorded (7% of 30 days)',
        ),
      ),
      findsOneWidget,
    );
  });

  testWidgets(
    'unconfigured metrics stay compact without historical bars, coverage, or streaks',
    (tester) async {
      final today = DateTime.utc(2026, 12, 10);
      await tester.pumpWidget(
        _app(
          range: GoalCompletionRange.sevenDays,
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
                DailyGoalObservation(date: today, actual: 1800),
              ],
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      final configuredHeight = tester
          .getSize(find.byKey(const Key('goal_completion_calories')))
          .height;
      final unconfiguredHeight = tester
          .getSize(find.byKey(const Key('goal_completion_protein')))
          .height;

      expect(unconfiguredHeight, lessThan(configuredHeight));
      final proteinRow = find.byKey(const Key('goal_completion_protein'));
      expect(
        find.descendant(of: proteinRow, matching: find.text('Not configured')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('goal_completion_protein_day_indicators')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('goal_completion_protein_coverage')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('goal_completion_protein_streak')),
        findsNothing,
      );
    },
  );

  testWidgets(
    'unavailable history and target-unavailable states stay distinct and preserve retry',
    (tester) async {
      await tester.pumpWidget(
        _app(
          hydration: _source(
            title: 'Hydration goal',
            unavailable: true,
            targets: const {DailyProgressGoalMetric.hydration: 2000},
          ),
          steps: _source(
            title: 'Daily steps goal',
            targetUnavailable: true,
            targets: const {DailyProgressGoalMetric.steps: 8000},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('History is unavailable; completion cannot be verified.'),
        findsOneWidget,
      );
      expect(find.text('Hydration: target 2,000 ml'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(
        find.byKey(const Key('goal_completion_hydration_window_bar')),
        findsNothing,
      );
      expect(
        find.text('Target unavailable; completion is not assessed.'),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('goal_completion_steps')),
          matching: find.text('Target unavailable'),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('goal_completion_steps_window_bar')),
        findsNothing,
      );

      // Null onRetry hides retry button for unavailable source.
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
      expect(find.text('Hydration: not configured.'), findsOneWidget);
    },
  );

  testWidgets(
    'unauthenticated source clears stale targets, zero-day counts, and manage or retry buttons',
    (tester) async {
      await tester.pumpWidget(
        _app(
          range: GoalCompletionRange.thirtyDays,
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
    'uses single AppCard without nested Cards or extra bordered daily group boxes and keeps group actions tappable',
    (tester) async {
      final today = DateTime.utc(2026, 12, 10);
      var nutritionTaps = 0;
      var hydrationTaps = 0;
      var stepsTaps = 0;

      await tester.pumpWidget(
        _app(
          now: today,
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
                DailyGoalObservation(date: today, actual: 1800),
              ],
              DailyProgressGoalMetric.protein: [
                DailyGoalObservation(date: today, actual: 90),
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
                DailyGoalObservation(date: today, actual: 2000),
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
                DailyGoalObservation(date: today, actual: 8000),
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

      // Daily group sits in a flat Column (not a nested bordered Container).
      expect(
        tester.widget(find.byKey(const Key('goal_completion_daily_group'))),
        isA<Column>(),
      );
      expect(
        find.byKey(const Key('goal_completion_weight_group')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('goal_completion_calories_adherence_panel')),
        findsNothing,
      );

      for (final label in const [
        'Manage nutrition goals',
        'Manage hydration goal',
        'Manage step goal',
      ]) {
        final button = _textButtonWithLabel(label);
        final size = tester.getSize(button);
        expect(size.width, greaterThanOrEqualTo(AppSizes.minimumTapTarget));
        expect(size.height, greaterThanOrEqualTo(AppSizes.minimumTapTarget));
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
    'supports long metric names, 320px narrow layouts, 1.5x–2.0x text scales, light/dark themes, and semantic headers',
    (tester) async {
      final semanticsHandle = tester.ensureSemantics();
      addTearDown(() => tester.binding.setSurfaceSize(null));
      try {
        final today = DateTime.utc(2026, 12, 24);
        for (final dark in [false, true]) {
          for (final width in [320.0, 360.0, 840.0]) {
            for (final textScale in [1.0, 1.5, 2.0]) {
              await tester.binding.setSurfaceSize(Size(width, 900));
              await tester.pumpWidget(
                _app(
                  range: GoalCompletionRange.sevenDays,
                  now: today,
                  dark: dark,
                  textScale: textScale,
                  nutrition: _nutrition(
                    manageLabel: 'Manage nutrition goals',
                    targets: const {
                      DailyProgressGoalMetric.calories: 2000,
                      DailyProgressGoalMetric.protein: 120,
                      DailyProgressGoalMetric.carbohydrates: 250,
                      DailyProgressGoalMetric.fat: 70,
                    },
                    days: {
                      DailyProgressGoalMetric.calories: [
                        DailyGoalObservation(date: today, actual: 2600),
                      ],
                      DailyProgressGoalMetric.protein: [
                        DailyGoalObservation(date: today, actual: 125),
                      ],
                      DailyProgressGoalMetric.carbohydrates: [
                        DailyGoalObservation(date: today, actual: 210),
                      ],
                      DailyProgressGoalMetric.fat: [
                        DailyGoalObservation(date: today, actual: 85),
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
                        DailyGoalObservation(date: today, actual: 12500),
                      ],
                    },
                  ),
                ),
              );
              await tester.pumpAndSettle();

              expect(find.text('Carbohydrates'), findsOneWidget);
              for (final heading in const [
                'Goal completion',
                'Nutrition goals',
                'Hydration goal',
                'Daily steps goal',
              ]) {
                final node = tester.getSemantics(
                  find.bySemanticsLabel(heading),
                );
                expect(node.flagsCollection.isHeader, isTrue);
              }
              expect(
                find.bySemanticsLabel(RegExp('Carbohydrates daily goal')),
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
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets(
    'uses explicit now and dateRange for day indicators and breakdown counts',
    (tester) async {
      final snapshotDay = DateTime.utc(2026, 6, 15);
      final semanticsHandle = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          _app(
            range: GoalCompletionRange.sevenDays,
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
          find.descendant(of: row, matching: find.text('1 of 1 day met')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: row,
            matching: find.text(
              '1 met · 0 not met · 6 unrecorded (14% of 7 days)',
            ),
          ),
          findsOneWidget,
        );
        expect(find.bySemanticsLabel('Hydration, Jun 15: Met'), findsOneWidget);
        expect(
          find.bySemanticsLabel('Hydration, Jun 9: Unrecorded'),
          findsOneWidget,
        );
        expect(find.textContaining('Current streak:'), findsNothing);
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets('hides manage actions while loading', (tester) async {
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
  });

  testWidgets(
    '7-day indicators unify met (at and above target) and not met (below and zero intake) across narrow widths, 200% text scale, and both themes',
    (tester) async {
      final today = DateTime.utc(2026, 12, 25);
      final semanticsHandle = tester.ensureSemantics();
      addTearDown(() => tester.binding.setSurfaceSize(null));
      try {
        for (final width in [320.0, 400.0]) {
          for (final dark in [false, true]) {
            await tester.binding.setSurfaceSize(Size(width, 960));
            await tester.pumpWidget(
              _app(
                range: GoalCompletionRange.sevenDays,
                now: today,
                dark: dark,
                textScale: 2.0,
                nutrition: _nutrition(
                  targets: const {
                    DailyProgressGoalMetric.calories: 1900,
                    DailyProgressGoalMetric.protein: 150,
                    DailyProgressGoalMetric.carbohydrates: null,
                    DailyProgressGoalMetric.fat: null,
                  },
                  days: {
                    DailyProgressGoalMetric.calories: [
                      // Dec 25: 611/1900 -> Not met
                      DailyGoalObservation(date: today, actual: 611),
                      // Dec 24: 1900/1900 -> Met
                      DailyGoalObservation(
                        date: today.subtract(const Duration(days: 1)),
                        actual: 1900,
                      ),
                      // Dec 23: 2100/1900 -> Met (and counted independently in over target)
                      DailyGoalObservation(
                        date: today.subtract(const Duration(days: 2)),
                        actual: 2100,
                      ),
                      // Dec 22: 0/1900 -> Not met (NOT Unrecorded)
                      DailyGoalObservation(
                        date: today.subtract(const Duration(days: 3)),
                        actual: 0,
                      ),
                    ],
                    DailyProgressGoalMetric.protein: [
                      // Dec 25: 120/150 -> Not met
                      DailyGoalObservation(date: today, actual: 120),
                      // Dec 24: 150/150 -> Met
                      DailyGoalObservation(
                        date: today.subtract(const Duration(days: 1)),
                        actual: 150,
                      ),
                      // Dec 23: 180/150 -> Met (and counted independently in over target)
                      DailyGoalObservation(
                        date: today.subtract(const Duration(days: 2)),
                        actual: 180,
                      ),
                    ],
                  },
                ),
              ),
            );
            await tester.pumpAndSettle();

            final caloriesRow = find.byKey(
              const Key('goal_completion_calories'),
            );
            expect(
              find.descendant(
                of: caloriesRow,
                matching: find.text('2 of 4 days met'),
              ),
              findsOneWidget,
            );
            expect(
              find.descendant(
                of: caloriesRow,
                matching: find.text(
                  '2 met · 2 not met · 3 unrecorded (57% of 7 days)',
                ),
              ),
              findsOneWidget,
            );
            expect(
              find.descendant(
                of: caloriesRow,
                matching: find.text('1 day over target'),
              ),
              findsOneWidget,
            );
            final caloriesStrip = find.byKey(
              const Key('goal_completion_calories_day_indicators'),
            );
            expect(
              find.descendant(
                of: caloriesStrip,
                matching: find.byIcon(Icons.check_rounded),
              ),
              findsNWidgets(2),
            );
            expect(
              find.descendant(
                of: caloriesStrip,
                matching: find.byIcon(Icons.close_rounded),
              ),
              findsNWidgets(2),
            );
            expect(
              find.descendant(
                of: caloriesStrip,
                matching: find.byIcon(Icons.horizontal_rule_rounded),
              ),
              findsNothing,
            );
            expect(
              find.descendant(
                of: caloriesStrip,
                matching: find.byIcon(Icons.arrow_upward_rounded),
              ),
              findsNothing,
            );
            expect(
              find.bySemanticsLabel('Calories, Dec 25: Not met'),
              findsOneWidget,
            );
            expect(
              find.bySemanticsLabel('Calories, Dec 24: Met'),
              findsOneWidget,
            );
            expect(
              find.bySemanticsLabel('Calories, Dec 23: Met'),
              findsOneWidget,
            );
            expect(
              find.bySemanticsLabel('Calories, Dec 22: Not met'),
              findsOneWidget,
            );
            expect(
              find.bySemanticsLabel('Calories, Dec 21: Unrecorded'),
              findsOneWidget,
            );
            expect(
              find.bySemanticsLabel('Protein, Dec 25: Not met'),
              findsOneWidget,
            );
            expect(
              find.bySemanticsLabel('Protein, Dec 24: Met'),
              findsOneWidget,
            );
            expect(
              find.bySemanticsLabel('Protein, Dec 23: Met'),
              findsOneWidget,
            );
            expect(
              find.descendant(
                of: find.byKey(const Key('goal_completion_protein')),
                matching: find.text('1 day over target'),
              ),
              findsOneWidget,
            );
            expect(
              tester.takeException(),
              isNull,
              reason: 'width=$width dark=$dark',
            );
          }
        }
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets(
    '30-day breakdown bar keeps met, not met, and unrecorded segments strictly proportional without double-counting over-target days',
    (tester) async {
      final today = DateTime.utc(2026, 12, 25);
      final semanticsHandle = tester.ensureSemantics();
      addTearDown(() => tester.binding.setSurfaceSize(null));
      try {
        const windowDays = 30;
        const exactMet = 3;
        const belowPositive = 6;
        const zeroIntake = 4;
        const overTarget = 2;
        const met = exactMet + overTarget;
        const notMet = belowPositive + zeroIntake;
        const unrecorded = windowDays - met - notMet;
        final observations = <DailyGoalObservation>[];
        var offset = 0;
        for (var i = 0; i < exactMet; i++, offset++) {
          observations.add(
            DailyGoalObservation(
              date: today.subtract(Duration(days: offset)),
              actual: 1900,
            ),
          );
        }
        for (var i = 0; i < belowPositive; i++, offset++) {
          observations.add(
            DailyGoalObservation(
              date: today.subtract(Duration(days: offset)),
              actual: 611,
            ),
          );
        }
        for (var i = 0; i < zeroIntake; i++, offset++) {
          observations.add(
            DailyGoalObservation(
              date: today.subtract(Duration(days: offset)),
              actual: 0,
            ),
          );
        }
        for (var i = 0; i < overTarget; i++, offset++) {
          observations.add(
            DailyGoalObservation(
              date: today.subtract(Duration(days: offset)),
              actual: 2200,
            ),
          );
        }

        for (final dark in [false, true]) {
          await tester.binding.setSurfaceSize(const Size(320, 960));
          await tester.pumpWidget(
            _app(
              range: GoalCompletionRange.thirtyDays,
              now: today,
              dark: dark,
              textScale: 2.0,
              nutrition: _nutrition(
                targets: const {
                  DailyProgressGoalMetric.calories: 1900,
                  DailyProgressGoalMetric.protein: null,
                  DailyProgressGoalMetric.carbohydrates: null,
                  DailyProgressGoalMetric.fat: null,
                },
                days: {DailyProgressGoalMetric.calories: observations},
              ),
            ),
          );
          await tester.pumpAndSettle();

          final trackWidth = tester
              .getSize(
                find.byKey(const Key('goal_completion_calories_window_track')),
              )
              .width;
          final metWidth = tester
              .getSize(
                find.byKey(const Key('goal_completion_calories_window_met')),
              )
              .width;
          final notMetWidth = tester
              .getSize(
                find.byKey(
                  const Key('goal_completion_calories_window_not_met'),
                ),
              )
              .width;
          final unrecordedWidth = tester
              .getSize(
                find.byKey(
                  const Key('goal_completion_calories_window_unrecorded'),
                ),
              )
              .width;

          expect(metWidth, closeTo(trackWidth * (met / windowDays), 0.1));
          expect(notMetWidth, closeTo(trackWidth * (notMet / windowDays), 0.1));
          expect(
            unrecordedWidth,
            closeTo(trackWidth * (unrecorded / windowDays), 0.1),
          );
          expect(
            metWidth + notMetWidth + unrecordedWidth,
            closeTo(trackWidth, 0.1),
          );
          expect(
            find.byKey(
              const Key('goal_completion_calories_window_within_limit'),
            ),
            findsNothing,
          );
          expect(
            find.byKey(const Key('goal_completion_calories_window_exceeded')),
            findsNothing,
          );
          expect(
            find.descendant(
              of: find.byKey(const Key('goal_completion_calories')),
              matching: find.text('2 days over target'),
            ),
            findsOneWidget,
          );
          expect(
            find.bySemanticsLabel(
              'Calories, $windowDays-day window: $met met, $notMet not met, $unrecorded unrecorded.',
            ),
            findsOneWidget,
          );
          expect(
            tester.takeException(),
            isNull,
            reason: 'windowDays=$windowDays dark=$dark',
          );
        }
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets(
    'all five nutrition metrics follow unified below/at/above/zero rules with neutral over-target counts while Steps stays unchanged',
    (tester) async {
      final today = DateTime.utc(2026, 12, 24);
      final semanticsHandle = tester.ensureSemantics();
      try {
        for (final dark in [false, true]) {
          final theme = dark ? AppTheme.dark : AppTheme.light;
          await tester.pumpWidget(
            _app(
              range: GoalCompletionRange.sevenDays,
              now: today,
              dark: dark,
              nutrition: _nutrition(
                targets: const {
                  DailyProgressGoalMetric.calories: 2000,
                  DailyProgressGoalMetric.protein: 120,
                  DailyProgressGoalMetric.carbohydrates: 250,
                  DailyProgressGoalMetric.fat: 70,
                },
                days: {
                  for (final entry in const [
                    (DailyProgressGoalMetric.calories, 2000.0),
                    (DailyProgressGoalMetric.protein, 120.0),
                    (DailyProgressGoalMetric.carbohydrates, 250.0),
                    (DailyProgressGoalMetric.fat, 70.0),
                  ])
                    entry.$1: [
                      // Below target
                      DailyGoalObservation(date: today, actual: entry.$2 * 0.5),
                      // Zero intake (recorded, NOT met)
                      DailyGoalObservation(
                        date: today.subtract(const Duration(days: 1)),
                        actual: 0,
                      ),
                      // Exact target (Met, NOT over target)
                      DailyGoalObservation(
                        date: today.subtract(const Duration(days: 2)),
                        actual: entry.$2,
                      ),
                      // Above target (Met AND over target independently)
                      DailyGoalObservation(
                        date: today.subtract(const Duration(days: 3)),
                        actual: entry.$2 * 1.2,
                      ),
                    ],
                },
              ),
              hydration: _source(
                title: 'Hydration goal',
                targets: const {DailyProgressGoalMetric.hydration: 2000},
                days: {
                  DailyProgressGoalMetric.hydration: [
                    DailyGoalObservation(date: today, actual: 1000),
                    DailyGoalObservation(
                      date: today.subtract(const Duration(days: 1)),
                      actual: 0,
                    ),
                    DailyGoalObservation(
                      date: today.subtract(const Duration(days: 2)),
                      actual: 2000,
                    ),
                    DailyGoalObservation(
                      date: today.subtract(const Duration(days: 3)),
                      actual: 2500,
                    ),
                  ],
                },
              ),
              steps: _source(
                title: 'Daily steps goal',
                targets: const {DailyProgressGoalMetric.steps: 10000},
                days: {
                  DailyProgressGoalMetric.steps: [
                    DailyGoalObservation(date: today, actual: 12000),
                    DailyGoalObservation(
                      date: today.subtract(const Duration(days: 1)),
                      actual: 5000,
                    ),
                  ],
                },
              ),
            ),
          );
          await tester.pumpAndSettle();

          for (final metric in const [
            DailyProgressGoalMetric.calories,
            DailyProgressGoalMetric.protein,
            DailyProgressGoalMetric.carbohydrates,
            DailyProgressGoalMetric.fat,
            DailyProgressGoalMetric.hydration,
          ]) {
            final row = find.byKey(Key('goal_completion_${metric.name}'));
            expect(
              find.descendant(of: row, matching: find.text('2 of 4 days met')),
              findsOneWidget,
              reason: '${metric.name} dark=$dark',
            );
            expect(
              find.descendant(
                of: row,
                matching: find.text('50% of recorded days'),
              ),
              findsOneWidget,
            );
            expect(
              find.descendant(
                of: row,
                matching: find.text(
                  '2 met · 2 not met · 3 unrecorded (57% of 7 days)',
                ),
              ),
              findsOneWidget,
            );
            final overTarget = tester.widget<Text>(
              find.descendant(
                of: row,
                matching: find.byKey(
                  Key('goal_completion_${metric.name}_over_target'),
                ),
              ),
            );
            expect(overTarget.data, '1 day over target');
            expect(overTarget.style?.color, theme.colorScheme.onSurfaceVariant);
            expect(overTarget.style?.color, isNot(theme.colorScheme.error));
          }

          // Steps retains its existing behavior without nutrition over-target detail text.
          final stepsRow = find.byKey(const Key('goal_completion_steps'));
          expect(
            find.descendant(
              of: stepsRow,
              matching: find.text('1 of 2 days met'),
            ),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('goal_completion_steps_over_target')),
            findsNothing,
          );

          // No obsolete upper-limit terminology appears anywhere in the section or semantics.
          expect(find.textContaining('Within limit'), findsNothing);
          expect(find.textContaining('within limit'), findsNothing);
          expect(find.textContaining('Exceeded'), findsNothing);
          expect(find.textContaining('exceeded'), findsNothing);
          expect(find.textContaining('Target: ≤'), findsNothing);
          expect(
            find.byKey(const Key('goal_completion_threshold_notice')),
            findsNothing,
          );
          expect(find.byIcon(Icons.arrow_upward_rounded), findsNothing);
          expect(find.byIcon(Icons.horizontal_rule_rounded), findsNothing);
          expect(tester.takeException(), isNull, reason: 'dark=$dark');
        }
      } finally {
        semanticsHandle.dispose();
      }
    },
  );
}

Widget _app({
  GoalCompletionRange range = GoalCompletionRange.thirtyDays,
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
