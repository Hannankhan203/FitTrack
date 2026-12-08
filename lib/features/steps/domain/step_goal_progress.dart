/// Deterministic snapshot of the selected day's relationship to its goal.
/// A missing daily record remains unknown rather than being treated as a
/// persisted zero count.
final class StepGoalProgress {
  const StepGoalProgress({
    required this.recordedSteps,
    required this.goal,
    required this.remainingSteps,
    required this.achievedPercent,
    required this.visualProgress,
    required this.goalReached,
  });

  final int? recordedSteps;
  final int? goal;
  final int? remainingSteps;

  /// Unclamped percentage for readable copy; may exceed 100 percent.
  final double? achievedPercent;

  /// Clamped value for progress indicators.
  final double visualProgress;
  final bool goalReached;

  bool get hasRecord => recordedSteps != null;
  bool get hasGoal => goal != null;

  factory StepGoalProgress.calculate({int? recordedSteps, int? goal}) {
    if (recordedSteps != null && recordedSteps < 0) {
      throw ArgumentError.value(recordedSteps, 'recordedSteps');
    }
    if (goal != null && goal <= 0) throw ArgumentError.value(goal, 'goal');
    if (recordedSteps == null || goal == null) {
      return StepGoalProgress(
        recordedSteps: recordedSteps,
        goal: goal,
        remainingSteps: null,
        achievedPercent: null,
        visualProgress: 0,
        goalReached: false,
      );
    }
    final ratio = recordedSteps / goal;
    return StepGoalProgress(
      recordedSteps: recordedSteps,
      goal: goal,
      remainingSteps: (goal - recordedSteps).clamp(0, goal).toInt(),
      achievedPercent: ratio * 100,
      visualProgress: ratio.clamp(0.0, 1.0).toDouble(),
      goalReached: recordedSteps >= goal,
    );
  }
}
