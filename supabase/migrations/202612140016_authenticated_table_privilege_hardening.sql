-- Narrow direct table ACLs on the existing FitTrack user-facing relations.
-- Future tables must receive their required grants in their own migrations.
-- This migration does not alter defaults, service_role ACLs, RLS, policies,
-- functions, triggers, data, Storage, or account_deletion_operations.

do $preflight$
declare
  is_superuser boolean;
  application_tables text[] := array[
    'profiles', 'fitness_profiles', 'fitness_targets', 'custom_exercises',
    'workout_templates', 'workout_template_exercises', 'workout_sessions',
    'workout_session_exercises', 'workout_sets', 'cardio_activities',
    'daily_step_records', 'daily_step_goals', 'food_items', 'meal_entries',
    'nutrition_daily_goals', 'hydration_entries', 'hydration_daily_goals',
    'weight_records', 'weight_goals', 'progress_photos'
  ];
  application_table_count integer;
begin
  select r.rolsuper
    into is_superuser
    from pg_roles r
   where r.rolname = current_user;

  if current_setting('server_version_num')::integer < 170000 then
    raise exception 'Privilege hardening requires PostgreSQL 17 or later for MAINTAIN';
  end if;

  if not exists (select 1 from pg_roles where rolname = 'anon')
     or not exists (select 1 from pg_roles where rolname = 'authenticated') then
    raise exception 'Expected Supabase roles anon and authenticated were not found';
  end if;

  select count(*)
    into application_table_count
    from pg_class c
    join pg_namespace n on n.oid = c.relnamespace
   where n.nspname = 'public'
     and c.relkind in ('r', 'p')
     and c.relname = any (application_tables);

  if application_table_count <> 20 then
    raise exception 'Expected all 20 user-facing application tables before grant correction';
  end if;

  -- Child relations have separate ACLs. Stop rather than imply this migration
  -- covers descendants that are outside the exact 20-relation target set.
  if exists (
    select 1
      from pg_inherits i
      join pg_class parent on parent.oid = i.inhparent
      join pg_namespace n on n.oid = parent.relnamespace
     where n.nspname = 'public'
       and parent.relname = any (application_tables)
  ) then
    raise exception 'A target table has inherited/partition child relations requiring separate ACL review';
  end if;

  if not coalesce(is_superuser, false) and exists (
    select 1
      from pg_class c
      join pg_namespace n on n.oid = c.relnamespace
     where n.nspname = 'public'
       and c.relkind in ('r', 'p')
       and c.relname = any (application_tables)
       and c.relowner <> (select oid from pg_roles where rolname = current_user)
  ) then
    raise exception 'Current role must own all 20 application tables before changing their ACLs';
  end if;

  -- REVOKE uses PostgreSQL's default RESTRICT behavior. Stop if direct grants
  -- to either checked role have grant options that may have been delegated.
  if exists (
    select 1
      from pg_class c
      join pg_namespace n on n.oid = c.relnamespace
      cross join lateral aclexplode(c.relacl) a
     where n.nspname = 'public'
       and c.relkind in ('r', 'p')
       and c.relname = any (application_tables)
       and a.grantee in (
         (select oid from pg_roles where rolname = 'authenticated'),
         (select oid from pg_roles where rolname = 'anon')
       )
       and a.is_grantable
  ) then
    raise exception 'anon/authenticated have table grant options that require grant-chain review';
  end if;

  -- Do not silently leave effective privileges supplied through group roles.
  -- Their ACLs are outside the direct grants this migration is allowed to alter.
  if exists (
    select 1
      from pg_class c
      join pg_namespace n on n.oid = c.relnamespace
      cross join lateral aclexplode(c.relacl) a
     where n.nspname = 'public'
       and c.relkind in ('r', 'p')
       and c.relname = any (application_tables)
       and a.grantee not in (
         0,
         (select oid from pg_roles where rolname = 'anon'),
         (select oid from pg_roles where rolname = 'authenticated')
       )
       and case when a.grantee = 0 then false else (
         pg_has_role('anon', a.grantee, 'member')
         or pg_has_role('authenticated', a.grantee, 'member')
       ) end
  ) then
    raise exception 'Target table ACLs grant an inherited group role to anon/authenticated';
  end if;
end
$preflight$;

-- Keep unauthenticated table access revoked on the same 20 existing relations
-- already protected by migrations 001-013 and 015.
revoke all privileges on table public.profiles from public, anon;
revoke all privileges on table public.fitness_profiles from public, anon;
revoke all privileges on table public.fitness_targets from public, anon;
revoke all privileges on table public.custom_exercises from public, anon;
revoke all privileges on table public.workout_templates from public, anon;
revoke all privileges on table public.workout_template_exercises from public, anon;
revoke all privileges on table public.workout_sessions from public, anon;
revoke all privileges on table public.workout_session_exercises from public, anon;
revoke all privileges on table public.workout_sets from public, anon;
revoke all privileges on table public.cardio_activities from public, anon;
revoke all privileges on table public.daily_step_records from public, anon;
revoke all privileges on table public.daily_step_goals from public, anon;
revoke all privileges on table public.food_items from public, anon;
revoke all privileges on table public.meal_entries from public, anon;
revoke all privileges on table public.nutrition_daily_goals from public, anon;
revoke all privileges on table public.hydration_entries from public, anon;
revoke all privileges on table public.hydration_daily_goals from public, anon;
revoke all privileges on table public.weight_records from public, anon;
revoke all privileges on table public.weight_goals from public, anon;
revoke all privileges on table public.progress_photos from public, anon;

-- Remove privileges beyond the CRUD contract on existing application tables.
revoke truncate, trigger, references, maintain on table public.profiles from authenticated;
revoke truncate, trigger, references, maintain on table public.fitness_profiles from authenticated;
revoke truncate, trigger, references, maintain on table public.fitness_targets from authenticated;
revoke truncate, trigger, references, maintain on table public.custom_exercises from authenticated;
revoke truncate, trigger, references, maintain on table public.workout_templates from authenticated;
revoke truncate, trigger, references, maintain on table public.workout_template_exercises from authenticated;
revoke truncate, trigger, references, maintain on table public.workout_sessions from authenticated;
revoke truncate, trigger, references, maintain on table public.workout_session_exercises from authenticated;
revoke truncate, trigger, references, maintain on table public.workout_sets from authenticated;
revoke truncate, trigger, references, maintain on table public.cardio_activities from authenticated;
revoke truncate, trigger, references, maintain on table public.daily_step_records from authenticated;
revoke truncate, trigger, references, maintain on table public.daily_step_goals from authenticated;
revoke truncate, trigger, references, maintain on table public.food_items from authenticated;
revoke truncate, trigger, references, maintain on table public.meal_entries from authenticated;
revoke truncate, trigger, references, maintain on table public.nutrition_daily_goals from authenticated;
revoke truncate, trigger, references, maintain on table public.hydration_entries from authenticated;
revoke truncate, trigger, references, maintain on table public.hydration_daily_goals from authenticated;
revoke truncate, trigger, references, maintain on table public.weight_records from authenticated;
revoke truncate, trigger, references, maintain on table public.weight_goals from authenticated;
revoke truncate, trigger, references, maintain on table public.progress_photos from authenticated;

-- The established contract intentionally omits DELETE for daily goal rows.
-- Remove any pre-existing direct DELETE grant before reasserting that contract.
revoke delete on table public.nutrition_daily_goals from authenticated;
revoke delete on table public.hydration_daily_goals from authenticated;
revoke delete on table public.weight_goals from authenticated;

-- Preserve the existing authenticated CRUD contract from migrations 001-013.
grant select, insert, update, delete on table public.profiles to authenticated;
grant select, insert, update, delete on table public.fitness_profiles to authenticated;
grant select, insert, update, delete on table public.fitness_targets to authenticated;
grant select, insert, update, delete on table public.custom_exercises to authenticated;
grant select, insert, update, delete on table public.workout_templates to authenticated;
grant select, insert, update, delete on table public.workout_template_exercises to authenticated;
grant select, insert, update, delete on table public.workout_sessions to authenticated;
grant select, insert, update, delete on table public.workout_session_exercises to authenticated;
grant select, insert, update, delete on table public.workout_sets to authenticated;
grant select, insert, update, delete on table public.cardio_activities to authenticated;
grant select, insert, update, delete on table public.daily_step_records to authenticated;
grant select, insert, update, delete on table public.daily_step_goals to authenticated;
grant select, insert, update, delete on table public.food_items to authenticated;
grant select, insert, update, delete on table public.meal_entries to authenticated;
grant select, insert, update on table public.nutrition_daily_goals to authenticated;
grant select, insert, update, delete on table public.hydration_entries to authenticated;
grant select, insert, update on table public.hydration_daily_goals to authenticated;
grant select, insert, update, delete on table public.weight_records to authenticated;
grant select, insert, update on table public.weight_goals to authenticated;
grant select, insert, update, delete on table public.progress_photos to authenticated;

-- Assert effective privileges on the same existing relations. Membership-based
-- access outside the direct ACLs must not let this migration appear successful.
do $postcondition$
declare
  table_name text;
  table_oid oid;
  privilege_name text;
  expected_delete boolean;
  expected_privilege boolean;
  actual_privilege boolean;
  application_tables text[] := array[
    'profiles', 'fitness_profiles', 'fitness_targets', 'custom_exercises',
    'workout_templates', 'workout_template_exercises', 'workout_sessions',
    'workout_session_exercises', 'workout_sets', 'cardio_activities',
    'daily_step_records', 'daily_step_goals', 'food_items', 'meal_entries',
    'nutrition_daily_goals', 'hydration_entries', 'hydration_daily_goals',
    'weight_records', 'weight_goals', 'progress_photos'
  ];
begin
  foreach table_name in array application_tables loop
    table_oid := to_regclass(format('public.%I', table_name));
    if table_oid is null then
      raise exception 'Privilege postcondition cannot find public.%', table_name;
    end if;

    expected_delete := table_name not in (
      'nutrition_daily_goals', 'hydration_daily_goals', 'weight_goals'
    );

    foreach privilege_name in array array['SELECT', 'INSERT', 'UPDATE', 'DELETE'] loop
      expected_privilege := privilege_name <> 'DELETE' or expected_delete;
      actual_privilege := has_table_privilege(
        'authenticated', table_oid, privilege_name
      );
      if actual_privilege is distinct from expected_privilege then
        raise exception 'Effective authenticated % privilege mismatch on public.%: expected %, got %',
          privilege_name, table_name, expected_privilege, actual_privilege;
      end if;
    end loop;

    foreach privilege_name in array array['TRUNCATE', 'TRIGGER', 'REFERENCES', 'MAINTAIN'] loop
      if has_table_privilege('authenticated', table_oid, privilege_name) then
        raise exception 'Effective authenticated % privilege remains on public.%',
          privilege_name, table_name;
      end if;
    end loop;

    foreach privilege_name in array array[
      'SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE',
      'REFERENCES', 'TRIGGER', 'MAINTAIN'
    ] loop
      if has_table_privilege('anon', table_oid, privilege_name) then
        raise exception 'Effective anon % privilege remains on public.%',
          privilege_name, table_name;
      end if;
    end loop;
  end loop;
end
$postcondition$;
