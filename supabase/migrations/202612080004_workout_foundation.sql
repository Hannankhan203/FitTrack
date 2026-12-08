-- Workout foundation. Apply only through a reviewed deployment process.
-- Exercise references are polymorphic: built-ins live in the bundled catalog,
-- custom exercises live in custom_exercises. No unified exercises table exists.

create table if not exists public.workout_templates (
  id uuid primary key default gen_random_uuid(),
  owner_user_id uuid not null references auth.users(id) on delete cascade,
  name text not null check (name = btrim(name) and char_length(name) between 1 and 100),
  description text check (description is null or char_length(description) <= 1000),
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

-- Replace the child collection atomically so a failed editor save cannot leave
-- an existing template with its prior exercises deleted. Identity comes from
-- auth.uid(), never from a caller-provided owner argument.
create or replace function public.fittrack_replace_workout_template_exercises(
  p_template_id uuid,
  p_exercises jsonb
)
returns void
language plpgsql
set search_path = pg_catalog, public
as $$
declare
  current_owner uuid := (select auth.uid());
begin
  if current_owner is null then
    raise insufficient_privilege using message = 'Authentication required.';
  end if;
  if not exists (
    select 1 from public.workout_templates
    where id = p_template_id and owner_user_id = current_owner
  ) then
    raise foreign_key_violation using message = 'Template not found.';
  end if;
  if jsonb_typeof(coalesce(p_exercises, '[]'::jsonb)) <> 'array' then
    raise check_violation using message = 'Exercises must be an array.';
  end if;
  if exists (
    select 1
    from jsonb_to_recordset(coalesce(p_exercises, '[]'::jsonb)) as e(
      exercise_id text, exercise_source text, exercise_owner_id uuid
    )
    where e.exercise_source = 'custom'
      and not exists (
        select 1 from public.custom_exercises c
        where c.id::text = e.exercise_id
          and c.user_id = current_owner
          and e.exercise_owner_id = current_owner
      )
  ) then
    raise check_violation using message = 'Custom exercise is unavailable.';
  end if;

  delete from public.workout_template_exercises
  where template_id = p_template_id and owner_user_id = current_owner;

  insert into public.workout_template_exercises (
    owner_user_id, template_id, exercise_id, exercise_source,
    exercise_owner_id, exercise_order, planned_sets,
    target_repetitions, target_weight_kg, notes
  )
  select
    current_owner, p_template_id, e.exercise_id, e.exercise_source,
    e.exercise_owner_id, e.exercise_order, e.planned_sets,
    e.target_repetitions, e.target_weight_kg, e.notes
  from jsonb_to_recordset(coalesce(p_exercises, '[]'::jsonb)) as e(
    exercise_id text,
    exercise_source text,
    exercise_owner_id uuid,
    exercise_order integer,
    planned_sets integer,
    target_repetitions integer,
    target_weight_kg numeric,
    notes text
  );
end;
$$;
revoke all on function public.fittrack_replace_workout_template_exercises(uuid, jsonb) from public, anon;
grant execute on function public.fittrack_replace_workout_template_exercises(uuid, jsonb) to authenticated;

-- New templates and their child rows are inserted in one transaction so a
-- network or constraint failure cannot leave behind a partial new template.
create or replace function public.fittrack_create_workout_template(
  p_name text,
  p_description text,
  p_exercises jsonb
)
returns public.workout_templates
language plpgsql
set search_path = pg_catalog, public
as $$
declare
  current_owner uuid := (select auth.uid());
  created public.workout_templates;
begin
  if current_owner is null then
    raise insufficient_privilege using message = 'Authentication required.';
  end if;
  insert into public.workout_templates (owner_user_id, name, description)
  values (current_owner, p_name, p_description)
  returning * into created;
  perform public.fittrack_replace_workout_template_exercises(
    created.id,
    coalesce(p_exercises, '[]'::jsonb)
  );
  return created;
end;
$$;
revoke all on function public.fittrack_create_workout_template(text, text, jsonb) from public, anon;
grant execute on function public.fittrack_create_workout_template(text, text, jsonb) to authenticated;

-- Updating the parent and replacing children in one invoker RPC makes the
-- complete edit one PostgreSQL transaction. Any error rolls back both parts.
create or replace function public.fittrack_update_workout_template(
  p_template_id uuid,
  p_name text,
  p_description text,
  p_exercises jsonb
)
returns public.workout_templates
language plpgsql
set search_path = pg_catalog, public
as $$
declare
  current_owner uuid := (select auth.uid());
  updated public.workout_templates;
begin
  if current_owner is null then
    raise insufficient_privilege using message = 'Authentication required.';
  end if;

  -- Lock and verify ownership before inspecting caller-supplied values. Do not
  -- disclose whether a foreign user's template ID exists.
  perform 1 from public.workout_templates
  where id = p_template_id and owner_user_id = current_owner
  for update;
  if not found then
    raise insufficient_privilege using message = 'Template unavailable.';
  end if;

  if p_name is null or p_name <> btrim(p_name)
     or char_length(p_name) not between 1 and 100 then
    raise check_violation using message = 'Invalid template name.';
  end if;
  if p_description is not null and char_length(p_description) > 1000 then
    raise check_violation using message = 'Invalid template description.';
  end if;
  if jsonb_typeof(coalesce(p_exercises, '[]'::jsonb)) <> 'array' then
    raise check_violation using message = 'Exercises must be an array.';
  end if;

  -- Built-in identity is validated against the bundled catalog by the domain
  -- repository. The database enforces its stable-slug/source shape here.
  if exists (
    select 1
    from jsonb_to_recordset(coalesce(p_exercises, '[]'::jsonb)) as e(
      exercise_id text, exercise_source text, exercise_owner_id uuid
    )
    where not (
      (e.exercise_source = 'built_in'
        and e.exercise_owner_id is null
        and e.exercise_id ~ '^[a-z0-9]+(_[a-z0-9]+)*$')
      or (e.exercise_source = 'custom'
        and e.exercise_owner_id = current_owner
        and exists (
          select 1 from public.custom_exercises c
          where c.id::text = e.exercise_id and c.user_id = current_owner
        ))
    )
  ) then
    raise check_violation using message = 'Exercise reference is unavailable.';
  end if;

  update public.workout_templates
  set name = p_name, description = p_description
  where id = p_template_id and owner_user_id = current_owner
  returning * into updated;

  perform public.fittrack_replace_workout_template_exercises(
    p_template_id,
    coalesce(p_exercises, '[]'::jsonb)
  );
  return updated;
end;
$$;
revoke all on function public.fittrack_update_workout_template(uuid, text, text, jsonb) from public, anon;
grant execute on function public.fittrack_update_workout_template(uuid, text, text, jsonb) to authenticated;
