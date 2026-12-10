-- Source-only account-deletion progress. Deploy only after review and after
-- the delete-account Edge Function has been configured in the project.
-- Intentionally has no auth.users FK so the terminal status survives deletion.
create table if not exists public.account_deletion_operations (
  operation_id uuid primary key,
  owner_user_id uuid unique,
  status text not null check (status in (
    'request_accepted', 'storage_cleanup_in_progress',
    'storage_cleanup_completed', 'database_cleanup_in_progress',
    'database_cleanup_completed', 'auth_deletion_in_progress',
    'retryable_failure', 'completed'
  )),
  storage_cleanup_completed boolean not null default false,
  database_cleanup_completed boolean not null default false,
  auth_deletion_completed boolean not null default false,
  last_error_code text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  completed_at timestamptz,
  check ((status = 'completed') = auth_deletion_completed),
  check (last_error_code is null or last_error_code ~ '^[a-z_]{1,64}$')
);

create index if not exists account_deletion_operations_owner_idx
  on public.account_deletion_operations(owner_user_id)
  where owner_user_id is not null;

alter table public.account_deletion_operations enable row level security;
revoke all on table public.account_deletion_operations from public, anon,
  authenticated;
grant all on table public.account_deletion_operations to service_role;

-- Once a request is accepted, block ordinary authenticated reads and writes
-- across account data so concurrent sessions cannot recreate rows during
-- cleanup. The service-role Edge Function bypasses RLS and can finish safely.
create or replace function public.fittrack_account_deletion_in_progress()
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public
as $$
  select exists (
    select 1
    from public.account_deletion_operations operation
    where operation.owner_user_id = (select auth.uid())
      and operation.status <> 'completed'
  );
$$;
revoke all on function public.fittrack_account_deletion_in_progress()
  from public, anon;
grant execute on function public.fittrack_account_deletion_in_progress()
  to authenticated;

drop policy if exists profiles_deletion_freeze on public.profiles;
create policy profiles_deletion_freeze on public.profiles as restrictive
  for all to authenticated
  using (not public.fittrack_account_deletion_in_progress())
  with check (not public.fittrack_account_deletion_in_progress());
drop policy if exists fitness_profiles_deletion_freeze on public.fitness_profiles;
create policy fitness_profiles_deletion_freeze on public.fitness_profiles as restrictive
  for all to authenticated
  using (not public.fittrack_account_deletion_in_progress())
  with check (not public.fittrack_account_deletion_in_progress());
drop policy if exists fitness_targets_deletion_freeze on public.fitness_targets;
create policy fitness_targets_deletion_freeze on public.fitness_targets as restrictive
  for all to authenticated
  using (not public.fittrack_account_deletion_in_progress())
  with check (not public.fittrack_account_deletion_in_progress());
drop policy if exists custom_exercises_deletion_freeze on public.custom_exercises;
create policy custom_exercises_deletion_freeze on public.custom_exercises as restrictive
  for all to authenticated
  using (not public.fittrack_account_deletion_in_progress())
  with check (not public.fittrack_account_deletion_in_progress());
drop policy if exists workout_templates_deletion_freeze on public.workout_templates;
create policy workout_templates_deletion_freeze on public.workout_templates as restrictive
  for all to authenticated
  using (not public.fittrack_account_deletion_in_progress())
  with check (not public.fittrack_account_deletion_in_progress());
drop policy if exists workout_template_exercises_deletion_freeze on public.workout_template_exercises;
create policy workout_template_exercises_deletion_freeze on public.workout_template_exercises as restrictive
  for all to authenticated
  using (not public.fittrack_account_deletion_in_progress())
  with check (not public.fittrack_account_deletion_in_progress());
drop policy if exists workout_sessions_deletion_freeze on public.workout_sessions;
create policy workout_sessions_deletion_freeze on public.workout_sessions as restrictive
  for all to authenticated
  using (not public.fittrack_account_deletion_in_progress())
  with check (not public.fittrack_account_deletion_in_progress());
drop policy if exists workout_session_exercises_deletion_freeze on public.workout_session_exercises;
create policy workout_session_exercises_deletion_freeze on public.workout_session_exercises as restrictive
  for all to authenticated
  using (not public.fittrack_account_deletion_in_progress())
  with check (not public.fittrack_account_deletion_in_progress());
drop policy if exists workout_sets_deletion_freeze on public.workout_sets;
create policy workout_sets_deletion_freeze on public.workout_sets as restrictive
  for all to authenticated
  using (not public.fittrack_account_deletion_in_progress())
  with check (not public.fittrack_account_deletion_in_progress());
drop policy if exists cardio_activities_deletion_freeze on public.cardio_activities;
create policy cardio_activities_deletion_freeze on public.cardio_activities as restrictive
  for all to authenticated
  using (not public.fittrack_account_deletion_in_progress())
  with check (not public.fittrack_account_deletion_in_progress());
drop policy if exists daily_step_records_deletion_freeze on public.daily_step_records;
create policy daily_step_records_deletion_freeze on public.daily_step_records as restrictive
  for all to authenticated
  using (not public.fittrack_account_deletion_in_progress())
  with check (not public.fittrack_account_deletion_in_progress());
drop policy if exists daily_step_goals_deletion_freeze on public.daily_step_goals;
create policy daily_step_goals_deletion_freeze on public.daily_step_goals as restrictive
  for all to authenticated
  using (not public.fittrack_account_deletion_in_progress())
  with check (not public.fittrack_account_deletion_in_progress());
drop policy if exists food_items_deletion_freeze on public.food_items;
create policy food_items_deletion_freeze on public.food_items as restrictive
  for all to authenticated
  using (not public.fittrack_account_deletion_in_progress())
  with check (not public.fittrack_account_deletion_in_progress());
drop policy if exists meal_entries_deletion_freeze on public.meal_entries;
create policy meal_entries_deletion_freeze on public.meal_entries as restrictive
  for all to authenticated
  using (not public.fittrack_account_deletion_in_progress())
  with check (not public.fittrack_account_deletion_in_progress());
drop policy if exists nutrition_daily_goals_deletion_freeze on public.nutrition_daily_goals;
create policy nutrition_daily_goals_deletion_freeze on public.nutrition_daily_goals as restrictive
  for all to authenticated
  using (not public.fittrack_account_deletion_in_progress())
  with check (not public.fittrack_account_deletion_in_progress());
drop policy if exists hydration_entries_deletion_freeze on public.hydration_entries;
create policy hydration_entries_deletion_freeze on public.hydration_entries as restrictive
  for all to authenticated
  using (not public.fittrack_account_deletion_in_progress())
  with check (not public.fittrack_account_deletion_in_progress());
drop policy if exists hydration_daily_goals_deletion_freeze on public.hydration_daily_goals;
create policy hydration_daily_goals_deletion_freeze on public.hydration_daily_goals as restrictive
  for all to authenticated
  using (not public.fittrack_account_deletion_in_progress())
  with check (not public.fittrack_account_deletion_in_progress());
drop policy if exists weight_records_deletion_freeze on public.weight_records;
create policy weight_records_deletion_freeze on public.weight_records as restrictive
  for all to authenticated
  using (not public.fittrack_account_deletion_in_progress())
  with check (not public.fittrack_account_deletion_in_progress());
drop policy if exists weight_goals_deletion_freeze on public.weight_goals;
create policy weight_goals_deletion_freeze on public.weight_goals as restrictive
  for all to authenticated
  using (not public.fittrack_account_deletion_in_progress())
  with check (not public.fittrack_account_deletion_in_progress());
drop policy if exists progress_photos_deletion_freeze on public.progress_photos;
create policy progress_photos_deletion_freeze on public.progress_photos as restrictive
  for all to authenticated
  using (not public.fittrack_account_deletion_in_progress())
  with check (not public.fittrack_account_deletion_in_progress());

-- Storage has its own RLS boundary. Without this restriction an authenticated
-- client could upload a new object after the Edge Function's bucket sweep but
-- before Auth deletion, leaving an ownerless private object behind.
drop policy if exists progress_photos_storage_deletion_freeze
  on storage.objects;
create policy progress_photos_storage_deletion_freeze
on storage.objects as restrictive for all to authenticated
using (
  bucket_id <> 'progress-photos'
  or not public.fittrack_account_deletion_in_progress()
)
with check (
  bucket_id <> 'progress-photos'
  or not public.fittrack_account_deletion_in_progress()
);
