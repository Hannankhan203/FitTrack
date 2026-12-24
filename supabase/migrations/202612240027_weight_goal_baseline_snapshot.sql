-- Source-only additive weight-goal starting baseline snapshot columns.
-- Review and apply through the normal migration deployment process.
-- Never execute this migration as part of app startup or automated tests.
--
-- Design guarantees:
-- - Additive, nullable columns only (no dropped columns, no legacy backfill).
-- - Existing historical weight_records and weight_goals rows remain untouched.
-- - Existing table grants and RLS policies remain unchanged.

alter table public.weight_goals
  add column if not exists starting_weight_kg numeric(6, 2),
  add column if not exists starting_weight_source text;

do $$ begin
  alter table public.weight_goals
    add constraint weight_goals_starting_range
    check (
      starting_weight_kg is null
      or (
        starting_weight_kg > 0
        and starting_weight_kg <= 1000
        and starting_weight_kg::text not in ('NaN', 'Infinity', '-Infinity')
      )
    );
exception when duplicate_object then null; end $$;

do $$ begin
  alter table public.weight_goals
    add constraint weight_goals_starting_source_check
    check (
      starting_weight_source is null
      or starting_weight_source in (
        'weight_record',
        'profile_current_weight',
        'fitness_targets_current_weight'
      )
    );
exception when duplicate_object then null; end $$;

do $$ begin
  alter table public.weight_goals
    add constraint weight_goals_starting_consistency_check
    check (
      (starting_weight_kg is null and starting_weight_source is null)
      or (starting_weight_kg is not null and starting_weight_source is not null)
    );
exception when duplicate_object then null; end $$;
