/// Validated workout records with canonical load metadata (kg/lb, total/per_hand,
/// plate_count, resistance_level, bodyweight) and duration provenance.
library;

import '../../../core/constants/safe_integer.dart';
import 'workout_load.dart';

export 'workout_load.dart';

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

DateTime _date(Object? value, String field) {
  if (value is! String) throw WorkoutValidationException(field);
  try {
    return DateTime.parse(value).toUtc();
  } on FormatException {
    throw WorkoutValidationException(field);
  }
}

typedef ResolvedWorkoutLoad = ({
  double? weightKg,
  WorkoutLoadType loadType,
  double loadValue,
  WorkoutLoadUnit loadUnit,
  WorkoutLoadBasis loadBasis,
});

ResolvedWorkoutLoad resolveRequiredWorkoutLoad({
  required double? weightKg,
  required WorkoutLoadType? loadType,
  required double? loadValue,
  required WorkoutLoadUnit? loadUnit,
  required WorkoutLoadBasis? loadBasis,
  required bool allowLegacyUnspecified,
  required String weightField,
  required String loadField,
}) {
  final hasAnyExplicit =
      loadType != null ||
      loadValue != null ||
      loadUnit != null ||
      loadBasis != null;

  if (!hasAnyExplicit) {
    if (weightKg == null ||
        !weightKg.isFinite ||
        weightKg < 0 ||
        weightKg > maxWorkoutMassKg) {
      throw WorkoutValidationException(weightField);
    }
    if (allowLegacyUnspecified) {
      return (
        weightKg: weightKg,
        loadType: WorkoutLoadType.mass,
        loadValue: weightKg,
        loadUnit: WorkoutLoadUnit.kg,
        loadBasis: WorkoutLoadBasis.legacyUnspecified,
      );
    }
    try {
      final rounded = WorkoutLoadNormalizer.roundTo3Decimals(weightKg);
      return (
        weightKg: rounded,
        loadType: WorkoutLoadType.mass,
        loadValue: rounded,
        loadUnit: WorkoutLoadUnit.kg,
        loadBasis: WorkoutLoadBasis.total,
      );
    } on ArgumentError {
      throw WorkoutValidationException(weightField);
    }
  }

  if (loadType == null ||
      loadValue == null ||
      loadUnit == null ||
      loadBasis == null) {
    throw WorkoutValidationException(loadField);
  }
  if (!loadValue.isFinite || loadValue < 0 || loadValue > maxWorkoutLoadValue) {
    throw WorkoutValidationException(loadField);
  }

  switch (loadType) {
    case WorkoutLoadType.mass:
      if (loadBasis == WorkoutLoadBasis.legacyUnspecified) {
        if (!allowLegacyUnspecified ||
            loadUnit != WorkoutLoadUnit.kg ||
            weightKg == null ||
            !weightKg.isFinite ||
            weightKg < 0 ||
            weightKg > maxWorkoutMassKg ||
            (weightKg - loadValue).abs() > 1e-9) {
          throw WorkoutValidationException(loadField);
        }
        return (
          weightKg: weightKg,
          loadType: WorkoutLoadType.mass,
          loadValue: loadValue,
          loadUnit: WorkoutLoadUnit.kg,
          loadBasis: WorkoutLoadBasis.legacyUnspecified,
        );
      }
      if ((loadUnit != WorkoutLoadUnit.kg && loadUnit != WorkoutLoadUnit.lb) ||
          (loadBasis != WorkoutLoadBasis.total &&
              loadBasis != WorkoutLoadBasis.perHand)) {
        throw WorkoutValidationException(loadField);
      }
      final double roundedValue;
      final double canonicalKg;
      try {
        roundedValue = WorkoutLoadNormalizer.roundTo3Decimals(loadValue);
        canonicalKg = WorkoutLoadNormalizer.normalizeMassKg(
          loadValue: loadValue,
          unit: loadUnit,
          basis: loadBasis,
        );
      } on ArgumentError {
        throw WorkoutValidationException(loadField);
      }
      if (weightKg != null &&
          !WorkoutLoadNormalizer.isCanonicalMassMatch(
            persistedWeightKg: weightKg,
            loadValue: loadValue,
            unit: loadUnit,
            basis: loadBasis,
          )) {
        throw WorkoutValidationException(weightField);
      }
      return (
        weightKg: canonicalKg,
        loadType: WorkoutLoadType.mass,
        loadValue: roundedValue,
        loadUnit: loadUnit,
        loadBasis: loadBasis,
      );

    case WorkoutLoadType.plateCount:
      if (loadUnit != WorkoutLoadUnit.plate ||
          loadBasis != WorkoutLoadBasis.notApplicable ||
          weightKg != null) {
        throw WorkoutValidationException(loadField);
      }
      try {
        return (
          weightKg: null,
          loadType: WorkoutLoadType.plateCount,
          loadValue: WorkoutLoadNormalizer.roundTo3Decimals(loadValue),
          loadUnit: WorkoutLoadUnit.plate,
          loadBasis: WorkoutLoadBasis.notApplicable,
        );
      } on ArgumentError {
        throw WorkoutValidationException(loadField);
      }

    case WorkoutLoadType.resistanceLevel:
      if (loadUnit != WorkoutLoadUnit.level ||
          loadBasis != WorkoutLoadBasis.notApplicable ||
          weightKg != null) {
        throw WorkoutValidationException(loadField);
      }
      try {
        return (
          weightKg: null,
          loadType: WorkoutLoadType.resistanceLevel,
          loadValue: WorkoutLoadNormalizer.roundTo3Decimals(loadValue),
          loadUnit: WorkoutLoadUnit.level,
          loadBasis: WorkoutLoadBasis.notApplicable,
        );
      } on ArgumentError {
        throw WorkoutValidationException(loadField);
      }

    case WorkoutLoadType.bodyweight:
      if (loadUnit != WorkoutLoadUnit.none ||
          loadBasis != WorkoutLoadBasis.notApplicable ||
          loadValue != 0 ||
          weightKg != null) {
        throw WorkoutValidationException(loadField);
      }
      return (
        weightKg: null,
        loadType: WorkoutLoadType.bodyweight,
        loadValue: 0,
        loadUnit: WorkoutLoadUnit.none,
        loadBasis: WorkoutLoadBasis.notApplicable,
      );
  }
}

ResolvedWorkoutLoad? resolveOptionalWorkoutLoad({
  required double? weightKg,
  required WorkoutLoadType? loadType,
  required double? loadValue,
  required WorkoutLoadUnit? loadUnit,
  required WorkoutLoadBasis? loadBasis,
  required bool allowLegacyUnspecified,
  required String weightField,
  required String loadField,
}) {
  if (weightKg == null &&
      loadType == null &&
      loadValue == null &&
      loadUnit == null &&
      loadBasis == null) {
    return null;
  }
  return resolveRequiredWorkoutLoad(
    weightKg: weightKg,
    loadType: loadType,
    loadValue: loadValue,
    loadUnit: loadUnit,
    loadBasis: loadBasis,
    allowLegacyUnspecified: allowLegacyUnspecified,
    weightField: weightField,
    loadField: loadField,
  );
}

WorkoutLoadType? _parseLoadType(Object? value, String field) {
  if (value == null) return null;
  if (value is! String) throw WorkoutValidationException(field);
  try {
    return WorkoutLoadType.fromStorage(value);
  } on FormatException {
    throw WorkoutValidationException(field);
  }
}

WorkoutLoadUnit? _parseLoadUnit(Object? value, String field) {
  if (value == null) return null;
  if (value is! String) throw WorkoutValidationException(field);
  try {
    return WorkoutLoadUnit.fromStorage(value);
  } on FormatException {
    throw WorkoutValidationException(field);
  }
}

WorkoutLoadBasis? _parseLoadBasis(Object? value, String field) {
  if (value == null) return null;
  if (value is! String) throw WorkoutValidationException(field);
  try {
    return WorkoutLoadBasis.fromStorage(value);
  } on FormatException {
    throw WorkoutValidationException(field);
  }
}

double? _parseNum(Object? value, String field) {
  if (value == null) return null;
  if (value is! num) throw WorkoutValidationException(field);
  return value.toDouble();
}

ResolvedWorkoutLoad? _parseOptionalTargetLoadFromJson(Map<String, dynamic> j) {
  final hasExplicitKeys =
      j.containsKey('target_load_type') ||
      j.containsKey('target_load_value') ||
      j.containsKey('target_load_unit') ||
      j.containsKey('target_load_basis');
  final weightKg = _parseNum(j['target_weight_kg'], 'target_weight_kg');
  if (!hasExplicitKeys) {
    return resolveOptionalWorkoutLoad(
      weightKg: weightKg,
      loadType: null,
      loadValue: null,
      loadUnit: null,
      loadBasis: null,
      allowLegacyUnspecified: true,
      weightField: 'target_weight_kg',
      loadField: 'target_load',
    );
  }
  final loadType = _parseLoadType(j['target_load_type'], 'target_load_type');
  final loadValue = _parseNum(j['target_load_value'], 'target_load_value');
  final loadUnit = _parseLoadUnit(j['target_load_unit'], 'target_load_unit');
  final loadBasis = _parseLoadBasis(
    j['target_load_basis'],
    'target_load_basis',
  );
  return resolveOptionalWorkoutLoad(
    weightKg: weightKg,
    loadType: loadType,
    loadValue: loadValue,
    loadUnit: loadUnit,
    loadBasis: loadBasis,
    allowLegacyUnspecified: true,
    weightField: 'target_weight_kg',
    loadField: 'target_load',
  );
}

ResolvedWorkoutLoad _parseRequiredSetLoadFromJson(Map<String, dynamic> j) {
  final hasExplicitKeys =
      j.containsKey('load_type') ||
      j.containsKey('load_value') ||
      j.containsKey('load_unit') ||
      j.containsKey('load_basis');
  final weightKg = _parseNum(j['weight_kg'], 'weight_kg');
  if (!hasExplicitKeys) {
    return resolveRequiredWorkoutLoad(
      weightKg: weightKg,
      loadType: null,
      loadValue: null,
      loadUnit: null,
      loadBasis: null,
      allowLegacyUnspecified: true,
      weightField: 'weight_kg',
      loadField: 'load',
    );
  }
  final loadType = _parseLoadType(j['load_type'], 'load_type');
  final loadValue = _parseNum(j['load_value'], 'load_value');
  final loadUnit = _parseLoadUnit(j['load_unit'], 'load_unit');
  final loadBasis = _parseLoadBasis(j['load_basis'], 'load_basis');
  if (loadType == null ||
      loadValue == null ||
      loadUnit == null ||
      loadBasis == null) {
    throw const WorkoutValidationException('load');
  }
  return resolveRequiredWorkoutLoad(
    weightKg: weightKg,
    loadType: loadType,
    loadValue: loadValue,
    loadUnit: loadUnit,
    loadBasis: loadBasis,
    allowLegacyUnspecified: true,
    weightField: 'weight_kg',
    loadField: 'load',
  );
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
  factory WorkoutExerciseReference.fromJson(Map<String, dynamic> json) {
    final rawId = json['exercise_id'];
    final rawSource = json['exercise_source'];
    final rawOwner = json['exercise_owner_id'];
    if (rawId is! String ||
        (rawSource != 'custom' && rawSource != 'built_in') ||
        (rawOwner != null && rawOwner is! String)) {
      throw const WorkoutValidationException('exercise_reference');
    }
    return WorkoutExerciseReference(
      exerciseId: rawId,
      isCustom: rawSource == 'custom',
      ownerUserId: rawOwner as String?,
    );
  }
}

class WorkoutTemplateExercise {
  static const int minTargetRestSeconds = 15;
  static const int maxTargetRestSeconds = 600;

  factory WorkoutTemplateExercise({
    required String id,
    required String templateId,
    required WorkoutExerciseReference exercise,
    required int order,
    required int plannedSets,
    int? targetRepetitions,
    double? targetWeightKg,
    WorkoutLoadType? targetLoadType,
    double? targetLoadValue,
    WorkoutLoadUnit? targetLoadUnit,
    WorkoutLoadBasis? targetLoadBasis,
    int? targetRestSeconds,
    String? notes,
  }) {
    final resolved = resolveOptionalWorkoutLoad(
      weightKg: targetWeightKg,
      loadType: targetLoadType,
      loadValue: targetLoadValue,
      loadUnit: targetLoadUnit,
      loadBasis: targetLoadBasis,
      allowLegacyUnspecified: targetLoadType != null,
      weightField: 'target_weight_kg',
      loadField: 'target_load',
    );
    return WorkoutTemplateExercise._(
      id: id,
      templateId: templateId,
      exercise: exercise,
      order: order,
      plannedSets: plannedSets,
      targetRepetitions: targetRepetitions,
      resolvedLoad: resolved,
      targetRestSeconds: targetRestSeconds,
      notes: notes,
    );
  }

  WorkoutTemplateExercise._({
    required this.id,
    required this.templateId,
    required this.exercise,
    required this.order,
    required this.plannedSets,
    this.targetRepetitions,
    required ResolvedWorkoutLoad? resolvedLoad,
    this.targetRestSeconds,
    String? notes,
  }) : targetWeightKg = resolvedLoad?.weightKg,
       targetLoadType = resolvedLoad?.loadType,
       targetLoadValue = resolvedLoad?.loadValue,
       targetLoadUnit = resolvedLoad?.loadUnit,
       targetLoadBasis = resolvedLoad?.loadBasis,
       notes = _text(notes, 'notes') {
    _id(id, 'id');
    _id(templateId, 'template_id');
    if (order < 1 ||
        plannedSets < 1 ||
        (targetRepetitions != null && targetRepetitions! < 1)) {
      throw const WorkoutValidationException('template_exercise_values');
    }
    if (targetRestSeconds != null &&
        (targetRestSeconds! < minTargetRestSeconds ||
            targetRestSeconds! > maxTargetRestSeconds)) {
      throw const WorkoutValidationException('target_rest_seconds');
    }
  }

  final String id, templateId;
  final WorkoutExerciseReference exercise;
  final int order, plannedSets;
  final int? targetRepetitions;
  final double? targetWeightKg;
  final WorkoutLoadType? targetLoadType;
  final double? targetLoadValue;
  final WorkoutLoadUnit? targetLoadUnit;
  final WorkoutLoadBasis? targetLoadBasis;
  final int? targetRestSeconds;
  final String? notes;

  Map<String, Object?> toJson() => {
    'id': id,
    'template_id': templateId,
    ...exercise.toJson(),
    'exercise_order': order,
    'planned_sets': plannedSets,
    'target_repetitions': targetRepetitions,
    'target_weight_kg': targetWeightKg,
    'target_load_type': targetLoadType?.storageValue,
    'target_load_value': targetLoadValue,
    'target_load_unit': targetLoadUnit?.storageValue,
    'target_load_basis': targetLoadBasis?.storageValue,
    'target_rest_seconds': targetRestSeconds,
    'notes': notes,
  };

  factory WorkoutTemplateExercise.fromJson(Map<String, dynamic> j) =>
      WorkoutTemplateExercise._(
        id: j['id'] as String,
        templateId: j['template_id'] as String,
        exercise: WorkoutExerciseReference.fromJson(j),
        order: j['exercise_order'] as int,
        plannedSets: j['planned_sets'] as int,
        targetRepetitions: j['target_repetitions'] as int?,
        resolvedLoad: _parseOptionalTargetLoadFromJson(j),
        targetRestSeconds: _parseOptionalRestSeconds(
          j['target_rest_seconds'],
        ),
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
  static const int minTargetRestSeconds =
      WorkoutTemplateExercise.minTargetRestSeconds;
  static const int maxTargetRestSeconds =
      WorkoutTemplateExercise.maxTargetRestSeconds;

  factory WorkoutSessionExercise({
    required String id,
    required String sessionId,
    required WorkoutExerciseReference exercise,
    required int order,
    int plannedSets = 1,
    int? targetRepetitions,
    double? targetWeightKg,
    WorkoutLoadType? targetLoadType,
    double? targetLoadValue,
    WorkoutLoadUnit? targetLoadUnit,
    WorkoutLoadBasis? targetLoadBasis,
    int? targetRestSeconds,
    String? notes,
  }) {
    final resolved = resolveOptionalWorkoutLoad(
      weightKg: targetWeightKg,
      loadType: targetLoadType,
      loadValue: targetLoadValue,
      loadUnit: targetLoadUnit,
      loadBasis: targetLoadBasis,
      allowLegacyUnspecified: targetLoadType != null,
      weightField: 'target_weight_kg',
      loadField: 'target_load',
    );
    return WorkoutSessionExercise._(
      id: id,
      sessionId: sessionId,
      exercise: exercise,
      order: order,
      plannedSets: plannedSets,
      targetRepetitions: targetRepetitions,
      resolvedLoad: resolved,
      targetRestSeconds: targetRestSeconds,
      notes: notes,
    );
  }

  WorkoutSessionExercise._({
    required this.id,
    required this.sessionId,
    required this.exercise,
    required this.order,
    this.plannedSets = 1,
    this.targetRepetitions,
    required ResolvedWorkoutLoad? resolvedLoad,
    this.targetRestSeconds,
    String? notes,
  }) : targetWeightKg = resolvedLoad?.weightKg,
       targetLoadType = resolvedLoad?.loadType,
       targetLoadValue = resolvedLoad?.loadValue,
       targetLoadUnit = resolvedLoad?.loadUnit,
       targetLoadBasis = resolvedLoad?.loadBasis,
       notes = _text(notes, 'notes') {
    _id(id, 'id');
    _id(sessionId, 'session_id');
    if (order < 1 ||
        plannedSets < 1 ||
        (targetRepetitions != null && targetRepetitions! < 1)) {
      throw const WorkoutValidationException('exercise_order');
    }
    if (targetRestSeconds != null &&
        (targetRestSeconds! < minTargetRestSeconds ||
            targetRestSeconds! > maxTargetRestSeconds)) {
      throw const WorkoutValidationException('target_rest_seconds');
    }
  }

  final String id, sessionId;
  final WorkoutExerciseReference exercise;
  final int order;
  final int plannedSets;
  final int? targetRepetitions;
  final double? targetWeightKg;
  final WorkoutLoadType? targetLoadType;
  final double? targetLoadValue;
  final WorkoutLoadUnit? targetLoadUnit;
  final WorkoutLoadBasis? targetLoadBasis;
  final int? targetRestSeconds;
  final String? notes;

  Map<String, Object?> toJson() => {
    'id': id,
    'session_id': sessionId,
    ...exercise.toJson(),
    'exercise_order': order,
    'planned_sets': plannedSets,
    'target_repetitions': targetRepetitions,
    'target_weight_kg': targetWeightKg,
    'target_load_type': targetLoadType?.storageValue,
    'target_load_value': targetLoadValue,
    'target_load_unit': targetLoadUnit?.storageValue,
    'target_load_basis': targetLoadBasis?.storageValue,
    'target_rest_seconds': targetRestSeconds,
    'notes': notes,
  };

  factory WorkoutSessionExercise.fromJson(Map<String, dynamic> j) =>
      WorkoutSessionExercise._(
        id: j['id'] as String,
        sessionId: j['session_id'] as String,
        exercise: WorkoutExerciseReference.fromJson(j),
        order: j['exercise_order'] as int,
        plannedSets: j['planned_sets'] as int? ?? 1,
        targetRepetitions: j['target_repetitions'] as int?,
        resolvedLoad: _parseOptionalTargetLoadFromJson(j),
        targetRestSeconds: _parseOptionalRestSeconds(
          j['target_rest_seconds'],
        ),
        notes: j['notes'] as String?,
      );
}

int? _parseOptionalRestSeconds(Object? value) {
  if (value == null) return null;
  if (value is! int) {
    throw const WorkoutValidationException('target_rest_seconds');
  }
  return value;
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
    this.recordedDurationSeconds,
    WorkoutDurationSource? durationSource,
    this.isManualLog = false,
    required this.status,
    String? notes,
  }) : name = name.trim(),
       startedAt = startedAt.toUtc(),
       completedAt = completedAt?.toUtc(),
       abandonedAt = abandonedAt?.toUtc(),
       durationSource =
           durationSource ??
           (recordedDurationSeconds == null
               ? WorkoutDurationSource.none
               : WorkoutDurationSource.userEntered),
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
        (isManualLog && status != WorkoutSessionStatus.completed) ||
        (recordedDurationSeconds == null &&
            this.durationSource != WorkoutDurationSource.none) ||
        (recordedDurationSeconds != null &&
            (status != WorkoutSessionStatus.completed ||
                this.durationSource == WorkoutDurationSource.none ||
                recordedDurationSeconds! <= 0 ||
                recordedDurationSeconds! > maxSafeJavaScriptInteger)) ||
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

  /// Persisted workout duration in seconds when present; interpret strictly via
  /// [durationSource] so measured, user-entered, estimated, and legacy rows stay distinct.
  final int? recordedDurationSeconds;
  final WorkoutDurationSource durationSource;
  final bool isManualLog;
  final WorkoutSessionStatus status;

  bool get hasMeasuredOrUserDuration =>
      recordedDurationSeconds != null &&
      (durationSource == WorkoutDurationSource.activeTimer ||
          durationSource == WorkoutDurationSource.userEntered);

  bool get isEstimatedDuration =>
      recordedDurationSeconds != null &&
      durationSource == WorkoutDurationSource.estimated;

  Map<String, Object?> toJson() => {
    'id': id,
    'owner_user_id': ownerId,
    'source_template_id': sourceTemplateId,
    'workout_name': name,
    'started_at': startedAt.toIso8601String(),
    'completed_at': completedAt?.toIso8601String(),
    'abandoned_at': abandonedAt?.toIso8601String(),
    'recorded_duration_seconds': recordedDurationSeconds,
    'duration_source': durationSource.storageValue,
    'is_manual_log': isManualLog,
    'status': status.name,
    'notes': notes,
  };
  factory WorkoutSession.fromJson(Map<String, dynamic> j) {
    final recorded = j['recorded_duration_seconds'] as int?;
    final WorkoutDurationSource parsedSource;
    if (j.containsKey('duration_source')) {
      final rawSource = j['duration_source'];
      if (rawSource is! String) {
        throw const WorkoutValidationException('duration_source');
      }
      try {
        parsedSource = WorkoutDurationSource.fromStorage(rawSource);
      } on FormatException {
        throw const WorkoutValidationException('duration_source');
      }
    } else {
      parsedSource = recorded == null
          ? WorkoutDurationSource.none
          : WorkoutDurationSource.legacyUnspecified;
    }
    return WorkoutSession(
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
      recordedDurationSeconds: recorded,
      durationSource: parsedSource,
      isManualLog: j['is_manual_log'] as bool? ?? false,
      status: WorkoutSessionStatus.values.byName(j['status'] as String),
      notes: j['notes'] as String?,
    );
  }
}

class WorkoutSetDraft {
  factory WorkoutSetDraft({
    String? id,
    required int repetitions,
    double? weightKg,
    WorkoutLoadType? loadType,
    double? loadValue,
    WorkoutLoadUnit? loadUnit,
    WorkoutLoadBasis? loadBasis,
    bool isCompleted = false,
    String? notes,
  }) {
    final resolved = resolveRequiredWorkoutLoad(
      weightKg: weightKg,
      loadType: loadType,
      loadValue: loadValue,
      loadUnit: loadUnit,
      loadBasis: loadBasis,
      allowLegacyUnspecified: false,
      weightField: 'weight_kg',
      loadField: 'load',
    );
    return WorkoutSetDraft._(
      id: id,
      repetitions: repetitions,
      resolvedLoad: resolved,
      isCompleted: isCompleted,
      notes: notes,
    );
  }

  factory WorkoutSetDraft.mass({
    String? id,
    required int repetitions,
    required double value,
    WorkoutLoadUnit unit = WorkoutLoadUnit.kg,
    WorkoutLoadBasis basis = WorkoutLoadBasis.total,
    bool isCompleted = false,
    String? notes,
  }) => WorkoutSetDraft(
    id: id,
    repetitions: repetitions,
    loadType: WorkoutLoadType.mass,
    loadValue: value,
    loadUnit: unit,
    loadBasis: basis,
    isCompleted: isCompleted,
    notes: notes,
  );

  factory WorkoutSetDraft.plateCount({
    String? id,
    required int repetitions,
    required double plates,
    bool isCompleted = false,
    String? notes,
  }) => WorkoutSetDraft(
    id: id,
    repetitions: repetitions,
    loadType: WorkoutLoadType.plateCount,
    loadValue: plates,
    loadUnit: WorkoutLoadUnit.plate,
    loadBasis: WorkoutLoadBasis.notApplicable,
    isCompleted: isCompleted,
    notes: notes,
  );

  factory WorkoutSetDraft.resistanceLevel({
    String? id,
    required int repetitions,
    required double level,
    bool isCompleted = false,
    String? notes,
  }) => WorkoutSetDraft(
    id: id,
    repetitions: repetitions,
    loadType: WorkoutLoadType.resistanceLevel,
    loadValue: level,
    loadUnit: WorkoutLoadUnit.level,
    loadBasis: WorkoutLoadBasis.notApplicable,
    isCompleted: isCompleted,
    notes: notes,
  );

  factory WorkoutSetDraft.bodyweight({
    String? id,
    required int repetitions,
    bool isCompleted = false,
    String? notes,
  }) => WorkoutSetDraft(
    id: id,
    repetitions: repetitions,
    loadType: WorkoutLoadType.bodyweight,
    loadValue: 0,
    loadUnit: WorkoutLoadUnit.none,
    loadBasis: WorkoutLoadBasis.notApplicable,
    isCompleted: isCompleted,
    notes: notes,
  );

  WorkoutSetDraft._({
    this.id,
    required this.repetitions,
    required ResolvedWorkoutLoad resolvedLoad,
    this.isCompleted = false,
    String? notes,
  }) : weightKg = resolvedLoad.weightKg,
       loadType = resolvedLoad.loadType,
       loadValue = resolvedLoad.loadValue,
       loadUnit = resolvedLoad.loadUnit,
       loadBasis = resolvedLoad.loadBasis,
       notes = _text(notes, 'notes') {
    if (id != null) _id(id!, 'id');
    if (repetitions < 1) {
      throw const WorkoutValidationException('repetitions');
    }
  }

  final String? id;
  final int repetitions;
  final double? weightKg;
  final WorkoutLoadType loadType;
  final double loadValue;
  final WorkoutLoadUnit loadUnit;
  final WorkoutLoadBasis loadBasis;
  final bool isCompleted;
  final String? notes;

  Map<String, Object?> toLoadRpcFields() => {
    'weight_kg': weightKg,
    'load_type': loadType.storageValue,
    'load_value': loadValue,
    'load_unit': loadUnit.storageValue,
    'load_basis': loadBasis.storageValue,
  };
}

/// A completed one-exercise strength log. Set rows and optional duration carry
/// explicit load metadata and duration provenance.
final class WorkoutManualExerciseDraft {
  WorkoutManualExerciseDraft({
    required this.exercise,
    required String exerciseName,
    required List<WorkoutSetDraft> sets,
    this.recordedDurationSeconds,
    WorkoutDurationSource? durationSource,
  }) : exerciseName = exerciseName.trim(),
       sets = List.unmodifiable(sets),
       durationSource =
           durationSource ??
           (recordedDurationSeconds == null
               ? WorkoutDurationSource.none
               : WorkoutDurationSource.userEntered) {
    if (this.exerciseName.isEmpty || this.exerciseName.length > 100) {
      throw const WorkoutValidationException('exercise_name');
    }
    if (this.sets.isEmpty ||
        this.sets.length > maxManualWorkoutSetCount ||
        this.sets.any(
          (set) =>
              set.id != null ||
              !set.isCompleted ||
              set.repetitions > 2147483647 ||
              set.loadBasis == WorkoutLoadBasis.legacyUnspecified ||
              set.loadValue > maxWorkoutLoadValue ||
              (set.weightKg != null && set.weightKg! > maxWorkoutMassKg),
        ) ||
        (recordedDurationSeconds == null &&
            this.durationSource != WorkoutDurationSource.none) ||
        (recordedDurationSeconds != null &&
            (recordedDurationSeconds! <= 0 ||
                recordedDurationSeconds! > maxSafeJavaScriptInteger ||
                (this.durationSource != WorkoutDurationSource.userEntered &&
                    this.durationSource != WorkoutDurationSource.estimated)))) {
      throw const WorkoutValidationException('manual_exercise_sets');
    }
  }

  final WorkoutExerciseReference exercise;
  final String exerciseName;
  final List<WorkoutSetDraft> sets;
  final int? recordedDurationSeconds;
  final WorkoutDurationSource durationSource;
}

/// A group of completed exercises logged against the selected template.
/// Template targets are intentionally absent: every child contains only the
/// actual values entered for that completed exercise.
final class WorkoutManualTemplateDraft {
  WorkoutManualTemplateDraft({
    required this.templateId,
    required List<WorkoutManualExerciseDraft> exercises,
    this.recordedDurationSeconds,
    WorkoutDurationSource? durationSource,
  }) : exercises = List.unmodifiable(exercises),
       durationSource =
           durationSource ??
           (recordedDurationSeconds == null
               ? WorkoutDurationSource.none
               : WorkoutDurationSource.userEntered) {
    _id(templateId, 'template_id');
    if (this.exercises.isEmpty ||
        (recordedDurationSeconds == null &&
            this.durationSource != WorkoutDurationSource.none) ||
        (recordedDurationSeconds != null &&
            (recordedDurationSeconds! <= 0 ||
                recordedDurationSeconds! > maxSafeJavaScriptInteger ||
                (this.durationSource != WorkoutDurationSource.userEntered &&
                    this.durationSource != WorkoutDurationSource.estimated)))) {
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

  /// Optional duration for the complete multi-exercise log, paired with
  /// [durationSource].
  final int? recordedDurationSeconds;
  final WorkoutDurationSource durationSource;
}

const maxManualWorkoutSetCount = 100;

class WorkoutSet {
  factory WorkoutSet({
    required String id,
    required String ownerId,
    required String sessionExerciseId,
    required int setNumber,
    required int repetitions,
    double? weightKg,
    WorkoutLoadType? loadType,
    double? loadValue,
    WorkoutLoadUnit? loadUnit,
    WorkoutLoadBasis? loadBasis,
    required bool isCompleted,
    String? notes,
    required DateTime createdAt,
    required DateTime updatedAt,
  }) {
    final resolved = resolveRequiredWorkoutLoad(
      weightKg: weightKg,
      loadType: loadType,
      loadValue: loadValue,
      loadUnit: loadUnit,
      loadBasis: loadBasis,
      allowLegacyUnspecified: loadType != null,
      weightField: 'weight_kg',
      loadField: 'load',
    );
    return WorkoutSet._(
      id: id,
      ownerId: ownerId,
      sessionExerciseId: sessionExerciseId,
      setNumber: setNumber,
      repetitions: repetitions,
      resolvedLoad: resolved,
      isCompleted: isCompleted,
      notes: notes,
      createdAt: createdAt,
      updatedAt: updatedAt,
    );
  }

  WorkoutSet._({
    required this.id,
    required this.ownerId,
    required this.sessionExerciseId,
    required this.setNumber,
    required this.repetitions,
    required ResolvedWorkoutLoad resolvedLoad,
    required this.isCompleted,
    String? notes,
    required DateTime createdAt,
    required DateTime updatedAt,
  }) : weightKg = resolvedLoad.weightKg,
       loadType = resolvedLoad.loadType,
       loadValue = resolvedLoad.loadValue,
       loadUnit = resolvedLoad.loadUnit,
       loadBasis = resolvedLoad.loadBasis,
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

  /// Canonical total external mass in kilograms when [loadType] is
  /// [WorkoutLoadType.mass], or `null` for non-mass loads.
  final double? weightKg;
  final WorkoutLoadType loadType;
  final double loadValue;
  final WorkoutLoadUnit loadUnit;
  final WorkoutLoadBasis loadBasis;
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
    'load_type': loadType.storageValue,
    'load_value': loadValue,
    'load_unit': loadUnit.storageValue,
    'load_basis': loadBasis.storageValue,
    'is_completed': isCompleted,
    'notes': notes,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  factory WorkoutSet.fromJson(Map<String, dynamic> j) => WorkoutSet._(
    id: j['id'] as String,
    ownerId: j['owner_user_id'] as String,
    sessionExerciseId: j['session_exercise_id'] as String,
    setNumber: j['set_number'] as int,
    repetitions: j['repetitions'] as int,
    resolvedLoad: _parseRequiredSetLoadFromJson(j),
    isCompleted: j['is_completed'] as bool,
    notes: j['notes'] as String?,
    createdAt: _date(j['created_at'], 'created_at'),
    updatedAt: _date(j['updated_at'], 'updated_at'),
  );
}
