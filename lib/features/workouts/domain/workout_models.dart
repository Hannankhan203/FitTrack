/// Validated workout records. All persisted weights use kilograms (kg).
library;

import '../../../core/constants/safe_integer.dart';

final RegExp _uuid = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
);

void _id(String value, String field) {
  if (!_uuid.hasMatch(value)) throw WorkoutValidationException(field);
}

String? _text(String? value, String field, {int max = 1000}) {
  final cleaned = value?.trim();
  if (cleaned != null && cleaned.length > max) {
    throw WorkoutValidationException(field);
  }
  return cleaned == '' ? null : cleaned;
}

double? _weight(double? value, String field) {
  if (value != null && (!value.isFinite || value < 0)) {
    throw WorkoutValidationException(field);
  }
  return value;
}

DateTime _date(Object? value, String field) {
  if (value is! String) throw WorkoutValidationException(field);
  try {
    return DateTime.parse(value).toUtc();
  } on FormatException {
    throw WorkoutValidationException(field);
  }
}

class WorkoutValidationException implements Exception {
  const WorkoutValidationException(this.field);
  final String field;
  @override
  String toString() => 'Invalid workout field: $field';
}

enum WorkoutSessionStatus { unfinished, completed, abandoned }

/// Polymorphic exercise identity: built-in IDs are stable slugs; custom IDs
/// are UUIDs and must carry the authenticated owner's UUID.
class WorkoutExerciseReference {
  WorkoutExerciseReference({
    required this.exerciseId,
    required this.isCustom,
    this.ownerUserId,
  }) {
    if (exerciseId.trim().isEmpty || exerciseId.length > 100) {
      throw const WorkoutValidationException('exercise_id');
    }
    if (isCustom) {
      if (ownerUserId == null) {
        throw const WorkoutValidationException('exercise_owner_user_id');
      }
      _id(ownerUserId!, 'exercise_owner_user_id');
      _id(exerciseId, 'exercise_id');
    } else if (ownerUserId != null ||
        !RegExp(r'^[a-z0-9]+(?:_[a-z0-9]+)*$').hasMatch(exerciseId)) {
      throw const WorkoutValidationException('exercise_reference');
    }
  }
  final String exerciseId;
  final bool isCustom;
  final String? ownerUserId;
  Map<String, Object?> toJson() => {
    'exercise_id': exerciseId,
    'exercise_source': isCustom ? 'custom' : 'built_in',
    'exercise_owner_id': ownerUserId,
  };
  factory WorkoutExerciseReference.fromJson(Map<String, dynamic> json) =>
      WorkoutExerciseReference(
        exerciseId: json['exercise_id'] as String,
        isCustom: json['exercise_source'] == 'custom',
        ownerUserId: json['exercise_owner_id'] as String?,
      );
}

class WorkoutTemplateExercise {
  WorkoutTemplateExercise({
    required this.id,
    required this.templateId,
    required this.exercise,
    required this.order,
    required this.plannedSets,
    this.targetRepetitions,
    double? targetWeightKg,
    String? notes,
  }) : targetWeightKg = _weight(targetWeightKg, 'target_weight_kg'),
       notes = _text(notes, 'notes') {
    _id(id, 'id');
    _id(templateId, 'template_id');
    if (order < 1 ||
        plannedSets < 1 ||
        (targetRepetitions != null && targetRepetitions! < 1)) {
      throw const WorkoutValidationException('template_exercise_values');
    }
  }
  final String id, templateId;
  final WorkoutExerciseReference exercise;
  final int order, plannedSets;
  final int? targetRepetitions;
  final double? targetWeightKg;
  final String? notes;
  Map<String, Object?> toJson() => {
    'id': id,
    'template_id': templateId,
    ...exercise.toJson(),
    'exercise_order': order,
    'planned_sets': plannedSets,
    'target_repetitions': targetRepetitions,
    'target_weight_kg': targetWeightKg,
    'notes': notes,
  };
  factory WorkoutTemplateExercise.fromJson(Map<String, dynamic> j) =>
      WorkoutTemplateExercise(
        id: j['id'] as String,
        templateId: j['template_id'] as String,
        exercise: WorkoutExerciseReference.fromJson(j),
        order: j['exercise_order'] as int,
        plannedSets: j['planned_sets'] as int,
        targetRepetitions: j['target_repetitions'] as int?,
        targetWeightKg: (j['target_weight_kg'] as num?)?.toDouble(),
        notes: j['notes'] as String?,
      );
}

class WorkoutTemplate {
  WorkoutTemplate({
    required this.id,
    required this.ownerId,
    required String name,
    String? description,
    List<WorkoutTemplateExercise> exercises = const [],
    required DateTime createdAt,
    required DateTime updatedAt,
  }) : name = name.trim(),
       description = _text(description, 'description'),
       exercises = List.unmodifiable(
         [...exercises]..sort((a, b) => a.order.compareTo(b.order)),
       ),
       createdAt = createdAt.toUtc(),
       updatedAt = updatedAt.toUtc() {
    _id(id, 'id');
    _id(ownerId, 'owner_id');
    if (this.name.isEmpty ||
        this.name.length > 100 ||
        this.updatedAt.isBefore(this.createdAt)) {
      throw const WorkoutValidationException('template');
    }
    final orders = <int>{};
    for (final e in this.exercises) {
      if (e.templateId != id ||
          !orders.add(e.order) ||
          (e.exercise.isCustom && e.exercise.ownerUserId != ownerId)) {
        throw const WorkoutValidationException('template_exercises');
      }
    }
  }
  final String id, ownerId, name;
  final String? description;
  final List<WorkoutTemplateExercise> exercises;
  final DateTime createdAt, updatedAt;
  Map<String, Object?> toJson() => {
    'id': id,
    'owner_user_id': ownerId,
    'name': name,
    'description': description,
    'exercises': exercises.map((e) => e.toJson()).toList(),
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };
  factory WorkoutTemplate.fromJson(Map<String, dynamic> j) => WorkoutTemplate(
    id: j['id'] as String,
    ownerId: j['owner_user_id'] as String,
    name: j['name'] as String,
    description: j['description'] as String?,
    exercises: (j['exercises'] as List? ?? const [])
        .map(
          (e) => WorkoutTemplateExercise.fromJson(
            Map<String, dynamic>.from(e as Map),
          ),
        )
        .toList(),
    createdAt: _date(j['created_at'], 'created_at'),
    updatedAt: _date(j['updated_at'], 'updated_at'),
  );
}

class WorkoutSessionExercise {
  WorkoutSessionExercise({
    required this.id,
    required this.sessionId,
    required this.exercise,
    required this.order,
    this.plannedSets = 1,
    this.targetRepetitions,
    double? targetWeightKg,
    String? notes,
  }) : targetWeightKg = _weight(targetWeightKg, 'target_weight_kg'),
       notes = _text(notes, 'notes') {
    _id(id, 'id');
    _id(sessionId, 'session_id');
    if (order < 1 ||
        plannedSets < 1 ||
        (targetRepetitions != null && targetRepetitions! < 1)) {
      throw const WorkoutValidationException('exercise_order');
    }
  }
  final String id, sessionId;
  final WorkoutExerciseReference exercise;
  final int order;
  final int plannedSets;
  final int? targetRepetitions;
  final double? targetWeightKg;
  final String? notes;
  Map<String, Object?> toJson() => {
    'id': id,
    'session_id': sessionId,
    ...exercise.toJson(),
    'exercise_order': order,
    'planned_sets': plannedSets,
    'target_repetitions': targetRepetitions,
    'target_weight_kg': targetWeightKg,
    'notes': notes,
  };
  factory WorkoutSessionExercise.fromJson(Map<String, dynamic> j) =>
      WorkoutSessionExercise(
        id: j['id'] as String,
        sessionId: j['session_id'] as String,
        exercise: WorkoutExerciseReference.fromJson(j),
        order: j['exercise_order'] as int,
        plannedSets: j['planned_sets'] as int? ?? 1,
        targetRepetitions: j['target_repetitions'] as int?,
        targetWeightKg: (j['target_weight_kg'] as num?)?.toDouble(),
        notes: j['notes'] as String?,
      );
}

class WorkoutSession {
  WorkoutSession({
    required this.id,
    required this.ownerId,
    this.sourceTemplateId,
    required String name,
    required DateTime startedAt,
    DateTime? completedAt,
    DateTime? abandonedAt,
    this.estimatedDurationSeconds,
    required this.status,
    String? notes,
  }) : name = name.trim(),
       startedAt = startedAt.toUtc(),
       completedAt = completedAt?.toUtc(),
       abandonedAt = abandonedAt?.toUtc(),
       notes = _text(notes, 'notes') {
    _id(id, 'id');
    _id(ownerId, 'owner_id');
    if (sourceTemplateId != null) _id(sourceTemplateId!, 'source_template_id');
    if (this.name.isEmpty ||
        this.name.length > 100 ||
        (status == WorkoutSessionStatus.completed) !=
            (this.completedAt != null) ||
        (this.completedAt != null &&
            this.completedAt!.isBefore(this.startedAt)) ||
        (estimatedDurationSeconds != null &&
            (status != WorkoutSessionStatus.completed ||
                estimatedDurationSeconds! <= 0 ||
                estimatedDurationSeconds! > maxSafeJavaScriptInteger)) ||
        (this.abandonedAt != null &&
            (status != WorkoutSessionStatus.abandoned ||
                this.abandonedAt!.isBefore(this.startedAt)))) {
      throw const WorkoutValidationException('session');
    }
  }
  final String id, ownerId, name;
  final String? sourceTemplateId, notes;
  final DateTime startedAt;
  final DateTime? completedAt;
  final DateTime? abandonedAt;

  /// Explicit estimate for a manually logged strength exercise. Legacy live
  /// sessions leave this null; their elapsed timestamps are not an estimate.
  final int? estimatedDurationSeconds;
  final WorkoutSessionStatus status;
  Map<String, Object?> toJson() => {
    'id': id,
    'owner_user_id': ownerId,
    'source_template_id': sourceTemplateId,
    'workout_name': name,
    'started_at': startedAt.toIso8601String(),
    'completed_at': completedAt?.toIso8601String(),
    'abandoned_at': abandonedAt?.toIso8601String(),
    'estimated_duration_seconds': estimatedDurationSeconds,
    'status': status.name,
    'notes': notes,
  };
  factory WorkoutSession.fromJson(Map<String, dynamic> j) => WorkoutSession(
    id: j['id'] as String,
    ownerId: j['owner_user_id'] as String,
    sourceTemplateId: j['source_template_id'] as String?,
    name: j['workout_name'] as String,
    startedAt: _date(j['started_at'], 'started_at'),
    completedAt: j['completed_at'] == null
        ? null
        : _date(j['completed_at'], 'completed_at'),
    abandonedAt: j['abandoned_at'] == null
        ? null
        : _date(j['abandoned_at'], 'abandoned_at'),
    estimatedDurationSeconds: j['estimated_duration_seconds'] as int?,
    status: WorkoutSessionStatus.values.byName(j['status'] as String),
    notes: j['notes'] as String?,
  );
}

class WorkoutSetDraft {
  WorkoutSetDraft({
    this.id,
    required this.repetitions,
    required double weightKg,
    this.isCompleted = false,
    String? notes,
  }) : weightKg = _weight(weightKg, 'weight_kg')!,
       notes = _text(notes, 'notes') {
    if (id != null) _id(id!, 'id');
    if (repetitions < 1) {
      throw const WorkoutValidationException('repetitions');
    }
  }

  final String? id;
  final int repetitions;
  final double weightKg;
  final bool isCompleted;
  final String? notes;
}

/// A completed one-exercise strength log. Set rows contain actual entered
/// performance, and duration is a transparent estimate derived from those
/// sets rather than a timer or device measurement.
final class WorkoutManualExerciseDraft {
  WorkoutManualExerciseDraft({
    required this.exercise,
    required String exerciseName,
    required List<WorkoutSetDraft> sets,
  }) : exerciseName = exerciseName.trim(),
       sets = List.unmodifiable(sets),
       estimatedDurationSeconds = WorkoutDurationEstimator.estimate(sets) {
    if (this.exerciseName.isEmpty || this.exerciseName.length > 100) {
      throw const WorkoutValidationException('exercise_name');
    }
    if (this.sets.any(
      (set) =>
          set.id != null ||
          !set.isCompleted ||
          set.repetitions > 2147483647 ||
          set.weightKg > 999999.999,
    )) {
      throw const WorkoutValidationException('manual_exercise_sets');
    }
  }

  final WorkoutExerciseReference exercise;
  final String exerciseName;
  final List<WorkoutSetDraft> sets;
  final int estimatedDurationSeconds;
}

/// A group of completed exercises logged against the selected template.
/// Template targets are intentionally absent: every child contains only the
/// actual values entered for that completed exercise.
final class WorkoutManualTemplateDraft {
  WorkoutManualTemplateDraft({
    required this.templateId,
    required List<WorkoutManualExerciseDraft> exercises,
  }) : exercises = List.unmodifiable(exercises),
       estimatedDurationSeconds = _estimateTotal(exercises) {
    _id(templateId, 'template_id');
    if (this.exercises.isEmpty) {
      throw const WorkoutValidationException('manual_template_exercises');
    }
    final references = <String>{};
    for (final exercise in this.exercises) {
      final reference = exercise.exercise;
      final key = '${reference.isCustom}:${reference.exerciseId}';
      if (!references.add(key)) {
        throw const WorkoutValidationException('duplicate_exercise');
      }
    }
  }

  final String templateId;
  final List<WorkoutManualExerciseDraft> exercises;
  final int estimatedDurationSeconds;

  static int _estimateTotal(List<WorkoutManualExerciseDraft> exercises) {
    var total = 0;
    for (final exercise in exercises) {
      total += exercise.estimatedDurationSeconds;
      if (total > maxSafeJavaScriptInteger) {
        throw const WorkoutValidationException('estimated_duration_seconds');
      }
    }
    return total;
  }
}

/// Deterministic planning estimate, not a measured duration or physiological
/// prediction. The rule is: 3 s per repetition, 60 s between sets, plus 1 s
/// for each 20 kg-repetitions of total entered load volume (rounded up).
abstract final class WorkoutDurationEstimator {
  static const secondsPerRepetition = 3;
  static const secondsBetweenSets = 60;
  static const kgRepetitionsPerLoadSecond = 20;
  static const maxSets = 100;

  static int estimate(List<WorkoutSetDraft> sets) {
    if (sets.isEmpty || sets.length > maxSets) {
      throw const WorkoutValidationException('manual_exercise_sets');
    }
    var seconds = secondsBetweenSets * (sets.length - 1);
    var totalVolume = 0.0;
    for (final set in sets) {
      if (!set.isCompleted || set.id != null) {
        throw const WorkoutValidationException('manual_exercise_sets');
      }
      final volume = set.weightKg * set.repetitions;
      if (!volume.isFinite || volume > maxSafeJavaScriptInteger) {
        throw const WorkoutValidationException('estimated_duration_seconds');
      }
      seconds += secondsPerRepetition * set.repetitions;
      totalVolume += volume;
      if (seconds > maxSafeJavaScriptInteger) {
        throw const WorkoutValidationException('estimated_duration_seconds');
      }
    }
    if (!totalVolume.isFinite) {
      throw const WorkoutValidationException('estimated_duration_seconds');
    }
    seconds += (totalVolume / kgRepetitionsPerLoadSecond).ceil();
    if (seconds > maxSafeJavaScriptInteger) {
      throw const WorkoutValidationException('estimated_duration_seconds');
    }
    if (seconds < 1) {
      throw const WorkoutValidationException('estimated_duration_seconds');
    }
    return seconds;
  }
}

class WorkoutSet {
  WorkoutSet({
    required this.id,
    required this.ownerId,
    required this.sessionExerciseId,
    required this.setNumber,
    required this.repetitions,
    required double weightKg,
    required this.isCompleted,
    String? notes,
    required DateTime createdAt,
    required DateTime updatedAt,
  }) : weightKg = _weight(weightKg, 'weight_kg')!,
       notes = _text(notes, 'notes'),
       createdAt = createdAt.toUtc(),
       updatedAt = updatedAt.toUtc() {
    _id(id, 'id');
    _id(ownerId, 'owner_id');
    _id(sessionExerciseId, 'session_exercise_id');
    if (setNumber < 1 ||
        repetitions < 1 ||
        this.updatedAt.isBefore(this.createdAt)) {
      throw const WorkoutValidationException('set');
    }
  }
  final String id, ownerId, sessionExerciseId;
  final int setNumber, repetitions;
  final double weightKg;
  final bool isCompleted;
  final String? notes;
  final DateTime createdAt, updatedAt;
  Map<String, Object?> toJson() => {
    'id': id,
    'owner_user_id': ownerId,
    'session_exercise_id': sessionExerciseId,
    'set_number': setNumber,
    'repetitions': repetitions,
    'weight_kg': weightKg,
    'is_completed': isCompleted,
    'notes': notes,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };
  factory WorkoutSet.fromJson(Map<String, dynamic> j) => WorkoutSet(
    id: j['id'] as String,
    ownerId: j['owner_user_id'] as String,
    sessionExerciseId: j['session_exercise_id'] as String,
    setNumber: j['set_number'] as int,
    repetitions: j['repetitions'] as int,
    weightKg: (j['weight_kg'] as num).toDouble(),
    isCompleted: j['is_completed'] as bool,
    notes: j['notes'] as String?,
    createdAt: _date(j['created_at'], 'created_at'),
    updatedAt: _date(j['updated_at'], 'updated_at'),
  );
}
