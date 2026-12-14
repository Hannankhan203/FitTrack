-- Daily step records and one owner-scoped daily goal. Source only; apply only
-- after migrations 001 through 006 through a reviewed deployment process.

create table if not exists public.daily_step_records (
  id uuid primary key default gen_random_uuid(),
  owner_user_id uuid not null references auth.users(id) on delete cascade,
  record_date date not null,
  step_count integer not null check (step_count >= 0),
  recording_source text not null check (recording_source in (
    'manual', 'device', 'health_integration'
  )),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (owner_user_id, record_date)
);

create index if not exists daily_step_records_owner_date_idx
  on public.daily_step_records(owner_user_id, record_date desc, id desc);

drop trigger if exists daily_step_records_set_updated_at
  on public.daily_step_records;
create trigger daily_step_records_set_updated_at
before update on public.daily_step_records
for each row execute function public.fittrack_set_updated_at();

-- A moving date boundary cannot be represented by an immutable CHECK. Enforce
-- the existing UTC-tomorrow tolerance at write time instead.
create or replace function public.fittrack_validate_daily_step_record_date()
returns trigger
language plpgsql
set search_path = pg_catalog, public
as $$
begin
  if new.record_date > (statement_timestamp() at time zone 'utc')::date + 1 then
    raise exception 'record_date is outside the supported range'
      using errcode = 'check_violation';
  end if;
  return new;
end;
$$;

revoke all on function public.fittrack_validate_daily_step_record_date()
  from public, anon, authenticated;

drop trigger if exists daily_step_records_validate_record_date
  on public.daily_step_records;
create trigger daily_step_records_validate_record_date
before insert or update of record_date on public.daily_step_records
for each row execute function public.fittrack_validate_daily_step_record_date();

alter table public.daily_step_records enable row level security;
revoke all on table public.daily_step_records from public, anon;
grant select, insert, update, delete on table public.daily_step_records
  to authenticated;

drop policy if exists daily_step_records_owner_access
  on public.daily_step_records;
create policy daily_step_records_owner_access
on public.daily_step_records for all to authenticated
using ((select auth.uid()) = owner_user_id)
with check ((select auth.uid()) = owner_user_id);

create table if not exists public.daily_step_goals (
  user_id uuid primary key references auth.users(id) on delete cascade,
  daily_target integer not null check (daily_target between 1 and 100000),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

drop trigger if exists daily_step_goals_set_updated_at
  on public.daily_step_goals;
create trigger daily_step_goals_set_updated_at
before update on public.daily_step_goals
for each row execute function public.fittrack_set_updated_at();

alter table public.daily_step_goals enable row level security;
revoke all on table public.daily_step_goals from public, anon;
grant select, insert, update, delete on table public.daily_step_goals
  to authenticated;

drop policy if exists daily_step_goals_owner_access
  on public.daily_step_goals;
create policy daily_step_goals_owner_access
on public.daily_step_goals for all to authenticated
using ((select auth.uid()) = user_id)
with check ((select auth.uid()) = user_id);
