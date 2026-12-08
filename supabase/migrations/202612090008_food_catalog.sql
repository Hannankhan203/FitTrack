-- Food catalog foundation. Source only; do not apply without reviewed deployment.
-- Built-in rows can be seeded in a later migration. Custom IDs are UUID strings.
create table if not exists public.food_items (
  food_id text primary key,
  owner_user_id uuid references auth.users(id) on delete cascade,
  is_built_in boolean not null default false,
  english_name text not null check (length(btrim(english_name)) between 1 and 120),
  local_name text check (local_name is null or length(btrim(local_name)) between 1 and 120),
  category text not null check (category in (
    'breads','rice','lentils','chicken','meat','seafood','eggs','vegetables',
    'legumes','fruits','dairy','snacks','breakfast','ingredients'
  )),
  description text not null check (length(btrim(description)) between 1 and 600),
  aliases text[] not null default '{}',
  calories_kcal numeric(10,3) check (calories_kcal is null or (calories_kcal >= 0 and calories_kcal::text not in ('NaN','Infinity','-Infinity'))),
  protein_g numeric(10,3) check (protein_g is null or (protein_g >= 0 and protein_g::text not in ('NaN','Infinity','-Infinity'))),
  carbohydrates_g numeric(10,3) check (carbohydrates_g is null or (carbohydrates_g >= 0 and carbohydrates_g::text not in ('NaN','Infinity','-Infinity'))),
  fat_g numeric(10,3) check (fat_g is null or (fat_g >= 0 and fat_g::text not in ('NaN','Infinity','-Infinity'))),
  fiber_g numeric(10,3) check (fiber_g is null or (fiber_g >= 0 and fiber_g::text not in ('NaN','Infinity','-Infinity'))),
  sugar_g numeric(10,3) check (sugar_g is null or (sugar_g >= 0 and sugar_g::text not in ('NaN','Infinity','-Infinity'))),
  saturated_fat_g numeric(10,3) check (saturated_fat_g is null or (saturated_fat_g >= 0 and saturated_fat_g::text not in ('NaN','Infinity','-Infinity'))),
  servings jsonb not null default '[]'::jsonb check (jsonb_typeof(servings) = 'array'),
  source_name text not null,
  source_reference text not null,
  data_quality text not null check (data_quality in ('reference','estimated','userProvided','unavailable')),
  provenance_notes text not null default '',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check ((is_built_in and owner_user_id is null) or (not is_built_in and owner_user_id is not null)),
  check ((is_built_in and food_id !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$') or
         (not is_built_in and food_id ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')),
  check (fiber_g is null or carbohydrates_g is null or fiber_g <= carbohydrates_g),
  check (saturated_fat_g is null or fat_g is null or saturated_fat_g <= fat_g),
  check ((data_quality = 'unavailable' and calories_kcal is null and protein_g is null and carbohydrates_g is null and fat_g is null) or
         (data_quality = 'userProvided' and calories_kcal is not null and protein_g is not null and carbohydrates_g is not null and fat_g is not null) or
         (data_quality in ('reference','estimated') and (calories_kcal is not null or protein_g is not null or carbohydrates_g is not null or fat_g is not null)))
);

create index if not exists food_items_owner_category_idx
  on public.food_items(owner_user_id, category, english_name);
create index if not exists food_items_aliases_gin_idx
  on public.food_items using gin(aliases);
create index if not exists food_items_name_search_idx
  on public.food_items using gin(to_tsvector('simple', english_name));

drop trigger if exists food_items_set_updated_at on public.food_items;
create trigger food_items_set_updated_at before update on public.food_items
for each row execute function public.fittrack_set_updated_at();

alter table public.food_items enable row level security;
revoke all on table public.food_items from public, anon;
grant select, insert, update, delete on table public.food_items to authenticated;

drop policy if exists food_items_read_visible on public.food_items;
create policy food_items_read_visible on public.food_items for select to authenticated
using (is_built_in or owner_user_id = (select auth.uid()));
drop policy if exists food_items_insert_owned_custom on public.food_items;
create policy food_items_insert_owned_custom on public.food_items for insert to authenticated
with check (not is_built_in and owner_user_id = (select auth.uid()));
drop policy if exists food_items_update_owned_custom on public.food_items;
create policy food_items_update_owned_custom on public.food_items for update to authenticated
using (not is_built_in and owner_user_id = (select auth.uid()))
with check (not is_built_in and owner_user_id = (select auth.uid()));
drop policy if exists food_items_delete_owned_custom on public.food_items;
create policy food_items_delete_owned_custom on public.food_items for delete to authenticated
using (not is_built_in and owner_user_id = (select auth.uid()));
