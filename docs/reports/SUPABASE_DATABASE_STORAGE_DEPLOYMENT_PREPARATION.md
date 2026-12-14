# Supabase Database & Storage Deployment Preparation

- **Date:** 2026-12-14
- **Scope:** Read-only review of source migrations, Flutter contracts, Storage behavior, and deployment tooling. No remote write was performed.
- **Recommendation:** **BLOCKED**. The Supabase CLI is unavailable, the checkout is not linked to a verified remote project reference, and remote migration history cannot be inspected. The migration source is not ready to apply until that preflight is completed against the intended project.

## Executive summary

All 15 repository migrations were reviewed in timestamp order, and the existing source-derived schema contract test passed (6 tests). The schema names, key columns, ownership model, RPC signatures, RLS expectations, and progress-photo Storage contract match the Flutter gateways covered by that contract. This establishes compatibility between checked-in source and checked-in migrations; it does not establish the state of the remote database.

The migrations include intentionally destructive, owner-scoped runtime RPC operations (for example replacing template children and deleting workout sets), narrow object replacement (`DROP INDEX`/policies/triggers), an upsert that overwrites the named progress-photo bucket's settings, and account-deletion freeze controls. No migration contains `DROP TABLE` or `TRUNCATE`. Migration 014 must be coordinated with the trusted account-deletion Edge Function because it installs freeze policies for that lifecycle. Migration 015 is a least-privilege grant hardening migration.

The local Supabase CLI is not installed (`supabase --version` returned exit code 1: command not recognized). `supabase/config.toml` contains only the local alias `project_id = "fittrack"`; there is no linked-project metadata. Consequently CLI authentication, target project identity, migration history, and remote object compatibility could not be verified. Per the deployment safety requirements, no attempt was made to install or invoke an alternate CLI, and no migration or Storage operation was attempted.

## Migration-by-migration review

| Order / file | Objects and behavior | Security, dependencies, and risk |
|---|---|---|
| 001 `202612080001_profile_foundation.sql` | Creates `profiles`, `fitness_profiles`, and `fitness_targets`, all keyed to `auth.users`; adds personal fields, fitness details, nullable target fields, timestamps, value checks, `fittrack_set_updated_at()` and per-table update triggers. | Enables RLS; installs owner-only access policies; revokes `anon`, grants authenticated CRUD. Depends on Supabase Auth `auth.users`. Later migration 015 explicitly revokes `PUBLIC` too. |
| 002 `202612080002_exercise_library.sql` | Creates `custom_exercises` with owner, exercise metadata, text-array instructions/muscles/equipment, difficulty/type, timestamps, validation helper `fittrack_is_trimmed_nonempty_text_array`, owner/name index, and update trigger. | RLS owner policy; anon revoke and authenticated CRUD. Depends on Auth. |
| 003 `202612080003_custom_exercise_unique_names.sql` | Drops `custom_exercises_owner_name_idx` if present, then creates a unique owner-scoped case-insensitive name index. | Narrow destructive DDL: replaces the old non-unique index, not table data. Depends on migration 002/table and index. Existing duplicate names would prevent unique-index creation; preflight should confirm none if the migration has partially been applied outside migration history. |
| 004 `202612080004_workout_foundation.sql` | Creates `workout_templates`, `workout_template_exercises`, `workout_sessions`, `workout_session_exercises`, `workout_sets`; composite owner foreign keys; uniqueness/order/lifecycle/finite-value constraints; history/performance indexes. Adds `abandoned_at`, session snapshot plan columns, and associated constraints with repeatable guards. Creates updated-at, session lifecycle, and set-compaction triggers. Defines template create/update/replace RPCs; session start/update/add/reorder/remove/finish RPCs; previous-performance, analytics, save-set, and delete-set RPCs. | RLS for all tables. Templates/children use owner policies; sessions allow owner read/insert/update with lifecycle restrictions and no direct delete; session child/set writes are limited to the owner's active session. Revokes anon and grants authenticated table access, with policies constraining effective operations. RPC execution revoked from public/anon and granted to authenticated. Uses `auth.users`, custom exercises, and built-in exercise identity strings. Atomic template update validates owner, metadata and custom references, then updates metadata and replaces child rows in one transaction. `DROP TRIGGER/POLICY IF EXISTS` replaces named objects. RPC `DELETE`s are scoped to a caller-owned template/session/set and are runtime behavior, not migration-time data wipes. |
| 005 `202612080005_cardio_activities.sql` | Creates `cardio_activities` with owner, type/title/time, bigint seconds, optional distance/calories/notes and timestamps; finite/range/type checks, owner/date index, update trigger. | RLS owner-only; public/anon revoked; authenticated CRUD. Depends on Auth. |
| 006 `202612080006_cardio_progress_analytics.sql` | Creates `fittrack_cardio_analytics(p_from timestamptz default null, p_through timestamptz default null) returns jsonb`, a bounded owner-scoped analytics aggregate. | Security invoker; execute revoked from public/anon and granted to authenticated. Depends on migration 005. |
| 007 `202612080007_daily_steps.sql` | Creates `daily_step_records` (owner/date unique, step count/source) and `daily_step_goals` (one per user), timestamps, range/date checks, owner/date index and update triggers. | RLS owner-only; public/anon revoked; authenticated CRUD for records and select/insert/update for goals. Depends on Auth. |
| 008 `202612090008_food_catalog.sql` | Creates `food_items` with text ID, nullable owner, built-in/custom discriminator, names/local name/category/aliases, nutrient numerics, serving JSON, provenance, quality metadata and timestamps. Adds ownership/data-quality/nutrient checks, owner/category/name indexes, alias GIN and English full-text index. | RLS allows authenticated reads of built-ins and own custom foods, and insert/update/delete of own custom foods. Authenticated grants are policy constrained. Built-in catalog rows are bundled by the app; this migration does not seed them. Depends on Auth. |
| 009 `202612090009_meal_logging.sql` | Creates `meal_entries` with owner, food ID and immutable food-name/nutrient snapshot, meal/date/quantity, macro and optional micronutrient values, timestamps and owner/date history indexes. | RLS owner-only and authenticated CRUD. Intentionally no FK to `food_items`, preserving meal snapshots if a custom food is removed. Depends on Auth. |
| 010 `202612090010_nutrition_daily_goals.sql` | Creates one `nutrition_daily_goals` row per user, nullable calorie/protein/carbohydrate/fat targets, timestamps and bounded finite-value checks; at least one target is required. | RLS owner-only; authenticated select/insert/update (no delete grant). Depends on Auth. |
| 011 `202612090011_hydration_tracking.sql` | Creates `hydration_entries` (1–5000 ml, consumed date/time) and `hydration_daily_goals` (1–15000 ml), owner/date index and updated-at triggers. | RLS owner-only; authenticated CRUD for entries and select/insert/update for goals. Depends on Auth. |
| 012 `202612090012_weight_management.sql` | Creates `weight_records` (numeric kg, date, one record per owner/day) and `weight_goals` (one owner goal), finite positive bounded kg values, history index and update triggers. | RLS owner-only; authenticated CRUD for records and select/insert/update for goals. Depends on Auth. |
| 013 `202612090013_progress_photos.sql` | Creates `progress_photos` metadata with owner, unique object path, date, MIME, byte size, optional paired dimensions, note and timestamps; owner/date index, path/value checks and update trigger. Inserts/updates bucket `progress-photos`. | RLS owner policy and four owner-folder Storage object policies. Bucket upsert uses `ON CONFLICT(id) DO UPDATE`, which will overwrite the existing bucket's name/public flag/size/MIME settings if the ID already exists. It does not delete existing objects, but changing privacy/limits can affect them. Review the bucket before applying; do not run until the target is positively identified and the user has authorized the migration. Depends on Auth and Supabase Storage schema. |
| 014 `202612100014_account_deletion_operations.sql` | Creates service-only `account_deletion_operations` status table, status/cleanup/error constraints and partial owner index; creates `fittrack_account_deletion_in_progress()` security-definer helper. Adds restrictive freeze policies to account-data tables and photo Storage. | Revokes table rights from public/anon/authenticated and grants service-role access. Helper has fixed search path and execute only for authenticated. Depends on the full prior account schema, Auth, and Storage. The migration itself does not delete account data, but when a pending operation exists the restrictive policies intentionally freeze that owner's access. Deploy only in coordination with the trusted deletion function and required service secrets; the function was not deployed or runtime-verified here. |
| 015 `202612110015_account_table_public_grant_hardening.sql` | No tables or columns; revokes all table privileges from `PUBLIC` and `anon` across the 20 user-data relations while preserving role-specific grants. | Least-privilege hardening; depends on all account-data tables existing (001–014). Does not grant broad replacement access. |

### Destructive and replacement operations

- No migration source contains `DROP TABLE`, `TRUNCATE`, or an unscoped migration-time `DELETE` of application records.
- Migration 003 drops/replaces one index; migration 004 and 013 drop/recreate named triggers/policies as part of definitions. These can replace same-named custom objects, so inspect any preexisting installation before execution.
- Migration 013's bucket upsert modifies a preexisting bucket with the same ID; that is the most material deployment-time overwrite risk in this chain.
- Migration 004 exposes explicitly owner-scoped runtime RPCs that delete/recreate template entries, remove session exercises, and delete sets. These are user-requested application actions, not executed by applying the migration.
- Migration 014 installs account-deletion freeze policies. The destructive account-data deletion is performed by the separate trusted Edge Function, not by the migration itself.
- `CREATE TABLE IF NOT EXISTS` / `ADD COLUMN IF NOT EXISTS` are not schema reconciliation mechanisms: if an object already exists with a different definition, they do not make it compatible. Migration history and actual schema must be checked before any apply.

## Resulting database objects

### Tables

The 20 user/account tables are: `profiles`, `fitness_profiles`, `fitness_targets`, `custom_exercises`, `workout_templates`, `workout_template_exercises`, `workout_sessions`, `workout_session_exercises`, `workout_sets`, `cardio_activities`, `daily_step_records`, `daily_step_goals`, `food_items`, `meal_entries`, `nutrition_daily_goals`, `hydration_entries`, `hydration_daily_goals`, `weight_records`, `weight_goals`, and `progress_photos`. Migration 014 adds `account_deletion_operations`, a service-role-only control table without an Auth FK so deletion can be tracked through account removal.

All owner references point to `auth.users(id)` with cascade where account-owned records must be removed. Workout children additionally use composite owner foreign keys to prevent cross-owner references. Meal entries deliberately retain food snapshots without a food FK. Deletion operation records use nullable owner identity and no Auth FK for lifecycle reasons.

### Functions and triggers

Shared trigger helpers include `fittrack_set_updated_at`, `fittrack_is_trimmed_nonempty_text_array`, workout session protection/set compaction, and the account-deletion-in-progress helper. Public application RPCs in migration 004 cover atomic template create/update/exercise replacement; workout start/active metadata update/exercise add/reorder/remove/finish; previous performance; analytics; and set save/delete. Migration 006 adds cardio analytics. Migration 014 adds deletion-state lookup. RPC signatures and grants are pinned by `test/contracts/supabase_schema_contract_test.dart`.

Authenticated execution is explicitly granted to application RPCs after revoking public/anon execution. The deletion operation table itself is service-role only. Trigger functions execute through table operations and are not an alternative client API.

## RLS and permission plan

- RLS is enabled on all 20 account tables. Owner policies bind user records to `auth.uid()`; workout session child mutations are additionally conditional on an unfinished/active parent session.
- `food_items` has separate policies: authenticated users can read built-in rows and their own custom rows; inserts, updates and deletes are limited to their own custom rows.
- Progress-photo metadata policies bind `owner_user_id` to `auth.uid()`.
- Migration 013 creates four policies on `storage.objects`: `progress_photos_storage_select_owner`, `progress_photos_storage_insert_owner`, `progress_photos_storage_update_owner`, and `progress_photos_storage_delete_owner`. They require bucket `progress-photos`, an owner UUID as the first path component, and a UUID filename with allowed extension.
- Migration 014 adds restrictive deletion-freeze policies across the 20 account tables plus `progress_photos_storage_deletion_freeze`; operations are denied while the owner's deletion operation is in progress.
- Migrations progressively revoke public/anon access; migration 015 explicitly removes all `PUBLIC` and `anon` table grants. Authenticated grants remain limited by RLS; some goal tables intentionally omit delete grants. `account_deletion_operations` is granted to `service_role`, not ordinary authenticated users.

The exact policy names/operations and grants are asserted by the source-contract test. Effective policies and grants on the remote project remain unknown until read-only remote introspection is possible.

## Storage contract review

Migration 013 configures bucket ID/name `progress-photos` as:

- Private (`public = false`).
- Maximum object size: `10,485,760` bytes (10 MiB).
- Accepted MIME types: `image/jpeg`, `image/png`, `image/webp`.
- Object path: `<authenticated-owner-uuid>/<photo-uuid>.<jpg|png|webp>`; policies restrict access to the caller's owner folder and one-level UUID filename.

The Flutter implementation uses this bucket constant, uploads binary content to the owner/photo path, obtains signed URLs for private downloads, and removes objects through Storage. The photo lifecycle writes metadata separately and includes compensation/recovery behavior; the Storage policies enforce the owner path. No bucket, object, policy, or signed URL was changed or created by this audit. As noted above, migration 013's upsert can alter existing bucket configuration and must be preceded by a remote bucket inventory.

## Flutter/schema compatibility

The existing source-derived contract test was executed:

```text
flutter test --concurrency=1 test/contracts/supabase_schema_contract_test.dart
Exit code: 0
Result: 6 passed, 0 failed
```

It verifies migration inventory/order, schema column PostgreSQL types/nullability, constraints and ownership/deletion dependencies, RLS/grants/indexes/private Storage, deletion-freeze/grants, and RPC names/signatures/security/grants. A targeted gateway scan also confirms the application uses the expected tables for Profile, workouts, cardio, steps, food, meals, hydration, weight, and progress photos; Storage uses the configured bucket.

**No source-to-migration mismatch was identified in the checked-in contract.** This does not confirm deployed-schema compatibility. Remote migration history is unknown, and the contract test compares repository sources, not remote Postgres. The project must not be treated as empty solely from a Table Editor view; migration tracking and actual schema need an authenticated read-only check.

## CLI, target and history status

- `Get-Command supabase`: no executable found.
- `supabase --version`: exit code 1, command not recognized.
- `supabase/config.toml`: has local alias `project_id = "fittrack"`, which is not a confirmed Supabase project reference.
- No linked project metadata exists in this checkout.
- CLI authentication: **not checkable** without the CLI.
- Remote target identity: **not verified**.
- Remote migration history / `supabase_migrations.schema_migrations`: **not verified**.
- Remote schema, grants, RLS state, and Storage bucket state: **not verified**.

Earlier read-only connectivity checks established only Auth endpoint reachability. They did not establish a database or Storage state. No database REST/RPC request, SQL, bucket write, or other remote write was made as part of this task.

## Proposed deployment sequence (not executed)

1. Install/use an approved Supabase CLI version compatible with this repository and authenticate through the official supported flow; do not put tokens in shell history or reports.
2. Obtain the intended staging project's exact reference through the project owner/dashboard, then link this checkout explicitly. Verify the linked reference against the intended project before any database command.
3. Use read-only status/history and schema/bucket inspection to verify the remote migration history, existing objects, grants/RLS and `progress-photos` bucket. Do not infer emptiness from the dashboard UI alone.
4. If history is empty and the actual schema is compatible, stage and review the full ordered chain `202612080001` through `202612110015`. If history differs, stop; reconcile only with explicit review/authorization. Never reset, use `db push --include-all`, or repair history destructively.
5. Resolve any preexisting bucket conflict before 013. Obtain explicit approval before changing an existing bucket configuration or applying any migration.
6. Coordinate 014 with the account-deletion Edge Function deployment/configuration. Do not enable deletion-freeze behavior without ensuring its trusted runtime can create/complete operations correctly.
7. Only after a separate explicit deployment approval, apply migrations in order using the reviewed target and normal non-reset migration workflow, then verify migration history, schema, RLS/grants, RPCs, and private bucket configuration read-only.

These are proposed steps only. No deploy command has been run.

## Files and changes

- Added this report: `docs/reports/SUPABASE_DATABASE_STORAGE_DEPLOYMENT_PREPARATION.md`.
- Added a dated entry to `DEVELOPMENT_LOG.md`.
- No application source, SQL migration, credential, local configuration, or remote project object was modified.
- No commit was created.

## Decision

**BLOCKED.** The source chain and Flutter contract are reviewable and no source mismatch was found, but it is not safe to proceed until the CLI is available, the exact remote target is verified, and remote migration history plus existing schema/Storage state are inspected. No migration or Storage change was deployed. Await explicit approval only after those preflight checks and any required corrections are presented.
