-- Source-only additive persistence for effective-dated personal tracking
-- schedule preferences. Review and apply through the normal migration
-- deployment process. Never execute this migration as part of app startup or
-- automated tests.
--
-- Design guarantees:
-- - Additive only: does not alter any existing activity-record, goal, or
--   profile tables, policies, or grants.
-- - Append-only immutable history per (user_id, category, effective_from):
--   UPDATE and DELETE are revoked from authenticated clients, no UPDATE or
--   DELETE RLS policy exists, and a BEFORE UPDATE trigger unconditionally
--   rejects any row modification after insertion.
-- - Clearing a preference inserts a new effective-dated 'unconfigured' entry
--   rather than deleting or rewriting prior rows.
-- - Strict owner-only RLS plus existing account-deletion freeze policy.

create or replace function public.fittrack_valid_iso_weekdays(days smallint[])
returns boolean
language sql
immutable
strict
set search_path = ''
as $$
  select
    array_ndims(days) = 1
    and cardinality(days) between 1 and 7
    and not exists (
      select 1
      from unnest(days) as d(weekday)
      where d.weekday is null
         or d.weekday < 1
         or d.weekday > 7
    )
    and (
      select count(distinct d.weekday)
      from unnest(days) as d(weekday)
    ) = cardinality(days);
$$;

revoke all on function public.fittrack_valid_iso_weekdays(smallint[])
  from public, anon;
grant execute on function public.fittrack_valid_iso_weekdays(smallint[])
  to authenticated;

create table if not exists public.tracking_schedule_preferences (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  category text not null constraint tracking_schedule_preferences_category_check
    check (
      category in ('training', 'nutrition', 'steps', 'hydration', 'weight')
    ),
  schedule_kind text not null constraint tracking_schedule_preferences_kind_check
    check (
      schedule_kind in ('unconfigured', 'flexible_weekly', 'fixed_weekdays')
    ),
  days_per_week integer constraint tracking_schedule_preferences_days_range
    check (days_per_week is null or days_per_week between 1 and 7),
  weekdays smallint[] constraint tracking_schedule_preferences_weekdays_valid
    check (
      weekdays is null or public.fittrack_valid_iso_weekdays(weekdays)
    ),
  effective_from date not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint tracking_schedule_preferences_shape_check check (
    (schedule_kind = 'unconfigured'
      and days_per_week is null
      and weekdays is null)
    or (schedule_kind = 'flexible_weekly'
      and days_per_week is not null
      and weekdays is null)
    or (schedule_kind = 'fixed_weekdays'
      and days_per_week is null
      and weekdays is not null)
  ),
  constraint tracking_schedule_preferences_owner_category_date_unique
    unique (user_id, category, effective_from)
);

-- Optimized lookup for resolving the active preference per user/category on or
-- before a selected calendar date, and for loading full owner history.
create index if not exists tracking_schedule_preferences_owner_cat_eff_idx
  on public.tracking_schedule_preferences (user_id, category, effective_from desc);

create index if not exists tracking_schedule_preferences_owner_eff_idx
  on public.tracking_schedule_preferences (user_id, effective_from desc);

create or replace function public.fittrack_guard_tracking_schedule_identity()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  raise exception
    'Tracking schedule records are immutable and cannot be updated after insertion'
    using errcode = '22023';
end;
$$;

revoke all on function public.fittrack_guard_tracking_schedule_identity()
  from public, anon;

drop trigger if exists tracking_schedule_preferences_guard_identity
  on public.tracking_schedule_preferences;
create trigger tracking_schedule_preferences_guard_identity
before update on public.tracking_schedule_preferences
for each row execute function public.fittrack_guard_tracking_schedule_identity();

-- Rows are append-only and cannot be updated, so drop any updated_at trigger.
drop trigger if exists tracking_schedule_preferences_set_updated_at
  on public.tracking_schedule_preferences;

alter table public.tracking_schedule_preferences enable row level security;

revoke all privileges on table public.tracking_schedule_preferences
  from public, anon;
revoke update, delete, truncate, trigger, references, maintain
  on table public.tracking_schedule_preferences
  from authenticated;
grant select, insert
  on table public.tracking_schedule_preferences
  to authenticated;

drop policy if exists tracking_schedule_preferences_owner_select
  on public.tracking_schedule_preferences;
create policy tracking_schedule_preferences_owner_select
on public.tracking_schedule_preferences
for select to authenticated
using ((select auth.uid()) = user_id);

drop policy if exists tracking_schedule_preferences_owner_insert
  on public.tracking_schedule_preferences;
create policy tracking_schedule_preferences_owner_insert
on public.tracking_schedule_preferences
for insert to authenticated
with check ((select auth.uid()) = user_id);

-- Drop any legacy UPDATE policy; immutable history forbids row overwrites.
drop policy if exists tracking_schedule_preferences_owner_update
  on public.tracking_schedule_preferences;

drop policy if exists tracking_schedule_preferences_deletion_freeze
  on public.tracking_schedule_preferences;
create policy tracking_schedule_preferences_deletion_freeze
on public.tracking_schedule_preferences as restrictive
for all to authenticated
using (not public.fittrack_account_deletion_in_progress())
with check (not public.fittrack_account_deletion_in_progress());
