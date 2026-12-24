import 'package:fittrack/app/presentation/app_shell.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/home/domain/home_dashboard_repository.dart';
import 'package:fittrack/features/home/presentation/home_dashboard_repository_scope.dart';
import 'package:fittrack/features/home/presentation/home_page.dart';
import 'package:fittrack/features/steps/domain/daily_step_record.dart';
import 'package:fittrack/features/steps/domain/daily_steps_repository.dart';
import 'package:fittrack/features/steps/domain/step_goal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _owner = '123e4567-e89b-42d3-a456-426614174099';

final class _CountingStepsRepository implements DailyStepsRepository {
  int getForDateCalls = 0;
  int listCalls = 0;
  int getGoalCalls = 0;

  @override
  Future<DailyStepsResult<DailyStepRecord?>> getForDate(
    DateTime calendarDate,
  ) async {
    getForDateCalls++;
    return const DailyStepsSuccess(null);
  }

  @override
  Future<DailyStepsResult<List<DailyStepRecord>>> list({
    required DateTime from,
    required DateTime through,
    DateTime? beforeDate,
    int limit = 30,
  }) async {
    listCalls++;
    return const DailyStepsSuccess([]);
  }

  @override
  Future<DailyStepsResult<StepGoal?>> getGoal() async {
    getGoalCalls++;
    return const DailyStepsSuccess(null);
  }

  @override
  Future<DailyStepsResult<DailyStepRecord>> create(
    DailyStepRecordDraft draft,
  ) => throw UnimplementedError();

  @override
  Future<DailyStepsResult<void>> delete(
    String id, {
    DateTime? expectedUpdatedAt,
  }) => throw UnimplementedError();

  @override
  Future<DailyStepsResult<DailyStepRecord>> saveForDate(
    DailyStepRecordDraft draft, {
    String? updateRecordId,
    DateTime? expectedUpdatedAt,
  }) => throw UnimplementedError();

  @override
  Future<DailyStepsResult<StepGoal>> saveGoal(StepGoalDraft draft) =>
      throw UnimplementedError();

  @override
  Future<DailyStepsResult<DailyStepRecord>> update(
    String id,
    DailyStepRecordDraft draft, {
    DateTime? expectedUpdatedAt,
  }) => throw UnimplementedError();
}

void main() {
  testWidgets(
    'Home loads daily data only and does not invoke weekly range loading on initial load or refresh',
    (tester) async {
      final steps = _CountingStepsRepository();
      final repository = HomeDashboardRepository(
        currentUserId: () => _owner,
        steps: steps,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: HomePage(
              dashboardRepository: repository,
              onOpenWorkouts: () {},
              onOpenNutrition: () {},
              onOpenProgress: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(steps.getForDateCalls, 1);
      expect(steps.getGoalCalls, 1);
      expect(steps.listCalls, 0);

      await tester.tap(find.byKey(const Key('home_dashboard_refresh')));
      await tester.pumpAndSettle();

      expect(steps.getForDateCalls, 2);
      expect(steps.listCalls, 0);
      expect(find.text('Weekly activity'), findsNothing);
      expect(
        find.byKey(const Key('home_progress_snapshot_card')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Open Progress action invokes onOpenProgress callback and keeps narrow dark/light layouts overflow-free',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      for (final theme in [AppTheme.light, AppTheme.dark]) {
        for (final width in [320.0, 360.0]) {
          tester.view.physicalSize = Size(width, 760);
          var openedProgress = 0;
          final repository = HomeDashboardRepository(
            currentUserId: () => _owner,
            steps: _CountingStepsRepository(),
          );

          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(1.5)),
                child: child!,
              ),
              home: Scaffold(
                body: HomePage(
                  dashboardRepository: repository,
                  onOpenWorkouts: () {},
                  onOpenNutrition: () {},
                  onOpenProgress: () => openedProgress++,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final openProgressButton = find.byKey(
            const Key('home_open_progress'),
          );
          await tester.ensureVisible(openProgressButton);
          await tester.pumpAndSettle();

          expect(
            tester.getSize(openProgressButton).height,
            greaterThanOrEqualTo(48),
          );
          await tester.tap(openProgressButton);
          await tester.pump();

          expect(openedProgress, 1);
          expect(
            find.byKey(const Key('home_open_workouts')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('home_open_nutrition')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('home_open_hydration')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('home_open_daily_steps')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('home_open_weight_management')),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        }
      }
    },
  );

  testWidgets(
    'AppShell Open Progress button selects the Progress destination without pushing a route',
    (tester) async {
      tester.view.physicalSize = const Size(400, 840);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final steps = _CountingStepsRepository();
      final repository = HomeDashboardRepository(
        currentUserId: () => _owner,
        steps: steps,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: HomeDashboardRepositoryScope(
            repository: repository,
            child: const AppShell(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final navBarBefore = tester.widget<NavigationBar>(
        find.byKey(const Key('app_navigation_bar')),
      );
      expect(navBarBefore.selectedIndex, 0);
      expect(steps.listCalls, 0);

      final openProgress = find.byKey(const Key('home_open_progress'));
      await tester.ensureVisible(openProgress);
      await tester.pump();
      await tester.tap(openProgress);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final navBarAfter = tester.widget<NavigationBar>(
        find.byKey(const Key('app_navigation_bar')),
      );
      expect(navBarAfter.selectedIndex, 3);
      expect(find.byType(AppShell), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
