-- Optional Exercise Library references on cardio_activities and cardio-type
-- exclusion in single-exercise manual strength logging.
-- Source only: review and apply through the normal migration deployment process.
--
-- Built-in exercises live in the bundled Dart ExerciseCatalog rather than a
-- database table, matching migration 202612080004_workout_foundation.sql.
-- The database enforces polymorphic reference shape, snapshot integrity, and
-- ownership/type validation for custom exercises; catalog membership and
-- built-in cardio type validation are enforced by the domain repository.
--
-- No foreign key points to public.custom_exercises so deleting a custom
-- exercise never cascades to delete historical cardio_activities rows or
-- blocks custom exercise deletion.

alter table public.cardio_activities
  add column if not exists exercise_id text,
  add column if not exists exercise_source text,
  add column if not exists exercise_owner_id uuid,
  add column if not exists exercise_name_snapshot text;

do $$ begin
  alter table public.cardio_activities
    add constraint cardio_activities_exercise_reference_check
    check (
      (
        exercise_id is null
        and exercise_source is null
        and exercise_owner_id is null
        and exercise_name_snapshot is null
      )
      or (
        exercise_source is not null
        and exercise_source = 'built_in'
        and exercise_owner_id is null
        and exercise_id is not null
        and char_length(exercise_id) <= 100
        and exercise_id ~ '^[a-z0-9]+(_[a-z0-9]+)*$'
        and exercise_name_snapshot is not null
        and exercise_name_snapshot = btrim(exercise_name_snapshot, E' \t\n\r')
        and char_length(exercise_name_snapshot) between 1 and 100
      )
      or (
        exercise_source is not null
        and exercise_source = 'custom'
        and exercise_owner_id is not null
        and exercise_owner_id = owner_user_id
        and exercise_id is not null
        and char_length(exercise_id) <= 100
        and exercise_id ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
        and exercise_name_snapshot is not null
        and exercise_name_snapshot = btrim(exercise_name_snapshot, E' \t\n\r')
        and char_length(exercise_name_snapshot) between 1 and 100
      )
    );
exception when duplicate_object then null; end $$;

create index if not exists cardio_activities_owner_exercise_idx
  on public.cardio_activities (owner_user_id, exercise_source, exercise_id)
  where exercise_id is not null;

-- Enforce custom exercise ownership and cardio exercise type on insert or when
-- the linked exercise reference changes. Edits to unrelated fields on a
-- historical row whose custom exercise was later renamed or deleted remain
-- allowed and retain the saved reference and name snapshot.
create or replace function public.fittrack_validate_cardio_exercise_reference()
returns trigger
language plpgsql
security invoker
set search_path = pg_catalog, public
as $$
declare
  current_owner uuid := (select auth.uid());
  reference_changed boolean;
  matched_exercise_name text;
  matched_exercise_type text;
begin
  if new.exercise_source is null then
    return new;
  end if;

  if new.exercise_source <> 'custom' then
    return new;
  end if;

  reference_changed := tg_op = 'INSERT'
    or new.exercise_source is distinct from old.exercise_source
    or new.exercise_id is distinct from old.exercise_id
    or new.exercise_owner_id is distinct from old.exercise_owner_id;

  if not reference_changed then
    return new;
  end if;

  if current_owner is not null and new.owner_user_id is distinct from current_owner then
    raise insufficient_privilege using message = 'Ownership mismatch.';
  end if;

  if new.exercise_owner_id is null
     or new.exercise_owner_id is distinct from new.owner_user_id
     or new.exercise_id is null
     or new.exercise_name_snapshot is null
     or new.exercise_name_snapshot <> btrim(new.exercise_name_snapshot, E' \t\n\r')
     or char_length(new.exercise_name_snapshot) not between 1 and 100 then
    raise check_violation using message = 'Invalid cardio exercise reference.';
  end if;

  select c.name, c.exercise_type
    into matched_exercise_name, matched_exercise_type
    from public.custom_exercises c
   where c.id::text = new.exercise_id
     and c.user_id = new.owner_user_id;

  if not found then
    raise insufficient_privilege using message = 'Custom exercise unavailable.';
  end if;

  if matched_exercise_type <> 'cardio' then
    raise check_violation using message = 'Custom exercise must be cardio.';
  end if;

  -- Persist the authoritative database name as the historical snapshot.
  new.exercise_name_snapshot := matched_exercise_name;
  return new;
end;
$$;

revoke all on function public.fittrack_validate_cardio_exercise_reference()
  from public, anon, authenticated;

drop trigger if exists cardio_activities_validate_exercise_reference
  on public.cardio_activities;
create trigger cardio_activities_validate_exercise_reference
before insert or update on public.cardio_activities
for each row execute function public.fittrack_validate_cardio_exercise_reference();

-- Align single-exercise manual strength logging with batch template logging
-- (migration 018) by rejecting custom cardio exercises.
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
    recorded_duration_seconds, is_manual_log
  ) values (
    current_owner, p_exercise_name, now(), now(), 'completed',
    p_recorded_duration_seconds, true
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
