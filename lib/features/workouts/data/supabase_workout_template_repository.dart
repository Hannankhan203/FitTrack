import '../domain/exercise_repository.dart' as exercises;
import '../domain/workout_models.dart';
import '../domain/workout_repositories.dart';
import 'workout_template_gateway.dart';

/// Owner-scoped template persistence. It derives identity from the gateway's
/// current Supabase session; callers cannot choose a template owner.
class SupabaseWorkoutTemplateRepository implements WorkoutTemplateRepository {
  const SupabaseWorkoutTemplateRepository.withGateway(
    this._gateway,
    this._exerciseRepository,
  );

  final WorkoutTemplateGateway _gateway;
  final exercises.ExerciseRepository _exerciseRepository;

  String? get _userId {
    final id = _gateway.authenticatedUserId;
    return id != null && _uuid.hasMatch(id) ? id : null;
  }

  @override
  Future<WorkoutResult<List<WorkoutTemplate>>> listTemplates() async {
    final userId = _userId;
    if (userId == null) return _failure(WorkoutFailureKind.unauthenticated);
    try {
      final rows = await _gateway.selectTemplates(userId);
      if (!_sameUser(userId)) {
        return _failure(WorkoutFailureKind.ownershipMismatch);
      }
      if (rows.any((row) => !_sameUuid(row['owner_user_id'], userId))) {
        return _failure(WorkoutFailureKind.invalidData);
      }
      final ids = <String>[];
      for (final row in rows) {
        final id = row['id'];
        if (id is! String || !_uuid.hasMatch(id)) {
          return _failure(WorkoutFailureKind.invalidData);
        }
        ids.add(id);
      }
      final exerciseRows = await _gateway.selectExercisesForTemplates(
        userId,
        ids,
      );
      if (!_sameUser(userId)) {
        return _failure(WorkoutFailureKind.ownershipMismatch);
      }
      final rowsByTemplate = <String, List<WorkoutDataRow>>{};
      for (final exerciseRow in exerciseRows) {
        final templateId = exerciseRow['template_id'];
        if (templateId is! String ||
            !_sameUuid(exerciseRow['owner_user_id'], userId) ||
            !ids.contains(templateId)) {
          return _failure(WorkoutFailureKind.invalidData);
        }
        rowsByTemplate.putIfAbsent(templateId, () => []).add(exerciseRow);
      }
      final result = <WorkoutTemplate>[];
      for (final row in rows) {
        final templateId = row['id'] as String;
        final children = rowsByTemplate[templateId] ?? const [];
        if (!_validExerciseRows(userId, children)) {
          return _failure(WorkoutFailureKind.invalidData);
        }
        result.add(WorkoutTemplate.fromJson({...row, 'exercises': children}));
      }
      return WorkoutSuccess(List.unmodifiable(result));
    } on WorkoutGatewayException catch (error) {
      return _failure(_mapGatewayFailure(error.kind));
    } on WorkoutValidationException {
      return _failure(WorkoutFailureKind.invalidData);
    } catch (_) {
      return _failure(
        _sameUser(userId)
            ? WorkoutFailureKind.unexpected
            : WorkoutFailureKind.ownershipMismatch,
      );
    }
  }

  @override
  Future<WorkoutResult<WorkoutTemplate?>> getTemplate(String id) async {
    final userId = _userId;
    if (userId == null) return _failure(WorkoutFailureKind.unauthenticated);
    if (!_uuid.hasMatch(id)) return _failure(WorkoutFailureKind.invalidData);
    try {
      final row = await _gateway.selectTemplate(userId, id);
      if (!_sameUser(userId)) {
        return _failure(WorkoutFailureKind.ownershipMismatch);
      }
      if (row == null) return const WorkoutSuccess(null);
      final template = await _loadTemplate(userId, row);
      if (!_sameUser(userId)) {
        return _failure(WorkoutFailureKind.ownershipMismatch);
      }
      return template == null
          ? _failure(WorkoutFailureKind.invalidData)
          : WorkoutSuccess(template);
    } on WorkoutGatewayException catch (error) {
      return _failure(_mapGatewayFailure(error.kind));
    } on WorkoutValidationException {
      return _failure(WorkoutFailureKind.invalidData);
    } catch (_) {
      return _failure(
        _sameUser(userId)
            ? WorkoutFailureKind.unexpected
            : WorkoutFailureKind.ownershipMismatch,
      );
    }
  }

  @override
  Future<WorkoutResult<WorkoutTemplate>> createTemplate(
    WorkoutTemplateDraft draft,
  ) => _save(draft);

  @override
  Future<WorkoutResult<WorkoutTemplate>> updateTemplate(
    String id,
    WorkoutTemplateDraft draft,
  ) => _save(draft, templateId: id);

  Future<WorkoutResult<WorkoutTemplate>> _save(
    WorkoutTemplateDraft draft, {
    String? templateId,
  }) async {
    final userId = _userId;
    if (userId == null) return _failure(WorkoutFailureKind.unauthenticated);
    if (templateId != null && !_uuid.hasMatch(templateId)) {
      return _failure(WorkoutFailureKind.invalidData);
    }
    try {
      for (final entry in draft.exercises) {
        if (entry.exercise.isCustom) {
          if (!_sameUuid(entry.exercise.ownerUserId, userId)) {
            return _failure(WorkoutFailureKind.ownershipMismatch);
          }
          if (!await _gateway.customExerciseExists(
            userId,
            entry.exercise.exerciseId,
          )) {
            return _failure(WorkoutFailureKind.invalidData);
          }
        } else if (_exerciseRepository.getBuiltInExerciseById(
              entry.exercise.exerciseId,
            ) ==
            null) {
          return _failure(WorkoutFailureKind.invalidData);
        }
        if (!_sameUser(userId)) {
          return _failure(WorkoutFailureKind.ownershipMismatch);
        }
      }

      for (final entry in draft.exercises) {
        if (entry.targetLoadBasis == WorkoutLoadBasis.legacyUnspecified) {
          return _failure(WorkoutFailureKind.invalidData);
        }
        resolveOptionalWorkoutLoad(
          weightKg: entry.targetWeightKg,
          loadType: entry.targetLoadType,
          loadValue: entry.targetLoadValue,
          loadUnit: entry.targetLoadUnit,
          loadBasis: entry.targetLoadBasis,
          allowLegacyUnspecified: false,
          weightField: 'target_weight_kg',
          loadField: 'target_load',
        );
      }

      final values = <String, Object?>{
        'name': draft.name,
        'description': draft.description,
      };
      final exerciseRows = draft.exercises
          .map(
            (entry) => <String, Object?>{
              ...entry.exercise.toJson(),
              'exercise_order': entry.order,
              'planned_sets': entry.plannedSets,
              'target_repetitions': entry.targetRepetitions,
              ...entry.toTargetLoadRpcFields(),
              'target_rest_seconds': entry.targetRestSeconds,
              'notes': entry.notes,
            },
          )
          .toList(growable: false);
      final parent = templateId == null
          ? await _gateway.insertTemplateWithExercises(
              userId,
              values,
              exerciseRows,
            )
          : await _gateway.updateTemplateWithExercises(
              userId,
              templateId,
              values,
              exerciseRows,
            );
      if (!_sameUser(userId)) {
        return _failure(WorkoutFailureKind.ownershipMismatch);
      }
      if (parent == null) return _failure(WorkoutFailureKind.notFound);
      if (!_sameUser(userId)) {
        return _failure(WorkoutFailureKind.ownershipMismatch);
      }
      final saved = await _loadTemplate(userId, parent);
      if (!_sameUser(userId)) {
        return _failure(WorkoutFailureKind.ownershipMismatch);
      }
      return saved == null
          ? _failure(WorkoutFailureKind.invalidData)
          : WorkoutSuccess(saved);
    } on WorkoutGatewayException catch (error) {
      return _failure(_mapGatewayFailure(error.kind));
    } on WorkoutValidationException {
      return _failure(WorkoutFailureKind.invalidData);
    } catch (_) {
      return _failure(
        _sameUser(userId)
            ? WorkoutFailureKind.unexpected
            : WorkoutFailureKind.ownershipMismatch,
      );
    }
  }

  @override
  Future<WorkoutResult<void>> deleteTemplate(String id) async {
    final userId = _userId;
    if (userId == null) return _failure(WorkoutFailureKind.unauthenticated);
    if (!_uuid.hasMatch(id)) return _failure(WorkoutFailureKind.invalidData);
    try {
      final deleted = await _gateway.deleteTemplate(userId, id);
      if (!_sameUser(userId)) {
        return _failure(WorkoutFailureKind.ownershipMismatch);
      }
      return deleted
          ? const WorkoutSuccess(null)
          : _failure(WorkoutFailureKind.notFound);
    } on WorkoutGatewayException catch (error) {
      return _failure(_mapGatewayFailure(error.kind));
    } catch (_) {
      return _failure(
        _sameUser(userId)
            ? WorkoutFailureKind.unexpected
            : WorkoutFailureKind.ownershipMismatch,
      );
    }
  }

  Future<WorkoutTemplate?> _loadTemplate(
    String userId,
    WorkoutDataRow row,
  ) async {
    final id = row['id'];
    if (id is! String) return null;
    final exerciseRows = await _gateway.selectExercises(userId, id);
    if (!_sameUser(userId)) return null;
    if (!_validExerciseRows(userId, exerciseRows)) return null;
    return WorkoutTemplate.fromJson({...row, 'exercises': exerciseRows});
  }

  bool _validExerciseRows(String userId, List<WorkoutDataRow> exerciseRows) {
    for (final entry in exerciseRows) {
      if (!_sameUuid(entry['owner_user_id'], userId)) return false;
      final ref = WorkoutExerciseReference.fromJson(entry);
      if (ref.isCustom) {
        if (!_sameUuid(ref.ownerUserId, userId)) {
          return false;
        }
      } else if (_exerciseRepository.getBuiltInExerciseById(ref.exerciseId) ==
          null) {
        return false;
      }
    }
    return true;
  }

  bool _sameUser(String userId) =>
      _sameUuid(_gateway.authenticatedUserId, userId);

  WorkoutFailureKind _mapGatewayFailure(WorkoutGatewayFailureKind kind) =>
      switch (kind) {
        WorkoutGatewayFailureKind.permissionDenied =>
          WorkoutFailureKind.permissionDenied,
        WorkoutGatewayFailureKind.notFound => WorkoutFailureKind.notFound,
        WorkoutGatewayFailureKind.foreignKeyViolation =>
          WorkoutFailureKind.referenceConflict,
        WorkoutGatewayFailureKind.invalidData => WorkoutFailureKind.invalidData,
        WorkoutGatewayFailureKind.conflict => WorkoutFailureKind.conflict,
        WorkoutGatewayFailureKind.unavailable => WorkoutFailureKind.unavailable,
      };

  WorkoutFailure<T> _failure<T>(WorkoutFailureKind kind) =>
      WorkoutFailure<T>(kind);
}

bool _sameUuid(Object? left, String right) =>
    left is String && left.toLowerCase() == right.toLowerCase();

final RegExp _uuid = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
);
