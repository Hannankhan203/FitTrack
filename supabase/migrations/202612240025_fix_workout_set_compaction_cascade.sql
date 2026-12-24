-- Additive fix for public.fittrack_compact_workout_set_numbers().
-- Nested deletes fired by foreign-key cascades (pg_trigger_depth() > 1) return
-- OLD immediately before querying public.workout_session_exercises or updating
-- public.workout_sets, avoiding unnecessary compaction and caller-privilege
-- failures during Auth-user cascading deletes while keeping the existing
-- trigger binding, invoker execution mode, grants, and policies unchanged.
create or replace function public.fittrack_compact_workout_set_numbers()
returns trigger
language plpgsql
set search_path = pg_catalog, public
as $$
begin
  if pg_trigger_depth() > 1 then
    return old;
  end if;
  if exists (select 1 from public.workout_session_exercises e
    join public.workout_sessions s on s.id = e.session_id and s.owner_user_id = e.owner_user_id
    where e.id = old.session_exercise_id and e.owner_user_id = old.owner_user_id
      and s.status = 'unfinished') then
    update public.workout_sets set set_number = set_number + 1000000
      where session_exercise_id = old.session_exercise_id and owner_user_id = old.owner_user_id
        and set_number > old.set_number;
    update public.workout_sets set set_number = set_number - 1000001
      where session_exercise_id = old.session_exercise_id and owner_user_id = old.owner_user_id
        and set_number > 1000000 + old.set_number;
  end if;
  return old;
end;
$$;
