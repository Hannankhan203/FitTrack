# FitTrack — Supabase Read-Only Remote Inspection Plan

- **Date:** 2026-12-14
- **Confirmed project reference:** `ugbvuvjrzxqyjvyrhcxr`
- **CLI:** project-local Supabase CLI v3.6.0
- **Scope:** Prepare commands and catalog queries for the user to run in their authenticated PowerShell session. No remote command, SQL, or project operation was run for this plan.
- **Authorization boundary:** This document authorizes no remote writes. Do not execute migrations, generated diff SQL, DDL, DML, policy/grant changes, bucket operations, or function deployment.

## Summary and state

The checked-in migration chain and Flutter gateways define 21 application relations, owner-scoped RLS, workout/cardio RPCs, and a private `progress-photos` bucket. The project has 15 ordered migrations from `202612080001` through `202612110015`. The source-derived contract test is `test/contracts/supabase_schema_contract_test.dart`; the previous audit recorded 6 passing tests. This plan does not verify the remote state.

The user reports that the project was linked successfully to `ugbvuvjrzxqyjvyrhcxr` from their normal authenticated PowerShell session. The checked-in `supabase/config.toml` uses `project_id = "fittrack"` as a local alias; use the confirmed reference explicitly in inspection commands. Codex did not read authentication state, link metadata, or access remote resources.

## 1. Local migration inventory

| # | Migration | Expected changes and notable dependencies/risk |
|---:|---|---|
| 001 | `202612080001_profile_foundation.sql` | Creates `profiles`, `fitness_profiles`, and `fitness_targets`, each linked to `auth.users`; profile/fitness/target checks and timestamps; shared `fittrack_set_updated_at()` and three update triggers. Enables RLS, owner policies, revokes `anon`, grants authenticated CRUD. |
| 002 | `202612080002_exercise_library.sql` | Creates `custom_exercises` with owner-linked UUID, exercise text/array fields, checks, `fittrack_is_trimmed_nonempty_text_array()`, owner/name index and updated-at trigger. Enables owner RLS; revokes `anon`, grants authenticated CRUD. |
| 003 | `202612080003_custom_exercise_unique_names.sql` | Drops the old non-unique `custom_exercises_owner_name_idx`; creates unique `custom_exercises_owner_name_uidx` on `(user_id, lower(name))`. Existing duplicate names for one user will block creation. This replaces an index, not rows. |
| 004 | `202612080004_workout_foundation.sql` | Creates five workout relations and their owner-bound/composite foreign keys, lifecycle/value/order constraints, and history/performance indexes. Adds `abandoned_at` and session-plan columns idempotently. Creates update/lifecycle/set-compaction triggers and workout RPCs (listed below). RLS restricts owners and active-session child writes. Replaces named triggers/policies; RPCs contain owner-scoped application deletes/replacements but migration application is not a request to run those RPCs. |
| 005 | `202612080005_cardio_activities.sql` | Creates `cardio_activities`, owner/date index, finite/range checks and updated-at trigger; enables owner RLS, revokes public/anon and grants authenticated CRUD. |
| 006 | `202612080006_cardio_progress_analytics.sql` | Creates owner-scoped `fittrack_cardio_analytics(timestamptz,timestamptz)`; revokes public/anon execute and grants authenticated execute. |
| 007 | `202612080007_daily_steps.sql` | Creates `daily_step_records` and `daily_step_goals`, one record/goal per owner/date or user as applicable, checks, history index and update triggers; owner RLS and authenticated grants. |
| 008 | `202612090008_food_catalog.sql` | Creates `food_items` for built-in/custom foods, nutrient/provenance fields, JSONB servings, ownership and nutrient checks, owner/category/name, GIN alias and full-text indexes, update trigger. RLS permits built-in/own-custom reads and own-custom writes. Built-in catalog data is bundled in Flutter, not seeded by this migration. |
| 009 | `202612090009_meal_logging.sql` | Creates `meal_entries` with food/nutrient snapshots, owner/date indexes, checks and update trigger; owner RLS. No FK to `food_items` intentionally, preserving snapshots after food deletion. |
| 010 | `202612090010_nutrition_daily_goals.sql` | Creates one `nutrition_daily_goals` row per user, nullable targets and finite/range checks; at least one target required. Owner RLS; authenticated select/insert/update, no delete grant. |
| 011 | `202612090011_hydration_tracking.sql` | Creates `hydration_entries` and `hydration_daily_goals`, amount/date checks, history index and update triggers; owner RLS and grants. |
| 012 | `202612090012_weight_management.sql` | Creates `weight_records` and `weight_goals`, positive finite kg checks, unique owner/day record and history index, update triggers; owner RLS and grants. |
| 013 | `202612090013_progress_photos.sql` | Creates `progress_photos`, ownership/path/MIME/size/dimension checks, owner/date index and update trigger. Upserts private bucket `progress-photos` (10 MiB, JPEG/PNG/WebP) and creates four owner-folder Storage policies. `ON CONFLICT(id) DO UPDATE` can overwrite settings on a preexisting bucket; inspect settings and object count first. |
| 014 | `202612100014_account_deletion_operations.sql` | Creates service-role-only `account_deletion_operations`, status checks/index and security-definer `fittrack_account_deletion_in_progress()`. Adds restrictive deletion-freeze policies on the 20 user data tables and `storage.objects`. Requires coordination with the trusted `delete-account` Edge Function; active operation rows intentionally freeze owner data access. |
| 015 | `202612110015_account_table_public_grant_hardening.sql` | Revokes all table privileges from `PUBLIC` and `anon` on the 20 user-data relations while preserving authenticated/service-role grants. Depends on relations from 001–014; no data/table creation. |

Narrow replacement/destructive source operations: migration 003 drops/replaces one index; migrations 004/013/014 drop/recreate specifically named triggers or policies; migration 013 bucket upsert changes existing bucket settings; migration 004 application RPCs delete/replace owner-scoped workout children when called. No migration uses `DROP TABLE` or `TRUNCATE`. The migration review remains source-only until compared with remote catalog results.

## 2. Expected remote schema and object inventory

All 21 application tables expected in `public` after the full chain:

| Relation | Expected columns (types/nullability/constraints come from the migration; compare with the catalog query below) |
|---|---|
| `profiles` | `user_id`, `full_name`, `date_of_birth`, `gender`, `height_cm`, `preferred_measurement_unit`, `created_at`, `updated_at` |
| `fitness_profiles` | `user_id`, `current_weight_kg`, `preferred_weight_unit`, `activity_level`, `experience_level`, `goal_category`, `created_at`, `updated_at` |
| `fitness_targets` | `user_id`, `current_weight_kg`, `target_weight_kg`, `daily_calorie_target`, `daily_protein_target_grams`, `daily_carbohydrate_target_grams`, `daily_fat_target_grams`, `created_at`, `updated_at` |
| `custom_exercises` | `id`, `user_id`, `name`, `category_id`, `description`, `instructions`, `primary_muscles`, `secondary_muscles`, `equipment`, `difficulty`, `exercise_type`, `created_at`, `updated_at` |
| `workout_templates` | `id`, `owner_user_id`, `name`, `description`, `created_at`, `updated_at` |
| `workout_template_exercises` | `id`, `owner_user_id`, `template_id`, `exercise_id`, `exercise_source`, `exercise_owner_id`, `exercise_order`, `planned_sets`, `target_repetitions`, `target_weight_kg`, `notes`, `created_at`, `updated_at` |
| `workout_sessions` | `id`, `owner_user_id`, `source_template_id`, `workout_name`, `started_at`, `completed_at`, `abandoned_at`, `status`, `notes`, `created_at`, `updated_at` |
| `workout_session_exercises` | `id`, `owner_user_id`, `session_id`, `exercise_id`, `exercise_source`, `exercise_owner_id`, `exercise_order`, `planned_sets`, `target_repetitions`, `target_weight_kg`, `notes`, `created_at`, `updated_at` |
| `workout_sets` | `id`, `owner_user_id`, `session_exercise_id`, `set_number`, `repetitions`, `weight_kg`, `is_completed`, `notes`, `created_at`, `updated_at` |
| `cardio_activities` | `id`, `owner_user_id`, `activity_type_id`, `title`, `activity_at`, `duration_seconds`, `distance_km`, `calories_burned_kcal`, `notes`, `created_at`, `updated_at` |
| `daily_step_records` | `id`, `owner_user_id`, `record_date`, `step_count`, `recording_source`, `created_at`, `updated_at` |
| `daily_step_goals` | `user_id`, `daily_target`, `created_at`, `updated_at` |
| `food_items` | `food_id`, `owner_user_id`, `is_built_in`, `english_name`, `local_name`, `category`, `description`, `aliases`, `calories_kcal`, `protein_g`, `carbohydrates_g`, `fat_g`, `fiber_g`, `sugar_g`, `saturated_fat_g`, `servings`, `source_name`, `source_reference`, `data_quality`, `provenance_notes`, `created_at`, `updated_at` |
| `meal_entries` | `id`, `owner_user_id`, `food_id`, `food_name_snapshot`, `meal_type`, `calendar_date`, `quantity_grams`, `calories_kcal`, `protein_g`, `carbohydrates_g`, `fat_g`, `fiber_g`, `sugar_g`, `saturated_fat_g`, `created_at`, `updated_at` |
| `nutrition_daily_goals` | `user_id`, `daily_calories_kcal`, `daily_protein_g`, `daily_carbohydrates_g`, `daily_fat_g`, `created_at`, `updated_at` |
| `hydration_entries` | `id`, `user_id`, `amount_ml`, `consumed_date`, `consumed_at`, `created_at`, `updated_at` |
| `hydration_daily_goals` | `user_id`, `target_ml`, `created_at`, `updated_at` |
| `weight_records` | `id`, `owner_user_id`, `weight_kg`, `measured_on`, `created_at`, `updated_at` |
| `weight_goals` | `id`, `owner_user_id`, `target_weight_kg`, `goal_created_on`, `created_at`, `updated_at` |
| `progress_photos` | `id`, `owner_user_id`, `storage_object_path`, `capture_date`, `mime_type`, `file_size_bytes`, `image_width`, `image_height`, `note`, `created_at`, `updated_at` |
| `account_deletion_operations` | `operation_id`, `owner_user_id`, `status`, `storage_cleanup_completed`, `database_cleanup_completed`, `auth_deletion_completed`, `last_error_code`, `created_at`, `updated_at`, `completed_at` |

Other expected objects:

- Auth dependency: foreign keys to `auth.users(id)`; account data ownership is UUID-based. Workout child relations also use composite owner foreign keys. Meal entries intentionally have no food FK.
- RLS: enabled on all 21 application tables. Owner policies use `auth.uid()`. Workout child insert/update/delete policies additionally require an active/unfinished parent session. `food_items` separates visible built-in/own-custom reads from own-custom writes.
- Base policy names: `profiles_owner_access`, `fitness_profiles_owner_access`, `fitness_targets_owner_access`, `custom_exercises_owner_access`, `workout_templates_owner_access`, `workout_template_exercises_owner_access`, `cardio_activities_owner_access`, `daily_step_records_owner_access`, `daily_step_goals_owner_access`, `food_items_read_visible`, `food_items_insert_owned_custom`, `food_items_update_owned_custom`, `food_items_delete_owned_custom`, `meal_entries_owner_access`, `nutrition_daily_goals_owner_access`, `hydration_entries_owner_access`, `hydration_daily_goals_owner_access`, `weight_records_owner_access`, `weight_goals_owner_access`, `progress_photos_owner_access`. Workout session RLS uses `workout_sessions_owner_read/insert/update`, `workout_session_exercises_owner_read/active_insert/active_update/active_delete`, and `workout_sets_owner_read/active_insert/active_update/active_delete`.
- Migration 014 adds `<each of the 20 user-data table names>_deletion_freeze`, plus `progress_photos_storage_deletion_freeze` on `storage.objects`.
- Storage migration 013 policies: `progress_photos_storage_select_owner`, `progress_photos_storage_insert_owner`, `progress_photos_storage_update_owner`, `progress_photos_storage_delete_owner`.
- Public RPCs: `fittrack_cardio_analytics(timestamptz,timestamptz)`; workout `fittrack_replace_workout_template_exercises(uuid,jsonb)`, `fittrack_create_workout_template(text,text,jsonb)`, `fittrack_update_workout_template(uuid,text,text,jsonb)`, `fittrack_start_workout_session(uuid,text)`, `fittrack_update_active_workout(uuid,text,text)`, `fittrack_add_workout_session_exercise(uuid,text,text,uuid,integer,integer,numeric,text)`, `fittrack_reorder_workout_session_exercises(uuid,uuid[])`, `fittrack_remove_workout_session_exercise(uuid,uuid)`, `fittrack_finish_workout_session(uuid,text)`, `fittrack_previous_workout_performance(uuid)`, `fittrack_workout_analytics(timestamptz,timestamptz,timestamptz,uuid,integer)`, `fittrack_save_workout_set(uuid,uuid,integer,numeric,boolean,text)`, and `fittrack_delete_workout_set(uuid)`. Helpers/triggers include `fittrack_set_updated_at()`, `fittrack_is_trimmed_nonempty_text_array(text[])`, `fittrack_protect_workout_session()`, `fittrack_compact_workout_set_numbers()`, and `fittrack_account_deletion_in_progress()`.
- Expected index names include `custom_exercises_owner_name_uidx`; workout template/session/child/performance/set indexes and partial active-session uniqueness indexes; `cardio_activities_owner_date_idx`; `daily_step_records_owner_date_idx`; food owner/category, aliases GIN and name-search indexes; meal history indexes; hydration history index; weight history index; `progress_photos_owner_date_idx`; and `account_deletion_operations_owner_idx`. Catalog inspection should compare exact definitions, not only names.
- Privileges: migrations 001–014 grant authenticated only the operations intended by each feature (nutrition/hydration/weight goals omit delete, deletion operations are service-role-only, RPC execute is authenticated-only); migration 015 revokes `PUBLIC` and `anon` table privileges on all 20 user-data relations. RLS still limits effective authenticated access.

The Supabase-managed `auth.users`, `storage.buckets`, and `storage.objects` relations are dependencies, not tables created by this chain. The migration chain does not seed built-in food/exercise rows.

## 3. Copy-ready read-only SQL

Run these individually in the Dashboard SQL Editor, or through `supabase db query --remote=<ref> --read-only` in the authenticated PowerShell described below. Each block is a read-only `SELECT` (one table-presence query uses a `WITH ... SELECT` CTE). The migration-history query is conditional: check table existence first.

### A. Migration history

```sql
select to_regclass('supabase_migrations.schema_migrations') as migration_history_table;
```

If the result is non-null, list versions:

```sql
select version
from supabase_migrations.schema_migrations
order by version;
```

The CLI migration list is the preferred local-versus-remote comparison because it aligns local migration filenames with remote versions. Do not use `migration repair` to reconcile differences.

### B. Expected relation presence and RLS flags

```sql
with expected(table_name) as (
  values
    ('profiles'), ('fitness_profiles'), ('fitness_targets'),
    ('custom_exercises'), ('workout_templates'), ('workout_template_exercises'),
    ('workout_sessions'), ('workout_session_exercises'), ('workout_sets'),
    ('cardio_activities'), ('daily_step_records'), ('daily_step_goals'),
    ('food_items'), ('meal_entries'), ('nutrition_daily_goals'),
    ('hydration_entries'), ('hydration_daily_goals'), ('weight_records'),
    ('weight_goals'), ('progress_photos'), ('account_deletion_operations')
)
select e.table_name,
       c.oid is not null as exists_in_public,
       coalesce(c.relrowsecurity, false) as rls_enabled,
       coalesce(c.relforcerowsecurity, false) as rls_forced,
       c.relkind
from expected e
left join pg_class c
  on c.relnamespace = 'public'::regnamespace
 and c.relname = e.table_name
order by e.table_name;
```

### C. Column definitions for all expected application tables

```sql
select table_name, ordinal_position, column_name, data_type, udt_name,
       is_nullable, column_default, numeric_precision, numeric_scale
from information_schema.columns
where table_schema = 'public'
  and table_name in (
    'profiles','fitness_profiles','fitness_targets','custom_exercises',
    'workout_templates','workout_template_exercises','workout_sessions',
    'workout_session_exercises','workout_sets','cardio_activities',
    'daily_step_records','daily_step_goals','food_items','meal_entries',
    'nutrition_daily_goals','hydration_entries','hydration_daily_goals',
    'weight_records','weight_goals','progress_photos','account_deletion_operations'
  )
order by table_name, ordinal_position;
```

Compare names with the expected table/column inventory above and compare actual types, nullability, and defaults with migration source plus `test/contracts/supabase_schema_contract_test.dart`.

### D. Primary/unique/check/foreign-key constraints and ownership references

```sql
select con.conrelid::regclass as table_name,
       con.conname as constraint_name,
       case con.contype
         when 'p' then 'PRIMARY KEY'
         when 'f' then 'FOREIGN KEY'
         when 'u' then 'UNIQUE'
         when 'c' then 'CHECK'
         when 'x' then 'EXCLUSION'
         else con.contype::text
       end as constraint_type,
       con.confrelid::regclass as referenced_table,
       pg_get_constraintdef(con.oid, true) as definition
from pg_constraint con
where con.connamespace = 'public'::regnamespace
order by con.conrelid::regclass::text, con.conname;
```

### E. Index definitions

```sql
select schemaname, tablename, indexname, indexdef
from pg_indexes
where schemaname = 'public'
order by tablename, indexname;
```

### F. RLS policies, including Storage object policies

```sql
select schemaname, tablename, policyname, permissive, roles, cmd,
       qual as using_expression, with_check
from pg_policies
where schemaname in ('public', 'storage')
order by schemaname, tablename, policyname;
```

### G. Table and schema grants

```sql
select grantee, table_schema, table_name, privilege_type, is_grantable
from information_schema.table_privileges
where table_schema in ('public', 'storage')
order by table_schema, table_name, grantee, privilege_type;
```

```sql
select n.nspname as schema_name,
       case when acl.grantee = 0 then 'PUBLIC' else granted_role.rolname end as grantee_name,
       acl.privilege_type, acl.is_grantable
from pg_namespace n
cross join lateral aclexplode(
  coalesce(n.nspacl, acldefault('n', n.nspowner))
) as acl
left join pg_roles granted_role on granted_role.oid = acl.grantee
where n.nspname in ('public', 'storage', 'supabase_migrations')
order by n.nspname, grantee_name, acl.privilege_type;
```

This reports direct schema ACL entries (including default ACLs where no explicit ACL is stored). It does not expand inherited role memberships; compare table grants and role memberships if an effective privilege depends on a granted role.

```sql
select member.rolname as member_role, granted.rolname as granted_role,
       member.rolinherit, membership.admin_option
from pg_auth_members membership
join pg_roles member on member.oid = membership.member
join pg_roles granted on granted.oid = membership.roleid
order by member.rolname, granted.rolname;
```

This reports role memberships that can affect effective privileges; it does not change role membership.

```sql
select grantee, routine_schema, routine_name, specific_name, privilege_type,
       is_grantable
from information_schema.routine_privileges
where routine_schema = 'public'
  and left(routine_name, 9) = 'fittrack_'
order by routine_name, specific_name, grantee, privilege_type;
```

Check that public/anon have no unexpected application-table privileges, authenticated has the intended operations, goal tables do not acquire unintended delete grants, and `account_deletion_operations` remains service-role-only. Compare actual ACLs and policies together: a SQL grant does not bypass RLS, and an RLS policy does not grant SQL privileges.

### H. Functions/RPC signatures and triggers

```sql
select n.nspname as schema_name, p.proname as function_name,
       pg_get_function_identity_arguments(p.oid) as arguments,
       pg_get_function_result(p.oid) as result_type,
       p.prosecdef as security_definer,
       coalesce(array_to_string(p.proacl, ','), '(default ACL)') as function_acl
from pg_proc p
join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public'
  and left(p.proname, 9) = 'fittrack_'
order by p.proname, arguments;
```

```sql
select n.nspname as schema_name, c.relname as table_name,
       t.tgname as trigger_name, pg_get_triggerdef(t.oid, true) as definition
from pg_trigger t
join pg_class c on c.oid = t.tgrelid
join pg_namespace n on n.oid = c.relnamespace
where not t.tgisinternal
  and n.nspname in ('public', 'storage')
order by n.nspname, c.relname, t.tgname;
```

### I. Storage buckets/settings and safe object counts

```sql
select b.id, b.name, b.public, b.file_size_limit, b.allowed_mime_types,
       count(o.id) as object_count
from storage.buckets b
left join storage.objects o on o.bucket_id = b.id
group by b.id, b.name, b.public, b.file_size_limit, b.allowed_mime_types
order by b.id;
```

This query reads bucket configuration and aggregate object counts, not object paths or contents. For `progress-photos`, expected settings are `public = false`, `file_size_limit = 10485760`, MIME list JPEG/PNG/WebP. Migration 013 changes those settings on conflict; compare before any separately approved deployment.

### J. Migration 003 duplicate-name preflight

```sql
select count(*) as duplicate_owner_name_groups
from (
  select user_id, lower(name)
  from public.custom_exercises
  group by user_id, lower(name)
  having count(*) > 1
) conflicts;
```

Expected result before applying migration 003: `0`. It groups case-insensitively within an owner, matching the unique index. If `custom_exercises` does not exist yet, report the check not applicable because migration 002 is absent; do not infer other migration state from that alone.

### K. Migration 014 account-deletion state

```sql
select status, count(*) as operation_count
from public.account_deletion_operations
group by status
order by status;
```

If the relation is missing, migration 014 is not present (or schema is incomplete). This aggregate exposes no owner IDs. The policy query must also show the expected restrictive `*_deletion_freeze` policies on all 20 user-data tables and `progress_photos_storage_deletion_freeze` on `storage.objects`.

## 4. Read-only CLI commands (Supabase CLI v3.6.0)

The following setup belongs in the authenticated **normal PowerShell** session. It sets environment values for that process only; it does not set Windows `$HOME`, PATH, or a permanent environment variable:

```powershell
$env:SUPABASE_HOME = (Resolve-Path ".\tools\supabase\.supabase-home").Path
$env:SUPABASE_NO_UPDATE_NOTIFIER = "1"
$cli = (Resolve-Path ".\tools\supabase\supabase.exe").Path
$projectRef = "ugbvuvjrzxqyjvyrhcxr"
```

Optional account check, which prints the CLI account identity but no token:

```powershell
& $cli whoami
```

Command audit summary:

| Command | Authentication / network | Read-only assessment |
|---|---|---|
| `whoami` | Requires the existing CLI login; calls the Supabase Management API to identify that account. | Read-only. |
| `migration list --remote=...` | Requires CLI auth and remote database access; may need a database password and Management API read scopes. | Reads local filenames and remote applied-version history. No migrations are applied. CLI may request broader scope for connection setup. |
| `db dump --remote=...` | Requires CLI auth and remote database connection; may require a database password and Docker for `pg_dump`. | Reads schema metadata and prints a dump. It does not execute the returned DDL. |
| `db diff --from migrations --to ...` | Requires CLI auth, remote database connection, and a local shadow database (normally Docker). | Reads remote schema and writes/applies migrations only to the temporary local shadow database. It prints a diff; without `-f` or `--output`, it creates no migration/diff file and does not modify the remote database. |
| `db query --remote=... --read-only` | Requires CLI auth and remote database access; may require a database password. | Executes the supplied SQL in a read-only transaction. The queries in this document are catalog `SELECT`s only. |
| `storage ls --remote=... --recursive` | Requires CLI auth and remote Storage API access. | Read-only object listing. It can expose object paths and may be large; it is not a bucket-settings query. |
| `functions list --remote=...` | Requires CLI auth and Edge Functions read scope. | Read-only deployment metadata listing. |
| `secrets list --remote=...` | Requires CLI auth and Edge Function secrets read scope. | Read-only secret-name/metadata listing; never returns or should expose secret values. |

The CLI's remote database commands can detect a network ban and offer to remove it. That removal changes remote project network configuration. If any command asks for approval to remove/unban a network address or otherwise write to the hosted project, cancel/answer **No** and stop; do not add `--yes`, set `SUPABASE_YES`, or run a network-ban removal command. A read-only inspection must not change network allowlists. See Supabase's [local and hosted project guidance](https://supabase.com/docs/guides/local-development/local-and-hosted-projects), which documents this read-only-command exception.

### Migration history and status

```powershell
& $cli migration list --remote=$projectRef
```

This lists local migration files beside the remote applied-version history; it is read-only. The v3.6.0 help notes that a database password may be required. Never put a password after `--password` or in a command string; if prompted, enter it directly in the user's own terminal, or stop and use Dashboard SQL Editor instead. The CLI help lists that a scoped token may need `database_write` for this command's remote connection path even though the operation only reads migration status; do not expand token scope without separate review.

### Remote schema dump

```powershell
& $cli db dump --remote=$projectRef --schema public
```

This is a read-only schema dump to terminal output by default (no `--file`, no data-only flag). It does not apply DDL. It may require Docker for the CLI's `pg_dump` container and a database password. Managed schemas, including Storage, are not captured; use the SQL catalog queries for policies and bucket settings. Do not redirect to a migration or pipe the output to an apply command.

### Local migration chain versus remote schema diff

```powershell
& $cli db diff --from migrations --to $projectRef --schema public
```

This prints a schema diff for review. **Do not add `-f/--file` or `--output`**: `-f` creates a local migration file, while `--output` writes local diff SQL. The command may build a local shadow database/container and apply migrations to that local shadow only; it reads the remote database and does not apply the returned diff there. Do not execute the printed SQL. If the help/target output does not clearly identify the confirmed reference, stop.

### Direct SQL through a read-only transaction

For individual SQL blocks above, set `$query` to one SELECT and run:

```powershell
$query = @'
select to_regclass('supabase_migrations.schema_migrations') as migration_history_table;
'@
& $cli db query --remote=$projectRef --read-only $query
```

`--read-only` runs the statement in a read-only transaction and the CLI rejects non-read statements before sending them. Use only the catalog `SELECT` statements in this plan. A database password may still be required. No `--yes` flag is needed or recommended.

### Storage object listing (optional, not a bucket-settings query)

```powershell
& $cli storage ls --remote=$projectRef --recursive
```

This is a read-only Storage API listing but lists object paths and can be large/sensitive. It does not report MIME allow-lists, public/private setting, or size limit; the SQL bucket query above is preferred. Skip this if object names/paths do not need review. CLI v3.6.0 has no dedicated bucket-settings listing command.

### Deployed Edge Functions and secret names

```powershell
& $cli functions list --remote=$projectRef
& $cli secrets list --remote=$projectRef
```

Both are read-only Management API listings. `functions list` should contain `delete-account` if deployed. `secrets list` lists secret metadata/names, not values; never use a secret-get command or copy values into a report. The secret-name list alone cannot validate secret values. CLI access scopes may be required (`edge_functions_read` and `edge_functions_secrets_read`).

### Commands intentionally excluded

Do not run `db push`, `db reset`, `migration up`, `migration repair`, `db pull`, `supabase pull`, `functions deploy`, `secrets set/unset`, Storage `cp/mv/rm`, or SQL lacking `--read-only`. In v3.6, pull/diff workflows can write local files, and some pull workflows can also update remote migration history; they are not needed for this inspection.

## 5. Special risk checks and interpretation

### Migration 003 — custom exercise name index

Run the duplicate-group query. A nonzero result is a blocker for the unique index. Compare the actual index definition to `(user_id, lower(name))`; same name with a different definition is not equivalent. Do not drop the old index or change records during inspection.

### Migration 013 — bucket upsert

Read `storage.buckets` settings and aggregate object count. Existing `progress-photos` settings must be compared field by field to private/10 MiB/JPEG-PNG-WebP. `ON CONFLICT(id) DO UPDATE` replaces the configured name, `public`, max size, and allowed MIME types; existing objects are not deleted, but privacy or upload behavior can change. Any bucket mismatch or nonzero object count requires explicit review before a later deployment approval.

### Migration 014 — account-deletion freeze and Edge Function

Compare the full restrictive policy set, `fittrack_account_deletion_in_progress()` security mode/execute grants, `account_deletion_operations` RLS/ACL, and grouped operation statuses. `functions list` verifies deployment metadata for `delete-account`; inspect the local function source to confirm its workflow and required environment names: `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `SUPABASE_SERVICE_ROLE_KEY`. `secrets list` reveals names only and cannot verify values; Supabase may inject standard `SUPABASE_*` values automatically. Never request or display values. If the function is absent, required configuration cannot be established, or a pending operation exists, flag this for owner review; do not execute account deletion or alter any state.

### Migration 015 — grants

Use table grants, schema ACL, and RLS results together. Confirm `PUBLIC` and `anon` have no application table privileges on the 20 user-data tables; authenticated retains only intended grants; goal tables lack unintended delete; the account-deletion operation table is service-role-only. A privilege discrepancy is a finding, not authorization to change it.

## 6. Flutter contract comparison

Repository table usage found in the checked-in gateways includes `profiles`, `fitness_profiles`, `fitness_targets`, `custom_exercises`, all five workout relations, `cardio_activities`, both daily-step relations, `food_items`, `meal_entries`, `nutrition_daily_goals`, both hydration relations, `weight_records`, `weight_goals`, and `progress_photos`. The photo Storage gateway uses bucket `progress-photos`, uploads binary files, creates signed URLs for private reads, and removes objects via Storage. Workouts use the RPCs listed in the expected-object inventory.

The source contract test compares local migration order, types/nullability, ownership constraints, policies/grants, Storage, deletion freeze and RPC signatures. It is not a remote-schema test. After inspection, compare returned catalog output to all 21 tables and the full expected object groups above. Missing names, wrong types/nullability, absent owner FKs, policy operation/role differences, unexpected public grants, function signature/ACL differences, missing trigger/index definitions, or Storage mismatch are deployment blockers requiring review.

## 7. Execution workflow and expected output

1. In the authenticated PowerShell that already has access, set the process-only variables shown above. Do not enter or paste credentials into chat, a file, or command arguments.
2. Run `whoami`; confirm the expected account identity. This plan does not require Codex login.
3. Run `migration list --remote=$projectRef`. Save a sanitized version list only. Local and remote timestamps should match exactly for an already-applied chain. If remote is empty, the local side will show 15 pending timestamps; this is a status result, not permission to apply them.
4. If migration list or database commands request a database password, stop and enter it only in your own interactive PowerShell prompt. Never put it in `--password`, shell history, `.env`, or the report. If no secure prompt is available, stop and use Dashboard SQL Editor.
5. If any command asks to remove a network ban, accept a hosted change, or provide `--yes`/`SUPABASE_YES`, cancel it. Do not allow a read-only inspection to change hosted network configuration.
6. Run the SQL blocks one at a time. A missing migration table or missing expected relation is a finding; do not presume the rest of the project is empty.
7. Review the diff output without applying it. Any `DROP`, `ALTER`, `CREATE`, `REVOKE`, or `GRANT` text in diff output is a proposed difference only, not a command to execute.
8. Run the Edge Function/secrets name listings. Record only deployed function names/status metadata and secret names; never values.
9. Compare every result against the expected inventory and flag inaccessible/permission-denied checks as **UNVERIFIED**, not as empty or absent.

## 8. Authentication, password, and remote-write safety

- No access token, password, service-role key, or credential belongs in this plan or its command lines.
- All SQL blocks are read-only `SELECT` queries (including the one read-only CTE); for CLI execution use `db query --read-only`.
- `migration list`, `db dump`, schema diff output, Storage listing, function list, and secret-name listing inspect state only. `db diff` may produce DDL text but must not be applied.
- Network-ban removal is a remote write even if offered during an otherwise read-only command; decline/cancel it. Never use `--yes` or `SUPABASE_YES` for this inspection.
- If any command unexpectedly proposes or requests a write, cancel it. If the target reference is not exactly `ugbvuvjrzxqyjvyrhcxr`, stop.
- Do not run a migration, reset/repair, account deletion, bucket/policy/grant change, or Edge Function deployment as part of this inspection.

## Files and verification

- Created `docs/reports/SUPABASE_READ_ONLY_REMOTE_INSPECTION_PLAN.md`.
- Updated `DEVELOPMENT_LOG.md` with this plan's dated entry.
- No application source, migrations, credentials, CLI authentication, link metadata, or remote resources were modified by this task.
- CLI invocations in this task were local `--help` inspection only with `SUPABASE_HOME` and `SUPABASE_NO_UPDATE_NOTIFIER=1` set in the PowerShell process. No remote CLI command or SQL was run.
- This is a documentation-only change; no tests were run.

## Audit corrections

- Expanded the schema ACL query into direct grantee/privilege rows and clarified that role-membership inheritance is not expanded.
- Made `fittrack_` function filters literal-prefix checks rather than SQL `LIKE` patterns where `_` is a wildcard.
- Added command-by-command auth/network/read-only classification and a mandatory cancel rule for CLI prompts to remove a remote network ban. No remote operation was run during the audit.
