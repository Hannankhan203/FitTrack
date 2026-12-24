-- Additive release-validation backend hardening migration.
-- Source only: review and apply through the normal migration deployment process
-- ONLY after verifying migration history (001-023) on the target database.
--
-- IMPORTANT HISTORICAL NOTE (FT11-SQL-01):
-- Historical migration 202612140016_authenticated_table_privilege_hardening.sql
-- contains conflicting GRANT DELETE statements (lines 180, 182, 184) that cause
-- its own $postcondition$ block to abort on a fresh replay. Do NOT assume this
-- later additive migration makes migration 016 executable on a clean database;
-- verify whether 016 is already recorded as applied before running this file.
--
-- Addresses:
-- 1. FT11-SQL-01: Restore intended DELETE=false privilege contract on
--    nutrition_daily_goals, hydration_daily_goals, and weight_goals, with
--    explicit postcondition assertions.
-- 2. FT09-SQL-01: Add explicit public.fittrack_account_deletion_in_progress()
--    freeze guards to all five SECURITY DEFINER manual workout RPCs, and
--    revoke unnecessary authenticated EXECUTE grants from superseded v1 manual
--    logging RPCs (lib/ exclusively invokes the _v2 manual logging RPCs).
-- 3. FT09-SQL-02: Enforce c.exercise_type <> 'cardio' for custom exercises and
--    reject the 4 known built-in cardio IDs (synced with migration 020 and
--    lib/features/workouts/data/exercise_catalog.dart) across strength
--    template, session, and manual logging RPCs.

-- ---------------------------------------------------------------------------
-- 1. FT11-SQL-01: Restore daily-goal table privilege contract
-- ---------------------------------------------------------------------------
revoke delete on table public.nutrition_daily_goals from authenticated;
revoke delete on table public.hydration_daily_goals from authenticated;
revoke delete on table public.weight_goals from authenticated;

grant select, insert, update on table public.nutrition_daily_goals to authenticated;
grant select, insert, update on table public.hydration_daily_goals to authenticated;
grant select, insert, update on table public.weight_goals to authenticated;

do $goal_privilege_postcondition$
declare
  table_name text;
  table_oid oid;
  privilege_name text;
  expected_privilege boolean;
  actual_privilege boolean;
  goal_tables text[] := array[
    'nutrition_daily_goals', 'hydration_daily_goals', 'weight_goals'
  ];
begin
  foreach table_name in array goal_tables loop
    table_oid := to_regclass(format('public.%I', table_name));
    if table_oid is null then
      raise exception 'Goal privilege postcondition cannot find public.%', table_name;
    end if;

    foreach privilege_name in array array['SELECT', 'INSERT', 'UPDATE', 'DELETE'] loop
      expected_privilege := privilege_name <> 'DELETE';
      actual_privilege := has_table_privilege(
        'authenticated', table_oid, privilege_name
      );
      if actual_privilege is distinct from expected_privilege then
        raise exception 'Effective authenticated % privilege mismatch on public.%: expected %, got %',
          privilege_name, table_name, expected_privilege, actual_privilege;
      end if;
    end loop;

    foreach privilege_name in array array['SELECT', 'INSERT', 'UPDATE', 'DELETE'] loop
      if has_table_privilege('anon', table_oid, privilege_name) then
        raise exception 'Effective anon % privilege remains on public.%',
          privilege_name, table_name;
      end if;
    end loop;
  end loop;
end
$goal_privilege_postcondition$;

-- ---------------------------------------------------------------------------
-- 2. FT09-SQL-02 helper: built-in cardio IDs (sync with migration 020 &
--    lib/features/workouts/data/exercise_catalog.dart lines 682-730)
-- ---------------------------------------------------------------------------
create or replace function public.fittrack_is_builtin_cardio_exercise(
  p_exercise_id text
)
returns boolean
language sql
immutable
strict
set search_path = pg_catalog
as $$
  select p_exercise_id in (
    'treadmill_brisk_walk',
    'stationary_bike',
    'rowing_machine',
    'jump_rope'
  );
$$;
revoke all on function public.fittrack_is_builtin_cardio_exercise(text) from public, anon;
grant execute on function public.fittrack_is_builtin_cardio_exercise(text) to authenticated;

-- ---------------------------------------------------------------------------
-- 3. FT09-SQL-01: Freeze guards on all 5 SECURITY DEFINER manual workout RPCs
--    (plus non-cardio checks; v1 manual RPC grants revoked from authenticated)
-- ---------------------------------------------------------------------------
create or replace function public.fittrack_log_manual_strength_exercise(
  p_exercise_id text,
  p_exercise_source text,
  p_exercise_owner_id uuid,
  p_exercise_name text,
  p_recorded_duration_seconds bigint,
  p_sets jsonb
)
returns public.workout_sessions
language plpgsql
security definer
set search_path = pg_catalog, public, auth
as $$
declare
  current_owner uuid := (select auth.uid());
  created_session public.workout_sessions;
  created_exercise public.workout_session_exercises;
  set_count integer;
begin
  if current_owner is null then
    raise insufficient_privilege using message = 'Authentication required.';
  end if;
  if public.fittrack_account_deletion_in_progress() then
    raise insufficient_privilege using message = 'Account deletion is in progress.';
  end if;
  if p_exercise_name is null or p_exercise_name <> btrim(p_exercise_name)
     or char_length(p_exercise_name) not between 1 and 100
     or (p_recorded_duration_seconds is not null and
         p_recorded_duration_seconds not between 1 and 9007199254740991)
     or p_exercise_id is null
     or p_sets is null
     or jsonb_typeof(p_sets) <> 'array' then
    raise check_violation using message = 'Invalid manual exercise values.';
  end if;

  if p_exercise_source = 'built_in' then
    if p_exercise_owner_id is not null
       or p_exercise_id !~ '^[a-z0-9]+(_[a-z0-9]+)*$'
       or public.fittrack_is_builtin_cardio_exercise(p_exercise_id) then
      raise check_violation using message = 'Invalid exercise reference.';
    end if;
  elsif p_exercise_source = 'custom' then
    if p_exercise_owner_id is distinct from current_owner
       or not exists (
         select 1 from public.custom_exercises c
         where c.id::text = p_exercise_id
           and c.user_id = current_owner
           and c.exercise_type <> 'cardio'
       ) then
      raise insufficient_privilege using message = 'Exercise unavailable.';
    end if;
  else
    raise check_violation using message = 'Invalid exercise source.';
  end if;

  select jsonb_array_length(p_sets) into set_count;
  if set_count not between 1 and 100 then
    raise check_violation using message = 'Invalid set count.';
  end if;
  if exists (
    select 1
    from jsonb_to_recordset(p_sets) as s(
      set_number integer, repetitions integer, weight_kg numeric,
      is_completed boolean, notes text
    )
    where s.set_number is null or s.set_number < 1 or s.set_number > set_count
       or s.repetitions is null or s.repetitions < 1
       or s.weight_kg is null or s.weight_kg < 0
       or s.weight_kg > 999999.999
       or s.weight_kg::text in ('NaN', 'Infinity', '-Infinity')
       or s.is_completed is distinct from true
       or (s.notes is not null and char_length(s.notes) > 1000)
  ) or (
    select count(*) from jsonb_to_recordset(p_sets) as s(set_number integer)
  ) <> set_count or (
    select count(distinct s.set_number)
    from jsonb_to_recordset(p_sets) as s(set_number integer)
  ) <> set_count then
    raise check_violation using message = 'Invalid manual exercise sets.';
  end if;

  insert into public.workout_sessions (
    owner_user_id, workout_name, started_at, completed_at, status,
    recorded_duration_seconds, duration_source, is_manual_log
  ) values (
    current_owner, p_exercise_name, now(), now(), 'completed',
    p_recorded_duration_seconds,
    case when p_recorded_duration_seconds is null then 'none' else 'user_entered' end,
    true
  ) returning * into created_session;

  insert into public.workout_session_exercises (
    owner_user_id, session_id, exercise_id, exercise_source,
    exercise_owner_id, exercise_order, planned_sets
  ) values (
    current_owner, created_session.id, p_exercise_id, p_exercise_source,
    p_exercise_owner_id, 1, set_count
  ) returning * into created_exercise;

  insert into public.workout_sets (
    owner_user_id, session_exercise_id, set_number, repetitions,
    weight_kg, load_type, load_value, load_unit, load_basis,
    is_completed, notes
  )
  select current_owner, created_exercise.id, s.set_number, s.repetitions,
         round(s.weight_kg, 3), 'mass', round(s.weight_kg, 3), 'kg', 'legacy_unspecified',
         true, s.notes
  from jsonb_to_recordset(p_sets) as s(
    set_number integer, repetitions integer, weight_kg numeric,
    is_completed boolean, notes text
  )
  order by s.set_number;

  return created_session;
end;
$$;
-- Superseded by fittrack_log_manual_strength_exercise_v2 (Dart client uses v2 only).
revoke all on function public.fittrack_log_manual_strength_exercise(
  text, text, uuid, text, bigint, jsonb
) from public, anon, authenticated;

create or replace function public.fittrack_delete_manual_strength_exercise(
  p_session_id uuid
)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public, auth
as $$
declare
  current_owner uuid := (select auth.uid());
  deleted_count integer;
begin
  if current_owner is null then
    raise insufficient_privilege using message = 'Authentication required.';
  end if;
  if public.fittrack_account_deletion_in_progress() then
    raise insufficient_privilege using message = 'Account deletion is in progress.';
  end if;
  delete from public.workout_sessions
   where id = p_session_id
     and owner_user_id = current_owner
     and status = 'completed'
     and is_manual_log;
  get diagnostics deleted_count = row_count;
  if deleted_count <> 1 then
    raise insufficient_privilege using message = 'Manual exercise unavailable.';
  end if;
end;
$$;
revoke all on function public.fittrack_delete_manual_strength_exercise(uuid)
  from public, anon;
grant execute on function public.fittrack_delete_manual_strength_exercise(uuid)
  to authenticated;

create or replace function public.fittrack_log_manual_strength_template(
  p_template_id uuid,
  p_exercises jsonb,
  p_recorded_duration_seconds bigint
)
returns public.workout_sessions
language plpgsql
security definer
set search_path = pg_catalog, public, auth
as $$
declare
  current_owner uuid := (select auth.uid());
  template_name text;
  template_exercise_count integer;
  exercise_input record;
  set_count integer;
  created_session public.workout_sessions;
  created_exercise public.workout_session_exercises;
begin
  if current_owner is null then
    raise insufficient_privilege using message = 'Authentication required.';
  end if;
  if public.fittrack_account_deletion_in_progress() then
    raise insufficient_privilege using message = 'Account deletion is in progress.';
  end if;
  if p_template_id is null or p_exercises is null
     or jsonb_typeof(p_exercises) <> 'array'
     or (p_recorded_duration_seconds is not null and
         p_recorded_duration_seconds not between 1 and 9007199254740991) then
    raise check_violation using message = 'Invalid manual template values.';
  end if;

  select t.name into template_name
    from public.workout_templates t
   where t.id = p_template_id and t.owner_user_id = current_owner
   for share;
  if not found then
    raise insufficient_privilege using message = 'Template unavailable.';
  end if;

  select count(*) into template_exercise_count
    from public.workout_template_exercises e
   where e.template_id = p_template_id and e.owner_user_id = current_owner;
  if template_exercise_count < 1 or template_exercise_count <>
       jsonb_array_length(p_exercises)
     or (select count(distinct x.exercise_order)
           from jsonb_to_recordset(p_exercises) as x(exercise_order integer))
          <> template_exercise_count then
    raise check_violation using message = 'Template exercises changed.';
  end if;

  for exercise_input in
    select *
      from jsonb_to_recordset(p_exercises) as x(
        exercise_order integer,
        exercise_id text,
        exercise_source text,
        exercise_owner_id uuid,
        sets jsonb
      )
     order by exercise_order
  loop
    if exercise_input.exercise_order is null
       or exercise_input.exercise_order < 1
       or exercise_input.sets is null
       or jsonb_typeof(exercise_input.sets) <> 'array'
       or not exists (
         select 1
           from public.workout_template_exercises planned
          where planned.template_id = p_template_id
            and planned.owner_user_id = current_owner
            and planned.exercise_order = exercise_input.exercise_order
            and planned.exercise_id = exercise_input.exercise_id
            and planned.exercise_source = exercise_input.exercise_source
            and planned.exercise_owner_id is not distinct from
                exercise_input.exercise_owner_id
       ) then
      raise check_violation using message = 'Submitted exercises do not match the selected template.';
    end if;

    if exercise_input.exercise_source = 'built_in' then
      if exercise_input.exercise_owner_id is not null
         or exercise_input.exercise_id !~ '^[a-z0-9]+(_[a-z0-9]+)*$'
         or public.fittrack_is_builtin_cardio_exercise(exercise_input.exercise_id) then
        raise check_violation using message = 'Invalid built-in exercise reference.';
      end if;
    elsif exercise_input.exercise_source = 'custom' then
      if exercise_input.exercise_owner_id is distinct from current_owner
         or not exists (
           select 1 from public.custom_exercises c
            where c.id::text = exercise_input.exercise_id
              and c.user_id = current_owner
              and c.exercise_type <> 'cardio'
         ) then
        raise insufficient_privilege using message = 'Exercise unavailable.';
      end if;
    else
      raise check_violation using message = 'Invalid exercise source.';
    end if;

    set_count := jsonb_array_length(exercise_input.sets);
    if set_count < 1 or set_count > 100
       or exists (
         select 1
           from jsonb_to_recordset(exercise_input.sets) as s(
             set_number integer,
             repetitions integer,
             weight_kg numeric,
             is_completed boolean
           )
          where s.set_number is null
             or s.set_number < 1 or s.set_number > set_count
             or s.repetitions is null or s.repetitions < 1
             or s.weight_kg is null or s.weight_kg < 0
             or s.weight_kg > 999999.999
             or s.weight_kg::text in ('NaN', 'Infinity', '-Infinity')
             or s.is_completed is distinct from true
       )
       or (select count(*) from jsonb_to_recordset(exercise_input.sets) as s(set_number integer)) <> set_count
       or (select count(distinct s.set_number)
             from jsonb_to_recordset(exercise_input.sets) as s(set_number integer)) <> set_count then
      raise check_violation using message = 'Invalid completed exercise sets.';
    end if;
  end loop;

  insert into public.workout_sessions (
    owner_user_id, source_template_id, workout_name, started_at, completed_at,
    status, recorded_duration_seconds, duration_source, is_manual_log
  ) values (
    current_owner, p_template_id, template_name, now(), now(), 'completed',
    p_recorded_duration_seconds,
    case when p_recorded_duration_seconds is null then 'none' else 'user_entered' end,
    true
  ) returning * into created_session;

  for exercise_input in
    select *
      from jsonb_to_recordset(p_exercises) as x(
        exercise_order integer,
        exercise_id text,
        exercise_source text,
        exercise_owner_id uuid,
        sets jsonb
      )
     order by exercise_order
  loop
    set_count := jsonb_array_length(exercise_input.sets);
    insert into public.workout_session_exercises (
      owner_user_id, session_id, exercise_id, exercise_source,
      exercise_owner_id, exercise_order, planned_sets,
      target_repetitions, target_weight_kg, notes
    ) values (
      current_owner, created_session.id, exercise_input.exercise_id,
      exercise_input.exercise_source, exercise_input.exercise_owner_id,
      exercise_input.exercise_order, set_count, null, null, null
    ) returning * into created_exercise;

    insert into public.workout_sets (
      owner_user_id, session_exercise_id, set_number, repetitions,
      weight_kg, load_type, load_value, load_unit, load_basis,
      is_completed
    )
    select current_owner, created_exercise.id, s.set_number, s.repetitions,
           round(s.weight_kg, 3), 'mass', round(s.weight_kg, 3), 'kg', 'legacy_unspecified',
           true
      from jsonb_to_recordset(exercise_input.sets) as s(
        set_number integer,
        repetitions integer,
        weight_kg numeric,
        is_completed boolean
      )
     order by s.set_number;
  end loop;

  return created_session;
end;
$$;
-- Superseded by fittrack_log_manual_strength_template_v2 (Dart client uses v2 only).
revoke all on function public.fittrack_log_manual_strength_template(
  uuid, jsonb, bigint
) from public, anon, authenticated;

create or replace function public.fittrack_log_manual_strength_exercise_v2(
  p_exercise_id text,
  p_exercise_source text,
  p_exercise_owner_id uuid,
  p_exercise_name text,
  p_recorded_duration_seconds bigint,
  p_duration_source text,
  p_sets jsonb
)
returns public.workout_sessions
language plpgsql
security definer
set search_path = pg_catalog, public, auth
as $$
declare
  current_owner uuid := (select auth.uid());
  created_session public.workout_sessions;
  created_exercise public.workout_session_exercises;
  set_count integer;
  normalized_source text := coalesce(p_duration_source, 'none');
begin
  if current_owner is null then
    raise insufficient_privilege using message = 'Authentication required.';
  end if;
  if public.fittrack_account_deletion_in_progress() then
    raise insufficient_privilege using message = 'Account deletion is in progress.';
  end if;
  if p_exercise_name is null or p_exercise_name <> btrim(p_exercise_name)
     or char_length(p_exercise_name) not between 1 and 100
     or p_exercise_id is null
     or p_sets is null
     or jsonb_typeof(p_sets) <> 'array' then
    raise check_violation using message = 'Invalid manual exercise values.';
  end if;

  if not (
    (normalized_source = 'none' and p_recorded_duration_seconds is null)
    or (
      normalized_source in ('user_entered', 'estimated')
      and p_recorded_duration_seconds is not null
      and p_recorded_duration_seconds between 1 and 9007199254740991
    )
  ) then
    raise check_violation using message = 'Invalid manual duration provenance.';
  end if;

  if p_exercise_source = 'built_in' then
    if p_exercise_owner_id is not null
       or p_exercise_id !~ '^[a-z0-9]+(_[a-z0-9]+)*$'
       or public.fittrack_is_builtin_cardio_exercise(p_exercise_id) then
      raise check_violation using message = 'Invalid exercise reference.';
    end if;
  elsif p_exercise_source = 'custom' then
    if p_exercise_owner_id is distinct from current_owner
       or not exists (
         select 1 from public.custom_exercises c
         where c.id::text = p_exercise_id
           and c.user_id = current_owner
           and c.exercise_type <> 'cardio'
       ) then
      raise insufficient_privilege using message = 'Exercise unavailable.';
    end if;
  else
    raise check_violation using message = 'Invalid exercise source.';
  end if;

  select jsonb_array_length(p_sets) into set_count;
  if set_count not between 1 and 100 then
    raise check_violation using message = 'Invalid set count.';
  end if;
  if exists (
    select 1
    from jsonb_to_recordset(p_sets) as s(
      set_number integer,
      repetitions integer,
      weight_kg numeric,
      load_type text,
      load_value numeric,
      load_unit text,
      load_basis text,
      is_completed boolean,
      notes text
    )
    where s.set_number is null or s.set_number < 1 or s.set_number > set_count
       or s.repetitions is null or s.repetitions < 1
       or s.is_completed is distinct from true
       or (s.notes is not null and char_length(s.notes) > 1000)
       or not (
         (
           s.load_type = 'mass'
           and s.load_value is not null
           and s.load_value >= 0
           and s.load_value <= 999999.999
           and s.load_value::text not in ('NaN', 'Infinity', '-Infinity')
           and s.load_unit in ('kg', 'lb')
           and s.load_basis in ('total', 'per_hand')
           and public.fittrack_normalize_mass_kg(
             s.load_value, s.load_unit, s.load_basis
           ) is not null
           and public.fittrack_normalize_mass_kg(
             s.load_value, s.load_unit, s.load_basis
           ) <= 999999.999
           and s.weight_kg is not null
           and s.weight_kg = public.fittrack_normalize_mass_kg(
             s.load_value, s.load_unit, s.load_basis
           )
         )
         or (
           s.load_type = 'plate_count'
           and s.load_value is not null
           and s.load_value >= 0
           and s.load_value <= 999999.999
           and s.load_value::text not in ('NaN', 'Infinity', '-Infinity')
           and s.load_unit = 'plate'
           and s.load_basis = 'not_applicable'
           and s.weight_kg is null
         )
         or (
           s.load_type = 'resistance_level'
           and s.load_value is not null
           and s.load_value >= 0
           and s.load_value <= 999999.999
           and s.load_value::text not in ('NaN', 'Infinity', '-Infinity')
           and s.load_unit = 'level'
           and s.load_basis = 'not_applicable'
           and s.weight_kg is null
         )
         or (
           s.load_type = 'bodyweight'
           and s.load_value = 0
           and s.load_unit = 'none'
           and s.load_basis = 'not_applicable'
           and s.weight_kg is null
         )
       )
  ) or (
    select count(*) from jsonb_to_recordset(p_sets) as s(set_number integer)
  ) <> set_count or (
    select count(distinct s.set_number)
    from jsonb_to_recordset(p_sets) as s(set_number integer)
  ) <> set_count then
    raise check_violation using message = 'Invalid manual exercise sets.';
  end if;

  insert into public.workout_sessions (
    owner_user_id, workout_name, started_at, completed_at, status,
    recorded_duration_seconds, duration_source, is_manual_log
  ) values (
    current_owner, p_exercise_name, now(), now(), 'completed',
    p_recorded_duration_seconds, normalized_source, true
  ) returning * into created_session;

  insert into public.workout_session_exercises (
    owner_user_id, session_id, exercise_id, exercise_source,
    exercise_owner_id, exercise_order, planned_sets
  ) values (
    current_owner, created_session.id, p_exercise_id, p_exercise_source,
    p_exercise_owner_id, 1, set_count
  ) returning * into created_exercise;

  insert into public.workout_sets (
    owner_user_id, session_exercise_id, set_number, repetitions,
    weight_kg, load_type, load_value, load_unit, load_basis,
    is_completed, notes
  )
  select current_owner,
         created_exercise.id,
         s.set_number,
         s.repetitions,
         case
           when s.load_type = 'mass' then
             public.fittrack_normalize_mass_kg(
               s.load_value, s.load_unit, s.load_basis
             )
           else null
         end,
         s.load_type,
         round(s.load_value, 3),
         s.load_unit,
         s.load_basis,
         true,
         s.notes
  from jsonb_to_recordset(p_sets) as s(
    set_number integer,
    repetitions integer,
    weight_kg numeric,
    load_type text,
    load_value numeric,
    load_unit text,
    load_basis text,
    is_completed boolean,
    notes text
  )
  order by s.set_number;

  return created_session;
end;
$$;
revoke all on function public.fittrack_log_manual_strength_exercise_v2(
  text, text, uuid, text, bigint, text, jsonb
) from public, anon;
grant execute on function public.fittrack_log_manual_strength_exercise_v2(
  text, text, uuid, text, bigint, text, jsonb
) to authenticated;

create or replace function public.fittrack_log_manual_strength_template_v2(
  p_template_id uuid,
  p_exercises jsonb,
  p_recorded_duration_seconds bigint,
  p_duration_source text
)
returns public.workout_sessions
language plpgsql
security definer
set search_path = pg_catalog, public, auth
as $$
declare
  current_owner uuid := (select auth.uid());
  template_name text;
  template_exercise_count integer;
  exercise_input record;
  set_count integer;
  created_session public.workout_sessions;
  created_exercise public.workout_session_exercises;
  normalized_source text := coalesce(p_duration_source, 'none');
begin
  if current_owner is null then
    raise insufficient_privilege using message = 'Authentication required.';
  end if;
  if public.fittrack_account_deletion_in_progress() then
    raise insufficient_privilege using message = 'Account deletion is in progress.';
  end if;
  if p_template_id is null or p_exercises is null
     or jsonb_typeof(p_exercises) <> 'array' then
    raise check_violation using message = 'Invalid manual template values.';
  end if;

  if not (
    (normalized_source = 'none' and p_recorded_duration_seconds is null)
    or (
      normalized_source in ('user_entered', 'estimated')
      and p_recorded_duration_seconds is not null
      and p_recorded_duration_seconds between 1 and 9007199254740991
    )
  ) then
    raise check_violation using message = 'Invalid manual template duration provenance.';
  end if;

  select t.name into template_name
    from public.workout_templates t
   where t.id = p_template_id and t.owner_user_id = current_owner
   for share;
  if not found then
    raise insufficient_privilege using message = 'Template unavailable.';
  end if;

  select count(*) into template_exercise_count
    from public.workout_template_exercises e
   where e.template_id = p_template_id and e.owner_user_id = current_owner;
  if template_exercise_count < 1 or template_exercise_count <>
       jsonb_array_length(p_exercises)
     or (select count(distinct x.exercise_order)
           from jsonb_to_recordset(p_exercises) as x(exercise_order integer))
          <> template_exercise_count then
    raise check_violation using message = 'Template exercises changed.';
  end if;

  for exercise_input in
    select *
      from jsonb_to_recordset(p_exercises) as x(
        exercise_order integer,
        exercise_id text,
        exercise_source text,
        exercise_owner_id uuid,
        sets jsonb
      )
     order by exercise_order
  loop
    if exercise_input.exercise_order is null
       or exercise_input.exercise_order < 1
       or exercise_input.sets is null
       or jsonb_typeof(exercise_input.sets) <> 'array'
       or not exists (
         select 1
           from public.workout_template_exercises planned
          where planned.template_id = p_template_id
            and planned.owner_user_id = current_owner
            and planned.exercise_order = exercise_input.exercise_order
            and planned.exercise_id = exercise_input.exercise_id
            and planned.exercise_source = exercise_input.exercise_source
            and planned.exercise_owner_id is not distinct from
                exercise_input.exercise_owner_id
       ) then
      raise check_violation using message = 'Submitted exercises do not match the selected template.';
    end if;

    if exercise_input.exercise_source = 'built_in' then
      if exercise_input.exercise_owner_id is not null
         or exercise_input.exercise_id !~ '^[a-z0-9]+(_[a-z0-9]+)*$'
         or public.fittrack_is_builtin_cardio_exercise(exercise_input.exercise_id) then
        raise check_violation using message = 'Invalid built-in exercise reference.';
      end if;
    elsif exercise_input.exercise_source = 'custom' then
      if exercise_input.exercise_owner_id is distinct from current_owner
         or not exists (
           select 1 from public.custom_exercises c
            where c.id::text = exercise_input.exercise_id
              and c.user_id = current_owner
              and c.exercise_type <> 'cardio'
         ) then
        raise insufficient_privilege using message = 'Exercise unavailable.';
      end if;
    else
      raise check_violation using message = 'Invalid exercise source.';
    end if;

    set_count := jsonb_array_length(exercise_input.sets);
    if set_count < 1 or set_count > 100
       or exists (
         select 1
           from jsonb_to_recordset(exercise_input.sets) as s(
             set_number integer,
             repetitions integer,
             weight_kg numeric,
             load_type text,
             load_value numeric,
             load_unit text,
             load_basis text,
             is_completed boolean,
             notes text
           )
          where s.set_number is null
             or s.set_number < 1 or s.set_number > set_count
             or s.repetitions is null or s.repetitions < 1
             or s.is_completed is distinct from true
             or (s.notes is not null and char_length(s.notes) > 1000)
             or not (
               (
                 s.load_type = 'mass'
                 and s.load_value is not null
                 and s.load_value >= 0
                 and s.load_value <= 999999.999
                 and s.load_value::text not in ('NaN', 'Infinity', '-Infinity')
                 and s.load_unit in ('kg', 'lb')
                 and s.load_basis in ('total', 'per_hand')
                 and public.fittrack_normalize_mass_kg(
                   s.load_value, s.load_unit, s.load_basis
                 ) is not null
                 and public.fittrack_normalize_mass_kg(
                   s.load_value, s.load_unit, s.load_basis
                 ) <= 999999.999
                 and s.weight_kg is not null
                 and s.weight_kg = public.fittrack_normalize_mass_kg(
                   s.load_value, s.load_unit, s.load_basis
                 )
               )
               or (
                 s.load_type = 'plate_count'
                 and s.load_value is not null
                 and s.load_value >= 0
                 and s.load_value <= 999999.999
                 and s.load_value::text not in ('NaN', 'Infinity', '-Infinity')
                 and s.load_unit = 'plate'
                 and s.load_basis = 'not_applicable'
                 and s.weight_kg is null
               )
               or (
                 s.load_type = 'resistance_level'
                 and s.load_value is not null
                 and s.load_value >= 0
                 and s.load_value <= 999999.999
                 and s.load_value::text not in ('NaN', 'Infinity', '-Infinity')
                 and s.load_unit = 'level'
                 and s.load_basis = 'not_applicable'
                 and s.weight_kg is null
               )
               or (
                 s.load_type = 'bodyweight'
                 and s.load_value = 0
                 and s.load_unit = 'none'
                 and s.load_basis = 'not_applicable'
                 and s.weight_kg is null
               )
             )
       )
       or (select count(*) from jsonb_to_recordset(exercise_input.sets) as s(set_number integer)) <> set_count
       or (select count(distinct s.set_number)
             from jsonb_to_recordset(exercise_input.sets) as s(set_number integer)) <> set_count then
      raise check_violation using message = 'Invalid completed exercise sets.';
    end if;
  end loop;

  insert into public.workout_sessions (
    owner_user_id, source_template_id, workout_name, started_at, completed_at,
    status, recorded_duration_seconds, duration_source, is_manual_log
  ) values (
    current_owner, p_template_id, template_name, now(), now(), 'completed',
    p_recorded_duration_seconds, normalized_source, true
  ) returning * into created_session;

  for exercise_input in
    select *
      from jsonb_to_recordset(p_exercises) as x(
        exercise_order integer,
        exercise_id text,
        exercise_source text,
        exercise_owner_id uuid,
        sets jsonb
      )
     order by exercise_order
  loop
    set_count := jsonb_array_length(exercise_input.sets);
    insert into public.workout_session_exercises (
      owner_user_id, session_id, exercise_id, exercise_source,
      exercise_owner_id, exercise_order, planned_sets,
      target_repetitions, target_weight_kg, notes
    ) values (
      current_owner, created_session.id, exercise_input.exercise_id,
      exercise_input.exercise_source, exercise_input.exercise_owner_id,
      exercise_input.exercise_order, set_count, null, null, null
    ) returning * into created_exercise;

    insert into public.workout_sets (
      owner_user_id, session_exercise_id, set_number, repetitions,
      weight_kg, load_type, load_value, load_unit, load_basis,
      is_completed, notes
    )
    select current_owner,
           created_exercise.id,
           s.set_number,
           s.repetitions,
           case
             when s.load_type = 'mass' then
               public.fittrack_normalize_mass_kg(
                 s.load_value, s.load_unit, s.load_basis
               )
             else null
           end,
           s.load_type,
           round(s.load_value, 3),
           s.load_unit,
           s.load_basis,
           true,
           s.notes
      from jsonb_to_recordset(exercise_input.sets) as s(
        set_number integer,
        repetitions integer,
        weight_kg numeric,
        load_type text,
        load_value numeric,
        load_unit text,
        load_basis text,
        is_completed boolean,
        notes text
      )
     order by s.set_number;
  end loop;

  return created_session;
end;
$$;
revoke all on function public.fittrack_log_manual_strength_template_v2(
  uuid, jsonb, bigint, text
) from public, anon;
grant execute on function public.fittrack_log_manual_strength_template_v2(
  uuid, jsonb, bigint, text
) to authenticated;

-- ---------------------------------------------------------------------------
-- 4. FT09-SQL-02: Non-cardio validation on template & workout-session RPCs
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
    notes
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
    notes text
  );
end;
$$;
revoke all on function public.fittrack_replace_workout_template_exercises(uuid, jsonb) from public, anon;
grant execute on function public.fittrack_replace_workout_template_exercises(uuid, jsonb) to authenticated;

create or replace function public.fittrack_update_workout_template(
  p_template_id uuid,
  p_name text,
  p_description text,
  p_exercises jsonb
)
returns public.workout_templates
language plpgsql
set search_path = pg_catalog, public
as $$
declare
  current_owner uuid := (select auth.uid());
  updated public.workout_templates;
begin
  if current_owner is null then
    raise insufficient_privilege using message = 'Authentication required.';
  end if;

  perform 1 from public.workout_templates
  where id = p_template_id and owner_user_id = current_owner
  for update;
  if not found then
    raise insufficient_privilege using message = 'Template unavailable.';
  end if;

  if p_name is null or p_name <> btrim(p_name)
     or char_length(p_name) not between 1 and 100 then
    raise check_violation using message = 'Invalid template name.';
  end if;
  if p_description is not null and char_length(p_description) > 1000 then
    raise check_violation using message = 'Invalid template description.';
  end if;
  if jsonb_typeof(coalesce(p_exercises, '[]'::jsonb)) <> 'array' then
    raise check_violation using message = 'Exercises must be an array.';
  end if;

  if exists (
    select 1
    from jsonb_to_recordset(coalesce(p_exercises, '[]'::jsonb)) as e(
      exercise_id text, exercise_source text, exercise_owner_id uuid
    )
    where not (
      (e.exercise_source = 'built_in'
        and e.exercise_owner_id is null
        and e.exercise_id ~ '^[a-z0-9]+(_[a-z0-9]+)*$'
        and not public.fittrack_is_builtin_cardio_exercise(e.exercise_id))
      or (e.exercise_source = 'custom'
        and e.exercise_owner_id = current_owner
        and exists (
          select 1 from public.custom_exercises c
          where c.id::text = e.exercise_id
            and c.user_id = current_owner
            and c.exercise_type <> 'cardio'
        ))
    )
  ) then
    raise check_violation using message = 'Exercise reference is unavailable.';
  end if;

  update public.workout_templates
  set name = p_name, description = p_description
  where id = p_template_id and owner_user_id = current_owner
  returning * into updated;

  perform public.fittrack_replace_workout_template_exercises(
    p_template_id,
    coalesce(p_exercises, '[]'::jsonb)
  );
  return updated;
end;
$$;
revoke all on function public.fittrack_update_workout_template(uuid, text, text, jsonb) from public, anon;
grant execute on function public.fittrack_update_workout_template(uuid, text, text, jsonb) to authenticated;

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
      notes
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
      e.notes
    from public.workout_template_exercises e
    where e.template_id = p_template_id and e.owner_user_id = current_owner
    order by e.exercise_order;
  end if;
  return created;
end;
$$;
revoke all on function public.fittrack_start_workout_session(uuid, text) from public, anon;
grant execute on function public.fittrack_start_workout_session(uuid, text) to authenticated;

create or replace function public.fittrack_add_workout_session_exercise(
  p_session_id uuid,
  p_exercise_id text,
  p_exercise_source text,
  p_exercise_owner_id uuid,
  p_planned_sets integer,
  p_target_repetitions integer,
  p_target_weight_kg numeric,
  p_notes text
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
  stored_target_weight_kg numeric;
begin
  if current_owner is null then raise insufficient_privilege using message = 'Authentication required.'; end if;
  select * into session_row from public.workout_sessions
    where id = p_session_id and owner_user_id = current_owner for update;
  if not found or session_row.status <> 'unfinished' then
    raise insufficient_privilege using message = 'Active workout unavailable.';
  end if;
  if p_planned_sets < 1 or (p_target_repetitions is not null and p_target_repetitions < 1) then
    raise check_violation using message = 'Invalid exercise targets.';
  end if;
  if p_target_weight_kg is not null and (
    p_target_weight_kg < 0
    or p_target_weight_kg > 999999.999
    or p_target_weight_kg::text in ('NaN', 'Infinity', '-Infinity')
  ) then
    raise check_violation using message = 'Invalid exercise targets.';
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
  stored_target_weight_kg := case
    when p_target_weight_kg is null then null
    else round(p_target_weight_kg, 3)
  end;
  select coalesce(max(exercise_order), 0) + 1 into next_order
    from public.workout_session_exercises where session_id = p_session_id and owner_user_id = current_owner;
  insert into public.workout_session_exercises(
    owner_user_id, session_id, exercise_id, exercise_source, exercise_owner_id,
    exercise_order, planned_sets, target_repetitions, target_weight_kg,
    target_load_type, target_load_value, target_load_unit, target_load_basis,
    notes
  ) values (
    current_owner, p_session_id, p_exercise_id, p_exercise_source, p_exercise_owner_id,
    next_order, p_planned_sets, p_target_repetitions, stored_target_weight_kg,
    case when stored_target_weight_kg is null then null else 'mass' end,
    stored_target_weight_kg,
    case when stored_target_weight_kg is null then null else 'kg' end,
    case when stored_target_weight_kg is null then null else 'legacy_unspecified' end,
    p_notes
  ) returning * into created;
  return created;
end;
$$;
revoke all on function public.fittrack_add_workout_session_exercise(uuid, text, text, uuid, integer, integer, numeric, text) from public, anon;
grant execute on function public.fittrack_add_workout_session_exercise(uuid, text, text, uuid, integer, integer, numeric, text) to authenticated;

create or replace function public.fittrack_add_workout_session_exercise_v2(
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
  p_notes text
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
  if p_planned_sets < 1 or (p_target_repetitions is not null and p_target_repetitions < 1) then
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
    notes
  ) values (
    current_owner, p_session_id, p_exercise_id, p_exercise_source, p_exercise_owner_id,
    next_order, p_planned_sets, p_target_repetitions, expected_target_weight_kg,
    p_target_load_type, stored_target_load_value, p_target_load_unit, p_target_load_basis,
    p_notes
  ) returning * into created;
  return created;
end;
$$;
revoke all on function public.fittrack_add_workout_session_exercise_v2(uuid, text, text, uuid, integer, integer, numeric, text, numeric, text, text, text) from public, anon;
grant execute on function public.fittrack_add_workout_session_exercise_v2(uuid, text, text, uuid, integer, integer, numeric, text, numeric, text, text, text) to authenticated;
