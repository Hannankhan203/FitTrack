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
    'default_load_type': 'text',
    'default_load_basis': 'text',
    'default_rest_seconds': 'integer',
    'safety_tips': 'text[]',
    'common_mistakes': 'text[]',
    'primary_muscle_groups': 'text[]',
    'secondary_muscle_groups': 'text[]',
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
    'target_load_type': 'text',
    'target_load_value': 'numeric(9, 3)',
    'target_load_unit': 'text',
    'target_load_basis': 'text',
    'target_rest_seconds': 'integer',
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
    'duration_source': 'text',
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
    'target_load_type': 'text',
    'target_load_value': 'numeric(9, 3)',
    'target_load_unit': 'text',
    'target_load_basis': 'text',
    'target_rest_seconds': 'integer',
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
    'load_type': 'text',
    'load_value': 'numeric(9, 3)',
    'load_unit': 'text',
    'load_basis': 'text',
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
  'daily_step_goal_history': {
    'id': 'uuid',
    'owner_user_id': 'uuid',
    'effective_date': 'date',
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
    'starting_weight_kg': 'numeric(6, 2)',
    'starting_weight_source': 'text',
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
    'safety_tips',
    'common_mistakes',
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
    'duration_source',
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
    'load_type',
    'load_value',
    'load_unit',
    'load_basis',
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
  'daily_step_goal_history': {
    'id',
    'owner_user_id',
    'effective_date',
    'daily_target',
    'created_at',
    'updated_at',
  },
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
  'custom_exercises': {
    'default_load_type',
    'default_load_basis',
    'default_rest_seconds',
    'primary_muscle_groups',
    'secondary_muscle_groups',
  },
  'workout_templates': {'description'},
  'workout_template_exercises': {
    'exercise_owner_id',
    'target_repetitions',
    'target_weight_kg',
    'target_load_type',
    'target_load_value',
    'target_load_unit',
    'target_load_basis',
    'target_rest_seconds',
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
    'target_load_type',
    'target_load_value',
    'target_load_unit',
    'target_load_basis',
    'target_rest_seconds',
    'notes',
  },
  'workout_sets': {'weight_kg', 'notes'},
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
  'weight_goals': {'starting_weight_kg', 'starting_weight_source'},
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
  'fittrack_add_workout_session_exercise_v2': 'p_session_id uuid,p_exercise_id text,p_exercise_source text,p_exercise_owner_id uuid,p_planned_sets integer,p_target_repetitions integer,p_target_weight_kg numeric,p_target_load_type text,p_target_load_value numeric,p_target_load_unit text,p_target_load_basis text,p_notes text',
  'fittrack_add_workout_session_exercise_v3': 'p_session_id uuid,p_exercise_id text,p_exercise_source text,p_exercise_owner_id uuid,p_planned_sets integer,p_target_repetitions integer,p_target_weight_kg numeric,p_target_load_type text,p_target_load_value numeric,p_target_load_unit text,p_target_load_basis text,p_notes text,p_target_rest_seconds integer default null',
  'fittrack_reorder_workout_session_exercises':
      'p_session_id uuid,p_exercise_ids uuid[]',
  'fittrack_remove_workout_session_exercise':
      'p_session_id uuid,p_exercise_id uuid',
  'fittrack_finish_workout_session': 'p_session_id uuid,p_status text',
  'fittrack_finish_workout_session_v2': 'p_session_id uuid,p_status text,p_recorded_duration_seconds bigint,p_duration_source text',
  'fittrack_previous_workout_performance': 'p_session_id uuid',
  'fittrack_workout_analytics': 'p_from timestamptz default null,p_through timestamptz default null,p_after timestamptz default null,p_after_id uuid default null,p_limit integer default 50',
  'fittrack_save_workout_set': 'p_set_id uuid,p_session_exercise_id uuid,p_repetitions integer,p_weight_kg numeric,p_is_completed boolean,p_notes text',
  'fittrack_save_workout_set_v2': 'p_set_id uuid,p_session_exercise_id uuid,p_repetitions integer,p_weight_kg numeric,p_load_type text,p_load_value numeric,p_load_unit text,p_load_basis text,p_is_completed boolean,p_notes text',
  'fittrack_delete_workout_set': 'p_set_id uuid',
  'fittrack_log_manual_strength_exercise': 'p_exercise_id text,p_exercise_source text,p_exercise_owner_id uuid,p_exercise_name text,p_recorded_duration_seconds bigint,p_sets jsonb',
  'fittrack_log_manual_strength_exercise_v2': 'p_exercise_id text,p_exercise_source text,p_exercise_owner_id uuid,p_exercise_name text,p_recorded_duration_seconds bigint,p_duration_source text,p_sets jsonb',
  'fittrack_log_manual_strength_template':
      'p_template_id uuid,p_exercises jsonb,p_recorded_duration_seconds bigint',
  'fittrack_log_manual_strength_template_v2': 'p_template_id uuid,p_exercises jsonb,p_recorded_duration_seconds bigint,p_duration_source text',
  'fittrack_delete_manual_strength_exercise': 'p_session_id uuid',
  'fittrack_cardio_analytics':
      'p_from timestamptz default null,p_through timestamptz default null',
  'fittrack_normalize_mass_kg':
      'p_load_value numeric,p_load_unit text,p_load_basis text',
};

const _orderedMigrationFiles = <String>[
  '202612080001_profile_foundation.sql',
  '202612080002_exercise_library.sql',
  '202612080003_custom_exercise_unique_names.sql',
  '202612080004_workout_foundation.sql',
  '202612080005_cardio_activities.sql',
  '202612080006_cardio_progress_analytics.sql',
  '202612080007_daily_steps.sql',
  '202612090008_food_catalog.sql',
  '202612090009_meal_logging.sql',
  '202612090010_nutrition_daily_goals.sql',
  '202612090011_hydration_tracking.sql',
  '202612090012_weight_management.sql',
  '202612090013_progress_photos.sql',
  '202612100014_account_deletion_operations.sql',
  '202612110015_account_table_public_grant_hardening.sql',
  '202612140016_authenticated_table_privilege_hardening.sql',
  '202612150017_manual_workout_logging.sql',
  '202612150018_workout_template_batch_manual_logging.sql',
  '202612190019_cardio_exercise_references.sql',
  '202612190020_cardio_builtin_exercise_validation.sql',
  '202612190021_cardio_optional_exercise_fields.sql',
  '202612200022_workout_load_and_duration_provenance.sql',
  '202612200023_workout_canonical_mass_normalization.sql',
  '202612230024_release_backend_hardening.sql',
  '202612240025_fix_workout_set_compaction_cascade.sql',
  '202612240026_fix_workout_set_compaction_definer.sql',
  '202612240027_weight_goal_baseline_snapshot.sql',
  '202612250028_tracking_schedules.sql',
  '202612260029_workout_template_delete_set_null.sql',
  '202612300030_daily_step_goal_history.sql',
  '202612300031_restrict_tracking_schedule_inserts_to_training.sql',
  '202701010032_custom_exercise_parity.sql',
  '202701010033_workout_rest_overrides.sql',
  '202701020034_personal_data_restore.sql',
];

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
    expect(migrationFiles, hasLength(34));
    final orderedNames = migrationByName.keys.toList();
    expect(orderedNames, _orderedMigrationFiles);
    expect(
      orderedNames.indexOf('202701020034_personal_data_restore.sql'),
      orderedNames.indexOf('202701010033_workout_rest_overrides.sql') + 1,
    );
    expect(_tableColumns, hasLength(22));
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

  test('daily step date and cardio duration bounds match application contracts', () {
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
      reason: 'The existing UTC tomorrow tolerance is enforced at write time.',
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
      contains(
        'exercise_owner_id is not null and exercise_owner_id = owner_user_id',
      ),
    );
    expect(
      cardioRefs,
      isNot(contains('references public.custom_exercises')),
      reason: 'Deleting a custom exercise must not cascade or block historical cardio rows.',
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
    expect(builtInCardioValidation, isNot(contains('grant insert')));
    expect(builtInCardioValidation, isNot(contains('grant update')));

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
      contains(
        "category_id = 'cardio' and cardinality(instructions) between 0 and 20",
      ),
    );
    expect(
      cardioOptionalFields,
      contains('or cardinality(instructions) between 2 and 20'),
    );
    expect(
      cardioOptionalFields,
      contains(
        "category_id = 'cardio' and cardinality(primary_muscles) between 0 and 10",
      ),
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
      contains(
        'public.fittrack_is_trimmed_nonempty_text_array(primary_muscles)',
      ),
    );
    expect(cardioOptionalFields, isNot(contains('grant insert')));
    expect(cardioOptionalFields, isNot(contains('grant update')));
  });

  test('workout load measurement and duration provenance migration maintains constraints, backfill, and RPC compatibility', () {
    final loadMigration =
        migrationByName['202612200022_workout_load_and_duration_provenance.sql']!;

    // Additive schema only, no deprecated terminology or privilege widening.
    expect(loadMigration, isNot(contains("'per_side'")));
    expect(loadMigration, isNot(contains('drop column')));
    expect(loadMigration, isNot(contains('grant insert')));
    expect(loadMigration, isNot(contains('grant update')));
    expect(loadMigration, isNot(contains('grant delete')));
    expect(loadMigration, isNot(contains('grant all on table')));

    // custom_exercises optional defaults + consistency (no legacy backfill).
    expect(
      loadMigration,
      contains('add column if not exists default_load_type text'),
    );
    expect(
      loadMigration,
      contains('add column if not exists default_load_basis text'),
    );
    expect(
      loadMigration,
      contains('add constraint custom_exercises_default_load_type_check'),
    );
    expect(
      loadMigration,
      contains('add constraint custom_exercises_default_load_basis_check'),
    );
    expect(
      loadMigration,
      contains(
        'add constraint custom_exercises_default_load_consistency_check',
      ),
    );
    expect(loadMigration, isNot(contains('update public.custom_exercises')));

    // Target load columns, constraints, and deterministic legacy backfill.
    for (final table in [
      'workout_template_exercises',
      'workout_session_exercises',
    ]) {
      expect(
        loadMigration,
        contains(
          'alter table public.$table add column if not exists target_load_type text',
        ),
      );
      expect(
        loadMigration,
        contains('add constraint ${table}_target_load_type_check'),
      );
      expect(
        loadMigration,
        contains('add constraint ${table}_target_load_unit_check'),
      );
      expect(
        loadMigration,
        contains('add constraint ${table}_target_load_basis_check'),
      );
      expect(
        loadMigration,
        contains('add constraint ${table}_target_load_consistency_check'),
      );
      expect(
        loadMigration,
        contains(
          "update public.$table set target_load_type = 'mass', target_load_value = target_weight_kg, target_load_unit = 'kg', target_load_basis = 'legacy_unspecified' where target_weight_kg is not null and target_load_type is null",
        ),
      );
    }

    // workout_sets nullable weight_kg, non-null load metadata, constraints, index, backfill.
    expect(
      loadMigration,
      contains(
        'alter table public.workout_sets alter column weight_kg drop not null',
      ),
    );
    expect(
      loadMigration,
      contains(
        "update public.workout_sets set load_type = 'mass', load_value = weight_kg, load_unit = 'kg', load_basis = 'legacy_unspecified' where load_type is null",
      ),
    );
    for (final col in ['load_type', 'load_value', 'load_unit', 'load_basis']) {
      expect(loadMigration, contains('alter column $col set not null'));
    }
    expect(
      loadMigration,
      contains(
        "load_type in ('mass', 'plate_count', 'resistance_level', 'bodyweight')",
      ),
    );
    expect(
      loadMigration,
      contains("load_unit in ('kg', 'lb', 'plate', 'level', 'none')"),
    );
    expect(
      loadMigration,
      contains(
        "load_basis in ('total', 'per_hand', 'not_applicable', 'legacy_unspecified')",
      ),
    );
    expect(
      loadMigration,
      contains('add constraint workout_sets_load_consistency_check'),
    );
    expect(
      loadMigration,
      contains('index if not exists workout_sets_owner_load_type_idx'),
    );

    // workout_sessions duration_source, legacy backfill with trigger guard, constraints, index.
    expect(
      loadMigration,
      contains(
        "add column if not exists duration_source text not null default 'none'",
      ),
    );
    expect(
      loadMigration,
      contains(
        'alter table public.workout_sessions disable trigger workout_sessions_protect_lifecycle',
      ),
    );
    expect(
      loadMigration,
      contains(
        "update public.workout_sessions set duration_source = 'legacy_unspecified' where recorded_duration_seconds is not null and duration_source = 'none'",
      ),
    );
    expect(
      loadMigration,
      contains(
        'alter table public.workout_sessions enable trigger workout_sessions_protect_lifecycle',
      ),
    );
    expect(
      loadMigration,
      contains('add constraint workout_sessions_duration_source_check'),
    );
    expect(
      loadMigration,
      contains('add constraint workout_sessions_duration_provenance_check'),
    );
    expect(
      loadMigration,
      contains(
        'index if not exists workout_sessions_owner_duration_source_idx',
      ),
    );

    // Lifecycle trigger & template snapshot preservation.
    expect(
      loadMigration,
      contains('new.duration_source is distinct from old.duration_source'),
    );
    expect(
      loadMigration,
      contains("if new.duration_source = 'legacy_unspecified'"),
    );
    expect(
      loadMigration,
      contains(
        'e.target_load_type, e.target_load_value, e.target_load_unit, e.target_load_basis',
      ),
    );

    // Manual logging cardio exclusion & revoke/grant hardening on all new/updated RPCs.
    expect(loadMigration, contains("and c.exercise_type <> 'cardio'"));
    for (final fn in [
      'fittrack_replace_workout_template_exercises',
      'fittrack_start_workout_session',
      'fittrack_add_workout_session_exercise',
      'fittrack_add_workout_session_exercise_v2',
      'fittrack_save_workout_set',
      'fittrack_save_workout_set_v2',
      'fittrack_finish_workout_session_v2',
      'fittrack_log_manual_strength_exercise',
      'fittrack_log_manual_strength_exercise_v2',
      'fittrack_log_manual_strength_template',
      'fittrack_log_manual_strength_template_v2',
    ]) {
      expect(
        loadMigration,
        contains('revoke all on function public.$fn('),
        reason: '$fn must revoke public/anon execute',
      );
      expect(
        loadMigration,
        contains('grant execute on function public.$fn('),
        reason: '$fn must grant execute to authenticated',
      );
    }
  });

  test('canonical mass normalization migration enforces 1 lb = 0.45359237 kg, three-decimal rounding, and caller weight validation', () {
    final normMigration =
        migrationByName['202612200023_workout_canonical_mass_normalization.sql']!;

    // No deprecated terminology, destructive column drops, or table grant widening.
    expect(normMigration, isNot(contains("'per_side'")));
    expect(normMigration, isNot(contains('drop column')));
    expect(normMigration, isNot(contains('grant insert')));
    expect(normMigration, isNot(contains('grant update')));
    expect(normMigration, isNot(contains('grant delete')));
    expect(normMigration, isNot(contains('grant all on table')));

    // Canonical normalization helper: 1 lb = 0.45359237 kg, 3-decimal numeric rounding.
    expect(
      normMigration,
      contains('create or replace function public.fittrack_normalize_mass_kg('),
    );
    expect(
      normMigration,
      contains('immutable strict set search_path = pg_catalog'),
    );
    expect(
      normMigration,
      contains(
        "when p_load_unit = 'kg' and p_load_basis = 'total' then round(round(p_load_value, 3), 3)",
      ),
    );
    expect(
      normMigration,
      contains(
        "when p_load_unit = 'kg' and p_load_basis = 'per_hand' then round(round(p_load_value, 3) * 2::numeric, 3)",
      ),
    );
    expect(
      normMigration,
      contains(
        "when p_load_unit = 'lb' and p_load_basis = 'total' then round(round(p_load_value, 3) * 0.45359237::numeric, 3)",
      ),
    );
    expect(
      normMigration,
      contains(
        "when p_load_unit = 'lb' and p_load_basis = 'per_hand' then round(round(p_load_value, 3) * 2::numeric * 0.45359237::numeric, 3)",
      ),
    );

    // Table CHECK constraints enforce kg/lb + total/per_hand, 3-decimal rounding,
    // non-mass null weight_kg, and legacy_unspecified kg preservation.
    expect(
      normMigration,
      contains('drop constraint if exists workout_sets_load_consistency_check'),
    );
    expect(
      normMigration,
      contains('add constraint workout_sets_load_consistency_check check'),
    );
    expect(
      normMigration,
      contains(
        "load_unit = 'kg' and load_basis = 'legacy_unspecified' and weight_kg = load_value",
      ),
    );
    expect(
      normMigration,
      contains(
        "load_unit = 'kg' and load_basis = 'total' and weight_kg = round(load_value, 3)",
      ),
    );
    expect(
      normMigration,
      contains(
        "load_unit = 'kg' and load_basis = 'per_hand' and weight_kg = round(load_value * 2::numeric, 3)",
      ),
    );
    expect(
      normMigration,
      contains(
        "load_unit = 'lb' and load_basis = 'total' and weight_kg = round(load_value * 0.45359237::numeric, 3)",
      ),
    );
    expect(
      normMigration,
      contains(
        "load_unit = 'lb' and load_basis = 'per_hand' and weight_kg = round(load_value * 2::numeric * 0.45359237::numeric, 3)",
      ),
    );
    expect(
      normMigration,
      contains(
        "load_type = 'plate_count' and load_unit = 'plate' and load_basis = 'not_applicable' and weight_kg is null",
      ),
    );
    expect(
      normMigration,
      contains(
        "load_type = 'resistance_level' and load_unit = 'level' and load_basis = 'not_applicable' and weight_kg is null",
      ),
    );
    expect(
      normMigration,
      contains(
        "load_type = 'bodyweight' and load_unit = 'none' and load_basis = 'not_applicable' and load_value = 0 and weight_kg is null",
      ),
    );

    for (final table in [
      'workout_template_exercises',
      'workout_session_exercises',
    ]) {
      expect(
        normMigration,
        contains(
          'drop constraint if exists ${table}_target_load_consistency_check',
        ),
      );
      expect(
        normMigration,
        contains('add constraint ${table}_target_load_consistency_check check'),
      );
      expect(
        normMigration,
        contains(
          "target_load_unit = 'kg' and target_load_basis = 'legacy_unspecified' and target_weight_kg = target_load_value",
        ),
      );
      expect(
        normMigration,
        contains(
          "target_load_unit = 'kg' and target_load_basis = 'total' and target_weight_kg = round(target_load_value, 3)",
        ),
      );
      expect(
        normMigration,
        contains(
          "target_load_unit = 'kg' and target_load_basis = 'per_hand' and target_weight_kg = round(target_load_value * 2::numeric, 3)",
        ),
      );
      expect(
        normMigration,
        contains(
          "target_load_unit = 'lb' and target_load_basis = 'total' and target_weight_kg = round(target_load_value * 0.45359237::numeric, 3)",
        ),
      );
      expect(
        normMigration,
        contains(
          "target_load_unit = 'lb' and target_load_basis = 'per_hand' and target_weight_kg = round(target_load_value * 2::numeric * 0.45359237::numeric, 3)",
        ),
      );
      // Backfill repair excludes legacy_unspecified rows.
      expect(
        normMigration,
        contains(
          "where target_load_type = 'mass' and target_load_basis in ('total', 'per_hand')",
        ),
      );
    }
    expect(
      normMigration,
      contains(
        "where load_type = 'mass' and load_basis in ('total', 'per_hand')",
      ),
    );

    // All v2 and target-load RPCs reject mismatched weight_kg / legacy_unspecified
    // and store canonical normalized kg values.
    expect(
      normMigration,
      contains(
        'p_weight_kg is null or p_weight_kg is distinct from expected_weight_kg',
      ),
    );
    expect(
      normMigration,
      contains(
        'p_target_weight_kg is null or p_target_weight_kg is distinct from expected_target_weight_kg',
      ),
    );
    expect(
      normMigration,
      contains(
        'e.target_weight_kg = public.fittrack_normalize_mass_kg( e.target_load_value, e.target_load_unit, e.target_load_basis )',
      ),
    );
    expect(
      normMigration,
      contains(
        's.weight_kg = public.fittrack_normalize_mass_kg( s.load_value, s.load_unit, s.load_basis )',
      ),
    );
    expect(
      normMigration,
      contains("p_load_basis not in ('total', 'per_hand')"),
    );
    expect(
      normMigration,
      contains("p_target_load_basis not in ('total', 'per_hand')"),
    );
    expect(
      normMigration,
      contains("e.target_load_basis in ('total', 'per_hand')"),
    );
    expect(normMigration, contains("s.load_basis in ('total', 'per_hand')"));
    expect(normMigration, contains("and c.exercise_type <> 'cardio'"));

    // Legacy RPCs remain untouched by 023 and retain their signatures from 022.
    expect(
      normMigration,
      isNot(
        contains(
          'create or replace function public.fittrack_save_workout_set(',
        ),
      ),
    );
    expect(
      normMigration,
      isNot(
        contains(
          'create or replace function public.fittrack_add_workout_session_exercise(',
        ),
      ),
    );
    expect(
      normMigration,
      isNot(
        contains(
          'create or replace function public.fittrack_log_manual_strength_exercise(',
        ),
      ),
    );
    expect(
      normMigration,
      isNot(
        contains(
          'create or replace function public.fittrack_log_manual_strength_template(',
        ),
      ),
    );

    // Revoke/grant hardening on helper and every updated RPC in 023.
    for (final fn in [
      'fittrack_normalize_mass_kg',
      'fittrack_replace_workout_template_exercises',
      'fittrack_start_workout_session',
      'fittrack_add_workout_session_exercise_v2',
      'fittrack_save_workout_set_v2',
      'fittrack_log_manual_strength_exercise_v2',
      'fittrack_log_manual_strength_template_v2',
    ]) {
      expect(
        normMigration,
        contains('revoke all on function public.$fn('),
        reason: '$fn must revoke public/anon execute',
      );
      expect(
        normMigration,
        contains('grant execute on function public.$fn('),
        reason: '$fn must grant execute to authenticated',
      );
    }
  });

  test('release backend hardening migration restores goal privileges, manual freeze guards, and non-cardio RPC validation', () {
    final hardening024 =
        migrationByName['202612230024_release_backend_hardening.sql']!;

    // FT11-SQL-01: goal table privileges stay SELECT/INSERT/UPDATE without DELETE.
    for (final goalTable in [
      'nutrition_daily_goals',
      'hydration_daily_goals',
      'weight_goals',
    ]) {
      expect(
        hardening024,
        contains(
          'revoke delete on table public.$goalTable from authenticated;',
        ),
        reason: '$goalTable must revoke DELETE from authenticated',
      );
      expect(
        hardening024,
        contains(
          'grant select, insert, update on table public.$goalTable to authenticated;',
        ),
        reason:
            '$goalTable must preserve SELECT/INSERT/UPDATE for authenticated',
      );
    }
    expect(hardening024, contains(r'do $goal_privilege_postcondition$'));
    expect(
      hardening024,
      contains("expected_privilege := privilege_name <> 'delete';"),
    );

    // FT09-SQL-02: built-in cardio exclusion helper stays synced and hardened.
    expect(
      hardening024,
      contains(
        'create or replace function public.fittrack_is_builtin_cardio_exercise( p_exercise_id text )',
      ),
    );
    expect(
      hardening024,
      contains('immutable strict set search_path = pg_catalog'),
    );
    for (final cardioId in [
      'treadmill_brisk_walk',
      'stationary_bike',
      'rowing_machine',
      'jump_rope',
    ]) {
      expect(hardening024, contains("'$cardioId'"), reason: cardioId);
    }
    expect(
      hardening024,
      contains(
        'revoke all on function public.fittrack_is_builtin_cardio_exercise(text) from public, anon;',
      ),
    );
    expect(
      hardening024,
      contains(
        'grant execute on function public.fittrack_is_builtin_cardio_exercise(text) to authenticated;',
      ),
    );

    // FT09-SQL-01 & FT09-SQL-02: deletion-freeze guards & cardio exclusions in RPCs.
    expect(
      hardening024,
      contains('if public.fittrack_account_deletion_in_progress() then'),
    );
    expect(hardening024, contains("c.exercise_type <> 'cardio'"));
    expect(
      hardening024,
      contains('public.fittrack_is_builtin_cardio_exercise('),
    );
    for (final revokedV1 in [
      'fittrack_log_manual_strength_exercise',
      'fittrack_log_manual_strength_template',
    ]) {
      expect(
        hardening024,
        contains('create or replace function public.$revokedV1('),
      );
      expect(
        hardening024,
        contains('revoke all on function public.$revokedV1('),
      );
      expect(hardening024, contains('from public, anon, authenticated;'));
    }
    for (final activeRpc in [
      'fittrack_delete_manual_strength_exercise',
      'fittrack_log_manual_strength_exercise_v2',
      'fittrack_log_manual_strength_template_v2',
      'fittrack_replace_workout_template_exercises',
      'fittrack_update_workout_template',
      'fittrack_start_workout_session',
      'fittrack_add_workout_session_exercise',
      'fittrack_add_workout_session_exercise_v2',
    ]) {
      expect(
        hardening024,
        contains('create or replace function public.$activeRpc('),
        reason: '$activeRpc must be hardened in migration 024',
      );
      expect(
        hardening024,
        contains('revoke all on function public.$activeRpc('),
        reason: '$activeRpc must revoke public/anon execute',
      );
      expect(
        hardening024,
        contains('grant execute on function public.$activeRpc('),
        reason: '$activeRpc must grant execute to authenticated',
      );
    }
  });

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
      'daily_step_goal_history_owner_access',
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
      if (table != 'daily_step_goal_history') {
        expect(
          migrationByName['202612110015_account_table_public_grant_hardening.sql'],
          contains('revoke all on table public.$table from public, anon'),
          reason: '$table is unavailable to PUBLIC and anon by table grant',
        );
      }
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
      (table) =>
          table != 'account_deletion_operations' &&
          table != 'daily_step_goal_history',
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
      for (final table in _tableColumns.keys.where(
        (table) => table != 'daily_step_goal_history',
      )) {
        expect(preflight, contains("'$table'"), reason: table);
      }
      final normalizedPreflight = _normalizeSql(preflight);
      expect(preflight, contains('has_table_privilege'));
      expect(preflight, contains('aclexplode'));
      expect(preflight, contains('pg_auth_members'));
      expect(preflight, contains('pg_default_acl'));

      final aclEntriesMatch = RegExp(
        r'\bacl_entries as \((.*?)\), raw_entries as \(',
      ).firstMatch(normalizedPreflight);
      expect(
        aclEntriesMatch,
        isNotNull,
        reason: 'Default ACL preflight must define the acl_entries CTE.',
      );
      final aclEntriesBody = aclEntriesMatch!.group(1)!;
      expect(aclEntriesBody, contains('from pg_default_acl d'));
      expect(
        aclEntriesBody,
        contains('cross join lateral aclexplode(d.defaclacl) a'),
      );
      expect(aclEntriesBody, contains("where d.defaclobjtype = 'r'"));
      expect(aclEntriesBody, contains("when a.grantee = 0 then 'public'"));
      expect(aclEntriesBody, contains('a.is_grantable as grantable'));
      expect(
        aclEntriesBody,
        contains(
          "pg_has_role( (select oid from pg_roles where rolname = 'anon'), a.grantee, 'member' )",
        ),
        reason: 'Default ACL inspection must check inherited anon membership.',
      );
      expect(
        aclEntriesBody,
        contains(
          "pg_has_role( (select oid from pg_roles where rolname = 'authenticated'), a.grantee, 'member' )",
        ),
        reason: 'Default ACL inspection must check inherited authenticated membership.',
      );
      expect(aclEntriesBody, contains('as inherited_by_checked_role'));

      final rawEntriesMatch = RegExp(
        r'\braw_entries as \((.*?)\), empty_expected_scopes as \(',
      ).firstMatch(normalizedPreflight);
      expect(
        rawEntriesMatch,
        isNotNull,
        reason: 'Default ACL preflight must define the raw_entries CTE.',
      );
      final rawEntriesBody = rawEntriesMatch!.group(1)!;
      expect(rawEntriesBody, contains('from acl_entries'));
      expect(rawEntriesBody, contains('grantable,'));
      expect(
        rawEntriesBody,
        contains(
          "when grantee_oid = 0 or grantee in ('anon', 'authenticated', 'service_role') or inherited_by_checked_role then 'warning'",
        ),
        reason: 'raw_entries must flag PUBLIC, anon, authenticated, service_role, and inherited grants.',
      );

      final emptyScopeStart = normalizedPreflight.indexOf(
        'empty_expected_scopes as (',
      );
      final finalSelectStart = normalizedPreflight.indexOf(
        'select creator_role, scope, grantee, privilege, grantable, status from raw_entries',
        emptyScopeStart,
      );
      final finalOrderBy = normalizedPreflight.indexOf(
        'order by creator_role',
        emptyScopeStart,
      );
      expect(emptyScopeStart, greaterThanOrEqualTo(0));
      expect(finalSelectStart, greaterThan(emptyScopeStart));
      expect(finalOrderBy, greaterThan(finalSelectStart));
      expect(
        normalizedPreflight.substring(emptyScopeStart, finalOrderBy),
        isNot(contains(';')),
        reason: 'Default ACL final SELECT must belong to the same statement.',
      );
      final finalSelect = normalizedPreflight.substring(
        finalSelectStart,
        finalOrderBy,
      );
      expect(finalSelect, contains('from raw_entries'));
      expect(finalSelect, contains('from empty_expected_scopes'));
      expect(finalSelect, contains('from target_owners'));

      // Direct table ACL checks (statement 5) must also cover grantable grants.
      expect(normalizedPreflight, contains("when a.grantee = 0 then 'fail'"));
      expect(normalizedPreflight, contains("when a.is_grantable then 'fail'"));
      expect(preflight, contains('candidate_expected_privilege'));
      expect(preflight, contains('account_deletion_operations'));
      expect(
        normalizedPreflight,
        contains("when not coalesce(t.relrowsecurity, false) then 'fail'"),
        reason: 'The service-only relation must remain RLS-enabled.',
      );
      expect(
        normalizedPreflight,
        contains("when r.role_name = 'service_role' then 'fail'"),
        reason:
            'Missing service-role privileges on the protected relation fail.',
      );
      expect(preflight, contains("'NOT VERIFIED'"));
      expect(preflight, contains("'WARNING'"));
    },
  );

  test('application RPC signatures, return structures, security, and grants are pinned', () {
    for (final signature in _rpcSignatures.entries) {
      final functionStart = migrationSql.lastIndexOf(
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
      final grantStart = migrationSql.lastIndexOf(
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

  test('every application RPC revokes public/anon execute and security definer functions pin search_path', () {
    for (final fn in [
      ..._rpcSignatures.keys,
      'fittrack_account_deletion_in_progress',
      'fittrack_is_builtin_cardio_exercise',
    ]) {
      final revokeStart = migrationSql.lastIndexOf(
        'revoke all on function public.$fn(',
      );
      expect(revokeStart, greaterThanOrEqualTo(0), reason: '$fn revoke');
      final revokeEnd = migrationSql.indexOf(';', revokeStart);
      expect(
        migrationSql.substring(revokeStart, revokeEnd),
        contains('from public, anon'),
        reason: '$fn must revoke public and anon execute',
      );
    }

    final definerCount = RegExp(r'\bsecurity definer\b')
        .allMatches(migrationSql)
        .length;
    final pinnedDefinerCount = RegExp(r'\bsecurity definer set search_path = ')
        .allMatches(migrationSql)
        .length;
    expect(definerCount, greaterThan(0));
    expect(pinnedDefinerCount, definerCount);
  });

  test('migration 025 guards workout set compaction against nested cascade triggers', () {
    final migration025 =
        migrationByName['202612240025_fix_workout_set_compaction_cascade.sql']!;
    final migration004 =
        migrationByName['202612080004_workout_foundation.sql']!;
    final migration024 =
        migrationByName['202612230024_release_backend_hardening.sql']!;

    // Migration 025 redefines only the trigger function as SECURITY INVOKER.
    expect(
      migration025,
      contains(
        'create or replace function public.fittrack_compact_workout_set_numbers() '
        'returns trigger language plpgsql set search_path = pg_catalog, public as \$\$',
      ),
    );
    expect(migration025, isNot(contains('security definer')));
    expect(migration025, isNot(contains('grant ')));
    expect(migration025, isNot(contains('revoke ')));
    expect(migration025, isNot(contains('drop trigger')));
    expect(migration025, isNot(contains('create trigger')));
    expect(migration025, isNot(contains('alter table')));
    expect(migration025, isNot(contains('create policy')));

    // The cascade depth guard runs strictly before any SELECT or UPDATE.
    const guard = 'if pg_trigger_depth() > 1 then return old; end if;';
    final guardIndex = migration025.indexOf(guard);
    final selectIndex = migration025.indexOf(
      'select 1 from public.workout_session_exercises',
    );
    final firstUpdateIndex = migration025.indexOf('update public.workout_sets');
    expect(guardIndex, greaterThanOrEqualTo(0));
    expect(selectIndex, greaterThan(guardIndex));
    expect(firstUpdateIndex, greaterThan(selectIndex));

    // Preserve the unfinished-session condition and two-stage compaction math.
    expect(
      migration025,
      contains(
        "if exists (select 1 from public.workout_session_exercises e "
        "join public.workout_sessions s on s.id = e.session_id and s.owner_user_id = e.owner_user_id "
        "where e.id = old.session_exercise_id and e.owner_user_id = old.owner_user_id "
        "and s.status = 'unfinished') then",
      ),
    );
    expect(
      migration025,
      contains(
        'update public.workout_sets set set_number = set_number + 1000000 '
        'where session_exercise_id = old.session_exercise_id and owner_user_id = old.owner_user_id '
        'and set_number > old.set_number;',
      ),
    );
    expect(
      migration025,
      contains(
        'update public.workout_sets set set_number = set_number - 1000001 '
        'where session_exercise_id = old.session_exercise_id and owner_user_id = old.owner_user_id '
        'and set_number > 1000000 + old.set_number;',
      ),
    );
    expect(migration025, contains('end if; return old; end; \$\$;'));

    // Original migration 004 stays unmodified and retains the trigger binding.
    expect(
      migration004,
      contains(
        'create trigger workout_sets_compact_after_delete after delete on public.workout_sets '
        'for each row execute function public.fittrack_compact_workout_set_numbers();',
      ),
    );
    expect(migration004, isNot(contains('pg_trigger_depth')));

    // Normal/cascade RPC source contracts remain intact.
    expect(
      migration004,
      contains(
        'delete from public.workout_sets where id = p_set_id and owner_user_id = current_owner;',
      ),
    );
    expect(
      migration004,
      contains(
        'delete from public.workout_session_exercises where id = p_exercise_id '
        'and session_id = p_session_id and owner_user_id = current_owner;',
      ),
    );
    expect(
      migration024,
      contains(
        'delete from public.workout_sessions where id = p_session_id '
        "and owner_user_id = current_owner and status = 'completed' and is_manual_log;",
      ),
    );
  });

  test('migration 026 makes workout set compaction security definer with locked privileges', () {
    final migration026 =
        migrationByName['202612240026_fix_workout_set_compaction_definer.sql']!;
    final migration004 =
        migrationByName['202612080004_workout_foundation.sql']!;
    final migration025 =
        migrationByName['202612240025_fix_workout_set_compaction_cascade.sql']!;

    // Redefines the trigger function with zero parameters, SECURITY DEFINER,
    // and the exact pinned search_path.
    expect(
      migration026,
      matches(
        RegExp(
          r'create or replace function public\.fittrack_compact_workout_set_numbers\(\)\s+'
          r'returns trigger\s+language plpgsql\s+'
          r'security definer\s+set search_path = pg_catalog, public\s+as \$\$',
        ),
      ),
    );

    // Direct execution privileges are explicitly revoked from public, anon,
    // and authenticated, with no GRANT introduced anywhere in migration 026.
    expect(
      migration026,
      contains(
        'revoke all on function public.fittrack_compact_workout_set_numbers() '
        'from public, anon, authenticated;',
      ),
    );
    expect(migration026, isNot(matches(RegExp(r'\bgrant\b'))));
    expect(migration026, isNot(contains('supabase_auth_admin')));

    // No ineffective depth guard, dynamic SQL, DDL, RLS, FK, or trigger changes.
    expect(migration026, isNot(contains('pg_trigger_depth')));
    expect(migration026, isNot(matches(RegExp(r'\bexecute\b'))));
    expect(migration026, isNot(contains('alter table')));
    expect(migration026, isNot(contains('create policy')));
    expect(migration026, isNot(contains('drop policy')));
    expect(migration026, isNot(contains('foreign key')));
    expect(migration026, isNot(contains('drop trigger')));
    expect(migration026, isNot(contains('create trigger')));
    expect(migration026, isNot(contains('row level security')));

    // Every table reference in the function body is schema-qualified to public.
    final unqualifiedRef = RegExp(
      r'\b(?:from|join|update)\s+(?!public\.)(?:workout_session_exercises|workout_sessions|workout_sets)\b',
    );
    expect(migration026, isNot(matches(unqualifiedRef)));

    // Preserve the exact unfinished-session condition and owner/exercise scoping.
    expect(
      migration026,
      contains(
        'if exists (select 1 from public.workout_session_exercises e '
        'join public.workout_sessions s on s.id = e.session_id and s.owner_user_id = e.owner_user_id '
        'where e.id = old.session_exercise_id and e.owner_user_id = old.owner_user_id '
        "and s.status = 'unfinished') then",
      ),
    );

    // Preserve both two-stage compaction updates, arithmetic, and scoping.
    expect(
      migration026,
      contains(
        'update public.workout_sets set set_number = set_number + 1000000 '
        'where session_exercise_id = old.session_exercise_id and owner_user_id = old.owner_user_id '
        'and set_number > old.set_number;',
      ),
    );
    expect(
      migration026,
      contains(
        'update public.workout_sets set set_number = set_number - 1000001 '
        'where session_exercise_id = old.session_exercise_id and owner_user_id = old.owner_user_id '
        'and set_number > 1000000 + old.set_number;',
      ),
    );
    expect(migration026, contains('end if; return old; end; \$\$;'));

    // Earlier deployed migrations remain unchanged and trigger binding stays on 004.
    expect(
      migration004,
      contains(
        'create trigger workout_sets_compact_after_delete after delete on public.workout_sets '
        'for each row execute function public.fittrack_compact_workout_set_numbers();',
      ),
    );
    expect(migration004, isNot(contains('pg_trigger_depth')));
    expect(
      migration025,
      contains('if pg_trigger_depth() > 1 then return old; end if;'),
    );
    expect(migration025, isNot(contains('security definer')));
  });

  test('weight goal baseline snapshot migration is additive, nullable, and non-backfilling', () {
    final snapshotMigration =
        migrationByName['202612240027_weight_goal_baseline_snapshot.sql']!;

    expect(
      snapshotMigration,
      contains(
        'add column if not exists starting_weight_kg numeric(6, 2), '
        'add column if not exists starting_weight_source text;',
      ),
    );
    expect(
      snapshotMigration,
      contains('add constraint weight_goals_starting_range'),
    );
    expect(
      snapshotMigration,
      contains(
        'starting_weight_kg is null or ( starting_weight_kg > 0 and starting_weight_kg <= 1000',
      ),
    );
    expect(
      snapshotMigration,
      contains('add constraint weight_goals_starting_source_check'),
    );
    expect(
      snapshotMigration,
      contains('starting_weight_source is null or starting_weight_source in'),
    );
    expect(
      snapshotMigration,
      contains('add constraint weight_goals_starting_consistency_check'),
    );
    expect(
      snapshotMigration,
      contains(
        '(starting_weight_kg is null and starting_weight_source is null)',
      ),
    );
    expect(
      snapshotMigration,
      contains(
        '(starting_weight_kg is not null and starting_weight_source is not null)',
      ),
    );
    for (final source in const [
      "'weight_record'",
      "'profile_current_weight'",
      "'fitness_targets_current_weight'",
    ]) {
      expect(snapshotMigration, contains(source), reason: source);
    }
    expect(
      RegExp(
        r'\badd column(?:\s+if not exists)?\s+starting_weight_(?:kg|source)\b[^,;]*\bnot null\b',
      ).hasMatch(snapshotMigration),
      isFalse,
    );
    expect(RegExp(r'\bset not null\b').hasMatch(snapshotMigration), isFalse);
    expect(
      snapshotMigration.replaceAll('is not null', ''),
      isNot(contains('not null')),
    );
    expect(snapshotMigration, isNot(contains('update public.weight_goals')));
    expect(
      snapshotMigration,
      isNot(contains('insert into public.weight_records')),
    );
    expect(snapshotMigration, isNot(contains('grant ')));
    expect(snapshotMigration, isNot(contains('create policy')));
  });

  test('migration 029 preserves historical workout sessions on template delete with column-specific set null', () {
    final migration029 =
        migrationByName['202612260029_workout_template_delete_set_null.sql']!;
    final migration004 =
        migrationByName['202612080004_workout_foundation.sql']!;

    // Replaces any existing workout_sessions -> workout_templates FK with
    // column-specific ON DELETE SET NULL (source_template_id), keeping
    // owner_user_id NOT NULL and excluded from the SET NULL target.
    expect(
      migration029,
      contains(
        "c.conrelid = 'public.workout_sessions'::regclass "
        "and c.confrelid = 'public.workout_templates'::regclass "
        "and c.contype = 'f'",
      ),
    );
    expect(
      migration029,
      contains(
        "alter table public.workout_sessions drop constraint if exists %i",
      ),
    );
    expect(
      migration029,
      contains(
        'alter table public.workout_sessions '
        'add constraint workout_sessions_source_template_id_owner_user_id_fkey '
        'foreign key (source_template_id, owner_user_id) '
        'references public.workout_templates(id, owner_user_id) '
        'on delete set null (source_template_id);',
      ),
    );
    expect(migration029, isNot(contains('on delete restrict')));
    expect(migration029, isNot(contains('on delete cascade')));
    expect(
      migration029,
      isNot(contains('on delete set null (source_template_id, owner_user_id)')),
    );
    expect(migration029, isNot(contains('drop not null')));

    // Partial index covers owned sessions with non-null source_template_id.
    expect(
      migration029,
      contains(
        'create index if not exists workout_sessions_owner_source_template_idx '
        'on public.workout_sessions (owner_user_id, source_template_id) '
        'where source_template_id is not null;',
      ),
    );

    // No historical session/exercise/set mutations or RLS/grant changes.
    expect(migration029, isNot(contains('delete from')));
    expect(migration029, isNot(contains('update public.workout_sessions')));
    expect(
      migration029,
      isNot(contains('update public.workout_session_exercises')),
    );
    expect(migration029, isNot(contains('update public.workout_sets')));
    expect(migration029, isNot(contains('drop column')));
    expect(migration029, isNot(contains('create policy')));
    expect(migration029, isNot(contains('drop policy')));
    expect(migration029, isNot(contains('grant ')));
    expect(migration029, isNot(contains('revoke ')));
    expect(migration029, isNot(contains('security definer')));

    // Lifecycle protection trigger function permits only internal RI
    // source_template_id nullification after template deletion, preserves
    // updated_at, and keeps direct-update guards and SQLSTATE classes intact.
    expect(
      migration029,
      contains(
        'create or replace function public.fittrack_protect_workout_session() '
        'returns trigger language plpgsql set search_path = pg_catalog, public as \$\$',
      ),
    );
    expect(
      migration029,
      contains(
        'if pg_trigger_depth() > 1 '
        'and old.source_template_id is not null '
        'and new.source_template_id is null '
        'and new.id = old.id '
        'and new.owner_user_id = old.owner_user_id '
        'and new.workout_name is not distinct from old.workout_name '
        'and new.started_at is not distinct from old.started_at '
        'and new.completed_at is not distinct from old.completed_at '
        'and new.abandoned_at is not distinct from old.abandoned_at '
        'and new.status is not distinct from old.status '
        'and new.notes is not distinct from old.notes '
        'and new.recorded_duration_seconds is not distinct from old.recorded_duration_seconds '
        'and new.duration_source is not distinct from old.duration_source '
        'and new.is_manual_log is not distinct from old.is_manual_log '
        'and new.created_at is not distinct from old.created_at '
        'and new.updated_at is not distinct from old.updated_at '
        'and not exists ( '
        'select 1 from public.workout_templates t '
        'where t.id = old.source_template_id '
        'and t.owner_user_id = old.owner_user_id ) then '
        'new.updated_at := old.updated_at; return new; end if;',
      ),
    );
    expect(
      migration029,
      contains(
        "if old.status <> 'unfinished' then "
        "raise insufficient_privilege using message = 'workout is no longer active.'; end if;",
      ),
    );
    expect(
      migration029,
      contains(
        'if new.id <> old.id '
        'or new.owner_user_id <> old.owner_user_id '
        'or new.started_at <> old.started_at '
        'or new.source_template_id is distinct from old.source_template_id '
        'or new.is_manual_log is distinct from old.is_manual_log then '
        "raise check_violation using message = 'workout identity is immutable.'; end if;",
      ),
    );
    expect(
      migration029,
      contains(
        "if new.duration_source = 'legacy_unspecified' then "
        "raise check_violation using message = 'legacy_unspecified duration provenance is reserved for historical rows.'; end if;",
      ),
    );
    expect(
      migration029,
      contains(
        "raise check_violation using message = 'invalid workout completion duration provenance.';",
      ),
    );
    expect(
      migration029,
      contains(
        "raise check_violation using message = 'workout duration can only be recorded when completing a session.';",
      ),
    );

    // updated_at trigger skips only internal RI source_template_id nullification.
    expect(
      migration029,
      contains(
        'drop trigger if exists workout_sessions_set_updated_at on public.workout_sessions; '
        'create trigger workout_sessions_set_updated_at '
        'before update on public.workout_sessions for each row when ( '
        'pg_trigger_depth() <= 1 '
        'or old.source_template_id is null '
        'or new.source_template_id is not null '
        'or new.id is distinct from old.id '
        'or new.owner_user_id is distinct from old.owner_user_id '
        'or new.workout_name is distinct from old.workout_name '
        'or new.started_at is distinct from old.started_at '
        'or new.completed_at is distinct from old.completed_at '
        'or new.abandoned_at is distinct from old.abandoned_at '
        'or new.status is distinct from old.status '
        'or new.notes is distinct from old.notes '
        'or new.recorded_duration_seconds is distinct from old.recorded_duration_seconds '
        'or new.duration_source is distinct from old.duration_source '
        'or new.is_manual_log is distinct from old.is_manual_log '
        'or new.created_at is distinct from old.created_at ) '
        'execute function public.fittrack_set_updated_at();',
      ),
    );

    // Postcondition block verifies nullability, single FK, confdeltype = 'n',
    // and column-specific confdelsetcols = ['source_template_id'].
    expect(
      migration029,
      contains(r'do $workout_template_delete_set_null_postcondition$'),
    );
    expect(
      migration029,
      contains("'public.workout_sessions.owner_user_id must remain not null'"),
    );
    expect(
      migration029,
      contains(
        "'public.workout_sessions.source_template_id must remain nullable'",
      ),
    );
    expect(
      migration029,
      contains(
        'if fk_count <> 1 then raise exception '
        "'expected exactly 1 fk from public.workout_sessions to public.workout_templates, found %', fk_count; end if;",
      ),
    );
    expect(
      migration029,
      contains(
        'select c.conname, c.confdeltype, c.conkey, c.confkey, c.confdelsetcols into fk_row',
      ),
    );
    expect(
      migration029,
      contains(
        'from unnest(fk_row.confdelsetcols) with ordinality as k(attnum, ord)',
      ),
    );
    expect(migration029, isNot(contains('confdelcols')));
    expect(migration029, contains("if fk_row.confdeltype <> 'n' then"));
    expect(
      migration029,
      contains(
        "if con_cols <> array['source_template_id', 'owner_user_id'] "
        "or ref_cols <> array['id', 'owner_user_id'] "
        "or del_cols <> array['source_template_id'] then",
      ),
    );

    // Historical migration 004 stays unmodified.
    expect(
      migration004,
      contains(
        'references public.workout_templates(id, owner_user_id) on delete restrict',
      ),
    );
  });

  test('daily_step_goal_history migration preserves bounds, trigger validation, RLS, and table grants', () {
    final migration030 =
        migrationByName['202612300030_daily_step_goal_history.sql']!;

    expect(
      migration030,
      contains(
        'daily_target integer not null check (daily_target between 1 and 100000)',
      ),
    );
    expect(migration030, contains('unique (owner_user_id, effective_date)'));
    expect(
      migration030,
      contains('index if not exists daily_step_goal_history_owner_date_idx'),
    );
    expect(
      migration030,
      contains(
        'create or replace function public.fittrack_validate_daily_step_goal_history_date()',
      ),
    );
    expect(
      migration030,
      contains(
        "new.effective_date > ((pg_catalog.statement_timestamp() at time zone 'utc')::date + 1)",
      ),
    );
    expect(
      migration030,
      contains(
        'revoke all on function public.fittrack_validate_daily_step_goal_history_date() from public, anon, authenticated',
      ),
    );
    expect(
      migration030,
      contains(
        'before insert or update of effective_date on public.daily_step_goal_history',
      ),
    );
    expect(
      migration030,
      contains(
        'alter table public.daily_step_goal_history enable row level security',
      ),
    );
    expect(
      migration030,
      contains(
        'revoke all privileges on table public.daily_step_goal_history from public, anon',
      ),
    );
    expect(
      migration030,
      contains(
        'revoke truncate, trigger, references, maintain on table public.daily_step_goal_history from authenticated',
      ),
    );
    expect(
      migration030,
      contains(
        'grant select, insert, update, delete on table public.daily_step_goal_history to authenticated',
      ),
    );
    expect(
      migration030,
      contains('create policy daily_step_goal_history_owner_access'),
    );
    expect(
      migration030,
      contains('create policy daily_step_goal_history_deletion_freeze'),
    );
  });

  test('migration 031 restricts tracking_schedule_preferences inserts to training while preserving history and controls', () {
    final migration031 =
        migrationByName['202612300031_restrict_tracking_schedule_inserts_to_training.sql']!;

    expect(
      migration031,
      contains(
        'drop policy if exists tracking_schedule_preferences_owner_insert '
        'on public.tracking_schedule_preferences;',
      ),
    );
    expect(
      migration031,
      contains(
        'create policy tracking_schedule_preferences_owner_insert '
        'on public.tracking_schedule_preferences '
        'for insert to authenticated '
        "with check ( (select auth.uid()) = user_id and category = 'training' );",
      ),
    );

    // Additive RLS-only tightening: preserves SELECT access, table shape,
    // historical rows, immutability trigger, grants, and deletion freeze.
    expect(
      migration031,
      isNot(contains('tracking_schedule_preferences_owner_select')),
    );
    expect(
      migration031,
      isNot(contains('tracking_schedule_preferences_deletion_freeze')),
    );
    expect(migration031, isNot(contains('for select')));
    expect(migration031, isNot(contains('alter table')));
    expect(migration031, isNot(contains('drop table')));
    expect(migration031, isNot(contains('create table')));
    expect(migration031, isNot(contains('delete from')));
    expect(migration031, isNot(contains('update public.')));
    expect(migration031, isNot(contains('drop trigger')));
    expect(migration031, isNot(contains('create trigger')));
    expect(migration031, isNot(contains('grant ')));
    expect(migration031, isNot(contains('revoke ')));
  });

  test('migration 032 adds custom exercise parity columns and checks without mutating legacy rows or policies', () {
    final migration032 =
        migrationByName['202701010032_custom_exercise_parity.sql']!;

    expect(
      migration032,
      contains(
        'create or replace function public.fittrack_text_array_max_length(',
      ),
    );
    expect(migration032, contains('set search_path = pg_catalog, public'));
    expect(
      migration032,
      contains(
        'revoke all on function public.fittrack_text_array_max_length(text[], integer) from public, anon;',
      ),
    );
    expect(
      migration032,
      contains(
        'grant execute on function public.fittrack_text_array_max_length(text[], integer) to authenticated;',
      ),
    );

    for (final expectedColumn in [
      'alter table public.custom_exercises add column if not exists default_rest_seconds integer;',
      "alter table public.custom_exercises add column if not exists safety_tips text[] not null default '{}';",
      "alter table public.custom_exercises add column if not exists common_mistakes text[] not null default '{}';",
      'alter table public.custom_exercises add column if not exists primary_muscle_groups text[];',
      'alter table public.custom_exercises add column if not exists secondary_muscle_groups text[];',
    ]) {
      expect(migration032, contains(expectedColumn), reason: expectedColumn);
    }

    for (final expectedConstraint in [
      'add constraint custom_exercises_default_rest_seconds_check',
      'add constraint custom_exercises_safety_tips_check',
      'add constraint custom_exercises_common_mistakes_check',
      'add constraint custom_exercises_primary_muscle_groups_check',
      'add constraint custom_exercises_secondary_muscle_groups_check',
      'add constraint custom_exercises_muscle_groups_no_overlap_check',
      'add constraint custom_exercises_secondary_muscles_count_check',
      'add constraint custom_exercises_cardio_consistency_check',
    ]) {
      expect(
        migration032,
        contains(expectedConstraint),
        reason: expectedConstraint,
      );
    }

    expect(migration032, contains('default_rest_seconds between 15 and 600'));
    expect(
      migration032,
      contains('not (primary_muscle_groups && secondary_muscle_groups)'),
    );
    expect(
      migration032,
      contains("(category_id = 'cardio') = (exercise_type = 'cardio')"),
    );
    expect(
      migration032,
      contains(
        'default_load_type is null and default_load_basis is null and default_rest_seconds is null',
      ),
    );

    // Purely additive: preserves existing rows, table grants, and RLS policies.
    expect(migration032, isNot(contains('update public.custom_exercises')));
    expect(migration032, isNot(contains('delete from')));
    expect(migration032, isNot(contains('drop column')));
    expect(migration032, isNot(contains('drop policy')));
    expect(migration032, isNot(contains('create policy')));
    expect(migration032, isNot(contains('grant select')));
    expect(migration032, isNot(contains('grant insert')));
    expect(migration032, isNot(contains('grant update')));
    expect(migration032, isNot(contains('grant delete')));
    expect(migration032, isNot(contains('grant all on table')));
  });

  test('migration 033 adds optional target_rest_seconds overrides and preserves backward compatibility', () {
    final migration033 =
        migrationByName['202701010033_workout_rest_overrides.sql']!;

    for (final table in [
      'workout_template_exercises',
      'workout_session_exercises',
    ]) {
      expect(
        migration033,
        contains(
          'alter table public.$table add column if not exists target_rest_seconds integer;',
        ),
        reason: '$table target_rest_seconds column',
      );
      expect(
        migration033,
        contains('add constraint ${table}_target_rest_seconds_check'),
        reason: '$table target_rest_seconds check constraint',
      );
    }

    expect(
      migration033,
      contains(
        'target_rest_seconds is null or target_rest_seconds between 15 and 600',
      ),
    );
    expect(
      migration033,
      contains('e.target_rest_seconds not between 15 and 600'),
    );
    expect(migration033, contains('e.target_rest_seconds, e.notes'));
    expect(
      migration033,
      contains(
        'create or replace function public.fittrack_add_workout_session_exercise_v3(',
      ),
    );
    expect(
      migration033,
      contains('p_target_rest_seconds not between 15 and 600'),
    );

    for (final fn in [
      'fittrack_replace_workout_template_exercises',
      'fittrack_start_workout_session',
      'fittrack_add_workout_session_exercise_v3',
    ]) {
      expect(
        migration033,
        contains('revoke all on function public.$fn('),
        reason: '$fn must revoke public/anon execute',
      );
      expect(
        migration033,
        contains('grant execute on function public.$fn('),
        reason: '$fn must grant execute to authenticated',
      );
    }

    // Purely additive: preserves existing rows, v1/v2 RPCs, policies, and table grants.
    expect(
      migration033,
      isNot(contains('update public.workout_template_exercises')),
    );
    expect(
      migration033,
      isNot(contains('update public.workout_session_exercises')),
    );
    expect(migration033, isNot(contains('drop column')));
    expect(migration033, isNot(contains('drop policy')));
    expect(migration033, isNot(contains('create policy')));
    expect(migration033, isNot(contains('grant select')));
    expect(migration033, isNot(contains('grant insert')));
    expect(migration033, isNot(contains('grant update')));
    expect(migration033, isNot(contains('grant delete')));
    expect(migration033, isNot(contains('grant all on table')));
  });

  test('migration 034 defines scoped invoker restore RPC with ownership and deletion guards', () {
    final migration034 =
        migrationByName['202701020034_personal_data_restore.sql']!;

    expect(
      migration034,
      contains(
        'create or replace function public.fittrack_restore_personal_data_v1(',
      ),
    );
    expect(migration034, contains('security invoker'));
    expect(migration034, isNot(contains('security definer')));
    expect(migration034, contains('set search_path = pg_catalog, public'));
    expect(
      migration034,
      contains(
        'revoke all on function public.fittrack_restore_personal_data_v1(jsonb, text) from public, anon;',
      ),
    );
    expect(
      migration034,
      contains(
        'grant execute on function public.fittrack_restore_personal_data_v1(jsonb, text) to authenticated;',
      ),
    );
    expect(migration034, contains('v_uid uuid := auth.uid();'));
    expect(
      migration034,
      contains(
        "if v_uid is null then raise exception 'authentication required.'",
      ),
    );
    expect(
      migration034,
      contains('if public.fittrack_account_deletion_in_progress() then'),
    );
    expect(
      migration034,
      contains("if p_mode is distinct from 'skip_existing' then"),
    );
    expect(
      migration034,
      contains(
        "v_storage_path := v_uid::text || '/' || v_id::text || '.' || v_ext;",
      ),
    );
    expect(migration034, contains("category' is distinct from 'training'"));
    expect(migration034, contains('on conflict'));

    // Must not widen table grants/policies or alter existing schema.
    expect(migration034, isNot(contains('drop policy')));
    expect(migration034, isNot(contains('create policy')));
    expect(migration034, isNot(contains('drop table')));
    expect(migration034, isNot(contains('alter table')));
    expect(migration034, isNot(contains('grant select')));
    expect(migration034, isNot(contains('grant insert')));
    expect(migration034, isNot(contains('grant update')));
    expect(migration034, isNot(contains('grant delete')));
    expect(migration034, isNot(contains('grant all on table')));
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
      final trimmedPart = part.trim();
      final alterColumn = RegExp(
        r'^add column if not exists ([a-z_][a-z0-9_]*)\s+(.+)$',
      ).firstMatch(trimmedPart);
      if (alterColumn != null) {
        output[alterColumn.group(1)!] =
            '${alterColumn.group(1)} ${alterColumn.group(2)}';
        continue;
      }
      final dropNotNull = RegExp(
        r'^alter column ([a-z_][a-z0-9_]*) drop not null$',
      ).firstMatch(trimmedPart);
      if (dropNotNull != null) {
        final col = dropNotNull.group(1)!;
        final existing = output[col];
        if (existing != null) {
          output[col] = existing
              .replaceAll(RegExp(r'\s+not null\b'), '')
              .trim();
        }
        continue;
      }
      final setNotNull = RegExp(
        r'^alter column ([a-z_][a-z0-9_]*) set not null$',
      ).firstMatch(trimmedPart);
      if (setNotNull != null) {
        final col = setNotNull.group(1)!;
        final existing = output[col];
        if (existing != null && !existing.contains('not null')) {
          output[col] = '$existing not null';
        }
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
