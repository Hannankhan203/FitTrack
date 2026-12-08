-- Owner-scoped meal history. Food IDs are stored without an FK so bundled
-- foods need not be seeded and custom-food deletion preserves meal snapshots.
create table if not exists public.meal_entries (
  id uuid primary key,
  owner_user_id uuid not null references auth.users(id) on delete cascade,
  food_id text not null check (food_id ~* '^(?:[a-z0-9]+(?:-[a-z0-9]+)*|[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12})$'),
  food_name_snapshot text not null check (length(btrim(food_name_snapshot)) between 1 and 120),
  meal_type text not null check (meal_type in ('breakfast','lunch','dinner','snacks')),
  calendar_date date not null,
  quantity_grams numeric(10,3) not null check (quantity_grams > 0 and quantity_grams <= 20000 and quantity_grams::text not in ('NaN','Infinity','-Infinity')),
  calories_kcal numeric(12,4) not null check (calories_kcal >= 0 and calories_kcal::text not in ('NaN','Infinity','-Infinity')),
  protein_g numeric(12,4) not null check (protein_g >= 0 and protein_g::text not in ('NaN','Infinity','-Infinity')),
  carbohydrates_g numeric(12,4) not null check (carbohydrates_g >= 0 and carbohydrates_g::text not in ('NaN','Infinity','-Infinity')),
  fat_g numeric(12,4) not null check (fat_g >= 0 and fat_g::text not in ('NaN','Infinity','-Infinity')),
  fiber_g numeric(12,4) check (fiber_g is null or (fiber_g >= 0 and fiber_g::text not in ('NaN','Infinity','-Infinity'))),
  sugar_g numeric(12,4) check (sugar_g is null or (sugar_g >= 0 and sugar_g::text not in ('NaN','Infinity','-Infinity'))),
  saturated_fat_g numeric(12,4) check (saturated_fat_g is null or (saturated_fat_g >= 0 and saturated_fat_g::text not in ('NaN','Infinity','-Infinity'))),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (fiber_g is null or fiber_g <= carbohydrates_g),
  check (saturated_fat_g is null or saturated_fat_g <= fat_g)
);

create index if not exists meal_entries_owner_date_created_idx
  on public.meal_entries(owner_user_id, calendar_date, created_at, id);
create index if not exists meal_entries_owner_meal_date_idx
  on public.meal_entries(owner_user_id, meal_type, calendar_date desc, created_at desc, id desc);
create index if not exists meal_entries_owner_history_idx
  on public.meal_entries(owner_user_id, calendar_date desc, created_at desc, id desc);

drop trigger if exists meal_entries_set_updated_at on public.meal_entries;
create trigger meal_entries_set_updated_at before update on public.meal_entries
for each row execute function public.fittrack_set_updated_at();

alter table public.meal_entries enable row level security;
revoke all on table public.meal_entries from public, anon;
grant select, insert, update, delete on table public.meal_entries to authenticated;
drop policy if exists meal_entries_owner_access on public.meal_entries;
create policy meal_entries_owner_access on public.meal_entries for all to authenticated
using ((select auth.uid()) = owner_user_id)
with check ((select auth.uid()) = owner_user_id);
