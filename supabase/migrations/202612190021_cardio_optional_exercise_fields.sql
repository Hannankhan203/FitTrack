-- Source only: review and apply through the normal migration deployment process.
-- Allow Cardio custom exercises to save optional (empty) primary muscles and instructions
-- while preserving strict Strength / Bodyweight array cardinality bounds.

do $$
declare
  constraint_name text;
begin
  for constraint_name in
    select c.conname
    from pg_catalog.pg_constraint c
    where c.conrelid = 'public.custom_exercises'::regclass
      and c.contype = 'c'
      and (
        pg_catalog.pg_get_constraintdef(c.oid) ilike '%cardinality(instructions)%'
        or pg_catalog.pg_get_constraintdef(c.oid) ilike '%cardinality(primary_muscles)%'
      )
  loop
    execute format(
      'alter table public.custom_exercises drop constraint if exists %I',
      constraint_name
    );
  end loop;
end
$$;

alter table public.custom_exercises
  drop constraint if exists custom_exercises_instructions_check,
  drop constraint if exists custom_exercises_primary_muscles_check,
  add constraint custom_exercises_instructions_check check (
    (
      (category_id = 'cardio' and cardinality(instructions) between 0 and 20)
      or cardinality(instructions) between 2 and 20
    ) and
    array_position(instructions, null) is null and
    public.fittrack_is_trimmed_nonempty_text_array(instructions)
  ),
  add constraint custom_exercises_primary_muscles_check check (
    (
      (category_id = 'cardio' and cardinality(primary_muscles) between 0 and 10)
      or cardinality(primary_muscles) between 1 and 10
    ) and
    array_position(primary_muscles, null) is null and
    public.fittrack_is_trimmed_nonempty_text_array(primary_muscles)
  );
