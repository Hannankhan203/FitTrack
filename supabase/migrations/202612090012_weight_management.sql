-- Source-only weight-management foundation. Review and deploy separately;
-- never execute this migration as part of app startup or automated tests.

create table if not exists public.weight_records (
  id uuid primary key default gen_random_uuid(),
  owner_user_id uuid not null references auth.users(id) on delete cascade,
  weight_kg numeric(6, 2) not null
    constraint weight_records_weight_range
    check (weight_kg > 0 and weight_kg <= 1000 and
           weight_kg::text not in ('NaN', 'Infinity', '-Infinity')),
  measured_on date not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint weight_records_one_per_day unique (owner_user_id, measured_on)
);

create index if not exists weight_records_owner_history_idx
  on public.weight_records(owner_user_id, measured_on desc, id desc);

drop trigger if exists weight_records_set_updated_at on public.weight_records;
create trigger weight_records_set_updated_at
before update on public.weight_records
for each row execute function public.fittrack_set_updated_at();

alter table public.weight_records enable row level security;
revoke all on table public.weight_records from public, anon;
grant select, insert, update, delete on table public.weight_records
  to authenticated;
drop policy if exists weight_records_owner_access on public.weight_records;
create policy weight_records_owner_access
on public.weight_records for all to authenticated
using ((select auth.uid()) = owner_user_id)
with check ((select auth.uid()) = owner_user_id);

create table if not exists public.weight_goals (
  id uuid primary key default gen_random_uuid(),
  owner_user_id uuid not null unique references auth.users(id) on delete cascade,
  target_weight_kg numeric(6, 2) not null
    constraint weight_goals_target_range
    check (target_weight_kg > 0 and target_weight_kg <= 1000 and
           target_weight_kg::text not in ('NaN', 'Infinity', '-Infinity')),
  goal_created_on date not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

drop trigger if exists weight_goals_set_updated_at on public.weight_goals;
create trigger weight_goals_set_updated_at
before update on public.weight_goals
for each row execute function public.fittrack_set_updated_at();

alter table public.weight_goals enable row level security;
revoke all on table public.weight_goals from public, anon;
grant select, insert, update on table public.weight_goals to authenticated;
drop policy if exists weight_goals_owner_access on public.weight_goals;
create policy weight_goals_owner_access
on public.weight_goals for all to authenticated
using ((select auth.uid()) = owner_user_id)
with check ((select auth.uid()) = owner_user_id);
