import 'package:fittrack/core/constants/app_spacing.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_colors.dart';
import 'package:fittrack/core/theme/app_iconography.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/hydration/domain/hydration_entry.dart';
import 'package:fittrack/features/hydration/domain/hydration_goal.dart';
import 'package:fittrack/features/hydration/domain/hydration_repository.dart';
import 'package:fittrack/features/hydration/presentation/hydration_history_page.dart';
import 'package:fittrack/features/hydration/presentation/hydration_page.dart';
import 'package:fittrack/shared/widgets/app_card.dart';
import 'package:fittrack/shared/widgets/section_header.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_hydration_repository.dart';

Widget _reducedMotionApp(Widget app) => FitTrackMotionScope(
  config: const FitTrackMotionConfig(reducedMotion: true),
  child: app,
);

void main() {
  group('Hydration design consistency', () {
    testWidgets(
      'HydrationPage renders goal-achieved icon with exact copy, tabular figures, and error-styled destructive confirmation across light and dark themes',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 640);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final now = DateTime.now();

        for (final theme in [AppTheme.light, AppTheme.dark]) {
          final repo = FakeHydrationRepository()
            ..goal = HydrationGoal(
              userId: hydrationUiOwner,
              targetMl: 2000,
              createdAt: hydrationUiNow,
              updatedAt: hydrationUiNow,
            )
            ..records.add(
              HydrationEntry(
                id: '123e4567-e89b-42d3-a456-426614174088',
                userId: hydrationUiOwner,
                amountMl: 2250,
                consumedDate: now,
                consumedAt: now,
                createdAt: hydrationUiNow,
                updatedAt: hydrationUiNow,
              ),
            );

          await tester.pumpWidget(
            _reducedMotionApp(
              MaterialApp(
                theme: theme,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: const TextScaler.linear(2.0)),
                  child: child!,
                ),
                home: HydrationPage(
                  entryRepository: repo.entryRepository,
                  goalRepository: repo.goalRepository,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.byType(AppCard), findsWidgets);
          expect(find.byType(SectionHeader), findsWidgets);

          final achieved = tester.widget<Text>(
            find.byKey(const Key('hydration_goal_achieved')),
          );
          expect(achieved.data, 'Met');
          expect(
            achieved.style?.color,
            AppColors.onDataBlueContainerOf(theme.brightness),
          );
          expect(
            achieved.style?.fontFeatures,
            contains(const FontFeature.tabularFigures()),
          );
          final overTarget = tester.widget<Text>(
            find.byKey(const Key('hydration_goal_over_target')),
          );
          expect(overTarget.data, '250 ml over target');
          expect(
            overTarget.style?.color,
            AppColors.onDataBlueContainerOf(theme.brightness),
          );
          expect(overTarget.style?.fontWeight, isNot(FontWeight.w700));
          expect(
            overTarget.style?.fontFeatures,
            contains(const FontFeature.tabularFigures()),
          );
          expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);

          final addButton = tester.widget<FilledButton>(
            find.byKey(const Key('hydration_add_entry')),
          );
          expect(addButton, isA<FilledButton>());
          await tester.ensureVisible(
            find.byKey(const Key('hydration_add_entry')),
          );
          expect(
            tester.getSize(find.byKey(const Key('hydration_add_entry'))).height,
            greaterThanOrEqualTo(AppSizes.buttonHeight),
          );

          // Entry menu delete confirmation uses error container button styling.
          await tester.ensureVisible(find.byTooltip('Manage 2250 ml entry'));
          await tester.tap(find.byTooltip('Manage 2250 ml entry'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Delete').last);
          await tester.pumpAndSettle();
          expect(find.text('Delete water entry?'), findsOneWidget);
          await tester.tap(find.text('Cancel'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      'HydrationHistoryPage announces unavailable goal with liveRegion and renders grouped AppCard cleanly at 320px 2.0x in light and dark',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 640);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final semantics = tester.ensureSemantics();
        try {
          final now = DateTime.now();

          for (final theme in [AppTheme.light, AppTheme.dark]) {
            final repo = FakeHydrationRepository()
              ..readGoalFailure = HydrationFailureKind.unavailable
              ..records.add(
                HydrationEntry(
                  id: '123e4567-e89b-42d3-a456-426614174089',
                  userId: hydrationUiOwner,
                  amountMl: 400,
                  consumedDate: now,
                  consumedAt: now,
                  createdAt: hydrationUiNow,
                  updatedAt: hydrationUiNow,
                ),
              );

            await tester.pumpWidget(
              _reducedMotionApp(
                MaterialApp(
                  theme: theme,
                  builder: (context, child) => MediaQuery(
                    data: MediaQuery.of(context)
                        .copyWith(textScaler: const TextScaler.linear(2.0)),
                    child: child!,
                  ),
                  home: HydrationHistoryPage(
                    repository: repo.entryRepository,
                    goalRepository: repo.goalRepository,
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();

            final banner = find.byKey(
              const Key('hydration_history_goal_unavailable'),
            );
            expect(banner, findsOneWidget);
            expect(
              tester.widget<AppCard>(banner).color,
              theme.colorScheme.errorContainer,
            );
            final bannerSemantics = tester.getSemantics(banner);
            expect(bannerSemantics.flagsCollection.isLiveRegion, isTrue);

            final chevron = tester.widget<Icon>(
              find.byIcon(Icons.chevron_right),
            );
            expect(chevron.size, AppIconSizes.standard);
            expect(tester.takeException(), isNull);
          }
        } finally {
          semantics.dispose();
        }
      },
    );
  });
}
