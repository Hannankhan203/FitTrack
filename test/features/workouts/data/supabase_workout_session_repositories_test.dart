import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:fittrack/features/workouts/data/exercise_repository.dart';
import 'package:fittrack/features/workouts/data/supabase_workout_session_repositories.dart';
import 'package:fittrack/features/workouts/data/workout_session_gateway.dart';
import 'package:fittrack/features/workouts/data/workout_template_gateway.dart';
import 'package:fittrack/features/workouts/domain/workout_models.dart';
import 'package:fittrack/features/workouts/domain/workout_repositories.dart';

const user = '123e4567-e89b-42d3-a456-426614174000';
const otherUser = '123e4567-e89b-42d3-a456-426614174001';
const templateId = '123e4567-e89b-42d3-a456-426614174010';
const sessionId = '123e4567-e89b-42d3-a456-426614174020';
const templateExerciseId = '123e4567-e89b-42d3-a456-426614174030';
final now = DateTime.utc(2026, 12, 8, 10);

class _Gateway implements WorkoutSessionGateway {
  @override
  String? authenticatedUserId = user;
  final sessions = <String, WorkoutDataRow>{};
  final exercises = <String, WorkoutDataRow>{};
  final sets = <String, WorkoutDataRow>{};
  WorkoutTemplate? template;
  List<WorkoutDataRow> previousPerformanceRows = const [];
  List<WorkoutDataRow> analyticsRows = const [];
  final analyticsPages = <List<WorkoutDataRow>>[];
  int analyticsCalls = 0;
  int? failAnalyticsCall;
  String? switchOwnerOnAnalyticsCall;
  DateTime? analyticsFrom, analyticsThrough;
  DateTime? analyticsAfter;
  String? analyticsAfterId;
  int? analyticsLimit;
  bool failWrites = false;
  int logManualCalls = 0;
  WorkoutGatewayFailureKind? forcedLogManualFailure;
  int batchCalls = 0;
  List<WorkoutDataRow> lastBatchExercises = const [];
  WorkoutDataRow? lastLogManualValues;
  List<WorkoutDataRow> lastLogManualSets = const [];
  String? lastTemplateDurationSource;
  int? lastFinishDurationSeconds;
  String? lastFinishDurationSource;
  WorkoutDataRow? lastSavedSetValues;
  int nextSession = 20;
  int nextExercise = 30;
  int nextSet = 40;

  String _id(int value) =>
      '123e4567-e89b-42d3-a456-426614174${value.toString().padLeft(3, '0')}';

  WorkoutDataRow _sessionRow({
    required String id,
    required String owner,
    required String name,
    String? sourceTemplateId,
    String status = 'unfinished',
    String? completedAt,
    String? abandonedAt,
    String? notes,
    int? recordedDurationSeconds,
    String? durationSource,
    bool isManualLog = false,
  }) => {
    'id': id,
    'owner_user_id': owner,
    'source_template_id': sourceTemplateId,
    'workout_name': name,
    'started_at': now.toIso8601String(),
    'completed_at': completedAt,
    'abandoned_at': abandonedAt,
    'status': status,
    'notes': notes,
    'recorded_duration_seconds': recordedDurationSeconds,
    'duration_source':
        durationSource ??
        (recordedDurationSeconds == null ? 'none' : 'user_entered'),
    'is_manual_log': isManualLog,
  };

  @override
  Future<WorkoutDataRow> logManualExercise(
    String userId,
    WorkoutDataRow values,
    List<WorkoutDataRow> draftSets,
  ) async {
    logManualCalls++;
    final forcedFailure = forcedLogManualFailure;
    if (forcedFailure != null) {
      throw WorkoutGatewayException(forcedFailure);
    }
    if (failWrites || authenticatedUserId != userId) {
      throw const WorkoutGatewayException(
        WorkoutGatewayFailureKind.unavailable,
      );
    }
    lastLogManualValues = Map.of(values);
    lastLogManualSets = draftSets.map(Map.of).toList();
    final id = _id(nextSession++);
    final row = _sessionRow(
      id: id,
      owner: userId,
      name: values['exercise_name']! as String,
      status: 'completed',
      completedAt: now.toIso8601String(),
      recordedDurationSeconds: values['recorded_duration_seconds'] as int?,
      durationSource: values['duration_source'] as String?,
      isManualLog: true,
    );
    final childId = _id(nextExercise++);
    final exercise = {
      'id': childId,
      'owner_user_id': userId,
      'session_id': id,
      'exercise_id': values['exercise_id'],
      'exercise_source': values['exercise_source'],
      'exercise_owner_id': values['exercise_owner_id'],
      'exercise_order': 1,
      'planned_sets': draftSets.length,
    };
    final createdSets = <String, WorkoutDataRow>{};
    for (final draft in draftSets) {
      final setId = _id(nextSet++);
      createdSets[setId] = {
        'id': setId,
        'owner_user_id': userId,
        'session_exercise_id': childId,
        ...draft,
        'created_at': now.toIso8601String(),
        'updated_at': now.toIso8601String(),
      };
    }
    sessions[id] = row;
    exercises[childId] = exercise;
    sets.addAll(createdSets);
    return Map.of(row);
  }

  @override
  Future<WorkoutDataRow> logManualTemplate(
    String userId,
    String selectedTemplateId,
    List<WorkoutDataRow> exerciseRows,
    int? recordedDurationSeconds, {
    String durationSource = 'none',
  }) async {
    batchCalls++;
    lastTemplateDurationSource = durationSource;
    if (failWrites || authenticatedUserId != userId) {
      throw const WorkoutGatewayException(
        WorkoutGatewayFailureKind.unavailable,
      );
    }
    final source = template;
    if (source == null ||
        source.id != selectedTemplateId ||
        source.ownerId != userId) {
      throw const WorkoutGatewayException(
        WorkoutGatewayFailureKind.permissionDenied,
      );
    }
    final id = _id(nextSession++);
    final row = _sessionRow(
      id: id,
      owner: userId,
      name: source.name,
      sourceTemplateId: source.id,
      status: 'completed',
      completedAt: now.toIso8601String(),
      recordedDurationSeconds: recordedDurationSeconds,
      durationSource: durationSource,
      isManualLog: true,
    );
    final pendingExercises = <String, WorkoutDataRow>{};
    final pendingSets = <String, WorkoutDataRow>{};
    lastBatchExercises = exerciseRows.map(Map.of).toList();
    for (final draft in exerciseRows) {
      final childId = _id(nextExercise++);
      final actualSets = List<Map<String, dynamic>>.from(
        draft['sets']! as List,
      );
      pendingExercises[childId] = {
        'id': childId,
        'owner_user_id': userId,
        'session_id': id,
        'exercise_id': draft['exercise_id'],
        'exercise_source': draft['exercise_source'],
        'exercise_owner_id': draft['exercise_owner_id'],
        'exercise_order': draft['exercise_order'],
        'planned_sets': actualSets.length,
        'target_repetitions': null,
        'target_weight_kg': null,
        'notes': null,
      };
      for (final set in actualSets) {
        final setId = _id(nextSet++);
        pendingSets[setId] = {
          'id': setId,
          'owner_user_id': userId,
          'session_exercise_id': childId,
          ...set,
          'created_at': now.toIso8601String(),
          'updated_at': now.toIso8601String(),
        };
      }
    }
    sessions[id] = row;
    exercises.addAll(pendingExercises);
    sets.addAll(pendingSets);
    return Map.of(row);
  }

  @override
  Future<void> deleteManualExercise(String userId, String id) async {
    final row = sessions[id];
    if (row?['owner_user_id'] != userId ||
        row?['is_manual_log'] != true ||
        row?['status'] != 'completed') {
      throw const WorkoutGatewayException(
        WorkoutGatewayFailureKind.permissionDenied,
      );
    }
    final exerciseIds = exercises.values
        .where((exercise) => exercise['session_id'] == id)
        .map((exercise) => exercise['id'])
        .toSet();
    exercises.removeWhere((_, exercise) => exercise['session_id'] == id);
    sets.removeWhere(
      (_, set) => exerciseIds.contains(set['session_exercise_id']),
    );
    sessions.remove(id);
  }

  @override
  Future<WorkoutDataRow> startSession(
    String userId, {
    String? templateId,
    String? name,
  }) async {
    if (failWrites) {
      throw const WorkoutGatewayException(
        WorkoutGatewayFailureKind.unavailable,
      );
    }
    if (authenticatedUserId != userId) {
      throw const WorkoutGatewayException(
        WorkoutGatewayFailureKind.permissionDenied,
      );
    }
    if (sessions.values.any(
      (row) => row['owner_user_id'] == userId && row['status'] == 'unfinished',
    )) {
      throw const WorkoutGatewayException(WorkoutGatewayFailureKind.conflict);
    }
    final source = templateId == null ? null : template;
    if (templateId != null &&
        (source == null ||
            source.id != templateId ||
            source.ownerId != userId)) {
      throw const WorkoutGatewayException(WorkoutGatewayFailureKind.notFound);
    }
    final id = _id(nextSession++);
    final row = _sessionRow(
      id: id,
      owner: userId,
      name: name ?? source?.name ?? 'Workout',
      sourceTemplateId: templateId,
    );
    sessions[id] = row;
    if (source != null) {
      for (final entry in source.exercises) {
        final childId = _id(nextExercise++);
        exercises[childId] = {
          'id': childId,
          'owner_user_id': userId,
          'session_id': id,
          ...entry.exercise.toJson(),
          'exercise_order': entry.order,
          'planned_sets': entry.plannedSets,
          'target_repetitions': entry.targetRepetitions,
          'target_weight_kg': entry.targetWeightKg,
          'target_rest_seconds': entry.targetRestSeconds,
          'notes': entry.notes,
        };
      }
    }
    return row;
  }

  @override
  Future<WorkoutDataRow?> selectActiveSession(String userId) async {
    final found = sessions.values.where(
      (row) => row['owner_user_id'] == userId && row['status'] == 'unfinished',
    );
    return found.isEmpty ? null : Map.of(found.first);
  }

  @override
  Future<WorkoutDataRow?> selectSession(String userId, String id) async {
    final row = sessions[id];
    return row?['owner_user_id'] == userId ? Map.of(row!) : null;
  }

  @override
  Future<List<WorkoutDataRow>> selectHistory(
    String userId, {
    String? status,
    DateTime? from,
    DateTime? through,
    DateTime? before,
    String? beforeId,
    required int limit,
  }) async {
    if (authenticatedUserId != userId) {
      throw const WorkoutGatewayException(
        WorkoutGatewayFailureKind.permissionDenied,
      );
    }
    final rows =
        sessions.values
            .where(
              (r) =>
                  r['owner_user_id'] == userId &&
                  r['status'] != 'unfinished' &&
                  (status == null || r['status'] == status) &&
                  (before == null ||
                      DateTime.parse(r['started_at'] as String)
                          .isBefore(before) ||
                      (DateTime.parse(r['started_at'] as String)
                              .isAtSameMomentAs(before) &&
                          (r['id'] as String).compareTo(beforeId ?? '') < 0)) &&
                  (from == null ||
                      !DateTime.parse(r['started_at'] as String)
                          .isBefore(from)) &&
                  (through == null ||
                      !DateTime.parse(r['started_at'] as String)
                          .isAfter(through)),
            )
            .toList()
          ..sort((a, b) {
            final dateOrder = (b['started_at'] as String).compareTo(
              a['started_at'] as String,
            );
            return dateOrder == 0
                ? (b['id'] as String).compareTo(a['id'] as String)
                : dateOrder;
          });
    return rows.take(limit).map(Map<String, dynamic>.from).toList();
  }

  @override
  Future<List<WorkoutDataRow>> selectExercisesForSessions(
    String userId,
    List<String> ids,
  ) async => exercises.values
      .where(
        (r) => r['owner_user_id'] == userId && ids.contains(r['session_id']),
      )
      .map(Map<String, dynamic>.from)
      .toList();

  @override
  Future<List<WorkoutDataRow>> selectSetsForExercises(
    String userId,
    List<String> ids,
  ) async => sets.values
      .where(
        (r) =>
            r['owner_user_id'] == userId &&
            ids.contains(r['session_exercise_id']),
      )
      .map(Map<String, dynamic>.from)
      .toList();

  @override
  Future<List<WorkoutDataRow>> selectPreviousPerformance(
    String userId,
    String id,
  ) async => previousPerformanceRows;

  @override
  Future<List<WorkoutDataRow>> selectAnalytics(
    String userId, {
    DateTime? from,
    DateTime? through,
    DateTime? after,
    String? afterId,
    required int limit,
  }) async {
    analyticsCalls++;
    if (switchOwnerOnAnalyticsCall == '$analyticsCalls') {
      authenticatedUserId = otherUser;
      throw const WorkoutGatewayException(
        WorkoutGatewayFailureKind.permissionDenied,
      );
    }
    if (authenticatedUserId != userId) {
      throw const WorkoutGatewayException(
        WorkoutGatewayFailureKind.permissionDenied,
      );
    }
    analyticsFrom = from;
    analyticsThrough = through;
    analyticsAfter = after;
    analyticsAfterId = afterId;
    analyticsLimit = limit;
    if (failAnalyticsCall == analyticsCalls) {
      throw const WorkoutGatewayException(
        WorkoutGatewayFailureKind.unavailable,
      );
    }
    if (analyticsPages.isNotEmpty) return analyticsPages.removeAt(0);
    return analyticsRows;
  }

  @override
  Future<WorkoutDataRow> updateActiveSession(
    String userId,
    String id,
    String name,
    String? notes,
  ) async {
    final row = sessions[id];
    if (row == null ||
        row['owner_user_id'] != userId ||
        row['status'] != 'unfinished') {
      throw const WorkoutGatewayException(WorkoutGatewayFailureKind.notFound);
    }
    row['workout_name'] = name;
    row['notes'] = notes;
    return Map.of(row);
  }

  @override
  Future<WorkoutDataRow> finishSession(
    String userId,
    String id,
    String status, {
    int? recordedDurationSeconds,
    String durationSource = 'none',
  }) async {
    lastFinishDurationSeconds = recordedDurationSeconds;
    lastFinishDurationSource = durationSource;
    final row = sessions[id];
    if (row == null ||
        row['owner_user_id'] != userId ||
        row['status'] != 'unfinished') {
      throw const WorkoutGatewayException(WorkoutGatewayFailureKind.notFound);
    }
    row['status'] = status;
    row['recorded_duration_seconds'] = recordedDurationSeconds;
    row['duration_source'] = durationSource;
    row['completed_at'] = status == 'completed'
        ? now.add(const Duration(hours: 1)).toIso8601String()
        : null;
    row['abandoned_at'] = status == 'abandoned'
        ? now.add(const Duration(hours: 1)).toIso8601String()
        : null;
    return Map.of(row);
  }

  @override
  Future<List<WorkoutDataRow>> selectSessionExercises(
    String userId,
    String id,
  ) async =>
      exercises.values
          .where(
            (row) => row['owner_user_id'] == userId && row['session_id'] == id,
          )
          .toList()
        ..sort(
          (a, b) => (a['exercise_order'] as int).compareTo(
            b['exercise_order'] as int,
          ),
        );

  @override
  Future<WorkoutDataRow> addSessionExercise(
    String userId,
    String id,
    WorkoutDataRow values,
  ) async {
    if (failWrites) {
      throw const WorkoutGatewayException(
        WorkoutGatewayFailureKind.unavailable,
      );
    }
    final session = sessions[id];
    if (session?['owner_user_id'] != userId ||
        session?['status'] != 'unfinished') {
      throw const WorkoutGatewayException(
        WorkoutGatewayFailureKind.permissionDenied,
      );
    }
    if (exercises.values.any(
      (row) =>
          row['session_id'] == id &&
          row['exercise_id'] == values['exercise_id'],
    )) {
      throw const WorkoutGatewayException(WorkoutGatewayFailureKind.conflict);
    }
    final childId = _id(nextExercise++);
    final row = {
      'id': childId,
      'owner_user_id': userId,
      'session_id': id,
      ...values,
      'exercise_order':
          exercises.values.where((row) => row['session_id'] == id).length + 1,
    };
    exercises[childId] = row;
    return Map.of(row);
  }

  @override
  Future<void> removeSessionExercise(
    String userId,
    String sessionId,
    String exerciseId,
  ) async {
    final session = sessions[sessionId];
    final row = exercises[exerciseId];
    if (session?['owner_user_id'] != userId ||
        session?['status'] != 'unfinished' ||
        row?['session_id'] != sessionId) {
      throw const WorkoutGatewayException(
        WorkoutGatewayFailureKind.permissionDenied,
      );
    }
    exercises.remove(exerciseId);
    sets.removeWhere((_, value) => value['session_exercise_id'] == exerciseId);
    _numberExercises(sessionId);
  }

  @override
  Future<List<WorkoutDataRow>> reorderSessionExercises(
    String userId,
    String sessionId,
    List<String> orderedIds,
  ) async {
    final session = sessions[sessionId];
    final current = exercises.values
        .where((row) => row['session_id'] == sessionId)
        .toList();
    if (session?['owner_user_id'] != userId ||
        session?['status'] != 'unfinished' ||
        current.length != orderedIds.length ||
        orderedIds.toSet().length != orderedIds.length) {
      throw const WorkoutGatewayException(
        WorkoutGatewayFailureKind.invalidData,
      );
    }
    for (var index = 0; index < orderedIds.length; index++) {
      final row = exercises[orderedIds[index]];
      if (row == null ||
          row['session_id'] != sessionId ||
          row['owner_user_id'] != userId) {
        throw const WorkoutGatewayException(
          WorkoutGatewayFailureKind.permissionDenied,
        );
      }
      row['exercise_order'] = index + 1;
    }
    return selectSessionExercises(userId, sessionId);
  }

  void _numberExercises(String sessionId) {
    final ordered =
        exercises.values.where((row) => row['session_id'] == sessionId).toList()
          ..sort(
            (a, b) => (a['exercise_order'] as int).compareTo(
              b['exercise_order'] as int,
            ),
          );
    for (var index = 0; index < ordered.length; index++) {
      ordered[index]['exercise_order'] = index + 1;
    }
  }

  @override
  Future<List<WorkoutDataRow>> selectSets(
    String userId,
    String sessionExerciseId,
  ) async =>
      sets.values
          .where(
            (row) =>
                row['owner_user_id'] == userId &&
                row['session_exercise_id'] == sessionExerciseId,
          )
          .toList()
        ..sort(
          (a, b) => (a['set_number'] as int).compareTo(b['set_number'] as int),
        );

  @override
  Future<WorkoutDataRow> saveSet(
    String userId,
    String parentId,
    WorkoutDataRow values,
  ) async {
    if (failWrites) {
      throw const WorkoutGatewayException(
        WorkoutGatewayFailureKind.unavailable,
      );
    }
    final exercise = exercises[parentId];
    final session = sessions[exercise?['session_id']];
    if (exercise?['owner_user_id'] != userId ||
        session?['status'] != 'unfinished') {
      throw const WorkoutGatewayException(
        WorkoutGatewayFailureKind.permissionDenied,
      );
    }
    final oldId = values['id'] as String?;
    final id = oldId ?? _id(nextSet++);
    final existing = sets[id];
    final number =
        existing?['set_number'] as int? ??
        (sets.values
                .where((row) => row['session_exercise_id'] == parentId)
                .length +
            1);
    lastSavedSetValues = Map.of(values);
    final row = {
      'id': id,
      'owner_user_id': userId,
      'session_exercise_id': parentId,
      'set_number': number,
      'repetitions': values['repetitions'],
      'weight_kg': values['weight_kg'],
      if (values.containsKey('load_type')) 'load_type': values['load_type'],
      if (values.containsKey('load_value')) 'load_value': values['load_value'],
      if (values.containsKey('load_unit')) 'load_unit': values['load_unit'],
      if (values.containsKey('load_basis')) 'load_basis': values['load_basis'],
      'is_completed': values['is_completed'],
      'notes': values['notes'],
      'created_at': existing?['created_at'] ?? now.toIso8601String(),
      'updated_at': now.toIso8601String(),
    };
    sets[id] = row;
    return Map.of(row);
  }

  @override
  Future<void> deleteSet(String userId, String id) async {
    final row = sets[id];
    final exercise = exercises[row?['session_exercise_id']];
    final session = sessions[exercise?['session_id']];
    if (row?['owner_user_id'] != userId || session?['status'] != 'unfinished') {
      throw const WorkoutGatewayException(
        WorkoutGatewayFailureKind.permissionDenied,
      );
    }
    final parent = row!['session_exercise_id'];
    final removed = row['set_number'] as int;
    sets.remove(id);
    final siblings = sets.values
        .where((item) => item['session_exercise_id'] == parent)
        .toList();
    for (final item in siblings) {
      if ((item['set_number'] as int) > removed) {
        item['set_number'] = (item['set_number'] as int) - 1;
      }
    }
  }
}

void main() {
  test(
    'Supabase workout-session direct reads reject a non-session owner',
    () async {
      final client = SupabaseClient(
        'https://fittrack-test.supabase.co',
        'test-publishable-key',
      );
      addTearDown(client.dispose);
      final gateway = SupabaseWorkoutSessionGateway(client);
      final reads = <Future<Object?> Function()>[
        () => gateway.selectActiveSession(otherUser),
        () => gateway.selectSession(otherUser, sessionId),
        () => gateway.selectSessionExercises(otherUser, sessionId),
        () => gateway.selectSets(otherUser, templateExerciseId),
      ];

      for (final read in reads) {
        await expectLater(
          read(),
          throwsA(
            isA<WorkoutGatewayException>().having(
              (error) => error.kind,
              'failure kind',
              WorkoutGatewayFailureKind.permissionDenied,
            ),
          ),
        );
      }
    },
  );

  late _Gateway gateway;
  late LocalExerciseRepository exercises;
  late WorkoutTemplate? template;
  late SupabaseWorkoutSessionRepository sessions;
  late SupabaseWorkoutSetRepository setRepo;

  setUp(() {
    gateway = _Gateway();
    exercises = const LocalExerciseRepository();
    final selected = exercises.getAllBuiltInExercises().first;
    template = WorkoutTemplate(
      id: templateId,
      ownerId: user,
      name: 'Leg day',
      description: 'Saved plan',
      createdAt: now,
      updatedAt: now,
      exercises: [
        WorkoutTemplateExercise(
          id: templateExerciseId,
          templateId: templateId,
          exercise: WorkoutExerciseReference(
            exerciseId: selected.id,
            isCustom: false,
          ),
          order: 1,
          plannedSets: 4,
          targetRepetitions: 8,
          targetWeightKg: 55.5,
          notes: 'Warm up first',
        ),
      ],
    );
    gateway.template = template;
    sessions = SupabaseWorkoutSessionRepository(
      gateway,
      exercises,
      getTemplate: (id) async {
        expect(id, templateId);
        expect(template, isNotNull);
        return WorkoutSuccess<WorkoutTemplate?>(template);
      },
    );
    setRepo = SupabaseWorkoutSetRepository(gateway);
  });

  test(
    'manual exercise log persists completed sets atomically and can be deleted',
    () async {
      final exercise = exercises.getAllBuiltInExercises().first;
      final result = await sessions.logManualExercise(
        WorkoutManualExerciseDraft(
          exercise: WorkoutExerciseReference(
            exerciseId: exercise.id,
            isCustom: false,
          ),
          exerciseName: exercise.name,
          recordedDurationSeconds: 420,
          sets: [
            WorkoutSetDraft(repetitions: 8, weightKg: 20, isCompleted: true),
            WorkoutSetDraft(repetitions: 6, weightKg: 25, isCompleted: true),
          ],
        ),
      );
      expect(result, isA<WorkoutSuccess<WorkoutSession>>());
      final session = (result as WorkoutSuccess<WorkoutSession>).value;
      expect(session.status, WorkoutSessionStatus.completed);
      expect(session.recordedDurationSeconds, 420);
      expect(session.isManualLog, isTrue);
      expect(gateway.sessions, hasLength(1));
      expect(gateway.exercises, hasLength(1));
      expect(gateway.sets, hasLength(2));
      expect(gateway.sets.values.map((row) => row['set_number']), [1, 2]);
      expect(
        gateway.sets.values.every((row) => row['is_completed'] == true),
        isTrue,
      );

      expect(
        await sessions.deleteManualExercise(session.id),
        isA<WorkoutSuccess<void>>(),
      );
      expect(gateway.sessions, isEmpty);
      expect(gateway.exercises, isEmpty);
      expect(gateway.sets, isEmpty);
    },
  );

  test(
    'manual log rejects foreign custom exercise ownership before RPC',
    () async {
      final before = gateway.sessions.length;
      final result = await sessions.logManualExercise(
        WorkoutManualExerciseDraft(
          exercise: WorkoutExerciseReference(
            exerciseId: '123e4567-e89b-42d3-a456-426614174099',
            isCustom: true,
            ownerUserId: otherUser,
          ),
          exerciseName: 'Private exercise',
          sets: [
            WorkoutSetDraft(repetitions: 5, weightKg: 10, isCompleted: true),
          ],
        ),
      );
      expect(result, isA<WorkoutFailure<WorkoutSession>>());
      expect(
        (result as WorkoutFailure<WorkoutSession>).kind,
        WorkoutFailureKind.ownershipMismatch,
      );
      expect(gateway.sessions, hasLength(before));
    },
  );

  test(
    'manual log accepts owned custom exercise reference and forwards it to RPC',
    () async {
      const customId = '123e4567-e89b-42d3-a456-426614174088';
      final result = await sessions.logManualExercise(
        WorkoutManualExerciseDraft(
          exercise: WorkoutExerciseReference(
            exerciseId: customId,
            isCustom: true,
            ownerUserId: user,
          ),
          exerciseName: 'Single-Arm Cable Press',
          sets: [
            WorkoutSetDraft(repetitions: 10, weightKg: 17.5, isCompleted: true),
          ],
        ),
      );
      expect(result, isA<WorkoutSuccess<WorkoutSession>>());
      final sessionExercise = gateway.exercises.values.single;
      expect(sessionExercise['exercise_id'], customId);
      expect(sessionExercise['exercise_source'], 'custom');
      expect(sessionExercise['exercise_owner_id'], user);
    },
  );

  test(
    'template batch logs all actual sets in one repository operation',
    () async {
      final selected = exercises.getAllBuiltInExercises().take(2).toList();
      final sourceTemplate = WorkoutTemplate(
        id: templateId,
        ownerId: user,
        name: 'Chest and Biceps',
        createdAt: now,
        updatedAt: now,
        exercises: [
          for (var index = 0; index < selected.length; index++)
            WorkoutTemplateExercise(
              id: index == 0
                  ? templateExerciseId
                  : templateExerciseId.replaceFirst('030', '031'),
              templateId: templateId,
              exercise: WorkoutExerciseReference(
                exerciseId: selected[index].id,
                isCustom: false,
              ),
              order: index + 1,
              plannedSets: 3,
              targetRepetitions: 8,
              targetWeightKg: 40,
            ),
        ],
      );
      template = sourceTemplate;
      gateway.template = sourceTemplate;
      final result = await sessions.logManualTemplate(
        WorkoutManualTemplateDraft(
          templateId: templateId,
          exercises: [
            for (var index = 0; index < selected.length; index++)
              WorkoutManualExerciseDraft(
                exercise: WorkoutExerciseReference(
                  exerciseId: selected[index].id,
                  isCustom: false,
                ),
                exerciseName: selected[index].name,
                sets: [
                  WorkoutSetDraft(
                    repetitions: index == 0 ? 5 : 11,
                    weightKg: index == 0 ? 22.5 : 13,
                    isCompleted: true,
                  ),
                ],
              ),
          ],
        ),
      );

      expect(result, isA<WorkoutSuccess<WorkoutSession>>());
      final session = (result as WorkoutSuccess<WorkoutSession>).value;
      expect(session.sourceTemplateId, templateId);
      expect(session.name, 'Chest and Biceps');
      expect(gateway.batchCalls, 1);
      expect(gateway.sessions, hasLength(1));
      expect(gateway.exercises, hasLength(2));
      expect(gateway.sets, hasLength(2));
      expect(gateway.sets.values.map((row) => row['repetitions']), [5, 11]);
      expect(gateway.sets.values.map((row) => row['weight_kg']), [22.5, 13]);
      expect(
        gateway.exercises.values.every(
          (row) =>
              row['target_repetitions'] == null &&
              row['target_weight_kg'] == null,
        ),
        isTrue,
        reason:
            'Planned template targets are not copied into performance data.',
      );
    },
  );

  test('failed template batch leaves no parent or child rows', () async {
    gateway.failWrites = true;
    final exercise = exercises.getAllBuiltInExercises().first;
    final result = await sessions.logManualTemplate(
      WorkoutManualTemplateDraft(
        templateId: templateId,
        exercises: [
          WorkoutManualExerciseDraft(
            exercise: WorkoutExerciseReference(
              exerciseId: exercise.id,
              isCustom: false,
            ),
            exerciseName: exercise.name,
            sets: [
              WorkoutSetDraft(repetitions: 6, weightKg: 30, isCompleted: true),
            ],
          ),
        ],
      ),
    );
    expect(result, isA<WorkoutFailure<WorkoutSession>>());
    expect(
      (result as WorkoutFailure<WorkoutSession>).kind,
      WorkoutFailureKind.unavailable,
    );
    expect(gateway.sessions, isEmpty);
    expect(gateway.exercises, isEmpty);
    expect(gateway.sets, isEmpty);
  });

  test('template batch rejects a foreign-owner template before RPC', () async {
    final source = template!;
    template = WorkoutTemplate(
      id: source.id,
      ownerId: otherUser,
      name: source.name,
      createdAt: source.createdAt,
      updatedAt: source.updatedAt,
      exercises: source.exercises,
    );
    final exercise = exercises.getAllBuiltInExercises().first;
    final result = await sessions.logManualTemplate(
      WorkoutManualTemplateDraft(
        templateId: templateId,
        exercises: [
          WorkoutManualExerciseDraft(
            exercise: WorkoutExerciseReference(
              exerciseId: exercise.id,
              isCustom: false,
            ),
            exerciseName: exercise.name,
            sets: [
              WorkoutSetDraft(repetitions: 5, weightKg: 10, isCompleted: true),
            ],
          ),
        ],
      ),
    );
    expect(result, isA<WorkoutFailure<WorkoutSession>>());
    expect(
      (result as WorkoutFailure<WorkoutSession>).kind,
      WorkoutFailureKind.ownershipMismatch,
    );
    expect(gateway.batchCalls, 0);
    expect(gateway.sessions, isEmpty);
  });

  test(
    'creates an empty workout and retrieves it as the active session',
    () async {
      final result = await sessions.startSession();
      expect(result, isA<WorkoutSuccess<WorkoutSession>>());
      final session = (result as WorkoutSuccess<WorkoutSession>).value;
      expect(session.name, 'Workout');
      expect(session.sourceTemplateId, isNull);
      expect((await sessions.activeSession()).valueOrNull?.id, session.id);
      expect(
        (await sessions.sessionExercises(session.id)).valueOrNull,
        isEmpty,
      );
    },
  );

  test(
    'atomically snapshots template rows and preserves configuration',
    () async {
      final result = await sessions.startSession(templateId: templateId);
      if (result case WorkoutFailure<WorkoutSession>(:final kind)) {
        fail('Template start failed with $kind');
      }
      final session = (result as WorkoutSuccess<WorkoutSession>).value;
      expect(session.name, 'Leg day');
      expect(session.sourceTemplateId, templateId);
      final rows = (await sessions.sessionExercises(
        session.id,
      ) as WorkoutSuccess<List<WorkoutSessionExercise>>).value;
      expect(rows, hasLength(1));
      expect(rows.single.plannedSets, 4);
      expect(rows.single.targetRepetitions, 8);
      expect(rows.single.targetWeightKg, 55.5);
      expect(rows.single.notes, 'Warm up first');
      template = null;
      expect(
        (await sessions.sessionExercises(session.id)).valueOrNull?.single.id,
        rows.single.id,
      );
    },
  );

  test(
    'session owner comes from auth and duplicate active start is rejected',
    () async {
      final started =
          (await sessions.startSession() as WorkoutSuccess<WorkoutSession>)
              .value;
      expect(started.ownerId, user);
      expect(
        await sessions.startSession(),
        isA<WorkoutFailure<WorkoutSession>>(),
      );
      gateway.authenticatedUserId = otherUser;
      expect((await sessions.getSession(started.id)).valueOrNull, isNull);
    },
  );

  test(
    'supports exercise add, reorder, remove, and contiguous ordering',
    () async {
      final session =
          (await sessions.startSession() as WorkoutSuccess<WorkoutSession>)
              .value;
      final catalog = exercises.getAllBuiltInExercises();
      final rejectedCustom = await sessions.addExercise(
        session.id,
        WorkoutSessionExerciseDraft(
          exercise: WorkoutExerciseReference(
            exerciseId: '123e4567-e89b-42d3-a456-426614174099',
            isCustom: true,
            ownerUserId: otherUser,
          ),
        ),
      );
      expect(rejectedCustom, isA<WorkoutFailure<WorkoutSessionExercise>>());
      expect(gateway.exercises, isEmpty);
      final first = await sessions.addExercise(
        session.id,
        WorkoutSessionExerciseDraft(
          exercise: WorkoutExerciseReference(
            exerciseId: catalog[0].id,
            isCustom: false,
          ),
        ),
      );
      final second = await sessions.addExercise(
        session.id,
        WorkoutSessionExerciseDraft(
          exercise: WorkoutExerciseReference(
            exerciseId: catalog[1].id,
            isCustom: false,
          ),
        ),
      );
      final a = (first as WorkoutSuccess<WorkoutSessionExercise>).value;
      final b = (second as WorkoutSuccess<WorkoutSessionExercise>).value;
      final order = await sessions.reorderExercises(session.id, [b.id, a.id]);
      expect(
        (order as WorkoutSuccess<List<WorkoutSessionExercise>>).value.map(
          (item) => item.id,
        ),
        [b.id, a.id],
      );
      expect(
        await sessions.removeExercise(session.id, b.id),
        isA<WorkoutSuccess<void>>(),
      );
      expect(
        (await sessions.sessionExercises(session.id)).valueOrNull?.single.order,
        1,
      );
    },
  );

  test('logs, edits, completes, deletes and renumbers sets', () async {
    final session =
        (await sessions.startSession() as WorkoutSuccess<WorkoutSession>).value;
    final exercise = (await sessions.addExercise(
      session.id,
      WorkoutSessionExerciseDraft(
        exercise: WorkoutExerciseReference(
          exerciseId: exercises.getAllBuiltInExercises().first.id,
          isCustom: false,
        ),
      ),
    ) as WorkoutSuccess<WorkoutSessionExercise>).value;
    final first = (await setRepo.saveSet(
      exercise.id,
      WorkoutSetDraft(repetitions: 8, weightKg: 0),
    ) as WorkoutSuccess<WorkoutSet>).value;
    final second = (await setRepo.saveSet(
      exercise.id,
      WorkoutSetDraft(repetitions: 10, weightKg: 22.5),
    ) as WorkoutSuccess<WorkoutSet>).value;
    expect(first.setNumber, 1);
    expect(second.setNumber, 2);
    final edited = await setRepo.saveSet(
      exercise.id,
      WorkoutSetDraft(
        id: first.id,
        repetitions: 9,
        weightKg: 20,
        isCompleted: true,
      ),
    );
    expect((edited as WorkoutSuccess<WorkoutSet>).value.isCompleted, isTrue);
    expect(await setRepo.deleteSet(first.id), isA<WorkoutSuccess<void>>());
    expect(
      (await setRepo.listSets(exercise.id)).valueOrNull?.single.setNumber,
      1,
    );
    expect(
      await sessions.completeSession(session.id),
      isA<WorkoutSuccess<WorkoutSession>>(),
    );
    expect(
      await setRepo.saveSet(
        exercise.id,
        WorkoutSetDraft(repetitions: 1, weightKg: 1),
      ),
      isA<WorkoutFailure<WorkoutSet>>(),
    );
  });

  test('abandon preserves data and rejects subsequent session edits', () async {
    final session =
        (await sessions.startSession() as WorkoutSuccess<WorkoutSession>).value;
    final ended = await sessions.abandonSession(session.id);
    expect(
      (ended as WorkoutSuccess<WorkoutSession>).value.status,
      WorkoutSessionStatus.abandoned,
    );
    expect(
      await sessions.updateSession(session.id, name: 'Changed', notes: null),
      isA<WorkoutFailure<WorkoutSession>>(),
    );
    expect(
      await sessions.startSession(),
      isA<WorkoutSuccess<WorkoutSession>>(),
    );
  });

  test('history is bounded, owner scoped, newest first and excludes active sessions', () async {
    final active =
        (await sessions.startSession() as WorkoutSuccess<WorkoutSession>).value;
    final first = (await sessions.completeSession(
      active.id,
    ) as WorkoutSuccess<WorkoutSession>).value;
    final abandoned =
        (await sessions.startSession() as WorkoutSuccess<WorkoutSession>).value;
    gateway.sessions[abandoned.id]!['started_at'] = now
        .add(const Duration(minutes: 30))
        .toIso8601String();
    await sessions.abandonSession(abandoned.id);
    final result = await sessions.history(limit: 1);
    expect(result, isA<WorkoutSuccess<List<WorkoutSession>>>());
    final page = (result as WorkoutSuccess<List<WorkoutSession>>).value;
    expect(page, hasLength(1));
    expect(page.single.status, WorkoutSessionStatus.abandoned);
    expect(page.single.id, isNot(active.id));
    expect(
      await sessions.history(status: WorkoutSessionStatus.unfinished),
      isA<WorkoutFailure<List<WorkoutSession>>>(),
    );
    gateway.authenticatedUserId = otherUser;
    expect(
      await sessions.history(),
      isA<WorkoutSuccess<List<WorkoutSession>>>(),
    );
    expect((await sessions.history()).valueOrNull, isEmpty);
    expect(first.ownerId, user);
  });

  test(
    'batch exercise and set reads reject invalid IDs and tolerate empty input',
    () async {
      expect(
        (await sessions.exercisesForSessions(const [])).valueOrNull,
        isEmpty,
      );
      expect((await setRepo.setsForExercises(const [])).valueOrNull, isEmpty);
      expect(
        await sessions.exercisesForSessions(const ['bad']),
        isA<WorkoutFailure<List<WorkoutSessionExercise>>>(),
      );
      expect(
        await setRepo.setsForExercises(const ['bad']),
        isA<WorkoutFailure<List<WorkoutSet>>>(),
      );
    },
  );

  test(
    'maps prior performance with exact custom exercise owner identity',
    () async {
      final priorSessionId = '123e4567-e89b-42d3-a456-426614174050';
      final priorExerciseId = '123e4567-e89b-42d3-a456-426614174051';
      final customExerciseId = '123e4567-e89b-42d3-a456-426614174052';
      gateway.previousPerformanceRows = [
        {
          'current_owner_user_id': user,
          'current_exercise_row_id': templateExerciseId,
          'previous_session': {
            'id': priorSessionId,
            'owner_user_id': user,
            'source_template_id': null,
            'workout_name': 'Earlier workout',
            'started_at': now
                .subtract(const Duration(days: 3))
                .toIso8601String(),
            'completed_at': now
                .subtract(const Duration(days: 3))
                .add(const Duration(minutes: 25))
                .toIso8601String(),
            'abandoned_at': null,
            'status': 'completed',
            'notes': null,
          },
          'previous_exercise': {
            'id': priorExerciseId,
            'owner_user_id': user,
            'session_id': priorSessionId,
            'exercise_id': customExerciseId,
            'exercise_source': 'custom',
            'exercise_owner_id': user,
            'exercise_order': 1,
            'planned_sets': 3,
            'target_repetitions': null,
            'target_weight_kg': null,
            'notes': null,
          },
        },
      ];
      final result = await sessions.previousPerformance(sessionId);
      expect(result, isA<WorkoutSuccess<List<WorkoutPreviousPerformance>>>());
      final previous =
          (result as WorkoutSuccess<List<WorkoutPreviousPerformance>>)
              .value
              .single;
      expect(previous.currentExerciseId, templateExerciseId);
      expect(previous.previousSession?.status, WorkoutSessionStatus.completed);
      expect(previous.previousExercise?.exercise.isCustom, isTrue);
      expect(previous.previousExercise?.exercise.ownerUserId, user);
      expect(previous.previousExercise?.exercise.exerciseId, customExerciseId);
    },
  );

  test('analytics maps only owner completed records and keeps canonical kg', () async {
    final exercise = exercises.getAllBuiltInExercises().first;
    final sessionData = gateway._sessionRow(
      id: sessionId,
      owner: user,
      name: 'Strength day',
      status: 'completed',
      completedAt: now.add(const Duration(minutes: 45)).toIso8601String(),
    );
    final exerciseData = {
      'id': templateExerciseId,
      'owner_user_id': user,
      'session_id': sessionId,
      'exercise_id': exercise.id,
      'exercise_source': 'built_in',
      'exercise_owner_id': null,
      'exercise_order': 1,
      'planned_sets': 3,
      'target_repetitions': 8,
      'target_weight_kg': 40.0,
      'notes': null,
    };
    final setData = {
      'id': '123e4567-e89b-42d3-a456-426614174060',
      'owner_user_id': user,
      'session_exercise_id': templateExerciseId,
      'set_number': 1,
      'repetitions': 8,
      'weight_kg': 42.5,
      'is_completed': true,
      'notes': null,
      'created_at': now.toIso8601String(),
      'updated_at': now.toIso8601String(),
    };
    gateway.analyticsRows = [
      {
        'session_record': sessionData,
        'exercise_record': exerciseData,
        'set_record': setData,
        'category_id': null,
      },
    ];
    final from = now.subtract(const Duration(days: 7));
    final through = now.add(const Duration(days: 1));
    final result = await sessions.analytics(from: from, through: through);
    expect(result, isA<WorkoutSuccess<WorkoutAnalyticsData>>());
    final pageData = (result as WorkoutSuccess<WorkoutAnalyticsData>).value;
    final record = pageData.records.single;
    expect(record.session.status, WorkoutSessionStatus.completed);
    expect(record.exercise?.exercise.exerciseId, exercise.id);
    expect(record.categoryId, exercise.categoryId);
    expect(record.set?.weightKg, 42.5);
    expect(gateway.analyticsFrom, from);
    expect(gateway.analyticsThrough, through);
    expect(gateway.analyticsLimit, 50);
    expect(gateway.analyticsAfter, isNull);

    gateway.analyticsCalls = 0;
    gateway.analyticsRows = const [];
    final analyticsPage = [
      for (var index = 61; index <= 110; index++)
        {
          'session_record': {
            ...sessionData,
            'id':
                '123e4567-e89b-42d3-a456-${index.toString().padLeft(12, '0')}',
            'started_at': now.add(Duration(minutes: index)).toIso8601String(),
            'completed_at': now
                .add(Duration(minutes: index + 40))
                .toIso8601String(),
          },
          'exercise_record': null,
          'set_record': null,
          'category_id': null,
        },
    ];
    gateway.analyticsPages.add(analyticsPage);
    gateway.failAnalyticsCall = 2;
    final partial = await sessions.analytics(from: from, through: through);
    expect(partial, isA<WorkoutSuccess<WorkoutAnalyticsData>>());
    final partialData = (partial as WorkoutSuccess<WorkoutAnalyticsData>).value;
    expect(partialData.records, hasLength(50));
    expect(partialData.isPartial, isTrue);
    expect(gateway.analyticsAfter, isNotNull);
    expect(gateway.analyticsAfterId, isNotNull);
    gateway.failAnalyticsCall = null;
    gateway.authenticatedUserId = user;
    gateway.analyticsCalls = 0;
    gateway.analyticsPages.add(analyticsPage);
    gateway.switchOwnerOnAnalyticsCall = '2';
    final switched = await sessions.analytics(from: from, through: through);
    expect(switched, isA<WorkoutFailure<WorkoutAnalyticsData>>());
    expect(
      (switched as WorkoutFailure<WorkoutAnalyticsData>).kind,
      WorkoutFailureKind.ownershipMismatch,
    );
    gateway.switchOwnerOnAnalyticsCall = null;
    gateway.authenticatedUserId = user;
    gateway.analyticsCalls = 0;
    gateway.analyticsPages
      ..clear()
      ..add(analyticsPage)
      ..add(analyticsPage);
    final repeatedPage = await sessions.analytics(from: from, through: through);
    expect(repeatedPage, isA<WorkoutSuccess<WorkoutAnalyticsData>>());
    final repeatedData =
        (repeatedPage as WorkoutSuccess<WorkoutAnalyticsData>).value;
    expect(repeatedData.records, hasLength(50));
    expect(repeatedData.isPartial, isTrue);
    expect(gateway.analyticsCalls, 2);
    gateway.analyticsCalls = 0;
    gateway.analyticsRows = [
      {
        'session_record': {
          ...sessionData,
          'status': 'abandoned',
          'completed_at': null,
        },
        'exercise_record': null,
        'set_record': null,
        'category_id': null,
      },
    ];
    expect(
      await sessions.analytics(),
      isA<WorkoutFailure<WorkoutAnalyticsData>>(),
    );
    gateway.authenticatedUserId = null;
    expect(
      await sessions.analytics(),
      isA<WorkoutFailure<WorkoutAnalyticsData>>(),
    );
  });

  test(
    'maps gateway failure and validates malformed set draft before write',
    () async {
      gateway.failWrites = true;
      expect(
        await sessions.startSession(),
        isA<WorkoutFailure<WorkoutSession>>(),
      );
      expect(
        () => WorkoutSetDraft(repetitions: 0, weightKg: 2),
        throwsA(isA<WorkoutValidationException>()),
      );
      expect(
        () => WorkoutSetDraft(repetitions: 1, weightKg: double.infinity),
        throwsA(isA<WorkoutValidationException>()),
      );
      expect(
        () => WorkoutSetDraft(repetitions: 1, weightKg: double.nan),
        throwsA(isA<WorkoutValidationException>()),
      );
    },
  );

  test('manual log and set repository forward canonical load metadata and duration provenance to gateway', () async {
    final manualResult = await sessions.logManualExercise(
      WorkoutManualExerciseDraft(
        exercise: WorkoutExerciseReference(
          exerciseId: 'incline_dumbbell_chest_press',
          isCustom: false,
        ),
        exerciseName: 'Incline Dumbbell Chest Press',
        recordedDurationSeconds: 180,
        durationSource: WorkoutDurationSource.estimated,
        sets: [
          WorkoutSetDraft.mass(
            repetitions: 10,
            value: 12.5,
            unit: WorkoutLoadUnit.kg,
            basis: WorkoutLoadBasis.perHand,
            isCompleted: true,
          ),
          WorkoutSetDraft.bodyweight(repetitions: 12, isCompleted: true),
        ],
      ),
    );
    expect(manualResult, isA<WorkoutSuccess<WorkoutSession>>());
    final manualSession =
        (manualResult as WorkoutSuccess<WorkoutSession>).value;
    expect(manualSession.durationSource, WorkoutDurationSource.estimated);
    expect(gateway.lastLogManualValues?['duration_source'], 'estimated');
    expect(gateway.lastLogManualSets[0]['weight_kg'], 25.0);
    expect(gateway.lastLogManualSets[0]['load_basis'], 'per_hand');
    expect(gateway.lastLogManualSets[1]['weight_kg'], isNull);
    expect(gateway.lastLogManualSets[1]['load_type'], 'bodyweight');

    final active =
        (await sessions.startSession() as WorkoutSuccess<WorkoutSession>).value;
    final added = (await sessions.addExercise(
      active.id,
      WorkoutSessionExerciseDraft(
        exercise: WorkoutExerciseReference(
          exerciseId: 'butterfly',
          isCustom: false,
        ),
        targetLoadType: WorkoutLoadType.plateCount,
        targetLoadValue: 5,
        targetLoadUnit: WorkoutLoadUnit.plate,
        targetLoadBasis: WorkoutLoadBasis.notApplicable,
      ),
    ) as WorkoutSuccess<WorkoutSessionExercise>).value;
    expect(added.targetWeightKg, isNull);
    expect(added.targetLoadType, WorkoutLoadType.plateCount);

    final savedSet = (await setRepo.saveSet(
      added.id,
      WorkoutSetDraft.plateCount(repetitions: 12, plates: 5, isCompleted: true),
    ) as WorkoutSuccess<WorkoutSet>).value;
    expect(savedSet.weightKg, isNull);
    expect(savedSet.loadType, WorkoutLoadType.plateCount);
    expect(gateway.lastSavedSetValues?['load_unit'], 'plate');

    final invalidFinish = await sessions.completeSession(
      active.id,
      recordedDurationSeconds: 120,
      durationSource: WorkoutDurationSource.estimated,
    );
    expect(invalidFinish, isA<WorkoutFailure<WorkoutSession>>());
    expect(
      (invalidFinish as WorkoutFailure<WorkoutSession>).kind,
      WorkoutFailureKind.invalidData,
    );

    final validFinish = await sessions.completeSession(
      active.id,
      recordedDurationSeconds: 1500,
      durationSource: WorkoutDurationSource.activeTimer,
    );
    expect(validFinish, isA<WorkoutSuccess<WorkoutSession>>());
    expect(
      (validFinish as WorkoutSuccess<WorkoutSession>).value.durationSource,
      WorkoutDurationSource.activeTimer,
    );
    expect(gateway.lastFinishDurationSource, 'active_timer');
    expect(gateway.lastFinishDurationSeconds, 1500);
  });

  test('decodeManualExerciseRpcRow accepts single object and one-element array responses', () {
    final row = <String, dynamic>{
      'id': sessionId,
      'owner_user_id': user,
      'workout_name': 'Barbell Bench Press',
      'status': 'completed',
      'is_manual_log': true,
    };

    expect(
      SupabaseWorkoutSessionGateway.decodeManualExerciseRpcRow(row),
      equals(row),
    );
    expect(
      SupabaseWorkoutSessionGateway.decodeManualExerciseRpcRow([row]),
      equals(row),
    );
  });

  test('decodeManualExerciseRpcRow rejects empty, multi-element, null, and malformed payloads with invalidData', () {
    final row = <String, dynamic>{'id': sessionId, 'owner_user_id': user};
    final invalidPayloads = <Object?>[
      null,
      const <Object?>[],
      <Object?>[row, row],
      'unexpected',
      42,
      const <Object?>[null],
      const <Object?>['unexpected'],
      <Object?, Object?>{1: 'non-string-key'},
      <Object?>[
        <Object?, Object?>{1: 'non-string-key'},
      ],
    ];

    for (final payload in invalidPayloads) {
      expect(
        () => SupabaseWorkoutSessionGateway.decodeManualExerciseRpcRow(payload),
        throwsA(
          isA<WorkoutGatewayException>().having(
            (error) => error.kind,
            'failure kind',
            WorkoutGatewayFailureKind.invalidData,
          ),
        ),
      );
    }
  });

  test(
    'mapPostgrestCode maps known SQL errors and keeps PGRST202 unavailable',
    () {
      expect(
        SupabaseWorkoutSessionGateway.mapPostgrestCode('42501'),
        WorkoutGatewayFailureKind.permissionDenied,
      );
      expect(
        SupabaseWorkoutSessionGateway.mapPostgrestCode('23505'),
        WorkoutGatewayFailureKind.conflict,
      );
      expect(
        SupabaseWorkoutSessionGateway.mapPostgrestCode('23503'),
        WorkoutGatewayFailureKind.foreignKeyViolation,
      );
      expect(
        SupabaseWorkoutSessionGateway.mapPostgrestCode('22P02'),
        WorkoutGatewayFailureKind.invalidData,
      );
      expect(
        SupabaseWorkoutSessionGateway.mapPostgrestCode('23514'),
        WorkoutGatewayFailureKind.invalidData,
      );
      expect(
        SupabaseWorkoutSessionGateway.mapPostgrestCode('PGRST202'),
        WorkoutGatewayFailureKind.unavailable,
      );
      expect(
        SupabaseWorkoutSessionGateway.mapPostgrestCode('57014'),
        WorkoutGatewayFailureKind.unavailable,
      );
      expect(
        SupabaseWorkoutSessionGateway.mapPostgrestCode(null),
        WorkoutGatewayFailureKind.unavailable,
      );
    },
  );

  test('manual Barbell Bench Press 3-set save sends exact v2 RPC fields and handles failures without retrying', () async {
    final draft = WorkoutManualExerciseDraft(
      exercise: WorkoutExerciseReference(
        exerciseId: 'barbell_bench_press',
        isCustom: false,
      ),
      exerciseName: 'Barbell Bench Press',
      recordedDurationSeconds: 221,
      durationSource: WorkoutDurationSource.estimated,
      sets: [
        WorkoutSetDraft.mass(
          repetitions: 8,
          value: 42.5,
          unit: WorkoutLoadUnit.kg,
          basis: WorkoutLoadBasis.total,
          isCompleted: true,
        ),
        WorkoutSetDraft.mass(
          repetitions: 9,
          value: 42.5,
          unit: WorkoutLoadUnit.kg,
          basis: WorkoutLoadBasis.total,
          isCompleted: true,
        ),
        WorkoutSetDraft.mass(
          repetitions: 10,
          value: 42.5,
          unit: WorkoutLoadUnit.kg,
          basis: WorkoutLoadBasis.total,
          isCompleted: true,
        ),
      ],
    );

    final success = await sessions.logManualExercise(draft);
    expect(success, isA<WorkoutSuccess<WorkoutSession>>());
    expect(gateway.logManualCalls, 1);
    expect(gateway.lastLogManualValues, {
      'exercise_id': 'barbell_bench_press',
      'exercise_source': 'built_in',
      'exercise_owner_id': null,
      'exercise_name': 'Barbell Bench Press',
      'recorded_duration_seconds': 221,
      'duration_source': 'estimated',
    });
    expect(gateway.lastLogManualSets, hasLength(3));
    expect(gateway.lastLogManualSets.map((row) => row['set_number']), [
      1,
      2,
      3,
    ]);
    expect(gateway.lastLogManualSets.map((row) => row['repetitions']), [
      8,
      9,
      10,
    ]);
    for (final row in gateway.lastLogManualSets) {
      expect(row['weight_kg'], 42.5);
      expect(row['load_type'], 'mass');
      expect(row['load_value'], 42.5);
      expect(row['load_unit'], 'kg');
      expect(row['load_basis'], 'total');
      expect(row['is_completed'], isTrue);
      expect(row.containsKey('notes'), isTrue);
    }

    gateway.forcedLogManualFailure = WorkoutGatewayFailureKind.invalidData;
    final malformedFailure = await sessions.logManualExercise(draft);
    expect(malformedFailure, isA<WorkoutFailure<WorkoutSession>>());
    expect(
      (malformedFailure as WorkoutFailure<WorkoutSession>).kind,
      WorkoutFailureKind.invalidData,
    );
    expect(gateway.logManualCalls, 2);
    expect(gateway.sessions, hasLength(1));

    gateway.forcedLogManualFailure = WorkoutGatewayFailureKind.unavailable;
    final unavailableFailure = await sessions.logManualExercise(draft);
    expect(unavailableFailure, isA<WorkoutFailure<WorkoutSession>>());
    expect(
      (unavailableFailure as WorkoutFailure<WorkoutSession>).kind,
      WorkoutFailureKind.unavailable,
    );
    expect(gateway.logManualCalls, 3);
    expect(gateway.sessions, hasLength(1));
  });

  test(
    'logManualExercise persists user-entered duration and provenance',
    () async {
      final draft = WorkoutManualExerciseDraft(
        exercise: WorkoutExerciseReference(
          exerciseId: 'barbell_bench_press',
          isCustom: false,
        ),
        exerciseName: 'Barbell Bench Press',
        recordedDurationSeconds: 2700,
        durationSource: WorkoutDurationSource.userEntered,
        sets: [
          WorkoutSetDraft.mass(
            repetitions: 8,
            value: 60,
            unit: WorkoutLoadUnit.kg,
            basis: WorkoutLoadBasis.total,
            isCompleted: true,
          ),
        ],
      );

      final result = await sessions.logManualExercise(draft);
      expect(result, isA<WorkoutSuccess<WorkoutSession>>());
      final session = (result as WorkoutSuccess<WorkoutSession>).value;
      expect(session.recordedDurationSeconds, 2700);
      expect(session.durationSource, WorkoutDurationSource.userEntered);
      expect(session.hasMeasuredOrUserDuration, isTrue);
      expect(gateway.lastLogManualValues?['recorded_duration_seconds'], 2700);
      expect(gateway.lastLogManualValues?['duration_source'], 'user_entered');
    },
  );

  test('decodeSingleRpcRow and decodeRpcRowList validate single and list RPC shapes', () {
    final row = <String, dynamic>{
      'id': sessionId,
      'owner_user_id': user,
      'workout_name': 'Upper A',
      'status': 'unfinished',
    };

    expect(SupabaseWorkoutSessionGateway.decodeSingleRpcRow(row), equals(row));
    expect(
      SupabaseWorkoutSessionGateway.decodeSingleRpcRow([row]),
      equals(row),
    );
    expect(
      SupabaseWorkoutSessionGateway.decodeRpcRowList(const <Object?>[]),
      isEmpty,
    );
    expect(
      SupabaseWorkoutSessionGateway.decodeRpcRowList([row]),
      equals([row]),
    );

    for (final badList in <Object?>[
      null,
      row,
      'bad',
      [null],
      ['bad'],
      [
        <Object?, Object?>{1: 'bad-key'},
      ],
    ]) {
      expect(
        () => SupabaseWorkoutSessionGateway.decodeRpcRowList(badList),
        throwsA(
          isA<WorkoutGatewayException>().having(
            (error) => error.kind,
            'failure kind',
            WorkoutGatewayFailureKind.invalidData,
          ),
        ),
      );
    }
  });

  test('accepts lowercase database owner UUIDs with uppercase auth session and maps StateError to unexpected', () async {
    final contractGateway = _Ft09SessionGateway()
      ..authenticatedUserId = user.toUpperCase();
    contractGateway.sessions[sessionId] = contractGateway._sessionRow(
      id: sessionId,
      owner: user,
      name: 'Lowercase Owner Session',
    );
    final contractSessions = SupabaseWorkoutSessionRepository(
      contractGateway,
      const LocalExerciseRepository(),
      getTemplate: (_) async => const WorkoutSuccess(null),
    );

    final active = await contractSessions.activeSession();
    expect(active, isA<WorkoutSuccess<WorkoutSession?>>());
    expect((active as WorkoutSuccess<WorkoutSession?>).value?.id, sessionId);

    contractGateway.forcedError = StateError('boom');
    final failed = await contractSessions.startSession();
    expect(failed, isA<WorkoutFailure<WorkoutSession>>());
    expect(
      (failed as WorkoutFailure<WorkoutSession>).kind,
      WorkoutFailureKind.unexpected,
    );
  });

  test('startSession maps thrown template lookup errors and _finish rejects mismatched returned status', () async {
    final contractGateway = _Ft09SessionGateway();
    final throwingTemplateRepo = SupabaseWorkoutSessionRepository(
      contractGateway,
      const LocalExerciseRepository(),
      getTemplate: (_) async => throw StateError('template lookup crashed'),
    );
    final startResult = await throwingTemplateRepo.startSession(
      templateId: templateId,
    );
    expect(
      startResult,
      isA<WorkoutFailure<WorkoutSession>>().having(
        (failure) => failure.kind,
        'kind',
        WorkoutFailureKind.unexpected,
      ),
    );

    final session =
        (await throwingTemplateRepo.startSession()
                as WorkoutSuccess<WorkoutSession>)
            .value;
    contractGateway.forcedFinishStatus = 'abandoned';
    final finishResult = await throwingTemplateRepo.completeSession(session.id);
    expect(
      finishResult,
      isA<WorkoutFailure<WorkoutSession>>().having(
        (failure) => failure.kind,
        'kind',
        WorkoutFailureKind.invalidData,
      ),
    );
  });

  test('malformed nested payload maps to invalidData and gateway failure after account switch maps to ownershipMismatch', () async {
    final contractGateway = _Ft09SessionGateway();
    final repo = SupabaseWorkoutSessionRepository(
      contractGateway,
      const LocalExerciseRepository(),
      getTemplate: (_) async => const WorkoutSuccess(null),
    );
    contractGateway.analyticsRows = [
      {
        'session_record': 'not-a-map',
        'exercise_record': null,
        'set_record': null,
        'category_id': null,
      },
    ];
    final badAnalytics = await repo.analytics();
    expect(
      badAnalytics,
      isA<WorkoutFailure<WorkoutAnalyticsData>>().having(
        (failure) => failure.kind,
        'kind',
        WorkoutFailureKind.invalidData,
      ),
    );

    contractGateway.switchUserOnStartError = otherUser;
    final switchedStart = await repo.startSession();
    expect(
      switchedStart,
      isA<WorkoutFailure<WorkoutSession>>().having(
        (failure) => failure.kind,
        'kind',
        WorkoutFailureKind.ownershipMismatch,
      ),
    );
  });

  test(
    'copies template target_rest_seconds into started session, persists addExercise rest override, and enforces bounds',
    () async {
      final builtin = const LocalExerciseRepository().getAllBuiltInExercises();
      expect(
        () => WorkoutSessionExerciseDraft(
          exercise: WorkoutExerciseReference(
            exerciseId: builtin.first.id,
            isCustom: false,
          ),
          targetRestSeconds: 14,
        ),
        throwsA(
          isA<WorkoutValidationException>().having(
            (e) => e.field,
            'field',
            'target_rest_seconds',
          ),
        ),
      );
      expect(
        () => WorkoutSessionExerciseDraft(
          exercise: WorkoutExerciseReference(
            exerciseId: builtin.first.id,
            isCustom: false,
          ),
          targetRestSeconds: 601,
        ),
        throwsA(
          isA<WorkoutValidationException>().having(
            (e) => e.field,
            'field',
            'target_rest_seconds',
          ),
        ),
      );

      gateway.template = WorkoutTemplate(
        id: templateId,
        ownerId: user,
        name: 'Override Split',
        createdAt: now,
        updatedAt: now,
        exercises: [
          WorkoutTemplateExercise(
            id: templateExerciseId,
            templateId: templateId,
            exercise: WorkoutExerciseReference(
              exerciseId: builtin[0].id,
              isCustom: false,
            ),
            order: 1,
            plannedSets: 3,
            targetRestSeconds: 135,
          ),
        ],
      );

      final started = await sessions.startSession(templateId: templateId);
      final session = (started as WorkoutSuccess<WorkoutSession>).value;

      final loadedExercises = await sessions.sessionExercises(session.id);
      final items =
          (loadedExercises as WorkoutSuccess<List<WorkoutSessionExercise>>)
              .value;
      expect(items.single.targetRestSeconds, 135);

      final added = await sessions.addExercise(
        session.id,
        WorkoutSessionExerciseDraft(
          exercise: WorkoutExerciseReference(
            exerciseId: builtin[1].id,
            isCustom: false,
          ),
          targetRestSeconds: 75,
        ),
      );
      expect(
        (added as WorkoutSuccess<WorkoutSessionExercise>)
            .value
            .targetRestSeconds,
        75,
      );

      // Legacy session exercise row without target_rest_seconds deserializes safely as null.
      final legacyRow = WorkoutSessionExercise.fromJson({
        'id': '123e4567-e89b-42d3-a456-426614174999',
        'session_id': session.id,
        'exercise_id': builtin[0].id,
        'exercise_source': 'built_in',
        'exercise_order': 1,
        'planned_sets': 3,
      });
      expect(legacyRow.targetRestSeconds, isNull);
    },
  );
}

class _Ft09SessionGateway extends _Gateway {
  Object? forcedError;
  String? forcedFinishStatus;
  String? switchUserOnStartError;

  @override
  Future<WorkoutDataRow> startSession(
    String userId, {
    String? templateId,
    String? name,
  }) async {
    if (switchUserOnStartError case final nextUser?) {
      authenticatedUserId = nextUser;
      throw const WorkoutGatewayException(
        WorkoutGatewayFailureKind.permissionDenied,
      );
    }
    if (forcedError case final error?) throw error;
    return super.startSession(userId, templateId: templateId, name: name);
  }

  @override
  Future<WorkoutDataRow> finishSession(
    String userId,
    String id,
    String status, {
    int? recordedDurationSeconds,
    String durationSource = 'none',
  }) async {
    final row = await super.finishSession(
      userId,
      id,
      status,
      recordedDurationSeconds: recordedDurationSeconds,
      durationSource: durationSource,
    );
    if (forcedFinishStatus case final override?) {
      row['status'] = override;
    }
    return row;
  }

  @override
  Future<WorkoutDataRow?> selectActiveSession(String userId) async {
    if (forcedError case final error?) throw error;
    final found = sessions.values.where(
      (row) =>
          (row['owner_user_id'] as String?)?.toLowerCase() ==
              userId.toLowerCase() &&
          row['status'] == 'unfinished',
    );
    return found.isEmpty ? null : Map.of(found.first);
  }
}

extension _ResultValue<T> on WorkoutResult<T> {
  T? get valueOrNull => switch (this) {
    WorkoutSuccess<T>(:final value) => value,
    WorkoutFailure<T>() => null,
  };
}
