-- Source-only foundation for user-recorded hydration. Do not apply without a
-- separately reviewed deployment. Quantities are stored as integer ml.

create table if not exists public.hydration_entries (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  amount_ml integer not null constraint hydration_entry_amount_range
    check (amount_ml between 1 and 5000),
  consumed_date date not null,
  consumed_at timestamptz not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists hydration_entries_owner_date_history_idx
  on public.hydration_entries(user_id, consumed_date desc, id desc);

drop trigger if exists hydration_entries_set_updated_at
  on public.hydration_entries;
create trigger hydration_entries_set_updated_at
before update on public.hydration_entries
for each row execute function public.fittrack_set_updated_at();

alter table public.hydration_entries enable row level security;
revoke all on table public.hydration_entries from public, anon;
grant select, insert, update, delete on table public.hydration_entries
  to authenticated;
drop policy if exists hydration_entries_owner_access
  on public.hydration_entries;
create policy hydration_entries_owner_access
on public.hydration_entries for all to authenticated
using ((select auth.uid()) = user_id)
with check ((select auth.uid()) = user_id);

create table if not exists public.hydration_daily_goals (
  user_id uuid primary key references auth.users(id) on delete cascade,
  target_ml integer not null constraint hydration_goal_target_range
    check (target_ml between 1 and 15000),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

drop trigger if exists hydration_daily_goals_set_updated_at
  on public.hydration_daily_goals;
create trigger hydration_daily_goals_set_updated_at
before update on public.hydration_daily_goals
for each row execute function public.fittrack_set_updated_at();

alter table public.hydration_daily_goals enable row level security;
revoke all on table public.hydration_daily_goals from public, anon;
grant select, insert, update on table public.hydration_daily_goals
  to authenticated;
drop policy if exists hydration_daily_goals_owner_access
  on public.hydration_daily_goals;
create policy hydration_daily_goals_owner_access
on public.hydration_daily_goals for all to authenticated
using ((select auth.uid()) = user_id)
with check ((select auth.uid()) = user_id);
