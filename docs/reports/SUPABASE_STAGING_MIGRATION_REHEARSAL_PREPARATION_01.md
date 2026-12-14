# FitTrack — Staging Migration Rehearsal Preparation (01)

- **Investigation date:** 2026-12-14
- **Scope:** Actual local SQL source review for migrations 001–015; compatibility review against local Supabase contracts; inspection of local Supabase CLI 3.6.0 help. Planning only.
- **Production (user-provided):** FitTrack organization, `Hannankhan203's Project`, ref `ugbvuvjrzxqyjvyrhcxr`.
- **Staging (user-provided):** `FitTrack-Staging`, ref `vqoefwrwvifocvmeahku`, Free plan, Singapore (Southeast Asia).
- **Recommendation:** Suitable for an explicitly authorized staging rehearsal, subject to resolving the CLI batching limitation and retaining the failure stops below. No migration or remote operation was run for this report.

## Evidence boundaries and staging baseline

The staging baseline below is user-supplied output. It was not independently re-queried. The local source, migration files, contract documentation/tests, config, and CLI help were inspected in this task.

| Inspection | Supplied staging result |
|---|---|
| Migration history | All 15 local migration versions have blank Remote entries. |
| Public relations | Zero tables/views. |
| Public routines | Zero public application routines; one platform event-trigger routine `rls_auto_enable`. |
| Public RLS policies | Zero. |
| Storage | Zero buckets and zero objects. |
| `public` schema ACLs | PUBLIC, anon, authenticated, postgres, service_role: USAGE only; pg_database_owner: CREATE and USAGE; no reported grantable privilege. |

These results suggest a clean application schema with Supabase-managed platform prerequisites. They do not establish any production state. Production remains a separate, protected target and must never be supplied as the target reference for staging commands.

## Local configuration and repository contracts

`supabase/config.toml` uses local alias `project_id = "fittrack"`; it is not the staging ref. Its `delete-account` function setting is `verify_jwt = false`, with source comments explaining that the function independently authenticates requests. Do not rely on an implicit link: any future remote command must explicitly target `vqoefwrwvifocvmeahku` and operators must inspect the target text before confirming.

The source contract/repository review and `docs/reports/SUPABASE_READ_ONLY_REMOTE_INSPECTION_PLAN.md` identify the same 20 user-data tables, deletion control table, RPC contracts, and private Storage path model as the migrations. No source-to-migration incompatibility was identified. This does not prove runtime behavior against a remote database. The staging baseline reports platform roles and Storage schemas exist; migrations depend on platform-managed `auth.users`, roles `anon`, `authenticated`, `service_role`, and (013/014) Supabase Storage schema/tables. Migration 006/004 use PostgreSQL built-ins such as `auth.uid()` and JSONB; no custom app extension installation is assumed by the migration set.

## Migration-by-migration source inspection

| Version / filename | Actual SQL purpose and objects | Dependencies, empty-schema safety, assumptions and failure/overwrite risks | Read-only success verification |
|---|---|---|---|
| **001** `202612080001_profile_foundation.sql` | Creates `profiles`, `fitness_profiles`, `fitness_targets` with UUID Auth-linked primary keys, personal/fitness/nullable-target fields, checks and timestamps. Defines `fittrack_set_updated_at()` and three update triggers. Enables RLS; replaces owner policies; revokes anon table rights and grants authenticated CRUD. | Empty app schema safe when Supabase Auth roles/schema exist. FK to `auth.users(id)` with cascade. Named triggers/policies are dropped before recreation; not safe to assume same-named custom policy behavior should be preserved. | Check three tables, columns/checks/FKs, RLS flags and three owner policies; function/trigger inventory; anon/authenticated grants. |
| **002** `202612080002_exercise_library.sql` | Defines `fittrack_is_trimmed_nonempty_text_array(text[])`; creates `custom_exercises` with owner, name/category/description/instructions/muscles/equipment/difficulty/type/timestamps and value/array constraints; creates owner/name index and update trigger; owner RLS, anon revoke and authenticated CRUD. | Requires 001's `fittrack_set_updated_at()` and Auth. Empty table is safe. If a same-named relation has incompatible shape, `IF NOT EXISTS` does not reconcile it. | Inspect columns/checks, helper signature, index, trigger, RLS owner policy and grants. |
| **003** `202612080003_custom_exercise_unique_names.sql` | Drops `custom_exercises_owner_name_idx`; creates unique `custom_exercises_owner_name_uidx` on `(user_id, lower(name))`. | Requires 002. On the supplied empty staging baseline the table has no rows after 002, so no duplicate conflict should exist. Existing case-insensitive duplicate names for one owner cause failure. It replaces an index, not rows. | Query duplicate groups before; after, confirm no duplicates and index is valid/unique with definition on `user_id, lower(name)`. |
| **004** `202612080004_workout_foundation.sql` | Creates `workout_templates`, `workout_template_exercises`, `workout_sessions`, `workout_session_exercises`, `workout_sets`; adds session abandonment/snapshot/plan/notes/finite-value constraints; composite owner FKs; indexes including active-session and duplicate-exercise uniqueness; updated-at, lifecycle-protection and set-compaction triggers. Defines template create/update/replace RPCs; session start/update/add/reorder/remove/finish; previous-performance and analytics; set save/delete RPCs. Enables RLS, replaces policies, revokes public/anon and grants table/RPC access to authenticated. | Depends on Auth, 001 helper, and 002 custom exercise table; built-in exercise IDs are intentionally app catalog strings rather than FK rows. Empty schema is the expected path. ADD CONSTRAINT statements assume constraints absent; the observed no-tables baseline satisfies that. Any incompatible pre-created objects or conflicting rows can fail DDL. Named policy/trigger replacement is limited to its names. Runtime RPC deletes are owner/active-session scoped. Template metadata+exercise replacement RPC is transactional. | Verify five tables, composite FKs, checks, indexes, trigger set, RLS/policy set, authenticated-only execute grants and all RPC signatures listed below. Use staging integration tests for atomic template update and workout lifecycle. |
| **005** `202612080005_cardio_activities.sql` | Creates `cardio_activities` with Auth owner, type/title/time, positive `duration_seconds bigint`, optional distance/calories/notes and timestamps/range/finite checks; owner/date index, updated-at trigger, owner RLS, public/anon revokes, authenticated CRUD. | Requires Auth and 001 timestamp helper. Empty schema safe. | Inspect columns/types/checks/FK, index, trigger, RLS policy and grants. |
| **006** `202612080006_cardio_progress_analytics.sql` | Defines `fittrack_cardio_analytics(p_from timestamptz default null, p_through timestamptz default null) returns jsonb`, security invoker; removes public/anon execute and grants authenticated execute. | Requires 005; role/table grants and RLS remain the data boundary. | Inspect exact `pg_proc` signature, security mode, function definition and execute ACL; invoke through app only in staging to verify response. |
| **007** `202612080007_daily_steps.sql` | Creates `daily_step_records` and one-per-user `daily_step_goals`, date/count/source checks, owner/date index, updated-at triggers, RLS owner policies and authenticated grants (goal grants are select/insert/update). | Requires Auth and timestamp helper. Empty schema safe. | Verify two tables, owner keys, date uniqueness/checks, trigger, RLS and role grants. |
| **008** `202612090008_food_catalog.sql` | Creates `food_items` for built-in/custom foods with nullable owner, data-kind and nutritional/serving/provenance fields; quality checks; owner/category, aliases GIN and name-search indexes; update trigger; RLS permits visible built-in/own custom reads and owned custom writes; authenticated grants. | Requires Auth. Does not seed the bundled food catalog; app-bundled records are local. Empty schema safe. | Inspect fields/checks/indexes/trigger/RLS. Verify app bundled catalog works offline and custom rows are owner-bound; no catalog seed should be expected in DB. |
| **009** `202612090009_meal_logging.sql` | Creates owner-scoped `meal_entries` with food/name/nutrient snapshots, meal/date/quantity fields and history indexes; update trigger, RLS and authenticated CRUD. | Requires Auth/helper. Intentionally no FK from snapshots to food items. Empty schema safe. | Verify table columns, owner/date indexes, RLS and grants; verify no food FK by design. |
| **010** `202612090010_nutrition_daily_goals.sql` | Creates per-user `nutrition_daily_goals` with nullable manually entered calories/macros, numeric bounds and at-least-one-target check; update trigger, owner RLS and authenticated select/insert/update (no delete). | Requires Auth/helper. Empty schema safe. | Inspect four target columns/checks, trigger, RLS and exact grants including absence of authenticated DELETE. |
| **011** `202612090011_hydration_tracking.sql` | Creates `hydration_entries` and `hydration_daily_goals`, owner/date history index, positive amount/range checks and timestamps; triggers, RLS, entry CRUD and goal select/insert/update. | Requires Auth/helper. Empty schema safe. | Verify both schemas, limits, index, triggers, owner policies and grants. |
| **012** `202612090012_weight_management.sql` | Creates `weight_records` and `weight_goals`, positive bounded canonical kg values, one-record-per-owner/date and unique per-owner goal; history index, triggers, owner RLS, record CRUD and goal select/insert/update. | Requires Auth/helper. Empty schema safe. | Verify columns/numeric bounds/unique keys/indexes/triggers/RLS and grants. |
| **013** `202612090013_progress_photos.sql` | Creates `progress_photos` metadata with owner/date/path/MIME/byte size/dimensions/note constraints, index/update trigger, owner RLS and authenticated CRUD. Inserts/upserts `storage.buckets` ID `progress-photos` with private visibility, 10 MiB limit and JPEG/PNG/WebP MIME allowlist. Replaces four owner-folder Storage object policies for select/insert/update/delete. | Requires Auth and Supabase Storage schema/roles. Bucket conflict clause updates bucket name/public/file-size/MIME settings: it overwrites config, not objects. Supplied staging baseline says zero buckets/objects; verify immediately before apply. The empty schema is expected; migration must fail/stop if a bucket has appeared or inventory is unavailable. | Verify metadata table/policy/index/trigger; bucket ID, `public=false`, size `10485760`, exact allowed MIME list; four policy definitions, owner folder rule; authenticated upload/list/download via signed URL/delete only in staging. |
| **014** `202612100014_account_deletion_operations.sql` | Creates service-role-only `account_deletion_operations` with UUID operation key, nullable unique owner, enumerated status and completion/error/timestamp checks; partial owner index; enables RLS, revokes public/anon/authenticated and grants service_role. Defines stable security-definer `fittrack_account_deletion_in_progress()` with fixed search path and authenticated execute only. Replaces and installs 20 restrictive table freeze policies plus one restrictive progress-photo `storage.objects` policy. | Requires previous user tables, Auth helper/function context, roles and Storage. No Auth FK allows operation status after Auth deletion. Migration alone creates no operation rows and no rows are deleted. Function deploy/config is separate and explicitly out of scope; keep account deletion disabled. A pending non-completed operation causes owner freeze. | Verify table constraints/index/RLS/ACL, function signature/security/search path/execute ACL, all 20 table policies and the Storage policy; confirm zero rows in operation table. Never test deletion or create operation rows. |
| **015** `202612110015_account_table_public_grant_hardening.sql` | Revokes all privileges from `PUBLIC` and `anon` on exactly the 20 user-data tables. No new table/function/trigger. | Requires all 20 tables from 001–013; does not change schema ACL or authenticated/service-role table/function grants. | Confirm no PUBLIC/anon table privileges for all 20; authenticated/service-role grants remain intended; RLS remains enabled; compare function execute privileges unchanged. |

### Exact application table columns defined by the migrations

This inventory is read from the `CREATE TABLE` definitions (columns added/altered later in 004 are included in the resulting list):

| Migration | Relation : columns |
|---|---|
| 001 | `profiles`: `user_id`, `full_name`, `date_of_birth`, `gender`, `height_cm`, `preferred_measurement_unit`, `created_at`, `updated_at`; `fitness_profiles`: `user_id`, `current_weight_kg`, `preferred_weight_unit`, `activity_level`, `experience_level`, `goal_category`, `created_at`, `updated_at`; `fitness_targets`: `user_id`, `current_weight_kg`, `target_weight_kg`, `daily_calorie_target`, `daily_protein_target_grams`, `daily_carbohydrate_target_grams`, `daily_fat_target_grams`, `created_at`, `updated_at`. |
| 002 | `custom_exercises`: `id`, `user_id`, `name`, `category_id`, `description`, `instructions`, `primary_muscles`, `secondary_muscles`, `equipment`, `difficulty`, `exercise_type`, `created_at`, `updated_at`. |
| 004 | `workout_templates`: `id`, `owner_user_id`, `name`, `description`, `created_at`, `updated_at`; `workout_template_exercises`: `id`, `owner_user_id`, `template_id`, `exercise_id`, `exercise_source`, `exercise_owner_id`, `exercise_order`, `planned_sets`, `target_repetitions`, `target_weight_kg`, `notes`, `created_at`, `updated_at`; `workout_sessions`: `id`, `owner_user_id`, `source_template_id`, `workout_name`, `started_at`, `completed_at`, `abandoned_at`, `status`, `notes`, `created_at`, `updated_at`; `workout_session_exercises`: `id`, `owner_user_id`, `session_id`, `exercise_id`, `exercise_source`, `exercise_owner_id`, `exercise_order`, `notes`, `created_at`, `updated_at`; `workout_sets`: `id`, `owner_user_id`, `session_exercise_id`, `set_number`, `repetitions`, `weight_kg`, `is_completed`, `notes`, `created_at`, `updated_at`. |
| 005 | `cardio_activities`: `id`, `owner_user_id`, `activity_type_id`, `title`, `activity_at`, `duration_seconds`, `distance_km`, `calories_burned_kcal`, `notes`, `created_at`, `updated_at`. |
| 007 | `daily_step_records`: `id`, `owner_user_id`, `record_date`, `step_count`, `recording_source`, `created_at`, `updated_at`; `daily_step_goals`: `user_id`, `daily_target`, `created_at`, `updated_at`. |
| 008 | `food_items`: `food_id`, `owner_user_id`, `is_built_in`, `english_name`, `local_name`, `category`, `description`, `aliases`, `calories_kcal`, `protein_g`, `carbohydrates_g`, `fat_g`, `fiber_g`, `sugar_g`, `saturated_fat_g`, `servings`, `source_name`, `source_reference`, `data_quality`, `provenance_notes`, `created_at`, `updated_at`. |
| 009 | `meal_entries`: `id`, `owner_user_id`, `food_id`, `food_name_snapshot`, `meal_type`, `calendar_date`, `quantity_grams`, `calories_kcal`, `protein_g`, `carbohydrates_g`, `fat_g`, `fiber_g`, `sugar_g`, `saturated_fat_g`, `created_at`, `updated_at`. |
| 010 | `nutrition_daily_goals`: `user_id`, `daily_calories_kcal`, `daily_protein_g`, `daily_carbohydrates_g`, `daily_fat_g`, `created_at`, `updated_at`. |
| 011 | `hydration_entries`: `id`, `user_id`, `amount_ml`, `consumed_date`, `consumed_at`, `created_at`, `updated_at`; `hydration_daily_goals`: `user_id`, `target_ml`, `created_at`, `updated_at`. |
| 012 | `weight_records`: `id`, `owner_user_id`, `weight_kg`, `measured_on`, `created_at`, `updated_at`; `weight_goals`: `id`, `owner_user_id`, `target_weight_kg`, `goal_created_on`, `created_at`, `updated_at`. |
| 013 | `progress_photos`: `id`, `owner_user_id`, `storage_object_path`, `capture_date`, `mime_type`, `file_size_bytes`, `image_width`, `image_height`, `note`, `created_at`, `updated_at`. |
| 014 | `account_deletion_operations`: `operation_id`, `owner_user_id`, `status`, `storage_cleanup_completed`, `database_cleanup_completed`, `auth_deletion_completed`, `last_error_code`, `created_at`, `updated_at`, `completed_at`. |
| 003, 006, 015 | No table columns added. 003 changes an index; 006 adds an RPC; 015 changes table ACLs. |

### Migration 004 RPC signatures

The SQL defines: `fittrack_replace_workout_template_exercises(uuid,jsonb)`, `fittrack_create_workout_template(text,text,jsonb)`, `fittrack_update_workout_template(uuid,text,text,jsonb)`, `fittrack_start_workout_session(uuid,text)`, `fittrack_update_active_workout(uuid,text,text)`, `fittrack_add_workout_session_exercise(uuid,text,text,uuid,integer,integer,numeric,text)`, `fittrack_reorder_workout_session_exercises(uuid,uuid[])`, `fittrack_remove_workout_session_exercise(uuid,uuid)`, `fittrack_finish_workout_session(uuid,text)`, `fittrack_previous_workout_performance(uuid)`, `fittrack_workout_analytics(timestamptz,timestamptz,timestamptz,uuid,integer)`, `fittrack_save_workout_set(uuid,uuid,integer,numeric,boolean,text)`, and `fittrack_delete_workout_set(uuid)`. The SQL revokes PUBLIC/anon execute and grants authenticated execution for the client RPCs.

## Cross-migration dependencies and risks

1. 001 establishes the shared update trigger helper; 002 depends on it; 003 depends on 002.
2. 004 depends on Auth, the 001 helper and `custom_exercises`; it creates its internal workout parent/child dependencies in order.
3. 005 depends on the timestamp helper; 006 depends on 005.
4. 007–012 depend on Auth and/or the shared timestamp helper but have no inter-feature FK dependency that changes the listed migration order.
5. 013 depends on Supabase Storage platform tables and policies plus Auth. Its bucket upsert can overwrite a same-ID configuration; supplied baseline says none exists, subject to last-moment verification.
6. 014 depends on all preceding application tables and Storage; its freeze policies call the helper and rely on service-role bypass for the separate Edge Function.
7. 015 must follow creation of the 20 user-data tables. It only revokes PUBLIC/anon table grants and leaves the supplied schema ACLs unchanged.

No source correction is identified for the supplied clean staging baseline. Risks that remain are clean-baseline evidence being stale, actual CLI's inability to stop after a selected version, unexpected API/network-ban prompts, database password/permission requirements, and non-atomic whole-chain recovery assumptions. Do not use `migration repair` to paper over history differences. If a migration fails, stop, save sanitized output, run read-only history/schema checks, and review the exact failure before any retry; do not reset, repair, or continue blindly.

## Supabase CLI 3.6.0 capabilities verified locally

The project-local `tools/supabase/supabase.exe` reported **3.6.0**. Only local help/version commands were run, with `SUPABASE_HOME` process-scoped to the existing project-local home and `SUPABASE_NO_UPDATE_NOTIFIER=1`. No login, link, or remote CLI command was run.

### Dry run

Help confirms:

```powershell
& $cli db push --dry-run --skip-vault --remote=vqoefwrwvifocvmeahku
```

`--dry-run` prints the migrations that would be applied and does not apply migrations. `--remote=<ref>` explicitly chooses a remote ref rather than relying on whatever project is linked. `--skip-vault` is important because `db push` help states that Vault secrets from config are updated before migrations unless skipped. Do not use `--yes`, `--include-all`, roles, seeds or a password argument. This command is not run by this report; it is a remote read/preview and may require CLI authentication, a database password prompt and documented scopes. If the command requests network-ban removal or any other hosted mutation, cancel it. A dry-run does not prove migration SQL succeeds.

### Pending status

Help confirms:

```powershell
& $cli migration list --remote=vqoefwrwvifocvmeahku
```

This lists local migration files beside the target database's applied history; it does not apply migrations. Explicit `--remote` avoids the linked-project default. CLI help notes remote database connection/password needs and that `database_write` scope may be requested even for the migration-status operation. Do not broaden scope or enter a password in a command argument; stop if no secure interactive method is available. Supplied baseline already reports all 15 Remote entries blank.

### Version-range limitation

CLI 3.6.0 `db push --help` shows no version/count/range selector; `migration up --help` likewise has no selector and has no dry-run flag. `db push` applies the pending local migration set; `migration up` applies pending migrations. Therefore the verified CLI cannot safely implement A–F as separate remote apply batches while using the complete repository migration directory. Do not copy/omit files, hand-run migration SQL, fake ledger entries, or use `--include-all` to simulate groups. The safe, verified procedure is one explicit-target `db push` of the exact ordered chain after dry-run and separate authorization, followed by A–F read-only checkpoints against the completed staging schema. If a stop-before-next-group gate is mandatory, treat that as a blocker and obtain a separately reviewed, tested migration-runner procedure first.

## Read-only SQL for independent verification

Use the staging Dashboard SQL Editor or, only after separate authorization, `supabase db query --remote=vqoefwrwvifocvmeahku --read-only "<SELECT statement>"`. These queries are read-only `SELECT`s. Do not run any output through as DDL. If a view/relation is missing or a query fails for permissions, report it as unverified; do not change permissions to make inspection work.

### Applied migration history

```sql
select version
from supabase_migrations.schema_migrations
order by version;
```

Expected after complete rehearsal: the 15 versions listed in this report, in ascending order.

### Relation, column, RLS, constraints and index inventories

```sql
select n.nspname as schema_name, c.relname as relation_name,
       c.relkind, c.relrowsecurity as rls_enabled,
       c.relforcerowsecurity as rls_forced
from pg_class c
join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'public' and c.relkind in ('r','p','v','m','f')
order by c.relname;

select table_name, ordinal_position, column_name, data_type,
       is_nullable, column_default
from information_schema.columns
where table_schema = 'public'
order by table_name, ordinal_position;

select conrelid::regclass as table_name, conname,
       contype, pg_get_constraintdef(oid) as definition
from pg_constraint
where connamespace = 'public'::regnamespace
order by conrelid::regclass::text, conname;

select schemaname, tablename, indexname, indexdef
from pg_indexes
where schemaname = 'public'
order by tablename, indexname;
```

### RLS policies, role grants, routines and triggers

```sql
select schemaname, tablename, policyname, permissive, roles,
       cmd, qual, with_check
from pg_policies
where schemaname = 'public'
order by tablename, policyname;

select grantee, table_schema, table_name, privilege_type, is_grantable
from information_schema.role_table_grants
where table_schema = 'public'
order by table_name, grantee, privilege_type;

select n.nspname as schema_name, p.proname,
       pg_get_function_identity_arguments(p.oid) as arguments,
       pg_get_function_result(p.oid) as result,
       p.prosecdef as security_definer,
       has_function_privilege('anon', p.oid, 'EXECUTE') as anon_execute,
       has_function_privilege('authenticated', p.oid, 'EXECUTE') as authenticated_execute
from pg_proc p join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public'
order by p.proname, arguments;

select event_object_schema, event_object_table, trigger_name,
       action_timing, event_manipulation, action_statement
from information_schema.triggers
where event_object_schema = 'public'
order by event_object_table, trigger_name;
```

### Focused checks: 003, 013, 014 and 015

```sql
-- Before 003: expect zero rows. Run only if custom_exercises exists.
select user_id, lower(name) as normalized_name, count(*) as duplicate_count
from public.custom_exercises
group by user_id, lower(name)
having count(*) > 1;

-- 013 bucket configuration; expect one private bucket with listed settings.
select id, name, public, file_size_limit, allowed_mime_types
from storage.buckets
where id = 'progress-photos';

-- 013 owner-folder policies and 014 freeze policy.
select policyname, permissive, roles, cmd, qual, with_check
from pg_policies
where schemaname = 'storage' and tablename = 'objects'
  and policyname like 'progress_photos%'
order by policyname;

-- 014: expect zero rows; never insert/test an operation.
select operation_id, status, owner_user_id
from public.account_deletion_operations;

-- 015: expect no PUBLIC or anon grants on the 20 app data relations.
select grantee, table_name, privilege_type
from information_schema.role_table_grants
where table_schema = 'public'
  and grantee in ('PUBLIC', 'anon')
  and table_name in (
    'profiles','fitness_profiles','fitness_targets','custom_exercises',
    'workout_templates','workout_template_exercises','workout_sessions',
    'workout_session_exercises','workout_sets','cardio_activities',
    'daily_step_records','daily_step_goals','food_items','meal_entries',
    'nutrition_daily_goals','hydration_entries','hydration_daily_goals',
    'weight_records','weight_goals','progress_photos'
  )
order by table_name, grantee, privilege_type;
```

The `storage.buckets` query should return zero rows before migration 013 according to the supplied baseline. After 013, exactly one row is expected. `storage.objects` row counts need not be disclosed; user data should not be printed. For 015 also verify `account_deletion_operations` remains service-role-only and that authenticated access to required application tables remains as intentionally granted.

## Checkpoint plan (staging only; no command executed)

Because v3.6.0 cannot bound the apply by version, these checkpoints are post-run audits of the single migration-runner execution. Do not continue if the dry-run lists unexpected files/target, if preflight differs from the supplied baseline, or if any migration fails. Do not make production changes under this plan.

### Checkpoint A — 001–003

- **Preconditions:** Explicit separate authorization for the staging write; target confirmed exactly `vqoefwrwvifocvmeahku`; all 15 pending versions match; no app tables/routines, no existing custom-exercise data; Auth roles/schema available.
- **Command:** No standalone A-only command is supported by the verified CLI options. A full-chain apply command is shown under “Final ordered staging execution” below.
- **Expected:** `profiles`, `fitness_profiles`, `fitness_targets`, `custom_exercises`; helpers/triggers, owner RLS and authenticated grants; unique case-insensitive owner/name index.
- **Verify:** History versions 001–003; table/column/FK/constraint/RLS/trigger/grant queries; duplicate query returns no rows; index definition and validity.
- **Success:** All A objects match source; no duplicate rows; history exact.
- **Stop/recovery:** Any collision/incompatible object/failed index: stop, retain sanitized output, inspect history and schema read-only. Do not delete rows, drop objects or repair history.

### Checkpoint B — 004–006

- **Preconditions:** A passes; no unexpected objects/rows; built-in exercise identity strings match app format; RPC/grant baseline clear.
- **Expected:** Five workout tables, relationship/active-session indexes, constraints/triggers/RLS; all listed workout RPCs; cardio table and analytics RPC.
- **Verify:** History through 006; catalog queries; compare all function argument/result signatures and execute grants to migration source and gateway; staging integration tests verify atomic template update plus workout/cardio write/read paths.
- **Success:** Expected objects and client contracts agree; owner scoping and invalid cross-owner references are rejected by isolated staging tests.
- **Stop/recovery:** RPC mismatch, partial schema, or security/grant deviation: stop; do not repair/continue.

### Checkpoint C — 007–012

- **Preconditions:** B passes; migrations 007–012 remain pending and in exact order.
- **Expected:** Step records/goals, food catalog, meal snapshots, nutrition goals, hydration entries/goals, weight records/goals; indexes/triggers/RLS/grants.
- **Verify:** History through 012; relation/column/constraints/index/policy/grant queries; app gateway contract review; staging integration tests exercise one controlled test user per owner boundary.
- **Success:** Feature contracts match; no hardcoded owner; records and nullable target semantics round-trip.
- **Stop/recovery:** Any unexpected objects, failed role/RLS checks, or write/read mismatch: stop and review; do not use real user data.

### Checkpoint D — 013

- **Preconditions:** C passes. Immediately before apply, confirm project ref again; repeat bucket/object inventory and confirm `progress-photos` absent with successful permissions. The supplied baseline currently reports 0/0. Abort if a bucket/object exists or inventory is inconclusive.
- **Expected:** `progress_photos`, private `progress-photos` bucket, 10 MiB maximum, JPEG/PNG/WebP allowlist, metadata RLS and four owner-folder Storage policies.
- **Verify:** Bucket query; catalog/policy queries; staging-only owner upload, signed download and delete tests; verify another test owner cannot access the object or metadata.
- **Success:** Exact private settings and ownership predicates match SQL/client path format; no orphan metadata/object after completed operations.
- **Stop/recovery:** Existing bucket, changed MIME/size/privacy, API/policy mismatch, or failed lifecycle: stop before write or pause after migration and review. Do not delete bucket/objects or rewrite settings ad hoc.

### Checkpoint E — 014

- **Preconditions:** D passes. Keep account deletion UI/action disabled. Do not deploy function, configure secrets or create an operation row.
- **Expected:** Service-role-only operation table; secure helper; 20 restrictive data freeze policies and Storage freeze policy.
- **Verify:** History includes 014; table RLS/constraints/grants; helper security-definer/search path and execute ACL; count/exact names of freeze policies; operation table contains zero rows.
- **Success:** Freeze policies do not affect owners without active operation rows; operation table is not accessible to anon/authenticated; deletion action remains disabled.
- **Stop/recovery:** Any operation row appears, policy helper error, or ordinary account access is unexpectedly frozen: do not initiate deletion; stop and escalate for reviewed recovery. Do not change policies.

### Checkpoint F — 015

- **Preconditions:** E passes; all 20 application tables exist; exact history ends at 014.
- **Expected:** PUBLIC/anon table privileges revoked on the 20 user tables; authenticated/service_role grants unchanged; no schema ACL changes.
- **Verify:** History includes 015; PUBLIC/anon table grant query returns zero rows; authenticated grants/RLS are correct; schema ACL output stays as supplied (USAGE only except pg_database_owner CREATE+USAGE); function execute grants match prior checkpoints.
- **Success:** Full history exactly 001–015, all 21 expected relations, RLS/policy/grant/RPC/Storage contracts match, no unreviewed object drift.
- **Stop/recovery:** Any authenticated app access breaks or unexpected grants remain: stop; do not restore grants ad hoc or run repair.

## Final ordered staging execution (proposal only)

This is the one verified apply shape if, after separate authorization, the user chooses a full-chain staging rehearsal. The explicit reference targets staging regardless of a production link. It is **not run** here:

```powershell
# Process-scoped local CLI home only; use the existing project-local directory.
$env:SUPABASE_HOME = (Resolve-Path '.\tools\supabase\.supabase-home').Path
$env:SUPABASE_NO_UPDATE_NOTIFIER = '1'
$cli = '.\tools\supabase\supabase.exe'

# First review the pending versions; read-only, but connects to the explicit stage.
& $cli migration list --remote=vqoefwrwvifocvmeahku

# Preview only; skip vault synchronization and inspect all output.
& $cli db push --dry-run --skip-vault --remote=vqoefwrwvifocvmeahku

# Only after a later explicit staging-write approval and successful review:
# interactive confirmation must remain enabled; never add --yes.
& $cli db push --skip-vault --remote=vqoefwrwvifocvmeahku
```

`migration list` and dry-run make remote reads/connection attempts and were not executed in this task. CLI help says `db push` updates Vault before migrations unless `--skip-vault`; included flag prevents that path. An actual `db push` is a remote schema write and is prohibited in this task. It applies the pending migrations in order as one runner operation and does not allow pause between A–F using a version selector. The prompt/confirmation is not a substitute for reviewing the explicit target. Never pass database passwords in arguments; if the secure environment cannot prompt, stop. If an attempted read command requests network-ban removal, cancel it.

After the full staging apply, perform checkpoints A–F as read-only audits in order and run the existing schema contract and feature integration tests. If any version fails, stop immediately. Do not assume the entire command is atomic, and do not assume a failed command means no earlier migrations were applied. Re-run only read-only migration history/schema checks and request review before recovery.

## Recommended next action and blockers

1. Confirm staging ref `vqoefwrwvifocvmeahku` and its Free-plan baseline are still correct immediately before any staging write.
2. Decide whether post-run group verification is acceptable, given CLI 3.6.0 cannot apply version-bounded batches. If group-by-group pause is mandatory, do not proceed until a separate runner approach is reviewed and proven without touching production.
3. Obtain explicit staging migration-write authorization. Current task grants none.
4. Review and save the dry-run output and make sure it lists exactly the 15 local versions against the staging reference, with no other hosted change request.
5. Apply only to staging after approval; stop on any failure and run checkpoints A–F.
6. Keep production `ugbvuvjrzxqyjvyrhcxr` untouched. Do not deploy/configure/enable the account-deletion Edge Function as part of this rehearsal.

## Scope confirmation

### Exact local files inspected

- `supabase/config.toml`
- All 15 files in `supabase/migrations/`, listed in the migration table above.
- `supabase/functions/delete-account/index.ts` (repository/function/storage contract references only; no invocation).
- `lib/features/profile/data/profile_table_gateway.dart`
- `lib/features/workouts/data/custom_exercise_gateway.dart`
- `lib/features/workouts/data/workout_template_gateway.dart`
- `lib/features/workouts/data/workout_session_gateway.dart`
- `lib/features/cardio/data/cardio_activity_gateway.dart`
- `lib/features/steps/data/daily_steps_gateway.dart`
- `lib/features/nutrition/data/custom_food_gateway.dart`
- `lib/features/nutrition/data/meal_gateway.dart`
- `lib/features/nutrition/data/nutrition_goals_gateway.dart`
- `lib/features/hydration/data/hydration_gateway.dart`
- `lib/features/weight/data/weight_gateway.dart`
- `lib/features/progress_photos/data/progress_photo_gateway.dart`
- `lib/features/account_data/data/supabase_personal_data_repository.dart`
- `test/contracts/supabase_schema_contract_test.dart`
- `docs/reports/SUPABASE_READ_ONLY_REMOTE_INSPECTION_PLAN.md`
- Project-local CLI `tools/supabase/supabase.exe` via `--version` and local `--help` only.

The only commands run were local file reads, local CLI `--version`/`--help`, local Git status and final diff validation. No remote CLI invocation, SQL execution, authentication, link, migration, database/Storage modification, Edge Function operation, credential inspection, account operation, application code change, migration edit or commit occurred.
