-- Additive workout rest-duration override persistence for templates and active
-- workout sessions (Point 14 — Phase 3).
--
-- Source only: review and apply through the normal migration deployment process.
-- No remote database operations are performed by this file.
--
-- Design guarantees:
-- - Additive schema changes only (no dropped columns, no legacy row backfills,
--   no RLS policy modifications, and no table grant widening).
-- - Optional nullable target_rest_seconds (15..600s) on workout_template_exercises
--   and workout_session_exercises; existing rows remain null and fall back to
--   each exercise's defaultRestSeconds in application logic.
-- - Preserves all existing non-cardio checks, canonical mass normalization, and
--   legacy v1/v2 RPC signatures while adding v3 add-session-exercise support.

-- ---------------------------------------------------------------------------
-- 1. Optional target_rest_seconds columns and bounds CHECK constraints
-- ---------------------------------------------------------------------------
alter table public.workout_template_exercises
  add column if not exists target_rest_seconds integer;

do $$ begin
  alter table public.workout_template_exercises
    add constraint workout_template_exercises_target_rest_seconds_check
    check (
      target_rest_seconds is null
      or target_rest_seconds between 15 and 600
    );
exception when duplicate_object then null; end $$;

alter table public.workout_session_exercises
  add column if not exists target_rest_seconds integer;

do $$ begin
  alter table public.workout_session_exercises
    add constraint workout_session_exercises_target_rest_seconds_check
    check (
      target_rest_seconds is null
      or target_rest_seconds between 15 and 600
    );
exception when duplicate_object then null; end $$;

-- ---------------------------------------------------------------------------
-- 2. Template exercise replacement RPC (preserves signature + adds rest field)
-- ---------------------------------------------------------------------------
create or replace function public.fittrack_replace_workout_template_exercises(
  p_template_id uuid,
  p_exercises jsonb
)
returns void
language plpgsql
set search_path = pg_catalog, public
as $$
declare
  current_owner uuid := (select auth.uid());
begin
  if current_owner is null then
    raise insufficient_privilege using message = 'Authentication required.';
  end if;
  if not exists (
    select 1 from public.workout_templates
    where id = p_template_id and owner_user_id = current_owner
  ) then
    raise foreign_key_violation using message = 'Template not found.';
  end if;
  if jsonb_typeof(coalesce(p_exercises, '[]'::jsonb)) <> 'array' then
    raise check_violation using message = 'Exercises must be an array.';
  end if;
  if exists (
    select 1
    from jsonb_to_recordset(coalesce(p_exercises, '[]'::jsonb)) as e(
      exercise_id text, exercise_source text, exercise_owner_id uuid
    )
    where e.exercise_source = 'built_in'
      and public.fittrack_is_builtin_cardio_exercise(e.exercise_id)
  ) then
    raise check_violation using message = 'Cardio exercises cannot be added to strength templates.';
  end if;
  if exists (
    select 1
    from jsonb_to_recordset(coalesce(p_exercises, '[]'::jsonb)) as e(
      exercise_id text, exercise_source text, exercise_owner_id uuid
    )
    where e.exercise_source = 'custom'
      and not exists (
        select 1 from public.custom_exercises c
        where c.id::text = e.exercise_id
          and c.user_id = current_owner
          and e.exercise_owner_id = current_owner
          and c.exercise_type <> 'cardio'
      )
  ) then
    raise check_violation using message = 'Custom exercise is unavailable.';
  end if;
  if exists (
    select 1
    from jsonb_to_recordset(coalesce(p_exercises, '[]'::jsonb)) as e(
      exercise_id text, exercise_source text
    )
    group by e.exercise_id, e.exercise_source
    having count(*) > 1
  ) then
    raise check_violation using message = 'Duplicate template exercise.';
  end if;

  if exists (
    select 1
    from jsonb_to_recordset(coalesce(p_exercises, '[]'::jsonb)) as e(
      target_rest_seconds integer
    )
    where e.target_rest_seconds is not null
      and e.target_rest_seconds not between 15 and 600
  ) then
    raise check_violation using message = 'Invalid template target rest duration.';
  end if;

  if exists (
    select 1
    from jsonb_to_recordset(coalesce(p_exercises, '[]'::jsonb)) as e(
      target_weight_kg numeric,
      target_load_type text,
      target_load_value numeric,
      target_load_unit text,
      target_load_basis text
    )
    where (
      e.target_load_type is null
      and e.target_load_value is null
      and e.target_load_unit is null
      and e.target_load_basis is null
      and e.target_weight_kg is not null
      and (
        e.target_weight_kg < 0
        or e.target_weight_kg > 999999.999
        or e.target_weight_kg::text in ('NaN', 'Infinity', '-Infinity')
      )
    )
    or (
      (
        e.target_load_type is not null
        or e.target_load_value is not null
        or e.target_load_unit is not null
        or e.target_load_basis is not null
      )
      and not (
        (
          e.target_load_type = 'mass'
          and e.target_load_value is not null
          and e.target_load_value >= 0
          and e.target_load_value <= 999999.999
          and e.target_load_value::text not in ('NaN', 'Infinity', '-Infinity')
          and e.target_load_unit in ('kg', 'lb')
          and e.target_load_basis in ('total', 'per_hand')
          and public.fittrack_normalize_mass_kg(
            e.target_load_value, e.target_load_unit, e.target_load_basis
          ) is not null
          and public.fittrack_normalize_mass_kg(
            e.target_load_value, e.target_load_unit, e.target_load_basis
          ) <= 999999.999
          and e.target_weight_kg is not null
          and e.target_weight_kg = public.fittrack_normalize_mass_kg(
            e.target_load_value, e.target_load_unit, e.target_load_basis
          )
        )
        or (
          e.target_load_type = 'plate_count'
          and e.target_load_value is not null
          and e.target_load_value >= 0
          and e.target_load_value <= 999999.999
          and e.target_load_value::text not in ('NaN', 'Infinity', '-Infinity')
          and e.target_load_unit = 'plate'
          and e.target_load_basis = 'not_applicable'
          and e.target_weight_kg is null
        )
        or (
          e.target_load_type = 'resistance_level'
          and e.target_load_value is not null
          and e.target_load_value >= 0
          and e.target_load_value <= 999999.999
          and e.target_load_value::text not in ('NaN', 'Infinity', '-Infinity')
          and e.target_load_unit = 'level'
          and e.target_load_basis = 'not_applicable'
          and e.target_weight_kg is null
        )
        or (
          e.target_load_type = 'bodyweight'
          and e.target_load_value = 0
          and e.target_load_unit = 'none'
          and e.target_load_basis = 'not_applicable'
          and e.target_weight_kg is null
        )
      )
    )
  ) then
    raise check_violation using message = 'Invalid template target load.';
  end if;

  delete from public.workout_template_exercises
  where template_id = p_template_id and owner_user_id = current_owner;

  insert into public.workout_template_exercises (
    owner_user_id, template_id, exercise_id, exercise_source,
    exercise_owner_id, exercise_order, planned_sets,
    target_repetitions, target_weight_kg,
    target_load_type, target_load_value, target_load_unit, target_load_basis,
    target_rest_seconds, notes
  )
  select
    current_owner, p_template_id, e.exercise_id, e.exercise_source,
    e.exercise_owner_id, e.exercise_order, e.planned_sets,
    e.target_repetitions,
    case
      when e.target_load_type = 'mass' then
        public.fittrack_normalize_mass_kg(
          e.target_load_value, e.target_load_unit, e.target_load_basis
        )
      when e.target_load_type is not null then null
      when e.target_weight_kg is not null then round(e.target_weight_kg, 3)
      else null
    end,
    case
      when e.target_load_type is not null then e.target_load_type
      when e.target_weight_kg is not null then 'mass'
      else null
    end,
    case
      when e.target_load_type is not null then round(e.target_load_value, 3)
      when e.target_weight_kg is not null then round(e.target_weight_kg, 3)
      else null
    end,
    case
      when e.target_load_type is not null then e.target_load_unit
      when e.target_weight_kg is not null then 'kg'
      else null
    end,
    case
      when e.target_load_type is not null then e.target_load_basis
      when e.target_weight_kg is not null then 'legacy_unspecified'
      else null
    end,
    e.target_rest_seconds,
    e.notes
  from jsonb_to_recordset(coalesce(p_exercises, '[]'::jsonb)) as e(
    exercise_id text,
    exercise_source text,
    exercise_owner_id uuid,
    exercise_order integer,
    planned_sets integer,
    target_repetitions integer,
    target_weight_kg numeric,
    target_load_type text,
    target_load_value numeric,
    target_load_unit text,
    target_load_basis text,
    target_rest_seconds integer,
    notes text
  );
end;
$$;
revoke all on function public.fittrack_replace_workout_template_exercises(uuid, jsonb) from public, anon;
grant execute on function public.fittrack_replace_workout_template_exercises(uuid, jsonb) to authenticated;

-- ---------------------------------------------------------------------------
-- 3. Start workout session RPC (copies template target_rest_seconds snapshot)
-- ---------------------------------------------------------------------------
create or replace function public.fittrack_start_workout_session(
  p_template_id uuid,
  p_workout_name text
)
returns public.workout_sessions
language plpgsql
set search_path = pg_catalog, public
as $$
declare
  current_owner uuid := (select auth.uid());
  source_template public.workout_templates;
  created public.workout_sessions;
  session_name text;
begin
  if current_owner is null then
    raise insufficient_privilege using message = 'Authentication required.';
  end if;
  if p_template_id is not null then
    select * into source_template from public.workout_templates
    where id = p_template_id and owner_user_id = current_owner for share;
    if not found then
      raise foreign_key_violation using message = 'Template unavailable.';
    end if;
  end if;
  session_name := nullif(btrim(p_workout_name), '');
  if session_name is null then
    session_name := case when p_template_id is null then 'Workout' else source_template.name end;
  end if;
  if char_length(session_name) > 100 then
    raise check_violation using message = 'Invalid workout name.';
  end if;
  if p_template_id is not null and exists (
    select 1 from public.workout_template_exercises e
    where e.template_id = p_template_id and e.owner_user_id = current_owner
      and (
        (e.exercise_source = 'built_in'
          and public.fittrack_is_builtin_cardio_exercise(e.exercise_id))
        or (e.exercise_source = 'custom'
          and not exists (
            select 1 from public.custom_exercises c
            where c.id::text = e.exercise_id
              and c.user_id = current_owner
              and e.exercise_owner_id = current_owner
              and c.exercise_type <> 'cardio'
          ))
      )
  ) then
    raise check_violation using message = 'A template exercise is unavailable.';
  end if;

  insert into public.workout_sessions(owner_user_id, source_template_id, workout_name)
  values (current_owner, p_template_id, session_name)
  returning * into created;

  if p_template_id is not null then
    insert into public.workout_session_exercises(
      owner_user_id, session_id, exercise_id, exercise_source,
      exercise_owner_id, exercise_order, planned_sets,
      target_repetitions, target_weight_kg,
      target_load_type, target_load_value, target_load_unit, target_load_basis,
      target_rest_seconds, notes
    )
    select current_owner, created.id, e.exercise_id, e.exercise_source,
      e.exercise_owner_id, e.exercise_order, e.planned_sets,
      e.target_repetitions,
      case
        when e.target_load_type = 'mass'
             and e.target_load_basis in ('total', 'per_hand') then
          public.fittrack_normalize_mass_kg(
            e.target_load_value, e.target_load_unit, e.target_load_basis
          )
        when e.target_load_type = 'mass' then e.target_weight_kg
        else null
      end,
      e.target_load_type, e.target_load_value, e.target_load_unit, e.target_load_basis,
      e.target_rest_seconds, e.notes
    from public.workout_template_exercises e
    where e.template_id = p_template_id and e.owner_user_id = current_owner
    order by e.exercise_order;
  end if;
  return created;
end;
$$;
revoke all on function public.fittrack_start_workout_session(uuid, text) from public, anon;
grant execute on function public.fittrack_start_workout_session(uuid, text) to authenticated;

-- ---------------------------------------------------------------------------
-- 4. Add active session exercise RPC v3 (preserves v1/v2 + adds rest override)
-- ---------------------------------------------------------------------------
create or replace function public.fittrack_add_workout_session_exercise_v3(
  p_session_id uuid,
  p_exercise_id text,
  p_exercise_source text,
  p_exercise_owner_id uuid,
  p_planned_sets integer,
  p_target_repetitions integer,
  p_target_weight_kg numeric,
  p_target_load_type text,
  p_target_load_value numeric,
  p_target_load_unit text,
  p_target_load_basis text,
  p_notes text,
  p_target_rest_seconds integer default null
)
returns public.workout_session_exercises
language plpgsql
set search_path = pg_catalog, public
as $$
declare
  current_owner uuid := (select auth.uid());
  session_row public.workout_sessions;
  created public.workout_session_exercises;
  next_order integer;
  expected_target_weight_kg numeric;
  stored_target_load_value numeric;
begin
  if current_owner is null then raise insufficient_privilege using message = 'Authentication required.'; end if;
  select * into session_row from public.workout_sessions
    where id = p_session_id and owner_user_id = current_owner for update;
  if not found or session_row.status <> 'unfinished' then
    raise insufficient_privilege using message = 'Active workout unavailable.';
  end if;
  if p_planned_sets < 1
     or (p_target_repetitions is not null and p_target_repetitions < 1)
     or (p_target_rest_seconds is not null and p_target_rest_seconds not between 15 and 600) then
    raise check_violation using message = 'Invalid exercise targets.';
  end if;

  if p_target_load_type is null
     and p_target_load_value is null
     and p_target_load_unit is null
     and p_target_load_basis is null
     and p_target_weight_kg is null then
    expected_target_weight_kg := null;
    stored_target_load_value := null;
  elsif p_target_load_type = 'mass' then
    if p_target_load_value is null
       or p_target_load_value < 0
       or p_target_load_value > 999999.999
       or p_target_load_value::text in ('NaN', 'Infinity', '-Infinity')
       or p_target_load_unit not in ('kg', 'lb')
       or p_target_load_basis not in ('total', 'per_hand') then
      raise check_violation using message = 'Invalid exercise target load.';
    end if;
    expected_target_weight_kg := public.fittrack_normalize_mass_kg(
      p_target_load_value, p_target_load_unit, p_target_load_basis
    );
    if expected_target_weight_kg is null
       or expected_target_weight_kg > 999999.999
       or p_target_weight_kg is null
       or p_target_weight_kg is distinct from expected_target_weight_kg then
      raise check_violation using message = 'Invalid exercise target load.';
    end if;
    stored_target_load_value := round(p_target_load_value, 3);
  elsif p_target_load_type = 'plate_count'
     and p_target_load_value is not null
     and p_target_load_value >= 0
     and p_target_load_value <= 999999.999
     and p_target_load_value::text not in ('NaN', 'Infinity', '-Infinity')
     and p_target_load_unit = 'plate'
     and p_target_load_basis = 'not_applicable'
     and p_target_weight_kg is null then
    expected_target_weight_kg := null;
    stored_target_load_value := round(p_target_load_value, 3);
  elsif p_target_load_type = 'resistance_level'
     and p_target_load_value is not null
     and p_target_load_value >= 0
     and p_target_load_value <= 999999.999
     and p_target_load_value::text not in ('NaN', 'Infinity', '-Infinity')
     and p_target_load_unit = 'level'
     and p_target_load_basis = 'not_applicable'
     and p_target_weight_kg is null then
    expected_target_weight_kg := null;
    stored_target_load_value := round(p_target_load_value, 3);
  elsif p_target_load_type = 'bodyweight'
     and p_target_load_value = 0
     and p_target_load_unit = 'none'
     and p_target_load_basis = 'not_applicable'
     and p_target_weight_kg is null then
    expected_target_weight_kg := null;
    stored_target_load_value := 0;
  else
    raise check_violation using message = 'Invalid exercise target load.';
  end if;

  if p_exercise_source = 'custom' then
    if p_exercise_owner_id <> current_owner or not exists (
      select 1 from public.custom_exercises c
       where c.id::text = p_exercise_id
         and c.user_id = current_owner
         and c.exercise_type <> 'cardio'
    ) then raise check_violation using message = 'Custom exercise unavailable.'; end if;
  elsif p_exercise_source <> 'built_in' or p_exercise_owner_id is not null
     or p_exercise_id !~ '^[a-z0-9]+(_[a-z0-9]+)*$'
     or public.fittrack_is_builtin_cardio_exercise(p_exercise_id) then
    raise check_violation using message = 'Invalid exercise reference.';
  end if;
  if exists (select 1 from public.workout_session_exercises
    where session_id = p_session_id and owner_user_id = current_owner
      and exercise_source = p_exercise_source and exercise_id = p_exercise_id) then
    raise unique_violation using message = 'Exercise already exists in workout.';
  end if;
  select coalesce(max(exercise_order), 0) + 1 into next_order
    from public.workout_session_exercises where session_id = p_session_id and owner_user_id = current_owner;
  insert into public.workout_session_exercises(
    owner_user_id, session_id, exercise_id, exercise_source, exercise_owner_id,
    exercise_order, planned_sets, target_repetitions, target_weight_kg,
    target_load_type, target_load_value, target_load_unit, target_load_basis,
    target_rest_seconds, notes
  ) values (
    current_owner, p_session_id, p_exercise_id, p_exercise_source, p_exercise_owner_id,
    next_order, p_planned_sets, p_target_repetitions, expected_target_weight_kg,
    p_target_load_type, stored_target_load_value, p_target_load_unit, p_target_load_basis,
    p_target_rest_seconds, p_notes
  ) returning * into created;
  return created;
end;
$$;
revoke all on function public.fittrack_add_workout_session_exercise_v3(uuid, text, text, uuid, integer, integer, numeric, text, numeric, text, text, text, integer) from public, anon;
grant execute on function public.fittrack_add_workout_session_exercise_v3(uuid, text, text, uuid, integer, integer, numeric, text, numeric, text, text, text, integer) to authenticated;
