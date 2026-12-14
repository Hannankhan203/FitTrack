# Supabase Staging SQL Migration Safety Audit — Prompt 03/07

**Audit date:** 2026-12-14  
**Target context:** staging `FitTrack-Staging` (`vqoefwrwvifocvmeahku`), Singapore, Free. Production `ugbvuvjrzxqyjvyrhcxr` was excluded and not accessed.  
**Updated status: migration application reported successful on Staging; structural verification pending**

## Executive summary

The original audit was a static source review of the 15 ordered SQL migration files and corresponding Flutter/Dart contracts; no SQL or Supabase connection was used during that audit. In a later update, the user supplied CLI evidence that all 15 migrations were applied successfully to Staging and that the migration list exactly matches local versions. This execution evidence was not independently rerun during the current documentation-only update.

The original critical blocker in migration `202612080007_daily_steps.sql` has been corrected in local source: the moving UTC date boundary is checked by a narrow `BEFORE INSERT OR UPDATE OF record_date` trigger rather than a `CHECK`. This preserves the prior server-side “no later than UTC tomorrow” tolerance without changing table ownership, RLS, defaults, or indexes. The original high compatibility finding in migration 005 is also corrected: `duration_seconds` retains its `bigint` type and is bounded at `9007199254740991`, matching Dart Web's exact integer maximum. The original static review and focused source-contract test remain local evidence. Subsequently, the user supplied CLI evidence that all 15 migrations applied successfully and the local/remote history matches; this audit did not independently inspect the resulting live constraints or trigger behavior.

The migration 005 duration bound preserves the `bigint` type/API while limiting persisted values to the app's exact cross-platform integer range. This is not an arbitrary exercise-duration cap; it reflects JavaScript numeric precision and the existing Dart `maxSafeJavaScriptInteger` constant.

Other conditional risks include migration 003's unique index failing if same-owner names differ only by case; migration 013's bucket upsert forcibly resets an existing bucket's name, privacy, size limit, and MIME list; and migration 014's restrictive deletion-freeze policies depending on the deployed/configured `delete-account` Edge Function. The migration design is owner-scoped in reviewed policies and function paths; no definite cross-user bypass was identified in the static review. Actual execution, hosted policies, grants, and object state remain unverified by this task.

## Scope and methodology

- Read all 15 migration SQL source files in chronological order, including table/function/policy definitions and destructive statements.
- Compared representative table, column, RPC, and ownership contracts with existing Flutter repositories/domain models, `test/contracts/supabase_schema_contract_test.dart`, and `supabase/functions/delete-account/index.ts`.
- Used source searches and direct file inspection only. No SQL parser/server was run, no application tests/analyzer were run, and no CLI or network command was used.
- Existing reports/user-supplied staging outputs were treated as context only, not as independently verified live state.

## Severity summary

| Severity | Finding |
|---|---|
| **Critical** | Original migration 007 volatile `now()` CHECK — **resolved in local source**; user reports successful migration application, with structural verification pending. |
| **High** | Original migration 005 Dart Web duration range mismatch — **resolved in local source**; user reports successful migration application, with structural verification pending. |
| **Medium** | No confirmed cross-user authorization bypass identified in inspected source. This is not a substitute for live RLS testing. |
| **Medium** | Migration 003 can fail on pre-existing case-insensitive duplicate custom exercise names. |
| **Medium** | Migration 013 bucket upsert overwrites existing bucket configuration on ID conflict. |
| **Medium** | Migration 014 introduces account-wide write/read freeze behavior that must be coordinated with the Edge Function and tested before enabling account deletion. |
| **Low** | Migration 010 rejects zero-valued non-null nutrition macro targets, matching current nutrition model behavior but stricter than the earlier generic fitness-target model. Confirm this is intended for this feature's separate table. |
| **Informational** | Several migrations use `CREATE TABLE/INDEX IF NOT EXISTS` and drop/recreate named policies/triggers; reruns are not a substitute for schema-drift reconciliation. |
| **Informational** | No migration-time `DROP TABLE`, `TRUNCATE`, or broad data `DELETE` was found. Migration 003 drops one index; migration 004 contains owner-scoped runtime RPC deletes; migration 013 upserts bucket settings. |

## Migration-by-migration findings

### 001 — `202612080001_profile_foundation.sql`

Creates `public.profiles`, `fitness_profiles`, and `fitness_targets`, each keyed by `auth.users(id)` with `ON DELETE CASCADE`. It adds personal profile fields, nullable fitness details, canonical kg targets, and timestamps. `fittrack_set_updated_at()` and three update triggers maintain `updated_at`. RLS is enabled on all three tables; authenticated users receive CRUD grants with `auth.uid() = user_id` `FOR ALL` policies. Anon is revoked.

Constraints cover trimmed name length, optional positive height/weight, unit and enum values, positive calories, and nonnegative macros. Preferred units are required and have no SQL defaults, so callers must supply them. Static inspection found no destructive data operation. Depends on Supabase Auth and `auth.uid()`. `IF NOT EXISTS` does not reconcile an incompatible pre-existing table. No direct mismatch found in profile gateways.

### 002 — `202612080002_exercise_library.sql`

Creates immutable helper `fittrack_is_trimmed_nonempty_text_array(text[])` and `public.custom_exercises` with UUID/Auth owner, text arrays, category/difficulty/type/equipment constraints, timestamps, and owner/name index. It adds an update trigger, enables RLS, revokes anon, grants authenticated CRUD, and uses an owner-only `FOR ALL` policy. Depends on migration 001's timestamp function and Auth. Helper is immutable and data-free; it has no explicit execute revoke, so default function EXECUTE privileges apply. This is low risk but can be tightened if policy requires all helpers to be non-public. No migration-time data deletion.

### 003 — `202612080003_custom_exercise_unique_names.sql`

Drops `public.custom_exercises_owner_name_idx` if present and creates unique `(user_id, lower(name))` index `custom_exercises_owner_name_uidx`. It is repeatable when the replacement index already exists, but fails if a user's existing names collide case-insensitively. A preflight duplicate query is required on any non-empty target. User-supplied staging context says the relation was absent/empty; that was not independently checked in this task. Index drop is the only destructive operation here; no rows are removed.

### 004 — `202612080004_workout_foundation.sql`

Creates `workout_templates`, `workout_template_exercises`, `workout_sessions`, `workout_session_exercises`, and `workout_sets`. Composite owner keys/FKs prevent cross-owner parent references; child rows cascade with their parent, while session-to-template uses `ON DELETE RESTRICT`. Constraints cover exercise source identity, ordering, set/repetition/weight values, lifecycle timestamps/status, and uniqueness. Indexes support owner history, ordering, performance, no duplicate exercise references, and one unfinished session per owner. Timestamp/lifecycle/set-compaction triggers are installed.

RLS is enabled throughout. Templates and template entries are owner CRUD. Sessions are owner readable/insertable/updatable; no direct delete policy. Session exercise and set mutation policies require the owned session to remain unfinished. RPCs include atomic template create/update/replace, session lifecycle, previous performance/analytics, set save/delete. User-facing RPCs revoke PUBLIC/anon and grant execute to authenticated; analytics functions use invoker semantics; privileged mutation functions validate `auth.uid()` and scope by owner. Template replacement and update execute as one statement transaction, so failed child replacement rolls back metadata and entry changes. Runtime RPC deletes are scoped to the authenticated owner/parent and are not migration-time deletes. The migration is lengthy and depends on migration 001/Auth; PostgreSQL execution is still needed after fixing the chain blocker.

### 005 — `202612080005_cardio_activities.sql`

Creates `cardio_activities` with Auth owner FK, supported activity enum, optional title/distance/calories/notes, `duration_seconds bigint` constrained to 1 through `9007199254740991`, timestamps, and owner/date index. The upper bound matches Dart Web's exact integer maximum. RLS owner CRUD, authenticated grants, anon revocation, and timestamp trigger are present. Migration 006 depends on this table.

**Original High compatibility finding — corrected in source:** `duration_seconds bigint` now has named constraint `cardio_activities_duration_seconds_safe_range`, requiring `BETWEEN 1 AND 9007199254740991`. Dart constructors already validate the same bound. The `bigint` API is preserved; this maximum reflects JavaScript exact-integer precision, not an arbitrary duration cap. The user reports the migration applied successfully; the live constraint definition has not been independently inspected.

### 006 — `202612080006_cardio_progress_analytics.sql`

Creates stable `fittrack_cardio_analytics(timestamptz,timestamptz)` as `SECURITY INVOKER`, with a fixed `public, pg_temp` search path, owner and time filters, aggregate JSON output, and authenticated-only execute after PUBLIC/anon revocation. Depends on 005. No mutation or cross-owner read path identified. `duration_seconds` sums to numeric in SQL, avoiding a signed bigint sum overflow, but result JSON compatibility still warrants exercising with representative boundary values.

### 007 — `202612080007_daily_steps.sql`

Creates `daily_step_records` (unique owner/date, nonnegative integer count, source enum) and `daily_step_goals` (one Auth-linked target per user, 1–100000). Owner/date index, timestamp triggers, RLS, anon revocation, authenticated grants, and owner policies are added. It depends on migration 001's update trigger function.

**Original Critical SQL correctness finding — corrected in source:** `record_date` is now a plain non-null `date`. `fittrack_validate_daily_step_record_date()` and a `BEFORE INSERT OR UPDATE OF record_date` trigger evaluate the former `(statement_timestamp() at time zone 'utc')::date + 1` boundary at write time and raise SQLSTATE `check_violation` for later dates. The app continues to reject future local calendar dates. This avoids a volatile CHECK while preserving the migration's former UTC-tomorrow tolerance. The function has a fixed `pg_catalog, public` search path and execute is revoked from `PUBLIC`, `anon`, and `authenticated`; the trigger invokes it as a trigger function. The user reports the migration applied successfully; the live trigger definition and boundary behavior have not been independently inspected.

### 008 — `202612090008_food_catalog.sql`

Creates `food_items`, with text food IDs, optional Auth owner, built-in/custom identity checks, nutrition numeric fields, aliases, JSON servings, provenance, and data-quality constraints. Adds owner/category, alias GIN, and simple-language full-text indexes, timestamp trigger, RLS, anon revoke, authenticated CRUD grants. SELECT exposes built-ins and own custom foods; write policies allow only own non-built-in records. Built-in catalog data is not seeded by this migration, consistent with the bundled local catalog. Depends on Auth/update trigger. No FK to bundled food IDs is intentional.

### 009 — `202612090009_meal_logging.sql`

Creates `meal_entries` with owner/Auth FK, food ID and name snapshot, meal type/date, gram quantity and nutrition snapshots, timestamp fields, numeric bounds, and owner/date/history indexes. No FK to `food_items` preserves snapshot history if a custom food is deleted. RLS owner CRUD with authenticated grant/anon revoke and timestamp trigger. Depends on Auth and migration 001 trigger. No migration-time data deletion.

### 010 — `202612090010_nutrition_daily_goals.sql`

Creates one `nutrition_daily_goals` row per Auth user with nullable decimal calorie/macros, one-or-more-present constraint, upper bounds, and positive non-null value checks; trigger, RLS, anon revoke, authenticated SELECT/INSERT/UPDATE (no DELETE grant) plus owner `FOR ALL` policy. Current nutrition model also rejects nonpositive non-null targets, so this aligns with that feature. It is intentionally stricter than the Phase 2 `fitness_targets` table, which permits zero grams. Callers must treat the tables as distinct contracts. No direct mismatch found in the nutrition goals gateway.

### 011 — `202612090011_hydration_tracking.sql`

Creates `hydration_entries` (1–5000 ml) and one `hydration_daily_goals` row per user (1–15000 ml), indexed by owner/date, with timestamp triggers, RLS, authenticated grants, anon revocations, and owner policies. Depends on Auth and migration 001 trigger. Aggregate total safety is enforced in Dart via `maxHydrationTotalMl`; SQL bounds each entry, not the mathematical sum of all entries. This is acceptable for stored individual rows but server-side aggregate output still needs to stay within the Web-safe model bound or reject/report overflow. No migration-time deletion.

### 012 — `202612090012_weight_management.sql`

Creates owner-scoped `weight_records` (one per owner/date, canonical positive kg <=1000) and unique-owner `weight_goals`, with owner-history index, timestamp triggers, RLS and owner CRUD policies/grants (goal has no delete grant), anon revocations. Depends on Auth and migration 001 trigger. The date is not bounded against future dates in SQL; verify application validation remains authoritative and consider whether DB-level consistency is required. No cross-owner issue identified.

### 013 — `202612090013_progress_photos.sql`

Creates `progress_photos` with Auth owner FK, unique object path, capture date, JPEG/PNG/WebP MIME check, file size 1–10 MiB, paired bounded dimensions, note, timestamps, and owner/date index. RLS owner CRUD and update trigger. Upserts `storage.buckets` ID/name `progress-photos`, `public=false`, 10 MiB maximum, MIME allowlist JPEG/PNG/WebP. Four authenticated `storage.objects` policies constrain bucket, first folder to `auth.uid()`, exactly one folder segment, and object filename to a v4 UUID plus allowed extension; select/insert/update/delete are covered. Client uses private object access and signed URLs; signed URL creation is an authenticated Storage read, not a public bucket.

**Medium operational risk:** `ON CONFLICT(id) DO UPDATE` overwrites existing bucket `name`, public/private flag, size, and MIME configuration. It does not delete objects, but it can alter a pre-existing bucket's access/configuration. Require an explicit preflight and approval for an existing conflicting bucket. User-supplied staging inventory said zero buckets/objects, not independently verified here. Metadata/object lifecycle compensation is app-side; SQL does not guarantee atomicity across Storage and table operations.

### 014 — `202612100014_account_deletion_operations.sql`

Creates `account_deletion_operations` without an Auth FK so terminal operation status survives user deletion; status/boolean/error-code checks and owner index. RLS enabled, all table privileges revoked from PUBLIC/anon/authenticated, all granted to `service_role`. `fittrack_account_deletion_in_progress()` is stable `SECURITY DEFINER` with fixed `pg_catalog, public` search path; PUBLIC/anon execution revoked and authenticated execution granted. It is referenced by restrictive freeze policies on 20 app-data tables and a restrictive Storage objects policy for the `progress-photos` bucket. It depends on all earlier relation names, `storage.objects`, Auth, and `service_role`.

The function's owner/privileges must permit reading the operation table; Supabase migration role ownership should be verified at deployment. Edge Function `delete-account` must use matching phases/columns, service role only server-side, cleanup ordering (sessions before templates due RESTRICT), storage cleanup before Auth deletion, retry behavior, and operation status recovery. The source function exists locally, but deployment/configuration status and secret presence were not queried. Keep account deletion unavailable until function deployment, required server-side configuration, and end-to-end recovery/security review are separately authorized and verified. Migration 014 itself does not delete rows.

### 015 — `202612110015_account_table_public_grant_hardening.sql`

Revokes all table privileges on the 20 account-data relations from `PUBLIC` and `anon`; does not revoke authenticated or service-role privileges and leaves `account_deletion_operations` service-only as handled in 014. Repeated revokes are idempotent. It does not alter schema grants or function EXECUTE privileges. App access still depends on authenticated table grants from earlier migrations plus RLS. Verify this against the remote ACL after any approved deployment; the supplied prior ACL snapshot is not a substitute for post-deployment verification.

## Cross-cutting security and integrity

- RLS is enabled for all user-data tables in migrations 001–014. Owner policies compare `auth.uid()` with `user_id`/`owner_user_id`; built-in food rows are intentionally readable to authenticated users. Workout child mutations additionally require an owned unfinished parent session. Migration 014 adds restrictive deletion freezes.
- Table grants are generally authenticated CRUD (some narrower grants) and PUBLIC/anon revoked; migration 015 repeats revocation across 20 relations. RLS still supplies row-level isolation. `service_role` receives operation-table access for deletion only; service-role access must remain server-side.
- SQL FKs to `auth.users(id)` use cascade, except workout template/session relationship intentionally uses RESTRICT. This is why account-deletion cleanup deletes sessions before templates.
- Numeric checks generally reject NaN/infinity where PostgreSQL floating/numeric types can represent them. Migration 001's basic positive numeric checks and some target weight checks omit upper bounds/explicit non-finite guards, though the column precisions and application models provide additional constraints. Confirm intended domain bounds before accepting direct API writes.
- Most schema DDL uses `IF NOT EXISTS`; named triggers/policies are dropped then recreated. This makes clean/repeated application more tolerant but does not repair pre-existing incompatible definitions. PostgreSQL applies a migration file transactionally when run as one transaction; an error rolls back that file, but prior migration files remain committed. Do not assume the entire chain is one rollback unit.
- No `DROP TABLE`, `TRUNCATE`, or migration-time `DELETE` appears in the reviewed chain. `DROP INDEX` in 003 and DROP/CREATE trigger/policy replacements are intentional object replacement. Migration 013 upserts bucket settings. Workout RPCs perform scoped runtime deletes/replacements; they are application operations, not migration-time deletes.

## Application compatibility observations

Reviewed gateways and contracts use the expected relation names and owner columns for profiles, exercises, workout templates/sessions, cardio, steps, food/meal logging, nutrition goals, hydration, weight, progress photos, and account data. RPC names and typed call paths in the workout feature correspond to migration 004; cardio analytics corresponds to 006. No missing `auth.users` ownership boundary was identified. Existing schema contract tests cover a substantial portion of table/column/RLS expectations, but were not run during this static-only task.

Required compatibility actions before deploy:

1. Corrections to the original migration 007 volatile CHECK and migration 005 duration range have been made in local source; their PostgreSQL runtime behavior still requires isolated verification.
2. Confirm expected macro-zero semantics for the separate nutrition goals table and future-date policy for weight records.
3. Reconfirm duplicate custom exercise names and bucket state immediately before migration application; do not rely only on historical reports.
4. Verify all RPC grants/signatures, policies, and schema state from the actual target after a separately approved deployment.

## Operational risks and rollback

- The prior migration 007 immutable-CHECK issue is corrected in local source. The user reports successful application; the live trigger definition and boundary behavior have not been independently queried or exercised.
- Migration 003 can fail if duplicates exist. Migration 013 can rewrite an existing bucket's settings. These need preflight and approval.
- DDL changes are not automatically reversible as a chain; earlier successful migration files may remain applied if a later file fails. Avoid reset/repair and plan forward corrective migrations according to approved deployment procedure.
- Migration 014 is a behaviorally significant freeze layer. If an operation row is left nonterminal, affected owner data and photo storage become inaccessible to normal authenticated requests until recovery. Edge Function availability and retry procedure are required before exposing account deletion.
- Supplied dry-run listed the 15 pending migrations, but dry-run did not execute SQL. Empty target state and zero buckets are user-reported historical results, not independently checked for this report.

## Required fixes / deployment gates

1. **Required to declare Staging fully validated:** perform read-only post-application checks on isolated Supabase Staging (`vqoefwrwvifocvmeahku`) for migration 005's live duration constraint and migration 007's trigger definition, timing, and date behavior. User-supplied CLI evidence reports successful application; no independent post-apply check was run here.
2. **Before applying 003:** run a read-only duplicate-name preflight on the confirmed staging project.
3. **Before applying 013:** verify bucket config/object state and explicitly approve any upsert change; the migration enforces private/10 MiB/JPEG-PNG-WebP values on conflict.
4. **Before enabling account deletion:** separately review/deploy the Edge Function and its server-only configuration, verify operation-table grants and cleanup/retry order, and conduct approved non-production lifecycle tests. This audit did not enable it.
5. **After any separately authorized deployment:** verify migration ledger, schema, RLS/policies, grants, function ACLs, triggers/indexes, bucket configuration, and authenticated owner isolation from staging.

## Final decision

**Migration source readiness findings:** migrations 005 and 007 were corrected and the user reports the chain has since been applied successfully to Staging. The user also reports an exact local/remote migration history match after application. Those remote CLI results were not independently verified here. The focused local schema contract test (7/7), Flutter analysis, formatting, six static source assertions, and diff check were previously supplied as passing. This is user-reported SQL execution and version-history evidence, but it does not independently validate all resulting relations, grants, policies, RPCs, triggers, indexes, or Storage settings. Run the read-only post-application structural checklist before declaring the database fully validated. Keep account deletion disabled until its separate Edge Function is reviewed and deployed/configured through its own approval. Production `ugbvuvjrzxqyjvyrhcxr` remains untouched.

## Correction verification addendum

- Migration 007 trigger review: `statement_timestamp()` is converted to UTC before deriving the allowed date (`UTC statement date + 1 day`). The trigger is `BEFORE INSERT OR UPDATE OF record_date`, so both new records and explicit date changes are checked against the same inclusive tomorrow boundary; dates later than that raise SQLSTATE `check_violation`. It does not run on updates that do not target `record_date`. `daily_step_records_set_updated_at` is a separate update trigger; PostgreSQL orders same-kind triggers alphabetically, and the timestamp trigger does not alter `record_date`, so the checks do not conflict. The application rejects future local dates, a stricter client rule than the database's UTC+1 tolerance. A statement starting across UTC midnight uses its statement-start timestamp; the boundary is stable within that statement and there is no cross-row state to race.
- Migration 005 duration review: seconds are persisted as `bigint` with inclusive range 1 through `9007199254740991`. The lower bound rejects zero/negative durations. The upper bound equals `maxSafeJavaScriptInteger`; Dart constructors use the same bound and serialize `int` directly without converting the duration to `double`. This preserves normal records and the column/API type. No separate product-duration maximum is defined; the ceiling is a representation-safety bound, not a realistic activity-duration recommendation.
- Static source assertions: passed 6 checks over the two migration files; these inspect source text only.
- `dart format --output=none --set-exit-if-changed test/contracts/supabase_schema_contract_test.dart`: passed, exit code 0, after formatting the test file.
- Focused `flutter test --concurrency=1 test/contracts/supabase_schema_contract_test.dart`: blocked, exit code 1. Direct Flutter-tool invocation reported it could not open `C:\flutter\bin\cache\lockfile` due SDK path access restrictions.
- `flutter analyze`: blocked, exit code 1, with the same SDK lockfile access error.
- Diagnosis: the normal `dart.bat`/`flutter.bat` commands stalled without output. No Dart/Flutter process was present in process inspection; `.dart_tool/package_config.json` exists and parses (121 package entries), and Dart SDK 3.13.5 launches successfully. Running Dart directly bypassed the batch-wrapper stall; Flutter itself then exposed the SDK cache lockfile access issue. The SDK lockfile exists, but Codex's execution context cannot open it; no lock or cache file was deleted or changed. `C:\flutter\bin\cache` ACL showed inherited authenticated-user Modify permission, indicating an execution sandbox/path-access limitation rather than a project dependency-resolution or test-runner failure.
- `git diff --check`: passed with exit code 0; Git displayed line-ending conversion warnings only.
- `psql`, `pg_ctl`, and `docker` were unavailable as local commands. PostgreSQL syntax/runtime behavior remains unverified.

## Latest local Windows verification (user-supplied)

- Focused schema contract test: **7/7 passed**.
- `flutter analyze`: **passed**, no issues found.
- Dart formatting: **passed**.
- Six static SQL assertions: **passed**.
- `git diff --check`: **passed**.
- Local PostgreSQL runtime: unavailable; Docker Desktop: not installed.
- These results were supplied by the user and were not independently rerun in this documentation-only update. PostgreSQL runtime validation remains pending and is intended for isolated Supabase Staging project `vqoefwrwvifocvmeahku`; production project `ugbvuvjrzxqyjvyrhcxr` is excluded.

**Final status:** both source findings are corrected, and user-supplied CLI evidence reports successful application of all 15 migrations and exact local/remote version matching on Staging. Structural post-application verification remains pending; this audit does not independently validate all remote objects or mark the database fully validated.
