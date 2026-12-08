-- User-owned custom exercises. Built-in catalog entries stay bundled in Flutter.
create or replace function public.fittrack_is_trimmed_nonempty_text_array(
  p_values text[]
)
returns boolean
language sql
immutable
parallel safe
set search_path = pg_catalog, public
as $$
  select coalesce(
    bool_and(item = btrim(item, E' \t\n\r') and char_length(item) > 0),
    true
  )
  from unnest(p_values) as items(item);
$$;

create table if not exists public.custom_exercises (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  name text not null check (
    name = btrim(name, E' \t\n\r') and char_length(name) between 1 and 100
  ),
  category_id text not null check (category_id in (
    'chest', 'back', 'shoulders', 'biceps', 'triceps', 'forearms',
    'legs', 'glutes', 'calves', 'core', 'cardio', 'full_body'
  )),
  description text not null check (
    description = btrim(description, E' \t\n\r') and char_length(description) between 1 and 600
  ),
  instructions text[] not null check (
    cardinality(instructions) between 2 and 20 and
    array_position(instructions, null) is null and
    public.fittrack_is_trimmed_nonempty_text_array(instructions)
  ),
  primary_muscles text[] not null check (
    cardinality(primary_muscles) between 1 and 10 and
    array_position(primary_muscles, null) is null and
    public.fittrack_is_trimmed_nonempty_text_array(primary_muscles)
  ),
  secondary_muscles text[] not null default '{}',
  equipment text[] not null default '{}',
  difficulty text not null check (difficulty in ('beginner', 'intermediate', 'advanced')),
  exercise_type text not null check (exercise_type in ('strength', 'cardio', 'bodyweight')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (
    array_position(secondary_muscles, null) is null and
    public.fittrack_is_trimmed_nonempty_text_array(secondary_muscles)
  ),
  check (array_position(equipment, null) is null),
  check (equipment <@ array[
    'none', 'barbell', 'dumbbell', 'cable_machine', 'machine', 'bench',
    'pull_up_bar', 'kettlebell', 'resistance_band', 'jump_rope', 'treadmill',
    'stationary_bike', 'rower', 'medicine_ball', 'weight_plate'
  ]::text[])
);

create index if not exists custom_exercises_owner_name_idx
  on public.custom_exercises (user_id, lower(name));

drop trigger if exists custom_exercises_set_updated_at on public.custom_exercises;
create trigger custom_exercises_set_updated_at
before update on public.custom_exercises
for each row execute function public.fittrack_set_updated_at();

alter table public.custom_exercises enable row level security;
revoke all on table public.custom_exercises from anon;
grant select, insert, update, delete on table public.custom_exercises to authenticated;

drop policy if exists custom_exercises_owner_access on public.custom_exercises;
create policy custom_exercises_owner_access on public.custom_exercises
for all to authenticated
using ((select auth.uid()) = user_id)
with check ((select auth.uid()) = user_id);
