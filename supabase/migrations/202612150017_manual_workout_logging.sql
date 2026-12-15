-- Manual workout logging stores one completed exercise and its entered sets
-- atomically. The estimate is explicit; historical live-session timestamps
-- are not used as a proxy for exercise duration.

alter table public.workout_sessions
  add column if not exists estimated_duration_seconds bigint;

do $$ begin
  alter table public.workout_sessions
    add constraint workout_sessions_estimated_duration_check
    check (estimated_duration_seconds is null or (
      status = 'completed' and
      estimated_duration_seconds between 1 and 9007199254740991));
exception when duplicate_object then null; end $$;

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
    if new.id <> old.id or new.owner_user_id <> old.owner_user_id
       or new.started_at <> old.started_at
       or new.source_template_id is distinct from old.source_template_id
       or new.estimated_duration_seconds is distinct from old.estimated_duration_seconds then
      raise check_violation using message = 'Workout identity and estimate are immutable.';
    end if;
    if new.status = 'completed' then
      new.completed_at := now();
      new.abandoned_at := null;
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

create or replace function public.fittrack_log_manual_strength_exercise(
  p_exercise_id text,
  p_exercise_source text,
  p_exercise_owner_id uuid,
  p_exercise_name text,
  p_estimated_duration_seconds bigint,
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
  expected_estimate numeric;
begin
  if current_owner is null then
    raise insufficient_privilege using message = 'Authentication required.';
  end if;
  if p_exercise_name is null or p_exercise_name <> btrim(p_exercise_name)
     or char_length(p_exercise_name) not between 1 and 100
     or p_estimated_duration_seconds not between 1 and 9007199254740991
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
         where c.id::text = p_exercise_id and c.user_id = current_owner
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

  select 3 * sum(s.repetitions)::numeric
         + 60 * (set_count - 1)
         + ceil(sum(s.weight_kg * s.repetitions) / 20)
    into expected_estimate
    from jsonb_to_recordset(p_sets) as s(
      repetitions integer, weight_kg numeric
    );
  if expected_estimate is distinct from p_estimated_duration_seconds::numeric then
    raise check_violation using message = 'Manual duration estimate does not match entered sets.';
  end if;

  insert into public.workout_sessions (
    owner_user_id, workout_name, started_at, completed_at, status,
    estimated_duration_seconds
  ) values (
    current_owner, p_exercise_name, now(), now(), 'completed',
    p_estimated_duration_seconds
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
    weight_kg, is_completed, notes
  )
  select current_owner, created_exercise.id, s.set_number, s.repetitions,
         s.weight_kg, true, s.notes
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
  delete from public.workout_sessions
   where id = p_session_id
     and owner_user_id = current_owner
     and status = 'completed'
     and estimated_duration_seconds is not null;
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
