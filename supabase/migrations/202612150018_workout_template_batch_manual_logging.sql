-- Batch manual logging records an entire selected template as one completed
-- session. Actual sets are supplied by the user; template targets are never
-- copied into performed repetitions or weights.

create or replace function public.fittrack_log_manual_strength_template(
  p_template_id uuid,
  p_exercises jsonb,
  p_estimated_duration_seconds bigint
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
  exercise_estimate numeric;
  total_estimate numeric := 0;
  created_session public.workout_sessions;
  created_exercise public.workout_session_exercises;
begin
  if current_owner is null then
    raise insufficient_privilege using message = 'Authentication required.';
  end if;
  if p_template_id is null or p_exercises is null
     or jsonb_typeof(p_exercises) <> 'array'
     or p_estimated_duration_seconds not between 1 and 9007199254740991 then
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

    select 3 * sum(s.repetitions)::numeric
           + 60 * (set_count - 1)
           + ceil(sum(s.weight_kg * s.repetitions) / 20)
      into exercise_estimate
      from jsonb_to_recordset(exercise_input.sets) as s(
        repetitions integer,
        weight_kg numeric
      );
    total_estimate := total_estimate + exercise_estimate;
    if total_estimate > 9007199254740991 then
      raise check_violation using message = 'Estimated duration is out of range.';
    end if;
  end loop;

  if total_estimate is distinct from p_estimated_duration_seconds::numeric then
    raise check_violation using message = 'Manual duration estimate does not match entered sets.';
  end if;

  insert into public.workout_sessions (
    owner_user_id, source_template_id, workout_name, started_at, completed_at,
    status, estimated_duration_seconds
  ) values (
    current_owner, p_template_id, template_name, now(), now(), 'completed',
    p_estimated_duration_seconds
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
      weight_kg, is_completed
    )
    select current_owner, created_exercise.id, s.set_number, s.repetitions,
           s.weight_kg, true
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
