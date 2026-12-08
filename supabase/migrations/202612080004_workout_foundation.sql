-- Workout foundation. Apply only through a reviewed deployment process.
-- Exercise references are polymorphic: built-ins live in the bundled catalog,
-- custom exercises live in custom_exercises. No unified exercises table exists.

create table if not exists public.workout_templates (
  id uuid primary key default gen_random_uuid(),
  owner_user_id uuid not null references auth.users(id) on delete cascade,
  name text not null check (name = btrim(name) and char_length(name) between 1 and 100),
  description text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (id, owner_user_id)
);

create table if not exists public.workout_template_exercises (
  id uuid primary key default gen_random_uuid(),
  owner_user_id uuid not null references auth.users(id) on delete cascade,
  template_id uuid not null,
  exercise_id text not null,
  exercise_source text not null check (exercise_source in ('built_in', 'custom')),
  exercise_owner_id uuid,
  exercise_order integer not null check (exercise_order > 0),
  planned_sets integer not null check (planned_sets > 0),
  target_repetitions integer check (target_repetitions is null or target_repetitions > 0),
  target_weight_kg numeric(9,3) check (target_weight_kg is null or target_weight_kg >= 0),
  notes text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (id, owner_user_id),
  unique (template_id, exercise_order),
  foreign key (template_id, owner_user_id)
    references public.workout_templates(id, owner_user_id) on delete cascade,
  check ((exercise_source = 'built_in' and exercise_owner_id is null and exercise_id ~ '^[a-z0-9]+(_[a-z0-9]+)*$')
      or (exercise_source = 'custom' and exercise_owner_id = owner_user_id and exercise_id ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'))
);

create table if not exists public.workout_sessions (
  id uuid primary key default gen_random_uuid(),
  owner_user_id uuid not null references auth.users(id) on delete cascade,
  source_template_id uuid,
  workout_name text not null check (workout_name = btrim(workout_name) and char_length(workout_name) between 1 and 100),
  started_at timestamptz not null default now(),
  completed_at timestamptz,
  status text not null default 'unfinished' check (status in ('unfinished', 'completed', 'abandoned')),
  notes text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (id, owner_user_id),
  foreign key (source_template_id, owner_user_id)
    references public.workout_templates(id, owner_user_id) on delete restrict,
  check ((status = 'completed') = (completed_at is not null)),
  check (completed_at is null or completed_at >= started_at)
);

create table if not exists public.workout_session_exercises (
  id uuid primary key default gen_random_uuid(),
  owner_user_id uuid not null references auth.users(id) on delete cascade,
  session_id uuid not null,
  exercise_id text not null,
  exercise_source text not null check (exercise_source in ('built_in', 'custom')),
  exercise_owner_id uuid,
  exercise_order integer not null check (exercise_order > 0),
  notes text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (id, owner_user_id),
  unique (session_id, exercise_order),
  foreign key (session_id, owner_user_id)
    references public.workout_sessions(id, owner_user_id) on delete cascade,
  check ((exercise_source = 'built_in' and exercise_owner_id is null and exercise_id ~ '^[a-z0-9]+(_[a-z0-9]+)*$')
      or (exercise_source = 'custom' and exercise_owner_id = owner_user_id and exercise_id ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'))
);

create table if not exists public.workout_sets (
  id uuid primary key default gen_random_uuid(),
  owner_user_id uuid not null references auth.users(id) on delete cascade,
  session_exercise_id uuid not null,
  set_number integer not null check (set_number > 0),
  repetitions integer not null check (repetitions > 0),
  weight_kg numeric(9,3) not null check (weight_kg >= 0),
  is_completed boolean not null default false,
  notes text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  foreign key (session_exercise_id, owner_user_id)
    references public.workout_session_exercises(id, owner_user_id) on delete cascade,
  unique (session_exercise_id, set_number)
);

create index if not exists workout_templates_owner_updated_idx
  on public.workout_templates(owner_user_id, updated_at desc);
create index if not exists workout_sessions_owner_started_idx
  on public.workout_sessions(owner_user_id, started_at desc);
create index if not exists workout_template_exercises_parent_order_idx
  on public.workout_template_exercises(template_id, exercise_order);
create index if not exists workout_session_exercises_parent_order_idx
  on public.workout_session_exercises(session_id, exercise_order);
create index if not exists workout_session_exercises_performance_idx
  on public.workout_session_exercises(owner_user_id, exercise_source, exercise_id);
create index if not exists workout_sets_parent_set_idx
  on public.workout_sets(session_exercise_id, set_number);

drop trigger if exists workout_templates_set_updated_at on public.workout_templates;
create trigger workout_templates_set_updated_at before update on public.workout_templates
for each row execute function public.fittrack_set_updated_at();
drop trigger if exists workout_template_exercises_set_updated_at on public.workout_template_exercises;
create trigger workout_template_exercises_set_updated_at before update on public.workout_template_exercises
for each row execute function public.fittrack_set_updated_at();
drop trigger if exists workout_sessions_set_updated_at on public.workout_sessions;
create trigger workout_sessions_set_updated_at before update on public.workout_sessions
for each row execute function public.fittrack_set_updated_at();
drop trigger if exists workout_session_exercises_set_updated_at on public.workout_session_exercises;
create trigger workout_session_exercises_set_updated_at before update on public.workout_session_exercises
for each row execute function public.fittrack_set_updated_at();
drop trigger if exists workout_sets_set_updated_at on public.workout_sets;
create trigger workout_sets_set_updated_at before update on public.workout_sets
for each row execute function public.fittrack_set_updated_at();

alter table public.workout_templates enable row level security;
alter table public.workout_template_exercises enable row level security;
alter table public.workout_sessions enable row level security;
alter table public.workout_session_exercises enable row level security;
alter table public.workout_sets enable row level security;

revoke all on public.workout_templates, public.workout_template_exercises,
  public.workout_sessions, public.workout_session_exercises, public.workout_sets from anon;
grant select, insert, update, delete on public.workout_templates,
  public.workout_template_exercises, public.workout_sessions,
  public.workout_session_exercises, public.workout_sets to authenticated;

drop policy if exists workout_templates_owner_access on public.workout_templates;
create policy workout_templates_owner_access on public.workout_templates for all to authenticated
using ((select auth.uid()) = owner_user_id) with check ((select auth.uid()) = owner_user_id);
drop policy if exists workout_template_exercises_owner_access on public.workout_template_exercises;
create policy workout_template_exercises_owner_access on public.workout_template_exercises for all to authenticated
using ((select auth.uid()) = owner_user_id) with check ((select auth.uid()) = owner_user_id);
drop policy if exists workout_sessions_owner_access on public.workout_sessions;
create policy workout_sessions_owner_access on public.workout_sessions for all to authenticated
using ((select auth.uid()) = owner_user_id) with check ((select auth.uid()) = owner_user_id);
drop policy if exists workout_session_exercises_owner_access on public.workout_session_exercises;
create policy workout_session_exercises_owner_access on public.workout_session_exercises for all to authenticated
using ((select auth.uid()) = owner_user_id) with check ((select auth.uid()) = owner_user_id);
drop policy if exists workout_sets_owner_access on public.workout_sets;
create policy workout_sets_owner_access on public.workout_sets for all to authenticated
using ((select auth.uid()) = owner_user_id) with check ((select auth.uid()) = owner_user_id);
