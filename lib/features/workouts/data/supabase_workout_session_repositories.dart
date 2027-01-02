import '../domain/exercise_repository.dart' as exercise_domain;
import '../domain/exercise.dart' as exercise_model;
import '../domain/workout_models.dart';
import '../domain/workout_repositories.dart';
import 'workout_session_gateway.dart';
import 'workout_template_gateway.dart';

typedef WorkoutTemplateLookup =
    Future<WorkoutResult<WorkoutTemplate?>> Function(String id);

/// Session persistence derives its owner from the Supabase session and passes
/// that ID only to owner-filtered reads. RPC writes independently use auth.uid().
class SupabaseWorkoutSessionRepository
    implements
        WorkoutSessionRepository,
        WorkoutHistoryRepository,
        WorkoutAnalyticsRepository {
  const SupabaseWorkoutSessionRepository(
    this._gateway,
    this._exercises, {
    required this._getTemplate,
  });

  final WorkoutSessionGateway _gateway;
  final exercise_domain.ExerciseRepository _exercises;
  final WorkoutTemplateLookup _getTemplate;

  @override
  Future<WorkoutResult<WorkoutAnalyticsData>> analytics({
    DateTime? from,
    DateTime? through,
  }) async {
    final userId = _userId;
    if (userId == null) return _failure(WorkoutFailureKind.unauthenticated);
    if (from != null && through != null && !from.isBefore(through)) {
      return _failure(WorkoutFailureKind.invalidData);
    }
    const pageSize = 50;
    const maxPages = 100;
    final records = <WorkoutAnalyticsRecord>[];
    final seenRows = <String>{};
    DateTime? after;
    String? afterId;
    var partial = false;
    try {
      for (var pageNumber = 0; pageNumber < maxPages; pageNumber++) {
        final rows = await _gateway.selectAnalytics(
          userId,
          from: from,
          through: through,
          after: after,
          afterId: afterId,
          limit: pageSize,
        );
        if (!_sameUser(userId)) {
          return _failure(WorkoutFailureKind.ownershipMismatch);
        }
        final pageSessions = <WorkoutSession>[];
        for (final row in rows) {
          final rawSession = row['session_record'];
          if (rawSession is! Map) {
            return _failure(WorkoutFailureKind.invalidData);
          }
          final sessionJson = rawSession;
          final session = WorkoutSession.fromJson(
            Map<String, dynamic>.from(sessionJson),
          );
          if (!_sameUuid(session.ownerId, userId) ||
              session.status != WorkoutSessionStatus.completed) {
            return _failure(WorkoutFailureKind.invalidData);
          }
          if (pageSessions.isEmpty || pageSessions.last.id != session.id) {
            if (pageSessions.isNotEmpty &&
                _compareAnalyticsSession(pageSessions.last, session) >= 0) {
              partial = true;
              break;
            }
            if (after != null &&
                _compareAnalyticsCursor(session, after, afterId!) <= 0) {
              partial = true;
              break;
            }
            pageSessions.add(session);
          }
          final rawExercise = row['exercise_record'];
          if (rawExercise != null && rawExercise is! Map) {
            return _failure(WorkoutFailureKind.invalidData);
          }
          final exerciseJson = rawExercise as Map?;
          WorkoutSessionExercise? exercise;
          final rawCategoryId = row['category_id'];
          if (rawCategoryId != null && rawCategoryId is! String) {
            return _failure(WorkoutFailureKind.invalidData);
          }
          String? categoryId = rawCategoryId as String?;
          if (exerciseJson != null) {
            final exerciseData = Map<String, dynamic>.from(exerciseJson);
            exercise = _parseExercise(exerciseData, session.id, userId);
            if (exercise == null) {
              return _failure(WorkoutFailureKind.invalidData);
            }
            categoryId ??= _exercises
                .getBuiltInExerciseById(exercise.exercise.exerciseId)
                ?.categoryId;
          }
          final rawSet = row['set_record'];
          if (rawSet != null && rawSet is! Map) {
            return _failure(WorkoutFailureKind.invalidData);
          }
          final setJson = rawSet as Map?;
          WorkoutSet? set;
          if (setJson != null) {
            if (exercise == null) {
              return _failure(WorkoutFailureKind.invalidData);
            }
            final setData = Map<String, dynamic>.from(setJson);
            if (!_sameUuid(setData['owner_user_id'], userId) ||
                setData['session_exercise_id'] != exercise.id) {
              return _failure(WorkoutFailureKind.invalidData);
            }
            set = WorkoutSet.fromJson(setData);
          }
          final rowIdentity =
              '${session.id}:${exercise?.id ?? ''}:${set?.id ?? ''}';
          if (!seenRows.add(rowIdentity)) continue;
          records.add(
            WorkoutAnalyticsRecord(
              session: session,
              exercise: exercise,
              set: set,
              categoryId: categoryId,
            ),
          );
        }
        if (partial || rows.isEmpty) break;
        if (pageSessions.isEmpty) {
          partial = true;
          break;
        }
        final last = pageSessions.last;
        if (pageSessions.length < pageSize) break;
        after = last.startedAt;
        afterId = last.id;
        if (pageNumber == maxPages - 1) partial = true;
      }
      return WorkoutSuccess(
        WorkoutAnalyticsData(records: records, isPartial: partial),
      );
    } on WorkoutGatewayException catch (error) {
      if (!_sameUser(userId)) {
        return _failure(WorkoutFailureKind.ownershipMismatch);
      }
      if (records.isNotEmpty) {
        return WorkoutSuccess(
          WorkoutAnalyticsData(records: records, isPartial: true),
        );
      }
      return _failure(_map(error.kind));
    } on WorkoutValidationException {
      if (!_sameUser(userId)) {
        return _failure(WorkoutFailureKind.ownershipMismatch);
      }
      if (records.isNotEmpty) {
        return WorkoutSuccess(
          WorkoutAnalyticsData(records: records, isPartial: true),
        );
      }
      return _failure(WorkoutFailureKind.invalidData);
    } catch (_) {
      if (records.isNotEmpty && _sameUser(userId)) {
        return WorkoutSuccess(
          WorkoutAnalyticsData(records: records, isPartial: true),
        );
      }
      return _failure(
        _sameUser(userId)
            ? WorkoutFailureKind.unexpected
            : WorkoutFailureKind.ownershipMismatch,
      );
    }
  }

  @override
  Future<WorkoutResult<List<WorkoutSession>>> history({
    WorkoutSessionStatus? status,
    DateTime? from,
    DateTime? through,
    WorkoutSession? before,
    int limit = 20,
  }) async {
    final userId = _userId;
    if (userId == null) return _failure(WorkoutFailureKind.unauthenticated);
    if (status == WorkoutSessionStatus.unfinished ||
        limit < 1 ||
        limit > 100 ||
        (from != null && through != null && from.isAfter(through))) {
      return _failure(WorkoutFailureKind.invalidData);
    }
    if (before != null) {
      if (!_sameUuid(before.ownerId, userId)) {
        return _failure(WorkoutFailureKind.ownershipMismatch);
      }
      if (before.status == WorkoutSessionStatus.unfinished) {
        return _failure(WorkoutFailureKind.invalidData);
      }
    }
    try {
      final rows = await _gateway.selectHistory(
        userId,
        status: status?.name,
        from: from,
        through: through,
        before: before?.startedAt,
        beforeId: before?.id,
        limit: limit,
      );
      if (!_sameUser(userId)) {
        return _failure(WorkoutFailureKind.ownershipMismatch);
      }
      final sessions = <WorkoutSession>[];
      for (final row in rows) {
        if (!_sameUuid(row['owner_user_id'], userId) ||
            row['status'] == 'unfinished') {
          return _failure(WorkoutFailureKind.invalidData);
        }
        final session = WorkoutSession.fromJson(row);
        if (status != null && session.status != status) {
          return _failure(WorkoutFailureKind.invalidData);
        }
        sessions.add(session);
      }
      sessions.sort((a, b) {
        final dateOrder = b.startedAt.compareTo(a.startedAt);
        return dateOrder == 0 ? b.id.compareTo(a.id) : dateOrder;
      });
      return WorkoutSuccess(List.unmodifiable(sessions));
    } on WorkoutGatewayException catch (error) {
      return _failure(
        _sameUser(userId)
            ? _map(error.kind)
            : WorkoutFailureKind.ownershipMismatch,
      );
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
  Future<WorkoutResult<List<WorkoutSessionExercise>>> exercisesForSessions(
    List<String> sessionIds,
  ) async {
    final userId = _userId;
    if (userId == null) return _failure(WorkoutFailureKind.unauthenticated);
    if (sessionIds.any((id) => !_uuid.hasMatch(id)) ||
        sessionIds.toSet().length != sessionIds.length) {
      return _failure(WorkoutFailureKind.invalidData);
    }
    if (sessionIds.isEmpty) return const WorkoutSuccess([]);
    try {
      final rows = await _gateway.selectExercisesForSessions(
        userId,
        sessionIds,
      );
      if (!_sameUser(userId)) {
        return _failure(WorkoutFailureKind.ownershipMismatch);
      }
      final output = <WorkoutSessionExercise>[];
      for (final row in rows) {
        final rawSessionId = row['session_id'];
        if (rawSessionId is! String) {
          return _failure(WorkoutFailureKind.invalidData);
        }
        final sessionId = rawSessionId;
        if (!_sameUuid(row['owner_user_id'], userId) ||
            !sessionIds.contains(sessionId)) {
          return _failure(WorkoutFailureKind.invalidData);
        }
        final item = _parseExercise(row, sessionId, userId);
        if (item == null) return _failure(WorkoutFailureKind.invalidData);
        output.add(item);
      }
      return WorkoutSuccess(List.unmodifiable(output));
    } on WorkoutGatewayException catch (error) {
      return _failure(
        _sameUser(userId)
            ? _map(error.kind)
            : WorkoutFailureKind.ownershipMismatch,
      );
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
  Future<WorkoutResult<List<WorkoutPreviousPerformance>>> previousPerformance(
    String sessionId,
  ) async {
    final userId = _userId;
    if (userId == null) return _failure(WorkoutFailureKind.unauthenticated);
    if (!_uuid.hasMatch(sessionId)) {
      return _failure(WorkoutFailureKind.invalidData);
    }
    try {
      final rows = await _gateway.selectPreviousPerformance(userId, sessionId);
      if (!_sameUser(userId)) {
        return _failure(WorkoutFailureKind.ownershipMismatch);
      }
      final values = <WorkoutPreviousPerformance>[];
      for (final row in rows) {
        if (!_sameUuid(row['current_owner_user_id'], userId)) {
          return _failure(WorkoutFailureKind.invalidData);
        }
        final rawPreviousSession = row['previous_session'];
        final rawPreviousExercise = row['previous_exercise'];
        final rawCurrentExerciseRowId = row['current_exercise_row_id'];
        if ((rawPreviousSession != null && rawPreviousSession is! Map) ||
            (rawPreviousExercise != null && rawPreviousExercise is! Map) ||
            rawCurrentExerciseRowId is! String) {
          return _failure(WorkoutFailureKind.invalidData);
        }
        final previousSessionJson = rawPreviousSession as Map?;
        final previousExerciseJson = rawPreviousExercise as Map?;
        final session = previousSessionJson == null
            ? null
            : WorkoutSession.fromJson(
                Map<String, dynamic>.from(previousSessionJson),
              );
        final exercise = previousExerciseJson == null
            ? null
            : WorkoutSessionExercise.fromJson(
                Map<String, dynamic>.from(previousExerciseJson),
              );
        if (session != null &&
            (!_sameUuid(session.ownerId, userId) ||
                session.status != WorkoutSessionStatus.completed)) {
          return _failure(WorkoutFailureKind.invalidData);
        }
        values.add(
          WorkoutPreviousPerformance(
            currentExerciseId: rawCurrentExerciseRowId,
            previousSession: session,
            previousExercise: exercise,
          ),
        );
      }
      return WorkoutSuccess(List.unmodifiable(values));
    } on WorkoutGatewayException catch (error) {
      return _failure(
        _sameUser(userId)
            ? _map(error.kind)
            : WorkoutFailureKind.ownershipMismatch,
      );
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

  String? get _userId {
    final id = _gateway.authenticatedUserId;
    return id != null && _uuid.hasMatch(id) ? id : null;
  }

  @override
  Future<WorkoutResult<WorkoutSession>> logManualExercise(
    WorkoutManualExerciseDraft draft,
  ) async {
    final userId = _userId;
    if (userId == null) return _failure(WorkoutFailureKind.unauthenticated);
    if (draft.exercise.isCustom &&
        !_sameUuid(draft.exercise.ownerUserId, userId)) {
      return _failure(WorkoutFailureKind.ownershipMismatch);
    }
    if (!_knownExercise(draft.exercise)) {
      return _failure(WorkoutFailureKind.invalidData);
    }
    try {
      for (final set in draft.sets) {
        if (set.loadBasis == WorkoutLoadBasis.legacyUnspecified) {
          return _failure(WorkoutFailureKind.invalidData);
        }
        resolveRequiredWorkoutLoad(
          weightKg: set.weightKg,
          loadType: set.loadType,
          loadValue: set.loadValue,
          loadUnit: set.loadUnit,
          loadBasis: set.loadBasis,
          allowLegacyUnspecified: false,
          weightField: 'weight_kg',
          loadField: 'load',
        );
      }
      final row = await _gateway.logManualExercise(
        userId,
        {
          ...draft.exercise.toJson(),
          'exercise_name': draft.exerciseName,
          'recorded_duration_seconds': draft.recordedDurationSeconds,
          'duration_source': draft.durationSource.storageValue,
        },
        [
          for (var index = 0; index < draft.sets.length; index++)
            {
              'set_number': index + 1,
              'repetitions': draft.sets[index].repetitions,
              ...draft.sets[index].toLoadRpcFields(),
              'is_completed': true,
              'notes': draft.sets[index].notes,
            },
        ],
      );
      if (!_sameUser(userId)) {
        return _failure(WorkoutFailureKind.ownershipMismatch);
      }
      final session = _parseSession(row, userId);
      if (session == null ||
          session.status != WorkoutSessionStatus.completed ||
          !session.isManualLog ||
          session.recordedDurationSeconds != draft.recordedDurationSeconds ||
          session.durationSource != draft.durationSource ||
          session.name != draft.exerciseName) {
        return _failure(WorkoutFailureKind.invalidData);
      }
      return WorkoutSuccess(session);
    } on WorkoutGatewayException catch (error) {
      return _failure(
        _sameUser(userId)
            ? _map(error.kind)
            : WorkoutFailureKind.ownershipMismatch,
      );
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
  Future<WorkoutResult<WorkoutSession>> logManualTemplate(
    WorkoutManualTemplateDraft draft,
  ) async {
    final userId = _userId;
    if (userId == null) return _failure(WorkoutFailureKind.unauthenticated);
    try {
      final templateResult = await _getTemplate(draft.templateId);
      if (!_sameUser(userId)) {
        return _failure(WorkoutFailureKind.ownershipMismatch);
      }
      switch (templateResult) {
        case WorkoutFailure<WorkoutTemplate?>(:final kind):
          return _failure(kind);
        case WorkoutSuccess<WorkoutTemplate?>(value: null):
          return _failure(WorkoutFailureKind.notFound);
        case WorkoutSuccess<WorkoutTemplate?>(:final value):
          final template = value!;
          if (!_sameUuid(template.ownerId, userId)) {
            return _failure(WorkoutFailureKind.ownershipMismatch);
          }
          if (template.exercises.length != draft.exercises.length) {
            return _failure(WorkoutFailureKind.conflict);
          }

          final builtIns = _exercises.getAllBuiltInExercises();
          final needsCustom = draft.exercises.any(
            (item) => item.exercise.isCustom,
          );
          final customResult = needsCustom
              ? await _exercises.getCustomExercises()
              : const exercise_domain.ExerciseRepositorySuccess<
                  List<exercise_model.Exercise>
                >([]);
          if (!_sameUser(userId)) {
            return _failure(WorkoutFailureKind.ownershipMismatch);
          }
          final customExercises = switch (customResult) {
            exercise_domain.ExerciseRepositorySuccess<
              List<exercise_model.Exercise>
            >(
              :final value,
            ) =>
              value,
            exercise_domain.ExerciseRepositoryFailure<
              List<exercise_model.Exercise>
            >() =>
              null,
          };
          if (customExercises == null) {
            return _failure(WorkoutFailureKind.unavailable);
          }
          final available = [...builtIns, ...customExercises];

          for (var index = 0; index < draft.exercises.length; index++) {
            final actual = draft.exercises[index];
            final planned = template.exercises[index];
            if (!_sameExerciseReference(actual.exercise, planned.exercise)) {
              return _failure(WorkoutFailureKind.conflict);
            }
            if (actual.exercise.isCustom &&
                !_sameUuid(actual.exercise.ownerUserId, userId)) {
              return _failure(WorkoutFailureKind.ownershipMismatch);
            }
            final resolved = available.where((exercise) {
              return exercise.id == actual.exercise.exerciseId &&
                  (exercise.source == exercise_model.ExerciseSource.custom) ==
                      actual.exercise.isCustom;
            }).firstOrNull;
            if (resolved == null ||
                resolved.type == exercise_model.ExerciseType.cardio) {
              return _failure(WorkoutFailureKind.invalidData);
            }
          }

          for (final actual in draft.exercises) {
            for (final set in actual.sets) {
              if (set.loadBasis == WorkoutLoadBasis.legacyUnspecified) {
                return _failure(WorkoutFailureKind.invalidData);
              }
              resolveRequiredWorkoutLoad(
                weightKg: set.weightKg,
                loadType: set.loadType,
                loadValue: set.loadValue,
                loadUnit: set.loadUnit,
                loadBasis: set.loadBasis,
                allowLegacyUnspecified: false,
                weightField: 'weight_kg',
                loadField: 'load',
              );
            }
          }

          final row = await _gateway.logManualTemplate(
            userId,
            template.id,
            [
              for (var index = 0; index < draft.exercises.length; index++)
                {
                  ...draft.exercises[index].exercise.toJson(),
                  'exercise_order': index + 1,
                  'sets': [
                    for (
                      var setIndex = 0;
                      setIndex < draft.exercises[index].sets.length;
                      setIndex++
                    )
                      {
                        'set_number': setIndex + 1,
                        'repetitions':
                            draft.exercises[index].sets[setIndex].repetitions,
                        ...draft.exercises[index].sets[setIndex]
                            .toLoadRpcFields(),
                        'is_completed': true,
                        'notes': draft.exercises[index].sets[setIndex].notes,
                      },
                  ],
                },
            ],
            draft.recordedDurationSeconds,
            durationSource: draft.durationSource.storageValue,
          );
          if (!_sameUser(userId)) {
            return _failure(WorkoutFailureKind.ownershipMismatch);
          }
          final session = _parseSession(row, userId);
          if (session == null ||
              session.status != WorkoutSessionStatus.completed ||
              session.sourceTemplateId != template.id ||
              !session.isManualLog ||
              session.recordedDurationSeconds !=
                  draft.recordedDurationSeconds ||
              session.durationSource != draft.durationSource ||
              session.name != template.name) {
            return _failure(WorkoutFailureKind.invalidData);
          }
          return WorkoutSuccess(session);
      }
    } on WorkoutGatewayException catch (error) {
      return _failure(
        _sameUser(userId)
            ? _map(error.kind)
            : WorkoutFailureKind.ownershipMismatch,
      );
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
  Future<WorkoutResult<void>> deleteManualExercise(String sessionId) async {
    final userId = _userId;
    if (userId == null) return _failure(WorkoutFailureKind.unauthenticated);
    if (!_uuid.hasMatch(sessionId)) {
      return _failure(WorkoutFailureKind.invalidData);
    }
    try {
      await _gateway.deleteManualExercise(userId, sessionId);
      return _sameUser(userId)
          ? const WorkoutSuccess(null)
          : _failure(WorkoutFailureKind.ownershipMismatch);
    } on WorkoutGatewayException catch (error) {
      return _failure(
        _sameUser(userId)
            ? _map(error.kind)
            : WorkoutFailureKind.ownershipMismatch,
      );
    } catch (_) {
      return _failure(
        _sameUser(userId)
            ? WorkoutFailureKind.unexpected
            : WorkoutFailureKind.ownershipMismatch,
      );
    }
  }

  @override
  Future<WorkoutResult<WorkoutSession>> startSession({
    String? templateId,
    String? name,
  }) async {
    final userId = _userId;
    if (userId == null) return _failure(WorkoutFailureKind.unauthenticated);
    try {
      if (templateId != null) {
        if (!_uuid.hasMatch(templateId)) {
          return _failure(WorkoutFailureKind.invalidData);
        }
        final templateResult = await _getTemplate(templateId);
        if (!_sameUser(userId)) {
          return _failure(WorkoutFailureKind.ownershipMismatch);
        }
        switch (templateResult) {
          case WorkoutFailure<WorkoutTemplate?>(:final kind):
            return _failure(kind);
          case WorkoutSuccess<WorkoutTemplate?>(value: null):
            return _failure(WorkoutFailureKind.notFound);
          case WorkoutSuccess<WorkoutTemplate?>(:final value):
            for (final entry in value!.exercises) {
              if (!_knownExercise(entry.exercise)) {
                return _failure(WorkoutFailureKind.invalidData);
              }
            }
        }
      }
      final cleanedName = name?.trim();
      if (cleanedName != null &&
          (cleanedName.isEmpty || cleanedName.length > 100)) {
        return _failure(WorkoutFailureKind.invalidData);
      }
      final row = await _gateway.startSession(
        userId,
        templateId: templateId,
        name: cleanedName,
      );
      if (!_sameUser(userId)) {
        return _failure(WorkoutFailureKind.ownershipMismatch);
      }
      final session = _parseSession(row, userId);
      if (session == null) return _failure(WorkoutFailureKind.invalidData);
      return WorkoutSuccess(session);
    } on WorkoutGatewayException catch (error) {
      return _failure(
        _sameUser(userId)
            ? _map(error.kind)
            : WorkoutFailureKind.ownershipMismatch,
      );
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
  Future<WorkoutResult<WorkoutSession?>> activeSession() async {
    final userId = _userId;
    if (userId == null) return _failure(WorkoutFailureKind.unauthenticated);
    try {
      final row = await _gateway.selectActiveSession(userId);
      if (!_sameUser(userId)) {
        return _failure(WorkoutFailureKind.ownershipMismatch);
      }
      if (row == null) return const WorkoutSuccess(null);
      final session = _parseSession(row, userId);
      return session == null
          ? _failure(WorkoutFailureKind.invalidData)
          : WorkoutSuccess(session);
    } on WorkoutGatewayException catch (error) {
      return _failure(
        _sameUser(userId)
            ? _map(error.kind)
            : WorkoutFailureKind.ownershipMismatch,
      );
    } catch (_) {
      return _failure(
        _sameUser(userId)
            ? WorkoutFailureKind.unexpected
            : WorkoutFailureKind.ownershipMismatch,
      );
    }
  }

  @override
  Future<WorkoutResult<WorkoutSession?>> getSession(String id) async {
    final userId = _userId;
    if (userId == null) return _failure(WorkoutFailureKind.unauthenticated);
    if (!_uuid.hasMatch(id)) return _failure(WorkoutFailureKind.invalidData);
    try {
      final row = await _gateway.selectSession(userId, id);
      if (!_sameUser(userId)) {
        return _failure(WorkoutFailureKind.ownershipMismatch);
      }
      if (row == null) return const WorkoutSuccess(null);
      final session = _parseSession(row, userId);
      return session == null
          ? _failure(WorkoutFailureKind.invalidData)
          : WorkoutSuccess(session);
    } on WorkoutGatewayException catch (error) {
      return _failure(
        _sameUser(userId)
            ? _map(error.kind)
            : WorkoutFailureKind.ownershipMismatch,
      );
    } catch (_) {
      return _failure(
        _sameUser(userId)
            ? WorkoutFailureKind.unexpected
            : WorkoutFailureKind.ownershipMismatch,
      );
    }
  }

  @override
  Future<WorkoutResult<WorkoutSession>> updateSession(
    String id, {
    required String name,
    required String? notes,
  }) async {
    final userId = _userId;
    if (userId == null) return _failure(WorkoutFailureKind.unauthenticated);
    final cleanName = name.trim();
    if (!_uuid.hasMatch(id) ||
        cleanName.isEmpty ||
        cleanName.length > 100 ||
        (notes?.trim().length ?? 0) > 1000) {
      return _failure(WorkoutFailureKind.invalidData);
    }
    try {
      final row = await _gateway.updateActiveSession(
        userId,
        id,
        cleanName,
        notes?.trim().isEmpty == true ? null : notes?.trim(),
      );
      if (!_sameUser(userId)) {
        return _failure(WorkoutFailureKind.ownershipMismatch);
      }
      final session = _parseSession(row, userId);
      return session == null
          ? _failure(WorkoutFailureKind.invalidData)
          : WorkoutSuccess(session);
    } on WorkoutGatewayException catch (error) {
      return _failure(
        _sameUser(userId)
            ? _map(error.kind)
            : WorkoutFailureKind.ownershipMismatch,
      );
    } catch (_) {
      return _failure(
        _sameUser(userId)
            ? WorkoutFailureKind.unexpected
            : WorkoutFailureKind.ownershipMismatch,
      );
    }
  }

  @override
  Future<WorkoutResult<WorkoutSession>> completeSession(
    String id, {
    int? recordedDurationSeconds,
    WorkoutDurationSource durationSource = WorkoutDurationSource.none,
  }) {
    if (!isValidActiveCompletionDuration(
      recordedDurationSeconds: recordedDurationSeconds,
      durationSource: durationSource,
    )) {
      return Future.value(_failure(WorkoutFailureKind.invalidData));
    }
    return _finish(
      id,
      'completed',
      recordedDurationSeconds: recordedDurationSeconds,
      durationSource: durationSource,
    );
  }

  @override
  Future<WorkoutResult<WorkoutSession>> abandonSession(String id) => _finish(
    id,
    'abandoned',
    recordedDurationSeconds: null,
    durationSource: WorkoutDurationSource.none,
  );

  Future<WorkoutResult<WorkoutSession>> _finish(
    String id,
    String status, {
    required int? recordedDurationSeconds,
    required WorkoutDurationSource durationSource,
  }) async {
    final userId = _userId;
    if (userId == null) return _failure(WorkoutFailureKind.unauthenticated);
    if (!_uuid.hasMatch(id)) return _failure(WorkoutFailureKind.invalidData);
    try {
      final row = await _gateway.finishSession(
        userId,
        id,
        status,
        recordedDurationSeconds: recordedDurationSeconds,
        durationSource: durationSource.storageValue,
      );
      if (!_sameUser(userId)) {
        return _failure(WorkoutFailureKind.ownershipMismatch);
      }
      final session = _parseSession(row, userId);
      if (session == null ||
          session.status.name != status ||
          session.recordedDurationSeconds != recordedDurationSeconds ||
          session.durationSource != durationSource) {
        return _failure(WorkoutFailureKind.invalidData);
      }
      return WorkoutSuccess(session);
    } on WorkoutGatewayException catch (error) {
      return _failure(
        _sameUser(userId)
            ? _map(error.kind)
            : WorkoutFailureKind.ownershipMismatch,
      );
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
  Future<WorkoutResult<List<WorkoutSessionExercise>>> sessionExercises(
    String sessionId,
  ) async {
    final userId = _userId;
    if (userId == null) return _failure(WorkoutFailureKind.unauthenticated);
    if (!_uuid.hasMatch(sessionId)) {
      return _failure(WorkoutFailureKind.invalidData);
    }
    try {
      final rows = await _gateway.selectSessionExercises(userId, sessionId);
      if (!_sameUser(userId)) {
        return _failure(WorkoutFailureKind.ownershipMismatch);
      }
      final result = <WorkoutSessionExercise>[];
      for (final row in rows) {
        final item = _parseExercise(row, sessionId, userId);
        if (item == null) return _failure(WorkoutFailureKind.invalidData);
        result.add(item);
      }
      return WorkoutSuccess(List.unmodifiable(result));
    } on WorkoutGatewayException catch (error) {
      return _failure(
        _sameUser(userId)
            ? _map(error.kind)
            : WorkoutFailureKind.ownershipMismatch,
      );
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
  Future<WorkoutResult<WorkoutSessionExercise>> addExercise(
    String sessionId,
    WorkoutSessionExerciseDraft draft,
  ) async {
    final userId = _userId;
    if (userId == null) return _failure(WorkoutFailureKind.unauthenticated);
    if (!_uuid.hasMatch(sessionId)) {
      return _failure(WorkoutFailureKind.invalidData);
    }
    if (draft.exercise.isCustom &&
        !_sameUuid(draft.exercise.ownerUserId, userId)) {
      return _failure(WorkoutFailureKind.ownershipMismatch);
    }
    if (!_knownExercise(draft.exercise)) {
      return _failure(WorkoutFailureKind.invalidData);
    }
    try {
      if (draft.targetLoadBasis == WorkoutLoadBasis.legacyUnspecified) {
        return _failure(WorkoutFailureKind.invalidData);
      }
      resolveOptionalWorkoutLoad(
        weightKg: draft.targetWeightKg,
        loadType: draft.targetLoadType,
        loadValue: draft.targetLoadValue,
        loadUnit: draft.targetLoadUnit,
        loadBasis: draft.targetLoadBasis,
        allowLegacyUnspecified: false,
        weightField: 'target_weight_kg',
        loadField: 'target_load',
      );
      final row = await _gateway.addSessionExercise(userId, sessionId, {
        ...draft.exercise.toJson(),
        'planned_sets': draft.plannedSets,
        'target_repetitions': draft.targetRepetitions,
        ...draft.toTargetLoadRpcFields(),
        'target_rest_seconds': draft.targetRestSeconds,
        'notes': draft.notes?.trim().isEmpty == true
            ? null
            : draft.notes?.trim(),
      });
      if (!_sameUser(userId)) {
        return _failure(WorkoutFailureKind.ownershipMismatch);
      }
      final item = _parseExercise(row, sessionId, userId);
      return item == null
          ? _failure(WorkoutFailureKind.invalidData)
          : WorkoutSuccess(item);
    } on WorkoutGatewayException catch (error) {
      return _failure(
        _sameUser(userId)
            ? _map(error.kind)
            : WorkoutFailureKind.ownershipMismatch,
      );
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
  Future<WorkoutResult<void>> removeExercise(
    String sessionId,
    String sessionExerciseId,
  ) async {
    final userId = _userId;
    if (userId == null) return _failure(WorkoutFailureKind.unauthenticated);
    if (!_uuid.hasMatch(sessionId) || !_uuid.hasMatch(sessionExerciseId)) {
      return _failure(WorkoutFailureKind.invalidData);
    }
    try {
      await _gateway.removeSessionExercise(
        userId,
        sessionId,
        sessionExerciseId,
      );
      return _sameUser(userId)
          ? const WorkoutSuccess(null)
          : _failure(WorkoutFailureKind.ownershipMismatch);
    } on WorkoutGatewayException catch (error) {
      return _failure(
        _sameUser(userId)
            ? _map(error.kind)
            : WorkoutFailureKind.ownershipMismatch,
      );
    } catch (_) {
      return _failure(
        _sameUser(userId)
            ? WorkoutFailureKind.unexpected
            : WorkoutFailureKind.ownershipMismatch,
      );
    }
  }

  @override
  Future<WorkoutResult<List<WorkoutSessionExercise>>> reorderExercises(
    String sessionId,
    List<String> sessionExerciseIds,
  ) async {
    final userId = _userId;
    if (userId == null) return _failure(WorkoutFailureKind.unauthenticated);
    if (!_uuid.hasMatch(sessionId) ||
        sessionExerciseIds.any((id) => !_uuid.hasMatch(id)) ||
        sessionExerciseIds.toSet().length != sessionExerciseIds.length) {
      return _failure(WorkoutFailureKind.invalidData);
    }
    try {
      final rows = await _gateway.reorderSessionExercises(
        userId,
        sessionId,
        sessionExerciseIds,
      );
      if (!_sameUser(userId)) {
        return _failure(WorkoutFailureKind.ownershipMismatch);
      }
      final values = rows.map((row) => _parseExercise(row, sessionId, userId));
      if (values.any((item) => item == null)) {
        return _failure(WorkoutFailureKind.invalidData);
      }
      return WorkoutSuccess(
        List.unmodifiable(values.cast<WorkoutSessionExercise>()),
      );
    } on WorkoutGatewayException catch (error) {
      return _failure(
        _sameUser(userId)
            ? _map(error.kind)
            : WorkoutFailureKind.ownershipMismatch,
      );
    } catch (_) {
      return _failure(
        _sameUser(userId)
            ? WorkoutFailureKind.unexpected
            : WorkoutFailureKind.ownershipMismatch,
      );
    }
  }

  WorkoutSession? _parseSession(WorkoutDataRow row, String userId) {
    if (!_sameUuid(row['owner_user_id'], userId)) return null;
    return WorkoutSession.fromJson(row);
  }

  WorkoutSessionExercise? _parseExercise(
    WorkoutDataRow row,
    String sessionId,
    String userId,
  ) {
    if (!_sameUuid(row['owner_user_id'], userId) ||
        row['session_id'] != sessionId) {
      return null;
    }
    final exercise = WorkoutExerciseReference.fromJson(row);
    if (exercise.isCustom && !_sameUuid(exercise.ownerUserId, userId)) {
      return null;
    }
    if (!exercise.isCustom && !_knownExercise(exercise)) return null;
    return WorkoutSessionExercise.fromJson(row);
  }

  bool _knownExercise(WorkoutExerciseReference reference) {
    if (!reference.isCustom) {
      return _exercises.getBuiltInExerciseById(reference.exerciseId) != null;
    }
    return _sameUuid(reference.ownerUserId, _userId);
  }

  bool _sameExerciseReference(
    WorkoutExerciseReference left,
    WorkoutExerciseReference right,
  ) =>
      left.exerciseId == right.exerciseId &&
      left.isCustom == right.isCustom &&
      _sameUuid(left.ownerUserId, right.ownerUserId);

  bool _sameUser(String id) => _sameUuid(_gateway.authenticatedUserId, id);

  WorkoutFailureKind _map(WorkoutGatewayFailureKind kind) => switch (kind) {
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

int _compareAnalyticsSession(WorkoutSession left, WorkoutSession right) {
  final byDate = left.startedAt.compareTo(right.startedAt);
  return byDate == 0 ? left.id.compareTo(right.id) : byDate;
}

int _compareAnalyticsCursor(
  WorkoutSession session,
  DateTime cursorDate,
  String cursorId,
) {
  final byDate = session.startedAt.compareTo(cursorDate);
  return byDate == 0 ? session.id.compareTo(cursorId) : byDate;
}

class SupabaseWorkoutSetRepository
    implements WorkoutSetRepository, WorkoutSetBatchRepository {
  const SupabaseWorkoutSetRepository(this._gateway);
  final WorkoutSessionGateway _gateway;

  @override
  Future<WorkoutResult<List<WorkoutSet>>> setsForExercises(
    List<String> sessionExerciseIds,
  ) async {
    final userId = _userId;
    if (userId == null) return _failure(WorkoutFailureKind.unauthenticated);
    if (sessionExerciseIds.any((id) => !_uuid.hasMatch(id)) ||
        sessionExerciseIds.toSet().length != sessionExerciseIds.length) {
      return _failure(WorkoutFailureKind.invalidData);
    }
    if (sessionExerciseIds.isEmpty) return const WorkoutSuccess([]);
    try {
      final rows = await _gateway.selectSetsForExercises(
        userId,
        sessionExerciseIds,
      );
      if (!_sameUser(userId)) {
        return _failure(WorkoutFailureKind.ownershipMismatch);
      }
      final values = <WorkoutSet>[];
      for (final row in rows) {
        if (!_sameUuid(row['owner_user_id'], userId) ||
            !sessionExerciseIds.contains(row['session_exercise_id'])) {
          return _failure(WorkoutFailureKind.invalidData);
        }
        values.add(WorkoutSet.fromJson(row));
      }
      return WorkoutSuccess(List.unmodifiable(values));
    } on WorkoutGatewayException catch (error) {
      return _failure(
        _sameUser(userId)
            ? _map(error.kind)
            : WorkoutFailureKind.ownershipMismatch,
      );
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

  String? get _userId {
    final id = _gateway.authenticatedUserId;
    return id != null && _uuid.hasMatch(id) ? id : null;
  }

  @override
  Future<WorkoutResult<List<WorkoutSet>>> listSets(
    String sessionExerciseId,
  ) async {
    final userId = _userId;
    if (userId == null) return _failure(WorkoutFailureKind.unauthenticated);
    if (!_uuid.hasMatch(sessionExerciseId)) {
      return _failure(WorkoutFailureKind.invalidData);
    }
    try {
      final rows = await _gateway.selectSets(userId, sessionExerciseId);
      if (!_sameUser(userId)) {
        return _failure(WorkoutFailureKind.ownershipMismatch);
      }
      final sets = <WorkoutSet>[];
      for (final row in rows) {
        if (!_sameUuid(row['owner_user_id'], userId) ||
            row['session_exercise_id'] != sessionExerciseId) {
          return _failure(WorkoutFailureKind.invalidData);
        }
        sets.add(WorkoutSet.fromJson(row));
      }
      return WorkoutSuccess(List.unmodifiable(sets));
    } on WorkoutGatewayException catch (error) {
      return _failure(
        _sameUser(userId)
            ? _map(error.kind)
            : WorkoutFailureKind.ownershipMismatch,
      );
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
  Future<WorkoutResult<WorkoutSet>> saveSet(
    String sessionExerciseId,
    WorkoutSetDraft draft,
  ) async {
    final userId = _userId;
    if (userId == null) return _failure(WorkoutFailureKind.unauthenticated);
    if (!_uuid.hasMatch(sessionExerciseId)) {
      return _failure(WorkoutFailureKind.invalidData);
    }
    try {
      if (draft.loadBasis == WorkoutLoadBasis.legacyUnspecified) {
        return _failure(WorkoutFailureKind.invalidData);
      }
      resolveRequiredWorkoutLoad(
        weightKg: draft.weightKg,
        loadType: draft.loadType,
        loadValue: draft.loadValue,
        loadUnit: draft.loadUnit,
        loadBasis: draft.loadBasis,
        allowLegacyUnspecified: false,
        weightField: 'weight_kg',
        loadField: 'load',
      );
      final row = await _gateway.saveSet(userId, sessionExerciseId, {
        'id': draft.id,
        'repetitions': draft.repetitions,
        ...draft.toLoadRpcFields(),
        'is_completed': draft.isCompleted,
        'notes': draft.notes?.trim().isEmpty == true
            ? null
            : draft.notes?.trim(),
      });
      if (!_sameUser(userId)) {
        return _failure(WorkoutFailureKind.ownershipMismatch);
      }
      if (!_sameUuid(row['owner_user_id'], userId) ||
          row['session_exercise_id'] != sessionExerciseId) {
        return _failure(WorkoutFailureKind.invalidData);
      }
      return WorkoutSuccess(WorkoutSet.fromJson(row));
    } on WorkoutGatewayException catch (error) {
      return _failure(
        _sameUser(userId)
            ? _map(error.kind)
            : WorkoutFailureKind.ownershipMismatch,
      );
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
  Future<WorkoutResult<void>> deleteSet(String id) async {
    final userId = _userId;
    if (userId == null) return _failure(WorkoutFailureKind.unauthenticated);
    if (!_uuid.hasMatch(id)) return _failure(WorkoutFailureKind.invalidData);
    try {
      await _gateway.deleteSet(userId, id);
      return _sameUser(userId)
          ? const WorkoutSuccess(null)
          : _failure(WorkoutFailureKind.ownershipMismatch);
    } on WorkoutGatewayException catch (error) {
      return _failure(
        _sameUser(userId)
            ? _map(error.kind)
            : WorkoutFailureKind.ownershipMismatch,
      );
    } catch (_) {
      return _failure(
        _sameUser(userId)
            ? WorkoutFailureKind.unexpected
            : WorkoutFailureKind.ownershipMismatch,
      );
    }
  }

  bool _sameUser(String id) => _sameUuid(_gateway.authenticatedUserId, id);
  WorkoutFailureKind _map(WorkoutGatewayFailureKind kind) => switch (kind) {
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

bool _sameUuid(Object? left, String? right) =>
    (left == null && right == null) ||
    (left is String &&
        right != null &&
        left.toLowerCase() == right.toLowerCase());

final RegExp _uuid = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
);
