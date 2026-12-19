import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// Source-derived contract: this is deliberately not presented as generated
// Supabase Database types. It pins the schema assumptions used by Flutter.
const _tableColumns = <String, Map<String, String>>{
  'profiles': {
    'user_id': 'uuid',
    'full_name': 'text',
    'date_of_birth': 'date',
    'gender': 'text',
    'height_cm': 'numeric(7, 2)',
    'preferred_measurement_unit': 'text',
    'created_at': 'timestamptz',
    'updated_at': 'timestamptz',
  },
  'fitness_profiles': {
    'user_id': 'uuid',
    'current_weight_kg': 'numeric(9, 2)',
    'preferred_weight_unit': 'text',
    'activity_level': 'text',
    'experience_level': 'text',
    'goal_category': 'text',
    'created_at': 'timestamptz',
    'updated_at': 'timestamptz',
  },
  'fitness_targets': {
    'user_id': 'uuid',
    'current_weight_kg': 'numeric(9, 2)',
    'target_weight_kg': 'numeric(9, 2)',
    'daily_calorie_target': 'integer',
    'daily_protein_target_grams': 'integer',
    'daily_carbohydrate_target_grams': 'integer',
    'daily_fat_target_grams': 'integer',
    'created_at': 'timestamptz',
    'updated_at': 'timestamptz',
  },
  'custom_exercises': {
    'id': 'uuid',
    'user_id': 'uuid',
    'name': 'text',
    'category_id': 'text',
    'description': 'text',
    'instructions': 'text[]',
    'primary_muscles': 'text[]',
    'secondary_muscles': 'text[]',
    'equipment': 'text[]',
    'difficulty': 'text',
    'exercise_type': 'text',
    'created_at': 'timestamptz',
    'updated_at': 'timestamptz',
  },
  'workout_templates': {
    'id': 'uuid',
    'owner_user_id': 'uuid',
    'name': 'text',
    'description': 'text',
    'created_at': 'timestamptz',
    'updated_at': 'timestamptz',
  },
  'workout_template_exercises': {
    'id': 'uuid',
    'owner_user_id': 'uuid',
    'template_id': 'uuid',
    'exercise_id': 'text',
    'exercise_source': 'text',
    'exercise_owner_id': 'uuid',
    'exercise_order': 'integer',
    'planned_sets': 'integer',
    'target_repetitions': 'integer',
    'target_weight_kg': 'numeric(9, 3)',
    'notes': 'text',
    'created_at': 'timestamptz',
    'updated_at': 'timestamptz',
  },
  'workout_sessions': {
    'id': 'uuid',
    'owner_user_id': 'uuid',
    'source_template_id': 'uuid',
    'workout_name': 'text',
    'started_at': 'timestamptz',
    'completed_at': 'timestamptz',
    'abandoned_at': 'timestamptz',
    'status': 'text',
    'recorded_duration_seconds': 'bigint',
    'is_manual_log': 'boolean',
    'notes': 'text',
    'created_at': 'timestamptz',
    'updated_at': 'timestamptz',
  },
  'workout_session_exercises': {
    'id': 'uuid',
    'owner_user_id': 'uuid',
    'session_id': 'uuid',
    'exercise_id': 'text',
    'exercise_source': 'text',
    'exercise_owner_id': 'uuid',
    'exercise_order': 'integer',
    'planned_sets': 'integer',
    'target_repetitions': 'integer',
    'target_weight_kg': 'numeric(9, 3)',
    'notes': 'text',
    'created_at': 'timestamptz',
    'updated_at': 'timestamptz',
  },
  'workout_sets': {
    'id': 'uuid',
    'owner_user_id': 'uuid',
    'session_exercise_id': 'uuid',
    'set_number': 'integer',
    'repetitions': 'integer',
    'weight_kg': 'numeric(9, 3)',
    'is_completed': 'boolean',
    'notes': 'text',
    'created_at': 'timestamptz',
    'updated_at': 'timestamptz',
  },
  'cardio_activities': {
    'id': 'uuid',
    'owner_user_id': 'uuid',
    'activity_type_id': 'text',
    'title': 'text',
    'activity_at': 'timestamptz',
    'duration_seconds': 'bigint',
    'distance_km': 'double precision',
    'calories_burned_kcal': 'integer',
    'notes': 'text',
    'exercise_id': 'text',
    'exercise_source': 'text',
    'exercise_owner_id': 'uuid',
    'exercise_name_snapshot': 'text',
    'created_at': 'timestamptz',
    'updated_at': 'timestamptz',
  },
  'daily_step_records': {
    'id': 'uuid',
    'owner_user_id': 'uuid',
    'record_date': 'date',
    'step_count': 'integer',
    'recording_source': 'text',
    'created_at': 'timestamptz',
    'updated_at': 'timestamptz',
  },
  'daily_step_goals': {
    'user_id': 'uuid',
    'daily_target': 'integer',
    'created_at': 'timestamptz',
    'updated_at': 'timestamptz',
  },
  'food_items': {
    'food_id': 'text',
    'owner_user_id': 'uuid',
    'is_built_in': 'boolean',
    'english_name': 'text',
    'local_name': 'text',
    'category': 'text',
    'description': 'text',
    'aliases': 'text[]',
    'calories_kcal': 'numeric(10, 3)',
    'protein_g': 'numeric(10, 3)',
    'carbohydrates_g': 'numeric(10, 3)',
    'fat_g': 'numeric(10, 3)',
    'fiber_g': 'numeric(10, 3)',
    'sugar_g': 'numeric(10, 3)',
    'saturated_fat_g': 'numeric(10, 3)',
    'servings': 'jsonb',
    'source_name': 'text',
    'source_reference': 'text',
    'data_quality': 'text',
    'provenance_notes': 'text',
    'created_at': 'timestamptz',
    'updated_at': 'timestamptz',
  },
  'meal_entries': {
    'id': 'uuid',
    'owner_user_id': 'uuid',
    'food_id': 'text',
    'food_name_snapshot': 'text',
    'meal_type': 'text',
    'calendar_date': 'date',
    'quantity_grams': 'numeric(10, 3)',
    'calories_kcal': 'numeric(12, 4)',
    'protein_g': 'numeric(12, 4)',
    'carbohydrates_g': 'numeric(12, 4)',
    'fat_g': 'numeric(12, 4)',
    'fiber_g': 'numeric(12, 4)',
    'sugar_g': 'numeric(12, 4)',
    'saturated_fat_g': 'numeric(12, 4)',
    'created_at': 'timestamptz',
    'updated_at': 'timestamptz',
  },
  'nutrition_daily_goals': {
    'user_id': 'uuid',
    'daily_calories_kcal': 'numeric(12, 2)',
    'daily_protein_g': 'numeric(12, 3)',
    'daily_carbohydrates_g': 'numeric(12, 3)',
    'daily_fat_g': 'numeric(12, 3)',
    'created_at': 'timestamptz',
    'updated_at': 'timestamptz',
  },
  'hydration_entries': {
    'id': 'uuid',
    'user_id': 'uuid',
    'amount_ml': 'integer',
    'consumed_date': 'date',
    'consumed_at': 'timestamptz',
    'created_at': 'timestamptz',
    'updated_at': 'timestamptz',
  },
  'hydration_daily_goals': {
    'user_id': 'uuid',
    'target_ml': 'integer',
    'created_at': 'timestamptz',
    'updated_at': 'timestamptz',
  },
  'weight_records': {
    'id': 'uuid',
    'owner_user_id': 'uuid',
    'weight_kg': 'numeric(6, 2)',
    'measured_on': 'date',
    'created_at': 'timestamptz',
    'updated_at': 'timestamptz',
  },
  'weight_goals': {
    'id': 'uuid',
    'owner_user_id': 'uuid',
    'target_weight_kg': 'numeric(6, 2)',
    'goal_created_on': 'date',
    'created_at': 'timestamptz',
    'updated_at': 'timestamptz',
  },
  'progress_photos': {
    'id': 'uuid',
    'owner_user_id': 'uuid',
    'storage_object_path': 'text',
    'capture_date': 'date',
    'mime_type': 'text',
    'file_size_bytes': 'integer',
    'image_width': 'integer',
    'image_height': 'integer',
    'note': 'text',
    'created_at': 'timestamptz',
    'updated_at': 'timestamptz',
  },
  'account_deletion_operations': {
    'operation_id': 'uuid',
    'owner_user_id': 'uuid',
    'status': 'text',
    'storage_cleanup_completed': 'boolean',
    'database_cleanup_completed': 'boolean',
    'auth_deletion_completed': 'boolean',
    'last_error_code': 'text',
    'created_at': 'timestamptz',
    'updated_at': 'timestamptz',
    'completed_at': 'timestamptz',
  },
};

const _requiredColumns = <String, Set<String>>{
  'profiles': {
    'user_id',
    'full_name',
    'preferred_measurement_unit',
    'created_at',
    'updated_at',
  },
  'fitness_profiles': {
    'user_id',
    'preferred_weight_unit',
    'created_at',
    'updated_at',
  },
  'fitness_targets': {'user_id', 'created_at', 'updated_at'},
  'custom_exercises': {
    'id',
    'user_id',
    'name',
    'category_id',
    'description',
    'instructions',
    'primary_muscles',
    'secondary_muscles',
    'equipment',
    'difficulty',
    'exercise_type',
    'created_at',
    'updated_at',
  },
  'workout_templates': {
    'id',
    'owner_user_id',
    'name',
    'created_at',
    'updated_at',
  },
  'workout_template_exercises': {
    'id',
    'owner_user_id',
    'template_id',
    'exercise_id',
    'exercise_source',
    'exercise_order',
    'planned_sets',
    'created_at',
    'updated_at',
  },
  'workout_sessions': {
    'id',
    'owner_user_id',
    'workout_name',
    'started_at',
    'status',
    'created_at',
    'updated_at',
  },
  'workout_session_exercises': {
    'id',
    'owner_user_id',
    'session_id',
    'exercise_id',
    'exercise_source',
    'exercise_order',
    'created_at',
    'updated_at',
  },
  'workout_sets': {
    'id',
    'owner_user_id',
    'session_exercise_id',
    'set_number',
    'repetitions',
    'weight_kg',
    'is_completed',
    'created_at',
    'updated_at',
  },
  'cardio_activities': {
    'id',
    'owner_user_id',
    'activity_type_id',
    'activity_at',
    'duration_seconds',
    'created_at',
    'updated_at',
  },
  'daily_step_records': {
    'id',
    'owner_user_id',
    'record_date',
    'step_count',
    'recording_source',
    'created_at',
    'updated_at',
  },
  'daily_step_goals': {'user_id', 'daily_target', 'created_at', 'updated_at'},
  'food_items': {
    'food_id',
    'is_built_in',
    'english_name',
    'category',
    'description',
    'aliases',
    'servings',
    'source_name',
    'source_reference',
    'data_quality',
    'created_at',
    'updated_at',
  },
  'meal_entries': {
    'id',
    'owner_user_id',
    'food_id',
    'food_name_snapshot',
    'meal_type',
    'calendar_date',
    'quantity_grams',
    'calories_kcal',
    'protein_g',
    'carbohydrates_g',
    'fat_g',
    'created_at',
    'updated_at',
  },
  'nutrition_daily_goals': {'user_id', 'created_at', 'updated_at'},
  'hydration_entries': {
    'id',
    'user_id',
    'amount_ml',
    'consumed_date',
    'consumed_at',
    'created_at',
    'updated_at',
  },
  'hydration_daily_goals': {'user_id', 'target_ml', 'created_at', 'updated_at'},
  'weight_records': {
    'id',
    'owner_user_id',
    'weight_kg',
    'measured_on',
    'created_at',
    'updated_at',
  },
  'weight_goals': {
    'id',
    'owner_user_id',
    'target_weight_kg',
    'goal_created_on',
    'created_at',
    'updated_at',
  },
  'progress_photos': {
    'id',
    'owner_user_id',
    'storage_object_path',
    'capture_date',
    'mime_type',
    'file_size_bytes',
    'created_at',
    'updated_at',
  },
  'account_deletion_operations': {
    'operation_id',
    'status',
    'storage_cleanup_completed',
    'database_cleanup_completed',
    'auth_deletion_completed',
    'created_at',
    'updated_at',
  },
};

const _nullableColumns = <String, Set<String>>{
  'profiles': {'date_of_birth', 'gender', 'height_cm'},
  'fitness_profiles': {
    'current_weight_kg',
    'activity_level',
    'experience_level',
    'goal_category',
  },
  'fitness_targets': {
    'current_weight_kg',
    'target_weight_kg',
    'daily_calorie_target',
    'daily_protein_target_grams',
    'daily_carbohydrate_target_grams',
    'daily_fat_target_grams',
  },
  'workout_templates': {'description'},
  'workout_template_exercises': {
    'exercise_owner_id',
    'target_repetitions',
    'target_weight_kg',
    'notes',
  },
  'workout_sessions': {
    'source_template_id',
    'completed_at',
    'abandoned_at',
    'notes',
    'recorded_duration_seconds',
  },
  'workout_session_exercises': {
    'exercise_owner_id',
    'target_repetitions',
    'target_weight_kg',
    'notes',
  },
  'workout_sets': {'notes'},
  'cardio_activities': {
    'title',
    'distance_km',
    'calories_burned_kcal',
    'notes',
    'exercise_id',
    'exercise_source',
    'exercise_owner_id',
    'exercise_name_snapshot',
  },
  'food_items': {
    'owner_user_id',
    'local_name',
    'calories_kcal',
    'protein_g',
    'carbohydrates_g',
    'fat_g',
    'fiber_g',
    'sugar_g',
    'saturated_fat_g',
  },
  'meal_entries': {'fiber_g', 'sugar_g', 'saturated_fat_g'},
  'nutrition_daily_goals': {
    'daily_calories_kcal',
    'daily_protein_g',
    'daily_carbohydrates_g',
    'daily_fat_g',
  },
  'progress_photos': {'image_width', 'image_height', 'note'},
  'account_deletion_operations': {
    'owner_user_id',
    'last_error_code',
    'completed_at',
  },
};

const _rpcSignatures = <String, String>{
  'fittrack_replace_workout_template_exercises':
      'p_template_id uuid,p_exercises jsonb',
  'fittrack_create_workout_template':
      'p_name text,p_description text,p_exercises jsonb',
  'fittrack_update_workout_template':
      'p_template_id uuid,p_name text,p_description text,p_exercises jsonb',
  'fittrack_start_workout_session': 'p_template_id uuid,p_workout_name text',
  'fittrack_update_active_workout':
      'p_session_id uuid,p_workout_name text,p_notes text',
  'fittrack_add_workout_session_exercise': 'p_session_id uuid,p_exercise_id text,p_exercise_source text,p_exercise_owner_id uuid,p_planned_sets integer,p_target_repetitions integer,p_target_weight_kg numeric,p_notes text',
  'fittrack_reorder_workout_session_exercises':
      'p_session_id uuid,p_exercise_ids uuid[]',
  'fittrack_remove_workout_session_exercise':
      'p_session_id uuid,p_exercise_id uuid',
  'fittrack_finish_workout_session': 'p_session_id uuid,p_status text',
  'fittrack_previous_workout_performance': 'p_session_id uuid',
  'fittrack_workout_analytics': 'p_from timestamptz default null,p_through timestamptz default null,p_after timestamptz default null,p_after_id uuid default null,p_limit integer default 50',
  'fittrack_save_workout_set': 'p_set_id uuid,p_session_exercise_id uuid,p_repetitions integer,p_weight_kg numeric,p_is_completed boolean,p_notes text',
  'fittrack_delete_workout_set': 'p_set_id uuid',
  'fittrack_log_manual_strength_exercise': 'p_exercise_id text,p_exercise_source text,p_exercise_owner_id uuid,p_exercise_name text,p_recorded_duration_seconds bigint,p_sets jsonb',
  'fittrack_log_manual_strength_template':
      'p_template_id uuid,p_exercises jsonb,p_recorded_duration_seconds bigint',
  'fittrack_delete_manual_strength_exercise': 'p_session_id uuid',
  'fittrack_cardio_analytics':
      'p_from timestamptz default null,p_through timestamptz default null',
};

void main() {
  final migrationFiles =
      Directory('supabase/migrations')
          .listSync()
          .whereType<File>()
          .where((file) => file.path.endsWith('.sql'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  final migrationSql = _normalizeSql(
    migrationFiles.map((file) => file.readAsStringSync()).join('\n'),
  );
  final migrationByName = {
    for (final file in migrationFiles)
      file.uri.pathSegments.last: _normalizeSql(file.readAsStringSync()),
  };

  test('ordered source migrations and all application tables stay inventoried', () {
    expect(migrationFiles, hasLength(21));
    expect(_tableColumns, hasLength(21));
    for (final table in _tableColumns.keys) {
      expect(
        migrationSql,
        contains('create table if not exists public.$table ('),
        reason: 'Migration source must retain public.$table',
      );
    }
    expect(
      migrationSql,
      contains(
        'public.workout_session_exercises add column if not exists planned_sets integer not null default 1',
      ),
    );
    expect(
      migrationSql,
      contains('add column if not exists target_repetitions integer'),
    );
    expect(
      migrationSql,
      contains('add column if not exists target_weight_kg numeric(9,3)'),
    );
    expect(
      migrationByName['202612150017_manual_workout_logging.sql'],
      contains('recorded_duration_seconds between 1 and 9007199254740991'),
    );
    expect(
      migrationByName['202612150017_manual_workout_logging.sql'],
      contains(
        'add column if not exists is_manual_log boolean not null default false',
      ),
    );
    expect(
      migrationByName['202612150017_manual_workout_logging.sql'],
      isNot(contains('estimated_duration_seconds')),
    );
    final batchMigration =
        migrationByName['202612150018_workout_template_batch_manual_logging.sql']!;
    expect(
      batchMigration,
      contains(
        'create or replace function public.fittrack_log_manual_strength_template',
      ),
    );
    expect(
      batchMigration,
      contains(
        "grant execute on function public.fittrack_log_manual_strength_template",
      ),
    );
    expect(
      batchMigration,
      contains("source_template_id, workout_name, started_at, completed_at"),
    );
    expect(
      batchMigration,
      contains('target_repetitions, target_weight_kg, notes'),
    );
    expect(batchMigration, contains('p_recorded_duration_seconds bigint'));
    expect(batchMigration, isNot(contains('estimated_duration_seconds')));
    expect(
      migrationByName['202612150017_manual_workout_logging.sql'],
      contains(
        'grant execute on function public.fittrack_log_manual_strength_exercise',
      ),
    );
  });

  test('table columns retain their PostgreSQL types and core nullability', () {
    for (final entry in _tableColumns.entries) {
      final columns = _columnDefinitions(migrationSql, entry.key);
      for (final column in entry.value.entries) {
        final definition = columns[column.key];
        expect(definition, isNotNull, reason: '${entry.key}.${column.key}');
        expect(
          _declaredType(definition!),
          column.value.replaceAll(' ', ''),
          reason: '${entry.key}.${column.key} PostgreSQL type',
        );
      }
      for (final column in _requiredColumns[entry.key] ?? const <String>{}) {
        final definition = columns[column];
        if (definition == null) continue; // Added by a later ALTER TABLE.
        expect(
          definition,
          anyOf(contains('not null'), contains('primary key')),
          reason: '${entry.key}.$column must be required',
        );
      }
      for (final column in _nullableColumns[entry.key] ?? const <String>{}) {
        final definition = columns[column];
        expect(definition, isNotNull, reason: '${entry.key}.$column');
        expect(
          definition,
          isNot(contains('not null')),
          reason: '${entry.key}.$column is nullable',
        );
      }
      for (final column in entry.value.keys) {
        final definition = columns[column]!;
        if ((_nullableColumns[entry.key] ?? const <String>{}).contains(
          column,
        )) {
          expect(
            definition,
            isNot(contains('not null')),
            reason: '${entry.key}.$column must remain nullable',
          );
        } else {
          expect(
            definition,
            anyOf(contains('not null'), contains('primary key')),
            reason: '${entry.key}.$column must remain required',
          );
        }
      }
    }
  });

  test('important defaults, constraints, ownership, and deletion dependencies persist', () {
    final requiredFragments = [
      'user_id uuid primary key references auth.users (id) on delete cascade',
      'id uuid primary key default gen_random_uuid()',
      'unique (owner_user_id, record_date)',
      'constraint weight_records_one_per_day unique (owner_user_id, measured_on)',
      'unique (template_id, exercise_order)',
      'references public.workout_templates(id, owner_user_id) on delete restrict',
      'references public.workout_templates(id, owner_user_id) on delete cascade',
      'references public.workout_sessions(id, owner_user_id) on delete cascade',
      'references public.workout_session_exercises(id, owner_user_id) on delete cascade',
      'constraint nutrition_goals_at_least_one check',
      'check ((is_built_in and owner_user_id is null) or (not is_built_in and owner_user_id is not null))',
      'check (fiber_g is null or carbohydrates_g is null or fiber_g <= carbohydrates_g)',
      'check (saturated_fat_g is null or fat_g is null or saturated_fat_g <= fat_g)',
      'constraint progress_photos_storage_path_owner_id check',
      'grant all on table public.account_deletion_operations to service_role',
      'revoke all on table public.account_deletion_operations from public, anon, authenticated',
      'auth_deletion_completed boolean not null default false',
    ];
    for (final fragment in requiredFragments) {
      expect(migrationSql, contains(fragment), reason: fragment);
    }
    expect(
      migrationByName['202612090009_meal_logging.sql'],
      isNot(contains('references public.food_items')),
      reason: 'Historical meal nutrient/name snapshots do not cascade with food rows',
    );
  });

  test(
    'daily step date and cardio duration bounds match application contracts',
    () {
      final steps = migrationByName['202612080007_daily_steps.sql']!;
      expect(
        steps,
        isNot(contains('record_date date not null check')),
        reason: 'A moving date boundary must not be encoded as a CHECK.',
      );
      expect(steps, contains('fittrack_validate_daily_step_record_date()'));
      expect(
        steps,
        contains(
          "new.record_date > (statement_timestamp() at time zone "
          "'utc')::date + 1",
        ),
        reason:
            'The existing UTC tomorrow tolerance is enforced at write time.',
      );
      expect(
        steps,
        contains(
          'before insert or update of record_date on public.daily_step_records',
        ),
      );

      final cardio = migrationByName['202612080005_cardio_activities.sql']!;
      expect(
        cardio,
        contains('duration_seconds between 1 and 9007199254740991'),
        reason: 'Database storage must match the Dart Web-safe integer bound.',
      );
      expect(cardio, contains("'other'"));

      final cardioRefs =
          migrationByName['202612190019_cardio_exercise_references.sql']!;
      for (final column in [
        'add column if not exists exercise_id text',
        'add column if not exists exercise_source text',
        'add column if not exists exercise_owner_id uuid',
        'add column if not exists exercise_name_snapshot text',
      ]) {
        expect(cardioRefs, contains(column), reason: column);
      }
      expect(
        cardioRefs,
        contains('add constraint cardio_activities_exercise_reference_check'),
      );
      expect(
        cardioRefs,
        contains("exercise_source is not null and exercise_source = 'built_in'"),
      );
      expect(
        cardioRefs,
        contains("exercise_source is not null and exercise_source = 'custom'"),
      );
      expect(
        cardioRefs,
        contains('exercise_owner_id is not null and exercise_owner_id = owner_user_id'),
      );
      expect(
        cardioRefs,
        isNot(contains('references public.custom_exercises')),
        reason:
            'Deleting a custom exercise must not cascade or block historical cardio rows.',
      );
      expect(cardioRefs, isNot(contains('on delete cascade')));
      expect(
        cardioRefs,
        contains('index if not exists cardio_activities_owner_exercise_idx'),
      );
      expect(
        cardioRefs,
        contains(
          'create or replace function public.fittrack_validate_cardio_exercise_reference()',
        ),
      );
      expect(
        cardioRefs,
        contains('security invoker set search_path = pg_catalog, public'),
      );
      expect(
        cardioRefs,
        contains(
          'revoke all on function public.fittrack_validate_cardio_exercise_reference() from public, anon, authenticated',
        ),
      );
      expect(cardioRefs, contains('c.user_id = new.owner_user_id'));
      expect(cardioRefs, contains("matched_exercise_type <> 'cardio'"));
      expect(
        cardioRefs,
        contains('before insert or update on public.cardio_activities'),
      );
      expect(
        cardioRefs,
        contains(
          'create or replace function public.fittrack_log_manual_strength_exercise(',
        ),
      );
      expect(cardioRefs, contains("and c.exercise_type <> 'cardio'"));
      expect(
        cardioRefs,
        contains('security definer set search_path = pg_catalog, public, auth'),
      );
      expect(
        cardioRefs,
        contains(
          'grant execute on function public.fittrack_log_manual_strength_exercise( text, text, uuid, text, bigint, jsonb ) to authenticated',
        ),
      );

      final builtInCardioValidation =
          migrationByName['202612190020_cardio_builtin_exercise_validation.sql']!;
      expect(
        builtInCardioValidation,
        contains(
          'create or replace function public.fittrack_validate_cardio_exercise_reference()',
        ),
      );
      expect(
        builtInCardioValidation,
        contains('security invoker set search_path = pg_catalog, public'),
      );
      expect(
        builtInCardioValidation,
        contains(
          'revoke all on function public.fittrack_validate_cardio_exercise_reference() from public, anon, authenticated',
        ),
      );
      for (final pair in [
        "when 'treadmill_brisk_walk' then 'treadmill brisk walk'",
        "when 'stationary_bike' then 'stationary bike'",
        "when 'rowing_machine' then 'rowing machine'",
        "when 'jump_rope' then 'jump rope'",
      ]) {
        expect(builtInCardioValidation, contains(pair), reason: pair);
      }
      expect(
        builtInCardioValidation,
        contains('new.exercise_name_snapshot := canonical_built_in_name;'),
      );
      expect(
        builtInCardioValidation,
        contains('new.exercise_name_snapshot := matched_exercise_name;'),
      );
      expect(
        builtInCardioValidation,
        contains('historical exercise snapshot cannot be edited directly.'),
      );
      expect(
        builtInCardioValidation,
        contains('built-in cardio exercise unavailable.'),
      );
      expect(
        builtInCardioValidation,
        isNot(contains('grant insert')),
      );
      expect(
        builtInCardioValidation,
        isNot(contains('grant update')),
      );

      final cardioOptionalFields =
          migrationByName['202612190021_cardio_optional_exercise_fields.sql']!;
      expect(
        cardioOptionalFields,
        contains('add constraint custom_exercises_instructions_check check'),
      );
      expect(
        cardioOptionalFields,
        contains('add constraint custom_exercises_primary_muscles_check check'),
      );
      expect(
        cardioOptionalFields,
        contains("category_id = 'cardio' and cardinality(instructions) between 0 and 20"),
      );
      expect(
        cardioOptionalFields,
        contains('or cardinality(instructions) between 2 and 20'),
      );
      expect(
        cardioOptionalFields,
        contains("category_id = 'cardio' and cardinality(primary_muscles) between 0 and 10"),
      );
      expect(
        cardioOptionalFields,
        contains('or cardinality(primary_muscles) between 1 and 10'),
      );
      expect(
        cardioOptionalFields,
        contains('public.fittrack_is_trimmed_nonempty_text_array(instructions)'),
      );
      expect(
        cardioOptionalFields,
        contains('public.fittrack_is_trimmed_nonempty_text_array(primary_muscles)'),
      );
      expect(cardioOptionalFields, isNot(contains('grant insert')));
      expect(cardioOptionalFields, isNot(contains('grant update')));
    },
  );

  test('owner RLS, grants, indexes, and private Storage stay aligned', () {
    for (final table in _tableColumns.keys.where(
      (table) => table != 'account_deletion_operations',
    )) {
      expect(
        migrationSql,
        contains('alter table public.$table enable row level security'),
        reason: table,
      );
    }
    final source = migrationSql;
    for (final policy in [
      'profiles_owner_access',
      'fitness_profiles_owner_access',
      'fitness_targets_owner_access',
      'custom_exercises_owner_access',
      'workout_templates_owner_access',
      'workout_sessions_owner_read',
      'food_items_read_visible',
      'food_items_insert_owned_custom',
      'meal_entries_owner_access',
      'daily_step_records_owner_access',
      'weight_records_owner_access',
      'progress_photos_owner_access',
      'progress_photos_storage_select_owner',
      'progress_photos_storage_insert_owner',
      'progress_photos_storage_delete_owner',
      'progress_photos_storage_deletion_freeze',
    ]) {
      expect(source, contains('create policy $policy'), reason: policy);
    }
    for (final index in [
      'custom_exercises_owner_name_uidx',
      'workout_sessions_one_active_per_owner_idx',
      'workout_session_exercises_no_duplicate_ref_idx',
      'cardio_activities_owner_date_idx',
      'daily_step_records_owner_date_idx',
      'food_items_aliases_gin_idx',
      'meal_entries_owner_history_idx',
      'hydration_entries_owner_date_history_idx',
      'weight_records_owner_history_idx',
      'progress_photos_owner_date_idx',
    ]) {
      expect(source, contains('index if not exists $index'), reason: index);
    }
    expect(
      source,
      contains(
        "values ( 'progress-photos', 'progress-photos', false, 10485760",
      ),
    );
    expect(source, contains("bucket_id = 'progress-photos'"));
    expect(source, contains("name ~ ('^' || (select auth.uid())::text"));
  });

  test('owner policies, deletion freeze, and grant exceptions cover every relation', () {
    final ownerPolicies = <String>[
      'profiles_owner_access',
      'fitness_profiles_owner_access',
      'fitness_targets_owner_access',
      'custom_exercises_owner_access',
      'workout_templates_owner_access',
      'workout_template_exercises_owner_access',
      'workout_sessions_owner_read',
      'workout_sessions_owner_insert',
      'workout_sessions_owner_update',
      'workout_session_exercises_owner_read',
      'workout_session_exercises_active_insert',
      'workout_session_exercises_active_update',
      'workout_session_exercises_active_delete',
      'workout_sets_owner_read',
      'workout_sets_active_insert',
      'workout_sets_active_update',
      'workout_sets_active_delete',
      'cardio_activities_owner_access',
      'daily_step_records_owner_access',
      'daily_step_goals_owner_access',
      'food_items_read_visible',
      'food_items_insert_owned_custom',
      'food_items_update_owned_custom',
      'food_items_delete_owned_custom',
      'meal_entries_owner_access',
      'nutrition_daily_goals_owner_access',
      'hydration_entries_owner_access',
      'hydration_daily_goals_owner_access',
      'weight_records_owner_access',
      'weight_goals_owner_access',
      'progress_photos_owner_access',
    ];
    for (final policyName in ownerPolicies) {
      final policy = _policyDefinition(migrationSql, policyName);
      expect(policy, isNotEmpty, reason: policyName);
      expect(policy, contains('to authenticated'), reason: policyName);
      expect(policy, contains('auth.uid()'), reason: policyName);
    }

    final accountTables = _tableColumns.keys.where(
      (table) => table != 'account_deletion_operations',
    );
    for (final table in accountTables) {
      expect(
        migrationSql,
        contains('create policy ${table}_deletion_freeze'),
        reason: '$table deletion freeze',
      );
      expect(
        migrationByName['202612110015_account_table_public_grant_hardening.sql'],
        contains('revoke all on table public.$table from public, anon'),
        reason: '$table is unavailable to PUBLIC and anon by table grant',
      );
    }
    expect(
      migrationSql,
      contains('security definer set search_path = pg_catalog, public'),
    );
    expect(
      migrationSql,
      contains('operation.owner_user_id = (select auth.uid())'),
    );

    expect(
      migrationSql,
      contains(
        'grant select, insert, update on table public.nutrition_daily_goals to authenticated',
      ),
    );
    expect(
      migrationSql,
      contains(
        'grant select, insert, update on table public.hydration_daily_goals',
      ),
    );
    expect(
      migrationSql,
      contains(
        'grant select, insert, update on table public.weight_goals to authenticated',
      ),
    );
    expect(
      migrationSql,
      contains(
        'grant select, insert, update, delete on table public.daily_step_goals',
      ),
    );
    expect(
      migrationSql,
      contains(
        'revoke all on table public.account_deletion_operations from public, anon, authenticated',
      ),
    );
    expect(
      migrationSql,
      contains(
        'grant all on table public.account_deletion_operations to service_role',
      ),
    );

    for (final policy in [
      'workout_session_exercises_active_insert',
      'workout_session_exercises_active_update',
      'workout_session_exercises_active_delete',
      'workout_sets_active_insert',
      'workout_sets_active_update',
      'workout_sets_active_delete',
    ]) {
      expect(
        _policyDefinition(migrationSql, policy),
        contains("s.status = 'unfinished'"),
        reason: '$policy only permits edits to an active parent session',
      );
    }
  });

  test('forward privilege hardening preserves only intended grants', () {
    const migrationName =
        '202612140016_authenticated_table_privilege_hardening.sql';
    final hardening = migrationByName[migrationName];
    expect(hardening, isNotNull);

    final userTables = _tableColumns.keys.where(
      (table) => table != 'account_deletion_operations',
    );
    final privilegeTargets = RegExp(
      r'(?:revoke all privileges|revoke truncate, trigger, references, maintain|grant select, insert, update(?:, delete)?|revoke delete) on table public\.([a-z_]+)',
    ).allMatches(hardening!).map((match) => match.group(1)).toSet();
    expect(privilegeTargets, userTables.toSet());

    final noDeleteTables = {
      'nutrition_daily_goals',
      'hydration_daily_goals',
      'weight_goals',
    };
    for (final table in userTables) {
      expect(
        hardening,
        contains(
          'revoke all privileges on table public.$table from public, anon',
        ),
        reason: '$table remains unavailable to PUBLIC and anon',
      );
      expect(
        hardening,
        contains(
          'revoke truncate, trigger, references, maintain on table public.$table from authenticated',
        ),
        reason: '$table removes privileges beyond row-scoped CRUD',
      );
      final deleteClause = noDeleteTables.contains(table) ? '' : ', delete';
      expect(
        hardening,
        contains(
          'grant select, insert, update$deleteClause on table public.$table to authenticated',
        ),
        reason: '$table preserves its declared authenticated CRUD contract',
      );
    }

    for (final table in noDeleteTables) {
      expect(
        hardening,
        contains('revoke delete on table public.$table from authenticated'),
        reason: '$table must not retain a previous DELETE grant',
      );
    }

    expect(
      hardening,
      isNot(contains('alter default privileges')),
      reason: 'Future-table grants belong to each table migration.',
    );
    expect(
      hardening,
      isNot(contains('pg_default_acl')),
      reason: 'This migration only corrects existing application tables.',
    );
    final aclStatements = hardening
        .split(';')
        .map((statement) => statement.trim())
        .where((statement) => RegExp(r'^(grant|revoke)\b').hasMatch(statement));
    final allowedAclStatements = <RegExp>[
      RegExp(
        r'^revoke all privileges on table public\.[a-z_]+ from public, anon$',
      ),
      RegExp(
        r'^revoke truncate, trigger, references, maintain on table public\.[a-z_]+ from authenticated$',
      ),
      RegExp(
        r'^revoke delete on table public\.(nutrition_daily_goals|hydration_daily_goals|weight_goals) from authenticated$',
      ),
      RegExp(
        r'^grant select, insert, update(, delete)? on table public\.[a-z_]+ to authenticated$',
      ),
    ];
    expect(aclStatements, hasLength(63));
    for (final statement in aclStatements) {
      expect(
        allowedAclStatements.any((pattern) => pattern.hasMatch(statement)),
        isTrue,
        reason: 'Unexpected table ACL statement: $statement',
      );
    }
    expect(hardening, contains('current_setting(\'server_version_num\')'));
    expect(hardening, contains("rolname = 'authenticated'"));
    expect(hardening, contains('a.is_grantable'));
    expect(hardening, contains("pg_has_role('anon', a.grantee, 'member')"));
    expect(
      hardening,
      contains("pg_has_role('authenticated', a.grantee, 'member')"),
    );
    expect(hardening, contains("c.relkind in ('r', 'p')"));
    expect(hardening, contains('from pg_inherits i'));
    expect(
      hardening,
      contains(
        'target table acls grant an inherited group role to anon/authenticated',
      ),
    );

    final postconditionStart = hardening.indexOf(r'do $postcondition$');
    expect(postconditionStart, greaterThanOrEqualTo(0));
    final postconditions = hardening.substring(postconditionStart);
    for (final table in userTables) {
      expect(
        postconditions,
        contains("'$table'"),
        reason: '$table postcondition',
      );
    }
    expect(
      postconditions,
      contains(
        "has_table_privilege( 'authenticated', table_oid, privilege_name )",
      ),
    );
    expect(
      postconditions,
      contains("has_table_privilege('anon', table_oid, privilege_name)"),
    );
    expect(
      postconditions,
      contains('authenticated % privilege mismatch on public.%'),
    );
    expect(
      postconditions,
      contains('effective anon % privilege remains on public.%'),
    );
    expect(postconditions, contains('foreach privilege_name in array'));
    expect(
      postconditions,
      contains("array['select', 'insert', 'update', 'delete']"),
    );
    expect(
      postconditions,
      contains(
        "array[ 'select', 'insert', 'update', 'delete', 'truncate', 'references', 'trigger', 'maintain' ]",
      ),
    );
    expect(postconditions, contains("'maintain'"));
    expect(
      postconditions,
      contains(
        "expected_delete := table_name not in ( 'nutrition_daily_goals', 'hydration_daily_goals', 'weight_goals' )",
      ),
    );

    expect(hardening, isNot(contains('service_role')));
    expect(hardening, isNot(contains('public.account_deletion_operations')));
    for (final forbidden in [
      'alter table ',
      'create policy ',
      'drop policy ',
      'create trigger ',
      'create or replace function ',
      'insert into ',
      'delete from ',
      'update public.',
      'storage.objects',
    ]) {
      expect(hardening, isNot(contains(forbidden)), reason: forbidden);
    }
  });

  test(
    'migration 016 Staging preflight contains read-only catalog queries',
    () {
      final preflight = File(
        'supabase/verification/016_staging_privilege_preflight.sql',
      ).readAsStringSync();
      final statements = preflight
          .replaceAll(RegExp(r'--[^\r\n]*'), ' ')
          .replaceAll(RegExp(r"'(?:''|[^'])*'"), "''")
          .split(';')
          .map((statement) => statement.trim())
          .where((statement) => statement.isNotEmpty)
          .toList();

      expect(statements, hasLength(9));
      for (final statement in statements) {
        expect(
          RegExp(r'^(with|select)\b', caseSensitive: false).hasMatch(statement),
          isTrue,
          reason: 'Preflight statements must be read-only SELECT queries.',
        );
        final sqlWithoutStrings = statement.replaceAll(
          RegExp(r"'(?:''|[^'])*'"),
          "''",
        );
        expect(
          RegExp(
            r'\b(insert|update|delete|truncate|alter|drop|grant|revoke|call|do)\b',
            caseSensitive: false,
          ).hasMatch(sqlWithoutStrings),
          isFalse,
          reason: 'Preflight SQL cannot contain mutation statements.',
        );
      }
      for (final table in _tableColumns.keys) {
        expect(preflight, contains("'$table'"), reason: table);
      }
      expect(preflight, contains('has_table_privilege'));
      expect(preflight, contains('aclexplode'));
      expect(preflight, contains('pg_auth_members'));
      expect(preflight, contains('pg_default_acl'));
      expect(preflight, contains('from acl_entries'));
      expect(preflight, contains('candidate_expected_privilege'));
      expect(preflight, contains('account_deletion_operations'));
      expect(
        preflight,
        contains("when not coalesce(t.relrowsecurity, false) then 'FAIL'"),
        reason: 'The service-only relation must remain RLS-enabled.',
      );
      expect(
        preflight,
        contains("when r.role_name = 'service_role' then 'FAIL'"),
        reason:
            'Missing service-role privileges on the protected relation fail.',
      );
      expect(preflight, contains("'NOT VERIFIED'"));
      expect(preflight, contains("'WARNING'"));
    },
  );

  test('application RPC signatures, return structures, security, and grants are pinned', () {
    for (final signature in _rpcSignatures.entries) {
      final functionStart = migrationSql.indexOf(
        'create or replace function public.${signature.key}(',
      );
      expect(functionStart, greaterThanOrEqualTo(0), reason: signature.key);
      final open = migrationSql.indexOf('(', functionStart);
      final close = _matchingParen(migrationSql, open);
      final arguments = migrationSql
          .substring(open + 1, close)
          .replaceAll(' ', '');
      expect(
        arguments,
        signature.value.replaceAll(' ', ''),
        reason: signature.key,
      );
      final body = migrationSql.substring(close + 1, close + 500);
      expect(
        body,
        contains('returns '),
        reason: '${signature.key} return type',
      );
      expect(
        body,
        contains('set search_path ='),
        reason: '${signature.key} search path',
      );
      final grantStart = migrationSql.indexOf(
        'grant execute on function public.${signature.key}(',
      );
      expect(
        grantStart,
        greaterThanOrEqualTo(0),
        reason: '${signature.key} grant',
      );
      final grantEnd = migrationSql.indexOf(';', grantStart);
      expect(
        migrationSql.substring(grantStart, grantEnd),
        contains('to authenticated'),
        reason: '${signature.key} authenticated grant',
      );
    }
    expect(
      migrationSql,
      contains('security invoker set search_path = pg_catalog, public'),
    );
    expect(
      migrationSql,
      contains('security definer set search_path = pg_catalog, public'),
    );
    expect(
      migrationSql,
      contains('where id = p_template_id and owner_user_id = current_owner'),
    );
    expect(
      migrationSql,
      contains(
        'where ws.owner_user_id = current_owner and ws.status = \'completed\'',
      ),
    );
    expect(
      migrationSql,
      contains(
        'revoke all on function public.fittrack_update_workout_template',
      ),
    );
  });
}

String _normalizeSql(String sql) => sql
    .replaceAll(RegExp(r'--[^\r\n]*'), ' ')
    .toLowerCase()
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

String _policyDefinition(String sql, String name) {
  final match = RegExp('create policy ${RegExp.escape(name)}\\b.*?;')
      .firstMatch(sql);
  return match?.group(0) ?? '';
}

Map<String, String> _columnDefinitions(String sql, String table) {
  final tableStart = RegExp(
    'create table if not exists public\\.${RegExp.escape(table)}\\s*\\(',
  ).firstMatch(sql);
  if (tableStart == null) return const {};
  final open = sql.indexOf('(', tableStart.start);
  final close = _matchingParen(sql, open);
  final parts = _splitTopLevel(sql.substring(open + 1, close));
  final output = <String, String>{};
  final columnPattern = RegExp(
    r'^([a-z_][a-z0-9_]*)\s+(uuid|text\[\]|text|date|numeric(?:\(\s*\d+\s*,\s*\d+\s*\))?|double precision|timestamptz|integer|bigint|boolean|jsonb)(?=\s|,|$)',
  );
  for (final part in parts) {
    final match = columnPattern.firstMatch(part.trim());
    if (match != null) output[match.group(1)!] = part.trim();
  }
  final alterPattern = RegExp(
    'alter table public\\.${RegExp.escape(table)} ([^;]+);',
  );
  for (final match in alterPattern.allMatches(sql)) {
    for (final part in _splitTopLevel(match.group(1)!)) {
      final alterColumn = RegExp(
        r'^add column if not exists ([a-z_][a-z0-9_]*)\s+(.+)$',
      ).firstMatch(part.trim());
      if (alterColumn != null) {
        output[alterColumn.group(1)!] =
            '${alterColumn.group(1)} ${alterColumn.group(2)}';
      }
    }
  }
  return output;
}

String _declaredType(String definition) {
  final match = RegExp(
    r'^\w+\s+(uuid|text\[\]|text|date|numeric(?:\(\s*\d+\s*,\s*\d+\s*\))?|double precision|timestamptz|integer|bigint|boolean|jsonb)',
  ).firstMatch(definition);
  if (match == null) return '';
  return match.group(1)!.replaceAll(RegExp(r'\s+'), '');
}

int _matchingParen(String source, int open) {
  var depth = 0;
  var inString = false;
  for (var index = open; index < source.length; index++) {
    final char = source[index];
    if (char == "'") {
      if (inString && index + 1 < source.length && source[index + 1] == "'") {
        index++;
      } else {
        inString = !inString;
      }
      continue;
    }
    if (inString) continue;
    if (char == '(') depth++;
    if (char == ')' && --depth == 0) return index;
    if (char == ')' && depth < 0) {
      throw StateError('Unexpected SQL closing parenthesis');
    }
  }
  throw StateError('Unclosed SQL definition');
}

List<String> _splitTopLevel(String value) {
  final output = <String>[];
  var depth = 0;
  var inString = false;
  var start = 0;
  for (var index = 0; index < value.length; index++) {
    final char = value[index];
    if (char == "'") {
      if (inString && index + 1 < value.length && value[index + 1] == "'") {
        index++;
      } else {
        inString = !inString;
      }
      continue;
    }
    if (inString) continue;
    if (char == '(') depth++;
    if (char == ')') depth--;
    if (char == ',' && depth == 0) {
      output.add(value.substring(start, index));
      start = index + 1;
    }
  }
  output.add(value.substring(start));
  return output;
}
