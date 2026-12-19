/// Cardio activity records use UTC timestamps, seconds, kilometers, and kcal.
library;

import '../../../core/constants/safe_integer.dart';
import '../../workouts/domain/workout_models.dart';

final RegExp _uuid = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
);

enum CardioActivityType {
  running('running', 'Running'),
  treadmill('treadmill', 'Treadmill'),
  walking('walking', 'Walking'),
  outdoorCycling('outdoor_cycling', 'Outdoor cycling'),
  stationaryCycling('stationary_cycling', 'Stationary cycling'),
  swimming('swimming', 'Swimming'),
  elliptical('elliptical', 'Elliptical'),
  rowing('rowing', 'Rowing'),
  hiking('hiking', 'Hiking'),
  stairClimbing('stair_climbing', 'Stair climbing'),
  jumpRope('jump_rope', 'Jump rope'),
  other('other', 'Other');

  const CardioActivityType(this.id, this.label);

  final String id;
  final String label;

  static CardioActivityType fromId(String id) => values.firstWhere(
    (type) => type.id == id,
    orElse: () => throw const CardioValidationException('activity_type_id'),
  );
}

/// The central, stable activity-type catalog. Persist [CardioActivityType.id],
/// not its localized/display label.
abstract final class CardioActivityTypes {
  static const List<CardioActivityType> all = CardioActivityType.values;
}

final class CardioValidationException implements Exception {
  const CardioValidationException(this.field);
  final String field;

  @override
  String toString() => 'Invalid cardio activity field: $field';
}

String _requiredUuid(Object? value, String field) {
  if (value is! String || !_uuid.hasMatch(value)) {
    throw CardioValidationException(field);
  }
  return value;
}

DateTime _requiredDate(Object? value, String field) {
  if (value is! String) throw CardioValidationException(field);
  final dateParts = RegExp(r'^(\d{4})-(\d{2})-(\d{2})T').firstMatch(value);
  if (dateParts == null) throw CardioValidationException(field);
  try {
    final parsed = DateTime.parse(value);
    if (parsed.year != int.parse(dateParts[1]!) ||
        parsed.month != int.parse(dateParts[2]!) ||
        parsed.day != int.parse(dateParts[3]!)) {
      throw CardioValidationException(field);
    }
    return parsed.toUtc();
  } on CardioValidationException {
    rethrow;
  } on FormatException {
    throw CardioValidationException(field);
  }
}

String? _optionalText(String? value, String field, {required int maxLength}) {
  final cleaned = value?.trim();
  if (cleaned != null && cleaned.length > maxLength) {
    throw CardioValidationException(field);
  }
  return cleaned == '' ? null : cleaned;
}

double? _distance(double? value) {
  if (value != null && (!value.isFinite || value < 0)) {
    throw const CardioValidationException('distance_km');
  }
  return value;
}

int? _calories(int? value) {
  if (value != null && (value < 0 || value > 2147483647)) {
    throw const CardioValidationException('calories_burned_kcal');
  }
  return value;
}

String? _exerciseNameSnapshot(
  WorkoutExerciseReference? exerciseReference,
  String? exerciseNameSnapshot,
) {
  final cleaned = _optionalText(
    exerciseNameSnapshot,
    'exercise_name_snapshot',
    maxLength: 100,
  );
  if (exerciseReference == null) {
    if (cleaned != null) {
      throw const CardioValidationException('exercise_name_snapshot');
    }
    return null;
  }
  if (cleaned == null) {
    throw const CardioValidationException('exercise_name_snapshot');
  }
  return cleaned;
}

WorkoutExerciseReference? _parseExerciseReference(Map<String, dynamic> json) {
  final rawId = json['exercise_id'];
  final rawSource = json['exercise_source'];
  final rawOwner = json['exercise_owner_id'];
  final rawSnapshot = json['exercise_name_snapshot'];
  final allNull =
      rawId == null &&
      rawSource == null &&
      rawOwner == null &&
      rawSnapshot == null;
  if (allNull) return null;
  if (rawId == null || rawSource == null || rawSnapshot == null) {
    throw const CardioValidationException('exercise_reference');
  }
  try {
    return WorkoutExerciseReference.fromJson({
      'exercise_id': rawId,
      'exercise_source': rawSource,
      'exercise_owner_id': rawOwner,
    });
  } on WorkoutValidationException {
    throw const CardioValidationException('exercise_reference');
  }
}

String? _parseExerciseNameSnapshot(Map<String, dynamic> json) {
  final rawSnapshot = json['exercise_name_snapshot'];
  if (rawSnapshot == null) return null;
  if (rawSnapshot is! String) {
    throw const CardioValidationException('exercise_name_snapshot');
  }
  return rawSnapshot;
}

/// New or edited values. Ownership and database identity are repository-owned.
final class CardioActivityDraft {
  CardioActivityDraft({
    required this.activityType,
    required DateTime activityAt,
    required this.durationSeconds,
    double? distanceKm,
    int? caloriesBurnedKcal,
    String? title,
    String? notes,
    this.exerciseReference,
    String? exerciseNameSnapshot,
  }) : activityAt = activityAt.toUtc(),
       distanceKm = _distance(distanceKm),
       caloriesBurnedKcal = _calories(caloriesBurnedKcal),
       title = _optionalText(title, 'title', maxLength: 100),
       notes = _optionalText(notes, 'notes', maxLength: 1000),
       exerciseNameSnapshot = _exerciseNameSnapshot(
         exerciseReference,
         exerciseNameSnapshot,
       ) {
    if (durationSeconds <= 0 || durationSeconds > maxSafeJavaScriptInteger) {
      throw const CardioValidationException('duration_seconds');
    }
  }

  final CardioActivityType activityType;
  final DateTime activityAt;
  final int durationSeconds;
  final double? distanceKm;

  /// Null means unavailable/unrecorded; zero is an explicitly recorded value.
  final int? caloriesBurnedKcal;
  final String? title;
  final String? notes;

  /// Optional link to a built-in or user-owned custom Exercise Library entry.
  /// Null preserves quick-log and legacy type-only cardio activities.
  final WorkoutExerciseReference? exerciseReference;

  /// Historical display name saved when linking an Exercise Library entry so
  /// past records stay readable after renames or deletions.
  final String? exerciseNameSnapshot;

  Map<String, Object?> toDatabaseJson() => {
    'activity_type_id': activityType.id,
    'title': title,
    'activity_at': activityAt.toIso8601String(),
    'duration_seconds': durationSeconds,
    'distance_km': distanceKm,
    'calories_burned_kcal': caloriesBurnedKcal,
    'notes': notes,
    ...(exerciseReference?.toJson() ??
        const <String, Object?>{
          'exercise_id': null,
          'exercise_source': null,
          'exercise_owner_id': null,
        }),
    'exercise_name_snapshot': exerciseNameSnapshot,
  };
}

/// Persisted cardio activity. Owner identity is returned by storage and cannot
/// be supplied through create/update repository calls.
final class CardioActivity {
  CardioActivity({
    required String id,
    required String ownerUserId,
    required this.activityType,
    required DateTime activityAt,
    required this.durationSeconds,
    double? distanceKm,
    int? caloriesBurnedKcal,
    String? title,
    String? notes,
    this.exerciseReference,
    String? exerciseNameSnapshot,
    required DateTime createdAt,
    required DateTime updatedAt,
  }) : id = _requiredUuid(id, 'id'),
       ownerUserId = _requiredUuid(ownerUserId, 'owner_user_id'),
       activityAt = activityAt.toUtc(),
       distanceKm = _distance(distanceKm),
       caloriesBurnedKcal = _calories(caloriesBurnedKcal),
       title = _optionalText(title, 'title', maxLength: 100),
       notes = _optionalText(notes, 'notes', maxLength: 1000),
       exerciseNameSnapshot = _exerciseNameSnapshot(
         exerciseReference,
         exerciseNameSnapshot,
       ),
       createdAt = createdAt.toUtc(),
       updatedAt = updatedAt.toUtc() {
    if (durationSeconds <= 0 || durationSeconds > maxSafeJavaScriptInteger) {
      throw const CardioValidationException('duration_seconds');
    }
    if (exerciseReference != null &&
        exerciseReference!.isCustom &&
        exerciseReference!.ownerUserId != this.ownerUserId) {
      throw const CardioValidationException('exercise_owner_id');
    }
    if (this.updatedAt.isBefore(this.createdAt)) {
      throw const CardioValidationException('timestamps');
    }
  }

  final String id;
  final String ownerUserId;
  final CardioActivityType activityType;
  final DateTime activityAt;
  final int durationSeconds;
  final double? distanceKm;

  /// Null means unavailable/unrecorded; zero is an explicitly recorded value.
  final int? caloriesBurnedKcal;
  final String? title;
  final String? notes;

  /// Optional link to a built-in or user-owned custom Exercise Library entry.
  /// Null preserves quick-log and legacy type-only cardio activities.
  final WorkoutExerciseReference? exerciseReference;

  /// Historical display name saved when linking an Exercise Library entry so
  /// past records stay readable after renames or deletions.
  final String? exerciseNameSnapshot;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// True when linked to a built-in or custom Exercise Library entry.
  bool get hasExerciseReference => exerciseReference != null;

  /// Primary user-facing title: explicit title, then saved Exercise Library
  /// snapshot name, then cardio activity type label.
  String get displayTitle =>
      title ?? exerciseNameSnapshot ?? activityType.label;

  /// Provenance label for linked Exercise Library entries, or null for
  /// unlinked quick-log and legacy records.
  String? get exerciseSourceLabel {
    final reference = exerciseReference;
    if (reference == null) return null;
    return reference.isCustom ? 'Custom' : 'Built-in';
  }

  /// Non-duplicate metadata tags (provenance, distinct snapshot name, and
  /// distinct activity type) for history, recent logs, and progress summaries.
  List<String> get displayMetadataTags {
    final primary = displayTitle.trim().toLowerCase();
    final tags = <String>[];
    final source = exerciseSourceLabel;
    if (source != null) {
      tags.add(source);
    }
    final snapshot = exerciseNameSnapshot;
    if (snapshot != null && snapshot.trim().toLowerCase() != primary) {
      tags.add(snapshot);
    }
    final typeLabel = activityType.label;
    if (typeLabel.trim().toLowerCase() != primary &&
        (snapshot == null ||
            snapshot.trim().toLowerCase() != typeLabel.trim().toLowerCase())) {
      tags.add(typeLabel);
    }
    return tags;
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'owner_user_id': ownerUserId,
    ...CardioActivityDraft(
      activityType: activityType,
      activityAt: activityAt,
      durationSeconds: durationSeconds,
      distanceKm: distanceKm,
      caloriesBurnedKcal: caloriesBurnedKcal,
      title: title,
      notes: notes,
      exerciseReference: exerciseReference,
      exerciseNameSnapshot: exerciseNameSnapshot,
    ).toDatabaseJson(),
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  factory CardioActivity.fromJson(Map<String, dynamic> json) => CardioActivity(
    id: json['id'] as String,
    ownerUserId: json['owner_user_id'] as String,
    activityType: CardioActivityType.fromId(json['activity_type_id'] as String),
    activityAt: _requiredDate(json['activity_at'], 'activity_at'),
    durationSeconds: json['duration_seconds'] as int,
    distanceKm: (json['distance_km'] as num?)?.toDouble(),
    caloriesBurnedKcal: json['calories_burned_kcal'] as int?,
    title: json['title'] as String?,
    notes: json['notes'] as String?,
    exerciseReference: _parseExerciseReference(json),
    exerciseNameSnapshot: _parseExerciseNameSnapshot(json),
    createdAt: _requiredDate(json['created_at'], 'created_at'),
    updatedAt: _requiredDate(json['updated_at'], 'updated_at'),
  );
}
