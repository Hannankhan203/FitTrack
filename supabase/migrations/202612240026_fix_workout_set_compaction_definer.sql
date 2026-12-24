-- Additive fix for public.fittrack_compact_workout_set_numbers().
-- Queued AFTER DELETE triggers from foreign-key cascades run outside the
-- referential-integrity trigger frame, so the prior caller-context execution
-- failed with SQLSTATE 42501 when Auth-user deletion lacked SELECT privileges
-- on public.workout_session_exercises and public.workout_sessions.
-- Running as SECURITY DEFINER with a pinned search_path lets the trigger check
-- session status and compact sets scoped strictly to OLD.session_exercise_id
-- and OLD.owner_user_id without expanding table grants or changing RLS.
create or replace function public.fittrack_compact_workout_set_numbers()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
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

revoke all on function public.fittrack_compact_workout_set_numbers()
  from public, anon, authenticated;
