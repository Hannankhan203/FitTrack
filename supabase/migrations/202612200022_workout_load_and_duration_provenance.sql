-- Additive workout load metadata and duration provenance foundation.
--
-- Provenance note:
-- This migration is reconstructed from the FitTrack application models,
-- repositories, gateways, earlier migrations (002, 004, 017, 018, 019), and
-- schema contract tests because the original historical 022 SQL was not
-- recoverable from Git history. Commit 0453bdd stored the canonical mass
-- normalization SQL (now preserved verbatim as migration
-- 202612200023_workout_canonical_mass_normalization.sql) under this filename.
--
-- Source only: review and apply through the normal migration deployment process.
-- No remote database operations are performed by this file.
--
-- Design guarantees:
-- - Additive schema changes only (no dropped columns, no table grant widening).
-- - Existing historical target/set weights are backfilled verbatim in kg with
--   load_basis / target_load_basis = 'legacy_unspecified' (never doubled or
--   inferred as lb).
-- - Existing historical workout_sessions with recorded_duration_seconds are
--   backfilled with duration_source = 'legacy_unspecified'.
-- - custom_exercises optional defaults are added without backfilling existing
--   custom exercise rows.
-- - Legacy RPC signatures remain supported while v2 RPCs accept explicit load
--   metadata and duration provenance.
-- - Canonical 1 lb = 0.45359237 kg normalization helper and strict CHECK
--   constraints follow in migration 202612200023_workout_canonical_mass_normalization.sql.

-- ---------------------------------------------------------------------------
-- 1. custom_exercises: optional default load metadata (no legacy backfill)
-- ---------------------------------------------------------------------------
alter table public.custom_exercises
  add column if not exists default_load_type text;
alter table public.custom_exercises
  add column if not exists default_load_basis text;

do $$ begin
  alter table public.custom_exercises
    add constraint custom_exercises_default_load_type_check
    check (
      default_load_type is null
      or default_load_type in ('mass', 'plate_count', 'resistance_level', 'bodyweight')
    );
exception when duplicate_object then null; end $$;

do $$ begin
  alter table public.custom_exercises
    add constraint custom_exercises_default_load_basis_check
    check (
      default_load_basis is null
      or default_load_basis in ('total', 'per_hand', 'not_applicable')
    );
exception when duplicate_object then null; end $$;

do $$ begin
  alter table public.custom_exercises
    add constraint custom_exercises_default_load_consistency_check
    check (
      (default_load_type is null and default_load_basis is null)
      or (
        default_load_type = 'mass'
        and (default_load_basis is null or default_load_basis in ('total', 'per_hand'))
      )
      or (
        default_load_type in ('plate_count', 'resistance_level', 'bodyweight')
        and (default_load_basis is null or default_load_basis = 'not_applicable')
      )
    );
exception when duplicate_object then null; end $$;

-- ---------------------------------------------------------------------------
-- 2. workout_template_exercises: target load metadata, backfill, constraints
-- ---------------------------------------------------------------------------
alter table public.workout_template_exercises add column if not exists target_load_type text;
alter table public.workout_template_exercises add column if not exists target_load_value numeric(9,3);
alter table public.workout_template_exercises add column if not exists target_load_unit text;
alter table public.workout_template_exercises add column if not exists target_load_basis text;

update public.workout_template_exercises
   set target_load_type = 'mass',
       target_load_value = target_weight_kg,
       target_load_unit = 'kg',
       target_load_basis = 'legacy_unspecified'
 where target_weight_kg is not null
   and target_load_type is null;

do $$ begin
  alter table public.workout_template_exercises
    add constraint workout_template_exercises_target_load_type_check
    check (
      target_load_type is null
      or target_load_type in ('mass', 'plate_count', 'resistance_level', 'bodyweight')
    );
exception when duplicate_object then null; end $$;

do $$ begin
  alter table public.workout_template_exercises
    add constraint workout_template_exercises_target_load_unit_check
    check (
      target_load_unit is null
      or target_load_unit in ('kg', 'lb', 'plate', 'level', 'none')
    );
exception when duplicate_object then null; end $$;

do $$ begin
  alter table public.workout_template_exercises
    add constraint workout_template_exercises_target_load_basis_check
    check (
      target_load_basis is null
      or target_load_basis in ('total', 'per_hand', 'not_applicable', 'legacy_unspecified')
    );
exception when duplicate_object then null; end $$;

do $$ begin
  alter table public.workout_template_exercises
    add constraint workout_template_exercises_target_load_consistency_check
    check (
      (
        target_load_type is null
        and target_load_value is null
        and target_load_unit is null
        and target_load_basis is null
        and target_weight_kg is null
      )
      or (
        target_load_type = 'mass'
        and target_load_value is not null
        and target_load_value >= 0
        and target_load_value::text not in ('NaN', 'Infinity', '-Infinity')
        and target_load_unit in ('kg', 'lb')
        and target_load_basis in ('total', 'per_hand', 'legacy_unspecified')
        and target_weight_kg is not null
        and target_weight_kg >= 0
        and target_weight_kg::text not in ('NaN', 'Infinity', '-Infinity')
        and (
          target_load_basis <> 'legacy_unspecified'
          or (target_load_unit = 'kg' and target_weight_kg = target_load_value)
        )
      )
      or (
        target_load_type = 'plate_count'
        and target_load_value is not null
        and target_load_value >= 0
        and target_load_value::text not in ('NaN', 'Infinity', '-Infinity')
        and target_load_unit = 'plate'
        and target_load_basis = 'not_applicable'
        and target_weight_kg is null
      )
      or (
        target_load_type = 'resistance_level'
        and target_load_value is not null
        and target_load_value >= 0
        and target_load_value::text not in ('NaN', 'Infinity', '-Infinity')
        and target_load_unit = 'level'
        and target_load_basis = 'not_applicable'
        and target_weight_kg is null
      )
      or (
        target_load_type = 'bodyweight'
        and target_load_value = 0
        and target_load_unit = 'none'
        and target_load_basis = 'not_applicable'
        and target_weight_kg is null
      )
    );
exception when duplicate_object then null; end $$;

-- ---------------------------------------------------------------------------
-- 3. workout_session_exercises: target load metadata, backfill, constraints
-- ---------------------------------------------------------------------------
alter table public.workout_session_exercises add column if not exists target_load_type text;
alter table public.workout_session_exercises add column if not exists target_load_value numeric(9,3);
alter table public.workout_session_exercises add column if not exists target_load_unit text;
alter table public.workout_session_exercises add column if not exists target_load_basis text;

update public.workout_session_exercises
   set target_load_type = 'mass',
       target_load_value = target_weight_kg,
       target_load_unit = 'kg',
       target_load_basis = 'legacy_unspecified'
 where target_weight_kg is not null
   and target_load_type is null;

do $$ begin
  alter table public.workout_session_exercises
    add constraint workout_session_exercises_target_load_type_check
    check (
      target_load_type is null
      or target_load_type in ('mass', 'plate_count', 'resistance_level', 'bodyweight')
    );
exception when duplicate_object then null; end $$;

do $$ begin
  alter table public.workout_session_exercises
    add constraint workout_session_exercises_target_load_unit_check
    check (
      target_load_unit is null
      or target_load_unit in ('kg', 'lb', 'plate', 'level', 'none')
    );
exception when duplicate_object then null; end $$;

do $$ begin
  alter table public.workout_session_exercises
    add constraint workout_session_exercises_target_load_basis_check
    check (
      target_load_basis is null
      or target_load_basis in ('total', 'per_hand', 'not_applicable', 'legacy_unspecified')
    );
exception when duplicate_object then null; end $$;

do $$ begin
  alter table public.workout_session_exercises
    add constraint workout_session_exercises_target_load_consistency_check
    check (
      (
        target_load_type is null
        and target_load_value is null
        and target_load_unit is null
        and target_load_basis is null
        and target_weight_kg is null
      )
      or (
        target_load_type = 'mass'
        and target_load_value is not null
        and target_load_value >= 0
        and target_load_value::text not in ('NaN', 'Infinity', '-Infinity')
        and target_load_unit in ('kg', 'lb')
        and target_load_basis in ('total', 'per_hand', 'legacy_unspecified')
        and target_weight_kg is not null
        and target_weight_kg >= 0
        and target_weight_kg::text not in ('NaN', 'Infinity', '-Infinity')
        and (
          target_load_basis <> 'legacy_unspecified'
          or (target_load_unit = 'kg' and target_weight_kg = target_load_value)
        )
      )
      or (
        target_load_type = 'plate_count'
        and target_load_value is not null
        and target_load_value >= 0
        and target_load_value::text not in ('NaN', 'Infinity', '-Infinity')
        and target_load_unit = 'plate'
        and target_load_basis = 'not_applicable'
        and target_weight_kg is null
      )
      or (
        target_load_type = 'resistance_level'
        and target_load_value is not null
        and target_load_value >= 0
        and target_load_value::text not in ('NaN', 'Infinity', '-Infinity')
        and target_load_unit = 'level'
        and target_load_basis = 'not_applicable'
        and target_weight_kg is null
      )
      or (
        target_load_type = 'bodyweight'
        and target_load_value = 0
        and target_load_unit = 'none'
        and target_load_basis = 'not_applicable'
        and target_weight_kg is null
      )
    );
exception when duplicate_object then null; end $$;

-- ---------------------------------------------------------------------------
-- 4. workout_sets: nullable weight_kg, non-null load metadata, constraints, idx
-- ---------------------------------------------------------------------------
-- Note: workout_sets_weight_finite_check from migration 004 evaluates to NULL
-- (passes) when weight_kg is NULL, so non-mass rows are permitted safely.
alter table public.workout_sets alter column weight_kg drop not null;

alter table public.workout_sets add column if not exists load_type text;
alter table public.workout_sets add column if not exists load_value numeric(9,3);
alter table public.workout_sets add column if not exists load_unit text;
alter table public.workout_sets add column if not exists load_basis text;

update public.workout_sets
   set load_type = 'mass',
       load_value = weight_kg,
       load_unit = 'kg',
       load_basis = 'legacy_unspecified'
 where load_type is null;

alter table public.workout_sets
  alter column load_type set not null,
  alter column load_value set not null,
  alter column load_unit set not null,
  alter column load_basis set not null;

do $$ begin
  alter table public.workout_sets
    add constraint workout_sets_load_type_check
    check (load_type in ('mass', 'plate_count', 'resistance_level', 'bodyweight'));
exception when duplicate_object then null; end $$;

do $$ begin
  alter table public.workout_sets
    add constraint workout_sets_load_unit_check
    check (load_unit in ('kg', 'lb', 'plate', 'level', 'none'));
exception when duplicate_object then null; end $$;

do $$ begin
  alter table public.workout_sets
    add constraint workout_sets_load_basis_check
    check (load_basis in ('total', 'per_hand', 'not_applicable', 'legacy_unspecified'));
exception when duplicate_object then null; end $$;

do $$ begin
  alter table public.workout_sets
    add constraint workout_sets_load_value_finite_check
    check (load_value >= 0 and load_value::text not in ('NaN', 'Infinity', '-Infinity'));
exception when duplicate_object then null; end $$;

do $$ begin
  alter table public.workout_sets
    add constraint workout_sets_load_consistency_check
    check (
      (
        load_type = 'mass'
        and load_value >= 0
        and load_value::text not in ('NaN', 'Infinity', '-Infinity')
        and load_unit in ('kg', 'lb')
        and load_basis in ('total', 'per_hand', 'legacy_unspecified')
        and weight_kg is not null
        and weight_kg >= 0
        and weight_kg::text not in ('NaN', 'Infinity', '-Infinity')
        and (
          load_basis <> 'legacy_unspecified'
          or (load_unit = 'kg' and weight_kg = load_value)
        )
      )
      or (
        load_type = 'plate_count'
        and load_unit = 'plate'
        and load_basis = 'not_applicable'
        and weight_kg is null
      )
      or (
        load_type = 'resistance_level'
        and load_unit = 'level'
        and load_basis = 'not_applicable'
        and weight_kg is null
      )
      or (
        load_type = 'bodyweight'
        and load_unit = 'none'
        and load_basis = 'not_applicable'
        and load_value = 0
        and weight_kg is null
      )
    );
exception when duplicate_object then null; end $$;

create index if not exists workout_sets_owner_load_type_idx
  on public.workout_sets (owner_user_id, load_type);

-- ---------------------------------------------------------------------------
-- 5. workout_sessions: duration provenance, backfill, constraints, idx, trigger
-- ---------------------------------------------------------------------------
alter table public.workout_sessions
  add column if not exists duration_source text not null default 'none';

-- Temporarily bypass only the lifecycle immutability trigger so existing
-- completed rows with recorded_duration_seconds can be tagged verbatim as
-- legacy_unspecified without mutating updated_at guard semantics.
alter table public.workout_sessions disable trigger workout_sessions_protect_lifecycle;

update public.workout_sessions
   set duration_source = 'legacy_unspecified'
 where recorded_duration_seconds is not null
   and duration_source = 'none';

alter table public.workout_sessions enable trigger workout_sessions_protect_lifecycle;

do $$ begin
  alter table public.workout_sessions
    add constraint workout_sessions_duration_source_check
    check (
      duration_source in ('none', 'active_timer', 'user_entered', 'estimated', 'legacy_unspecified')
    );
exception when duplicate_object then null; end $$;

do $$ begin
  alter table public.workout_sessions
    add constraint workout_sessions_duration_provenance_check
    check (
      (recorded_duration_seconds is null and duration_source = 'none')
      or (
        recorded_duration_seconds is not null
        and status = 'completed'
        and duration_source in ('active_timer', 'user_entered', 'estimated', 'legacy_unspecified')
      )
    );
exception when duplicate_object then null; end $$;

create index if not exists workout_sessions_owner_duration_source_idx
  on public.workout_sessions (owner_user_id, duration_source);

create or replace function public.fittrack_protect_workout_session()
returns trigger
language plpgsql
set search_path = pg_catalog, public
as $$
begin
  if tg_op = 'UPDATE' then
    if old.status <> 'unfinished' then
      raise insufficient_privilege using message = 'Workout is no longer active.';
    end if;
    if new.id <> old.id
       or new.owner_user_id <> old.owner_user_id
       or new.started_at <> old.started_at
       or new.source_template_id is distinct from old.source_template_id
       or new.is_manual_log is distinct from old.is_manual_log then
      raise check_violation using message = 'Workout identity is immutable.';
    end if;
    if new.duration_source = 'legacy_unspecified' then
      raise check_violation using message = 'legacy_unspecified duration provenance is reserved for historical rows.';
    end if;
    if new.status = 'completed' then
      if not (
        (new.recorded_duration_seconds is null and new.duration_source = 'none')
        or (
          new.recorded_duration_seconds is not null
          and new.recorded_duration_seconds between 1 and 9007199254740991
          and new.duration_source in ('active_timer', 'user_entered')
        )
      ) then
        raise check_violation using message = 'Invalid workout completion duration provenance.';
      end if;
      new.completed_at := now();
      new.abandoned_at := null;
    elsif new.recorded_duration_seconds is distinct from old.recorded_duration_seconds
       or new.duration_source is distinct from old.duration_source then
      raise check_violation using message = 'Workout duration can only be recorded when completing a session.';
    elsif new.status = 'abandoned' then
      new.completed_at := null;
      new.abandoned_at := now();
    else
      new.completed_at := null;
      new.abandoned_at := null;
    end if;
  end if;
  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- 6. Template and session start RPCs (target load metadata & snapshot copy)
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
    where e.exercise_source = 'custom'
      and not exists (
        select 1 from public.custom_exercises c
        where c.id::text = e.exercise_id
          and c.user_id = current_owner
          and e.exercise_owner_id = current_owner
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
          and e.target_weight_kg is not null
          and e.target_weight_kg >= 0
          and e.target_weight_kg <= 999999.999
          and e.target_weight_kg::text not in ('NaN', 'Infinity', '-Infinity')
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
      when e.target_load_type = 'mass' then round(e.target_weight_kg, 3)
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
      and e.exercise_source = 'custom'
      and not exists (
        select 1 from public.custom_exercises c
        where c.id::text = e.exercise_id and c.user_id = current_owner
          and e.exercise_owner_id = current_owner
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
      e.target_repetitions, e.target_weight_kg,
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

-- ---------------------------------------------------------------------------
-- 7. Active workout exercise RPCs (legacy signature + v2 explicit load)
-- ---------------------------------------------------------------------------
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
      select 1 from public.custom_exercises c where c.id::text = p_exercise_id and c.user_id = current_owner
    ) then raise check_violation using message = 'Custom exercise unavailable.'; end if;
  elsif p_exercise_source <> 'built_in' or p_exercise_owner_id is not null
     or p_exercise_id !~ '^[a-z0-9]+(_[a-z0-9]+)*$' then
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
  stored_target_weight_kg numeric;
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
    stored_target_weight_kg := null;
    stored_target_load_value := null;
  elsif p_target_load_type = 'mass'
     and p_target_load_value is not null
     and p_target_load_value >= 0
     and p_target_load_value <= 999999.999
     and p_target_load_value::text not in ('NaN', 'Infinity', '-Infinity')
     and p_target_load_unit in ('kg', 'lb')
     and p_target_load_basis in ('total', 'per_hand')
     and p_target_weight_kg is not null
     and p_target_weight_kg >= 0
     and p_target_weight_kg <= 999999.999
     and p_target_weight_kg::text not in ('NaN', 'Infinity', '-Infinity') then
    stored_target_weight_kg := round(p_target_weight_kg, 3);
    stored_target_load_value := round(p_target_load_value, 3);
  elsif p_target_load_type = 'plate_count'
     and p_target_load_value is not null
     and p_target_load_value >= 0
     and p_target_load_value <= 999999.999
     and p_target_load_value::text not in ('NaN', 'Infinity', '-Infinity')
     and p_target_load_unit = 'plate'
     and p_target_load_basis = 'not_applicable'
     and p_target_weight_kg is null then
    stored_target_weight_kg := null;
    stored_target_load_value := round(p_target_load_value, 3);
  elsif p_target_load_type = 'resistance_level'
     and p_target_load_value is not null
     and p_target_load_value >= 0
     and p_target_load_value <= 999999.999
     and p_target_load_value::text not in ('NaN', 'Infinity', '-Infinity')
     and p_target_load_unit = 'level'
     and p_target_load_basis = 'not_applicable'
     and p_target_weight_kg is null then
    stored_target_weight_kg := null;
    stored_target_load_value := round(p_target_load_value, 3);
  elsif p_target_load_type = 'bodyweight'
     and p_target_load_value = 0
     and p_target_load_unit = 'none'
     and p_target_load_basis = 'not_applicable'
     and p_target_weight_kg is null then
    stored_target_weight_kg := null;
    stored_target_load_value := 0;
  else
    raise check_violation using message = 'Invalid exercise target load.';
  end if;

  if p_exercise_source = 'custom' then
    if p_exercise_owner_id <> current_owner or not exists (
      select 1 from public.custom_exercises c where c.id::text = p_exercise_id and c.user_id = current_owner
    ) then raise check_violation using message = 'Custom exercise unavailable.'; end if;
  elsif p_exercise_source <> 'built_in' or p_exercise_owner_id is not null
     or p_exercise_id !~ '^[a-z0-9]+(_[a-z0-9]+)*$' then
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
    next_order, p_planned_sets, p_target_repetitions, stored_target_weight_kg,
    p_target_load_type, stored_target_load_value, p_target_load_unit, p_target_load_basis,
    p_notes
  ) returning * into created;
  return created;
end;
$$;
revoke all on function public.fittrack_add_workout_session_exercise_v2(uuid, text, text, uuid, integer, integer, numeric, text, numeric, text, text, text) from public, anon;
grant execute on function public.fittrack_add_workout_session_exercise_v2(uuid, text, text, uuid, integer, integer, numeric, text, numeric, text, text, text) to authenticated;

-- ---------------------------------------------------------------------------
-- 8. Active set save RPCs (legacy signature + v2 explicit load)
-- ---------------------------------------------------------------------------
create or replace function public.fittrack_save_workout_set(
  p_set_id uuid,
  p_session_exercise_id uuid,
  p_repetitions integer,
  p_weight_kg numeric,
  p_is_completed boolean,
  p_notes text
)
returns public.workout_sets
language plpgsql
set search_path = pg_catalog, public
as $$
declare
  current_owner uuid := (select auth.uid());
  parent_session_id uuid;
  session_status text;
  saved public.workout_sets;
  next_number integer;
  stored_weight_kg numeric;
begin
  if current_owner is null then raise insufficient_privilege using message = 'Authentication required.'; end if;
  if p_repetitions is null or p_repetitions < 1
     or p_weight_kg is null
     or p_weight_kg < 0
     or p_weight_kg > 999999.999
     or p_weight_kg::text in ('NaN', 'Infinity', '-Infinity') then
    raise check_violation using message = 'Invalid set values.';
  end if;
  stored_weight_kg := round(p_weight_kg, 3);
  select s.id, s.status into parent_session_id, session_status
    from public.workout_session_exercises e join public.workout_sessions s
      on s.id = e.session_id and s.owner_user_id = e.owner_user_id
    where e.id = p_session_exercise_id and e.owner_user_id = current_owner
    for update of s;
  if not found or session_status <> 'unfinished' then
    raise insufficient_privilege using message = 'Active workout unavailable.';
  end if;
  if p_set_id is not null then
    update public.workout_sets
       set repetitions = p_repetitions,
           weight_kg = stored_weight_kg,
           load_type = 'mass',
           load_value = stored_weight_kg,
           load_unit = 'kg',
           load_basis = 'legacy_unspecified',
           is_completed = p_is_completed,
           notes = p_notes
     where id = p_set_id and session_exercise_id = p_session_exercise_id
       and owner_user_id = current_owner
     returning * into saved;
    if not found then raise foreign_key_violation using message = 'Set unavailable.'; end if;
  else
    select coalesce(max(set_number), 0) + 1 into next_number from public.workout_sets
      where session_exercise_id = p_session_exercise_id and owner_user_id = current_owner;
    insert into public.workout_sets(
      owner_user_id, session_exercise_id, set_number,
      repetitions, weight_kg, load_type, load_value, load_unit, load_basis,
      is_completed, notes
    ) values (
      current_owner, p_session_exercise_id, next_number,
      p_repetitions, stored_weight_kg, 'mass', stored_weight_kg, 'kg', 'legacy_unspecified',
      p_is_completed, p_notes
    ) returning * into saved;
  end if;
  return saved;
end;
$$;
revoke all on function public.fittrack_save_workout_set(uuid, uuid, integer, numeric, boolean, text) from public, anon;
grant execute on function public.fittrack_save_workout_set(uuid, uuid, integer, numeric, boolean, text) to authenticated;

create or replace function public.fittrack_save_workout_set_v2(
  p_set_id uuid,
  p_session_exercise_id uuid,
  p_repetitions integer,
  p_weight_kg numeric,
  p_load_type text,
  p_load_value numeric,
  p_load_unit text,
  p_load_basis text,
  p_is_completed boolean,
  p_notes text
)
returns public.workout_sets
language plpgsql
set search_path = pg_catalog, public
as $$
declare
  current_owner uuid := (select auth.uid());
  parent_session_id uuid;
  session_status text;
  saved public.workout_sets;
  next_number integer;
  stored_weight_kg numeric;
  stored_load_value numeric;
begin
  if current_owner is null then raise insufficient_privilege using message = 'Authentication required.'; end if;
  if p_repetitions is null or p_repetitions < 1 then
    raise check_violation using message = 'Invalid set values.';
  end if;

  if p_load_type = 'mass'
     and p_load_value is not null
     and p_load_value >= 0
     and p_load_value <= 999999.999
     and p_load_value::text not in ('NaN', 'Infinity', '-Infinity')
     and p_load_unit in ('kg', 'lb')
     and p_load_basis in ('total', 'per_hand')
     and p_weight_kg is not null
     and p_weight_kg >= 0
     and p_weight_kg <= 999999.999
     and p_weight_kg::text not in ('NaN', 'Infinity', '-Infinity') then
    stored_weight_kg := round(p_weight_kg, 3);
    stored_load_value := round(p_load_value, 3);
  elsif p_load_type = 'plate_count'
     and p_load_value is not null
     and p_load_value >= 0
     and p_load_value <= 999999.999
     and p_load_value::text not in ('NaN', 'Infinity', '-Infinity')
     and p_load_unit = 'plate'
     and p_load_basis = 'not_applicable'
     and p_weight_kg is null then
    stored_weight_kg := null;
    stored_load_value := round(p_load_value, 3);
  elsif p_load_type = 'resistance_level'
     and p_load_value is not null
     and p_load_value >= 0
     and p_load_value <= 999999.999
     and p_load_value::text not in ('NaN', 'Infinity', '-Infinity')
     and p_load_unit = 'level'
     and p_load_basis = 'not_applicable'
     and p_weight_kg is null then
    stored_weight_kg := null;
    stored_load_value := round(p_load_value, 3);
  elsif p_load_type = 'bodyweight'
     and p_load_value = 0
     and p_load_unit = 'none'
     and p_load_basis = 'not_applicable'
     and p_weight_kg is null then
    stored_weight_kg := null;
    stored_load_value := 0;
  else
    raise check_violation using message = 'Invalid set load values.';
  end if;

  select s.id, s.status into parent_session_id, session_status
    from public.workout_session_exercises e join public.workout_sessions s
      on s.id = e.session_id and s.owner_user_id = e.owner_user_id
    where e.id = p_session_exercise_id and e.owner_user_id = current_owner
    for update of s;
  if not found or session_status <> 'unfinished' then
    raise insufficient_privilege using message = 'Active workout unavailable.';
  end if;
  if p_set_id is not null then
    update public.workout_sets
       set repetitions = p_repetitions,
           weight_kg = stored_weight_kg,
           load_type = p_load_type,
           load_value = stored_load_value,
           load_unit = p_load_unit,
           load_basis = p_load_basis,
           is_completed = p_is_completed,
           notes = p_notes
     where id = p_set_id and session_exercise_id = p_session_exercise_id
       and owner_user_id = current_owner
     returning * into saved;
    if not found then raise foreign_key_violation using message = 'Set unavailable.'; end if;
  else
    select coalesce(max(set_number), 0) + 1 into next_number from public.workout_sets
      where session_exercise_id = p_session_exercise_id and owner_user_id = current_owner;
    insert into public.workout_sets(
      owner_user_id, session_exercise_id, set_number,
      repetitions, weight_kg, load_type, load_value, load_unit, load_basis,
      is_completed, notes
    ) values (
      current_owner, p_session_exercise_id, next_number,
      p_repetitions, stored_weight_kg, p_load_type, stored_load_value, p_load_unit, p_load_basis,
      p_is_completed, p_notes
    ) returning * into saved;
  end if;
  return saved;
end;
$$;
revoke all on function public.fittrack_save_workout_set_v2(uuid, uuid, integer, numeric, text, numeric, text, text, boolean, text) from public, anon;
grant execute on function public.fittrack_save_workout_set_v2(uuid, uuid, integer, numeric, text, numeric, text, text, boolean, text) to authenticated;

-- ---------------------------------------------------------------------------
-- 9. Finish active workout session RPC (v2 with duration provenance)
-- ---------------------------------------------------------------------------
create or replace function public.fittrack_finish_workout_session_v2(
  p_session_id uuid,
  p_status text,
  p_recorded_duration_seconds bigint,
  p_duration_source text
)
returns public.workout_sessions
language plpgsql
set search_path = pg_catalog, public
as $$
declare
  current_owner uuid := (select auth.uid());
  updated public.workout_sessions;
  normalized_source text := coalesce(p_duration_source, 'none');
begin
  if current_owner is null then
    raise insufficient_privilege using message = 'Authentication required.';
  end if;
  if p_status is null or p_status not in ('completed', 'abandoned') then
    raise check_violation using message = 'Invalid finish state.';
  end if;
  if p_status = 'abandoned' then
    if p_recorded_duration_seconds is not null or normalized_source <> 'none' then
      raise check_violation using message = 'Abandoned workouts cannot record duration.';
    end if;
  elsif not (
    (normalized_source = 'none' and p_recorded_duration_seconds is null)
    or (
      normalized_source in ('active_timer', 'user_entered')
      and p_recorded_duration_seconds is not null
      and p_recorded_duration_seconds between 1 and 9007199254740991
    )
  ) then
    raise check_violation using message = 'Invalid workout completion duration provenance.';
  end if;

  update public.workout_sessions
     set status = p_status,
         completed_at = case when p_status = 'completed' then now() else null end,
         abandoned_at = case when p_status = 'abandoned' then now() else null end,
         recorded_duration_seconds = case when p_status = 'completed' then p_recorded_duration_seconds else null end,
         duration_source = case when p_status = 'completed' then normalized_source else 'none' end
   where id = p_session_id
     and owner_user_id = current_owner
     and status = 'unfinished'
   returning * into updated;

  if not found then
    raise insufficient_privilege using message = 'Active workout unavailable.';
  end if;
  return updated;
end;
$$;
revoke all on function public.fittrack_finish_workout_session_v2(uuid, text, bigint, text) from public, anon;
grant execute on function public.fittrack_finish_workout_session_v2(uuid, text, bigint, text) to authenticated;

-- ---------------------------------------------------------------------------
-- 10. Manual strength logging RPCs (legacy signatures + v2 provenance/load)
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
       or p_exercise_id !~ '^[a-z0-9]+(_[a-z0-9]+)*$' then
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
revoke all on function public.fittrack_log_manual_strength_exercise(
  text, text, uuid, text, bigint, jsonb
) from public, anon;
grant execute on function public.fittrack_log_manual_strength_exercise(
  text, text, uuid, text, bigint, jsonb
) to authenticated;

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
       or p_exercise_id !~ '^[a-z0-9]+(_[a-z0-9]+)*$' then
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
           and s.weight_kg is not null
           and s.weight_kg >= 0
           and s.weight_kg <= 999999.999
           and s.weight_kg::text not in ('NaN', 'Infinity', '-Infinity')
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
         case when s.load_type = 'mass' then round(s.weight_kg, 3) else null end,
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
         or exercise_input.exercise_id !~ '^[a-z0-9]+(_[a-z0-9]+)*$' then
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
revoke all on function public.fittrack_log_manual_strength_template(
  uuid, jsonb, bigint
) from public, anon;
grant execute on function public.fittrack_log_manual_strength_template(
  uuid, jsonb, bigint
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
         or exercise_input.exercise_id !~ '^[a-z0-9]+(_[a-z0-9]+)*$' then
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
                 and s.weight_kg is not null
                 and s.weight_kg >= 0
                 and s.weight_kg <= 999999.999
                 and s.weight_kg::text not in ('NaN', 'Infinity', '-Infinity')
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
           case when s.load_type = 'mass' then round(s.weight_kg, 3) else null end,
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
