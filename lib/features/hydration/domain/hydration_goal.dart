import 'hydration_values.dart';

final class HydrationGoal {
  HydrationGoal({
    required String userId,
    required this.targetMl,
    required DateTime createdAt,
    required DateTime updatedAt,
  }) : userId = hydrationUuid(userId, 'user_id'),
       createdAt = createdAt.toUtc(),
       updatedAt = updatedAt.toUtc() {
    validateHydrationGoal(targetMl);
    if (this.updatedAt.isBefore(this.createdAt)) {
      throw const HydrationValidationException('timestamps');
    }
  }

  final String userId;
  final int targetMl;
  final DateTime createdAt;
  final DateTime updatedAt;

  Map<String, Object?> toJson() => {
    'user_id': userId,
    'target_ml': targetMl,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  factory HydrationGoal.fromJson(Map<String, dynamic> json) => HydrationGoal(
    userId: hydrationRequiredString(json, 'user_id'),
    targetMl: hydrationRequiredInt(json, 'target_ml'),
    createdAt: hydrationRequiredTimestamp(json, 'created_at'),
    updatedAt: hydrationRequiredTimestamp(json, 'updated_at'),
  );
}

final class HydrationGoalDraft {
  HydrationGoalDraft({required this.targetMl}) {
    validateHydrationGoal(targetMl);
  }
  final int targetMl;

  Map<String, Object?> toJson() => {'target_ml': targetMl};
}
