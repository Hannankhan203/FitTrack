-- Effective-dated daily step goal history for accurate dynamic streaks.
--
-- Preserves the existing public.daily_step_goals table unchanged for backward
-- compatibility while storing one historical target per (owner_user_id,
-- effective_date).
--
-- Deliberately performs NO speculative backfill of prior dates from
-- public.daily_step_goals because existing single-row goals do not preserve
-- when earlier target changes took effect. Historical streak evaluation remains
-- conservative until explicit effective-dated entries exist.

create table if not exists public.daily_step_goal_history (
  id uuid primary key default gen_random_uuid(),
  owner_user_id uuid not null references auth.users(id) on delete cascade,
  effective_date date not null,
  daily_target integer not null check (daily_target between 1 and 100000),
  created_at timestamptz not null default timezone('utc', now()),
  updated_at timestamptz not null default timezone('utc', now()),
  unique (owner_user_id, effective_date)
);

create index if not exists daily_step_goal_history_owner_date_idx
  on public.daily_step_goal_history(owner_user_id, effective_date desc, id desc);

drop trigger if exists daily_step_goal_history_set_updated_at
  on public.daily_step_goal_history;
create trigger daily_step_goal_history_set_updated_at
before update on public.daily_step_goal_history
for each row execute function public.fittrack_set_updated_at();

create or replace function public.fittrack_validate_daily_step_goal_history_date()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.effective_date > ((pg_catalog.statement_timestamp() at time zone 'utc')::date + 1) then
    raise exception 'effective_date cannot be in the future'
      using errcode = '22007';
  end if;
  return new;
end;
$$;

revoke all on function public.fittrack_validate_daily_step_goal_history_date()
  from public, anon, authenticated;

drop trigger if exists daily_step_goal_history_validate_effective_date
  on public.daily_step_goal_history;
create trigger daily_step_goal_history_validate_effective_date
before insert or update of effective_date on public.daily_step_goal_history
for each row execute function public.fittrack_validate_daily_step_goal_history_date();

alter table public.daily_step_goal_history enable row level security;

revoke all privileges on table public.daily_step_goal_history from public, anon;
revoke truncate, trigger, references, maintain on table public.daily_step_goal_history from authenticated;
grant select, insert, update, delete on table public.daily_step_goal_history
  to authenticated;

drop policy if exists daily_step_goal_history_owner_access
  on public.daily_step_goal_history;
create policy daily_step_goal_history_owner_access
on public.daily_step_goal_history for all to authenticated
using ((select auth.uid()) = owner_user_id)
with check ((select auth.uid()) = owner_user_id);

drop policy if exists daily_step_goal_history_deletion_freeze
  on public.daily_step_goal_history;
create policy daily_step_goal_history_deletion_freeze
on public.daily_step_goal_history as restrictive
for all to authenticated
using (not public.fittrack_account_deletion_in_progress())
with check (not public.fittrack_account_deletion_in_progress());
