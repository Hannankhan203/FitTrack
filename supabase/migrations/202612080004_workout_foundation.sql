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
  abandoned_at timestamptz,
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

alter table public.workout_sessions
  add column if not exists abandoned_at timestamptz;
do $$ begin
  alter table public.workout_sessions add constraint workout_sessions_abandoned_status_check
    check ((status = 'abandoned') = (abandoned_at is not null));
exception when duplicate_object then null; end $$;
do $$ begin
  alter table public.workout_sessions add constraint workout_sessions_abandoned_time_check
    check (abandoned_at is null or abandoned_at >= started_at);
exception when duplicate_object then null; end $$;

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
  on public.workout_sessions(owner_user_id, started_at desc, id desc);
create index if not exists workout_template_exercises_parent_order_idx
  on public.workout_template_exercises(template_id, exercise_order);
create index if not exists workout_session_exercises_parent_order_idx
  on public.workout_session_exercises(session_id, exercise_order);
create index if not exists workout_session_exercises_performance_idx
  on public.workout_session_exercises(owner_user_id, exercise_source, exercise_id, exercise_owner_id, session_id);
create index if not exists workout_sets_parent_set_idx
  on public.workout_sets(session_exercise_id, set_number);

-- Mirror model validation at the database boundary for callers that invoke
-- authenticated RPCs directly. Template exercise identity is unique per plan.
do $$ begin
  alter table public.workout_template_exercises
    add constraint workout_template_exercises_notes_length_check
    check (notes is null or char_length(notes) <= 1000);
exception when duplicate_object then null; end $$;
do $$ begin
  alter table public.workout_template_exercises
    add constraint workout_template_exercises_target_weight_finite_check
    check (target_weight_kg is null or
      (target_weight_kg >= 0 and target_weight_kg::text not in ('NaN', 'Infinity', '-Infinity')));
exception when duplicate_object then null; end $$;
create unique index if not exists workout_template_exercises_no_duplicate_ref_idx
  on public.workout_template_exercises(template_id, exercise_source, exercise_id);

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
  if exists (
    select 1
    from jsonb_to_recordset(coalesce(p_exercises, '[]'::jsonb)) as e(
      exercise_id text, exercise_source text
    )
    group by e.exercise_id, e.exercise_source
    having count(*) > 1
  ) then
    raise check_violation using message = 'Duplicate template exercise.';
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

-- Session exercises retain the plan values at start time. Later template edits
-- therefore cannot alter an active workout's targets.
alter table public.workout_session_exercises
  add column if not exists planned_sets integer not null default 1,
  add column if not exists target_repetitions integer,
  add column if not exists target_weight_kg numeric(9,3);

do $$ begin
  alter table public.workout_session_exercises add constraint workout_session_exercises_plan_values_check
    check (planned_sets > 0 and (target_repetitions is null or target_repetitions > 0)
      and (target_weight_kg is null or (target_weight_kg >= 0 and target_weight_kg::text not in ('NaN', 'Infinity', '-Infinity'))));
exception when duplicate_object then null; end $$;
do $$ begin
  alter table public.workout_sessions add constraint workout_sessions_notes_length_check
    check (notes is null or char_length(notes) <= 1000);
exception when duplicate_object then null; end $$;
do $$ begin
  alter table public.workout_session_exercises add constraint workout_session_exercises_notes_length_check
    check (notes is null or char_length(notes) <= 1000);
exception when duplicate_object then null; end $$;
do $$ begin
  alter table public.workout_sets add constraint workout_sets_weight_finite_check
    check (weight_kg >= 0 and weight_kg::text not in ('NaN', 'Infinity', '-Infinity'));
exception when duplicate_object then null; end $$;
do $$ begin
  alter table public.workout_sets add constraint workout_sets_notes_length_check
    check (notes is null or char_length(notes) <= 1000);
exception when duplicate_object then null; end $$;

create unique index if not exists workout_sessions_one_active_per_owner_idx
  on public.workout_sessions(owner_user_id) where status = 'unfinished';
create unique index if not exists workout_session_exercises_no_duplicate_ref_idx
  on public.workout_session_exercises(session_id, exercise_source, exercise_id);

-- Separate read access from active-only child writes. RLS also protects callers
-- that bypass the Flutter repository and invoke the PostgREST tables directly.
drop policy if exists workout_sessions_owner_access on public.workout_sessions;
drop policy if exists workout_sessions_owner_read on public.workout_sessions;
create policy workout_sessions_owner_read on public.workout_sessions for select to authenticated
  using ((select auth.uid()) = owner_user_id);
drop policy if exists workout_sessions_owner_insert on public.workout_sessions;
create policy workout_sessions_owner_insert on public.workout_sessions for insert to authenticated
  with check ((select auth.uid()) = owner_user_id);
drop policy if exists workout_sessions_owner_update on public.workout_sessions;
create policy workout_sessions_owner_update on public.workout_sessions for update to authenticated
  using ((select auth.uid()) = owner_user_id)
  with check ((select auth.uid()) = owner_user_id);

drop policy if exists workout_session_exercises_owner_access on public.workout_session_exercises;
drop policy if exists workout_session_exercises_owner_read on public.workout_session_exercises;
create policy workout_session_exercises_owner_read on public.workout_session_exercises for select to authenticated
  using ((select auth.uid()) = owner_user_id);
drop policy if exists workout_session_exercises_active_insert on public.workout_session_exercises;
create policy workout_session_exercises_active_insert on public.workout_session_exercises for insert to authenticated
  with check ((select auth.uid()) = owner_user_id and exists (
    select 1 from public.workout_sessions s where s.id = workout_session_exercises.session_id
      and s.owner_user_id = (select auth.uid()) and s.status = 'unfinished'));
drop policy if exists workout_session_exercises_active_update on public.workout_session_exercises;
create policy workout_session_exercises_active_update on public.workout_session_exercises for update to authenticated
  using ((select auth.uid()) = owner_user_id and exists (
    select 1 from public.workout_sessions s where s.id = workout_session_exercises.session_id
      and s.owner_user_id = (select auth.uid()) and s.status = 'unfinished'))
  with check ((select auth.uid()) = owner_user_id and exists (
    select 1 from public.workout_sessions s where s.id = workout_session_exercises.session_id
      and s.owner_user_id = (select auth.uid()) and s.status = 'unfinished'));
drop policy if exists workout_session_exercises_active_delete on public.workout_session_exercises;
create policy workout_session_exercises_active_delete on public.workout_session_exercises for delete to authenticated
  using ((select auth.uid()) = owner_user_id and exists (
    select 1 from public.workout_sessions s where s.id = workout_session_exercises.session_id
      and s.owner_user_id = (select auth.uid()) and s.status = 'unfinished'));

drop policy if exists workout_sets_owner_access on public.workout_sets;
drop policy if exists workout_sets_owner_read on public.workout_sets;
create policy workout_sets_owner_read on public.workout_sets for select to authenticated
  using ((select auth.uid()) = owner_user_id);
drop policy if exists workout_sets_active_insert on public.workout_sets;
create policy workout_sets_active_insert on public.workout_sets for insert to authenticated
  with check ((select auth.uid()) = owner_user_id and exists (
    select 1 from public.workout_session_exercises e
      join public.workout_sessions s on s.id = e.session_id and s.owner_user_id = e.owner_user_id
    where e.id = workout_sets.session_exercise_id and e.owner_user_id = (select auth.uid())
      and s.status = 'unfinished'));
drop policy if exists workout_sets_active_update on public.workout_sets;
create policy workout_sets_active_update on public.workout_sets for update to authenticated
  using ((select auth.uid()) = owner_user_id and exists (
    select 1 from public.workout_session_exercises e
      join public.workout_sessions s on s.id = e.session_id and s.owner_user_id = e.owner_user_id
    where e.id = workout_sets.session_exercise_id and e.owner_user_id = (select auth.uid())
      and s.status = 'unfinished'))
  with check ((select auth.uid()) = owner_user_id and exists (
    select 1 from public.workout_session_exercises e
      join public.workout_sessions s on s.id = e.session_id and s.owner_user_id = e.owner_user_id
    where e.id = workout_sets.session_exercise_id and e.owner_user_id = (select auth.uid())
      and s.status = 'unfinished'));
drop policy if exists workout_sets_active_delete on public.workout_sets;
create policy workout_sets_active_delete on public.workout_sets for delete to authenticated
  using ((select auth.uid()) = owner_user_id and exists (
    select 1 from public.workout_session_exercises e
      join public.workout_sessions s on s.id = e.session_id and s.owner_user_id = e.owner_user_id
    where e.id = workout_sets.session_exercise_id and e.owner_user_id = (select auth.uid())
      and s.status = 'unfinished'));

create or replace function public.fittrack_protect_workout_session()
returns trigger
language plpgsql
set search_path = pg_catalog, public
as $$
begin
  if tg_op = 'UPDATE' then
    if old.status <> 'unfinished' then
      raise insufficient_privilege using message = 'Workout is no longer active.';
    end if;
    if new.id <> old.id or new.owner_user_id <> old.owner_user_id
       or new.started_at <> old.started_at or new.source_template_id is distinct from old.source_template_id then
      raise check_violation using message = 'Workout identity is immutable.';
    end if;
    if new.status = 'completed' then
      new.completed_at := now();
      new.abandoned_at := null;
    elsif new.status = 'abandoned' then
      new.completed_at := null;
      new.abandoned_at := now();
    else
      new.completed_at := null;
      new.abandoned_at := null;
    end if;
  end if;
  return new;
end;
$$;
drop trigger if exists workout_sessions_protect_lifecycle on public.workout_sessions;
create trigger workout_sessions_protect_lifecycle before update on public.workout_sessions
for each row execute function public.fittrack_protect_workout_session();

create or replace function public.fittrack_compact_workout_set_numbers()
returns trigger
language plpgsql
set search_path = pg_catalog, public
as $$
begin
  if exists (select 1 from public.workout_session_exercises e
    join public.workout_sessions s on s.id = e.session_id and s.owner_user_id = e.owner_user_id
    where e.id = old.session_exercise_id and e.owner_user_id = old.owner_user_id
      and s.status = 'unfinished') then
    update public.workout_sets set set_number = set_number + 1000000
      where session_exercise_id = old.session_exercise_id and owner_user_id = old.owner_user_id
        and set_number > old.set_number;
    update public.workout_sets set set_number = set_number - 1000001
      where session_exercise_id = old.session_exercise_id and owner_user_id = old.owner_user_id
        and set_number > 1000000 + old.set_number;
  end if;
  return old;
end;
$$;
drop trigger if exists workout_sets_compact_after_delete on public.workout_sets;
create trigger workout_sets_compact_after_delete after delete on public.workout_sets
for each row execute function public.fittrack_compact_workout_set_numbers();

-- A single transaction creates a session and, when requested, snapshots all
-- template rows. An existing active workout is reported as a conflict by the
-- unique partial index instead of being silently duplicated.
create or replace function public.fittrack_start_workout_session(
  p_template_id uuid,
  p_workout_name text
)
returns public.workout_sessions
language plpgsql
set search_path = pg_catalog, public
as $$
declare
  current_owner uuid := (select auth.uid());
  source_template public.workout_templates;
  created public.workout_sessions;
  session_name text;
begin
  if current_owner is null then
    raise insufficient_privilege using message = 'Authentication required.';
  end if;
  if p_template_id is not null then
    select * into source_template from public.workout_templates
    where id = p_template_id and owner_user_id = current_owner for share;
    if not found then
      raise foreign_key_violation using message = 'Template unavailable.';
    end if;
  end if;
  session_name := nullif(btrim(p_workout_name), '');
  if session_name is null then
    session_name := case when p_template_id is null then 'Workout' else source_template.name end;
  end if;
  if char_length(session_name) > 100 then
    raise check_violation using message = 'Invalid workout name.';
  end if;
  if p_template_id is not null and exists (
    select 1 from public.workout_template_exercises e
    where e.template_id = p_template_id and e.owner_user_id = current_owner
      and e.exercise_source = 'custom'
      and not exists (
        select 1 from public.custom_exercises c
        where c.id::text = e.exercise_id and c.user_id = current_owner
          and e.exercise_owner_id = current_owner
      )
  ) then
    raise check_violation using message = 'A template exercise is unavailable.';
  end if;

  insert into public.workout_sessions(owner_user_id, source_template_id, workout_name)
  values (current_owner, p_template_id, session_name)
  returning * into created;

  if p_template_id is not null then
    insert into public.workout_session_exercises(
      owner_user_id, session_id, exercise_id, exercise_source,
      exercise_owner_id, exercise_order, planned_sets,
      target_repetitions, target_weight_kg, notes
    )
    select current_owner, created.id, e.exercise_id, e.exercise_source,
      e.exercise_owner_id, e.exercise_order, e.planned_sets,
      e.target_repetitions, e.target_weight_kg, e.notes
    from public.workout_template_exercises e
    where e.template_id = p_template_id and e.owner_user_id = current_owner
    order by e.exercise_order;
  end if;
  return created;
end;
$$;
revoke all on function public.fittrack_start_workout_session(uuid, text) from public, anon;
grant execute on function public.fittrack_start_workout_session(uuid, text) to authenticated;

create or replace function public.fittrack_update_active_workout(
  p_session_id uuid,
  p_workout_name text,
  p_notes text
)
returns public.workout_sessions
language plpgsql
set search_path = pg_catalog, public
as $$
declare current_owner uuid := (select auth.uid()); updated public.workout_sessions;
begin
  if current_owner is null then
    raise insufficient_privilege using message = 'Authentication required.';
  end if;
  if p_workout_name is null or p_workout_name <> btrim(p_workout_name)
     or char_length(p_workout_name) not between 1 and 100
     or char_length(coalesce(p_notes, '')) > 1000 then
    raise check_violation using message = 'Invalid workout details.';
  end if;
  update public.workout_sessions set workout_name = p_workout_name, notes = p_notes
  where id = p_session_id and owner_user_id = current_owner and status = 'unfinished'
  returning * into updated;
  if not found then raise insufficient_privilege using message = 'Workout unavailable.'; end if;
  return updated;
end;
$$;
revoke all on function public.fittrack_update_active_workout(uuid, text, text) from public, anon;
grant execute on function public.fittrack_update_active_workout(uuid, text, text) to authenticated;

create or replace function public.fittrack_add_workout_session_exercise(
  p_session_id uuid,
  p_exercise_id text,
  p_exercise_source text,
  p_exercise_owner_id uuid,
  p_planned_sets integer,
  p_target_repetitions integer,
  p_target_weight_kg numeric,
  p_notes text
)
returns public.workout_session_exercises
language plpgsql
set search_path = pg_catalog, public
as $$
declare
  current_owner uuid := (select auth.uid());
  session_row public.workout_sessions;
  created public.workout_session_exercises;
  next_order integer;
begin
  if current_owner is null then raise insufficient_privilege using message = 'Authentication required.'; end if;
  select * into session_row from public.workout_sessions
    where id = p_session_id and owner_user_id = current_owner for update;
  if not found or session_row.status <> 'unfinished' then
    raise insufficient_privilege using message = 'Active workout unavailable.';
  end if;
  if p_planned_sets < 1 or (p_target_repetitions is not null and p_target_repetitions < 1)
     or (p_target_weight_kg is not null and p_target_weight_kg < 0) then
    raise check_violation using message = 'Invalid exercise targets.';
  end if;
  if p_exercise_source = 'custom' then
    if p_exercise_owner_id <> current_owner or not exists (
      select 1 from public.custom_exercises c where c.id::text = p_exercise_id and c.user_id = current_owner
    ) then raise check_violation using message = 'Custom exercise unavailable.'; end if;
  elsif p_exercise_source <> 'built_in' or p_exercise_owner_id is not null
     or p_exercise_id !~ '^[a-z0-9]+(_[a-z0-9]+)*$' then
    raise check_violation using message = 'Invalid exercise reference.';
  end if;
  if exists (select 1 from public.workout_session_exercises
    where session_id = p_session_id and owner_user_id = current_owner
      and exercise_source = p_exercise_source and exercise_id = p_exercise_id) then
    raise unique_violation using message = 'Exercise already exists in workout.';
  end if;
  select coalesce(max(exercise_order), 0) + 1 into next_order
    from public.workout_session_exercises where session_id = p_session_id and owner_user_id = current_owner;
  insert into public.workout_session_exercises(
    owner_user_id, session_id, exercise_id, exercise_source, exercise_owner_id,
    exercise_order, planned_sets, target_repetitions, target_weight_kg, notes
  ) values (
    current_owner, p_session_id, p_exercise_id, p_exercise_source, p_exercise_owner_id,
    next_order, p_planned_sets, p_target_repetitions, p_target_weight_kg, p_notes
  ) returning * into created;
  return created;
end;
$$;
revoke all on function public.fittrack_add_workout_session_exercise(uuid, text, text, uuid, integer, integer, numeric, text) from public, anon;
grant execute on function public.fittrack_add_workout_session_exercise(uuid, text, text, uuid, integer, integer, numeric, text) to authenticated;

create or replace function public.fittrack_reorder_workout_session_exercises(
  p_session_id uuid,
  p_exercise_ids uuid[]
)
returns setof public.workout_session_exercises
language plpgsql
set search_path = pg_catalog, public
as $$
declare current_owner uuid := (select auth.uid()); session_row public.workout_sessions; item_count integer;
begin
  if current_owner is null then raise insufficient_privilege using message = 'Authentication required.'; end if;
  select * into session_row from public.workout_sessions
    where id = p_session_id and owner_user_id = current_owner for update;
  if not found or session_row.status <> 'unfinished' then
    raise insufficient_privilege using message = 'Active workout unavailable.';
  end if;
  select count(*) into item_count from public.workout_session_exercises
    where session_id = p_session_id and owner_user_id = current_owner;
  if coalesce(array_length(p_exercise_ids, 1), 0) <> item_count
     or (select count(distinct x) from unnest(coalesce(p_exercise_ids, '{}'::uuid[])) x) <> item_count
     or exists (select 1 from unnest(coalesce(p_exercise_ids, '{}'::uuid[])) x
       where not exists (select 1 from public.workout_session_exercises e
         where e.id = x and e.session_id = p_session_id and e.owner_user_id = current_owner)) then
    raise check_violation using message = 'Exercise order does not match workout.';
  end if;
  update public.workout_session_exercises set exercise_order = exercise_order + 1000000
    where session_id = p_session_id and owner_user_id = current_owner;
  update public.workout_session_exercises e set exercise_order = ordered.new_order
    from unnest(coalesce(p_exercise_ids, '{}'::uuid[])) with ordinality ordered(id, new_order)
    where e.id = ordered.id and e.session_id = p_session_id and e.owner_user_id = current_owner;
  return query select * from public.workout_session_exercises
    where session_id = p_session_id and owner_user_id = current_owner order by exercise_order;
end;
$$;
revoke all on function public.fittrack_reorder_workout_session_exercises(uuid, uuid[]) from public, anon;
grant execute on function public.fittrack_reorder_workout_session_exercises(uuid, uuid[]) to authenticated;

create or replace function public.fittrack_remove_workout_session_exercise(
  p_session_id uuid,
  p_exercise_id uuid
)
returns void
language plpgsql
set search_path = pg_catalog, public
as $$
declare current_owner uuid := (select auth.uid()); remaining_ids uuid[];
begin
  if current_owner is null then raise insufficient_privilege using message = 'Authentication required.'; end if;
  perform 1 from public.workout_sessions where id = p_session_id
    and owner_user_id = current_owner and status = 'unfinished' for update;
  if not found then raise insufficient_privilege using message = 'Active workout unavailable.'; end if;
  delete from public.workout_session_exercises where id = p_exercise_id
    and session_id = p_session_id and owner_user_id = current_owner;
  if not found then raise foreign_key_violation using message = 'Exercise unavailable.'; end if;
  select coalesce(array_agg(id order by exercise_order), '{}'::uuid[]) into remaining_ids
    from public.workout_session_exercises where session_id = p_session_id and owner_user_id = current_owner;
  perform public.fittrack_reorder_workout_session_exercises(p_session_id, remaining_ids);
end;
$$;
revoke all on function public.fittrack_remove_workout_session_exercise(uuid, uuid) from public, anon;
grant execute on function public.fittrack_remove_workout_session_exercise(uuid, uuid) to authenticated;

create or replace function public.fittrack_finish_workout_session(
  p_session_id uuid,
  p_status text
)
returns public.workout_sessions
language plpgsql
set search_path = pg_catalog, public
as $$
declare current_owner uuid := (select auth.uid()); updated public.workout_sessions;
begin
  if current_owner is null then raise insufficient_privilege using message = 'Authentication required.'; end if;
  if p_status not in ('completed', 'abandoned') then
    raise check_violation using message = 'Invalid finish state.';
  end if;
  update public.workout_sessions set status = p_status,
    completed_at = case when p_status = 'completed' then now() else null end,
    abandoned_at = case when p_status = 'abandoned' then now() else null end
  where id = p_session_id and owner_user_id = current_owner and status = 'unfinished'
  returning * into updated;
  if not found then raise insufficient_privilege using message = 'Active workout unavailable.'; end if;
  return updated;
end;
$$;
revoke all on function public.fittrack_finish_workout_session(uuid, text) from public, anon;
grant execute on function public.fittrack_finish_workout_session(uuid, text) to authenticated;

-- A single bounded RPC returns one exact-identity prior completed performance
-- per exercise row in the selected owner's historical session.
create or replace function public.fittrack_previous_workout_performance(p_session_id uuid)
returns table(current_owner_user_id uuid, current_exercise_row_id uuid,
  previous_session jsonb, previous_exercise jsonb)
language plpgsql security invoker
set search_path = pg_catalog, public
as $$
declare current_owner uuid := (select auth.uid()); current_session public.workout_sessions;
begin
  if current_owner is null then raise insufficient_privilege using message = 'Authentication required.'; end if;
  select * into current_session from public.workout_sessions s
    where s.id = p_session_id and s.owner_user_id = current_owner and s.status <> 'unfinished';
  if not found then raise insufficient_privilege using message = 'Workout unavailable.'; end if;
  return query
    select current_owner, ce.id, to_jsonb(ps), to_jsonb(pe)
    from public.workout_session_exercises ce
    left join lateral (
      select s.* from public.workout_session_exercises e
      join public.workout_sessions s on s.id = e.session_id and s.owner_user_id = e.owner_user_id
      where e.owner_user_id = current_owner and s.status = 'completed'
        and s.started_at < current_session.started_at
        and e.exercise_source = ce.exercise_source
        and e.exercise_id = ce.exercise_id
        and e.exercise_owner_id is not distinct from ce.exercise_owner_id
      order by s.started_at desc limit 1
    ) ps on true
    left join public.workout_session_exercises pe on pe.session_id = ps.id
      and pe.owner_user_id = current_owner and pe.exercise_source = ce.exercise_source
      and pe.exercise_id = ce.exercise_id
      and pe.exercise_owner_id is not distinct from ce.exercise_owner_id
    where ce.session_id = current_session.id and ce.owner_user_id = current_owner
    order by ce.exercise_order;
end;
$$;
revoke all on function public.fittrack_previous_workout_performance(uuid) from public, anon;
grant execute on function public.fittrack_previous_workout_performance(uuid) to authenticated;

-- Date-window analytics reads reuse existing completed session/exercise/set
-- rows. The caller's owner is always auth.uid(); p_through is exclusive.
create or replace function public.fittrack_workout_analytics(
  p_from timestamptz default null,
  p_through timestamptz default null,
  p_after timestamptz default null,
  p_after_id uuid default null,
  p_limit integer default 50
)
returns table(session_record jsonb, exercise_record jsonb, set_record jsonb, category_id text)
language plpgsql security invoker
set search_path = pg_catalog, public
as $$
declare current_owner uuid := (select auth.uid());
begin
  if current_owner is null then raise insufficient_privilege using message = 'Authentication required.'; end if;
  if p_from is not null and p_through is not null and p_from >= p_through then
    raise check_violation using message = 'Invalid analytics date range.';
  end if;
  if p_limit is null or p_limit < 1 or p_limit > 50
     or ((p_after is null) <> (p_after_id is null)) then
    raise check_violation using message = 'Invalid analytics page.';
  end if;
  return query
    select to_jsonb(s), to_jsonb(e), to_jsonb(w), c.category_id
    from (
      select ws.*
      from public.workout_sessions ws
      where ws.owner_user_id = current_owner and ws.status = 'completed'
        and ws.started_at <= now()
        and (p_from is null or ws.started_at >= p_from)
        and (p_through is null or ws.started_at < p_through)
        and (p_after is null or (ws.started_at, ws.id) > (p_after, p_after_id))
      order by ws.started_at, ws.id
      limit p_limit
    ) s
    left join public.workout_session_exercises e
      on e.session_id = s.id and e.owner_user_id = current_owner
    left join public.workout_sets w
      on w.session_exercise_id = e.id and w.owner_user_id = current_owner
    left join public.custom_exercises c
      on e.exercise_source = 'custom' and c.id::text = e.exercise_id
      and c.user_id = current_owner
    order by s.started_at, s.id, e.exercise_order, w.set_number;
end;
$$;
revoke all on function public.fittrack_workout_analytics(timestamptz, timestamptz, timestamptz, uuid, integer) from public, anon;
grant execute on function public.fittrack_workout_analytics(timestamptz, timestamptz, timestamptz, uuid, integer) to authenticated;

create or replace function public.fittrack_save_workout_set(
  p_set_id uuid,
  p_session_exercise_id uuid,
  p_repetitions integer,
  p_weight_kg numeric,
  p_is_completed boolean,
  p_notes text
)
returns public.workout_sets
language plpgsql
set search_path = pg_catalog, public
as $$
declare
  current_owner uuid := (select auth.uid());
  parent_session_id uuid;
  session_status text;
  saved public.workout_sets;
  next_number integer;
begin
  if current_owner is null then raise insufficient_privilege using message = 'Authentication required.'; end if;
  if p_repetitions < 1 or p_weight_kg < 0 then
    raise check_violation using message = 'Invalid set values.';
  end if;
  select s.id, s.status into parent_session_id, session_status
    from public.workout_session_exercises e join public.workout_sessions s
      on s.id = e.session_id and s.owner_user_id = e.owner_user_id
    where e.id = p_session_exercise_id and e.owner_user_id = current_owner
    for update of s;
  if not found or session_status <> 'unfinished' then
    raise insufficient_privilege using message = 'Active workout unavailable.';
  end if;
  if p_set_id is not null then
    update public.workout_sets set repetitions = p_repetitions, weight_kg = p_weight_kg,
      is_completed = p_is_completed, notes = p_notes
    where id = p_set_id and session_exercise_id = p_session_exercise_id
      and owner_user_id = current_owner returning * into saved;
    if not found then raise foreign_key_violation using message = 'Set unavailable.'; end if;
  else
    select coalesce(max(set_number), 0) + 1 into next_number from public.workout_sets
      where session_exercise_id = p_session_exercise_id and owner_user_id = current_owner;
    insert into public.workout_sets(owner_user_id, session_exercise_id, set_number,
      repetitions, weight_kg, is_completed, notes)
    values (current_owner, p_session_exercise_id, next_number, p_repetitions,
      p_weight_kg, p_is_completed, p_notes) returning * into saved;
  end if;
  return saved;
end;
$$;
revoke all on function public.fittrack_save_workout_set(uuid, uuid, integer, numeric, boolean, text) from public, anon;
grant execute on function public.fittrack_save_workout_set(uuid, uuid, integer, numeric, boolean, text) to authenticated;

create or replace function public.fittrack_delete_workout_set(p_set_id uuid)
returns void
language plpgsql
set search_path = pg_catalog, public
as $$
declare current_owner uuid := (select auth.uid()); parent_session uuid;
begin
  if current_owner is null then raise insufficient_privilege using message = 'Authentication required.'; end if;
  select s.id into parent_session from public.workout_sets w
    join public.workout_session_exercises e on e.id = w.session_exercise_id and e.owner_user_id = w.owner_user_id
    join public.workout_sessions s on s.id = e.session_id and s.owner_user_id = e.owner_user_id
    where w.id = p_set_id and w.owner_user_id = current_owner for update of s;
  if not found or not exists (select 1 from public.workout_sessions
      where id = parent_session and owner_user_id = current_owner and status = 'unfinished') then
    raise insufficient_privilege using message = 'Active workout unavailable.';
  end if;
  delete from public.workout_sets where id = p_set_id and owner_user_id = current_owner;
end;
$$;
revoke all on function public.fittrack_delete_workout_set(uuid) from public, anon;
grant execute on function public.fittrack_delete_workout_set(uuid) to authenticated;
