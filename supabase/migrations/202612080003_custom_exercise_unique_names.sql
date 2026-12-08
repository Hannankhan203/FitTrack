-- Enforce per-user case-insensitive name uniqueness, including concurrent writes.
drop index if exists public.custom_exercises_owner_name_idx;

create unique index if not exists custom_exercises_owner_name_uidx
  on public.custom_exercises (user_id, lower(name));
