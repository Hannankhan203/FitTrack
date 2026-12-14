# Supabase Staging Runtime Validation Preflight — Prompt 04/07

**Date:** 2026-12-14  
**Target:** `FitTrack-Staging`, `vqoefwrwvifocvmeahku` (Singapore)  
**Excluded:** Production `ugbvuvjrzxqyjvyrhcxr`  
**Updated status:** User reports that all 15 migrations were applied successfully to Staging and the remote migration history now matches all local versions. This status is based on supplied CLI output, not an independent remote check. Structural post-application verification remains required.

## Executive summary

The 15 current migration files are present in chronological order. Prompt 03's two source findings are corrected: migration 005 bounds seconds to the Dart Web-safe integer range, and migration 007 moves its date boundary from a volatile CHECK to an execution-time trigger. User-supplied verification reports the focused schema contract test passed 7/7, Flutter analysis and formatting passed, and six static SQL assertions passed. SQL execution against PostgreSQL remains unverified.

Supabase CLI v3.6.0 help was inspected locally. Neither `supabase db push` nor `supabase migration up` has a version/range selector. The user reports that a fresh dry-run listed all 15 versions, the explicit staging-only `db push --skip-vault` completed, and a subsequent migration-list check showed all local versions matching remote. This is user-reported application evidence, not independently repeated PostgreSQL runtime validation. The history check confirms migration ledger status only; it does not replace structural verification of objects, policies, grants, or bucket configuration. No CLI or remote command was run by Codex in this documentation update.

## Scope, evidence, and boundaries

- Inspected all 15 migration source files, the three latest Prompt 03 audit/validation/documentation reports, `supabase/config.toml`, relevant local account-deletion Edge Function source, and local Supabase CLI v3.6.0 help.
- The provided staging migration history, prior dry-run, IPv4 pooler connectivity, and Windows verification are user-supplied historical evidence, not independently rechecked here.
- No Supabase project was contacted; no CLI command used `--remote`; no SQL, migration, Edge Function, or Storage operation was run.
- No secret or credential value was inspected. The local `project_id = "fittrack"` in `supabase/config.toml` is a local CLI label, not proof of a remote reference; proposed future commands must pass the exact Staging ref explicitly.
- The migration chain contains no `CREATE EXTENSION`. It depends on the Supabase-managed `auth` and `storage` schemas, `auth.users`, `auth.uid()`, the `authenticated`, `anon`, and `service_role` roles, and Storage catalog/functions (`storage.buckets`, `storage.objects`, `storage.foldername`).

## Migration inventory and preflight findings

| Version / file | Objects and behavior | Dependencies, ordering, risk |
|---|---|---|
| 001 `202612080001_profile_foundation.sql` | `profiles`, `fitness_profiles`, `fitness_targets`; updated-at function/triggers; owner RLS and authenticated CRUD grants. | Requires Supabase Auth and roles. Establishes `fittrack_set_updated_at()` used by later migrations. Auth user deletion cascades profile data. |
| 002 `202612080002_exercise_library.sql` | Trimmed-array helper; `custom_exercises`, owner/name index, update trigger, owner RLS and CRUD grants. | Requires 001's update trigger function and Auth. No seed data. |
| 003 `202612080003_custom_exercise_unique_names.sql` | Drops the old owner/name index and adds unique `(user_id, lower(name))` index. | Requires 002. Can fail if existing per-owner names collide case-insensitively. It drops an index, not rows. Recheck duplicates immediately before application. |
| 004 `202612080004_workout_foundation.sql` | Five workout tables, composite owner FKs, indexes, lifecycle/compaction triggers, template/session/set RPCs, owner RLS and grants. | Depends on 001/Auth and its own ordered table definitions. Session-to-template FK uses `ON DELETE RESTRICT`; workout runtime RPCs perform owner-scoped child replacement/deletion. Function/policy creation is substantial and needs actual PostgreSQL validation. |
| 005 `202612080005_cardio_activities.sql` | `cardio_activities`, supported activity checks, owner/date index, update trigger, owner RLS/grants. `duration_seconds bigint` constrained to `1..9007199254740991`. | Depends on 001/Auth. Seconds and the bound match the Dart Web exact-integer maximum; zero/negative and unsafe values fail at DB level. Keeps the existing bigint field/API and no floating conversion. |
| 006 `202612080006_cardio_progress_analytics.sql` | Stable invoker analytics RPC with owner/time filtering and JSON aggregates; PUBLIC/anon execute revoked, authenticated execute granted. | Depends on 005. SQL sums duration as numeric; aggregate JSON should be checked against application parsing after migration. |
| 007 `202612080007_daily_steps.sql` | `daily_step_records`, `daily_step_goals`, owner/date index, timestamp triggers, date-validation trigger, RLS/grants. | Depends on 001/Auth. `fittrack_validate_daily_step_record_date()` uses fixed search path and `statement_timestamp()` converted to UTC; BEFORE INSERT/UPDATE OF `record_date` rejects dates later than UTC statement date + 1 day. The app rejects future local dates more strictly. No volatile CHECK remains. PostgreSQL runtime validation is still required. |
| 008 `202612090008_food_catalog.sql` | `food_items`, nutrition/provenance constraints, owner/category and GIN/full-text indexes, timestamp trigger; built-in/owner-read and custom-owner write RLS. | Depends on Auth and 001 update trigger. No built-in catalog seed; app catalog is bundled. |
| 009 `202612090009_meal_logging.sql` | `meal_entries` snapshot table, quantity/nutrition/date checks, history indexes, update trigger, owner RLS/grants. | Depends on Auth and 001 trigger. No food FK intentionally preserves meal snapshots after custom-food deletion. |
| 010 `202612090010_nutrition_daily_goals.sql` | Per-user nutrition goals, at-least-one and positive/range checks, update trigger, owner RLS; authenticated SELECT/INSERT/UPDATE. | Depends on Auth and 001 trigger. No delete grant. Non-null targets are positive; confirm this distinct nutrition-goals contract remains intended. |
| 011 `202612090011_hydration_tracking.sql` | `hydration_entries`, `hydration_daily_goals`, owner/date index, update triggers, owner RLS/grants. | Depends on Auth and 001 trigger. Per-entry 1–5000 ml, goal 1–15000 ml; aggregate overflow safety remains application-side. |
| 012 `202612090012_weight_management.sql` | `weight_records`, `weight_goals`, one-per-day/one-per-owner uniqueness, history index, update triggers, owner RLS/grants. | Depends on Auth and 001 trigger. SQL does not prohibit future measurement dates; app validation is stricter. |
| 013 `202612090013_progress_photos.sql` | `progress_photos` metadata table, owner RLS, index/update trigger; private `progress-photos` bucket upsert, 10 MiB/JPEG-PNG-WebP; four owner-folder Storage policies. | Depends on Auth, 001 trigger, and Supabase Storage schema/functions. `ON CONFLICT(id) DO UPDATE` overwrites bucket name/public/size/MIME settings, not objects. Re-read bucket/object state before application; historical zero-bucket report is not current verification. |
| 014 `202612100014_account_deletion_operations.sql` | Service-role-only `account_deletion_operations`, partial owner index, fixed-search-path SECURITY DEFINER freeze-check function, restrictive freeze policies on 20 data tables and photo Storage. | Depends on all earlier tables plus Storage/Auth/roles. It creates no operation rows and performs no account deletion itself. It freezes an owner when a non-completed operation exists. Requires a separately deployed/configured and reviewed `delete-account` Edge Function; keep deletion disabled until coordinated. |
| 015 `202612110015_account_table_public_grant_hardening.sql` | Revokes all table privileges from PUBLIC and anon on the 20 account-data tables. | Depends on those tables from 001–013. Leaves authenticated/service-role table grants and function execute privileges unchanged. Verify those remain sufficient after application. |

### Cross-migration security and destructive behavior

- User tables enable RLS and use owner conditions; built-in foods are intentionally readable to authenticated users. Workout child writes are restricted to owned unfinished sessions. Migration 014 adds restrictive deletion freezes.
- RPCs in 004 revoke PUBLIC/anon execution and grant the intended authenticated role; migration 006 is invoker security. Migration 014's freeze function is SECURITY DEFINER with fixed `search_path`, and execute is revoked from PUBLIC/anon then granted to authenticated.
- Auth FKs generally cascade. Workout session-to-template uses RESTRICT, requiring the deletion function to remove sessions before templates.
- No `DROP TABLE` or `TRUNCATE` was found. Migration 003 drops one index. Migration 004 has owner-scoped runtime deletes/replacements in RPC bodies, not migration-time data deletion. Migration 013 upserts bucket configuration. Migrations recreate named triggers/policies and are not safe drift-repair tools merely because some statements use `IF NOT EXISTS`.
- SQL DDL files are ordered and have dependencies above. A later file failure can leave earlier versions applied; do not assume the entire chain is rolled back as one unit.
- No extension is explicitly created. Clean execution requires the platform-provided Supabase schemas, roles, functions and Storage objects to be available.

## Corrected migrations: PostgreSQL semantics

### 005 cardio range

The declared integer constant is within signed `bigint` and exactly equals `2^53-1`. The check is inclusive at both ends: `1` is valid, `0`, negatives, and values greater than `9007199254740991` are rejected. Dart domain constructors already enforce this value and serialize `int` directly. The database provides defense in depth for direct API writes.

### 007 date trigger

`statement_timestamp()` is valid inside a PL/pgSQL trigger and is evaluated at statement start, rather than being embedded in a CHECK. `AT TIME ZONE 'utc'` yields a timestamp whose date is the UTC calendar date; adding one permits tomorrow inclusively. The `BEFORE INSERT OR UPDATE OF record_date` event catches inserts and updates that target the field; non-date updates do not need revalidation. The update-timestamp trigger does not change `record_date`. Trigger names order alphabetically if both fire on update; this does not affect the date comparison. A long statement spanning UTC midnight retains its statement-start boundary, a small timing edge; application validation remains stricter. These are source-level conclusions only; PostgreSQL execution is pending.

## CLI execution capability and consequences

Local CLI commands inspected (no `--remote`, no connection):

- `tools/supabase/supabase.exe --version` → `3.6.0`.
- `tools/supabase/supabase.exe db push --help`.
- `tools/supabase/supabase.exe migration up --help`.
- `tools/supabase/supabase.exe migration list --help`.

The help exposes no version-bounded or range selector for either apply command. `--include-all` means include local migration files missing from remote history; it is not a range. With all 15 local versions reported pending, `db push` or `migration up` applies all 15 pending migrations in chronological order in one invocation. Intermediate checkpoints cannot be selected with these commands. If an apply fails, stop and inspect migration history/schema before any retry or repair.

`db push` help says Vault secrets from config are updated unless `--skip-vault` is set. A future write command, only after separate explicit approval, should target the exact Staging ref, use `--skip-vault`, and never rely on the linked project. Proposed command for review only (not run here):

```powershell
.\tools\supabase\supabase.exe db push --skip-vault --remote=vqoefwrwvifocvmeahku
```

This would be a write applying the 15 pending versions; it was not run and is not authorized by this preflight. Do not add `--yes`. `migration list --remote=...` is read-only but makes a remote request and was not run in this prompt.

## Preconditions before any Staging write

1. Obtain separate explicit authorization that specifically accepts applying **all 15** pending migrations to Staging in one ordered CLI invocation.
2. Immediately beforehand, use read-only Staging inspection to confirm exact project identity, current pending history, no unexpected migration versions, schema state, duplicate custom exercise names before 003, and `progress-photos` bucket/object configuration before 013. Stop on any discrepancy; do not repair history.
3. Re-run the explicit Staging-only dry-run with `--dry-run --skip-vault --remote=vqoefwrwvifocvmeahku`; verify exactly the 15 expected versions and no production reference or hosted configuration prompt.
4. Ensure a recoverable backup/restore plan appropriate to the Free staging project and record the operator-visible output. Confirm no network ban removal, paid feature, Vault update, or unrelated change is requested.
5. Keep account deletion feature disabled; migration 014 does not deploy the Edge Function. Do not set Edge Function secrets or deploy it in this migration operation.

## Post-application verification checklist

After a separately authorized push, use read-only verification and stop on discrepancies:

1. **History:** list migration history against explicit Staging ref; confirm versions 001–015 are recorded once, in chronological order, and no unexpected versions appear.
2. **Relations/columns:** verify all 21 expected public relations, column types/nullability/defaults, UUID/auth FKs, composite owner FKs, uniqueness, check constraints, and deletion actions against the migration source and Flutter contract test.
3. **RLS:** confirm RLS enabled on all 21 application relations; enumerate policies and ensure owner isolation, built-in-food read exceptions, unfinished-workout mutation rules, and deletion-freeze restrictive policies match source.
4. **Grants:** inspect PUBLIC, anon, authenticated and service_role relation privileges and schema grants. Confirm 015 revoked PUBLIC/anon without removing required authenticated access; `account_deletion_operations` stays service-role only.
5. **Functions/RPCs:** verify signatures, return types, volatility/security mode, fixed search paths, and execute grants for helper, workout, cardio analytics, and account-freeze functions. Confirm no unintended PUBLIC/anon execution.
6. **Triggers:** verify every update timestamp trigger, workout lifecycle/set compaction trigger, and daily-step date trigger is installed with exact timing/events and expected function.
7. **Indexes/constraints:** verify 003 case-insensitive unique index; workout owner/order/active indexes; cardio safe duration constraint; step owner/date uniqueness/index; and all feature indexes/FKs/checks.
8. **Storage:** confirm only expected bucket state: `progress-photos`, private, size `10485760`, MIME allowlist JPEG/PNG/WebP; inspect four owner-folder object policies and the 014 restrictive freeze policy. Confirm no prior objects/config were unexpectedly changed.
9. **Feature smoke checks:** only after separately approved test plan, use staging test identities for ordinary data CRUD/owner isolation. Do not test account deletion in this phase.

## Rollback and recovery

There is no automatic down-migration chain documented here. PostgreSQL transactions can roll back a failing statement/file, but earlier successfully applied migration versions and their objects may persist. Storage bucket upsert configuration, grants, policies, and created relations require deliberate forward correction or a verified backup restore; do not assume `db reset`, migration repair, or manual drops are safe. If failure occurs: stop, preserve complete sanitized CLI error/output and remote version list, inspect current schema read-only, and prepare a separately reviewed forward-fix/restore plan. Never retry blindly or remove migration history to force replay.

## Updated execution status and next validation gates

User reports all 15 migrations applied successfully to FitTrack-Staging (`vqoefwrwvifocvmeahku`) using `supabase db push --skip-vault --remote=vqoefwrwvifocvmeahku`; subsequent `migration list` reportedly shows exact local/remote match and no pending versions. Pre-application inspection and fresh dry-run were also reported as passing. This is user-supplied evidence; Codex did not independently connect or verify it.

Before declaring the staging database fully validated, perform the read-only post-application checklist above: 21 relations and schema contracts; RLS/policies; role grants; RPC signatures/security/search paths; indexes/constraints/FKs; triggers; exact Storage bucket and policies. Keep migration 014's account-deletion feature disabled until Edge Function review/configuration and separate activation approval. Production remains out of scope.
