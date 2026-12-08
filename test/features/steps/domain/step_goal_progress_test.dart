import 'package:fittrack/features/steps/domain/step_goal_progress.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('distinguishes missing record, explicit zero, and missing goal', () {
    final noRecord = StepGoalProgress.calculate(goal: 8000);
    expect(noRecord.hasRecord, isFalse);
    expect(noRecord.hasGoal, isTrue);
    expect(noRecord.remainingSteps, isNull);
    expect(noRecord.achievedPercent, isNull);

    final zero = StepGoalProgress.calculate(recordedSteps: 0, goal: 8000);
    expect(zero.hasRecord, isTrue);
    expect(zero.remainingSteps, 8000);
    expect(zero.achievedPercent, 0);
    expect(zero.visualProgress, 0);

    final noGoal = StepGoalProgress.calculate(recordedSteps: 400);
    expect(noGoal.hasRecord, isTrue);
    expect(noGoal.hasGoal, isFalse);
    expect(noGoal.remainingSteps, isNull);
  });

  test(
    'calculates remaining and achieved percentage and marks target complete',
    () {
      final progress = StepGoalProgress.calculate(
        recordedSteps: 2500,
        goal: 10000,
      );
      expect(progress.remainingSteps, 7500);
      expect(progress.achievedPercent, 25);
      expect(progress.visualProgress, .25);
      expect(progress.goalReached, isFalse);

      final achieved = StepGoalProgress.calculate(
        recordedSteps: 10000,
        goal: 10000,
      );
      expect(achieved.remainingSteps, 0);
      expect(achieved.achievedPercent, 100);
      expect(achieved.goalReached, isTrue);
    },
  );

  test('preserves over-goal achieved percentage and clamps indicator', () {
    final progress = StepGoalProgress.calculate(
      recordedSteps: 12000,
      goal: 8000,
    );
    expect(progress.remainingSteps, 0);
    expect(progress.achievedPercent, 150);
    expect(progress.visualProgress, 1);
    expect(progress.goalReached, isTrue);
  });

  test(
    'rejects invalid direct calculation inputs and avoids division by zero',
    () {
      expect(
        () => StepGoalProgress.calculate(recordedSteps: -1, goal: 10),
        throwsArgumentError,
      );
      expect(
        () => StepGoalProgress.calculate(recordedSteps: 1, goal: 0),
        throwsArgumentError,
      );
      final noGoal = StepGoalProgress.calculate(recordedSteps: 1, goal: null);
      expect(noGoal.achievedPercent, isNull);
      expect(noGoal.visualProgress, 0);
    },
  );
}
