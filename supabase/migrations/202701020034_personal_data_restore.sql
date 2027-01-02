-- Source only: review and apply through the normal migration deployment process.
-- Never execute this migration as part of app startup or automated tests.
--
-- Prerequisites:
-- - Expects prior schema migrations through 202701010032_custom_exercise_parity.sql
--   and 202701010033_workout_rest_overrides.sql to be reviewed and deployed first.
--
-- Security and integrity guarantees:
-- - SECURITY INVOKER so all PostgreSQL RLS policies, account-deletion freeze
--   policies, table grants, CHECK constraints, and triggers remain enforced.
-- - Fixed search_path = pg_catalog, public; EXECUTE revoked from public/anon and
--   granted only to authenticated.
-- - Forces auth.uid() into every owner column (never trusts imported owner IDs).
-- - Runs inside a single implicit PostgreSQL transaction: any unexpected error
--   rolls back all inserts across all 22 tables atomically.
-- - Skip-existing conflict policy (ON CONFLICT DO NOTHING) across all tables,
--   preserving immutable/append-only tables (tracking_schedule_preferences and
--   workout_sessions) without destructive overwrites or privilege widening.
-- - Respects 202612300031_restrict_tracking_schedule_inserts_to_training.sql:
--   only category = 'training' rows are inserted; legacy non-training schedule
--   rows are counted as skipped rather than failing the restore.
-- - Custom foods only accept is_built_in = false rows; built-in food rows are
--   never inserted or modified.
-- - Progress photo storage_object_path is rebuilt server-side as
--   <auth.uid()>/<lowercase_uuid_v4>.<ext> and verified against MIME type.

create or replace function public.fittrack_restore_personal_data_v1(
  p_payload jsonb,
  p_mode text default 'skip_existing'
)
returns jsonb
language plpgsql
security invoker
set search_path = pg_catalog, public
as $$
declare
  v_uid uuid := auth.uid();
  v_allowed_keys text[] := array[
    'profiles',
    'fitness_profiles',
    'fitness_targets',
    'custom_exercises',
    'custom_foods',
    'daily_step_goals',
    'daily_step_goal_history',
    'daily_step_records',
    'nutrition_daily_goals',
    'hydration_daily_goals',
    'tracking_schedule_preferences',
    'weight_records',
    'weight_goals',
    'hydration_entries',
    'cardio_activities',
    'meal_entries',
    'workout_templates',
    'workout_template_exercises',
    'workout_sessions',
    'workout_session_exercises',
    'workout_sets',
    'progress_photos'
  ];
  v_key text;
  v_row jsonb;
  v_summary jsonb := '{}'::jsonb;
  v_inserted integer;
  v_skipped integer;
  v_row_count integer;
  v_id uuid;
  v_source_template_id uuid;
  v_template_id uuid;
  v_session_id uuid;
  v_session_exercise_id uuid;
  v_exercise_source text;
  v_exercise_owner_id uuid;
  v_mime text;
  v_ext text;
  v_storage_path text;
  v_weekdays smallint[];
begin
  if v_uid is null then
    raise exception 'Authentication required.' using errcode = '42501';
  end if;

  if public.fittrack_account_deletion_in_progress() then
    raise exception 'Account deletion is in progress.' using errcode = 'P0001';
  end if;

  if p_mode is distinct from 'skip_existing' then
    raise exception 'Unsupported restore mode.' using errcode = '22023';
  end if;

  if p_payload is null or jsonb_typeof(p_payload) <> 'object' then
    raise exception 'Restore payload must be a JSON object.' using errcode = '22023';
  end if;

  for v_key in select jsonb_object_keys(p_payload) loop
    if not (v_key = any(v_allowed_keys)) then
      raise exception 'Unsupported restore category: %', v_key using errcode = '22023';
    end if;
    if jsonb_typeof(p_payload->v_key) <> 'array' then
      raise exception 'Restore category % must be a JSON array.', v_key using errcode = '22023';
    end if;
  end loop;

  -- Tier 1: user-scoped singletons & independent catalogs
  -- 1. profiles
  v_inserted := 0; v_skipped := 0;
  for v_row in select value from jsonb_array_elements(coalesce(p_payload->'profiles', '[]'::jsonb)) loop
    insert into public.profiles (
      user_id, full_name, date_of_birth, gender, height_cm,
      preferred_measurement_unit, created_at, updated_at
    ) values (
      v_uid,
      v_row->>'full_name',
      nullif(v_row->>'date_of_birth', '')::date,
      v_row->>'gender',
      nullif(v_row->>'height_cm', '')::numeric(7, 2),
      v_row->>'preferred_measurement_unit',
      coalesce(nullif(v_row->>'created_at', '')::timestamptz, now()),
      coalesce(nullif(v_row->>'updated_at', '')::timestamptz, now())
    ) on conflict (user_id) do nothing;
    get diagnostics v_row_count = row_count;
    v_inserted := v_inserted + v_row_count;
    v_skipped := v_skipped + (1 - v_row_count);
  end loop;
  v_summary := jsonb_set(v_summary, '{profiles}', jsonb_build_object('inserted', v_inserted, 'skipped', v_skipped));

  -- 2. fitness_profiles
  v_inserted := 0; v_skipped := 0;
  for v_row in select value from jsonb_array_elements(coalesce(p_payload->'fitness_profiles', '[]'::jsonb)) loop
    insert into public.fitness_profiles (
      user_id, current_weight_kg, preferred_weight_unit, activity_level,
      experience_level, goal_category, created_at, updated_at
    ) values (
      v_uid,
      nullif(v_row->>'current_weight_kg', '')::numeric(9, 2),
      v_row->>'preferred_weight_unit',
      v_row->>'activity_level',
      v_row->>'experience_level',
      v_row->>'goal_category',
      coalesce(nullif(v_row->>'created_at', '')::timestamptz, now()),
      coalesce(nullif(v_row->>'updated_at', '')::timestamptz, now())
    ) on conflict (user_id) do nothing;
    get diagnostics v_row_count = row_count;
    v_inserted := v_inserted + v_row_count;
    v_skipped := v_skipped + (1 - v_row_count);
  end loop;
  v_summary := jsonb_set(v_summary, '{fitness_profiles}', jsonb_build_object('inserted', v_inserted, 'skipped', v_skipped));

  -- 3. fitness_targets
  v_inserted := 0; v_skipped := 0;
  for v_row in select value from jsonb_array_elements(coalesce(p_payload->'fitness_targets', '[]'::jsonb)) loop
    insert into public.fitness_targets (
      user_id, current_weight_kg, target_weight_kg, daily_calorie_target,
      daily_protein_target_grams, daily_carbohydrate_target_grams,
      daily_fat_target_grams, created_at, updated_at
    ) values (
      v_uid,
      nullif(v_row->>'current_weight_kg', '')::numeric(9, 2),
      nullif(v_row->>'target_weight_kg', '')::numeric(9, 2),
      nullif(v_row->>'daily_calorie_target', '')::integer,
      nullif(v_row->>'daily_protein_target_grams', '')::integer,
      nullif(v_row->>'daily_carbohydrate_target_grams', '')::integer,
      nullif(v_row->>'daily_fat_target_grams', '')::integer,
      coalesce(nullif(v_row->>'created_at', '')::timestamptz, now()),
      coalesce(nullif(v_row->>'updated_at', '')::timestamptz, now())
    ) on conflict (user_id) do nothing;
    get diagnostics v_row_count = row_count;
    v_inserted := v_inserted + v_row_count;
    v_skipped := v_skipped + (1 - v_row_count);
  end loop;
  v_summary := jsonb_set(v_summary, '{fitness_targets}', jsonb_build_object('inserted', v_inserted, 'skipped', v_skipped));

  -- 4. custom_exercises
  v_inserted := 0; v_skipped := 0;
  for v_row in select value from jsonb_array_elements(coalesce(p_payload->'custom_exercises', '[]'::jsonb)) loop
    insert into public.custom_exercises (
      id, user_id, name, category_id, description, instructions,
      primary_muscles, secondary_muscles, equipment, difficulty, exercise_type,
      default_load_type, default_load_basis, default_rest_seconds,
      safety_tips, common_mistakes, primary_muscle_groups,
      secondary_muscle_groups, created_at, updated_at
    ) values (
      (v_row->>'id')::uuid,
      v_uid,
      v_row->>'name',
      v_row->>'category_id',
      coalesce(v_row->>'description', ''),
      case when jsonb_typeof(v_row->'instructions') = 'array'
        then array(select jsonb_array_elements_text(v_row->'instructions'))
        else '{}'::text[] end,
      case when jsonb_typeof(v_row->'primary_muscles') = 'array'
        then array(select jsonb_array_elements_text(v_row->'primary_muscles'))
        else '{}'::text[] end,
      case when jsonb_typeof(v_row->'secondary_muscles') = 'array'
        then array(select jsonb_array_elements_text(v_row->'secondary_muscles'))
        else '{}'::text[] end,
      case when jsonb_typeof(v_row->'equipment') = 'array'
        then array(select jsonb_array_elements_text(v_row->'equipment'))
        else '{}'::text[] end,
      v_row->>'difficulty',
      v_row->>'exercise_type',
      v_row->>'default_load_type',
      v_row->>'default_load_basis',
      nullif(v_row->>'default_rest_seconds', '')::integer,
      case when jsonb_typeof(v_row->'safety_tips') = 'array'
        then array(select jsonb_array_elements_text(v_row->'safety_tips'))
        else '{}'::text[] end,
      case when jsonb_typeof(v_row->'common_mistakes') = 'array'
        then array(select jsonb_array_elements_text(v_row->'common_mistakes'))
        else '{}'::text[] end,
      case when jsonb_typeof(v_row->'primary_muscle_groups') = 'array'
        then array(select jsonb_array_elements_text(v_row->'primary_muscle_groups'))
        else null end,
      case when jsonb_typeof(v_row->'secondary_muscle_groups') = 'array'
        then array(select jsonb_array_elements_text(v_row->'secondary_muscle_groups'))
        else null end,
      coalesce(nullif(v_row->>'created_at', '')::timestamptz, now()),
      coalesce(nullif(v_row->>'updated_at', '')::timestamptz, now())
    ) on conflict do nothing;
    get diagnostics v_row_count = row_count;
    v_inserted := v_inserted + v_row_count;
    v_skipped := v_skipped + (1 - v_row_count);
  end loop;
  v_summary := jsonb_set(v_summary, '{custom_exercises}', jsonb_build_object('inserted', v_inserted, 'skipped', v_skipped));

  -- 5. custom_foods (public.food_items, is_built_in = false only)
  v_inserted := 0; v_skipped := 0;
  for v_row in select value from jsonb_array_elements(coalesce(p_payload->'custom_foods', '[]'::jsonb)) loop
    if coalesce((v_row->>'is_built_in')::boolean, false) then
      v_skipped := v_skipped + 1;
      continue;
    end if;
    insert into public.food_items (
      food_id, owner_user_id, is_built_in, english_name, local_name,
      category, description, aliases, calories_kcal, protein_g,
      carbohydrates_g, fat_g, fiber_g, sugar_g, saturated_fat_g, servings,
      source_name, source_reference, data_quality, provenance_notes,
      created_at, updated_at
    ) values (
      v_row->>'food_id',
      v_uid,
      false,
      v_row->>'english_name',
      v_row->>'local_name',
      v_row->>'category',
      v_row->>'description',
      case when jsonb_typeof(v_row->'aliases') = 'array'
        then array(select jsonb_array_elements_text(v_row->'aliases'))
        else '{}'::text[] end,
      nullif(v_row->>'calories_kcal', '')::numeric(10, 3),
      nullif(v_row->>'protein_g', '')::numeric(10, 3),
      nullif(v_row->>'carbohydrates_g', '')::numeric(10, 3),
      nullif(v_row->>'fat_g', '')::numeric(10, 3),
      nullif(v_row->>'fiber_g', '')::numeric(10, 3),
      nullif(v_row->>'sugar_g', '')::numeric(10, 3),
      nullif(v_row->>'saturated_fat_g', '')::numeric(10, 3),
      coalesce(v_row->'servings', '[]'::jsonb),
      v_row->>'source_name',
      v_row->>'source_reference',
      v_row->>'data_quality',
      v_row->>'provenance_notes',
      coalesce(nullif(v_row->>'created_at', '')::timestamptz, now()),
      coalesce(nullif(v_row->>'updated_at', '')::timestamptz, now())
    ) on conflict do nothing;
    get diagnostics v_row_count = row_count;
    v_inserted := v_inserted + v_row_count;
    v_skipped := v_skipped + (1 - v_row_count);
  end loop;
  v_summary := jsonb_set(v_summary, '{custom_foods}', jsonb_build_object('inserted', v_inserted, 'skipped', v_skipped));

  -- 6. daily_step_goals
  v_inserted := 0; v_skipped := 0;
  for v_row in select value from jsonb_array_elements(coalesce(p_payload->'daily_step_goals', '[]'::jsonb)) loop
    insert into public.daily_step_goals (user_id, daily_target, created_at, updated_at)
    values (
      v_uid,
      (v_row->>'daily_target')::integer,
      coalesce(nullif(v_row->>'created_at', '')::timestamptz, now()),
      coalesce(nullif(v_row->>'updated_at', '')::timestamptz, now())
    ) on conflict (user_id) do nothing;
    get diagnostics v_row_count = row_count;
    v_inserted := v_inserted + v_row_count;
    v_skipped := v_skipped + (1 - v_row_count);
  end loop;
  v_summary := jsonb_set(v_summary, '{daily_step_goals}', jsonb_build_object('inserted', v_inserted, 'skipped', v_skipped));

  -- 7. daily_step_goal_history
  v_inserted := 0; v_skipped := 0;
  for v_row in select value from jsonb_array_elements(coalesce(p_payload->'daily_step_goal_history', '[]'::jsonb)) loop
    insert into public.daily_step_goal_history (
      id, owner_user_id, effective_date, daily_target, created_at, updated_at
    ) values (
      (v_row->>'id')::uuid,
      v_uid,
      (v_row->>'effective_date')::date,
      (v_row->>'daily_target')::integer,
      coalesce(nullif(v_row->>'created_at', '')::timestamptz, now()),
      coalesce(nullif(v_row->>'updated_at', '')::timestamptz, now())
    ) on conflict do nothing;
    get diagnostics v_row_count = row_count;
    v_inserted := v_inserted + v_row_count;
    v_skipped := v_skipped + (1 - v_row_count);
  end loop;
  v_summary := jsonb_set(v_summary, '{daily_step_goal_history}', jsonb_build_object('inserted', v_inserted, 'skipped', v_skipped));

  -- 8. daily_step_records
  v_inserted := 0; v_skipped := 0;
  for v_row in select value from jsonb_array_elements(coalesce(p_payload->'daily_step_records', '[]'::jsonb)) loop
    insert into public.daily_step_records (
      id, owner_user_id, record_date, step_count, recording_source,
      created_at, updated_at
    ) values (
      (v_row->>'id')::uuid,
      v_uid,
      (v_row->>'record_date')::date,
      (v_row->>'step_count')::integer,
      v_row->>'recording_source',
      coalesce(nullif(v_row->>'created_at', '')::timestamptz, now()),
      coalesce(nullif(v_row->>'updated_at', '')::timestamptz, now())
    ) on conflict do nothing;
    get diagnostics v_row_count = row_count;
    v_inserted := v_inserted + v_row_count;
    v_skipped := v_skipped + (1 - v_row_count);
  end loop;
  v_summary := jsonb_set(v_summary, '{daily_step_records}', jsonb_build_object('inserted', v_inserted, 'skipped', v_skipped));

  -- 9. nutrition_daily_goals
  v_inserted := 0; v_skipped := 0;
  for v_row in select value from jsonb_array_elements(coalesce(p_payload->'nutrition_daily_goals', '[]'::jsonb)) loop
    insert into public.nutrition_daily_goals (
      user_id, daily_calories_kcal, daily_protein_g, daily_carbohydrates_g,
      daily_fat_g, created_at, updated_at
    ) values (
      v_uid,
      (v_row->>'daily_calories_kcal')::numeric(12, 2),
      nullif(v_row->>'daily_protein_g', '')::numeric(12, 3),
      nullif(v_row->>'daily_carbohydrates_g', '')::numeric(12, 3),
      nullif(v_row->>'daily_fat_g', '')::numeric(12, 3),
      coalesce(nullif(v_row->>'created_at', '')::timestamptz, now()),
      coalesce(nullif(v_row->>'updated_at', '')::timestamptz, now())
    ) on conflict (user_id) do nothing;
    get diagnostics v_row_count = row_count;
    v_inserted := v_inserted + v_row_count;
    v_skipped := v_skipped + (1 - v_row_count);
  end loop;
  v_summary := jsonb_set(v_summary, '{nutrition_daily_goals}', jsonb_build_object('inserted', v_inserted, 'skipped', v_skipped));

  -- 10. hydration_daily_goals
  v_inserted := 0; v_skipped := 0;
  for v_row in select value from jsonb_array_elements(coalesce(p_payload->'hydration_daily_goals', '[]'::jsonb)) loop
    insert into public.hydration_daily_goals (user_id, target_ml, created_at, updated_at)
    values (
      v_uid,
      (v_row->>'target_ml')::integer,
      coalesce(nullif(v_row->>'created_at', '')::timestamptz, now()),
      coalesce(nullif(v_row->>'updated_at', '')::timestamptz, now())
    ) on conflict (user_id) do nothing;
    get diagnostics v_row_count = row_count;
    v_inserted := v_inserted + v_row_count;
    v_skipped := v_skipped + (1 - v_row_count);
  end loop;
  v_summary := jsonb_set(v_summary, '{hydration_daily_goals}', jsonb_build_object('inserted', v_inserted, 'skipped', v_skipped));

  -- 11. tracking_schedule_preferences (append-only; training only per 202612300031)
  v_inserted := 0; v_skipped := 0;
  for v_row in select value from jsonb_array_elements(coalesce(p_payload->'tracking_schedule_preferences', '[]'::jsonb)) loop
    if v_row->>'category' is distinct from 'training' then
      v_skipped := v_skipped + 1;
      continue;
    end if;
    if jsonb_typeof(v_row->'weekdays') = 'array' then
      select array_agg(elem::smallint)
        into v_weekdays
      from jsonb_array_elements_text(v_row->'weekdays') as elem;
    else
      v_weekdays := null;
    end if;
    insert into public.tracking_schedule_preferences (
      id, user_id, category, schedule_kind, days_per_week, weekdays,
      effective_from, created_at, updated_at
    ) values (
      (v_row->>'id')::uuid,
      v_uid,
      'training',
      v_row->>'schedule_kind',
      nullif(v_row->>'days_per_week', '')::integer,
      v_weekdays,
      (v_row->>'effective_from')::date,
      coalesce(nullif(v_row->>'created_at', '')::timestamptz, now()),
      coalesce(nullif(v_row->>'updated_at', '')::timestamptz, now())
    ) on conflict do nothing;
    get diagnostics v_row_count = row_count;
    v_inserted := v_inserted + v_row_count;
    v_skipped := v_skipped + (1 - v_row_count);
  end loop;
  v_summary := jsonb_set(v_summary, '{tracking_schedule_preferences}', jsonb_build_object('inserted', v_inserted, 'skipped', v_skipped));

  -- 12. weight_records
  v_inserted := 0; v_skipped := 0;
  for v_row in select value from jsonb_array_elements(coalesce(p_payload->'weight_records', '[]'::jsonb)) loop
    insert into public.weight_records (
      id, owner_user_id, weight_kg, measured_on, created_at, updated_at
    ) values (
      (v_row->>'id')::uuid,
      v_uid,
      (v_row->>'weight_kg')::numeric(6, 2),
      (v_row->>'measured_on')::date,
      coalesce(nullif(v_row->>'created_at', '')::timestamptz, now()),
      coalesce(nullif(v_row->>'updated_at', '')::timestamptz, now())
    ) on conflict do nothing;
    get diagnostics v_row_count = row_count;
    v_inserted := v_inserted + v_row_count;
    v_skipped := v_skipped + (1 - v_row_count);
  end loop;
  v_summary := jsonb_set(v_summary, '{weight_records}', jsonb_build_object('inserted', v_inserted, 'skipped', v_skipped));

  -- 13. weight_goals
  v_inserted := 0; v_skipped := 0;
  for v_row in select value from jsonb_array_elements(coalesce(p_payload->'weight_goals', '[]'::jsonb)) loop
    insert into public.weight_goals (
      id, owner_user_id, target_weight_kg, goal_created_on,
      starting_weight_kg, starting_weight_source, created_at, updated_at
    ) values (
      (v_row->>'id')::uuid,
      v_uid,
      (v_row->>'target_weight_kg')::numeric(6, 2),
      (v_row->>'goal_created_on')::date,
      nullif(v_row->>'starting_weight_kg', '')::numeric(6, 2),
      v_row->>'starting_weight_source',
      coalesce(nullif(v_row->>'created_at', '')::timestamptz, now()),
      coalesce(nullif(v_row->>'updated_at', '')::timestamptz, now())
    ) on conflict do nothing;
    get diagnostics v_row_count = row_count;
    v_inserted := v_inserted + v_row_count;
    v_skipped := v_skipped + (1 - v_row_count);
  end loop;
  v_summary := jsonb_set(v_summary, '{weight_goals}', jsonb_build_object('inserted', v_inserted, 'skipped', v_skipped));

  -- 14. hydration_entries
  v_inserted := 0; v_skipped := 0;
  for v_row in select value from jsonb_array_elements(coalesce(p_payload->'hydration_entries', '[]'::jsonb)) loop
    insert into public.hydration_entries (
      id, user_id, amount_ml, consumed_date, consumed_at, created_at, updated_at
    ) values (
      (v_row->>'id')::uuid,
      v_uid,
      (v_row->>'amount_ml')::integer,
      (v_row->>'consumed_date')::date,
      (v_row->>'consumed_at')::timestamptz,
      coalesce(nullif(v_row->>'created_at', '')::timestamptz, now()),
      coalesce(nullif(v_row->>'updated_at', '')::timestamptz, now())
    ) on conflict do nothing;
    get diagnostics v_row_count = row_count;
    v_inserted := v_inserted + v_row_count;
    v_skipped := v_skipped + (1 - v_row_count);
  end loop;
  v_summary := jsonb_set(v_summary, '{hydration_entries}', jsonb_build_object('inserted', v_inserted, 'skipped', v_skipped));

  -- 15. cardio_activities
  v_inserted := 0; v_skipped := 0;
  for v_row in select value from jsonb_array_elements(coalesce(p_payload->'cardio_activities', '[]'::jsonb)) loop
    v_exercise_source := v_row->>'exercise_source';
    v_exercise_owner_id := case when v_exercise_source = 'custom' then v_uid else null end;
    insert into public.cardio_activities (
      id, owner_user_id, activity_type_id, title, activity_at,
      duration_seconds, distance_km, calories_burned_kcal, notes,
      exercise_id, exercise_source, exercise_owner_id, exercise_name_snapshot,
      created_at, updated_at
    ) values (
      (v_row->>'id')::uuid,
      v_uid,
      v_row->>'activity_type_id',
      v_row->>'title',
      (v_row->>'activity_at')::timestamptz,
      (v_row->>'duration_seconds')::bigint,
      nullif(v_row->>'distance_km', '')::double precision,
      nullif(v_row->>'calories_burned_kcal', '')::integer,
      v_row->>'notes',
      v_row->>'exercise_id',
      v_exercise_source,
      v_exercise_owner_id,
      v_row->>'exercise_name_snapshot',
      coalesce(nullif(v_row->>'created_at', '')::timestamptz, now()),
      coalesce(nullif(v_row->>'updated_at', '')::timestamptz, now())
    ) on conflict do nothing;
    get diagnostics v_row_count = row_count;
    v_inserted := v_inserted + v_row_count;
    v_skipped := v_skipped + (1 - v_row_count);
  end loop;
  v_summary := jsonb_set(v_summary, '{cardio_activities}', jsonb_build_object('inserted', v_inserted, 'skipped', v_skipped));

  -- 16. meal_entries
  v_inserted := 0; v_skipped := 0;
  for v_row in select value from jsonb_array_elements(coalesce(p_payload->'meal_entries', '[]'::jsonb)) loop
    insert into public.meal_entries (
      id, owner_user_id, food_id, food_name_snapshot, meal_type, calendar_date,
      quantity_grams, calories_kcal, protein_g, carbohydrates_g, fat_g,
      fiber_g, sugar_g, saturated_fat_g, created_at, updated_at
    ) values (
      (v_row->>'id')::uuid,
      v_uid,
      v_row->>'food_id',
      v_row->>'food_name_snapshot',
      v_row->>'meal_type',
      (v_row->>'calendar_date')::date,
      (v_row->>'quantity_grams')::numeric(10, 3),
      (v_row->>'calories_kcal')::numeric(12, 4),
      (v_row->>'protein_g')::numeric(12, 4),
      (v_row->>'carbohydrates_g')::numeric(12, 4),
      (v_row->>'fat_g')::numeric(12, 4),
      nullif(v_row->>'fiber_g', '')::numeric(12, 4),
      nullif(v_row->>'sugar_g', '')::numeric(12, 4),
      nullif(v_row->>'saturated_fat_g', '')::numeric(12, 4),
      coalesce(nullif(v_row->>'created_at', '')::timestamptz, now()),
      coalesce(nullif(v_row->>'updated_at', '')::timestamptz, now())
    ) on conflict do nothing;
    get diagnostics v_row_count = row_count;
    v_inserted := v_inserted + v_row_count;
    v_skipped := v_skipped + (1 - v_row_count);
  end loop;
  v_summary := jsonb_set(v_summary, '{meal_entries}', jsonb_build_object('inserted', v_inserted, 'skipped', v_skipped));

  -- Tier 2: workout_templates -> Tier 3: workout_template_exercises
  -- 17. workout_templates
  v_inserted := 0; v_skipped := 0;
  for v_row in select value from jsonb_array_elements(coalesce(p_payload->'workout_templates', '[]'::jsonb)) loop
    insert into public.workout_templates (
      id, owner_user_id, name, description, created_at, updated_at
    ) values (
      (v_row->>'id')::uuid,
      v_uid,
      v_row->>'name',
      v_row->>'description',
      coalesce(nullif(v_row->>'created_at', '')::timestamptz, now()),
      coalesce(nullif(v_row->>'updated_at', '')::timestamptz, now())
    ) on conflict do nothing;
    get diagnostics v_row_count = row_count;
    v_inserted := v_inserted + v_row_count;
    v_skipped := v_skipped + (1 - v_row_count);
  end loop;
  v_summary := jsonb_set(v_summary, '{workout_templates}', jsonb_build_object('inserted', v_inserted, 'skipped', v_skipped));

  -- 18. workout_template_exercises
  v_inserted := 0; v_skipped := 0;
  for v_row in select value from jsonb_array_elements(coalesce(p_payload->'workout_template_exercises', '[]'::jsonb)) loop
    v_template_id := (v_row->>'template_id')::uuid;
    if not exists (
      select 1 from public.workout_templates t
      where t.id = v_template_id and t.owner_user_id = v_uid
    ) then
      v_skipped := v_skipped + 1;
      continue;
    end if;
    v_exercise_source := v_row->>'exercise_source';
    v_exercise_owner_id := case when v_exercise_source = 'custom' then v_uid else null end;
    insert into public.workout_template_exercises (
      id, owner_user_id, template_id, exercise_id, exercise_source,
      exercise_owner_id, exercise_order, planned_sets, target_repetitions,
      target_weight_kg, target_load_type, target_load_value, target_load_unit,
      target_load_basis, target_rest_seconds, notes, created_at, updated_at
    ) values (
      (v_row->>'id')::uuid,
      v_uid,
      v_template_id,
      v_row->>'exercise_id',
      v_exercise_source,
      v_exercise_owner_id,
      (v_row->>'exercise_order')::integer,
      nullif(v_row->>'planned_sets', '')::integer,
      nullif(v_row->>'target_repetitions', '')::integer,
      nullif(v_row->>'target_weight_kg', '')::numeric(9, 3),
      v_row->>'target_load_type',
      nullif(v_row->>'target_load_value', '')::numeric(9, 3),
      v_row->>'target_load_unit',
      v_row->>'target_load_basis',
      nullif(v_row->>'target_rest_seconds', '')::integer,
      v_row->>'notes',
      coalesce(nullif(v_row->>'created_at', '')::timestamptz, now()),
      coalesce(nullif(v_row->>'updated_at', '')::timestamptz, now())
    ) on conflict do nothing;
    get diagnostics v_row_count = row_count;
    v_inserted := v_inserted + v_row_count;
    v_skipped := v_skipped + (1 - v_row_count);
  end loop;
  v_summary := jsonb_set(v_summary, '{workout_template_exercises}', jsonb_build_object('inserted', v_inserted, 'skipped', v_skipped));

  -- Tier 2/3/4: workout_sessions -> workout_session_exercises -> workout_sets
  -- 19. workout_sessions
  v_inserted := 0; v_skipped := 0;
  for v_row in select value from jsonb_array_elements(coalesce(p_payload->'workout_sessions', '[]'::jsonb)) loop
    v_source_template_id := nullif(v_row->>'source_template_id', '')::uuid;
    if v_source_template_id is not null and not exists (
      select 1 from public.workout_templates t
      where t.id = v_source_template_id and t.owner_user_id = v_uid
    ) then
      v_source_template_id := null;
    end if;
    insert into public.workout_sessions (
      id, owner_user_id, source_template_id, workout_name, started_at,
      completed_at, abandoned_at, status, notes, recorded_duration_seconds,
      is_manual_log, duration_source, created_at, updated_at
    ) values (
      (v_row->>'id')::uuid,
      v_uid,
      v_source_template_id,
      v_row->>'workout_name',
      (v_row->>'started_at')::timestamptz,
      nullif(v_row->>'completed_at', '')::timestamptz,
      nullif(v_row->>'abandoned_at', '')::timestamptz,
      v_row->>'status',
      v_row->>'notes',
      nullif(v_row->>'recorded_duration_seconds', '')::bigint,
      coalesce((v_row->>'is_manual_log')::boolean, false),
      coalesce(v_row->>'duration_source', 'none'),
      coalesce(nullif(v_row->>'created_at', '')::timestamptz, now()),
      coalesce(nullif(v_row->>'updated_at', '')::timestamptz, now())
    ) on conflict do nothing;
    get diagnostics v_row_count = row_count;
    v_inserted := v_inserted + v_row_count;
    v_skipped := v_skipped + (1 - v_row_count);
  end loop;
  v_summary := jsonb_set(v_summary, '{workout_sessions}', jsonb_build_object('inserted', v_inserted, 'skipped', v_skipped));

  -- 20. workout_session_exercises
  v_inserted := 0; v_skipped := 0;
  for v_row in select value from jsonb_array_elements(coalesce(p_payload->'workout_session_exercises', '[]'::jsonb)) loop
    v_session_id := (v_row->>'session_id')::uuid;
    if not exists (
      select 1 from public.workout_sessions s
      where s.id = v_session_id and s.owner_user_id = v_uid
    ) then
      v_skipped := v_skipped + 1;
      continue;
    end if;
    v_exercise_source := v_row->>'exercise_source';
    v_exercise_owner_id := case when v_exercise_source = 'custom' then v_uid else null end;
    insert into public.workout_session_exercises (
      id, owner_user_id, session_id, exercise_id, exercise_source,
      exercise_owner_id, exercise_order, planned_sets, target_repetitions,
      target_weight_kg, target_load_type, target_load_value, target_load_unit,
      target_load_basis, target_rest_seconds, notes, created_at, updated_at
    ) values (
      (v_row->>'id')::uuid,
      v_uid,
      v_session_id,
      v_row->>'exercise_id',
      v_exercise_source,
      v_exercise_owner_id,
      (v_row->>'exercise_order')::integer,
      nullif(v_row->>'planned_sets', '')::integer,
      nullif(v_row->>'target_repetitions', '')::integer,
      nullif(v_row->>'target_weight_kg', '')::numeric(9, 3),
      v_row->>'target_load_type',
      nullif(v_row->>'target_load_value', '')::numeric(9, 3),
      v_row->>'target_load_unit',
      v_row->>'target_load_basis',
      nullif(v_row->>'target_rest_seconds', '')::integer,
      v_row->>'notes',
      coalesce(nullif(v_row->>'created_at', '')::timestamptz, now()),
      coalesce(nullif(v_row->>'updated_at', '')::timestamptz, now())
    ) on conflict do nothing;
    get diagnostics v_row_count = row_count;
    v_inserted := v_inserted + v_row_count;
    v_skipped := v_skipped + (1 - v_row_count);
  end loop;
  v_summary := jsonb_set(v_summary, '{workout_session_exercises}', jsonb_build_object('inserted', v_inserted, 'skipped', v_skipped));

  -- 21. workout_sets
  v_inserted := 0; v_skipped := 0;
  for v_row in select value from jsonb_array_elements(coalesce(p_payload->'workout_sets', '[]'::jsonb)) loop
    v_session_exercise_id := (v_row->>'session_exercise_id')::uuid;
    if not exists (
      select 1 from public.workout_session_exercises e
      where e.id = v_session_exercise_id and e.owner_user_id = v_uid
    ) then
      v_skipped := v_skipped + 1;
      continue;
    end if;
    insert into public.workout_sets (
      id, owner_user_id, session_exercise_id, set_number, repetitions,
      weight_kg, load_type, load_value, load_unit, load_basis,
      is_completed, notes, created_at, updated_at
    ) values (
      (v_row->>'id')::uuid,
      v_uid,
      v_session_exercise_id,
      (v_row->>'set_number')::integer,
      nullif(v_row->>'repetitions', '')::integer,
      nullif(v_row->>'weight_kg', '')::numeric(9, 3),
      v_row->>'load_type',
      nullif(v_row->>'load_value', '')::numeric(9, 3),
      v_row->>'load_unit',
      v_row->>'load_basis',
      coalesce((v_row->>'is_completed')::boolean, false),
      v_row->>'notes',
      coalesce(nullif(v_row->>'created_at', '')::timestamptz, now()),
      coalesce(nullif(v_row->>'updated_at', '')::timestamptz, now())
    ) on conflict do nothing;
    get diagnostics v_row_count = row_count;
    v_inserted := v_inserted + v_row_count;
    v_skipped := v_skipped + (1 - v_row_count);
  end loop;
  v_summary := jsonb_set(v_summary, '{workout_sets}', jsonb_build_object('inserted', v_inserted, 'skipped', v_skipped));

  -- 22. progress_photos (reconstruct server-side Storage path strictly for auth.uid())
  v_inserted := 0; v_skipped := 0;
  for v_row in select value from jsonb_array_elements(coalesce(p_payload->'progress_photos', '[]'::jsonb)) loop
    v_id := (v_row->>'id')::uuid;
    if v_id::text !~ '^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$' then
      raise exception 'Invalid progress photo ID format.' using errcode = '22023';
    end if;
    v_mime := v_row->>'mime_type';
    v_ext := case v_mime
      when 'image/jpeg' then 'jpg'
      when 'image/png' then 'png'
      when 'image/webp' then 'webp'
      else null
    end;
    if v_ext is null then
      raise exception 'Unsupported progress photo MIME type.' using errcode = '22023';
    end if;
    v_storage_path := v_uid::text || '/' || v_id::text || '.' || v_ext;
    insert into public.progress_photos (
      id, owner_user_id, storage_object_path, capture_date, mime_type,
      file_size_bytes, image_width, image_height, note, created_at, updated_at
    ) values (
      v_id,
      v_uid,
      v_storage_path,
      (v_row->>'capture_date')::date,
      v_mime,
      (v_row->>'file_size_bytes')::integer,
      nullif(v_row->>'image_width', '')::integer,
      nullif(v_row->>'image_height', '')::integer,
      v_row->>'note',
      coalesce(nullif(v_row->>'created_at', '')::timestamptz, now()),
      coalesce(nullif(v_row->>'updated_at', '')::timestamptz, now())
    ) on conflict do nothing;
    get diagnostics v_row_count = row_count;
    v_inserted := v_inserted + v_row_count;
    v_skipped := v_skipped + (1 - v_row_count);
  end loop;
  v_summary := jsonb_set(v_summary, '{progress_photos}', jsonb_build_object('inserted', v_inserted, 'skipped', v_skipped));

  return jsonb_build_object(
    'mode', p_mode,
    'categories', v_summary
  );
end;
$$;

revoke all on function public.fittrack_restore_personal_data_v1(jsonb, text)
  from public, anon;
grant execute on function public.fittrack_restore_personal_data_v1(jsonb, text)
  to authenticated;
