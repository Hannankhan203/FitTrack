import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:fittrack/features/workouts/data/exercise_repository.dart';
import 'package:fittrack/features/workouts/data/workout_template_gateway.dart';
import 'package:fittrack/features/workouts/data/supabase_workout_template_repository.dart';
import 'package:fittrack/features/workouts/domain/exercise.dart';
import 'package:fittrack/features/workouts/domain/workout_models.dart';
import 'package:fittrack/features/workouts/domain/workout_repositories.dart';

const user = '123e4567-e89b-42d3-a456-426614174000';
const other = '123e4567-e89b-42d3-a456-426614174001';
const templateId = '123e4567-e89b-42d3-a456-426614174002';
const rowId = '123e4567-e89b-42d3-a456-426614174003';
const customId = '123e4567-e89b-42d3-a456-426614174004';
final now = DateTime.utc(2026, 12, 8).toIso8601String();

class _MemoryGateway implements WorkoutTemplateGateway {
  @override
  String? authenticatedUserId = user;
  final owners = <String, String>{};
  final templates = <String, WorkoutDataRow>{};
  final children = <String, List<WorkoutDataRow>>{};
  // Fake in-memory simulation of workout_sessions / child records for verifying
  // gateway-level reference handling (real DB behavior is in SQL migrations).
  final historicalSessions = <String, WorkoutDataRow>{};
  final customExercises = <String, String>{customId: user};
  final ownerArguments = <String>[];
  bool failReads = false;
  bool failWrites = false;
  WorkoutGatewayFailureKind? forcedDeleteFailure;
  int atomicUpdateCalls = 0;
  int exerciseBatchReads = 0;
  int exerciseSingleReads = 0;

  WorkoutDataRow _row(String id, String owner, Map<String, Object?> values) => {
    'id': id,
    'owner_user_id': owner,
    'name': values['name'] ?? 'Morning plan',
    'description': values['description'],
    'created_at': now,
    'updated_at': now,
  };

  void _record(String owner) => ownerArguments.add(owner);

  @override
  Future<List<WorkoutDataRow>> selectTemplates(String userId) async {
    _record(userId);
    if (failReads) {
      throw const WorkoutGatewayException(
        WorkoutGatewayFailureKind.unavailable,
      );
    }
    return templates.values
        .where((row) => row['owner_user_id'] == userId)
        .toList();
  }

  @override
  Future<WorkoutDataRow?> selectTemplate(String userId, String id) async {
    _record(userId);
    final row = templates[id];
    return row?['owner_user_id'] == userId ? Map.of(row!) : null;
  }

  @override
  Future<WorkoutDataRow> insertTemplateWithExercises(
    String userId,
    WorkoutDataRow values,
    List<WorkoutDataRow> rows,
  ) async {
    _record(userId);
    if (failWrites) {
      throw const WorkoutGatewayException(
        WorkoutGatewayFailureKind.unavailable,
      );
    }
    final parent = _row(templateId, userId, values);
    templates[templateId] = parent;
    children[templateId] = _childRows(userId, templateId, rows);
    return parent;
  }

  @override
  Future<WorkoutDataRow?> updateTemplateWithExercises(
    String userId,
    String id,
    WorkoutDataRow values,
    List<WorkoutDataRow> rows,
  ) async {
    atomicUpdateCalls++;
    _record(userId);
    final old = templates[id];
    if (old != null && old['owner_user_id'] != userId) {
      throw const WorkoutGatewayException(
        WorkoutGatewayFailureKind.permissionDenied,
      );
    }
    if (old == null) return null;
    final oldTemplate = Map<String, dynamic>.of(old);
    final oldExercises = List<WorkoutDataRow>.of(children[id] ?? const []);
    final row = {...oldTemplate, ...values};
    templates[id] = row;
    children[id] = _childRows(userId, id, rows);
    if (failWrites) {
      templates[id] = oldTemplate;
      children[id] = oldExercises;
      throw const WorkoutGatewayException(
        WorkoutGatewayFailureKind.unavailable,
      );
    }
    return Map.of(row);
  }

  @override
  Future<bool> deleteTemplate(String userId, String id) async {
    _record(userId);
    if (forcedDeleteFailure case final kind?) {
      throw WorkoutGatewayException(kind);
    }
    if (templates[id]?['owner_user_id'] != userId) return false;
    templates.remove(id);
    children.remove(id);
    for (final session in historicalSessions.values) {
      if (session['owner_user_id'] == userId &&
          session['source_template_id'] == id) {
        session['source_template_id'] = null;
      }
    }
    return true;
  }

  @override
  Future<List<WorkoutDataRow>> selectExercises(String userId, String id) async {
    _record(userId);
    exerciseSingleReads++;
    return (children[id] ?? const [])
        .where((row) => row['owner_user_id'] == userId)
        .toList();
  }

  @override
  Future<List<WorkoutDataRow>> selectExercisesForTemplates(
    String userId,
    List<String> ids,
  ) async {
    _record(userId);
    exerciseBatchReads++;
    return [
      for (final id in ids)
        ...(children[id] ?? const []).where(
          (row) => row['owner_user_id'] == userId,
        ),
    ];
  }

  @override
  Future<bool> customExerciseExists(String userId, String id) async {
    _record(userId);
    return customExercises[id] == userId;
  }

  List<WorkoutDataRow> _childRows(
    String userId,
    String id,
    List<WorkoutDataRow> rows,
  ) => [
    for (var index = 0; index < rows.length; index++)
      {
        ...rows[index],
        'id': '123e4567-e89b-42d3-a456-426614174${(300 + index)}',
        'owner_user_id': userId,
        'template_id': id,
      },
  ];
}

WorkoutTemplateDraft _draft({
  required WorkoutExerciseReference exercise,
  String name = 'Morning plan',
}) => WorkoutTemplateDraft(
  name: name,
  description: 'Plan description',
  exercises: [
    WorkoutTemplateExerciseDraft(
      exercise: exercise,
      order: 1,
      plannedSets: 3,
      targetRepetitions: 8,
      targetWeightKg: 25,
    ),
  ],
);

void main() {
  test(
    'Supabase workout-template gateway rejects a non-session owner on reads',
    () async {
      final client = SupabaseClient(
        'https://fittrack-test.supabase.co',
        'test-publishable-key',
      );
      addTearDown(client.dispose);
      final gateway = SupabaseWorkoutTemplateGateway(client);
      final reads = <Future<Object?> Function()>[
        () => gateway.selectTemplates(other),
        () => gateway.selectTemplate(other, templateId),
        () => gateway.selectExercises(other, templateId),
        () => gateway.selectExercisesForTemplates(other, [templateId]),
        () => gateway.customExerciseExists(other, customId),
        () => gateway.deleteTemplate(other, templateId),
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

  late _MemoryGateway gateway;
  late SupabaseWorkoutTemplateRepository repository;
  late Exercise builtin;

  setUp(() {
    gateway = _MemoryGateway();
    repository = SupabaseWorkoutTemplateRepository.withGateway(
      gateway,
      const LocalExerciseRepository(),
    );
    builtin = const LocalExerciseRepository().getAllBuiltInExercises().first;
  });

  test(
    'creates, retrieves, edits, and deletes a built-in template owner-scoped',
    () async {
      final created = await repository.createTemplate(
        _draft(
          exercise: WorkoutExerciseReference(
            exerciseId: builtin.id,
            isCustom: false,
          ),
        ),
      );
      expect(created, isA<WorkoutSuccess<WorkoutTemplate>>());
      final value = (created as WorkoutSuccess<WorkoutTemplate>).value;
      expect(value.ownerId, user);
      expect(value.exercises.single.exercise.exerciseId, builtin.id);
      expect(gateway.ownerArguments, everyElement(user));

      final loaded = await repository.getTemplate(value.id);
      expect(
        (loaded as WorkoutSuccess<WorkoutTemplate?>).value?.name,
        'Morning plan',
      );
      final updated = await repository.updateTemplate(
        value.id,
        _draft(
          exercise: WorkoutExerciseReference(
            exerciseId: builtin.id,
            isCustom: false,
          ),
          name: 'Updated plan',
        ),
      );
      expect(
        (updated as WorkoutSuccess<WorkoutTemplate>).value.name,
        'Updated plan',
      );
      expect(gateway.atomicUpdateCalls, 1);
      expect(
        await repository.deleteTemplate(value.id),
        isA<WorkoutSuccess<void>>(),
      );
      expect(
        (await repository.getTemplate(
          value.id,
        ) as WorkoutSuccess<WorkoutTemplate?>).value,
        isNull,
      );
    },
  );

  test('loads template exercises in one owner-scoped batch query', () async {
    final primary = await repository.createTemplate(
      _draft(
        exercise: WorkoutExerciseReference(
          exerciseId: builtin.id,
          isCustom: false,
        ),
      ),
    );
    expect(primary, isA<WorkoutSuccess<WorkoutTemplate>>());
    const secondId = '123e4567-e89b-42d3-a456-426614174005';
    gateway.templates[secondId] = gateway._row(secondId, user, {
      'name': 'Second plan',
      'description': null,
    });
    gateway.children[secondId] = [];
    gateway.exerciseBatchReads = 0;
    gateway.exerciseSingleReads = 0;

    final result = await repository.listTemplates();

    expect(result, isA<WorkoutSuccess<List<WorkoutTemplate>>>());
    expect(
      (result as WorkoutSuccess<List<WorkoutTemplate>>).value,
      hasLength(2),
    );
    expect(gateway.exerciseBatchReads, 1);
    expect(gateway.exerciseSingleReads, 0);
    expect(gateway.ownerArguments, everyElement(user));
  });

  test(
    'accepts only existing custom exercises owned by current user',
    () async {
      final reference = WorkoutExerciseReference(
        exerciseId: customId,
        isCustom: true,
        ownerUserId: user,
      );
      expect(
        await repository.createTemplate(_draft(exercise: reference)),
        isA<WorkoutSuccess<WorkoutTemplate>>(),
      );
      final foreign = WorkoutExerciseReference(
        exerciseId: customId,
        isCustom: true,
        ownerUserId: other,
      );
      expect(
        (await repository.createTemplate(
          _draft(exercise: foreign),
        ) as WorkoutFailure<WorkoutTemplate>).kind,
        WorkoutFailureKind.ownershipMismatch,
      );
      gateway.customExercises.remove(customId);
      expect(
        (await repository.createTemplate(
          _draft(exercise: reference),
        ) as WorkoutFailure<WorkoutTemplate>).kind,
        WorkoutFailureKind.invalidData,
      );
    },
  );

  test(
    'a deleted custom exercise remains visible as a safe reference',
    () async {
      final reference = WorkoutExerciseReference(
        exerciseId: customId,
        isCustom: true,
        ownerUserId: user,
      );
      final result = await repository.createTemplate(
        _draft(exercise: reference),
      );
      final id = (result as WorkoutSuccess<WorkoutTemplate>).value.id;
      gateway.customExercises.remove(customId);
      final loaded = await repository.getTemplate(id);
      expect(loaded, isA<WorkoutSuccess<WorkoutTemplate?>>());
      expect(
        (loaded as WorkoutSuccess<WorkoutTemplate?>)
            .value!
            .exercises
            .single
            .exercise
            .exerciseId,
        customId,
      );
      expect(
        (await repository.createTemplate(
          _draft(exercise: reference),
        ) as WorkoutFailure<WorkoutTemplate>).kind,
        WorkoutFailureKind.invalidData,
      );
    },
  );

  test(
    'rejects invalid and duplicate draft entries before persistence',
    () async {
      expect(
        () => WorkoutTemplateDraft(name: '  '),
        throwsA(isA<WorkoutValidationException>()),
      );
      expect(
        () => WorkoutTemplateDraft(
          name: 'Plan',
          exercises: [
            WorkoutTemplateExerciseDraft(
              exercise: WorkoutExerciseReference(
                exerciseId: builtin.id,
                isCustom: false,
              ),
              order: 1,
              plannedSets: 2,
            ),
            WorkoutTemplateExerciseDraft(
              exercise: WorkoutExerciseReference(
                exerciseId: builtin.id,
                isCustom: false,
              ),
              order: 2,
              plannedSets: 2,
            ),
          ],
        ),
        throwsA(isA<WorkoutValidationException>()),
      );
      expect(gateway.templates, isEmpty);
    },
  );

  test(
    'missing and foreign templates are empty and cannot be modified',
    () async {
      expect(
        (await repository.getTemplate(
          templateId,
        ) as WorkoutSuccess<WorkoutTemplate?>).value,
        isNull,
      );
      gateway.templates[templateId] = gateway._row(templateId, other, {
        'name': 'Private',
      });
      expect(
        (await repository.getTemplate(
          templateId,
        ) as WorkoutSuccess<WorkoutTemplate?>).value,
        isNull,
      );
      expect(
        (await repository.updateTemplate(
          templateId,
          _draft(
            exercise: WorkoutExerciseReference(
              exerciseId: builtin.id,
              isCustom: false,
            ),
          ),
        ) as WorkoutFailure<WorkoutTemplate>).kind,
        WorkoutFailureKind.permissionDenied,
      );
      expect(gateway.templates[templateId]?['name'], 'Private');
      expect(gateway.atomicUpdateCalls, 1);
      expect(
        (await repository.deleteTemplate(
          templateId,
        ) as WorkoutFailure<void>).kind,
        WorkoutFailureKind.notFound,
      );
    },
  );

  test('sanitizes gateway failures and rejects stale sessions', () async {
    gateway.failReads = true;
    expect(
      (await repository.listTemplates()
              as WorkoutFailure<List<WorkoutTemplate>>)
          .kind,
      WorkoutFailureKind.unavailable,
    );
    gateway.failReads = false;
    gateway.authenticatedUserId = null;
    expect(
      (await repository.listTemplates()
              as WorkoutFailure<List<WorkoutTemplate>>)
          .kind,
      WorkoutFailureKind.unauthenticated,
    );
  });

  test(
    'invalid built-in references are rejected before atomic update',
    () async {
      final created = await repository.createTemplate(
        _draft(
          exercise: WorkoutExerciseReference(
            exerciseId: builtin.id,
            isCustom: false,
          ),
        ),
      );
      final original = (created as WorkoutSuccess<WorkoutTemplate>).value;
      final result = await repository.updateTemplate(
        original.id,
        _draft(
          exercise: WorkoutExerciseReference(
            exerciseId: 'not_in_bundled_catalog',
            isCustom: false,
          ),
          name: 'Should not persist',
        ),
      );
      expect(
        (result as WorkoutFailure<WorkoutTemplate>).kind,
        WorkoutFailureKind.invalidData,
      );
      expect(gateway.templates[original.id]?['name'], original.name);
      expect(gateway.children[original.id]?.single['exercise_id'], builtin.id);
      expect(gateway.atomicUpdateCalls, 0);
    },
  );

  test(
    'exercise replacement failure rolls back metadata and child rows',
    () async {
      final created = await repository.createTemplate(
        _draft(
          exercise: WorkoutExerciseReference(
            exerciseId: builtin.id,
            isCustom: false,
          ),
        ),
      );
      final original = (created as WorkoutSuccess<WorkoutTemplate>).value;
      final originalChild = Map<String, dynamic>.of(
        gateway.children[original.id]!.single,
      );
      gateway.failWrites = true;
      final replacementExercise = const LocalExerciseRepository()
          .getAllBuiltInExercises()[1];
      final result = await repository.updateTemplate(
        original.id,
        _draft(
          exercise: WorkoutExerciseReference(
            exerciseId: replacementExercise.id,
            isCustom: false,
          ),
          name: 'Partially changed',
        ),
      );
      expect(
        (result as WorkoutFailure<WorkoutTemplate>).kind,
        WorkoutFailureKind.unavailable,
      );
      expect(gateway.templates[original.id]?['name'], original.name);
      expect(gateway.children[original.id], [originalChild]);
      expect(gateway.atomicUpdateCalls, 1);
    },
  );

  test(
    'sanitizes template write failures and leaves no created parent',
    () async {
      gateway.failWrites = true;
      final result = await repository.createTemplate(
        _draft(
          exercise: WorkoutExerciseReference(
            exerciseId: builtin.id,
            isCustom: false,
          ),
        ),
      );
      expect(
        (result as WorkoutFailure<WorkoutTemplate>).kind,
        WorkoutFailureKind.unavailable,
      );
      expect(gateway.templates, isEmpty);
    },
  );

  test(
    'persists and restores per-hand mass and non-mass template target loads',
    () async {
      final result = await repository.createTemplate(
        WorkoutTemplateDraft(
          name: 'Mixed targets',
          exercises: [
            WorkoutTemplateExerciseDraft(
              exercise: WorkoutExerciseReference(
                exerciseId: 'incline_dumbbell_chest_press',
                isCustom: false,
              ),
              order: 1,
              plannedSets: 3,
              targetRepetitions: 10,
              targetLoadType: WorkoutLoadType.mass,
              targetLoadValue: 12.5,
              targetLoadUnit: WorkoutLoadUnit.kg,
              targetLoadBasis: WorkoutLoadBasis.perHand,
            ),
            WorkoutTemplateExerciseDraft(
              exercise: WorkoutExerciseReference(
                exerciseId: 'butterfly',
                isCustom: false,
              ),
              order: 2,
              plannedSets: 3,
              targetRepetitions: 12,
              targetLoadType: WorkoutLoadType.plateCount,
              targetLoadValue: 6,
              targetLoadUnit: WorkoutLoadUnit.plate,
              targetLoadBasis: WorkoutLoadBasis.notApplicable,
            ),
          ],
        ),
      );
      expect(result, isA<WorkoutSuccess<WorkoutTemplate>>());
      final created = (result as WorkoutSuccess<WorkoutTemplate>).value;
      expect(created.exercises[0].targetWeightKg, 25.0);
      expect(created.exercises[0].targetLoadValue, 12.5);
      expect(created.exercises[0].targetLoadBasis, WorkoutLoadBasis.perHand);
      expect(created.exercises[1].targetWeightKg, isNull);
      expect(created.exercises[1].targetLoadType, WorkoutLoadType.plateCount);
      expect(created.exercises[1].targetLoadValue, 6);
    },
  );

  test(
    'returns invalidData when a stored template row has a non-string id',
    () async {
      gateway.templates[templateId] = {
        'id': 12345,
        'owner_user_id': user,
        'name': 'Malformed row',
      };

      final result = await repository.getTemplate(templateId);

      expect(
        (result as WorkoutFailure<WorkoutTemplate?>).kind,
        WorkoutFailureKind.invalidData,
      );
    },
  );

  test('decodeTemplateRpcRow, decodeNullableTemplateRpcRow, and mapPostgrestCode handle edge payloads and 23503 foreignKeyViolation', () {
    final row = <String, dynamic>{
      'id': templateId,
      'owner_user_id': user,
      'name': 'Push Day',
    };

    expect(
      SupabaseWorkoutTemplateGateway.decodeTemplateRpcRow(row),
      equals(row),
    );
    expect(
      SupabaseWorkoutTemplateGateway.decodeTemplateRpcRow([row]),
      equals(row),
    );
    expect(
      SupabaseWorkoutTemplateGateway.decodeNullableTemplateRpcRow(null),
      isNull,
    );
    expect(
      SupabaseWorkoutTemplateGateway.decodeNullableTemplateRpcRow([null]),
      isNull,
    );
    expect(
      SupabaseWorkoutTemplateGateway.decodeNullableTemplateRpcRow({
        'id': null,
        'owner_user_id': null,
        'name': null,
        'description': null,
        'created_at': null,
        'updated_at': null,
      }),
      isNull,
    );
    expect(
      SupabaseWorkoutTemplateGateway.decodeNullableTemplateRpcRow(row),
      equals(row),
    );
    expect(
      SupabaseWorkoutTemplateGateway.mapPostgrestCode('23503'),
      WorkoutGatewayFailureKind.foreignKeyViolation,
    );

    for (final bad in <Object?>[
      <String, dynamic>{},
      <Object?>[],
      <Object?>[row, row],
      'unexpected',
      <Object?, Object?>{1: 'non-string-key'},
    ]) {
      expect(
        () => SupabaseWorkoutTemplateGateway.decodeNullableTemplateRpcRow(bad),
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

  test('accepts mixed-case owner UUIDs and maps StateError gateway throws to unexpected', () async {
    final ft09Gateway = _Ft09TemplateGateway()
      ..authenticatedUserId = user.toUpperCase();
    ft09Gateway.templates[templateId] = {
      'id': templateId,
      'owner_user_id': user,
      'name': 'Lowercase Owner Plan',
      'description': null,
      'created_at': now,
      'updated_at': now,
    };
    final ft09Repo = SupabaseWorkoutTemplateRepository.withGateway(
      ft09Gateway,
      const LocalExerciseRepository(),
    );

    final loaded = await ft09Repo.getTemplate(templateId);
    expect(loaded, isA<WorkoutSuccess<WorkoutTemplate?>>());
    expect(
      (loaded as WorkoutSuccess<WorkoutTemplate?>).value?.name,
      'Lowercase Owner Plan',
    );

    ft09Gateway.forcedError = StateError('boom');
    final failed = await ft09Repo.listTemplates();
    expect(failed, isA<WorkoutFailure<List<WorkoutTemplate>>>());
    expect(
      (failed as WorkoutFailure<List<WorkoutTemplate>>).kind,
      WorkoutFailureKind.unexpected,
    );
  });

  test('maps SQLSTATE 23503 to referenceConflict instead of notFound on template deletion', () async {
    final created = await repository.createTemplate(
      _draft(
        exercise: WorkoutExerciseReference(
          exerciseId: builtin.id,
          isCustom: false,
        ),
      ),
    );
    final id = (created as WorkoutSuccess<WorkoutTemplate>).value.id;

    final mappedKind = SupabaseWorkoutTemplateGateway.mapPostgrestCode('23503');
    expect(mappedKind, WorkoutGatewayFailureKind.foreignKeyViolation);
    gateway.forcedDeleteFailure = mappedKind;

    final result = await repository.deleteTemplate(id);
    expect(result, isA<WorkoutFailure<void>>());
    expect(
      (result as WorkoutFailure<void>).kind,
      WorkoutFailureKind.referenceConflict,
    );
    expect(gateway.templates.containsKey(id), isTrue);

    gateway.forcedDeleteFailure = null;
    const missingId = '123e4567-e89b-42d3-a456-426614174098';
    final missingResult = await repository.deleteTemplate(missingId);
    expect(
      (missingResult as WorkoutFailure<void>).kind,
      WorkoutFailureKind.notFound,
    );
  });

  test('fake-gateway simulation clears only source_template_id on historical sessions when template is deleted', () async {
    final created = await repository.createTemplate(
      _draft(
        exercise: WorkoutExerciseReference(
          exerciseId: builtin.id,
          isCustom: false,
        ),
      ),
    );
    final id = (created as WorkoutSuccess<WorkoutTemplate>).value.id;
    const completedSessionId = '123e4567-e89b-42d3-a456-426614174201';
    gateway.historicalSessions[completedSessionId] = {
      'id': completedSessionId,
      'owner_user_id': user,
      'source_template_id': id,
      'workout_name': 'Morning plan',
      'status': 'completed',
      'recorded_duration_seconds': 1800,
      'duration_source': 'user_entered',
      'started_at': now,
      'completed_at': now,
      'updated_at': now,
    };

    final deleted = await repository.deleteTemplate(id);
    expect(deleted, isA<WorkoutSuccess<void>>());
    expect(gateway.templates.containsKey(id), isFalse);
    expect(gateway.children.containsKey(id), isFalse);

    final preserved = gateway.historicalSessions[completedSessionId]!;
    expect(preserved['source_template_id'], isNull);
    expect(preserved['owner_user_id'], user);
    expect(preserved['workout_name'], 'Morning plan');
    expect(preserved['status'], 'completed');
    expect(preserved['recorded_duration_seconds'], 1800);
    expect(preserved['duration_source'], 'user_entered');
    expect(preserved['started_at'], now);
    expect(preserved['completed_at'], now);
    expect(preserved['updated_at'], now);
  });

  test(
    'persists and restores optional target_rest_seconds override and enforces 15-600s bounds',
    () async {
      expect(
        () => WorkoutTemplateExerciseDraft(
          exercise: WorkoutExerciseReference(
            exerciseId: builtin.id,
            isCustom: false,
          ),
          order: 1,
          plannedSets: 3,
          targetRestSeconds: 10,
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
        () => WorkoutTemplateExerciseDraft(
          exercise: WorkoutExerciseReference(
            exerciseId: builtin.id,
            isCustom: false,
          ),
          order: 1,
          plannedSets: 3,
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

      final created = await repository.createTemplate(
        WorkoutTemplateDraft(
          name: 'Rest Override Template',
          exercises: [
            WorkoutTemplateExerciseDraft(
              exercise: WorkoutExerciseReference(
                exerciseId: builtin.id,
                isCustom: false,
              ),
              order: 1,
              plannedSets: 3,
              targetRestSeconds: 150,
            ),
            WorkoutTemplateExerciseDraft(
              exercise: WorkoutExerciseReference(
                exerciseId: const LocalExerciseRepository()
                    .getAllBuiltInExercises()[1]
                    .id,
                isCustom: false,
              ),
              order: 2,
              plannedSets: 3,
            ),
          ],
        ),
      );

      expect(created, isA<WorkoutSuccess<WorkoutTemplate>>());
      final template = (created as WorkoutSuccess<WorkoutTemplate>).value;
      expect(template.exercises[0].targetRestSeconds, 150);
      expect(template.exercises[1].targetRestSeconds, isNull);

      final reloaded = await repository.getTemplate(template.id);
      final loadedTemplate =
          (reloaded as WorkoutSuccess<WorkoutTemplate?>).value!;
      expect(loadedTemplate.exercises[0].targetRestSeconds, 150);
      expect(loadedTemplate.exercises[1].targetRestSeconds, isNull);

      // Backward compatibility: legacy row without target_rest_seconds key deserializes as null.
      gateway.children[template.id]!.first.remove('target_rest_seconds');
      final legacyReload = await repository.getTemplate(template.id);
      expect(
        (legacyReload as WorkoutSuccess<WorkoutTemplate?>)
            .value!
            .exercises
            .first
            .targetRestSeconds,
        isNull,
      );
    },
  );
}

class _Ft09TemplateGateway extends _MemoryGateway {
  Object? forcedError;

  @override
  Future<List<WorkoutDataRow>> selectTemplates(String userId) async {
    if (forcedError case final error?) throw error;
    return templates.values
        .where(
          (row) =>
              (row['owner_user_id'] as String?)?.toLowerCase() ==
              userId.toLowerCase(),
        )
        .toList();
  }

  @override
  Future<WorkoutDataRow?> selectTemplate(String userId, String id) async {
    if (forcedError case final error?) throw error;
    final row = templates[id];
    return (row?['owner_user_id'] as String?)?.toLowerCase() ==
            userId.toLowerCase()
        ? Map.of(row!)
        : null;
  }
}
