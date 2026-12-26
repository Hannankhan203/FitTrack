-- Additive fix for historical workout template deletion (H1).
-- Review and apply through the normal migration deployment process.
-- Never execute this migration automatically inside app startup or tests.
--
-- Changes:
-- 1. Replace the composite RESTRICT foreign key from public.workout_sessions
--    (source_template_id, owner_user_id) -> public.workout_templates(id, owner_user_id)
--    with column-specific ON DELETE SET NULL (source_template_id), preserving
--    owner_user_id NOT NULL and keeping all historical workout_sessions rows,
--    exercises, sets, names, durations, and timestamps intact when a template
--    is deleted.
-- 2. Add a partial index on (owner_user_id, source_template_id) where
--    source_template_id is not null to keep template deletion FK checks fast.
-- 3. Update public.fittrack_protect_workout_session() and
--    workout_sessions_set_updated_at so PostgreSQL's internal ON DELETE SET NULL
--    action can clear source_template_id on referenced sessions (completed,
--    abandoned, or unfinished) without modifying updated_at or relaxing any
--    direct/RPC update immutability protections.

-- ---------------------------------------------------------------------------
-- 1. Replace workout_sessions -> workout_templates foreign key with
--    column-specific ON DELETE SET NULL (source_template_id)
-- ---------------------------------------------------------------------------
do $replace_workout_session_template_fk$
declare
  existing_fk record;
begin
  for existing_fk in
    select c.conname
    from pg_constraint c
    where c.conrelid = 'public.workout_sessions'::regclass
      and c.confrelid = 'public.workout_templates'::regclass
      and c.contype = 'f'
  loop
    execute format(
      'alter table public.workout_sessions drop constraint if exists %I',
      existing_fk.conname
    );
  end loop;
end
$replace_workout_session_template_fk$;

alter table public.workout_sessions
  add constraint workout_sessions_source_template_id_owner_user_id_fkey
  foreign key (source_template_id, owner_user_id)
  references public.workout_templates(id, owner_user_id)
  on delete set null (source_template_id);

create index if not exists workout_sessions_owner_source_template_idx
  on public.workout_sessions (owner_user_id, source_template_id)
  where source_template_id is not null;

-- ---------------------------------------------------------------------------
-- 2. Allow only internal RI ON DELETE SET NULL (source_template_id) inside
--    workout_sessions lifecycle protection without altering updated_at
-- ---------------------------------------------------------------------------
create or replace function public.fittrack_protect_workout_session()
returns trigger
language plpgsql
set search_path = pg_catalog, public
as $$
begin
  if tg_op = 'UPDATE' then
    if pg_trigger_depth() > 1
       and old.source_template_id is not null
       and new.source_template_id is null
       and new.id = old.id
       and new.owner_user_id = old.owner_user_id
       and new.workout_name is not distinct from old.workout_name
       and new.started_at is not distinct from old.started_at
       and new.completed_at is not distinct from old.completed_at
       and new.abandoned_at is not distinct from old.abandoned_at
       and new.status is not distinct from old.status
       and new.notes is not distinct from old.notes
       and new.recorded_duration_seconds is not distinct from old.recorded_duration_seconds
       and new.duration_source is not distinct from old.duration_source
       and new.is_manual_log is not distinct from old.is_manual_log
       and new.created_at is not distinct from old.created_at
       and new.updated_at is not distinct from old.updated_at
       and not exists (
         select 1
         from public.workout_templates t
         where t.id = old.source_template_id
           and t.owner_user_id = old.owner_user_id
       ) then
      new.updated_at := old.updated_at;
      return new;
    end if;

    if old.status <> 'unfinished' then
      raise insufficient_privilege using message = 'Workout is no longer active.';
    end if;
    if new.id <> old.id
       or new.owner_user_id <> old.owner_user_id
       or new.started_at <> old.started_at
       or new.source_template_id is distinct from old.source_template_id
       or new.is_manual_log is distinct from old.is_manual_log then
      raise check_violation using message = 'Workout identity is immutable.';
    end if;
    if new.duration_source = 'legacy_unspecified' then
      raise check_violation using message = 'legacy_unspecified duration provenance is reserved for historical rows.';
    end if;
    if new.status = 'completed' then
      if not (
        (new.recorded_duration_seconds is null and new.duration_source = 'none')
        or (
          new.recorded_duration_seconds is not null
          and new.recorded_duration_seconds between 1 and 9007199254740991
          and new.duration_source in ('active_timer', 'user_entered')
        )
      ) then
        raise check_violation using message = 'Invalid workout completion duration provenance.';
      end if;
      new.completed_at := now();
      new.abandoned_at := null;
    elsif new.recorded_duration_seconds is distinct from old.recorded_duration_seconds
       or new.duration_source is distinct from old.duration_source then
      raise check_violation using message = 'Workout duration can only be recorded when completing a session.';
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

drop trigger if exists workout_sessions_set_updated_at on public.workout_sessions;
create trigger workout_sessions_set_updated_at
before update on public.workout_sessions
for each row
when (
  pg_trigger_depth() <= 1
  or old.source_template_id is null
  or new.source_template_id is not null
  or new.id is distinct from old.id
  or new.owner_user_id is distinct from old.owner_user_id
  or new.workout_name is distinct from old.workout_name
  or new.started_at is distinct from old.started_at
  or new.completed_at is distinct from old.completed_at
  or new.abandoned_at is distinct from old.abandoned_at
  or new.status is distinct from old.status
  or new.notes is distinct from old.notes
  or new.recorded_duration_seconds is distinct from old.recorded_duration_seconds
  or new.duration_source is distinct from old.duration_source
  or new.is_manual_log is distinct from old.is_manual_log
  or new.created_at is distinct from old.created_at
)
execute function public.fittrack_set_updated_at();

-- ---------------------------------------------------------------------------
-- 3. Postcondition checks
-- ---------------------------------------------------------------------------
do $workout_template_delete_set_null_postcondition$
declare
  sessions_rel oid := 'public.workout_sessions'::regclass;
  templates_rel oid := 'public.workout_templates'::regclass;
  fk_count integer;
  fk_row record;
  owner_not_null boolean;
  source_template_not_null boolean;
  con_cols text[];
  ref_cols text[];
  del_cols text[];
begin
  select attnotnull into owner_not_null
  from pg_attribute
  where attrelid = sessions_rel
    and attname = 'owner_user_id'
    and not attisdropped;

  if owner_not_null is distinct from true then
    raise exception 'public.workout_sessions.owner_user_id must remain NOT NULL';
  end if;

  select attnotnull into source_template_not_null
  from pg_attribute
  where attrelid = sessions_rel
    and attname = 'source_template_id'
    and not attisdropped;

  if source_template_not_null is distinct from false then
    raise exception 'public.workout_sessions.source_template_id must remain nullable';
  end if;

  select count(*) into fk_count
  from pg_constraint c
  where c.conrelid = sessions_rel
    and c.confrelid = templates_rel
    and c.contype = 'f';

  if fk_count <> 1 then
    raise exception 'Expected exactly 1 FK from public.workout_sessions to public.workout_templates, found %', fk_count;
  end if;

  select c.conname, c.confdeltype, c.conkey, c.confkey, c.confdelsetcols
  into fk_row
  from pg_constraint c
  where c.conrelid = sessions_rel
    and c.confrelid = templates_rel
    and c.contype = 'f';

  if fk_row.confdeltype <> 'n' then
    raise exception 'Expected ON DELETE SET NULL (confdeltype = n) on %, got %',
      fk_row.conname, fk_row.confdeltype;
  end if;

  select array_agg(a.attname::text order by k.ord)
  into con_cols
  from unnest(fk_row.conkey) with ordinality as k(attnum, ord)
  join pg_attribute a on a.attrelid = sessions_rel and a.attnum = k.attnum;

  select array_agg(a.attname::text order by k.ord)
  into ref_cols
  from unnest(fk_row.confkey) with ordinality as k(attnum, ord)
  join pg_attribute a on a.attrelid = templates_rel and a.attnum = k.attnum;

  select array_agg(a.attname::text order by k.ord)
  into del_cols
  from unnest(fk_row.confdelsetcols) with ordinality as k(attnum, ord)
  join pg_attribute a on a.attrelid = sessions_rel and a.attnum = k.attnum;

  if con_cols <> array['source_template_id', 'owner_user_id']
     or ref_cols <> array['id', 'owner_user_id']
     or del_cols <> array['source_template_id'] then
    raise exception 'Unexpected FK column mapping on %: con_cols=%, ref_cols=%, del_cols=%',
      fk_row.conname, con_cols, ref_cols, del_cols;
  end if;
end
$workout_template_delete_set_null_postcondition$;
