-- Additive database correction enforcing canonical total external mass
-- normalization across table CHECK constraints and all explicit-load RPCs.
-- Source only: review and apply through the normal migration deployment process.
--
-- Canonical mass conversion rules:
-- - Conversion factor: 1 lb = 0.45359237 kg.
-- - Input load_value is normalized to numeric(9,3) scale first via
--   round(load_value, 3) to match the persisted numeric(9,3) column value.
-- - Total external mass multiplier: 1 for 'total', 2 for 'per_hand'.
-- - Rounding rule: PostgreSQL numeric round(..., 3) (half away from zero for
--   non-negative numeric values), matching numeric(9,3) storage precision.
--   * kg + total    -> round(round(load_value, 3), 3)
--   * kg + per_hand -> round(round(load_value, 3) * 2::numeric, 3)
--   * lb + total    -> round(round(load_value, 3) * 0.45359237::numeric, 3)
--   * lb + per_hand -> round(round(load_value, 3) * 2::numeric * 0.45359237::numeric, 3)
-- - Legacy rows ('legacy_unspecified') are preserved verbatim in kg with
--   weight_kg = load_value (never multiplied by 2 and never inferred as lb).
-- - Non-mass loads ('plate_count', 'resistance_level', 'bodyweight') store
--   null weight_kg / target_weight_kg.

-- ---------------------------------------------------------------------------
-- 1. Canonical mass normalization helper
-- ---------------------------------------------------------------------------
create or replace function public.fittrack_normalize_mass_kg(
  p_load_value numeric,
  p_load_unit text,
  p_load_basis text
)
returns numeric
language sql
immutable
strict
set search_path = pg_catalog
as $$
  select case
    when p_load_value is null
      or p_load_value < 0
      or p_load_value::text in ('NaN', 'Infinity', '-Infinity')
      or p_load_unit not in ('kg', 'lb')
      or p_load_basis not in ('total', 'per_hand') then null
    when p_load_unit = 'kg' and p_load_basis = 'total' then
      round(round(p_load_value, 3), 3)
    when p_load_unit = 'kg' and p_load_basis = 'per_hand' then
      round(round(p_load_value, 3) * 2::numeric, 3)
    when p_load_unit = 'lb' and p_load_basis = 'total' then
      round(round(p_load_value, 3) * 0.45359237::numeric, 3)
    when p_load_unit = 'lb' and p_load_basis = 'per_hand' then
      round(round(p_load_value, 3) * 2::numeric * 0.45359237::numeric, 3)
    else null
  end;
$$;
revoke all on function public.fittrack_normalize_mass_kg(numeric, text, text) from public, anon;
grant execute on function public.fittrack_normalize_mass_kg(numeric, text, text) to authenticated;

-- ---------------------------------------------------------------------------
-- 2. Repair any unnormalized non-legacy mass rows & tighten table CHECKs
--    (Historical legacy_unspecified rows are never modified.)
-- ---------------------------------------------------------------------------
update public.workout_template_exercises
   set target_weight_kg = round(
     round(target_load_value, 3)
     * (case when target_load_basis = 'per_hand' then 2::numeric else 1::numeric end)
     * (case when target_load_unit = 'lb' then 0.45359237::numeric else 1::numeric end),
     3
   )
 where target_load_type = 'mass'
   and target_load_basis in ('total', 'per_hand')
   and target_weight_kg is distinct from round(
     round(target_load_value, 3)
     * (case when target_load_basis = 'per_hand' then 2::numeric else 1::numeric end)
     * (case when target_load_unit = 'lb' then 0.45359237::numeric else 1::numeric end),
     3
   );

alter table public.workout_template_exercises
  drop constraint if exists workout_template_exercises_target_load_consistency_check;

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
      and target_weight_kg is not null
      and target_weight_kg >= 0
      and target_weight_kg::text not in ('NaN', 'Infinity', '-Infinity')
      and (
        (
          target_load_unit = 'kg'
          and target_load_basis = 'legacy_unspecified'
          and target_weight_kg = target_load_value
        )
        or (
          target_load_unit = 'kg'
          and target_load_basis = 'total'
          and target_weight_kg = round(target_load_value, 3)
        )
        or (
          target_load_unit = 'kg'
          and target_load_basis = 'per_hand'
          and target_weight_kg = round(target_load_value * 2::numeric, 3)
        )
        or (
          target_load_unit = 'lb'
          and target_load_basis = 'total'
          and target_weight_kg = round(target_load_value * 0.45359237::numeric, 3)
        )
        or (
          target_load_unit = 'lb'
          and target_load_basis = 'per_hand'
          and target_weight_kg = round(target_load_value * 2::numeric * 0.45359237::numeric, 3)
        )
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

update public.workout_session_exercises
   set target_weight_kg = round(
     round(target_load_value, 3)
     * (case when target_load_basis = 'per_hand' then 2::numeric else 1::numeric end)
     * (case when target_load_unit = 'lb' then 0.45359237::numeric else 1::numeric end),
     3
   )
 where target_load_type = 'mass'
   and target_load_basis in ('total', 'per_hand')
   and target_weight_kg is distinct from round(
     round(target_load_value, 3)
     * (case when target_load_basis = 'per_hand' then 2::numeric else 1::numeric end)
     * (case when target_load_unit = 'lb' then 0.45359237::numeric else 1::numeric end),
     3
   );

alter table public.workout_session_exercises
  drop constraint if exists workout_session_exercises_target_load_consistency_check;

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
      and target_weight_kg is not null
      and target_weight_kg >= 0
      and target_weight_kg::text not in ('NaN', 'Infinity', '-Infinity')
      and (
        (
          target_load_unit = 'kg'
          and target_load_basis = 'legacy_unspecified'
          and target_weight_kg = target_load_value
        )
        or (
          target_load_unit = 'kg'
          and target_load_basis = 'total'
          and target_weight_kg = round(target_load_value, 3)
        )
        or (
          target_load_unit = 'kg'
          and target_load_basis = 'per_hand'
          and target_weight_kg = round(target_load_value * 2::numeric, 3)
        )
        or (
          target_load_unit = 'lb'
          and target_load_basis = 'total'
          and target_weight_kg = round(target_load_value * 0.45359237::numeric, 3)
        )
        or (
          target_load_unit = 'lb'
          and target_load_basis = 'per_hand'
          and target_weight_kg = round(target_load_value * 2::numeric * 0.45359237::numeric, 3)
        )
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

update public.workout_sets
   set weight_kg = round(
     round(load_value, 3)
     * (case when load_basis = 'per_hand' then 2::numeric else 1::numeric end)
     * (case when load_unit = 'lb' then 0.45359237::numeric else 1::numeric end),
     3
   )
 where load_type = 'mass'
   and load_basis in ('total', 'per_hand')
   and weight_kg is distinct from round(
     round(load_value, 3)
     * (case when load_basis = 'per_hand' then 2::numeric else 1::numeric end)
     * (case when load_unit = 'lb' then 0.45359237::numeric else 1::numeric end),
     3
   );

alter table public.workout_sets
  drop constraint if exists workout_sets_load_consistency_check;

alter table public.workout_sets
  add constraint workout_sets_load_consistency_check
  check (
    (
      load_type = 'mass'
      and load_value >= 0
      and load_value::text not in ('NaN', 'Infinity', '-Infinity')
      and weight_kg is not null
      and weight_kg >= 0
      and weight_kg::text not in ('NaN', 'Infinity', '-Infinity')
      and (
        (
          load_unit = 'kg'
          and load_basis = 'legacy_unspecified'
          and weight_kg = load_value
        )
        or (
          load_unit = 'kg'
          and load_basis = 'total'
          and weight_kg = round(load_value, 3)
        )
        or (
          load_unit = 'kg'
          and load_basis = 'per_hand'
          and weight_kg = round(load_value * 2::numeric, 3)
        )
        or (
          load_unit = 'lb'
          and load_basis = 'total'
          and weight_kg = round(load_value * 0.45359237::numeric, 3)
        )
        or (
          load_unit = 'lb'
          and load_basis = 'per_hand'
          and weight_kg = round(load_value * 2::numeric * 0.45359237::numeric, 3)
        )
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

-- ---------------------------------------------------------------------------
-- 3. Target-load RPCs: canonical normalization enforcement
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
      -- Legacy payload (all target_load_* omitted): target_weight_kg must be
      -- null or finite non-negative within numeric(9,3).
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
      -- Partial or explicit target_load_* metadata must be complete, exclude
      -- legacy_unspecified, and match canonical normalized total mass.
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
    next_order, p_planned_sets, p_target_repetitions, expected_target_weight_kg,
    p_target_load_type, stored_target_load_value, p_target_load_unit, p_target_load_basis,
    p_notes
  ) returning * into created;
  return created;
end;
$$;
revoke all on function public.fittrack_add_workout_session_exercise_v2(uuid, text, text, uuid, integer, integer, numeric, text, numeric, text, text, text) from public, anon;
grant execute on function public.fittrack_add_workout_session_exercise_v2(uuid, text, text, uuid, integer, integer, numeric, text, numeric, text, text, text) to authenticated;

-- ---------------------------------------------------------------------------
-- 4. Active set save RPC (_v2): canonical normalization enforcement
-- ---------------------------------------------------------------------------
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
  expected_weight_kg numeric;
  stored_load_value numeric;
begin
  if current_owner is null then raise insufficient_privilege using message = 'Authentication required.'; end if;
  if p_repetitions is null or p_repetitions < 1 then
    raise check_violation using message = 'Invalid set values.';
  end if;

  if p_load_type = 'mass' then
    if p_load_value is null
       or p_load_value < 0
       or p_load_value > 999999.999
       or p_load_value::text in ('NaN', 'Infinity', '-Infinity')
       or p_load_unit not in ('kg', 'lb')
       or p_load_basis not in ('total', 'per_hand') then
      raise check_violation using message = 'Invalid set load values.';
    end if;
    expected_weight_kg := public.fittrack_normalize_mass_kg(
      p_load_value, p_load_unit, p_load_basis
    );
    if expected_weight_kg is null
       or expected_weight_kg > 999999.999
       or p_weight_kg is null
       or p_weight_kg is distinct from expected_weight_kg then
      raise check_violation using message = 'Invalid set load values.';
    end if;
    stored_load_value := round(p_load_value, 3);
  elsif p_load_type = 'plate_count'
     and p_load_value is not null
     and p_load_value >= 0
     and p_load_value <= 999999.999
     and p_load_value::text not in ('NaN', 'Infinity', '-Infinity')
     and p_load_unit = 'plate'
     and p_load_basis = 'not_applicable'
     and p_weight_kg is null then
    expected_weight_kg := null;
    stored_load_value := round(p_load_value, 3);
  elsif p_load_type = 'resistance_level'
     and p_load_value is not null
     and p_load_value >= 0
     and p_load_value <= 999999.999
     and p_load_value::text not in ('NaN', 'Infinity', '-Infinity')
     and p_load_unit = 'level'
     and p_load_basis = 'not_applicable'
     and p_weight_kg is null then
    expected_weight_kg := null;
    stored_load_value := round(p_load_value, 3);
  elsif p_load_type = 'bodyweight'
     and p_load_value = 0
     and p_load_unit = 'none'
     and p_load_basis = 'not_applicable'
     and p_weight_kg is null then
    expected_weight_kg := null;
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
           weight_kg = expected_weight_kg,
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
      p_repetitions, expected_weight_kg, p_load_type, stored_load_value, p_load_unit, p_load_basis,
      p_is_completed, p_notes
    ) returning * into saved;
  end if;
  return saved;
end;
$$;
revoke all on function public.fittrack_save_workout_set_v2(uuid, uuid, integer, numeric, text, numeric, text, text, boolean, text) from public, anon;
grant execute on function public.fittrack_save_workout_set_v2(uuid, uuid, integer, numeric, text, numeric, text, text, boolean, text) to authenticated;

-- ---------------------------------------------------------------------------
-- 5. Manual logging RPCs (_v2): canonical normalization enforcement
-- ---------------------------------------------------------------------------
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
