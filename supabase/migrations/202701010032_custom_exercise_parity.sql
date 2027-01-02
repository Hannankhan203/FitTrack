-- Source only: review and apply through the normal migration deployment process.
-- No remote database operations are performed by this file.
--
-- Phase 2 custom exercise parity:
-- - Adds optional default_rest_seconds (15..600s, null for cardio/unset).
-- - Adds optional safety_tips and common_mistakes text arrays (default '{}').
-- - Adds nullable canonical primary_muscle_groups and secondary_muscle_groups
--   text arrays (null preserved on legacy rows so taxonomy inference remains
--   backward-compatible without mutating historical records).
-- - Enforces bounded array cardinalities, item text lengths, canonical muscle
--   ID allowlists, no primary/secondary canonical overlap, and cardio
--   category_id/exercise_type compatibility without weakening RLS or grants.

create or replace function public.fittrack_text_array_max_length(
  p_values text[],
  p_max_length integer
)
returns boolean
language sql
immutable
parallel safe
set search_path = pg_catalog, public
as $$
  select coalesce(
    bool_and(char_length(item) <= p_max_length),
    true
  )
  from unnest(p_values) as items(item);
$$;

revoke all on function public.fittrack_text_array_max_length(text[], integer)
  from public, anon;
grant execute on function public.fittrack_text_array_max_length(text[], integer)
  to authenticated;

alter table public.custom_exercises
  add column if not exists default_rest_seconds integer;
alter table public.custom_exercises
  add column if not exists safety_tips text[] not null default '{}';
alter table public.custom_exercises
  add column if not exists common_mistakes text[] not null default '{}';
alter table public.custom_exercises
  add column if not exists primary_muscle_groups text[];
alter table public.custom_exercises
  add column if not exists secondary_muscle_groups text[];

do $$ begin
  alter table public.custom_exercises
    add constraint custom_exercises_default_rest_seconds_check
    check (
      default_rest_seconds is null
      or default_rest_seconds between 15 and 600
    );
exception when duplicate_object then null; end $$;

do $$ begin
  alter table public.custom_exercises
    add constraint custom_exercises_safety_tips_check
    check (
      cardinality(safety_tips) <= 10
      and array_position(safety_tips, null) is null
      and public.fittrack_is_trimmed_nonempty_text_array(safety_tips)
      and public.fittrack_text_array_max_length(safety_tips, 300)
    );
exception when duplicate_object then null; end $$;

do $$ begin
  alter table public.custom_exercises
    add constraint custom_exercises_common_mistakes_check
    check (
      cardinality(common_mistakes) <= 10
      and array_position(common_mistakes, null) is null
      and public.fittrack_is_trimmed_nonempty_text_array(common_mistakes)
      and public.fittrack_text_array_max_length(common_mistakes, 300)
    );
exception when duplicate_object then null; end $$;

do $$ begin
  alter table public.custom_exercises
    add constraint custom_exercises_primary_muscle_groups_check
    check (
      primary_muscle_groups is null
      or (
        cardinality(primary_muscle_groups) <= 10
        and array_position(primary_muscle_groups, null) is null
        and primary_muscle_groups <@ array[
          'chest', 'upper_chest',
          'anterior_deltoids', 'lateral_deltoids', 'posterior_deltoids', 'rotator_cuff',
          'lats', 'upper_back', 'mid_back', 'trapezius', 'upper_trapezius', 'erector_spinae',
          'biceps', 'brachialis', 'brachioradialis', 'triceps',
          'forearms', 'forearm_flexors', 'forearm_extensors',
          'quadriceps', 'hamstrings', 'glutes', 'adductors', 'hip_flexors',
          'calves', 'gastrocnemius', 'soleus', 'foot_stabilizers',
          'core', 'obliques'
        ]::text[]
      )
    );
exception when duplicate_object then null; end $$;

do $$ begin
  alter table public.custom_exercises
    add constraint custom_exercises_secondary_muscle_groups_check
    check (
      secondary_muscle_groups is null
      or (
        cardinality(secondary_muscle_groups) <= 10
        and array_position(secondary_muscle_groups, null) is null
        and secondary_muscle_groups <@ array[
          'chest', 'upper_chest',
          'anterior_deltoids', 'lateral_deltoids', 'posterior_deltoids', 'rotator_cuff',
          'lats', 'upper_back', 'mid_back', 'trapezius', 'upper_trapezius', 'erector_spinae',
          'biceps', 'brachialis', 'brachioradialis', 'triceps',
          'forearms', 'forearm_flexors', 'forearm_extensors',
          'quadriceps', 'hamstrings', 'glutes', 'adductors', 'hip_flexors',
          'calves', 'gastrocnemius', 'soleus', 'foot_stabilizers',
          'core', 'obliques'
        ]::text[]
      )
    );
exception when duplicate_object then null; end $$;

do $$ begin
  alter table public.custom_exercises
    add constraint custom_exercises_muscle_groups_no_overlap_check
    check (
      primary_muscle_groups is null
      or secondary_muscle_groups is null
      or not (primary_muscle_groups && secondary_muscle_groups)
    );
exception when duplicate_object then null; end $$;

do $$ begin
  alter table public.custom_exercises
    add constraint custom_exercises_secondary_muscles_count_check
    check (cardinality(secondary_muscles) <= 10) not valid;
exception when duplicate_object then null; end $$;

do $$ begin
  alter table public.custom_exercises
    add constraint custom_exercises_cardio_consistency_check
    check (
      (category_id = 'cardio') = (exercise_type = 'cardio')
      and (
        exercise_type <> 'cardio'
        or (
          default_load_type is null
          and default_load_basis is null
          and default_rest_seconds is null
        )
      )
    ) not valid;
exception when duplicate_object then null; end $$;
