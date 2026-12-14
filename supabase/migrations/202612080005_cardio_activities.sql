-- Owner-scoped cardio activity foundation. Review and apply through a planned
-- migration deployment only; this source has not been run against Supabase.
-- Depends on public.fittrack_set_updated_at() from migration 001.

create table if not exists public.cardio_activities (
  id uuid primary key default gen_random_uuid(),
  owner_user_id uuid not null references auth.users(id) on delete cascade,
  activity_type_id text not null check (activity_type_id in (
    'running', 'treadmill', 'walking', 'outdoor_cycling',
    'stationary_cycling', 'swimming', 'elliptical', 'rowing', 'hiking',
    'stair_climbing', 'jump_rope', 'other'
  )),
  title text check (
    title is null or (
      title = btrim(title, E' \t\n\r') and char_length(title) between 1 and 100
    )
  ),
  activity_at timestamptz not null,
  -- Seconds are transported as Dart Web/JSON integers; keep the persisted
  -- domain bound at JavaScript's exact-integer maximum (2^53 - 1).
  duration_seconds bigint not null
    constraint cardio_activities_duration_seconds_safe_range
    check (duration_seconds between 1 and 9007199254740991),
  distance_km double precision check (
    distance_km is null or (
      distance_km >= 0 and
      distance_km::text not in ('NaN', 'Infinity', '-Infinity')
    )
  ),
  calories_burned_kcal integer check (
    calories_burned_kcal is null or calories_burned_kcal >= 0
  ),
  notes text check (
    notes is null or (
      notes = btrim(notes, E' \t\n\r') and char_length(notes) <= 1000
    )
  ),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (id, owner_user_id)
);

create index if not exists cardio_activities_owner_date_idx
  on public.cardio_activities(owner_user_id, activity_at desc, id desc);

drop trigger if exists cardio_activities_set_updated_at
  on public.cardio_activities;
create trigger cardio_activities_set_updated_at
before update on public.cardio_activities
for each row execute function public.fittrack_set_updated_at();

alter table public.cardio_activities enable row level security;
revoke all on table public.cardio_activities from public, anon;
grant select, insert, update, delete on table public.cardio_activities
  to authenticated;

drop policy if exists cardio_activities_owner_access
  on public.cardio_activities;
create policy cardio_activities_owner_access
on public.cardio_activities for all to authenticated
using ((select auth.uid()) = owner_user_id)
with check ((select auth.uid()) = owner_user_id);
