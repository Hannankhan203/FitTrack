-- One manually configured set of daily nutrition targets per auth user.
create table if not exists public.nutrition_daily_goals (
  user_id uuid primary key references auth.users(id) on delete cascade,
  daily_calories_kcal numeric(12,2),
  daily_protein_g numeric(12,3),
  daily_carbohydrates_g numeric(12,3),
  daily_fat_g numeric(12,3),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint nutrition_goals_at_least_one check (
    daily_calories_kcal is not null or daily_protein_g is not null or
    daily_carbohydrates_g is not null or daily_fat_g is not null
  ),
  constraint nutrition_goals_calories_range check (
    daily_calories_kcal is null or
    (daily_calories_kcal > 0 and daily_calories_kcal <= 100000 and
     daily_calories_kcal::text not in ('NaN','Infinity','-Infinity'))
  ),
  constraint nutrition_goals_protein_range check (
    daily_protein_g is null or
    (daily_protein_g > 0 and daily_protein_g <= 10000 and
     daily_protein_g::text not in ('NaN','Infinity','-Infinity'))
  ),
  constraint nutrition_goals_carbohydrates_range check (
    daily_carbohydrates_g is null or
    (daily_carbohydrates_g > 0 and daily_carbohydrates_g <= 10000 and
     daily_carbohydrates_g::text not in ('NaN','Infinity','-Infinity'))
  ),
  constraint nutrition_goals_fat_range check (
    daily_fat_g is null or
    (daily_fat_g > 0 and daily_fat_g <= 10000 and
     daily_fat_g::text not in ('NaN','Infinity','-Infinity'))
  )
);

drop trigger if exists nutrition_daily_goals_set_updated_at on public.nutrition_daily_goals;
create trigger nutrition_daily_goals_set_updated_at
before update on public.nutrition_daily_goals
for each row execute function public.fittrack_set_updated_at();

alter table public.nutrition_daily_goals enable row level security;
revoke all on table public.nutrition_daily_goals from public, anon;
grant select, insert, update on table public.nutrition_daily_goals to authenticated;
drop policy if exists nutrition_daily_goals_owner_access on public.nutrition_daily_goals;
create policy nutrition_daily_goals_owner_access
on public.nutrition_daily_goals for all to authenticated
using ((select auth.uid()) = user_id)
with check ((select auth.uid()) = user_id);
