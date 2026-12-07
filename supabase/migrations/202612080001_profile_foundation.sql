-- FitTrack profile foundation. Apply manually in a reviewed deployment step;
-- this repository task does not execute migrations against a Supabase project.

create table if not exists public.profiles (
  user_id uuid primary key references auth.users (id) on delete cascade,
  full_name text not null
    check (char_length(btrim(full_name)) between 1 and 100),
  date_of_birth date,
  gender text
    check (gender is null or char_length(btrim(gender)) between 1 and 80),
  height_cm numeric(7, 2)
    check (height_cm is null or height_cm > 0),
  preferred_measurement_unit text not null
    check (preferred_measurement_unit in ('metric', 'imperial')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.fitness_profiles (
  user_id uuid primary key references auth.users (id) on delete cascade,
  current_weight_kg numeric(9, 2)
    check (current_weight_kg is null or current_weight_kg > 0),
  preferred_weight_unit text not null
    check (preferred_weight_unit in ('kg', 'lb')),
  activity_level text
    check (activity_level is null or activity_level in (
      'sedentary', 'lightly_active', 'moderately_active',
      'very_active', 'extra_active'
    )),
  experience_level text
    check (experience_level is null or experience_level in (
      'beginner', 'intermediate', 'advanced'
    )),
  goal_category text
    check (goal_category is null or goal_category in (
      'lose_weight', 'gain_muscle', 'maintain_weight',
      'improve_general_fitness'
    )),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.fitness_targets (
  user_id uuid primary key references auth.users (id) on delete cascade,
  current_weight_kg numeric(9, 2)
    check (current_weight_kg is null or current_weight_kg > 0),
  target_weight_kg numeric(9, 2)
    check (target_weight_kg is null or target_weight_kg > 0),
  daily_calorie_target integer
    check (daily_calorie_target is null or daily_calorie_target > 0),
  daily_protein_target_grams integer
    check (daily_protein_target_grams is null or daily_protein_target_grams >= 0),
  daily_carbohydrate_target_grams integer
    check (daily_carbohydrate_target_grams is null or daily_carbohydrate_target_grams >= 0),
  daily_fat_target_grams integer
    check (daily_fat_target_grams is null or daily_fat_target_grams >= 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- Each table's user_id primary key already indexes the app's per-user reads.
create or replace function public.fittrack_set_updated_at()
returns trigger
language plpgsql
set search_path = pg_catalog, public
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

drop trigger if exists profiles_set_updated_at on public.profiles;
create trigger profiles_set_updated_at
before update on public.profiles
for each row execute function public.fittrack_set_updated_at();

drop trigger if exists fitness_profiles_set_updated_at on public.fitness_profiles;
create trigger fitness_profiles_set_updated_at
before update on public.fitness_profiles
for each row execute function public.fittrack_set_updated_at();

drop trigger if exists fitness_targets_set_updated_at on public.fitness_targets;
create trigger fitness_targets_set_updated_at
before update on public.fitness_targets
for each row execute function public.fittrack_set_updated_at();

alter table public.profiles enable row level security;
alter table public.fitness_profiles enable row level security;
alter table public.fitness_targets enable row level security;

revoke all on table public.profiles from anon;
revoke all on table public.fitness_profiles from anon;
revoke all on table public.fitness_targets from anon;
grant select, insert, update, delete on table public.profiles to authenticated;
grant select, insert, update, delete on table public.fitness_profiles to authenticated;
grant select, insert, update, delete on table public.fitness_targets to authenticated;

drop policy if exists profiles_owner_access on public.profiles;
create policy profiles_owner_access on public.profiles
for all to authenticated
using ((select auth.uid()) = user_id)
with check ((select auth.uid()) = user_id);

drop policy if exists fitness_profiles_owner_access on public.fitness_profiles;
create policy fitness_profiles_owner_access on public.fitness_profiles
for all to authenticated
using ((select auth.uid()) = user_id)
with check ((select auth.uid()) = user_id);

drop policy if exists fitness_targets_owner_access on public.fitness_targets;
create policy fitness_targets_owner_access on public.fitness_targets
for all to authenticated
using ((select auth.uid()) = user_id)
with check ((select auth.uid()) = user_id);
