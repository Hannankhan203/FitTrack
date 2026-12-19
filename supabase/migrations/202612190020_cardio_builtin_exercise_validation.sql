-- Enforce bundled built-in cardio catalog membership and canonical snapshot
-- names for direct writes to public.cardio_activities.
-- Source only: review and apply through the normal migration deployment process.
--
-- Migration 202612190019_cardio_exercise_references.sql enforces ownership,
-- cardio type, and authoritative name snapshots for custom exercises, but
-- returned early for exercise_source = 'built_in'. Because authenticated users
-- hold direct INSERT/UPDATE grants on public.cardio_activities (protected by
-- owner RLS), a client bypassing SupabaseCardioActivityRepository could store
-- a nonexistent or non-cardio built-in exercise_id or a spoofed snapshot name.
--
-- Maintenance note: keep the built-in cardio IDs and canonical names below in
-- sync with the ExerciseType.cardio entries in
-- lib/features/workouts/data/exercise_catalog.dart.

create or replace function public.fittrack_validate_cardio_exercise_reference()
returns trigger
language plpgsql
security invoker
set search_path = pg_catalog, public
as $$
declare
  current_owner uuid := (select auth.uid());
  reference_changed boolean;
  snapshot_changed boolean;
  matched_exercise_name text;
  matched_exercise_type text;
  canonical_built_in_name text;
begin
  if new.exercise_source is null then
    return new;
  end if;

  reference_changed := tg_op = 'INSERT'
    or new.exercise_source is distinct from old.exercise_source
    or new.exercise_id is distinct from old.exercise_id
    or new.exercise_owner_id is distinct from old.exercise_owner_id;

  snapshot_changed := tg_op = 'INSERT'
    or new.exercise_name_snapshot is distinct from old.exercise_name_snapshot;

  if not reference_changed and not snapshot_changed then
    return new;
  end if;

  if current_owner is not null and new.owner_user_id is distinct from current_owner then
    raise insufficient_privilege using message = 'Ownership mismatch.';
  end if;

  if new.exercise_source = 'built_in' then
    if new.exercise_owner_id is not null
       or new.exercise_id is null
       or new.exercise_name_snapshot is null
       or new.exercise_name_snapshot <> btrim(new.exercise_name_snapshot, E' \t\n\r')
       or char_length(new.exercise_name_snapshot) not between 1 and 100 then
      raise check_violation using message = 'Invalid cardio exercise reference.';
    end if;

    canonical_built_in_name := case new.exercise_id
      when 'treadmill_brisk_walk' then 'Treadmill Brisk Walk'
      when 'stationary_bike' then 'Stationary Bike'
      when 'rowing_machine' then 'Rowing Machine'
      when 'jump_rope' then 'Jump Rope'
      else null
    end;

    if canonical_built_in_name is null then
      raise check_violation using message = 'Built-in cardio exercise unavailable.';
    end if;

    -- Persist the canonical bundled catalog name instead of trusting client input.
    new.exercise_name_snapshot := canonical_built_in_name;
    return new;
  end if;

  if new.exercise_source <> 'custom' then
    raise check_violation using message = 'Invalid cardio exercise source.';
  end if;

  if not reference_changed then
    -- Preserve historical snapshot on unrelated updates; reject direct snapshot
    -- tampering when the custom exercise reference itself did not change.
    raise check_violation using message = 'Historical exercise snapshot cannot be edited directly.';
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
