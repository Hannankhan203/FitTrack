# FitTrack Staging Post-Migration Structural Audit — Prompt 06/07

**Audit date:** 2026-12-14
**Target:** FitTrack-Staging, `vqoefwrwvifocvmeahku`
**Production exclusion:** `ugbvuvjrzxqyjvyrhcxr` was not accessed.
**Outcome:** **FAIL for least-privilege table grants; structural catalog checks otherwise largely match the migration contracts. A proposed forward-only correction is now prepared locally as migration `202612140016_authenticated_table_privilege_hardening.sql`, but it has not been applied or runtime-validated. Do not treat this database as corrected or fully approved.**

## Executive summary

The project-local Supabase CLI v3.6.0 authenticated as the already signed-in user when run with approved normal-user access. The explicit Staging migration history query showed each of the 15 local versions paired with the same remote version and no pending entries. Read-only catalog queries found the expected 21 application relations, RLS enabled on all 21, the principal column contracts and foreign keys, migration-specific indexes and constraints, the daily-step trigger, the expected private photo bucket, and the expected owner and deletion-freeze policy definitions.

One significant privilege issue was verified. The `authenticated` role has effective `TRUNCATE`, `TRIGGER`, and `REFERENCES` privileges on all 20 user-facing tables, in addition to CRUD. PostgreSQL also reports default table ACLs granting all table privileges to `anon`, `authenticated`, and `service_role` for table-creating roles `postgres` and `supabase_admin`. Migration 015 removes PUBLIC/anon access from the existing account tables but intentionally leaves authenticated grants intact; the explicit per-feature CRUD grants therefore do not reduce the broad defaults. RLS does not protect against `TRUNCATE`. No grant changes were made. Review a forward-only privilege-hardening plan before calling the Staging schema acceptable.

This audit is catalog-level. It did not simulate another user, exercise RLS as an application JWT, invoke RPCs/triggers, perform CRUD, or test application behavior. Account deletion remains unavailable: the Edge Function listing returned no deployed functions.

## Scope and evidence

Inspected locally:

- All 15 ordered migration files from `202612080001_profile_foundation.sql` through `202612110015_account_table_public_grant_hardening.sql`.
- `supabase/config.toml` (only its non-secret project label and function configuration were reviewed).
- `test/contracts/supabase_schema_contract_test.dart`.
- Flutter data gateways/repositories under `lib/features/`, including profile, workouts, cardio, steps, nutrition, hydration, weight, and progress photos.
- The Prompt 03 safety audit, Prompt 04 preflight, Prompt 05 application report and final execution report, and `DEVELOPMENT_LOG.md`.

Remote access was limited to the exact Staging ref above. All SQL sent to `db query` used `--read-only` and consisted of `SELECT` catalog/metadata queries. No application table contents were read (except the count of objects in the photo bucket). No production access, SQL mutation, migration, deployment, account operation, or secret inspection occurred.

The CLI prints `environment: production` for the project's main branch. The resolved project name and ref in every successful remote result were `FitTrack-Staging` / `vqoefwrwvifocvmeahku`; no command targeted the production project ref.

## Migration history

**PASS — ledger only.** `migration list --remote=vqoefwrwvifocvmeahku --workdir .` returned all 15 expected local versions with an identical remote version for each:

`202612080001`, `202612080002`, `202612080003`, `202612080004`, `202612080005`, `202612080006`, `202612080007`, `202612090008`, `202612090009`, `202612090010`, `202612090011`, `202612090012`, `202612090013`, `202612100014`, `202612110015`.

This confirms migration history, not object correctness by itself.

## Relation and application contract inventory

The live public relation inventory contains exactly these 21 expected tables:

`account_deletion_operations`, `cardio_activities`, `custom_exercises`, `daily_step_goals`, `daily_step_records`, `fitness_profiles`, `fitness_targets`, `food_items`, `hydration_daily_goals`, `hydration_entries`, `meal_entries`, `nutrition_daily_goals`, `profiles`, `progress_photos`, `weight_goals`, `weight_records`, `workout_session_exercises`, `workout_sessions`, `workout_sets`, `workout_template_exercises`, and `workout_templates`.

**PASS — observed relation and column contracts.** A catalog query returned each relation's ordered columns, formatted PostgreSQL types, nullability, defaults, identity, and generated status. The observed names/types match the source contract map in `test/contracts/supabase_schema_contract_test.dart`, including UUID Auth ownership, nullable personal/goal fields, numeric precision, arrays/JSON, and timestamp fields. No identity or generated columns were found in the expected application tables. No unexpected public base relation appeared in the inventory query. Flutter table names observed in the feature gateways (including `cardio_activities`, `daily_step_records`, `food_items`, `meal_entries`, hydration and weight tables, and the five workout relations) agree with the migration schema; RPC calls are listed below.

All 21 tables have RLS enabled; none has `FORCE ROW LEVEL SECURITY`. This matches the migration source, which enables RLS without forcing it for owners. The account-deletion table is included in this count.

## Migration-by-migration live catalog comparison

| Version / file | Live structural evidence | Result |
|---|---|---|
| 001 `202612080001_profile_foundation.sql` | `profiles`, `fitness_profiles`, `fitness_targets`; Auth user primary/foreign keys, expected columns, RLS, owner and timestamp trigger definitions. | **PASS** for inspected catalog structure; no user-JWT runtime test. |
| 002 `202612080002_exercise_library.sql` | `custom_exercises`, array/domain checks, owner FK, update trigger and trimmed-array helper are present. | **PASS** for table contract. **WARNING**: helper execute ACL also includes PUBLIC/anon; see findings. |
| 003 `202612080003_custom_exercise_unique_names.sql` | Unique index is exactly `(user_id, lower(name))`, named `custom_exercises_owner_name_uidx`. | **PASS**. No duplicate-row check was needed to validate an already-created index; data values were not read. |
| 004 `202612080004_workout_foundation.sql` | Five workout relations, composite owner FKs, indexes, RPCs, lifecycle/compaction triggers, owner/active-session policies. | **PASS** for observed object definitions. Cross-cutting authenticated over-grant finding applies. |
| 005 `202612080005_cardio_activities.sql` | `duration_seconds bigint`; `cardio_activities_duration_seconds_safe_range` is `duration_seconds >= 1 AND <= 9007199254740991`. Owner/date index and RLS are present. | **PASS** for exact catalog definition and Dart Web bound. |
| 006 `202612080006_cardio_progress_analytics.sql` | `fittrack_cardio_analytics(timestamptz,timestamptz)` returns `jsonb`, invoker security, fixed `public, pg_temp` search path, no PUBLIC/anon execute in function ACL. | **PASS** for inspected signature/security/grant metadata; RPC behavior not invoked. |
| 007 `202612080007_daily_steps.sql` | `record_date date NOT NULL`; enabled `BEFORE INSERT OR UPDATE OF record_date` trigger calls `fittrack_validate_daily_step_record_date()`. Live function checks UTC `statement_timestamp()` date + one day and raises `check_violation`; fixed `pg_catalog, public` path. | **PASS** for live definition matching source. Trigger behavior and boundary timing were not exercised. |
| 008 `202612090008_food_catalog.sql` | `food_items`, expected array/JSON/nutrition checks and owner/category, GIN and full-text indexes; built-in/custom read/write policies. | **PASS** for observed catalog definitions; no user CRUD test. |
| 009 `202612090009_meal_logging.sql` | `meal_entries`, owner FK, snapshot columns, meal/nutrition constraints and history indexes; no food FK, as designed. | **PASS** for observed relation and FK/index inventory. |
| 010 `202612090010_nutrition_daily_goals.sql` | `nutrition_daily_goals`, nullable numeric goals and range/presence checks, update trigger, owner policy. | **PASS** for inspected catalog contract. |
| 011 `202612090011_hydration_tracking.sql` | `hydration_entries`, `hydration_daily_goals`, owner/date index and amount/goal bounds, timestamps, RLS. | **PASS** for inspected relation/constraint inventory. |
| 012 `202612090012_weight_management.sql` | `weight_records`, `weight_goals`, owner/date uniqueness, history index and finite/range checks. | **PASS** for inspected relation/constraint inventory. |
| 013 `202612090013_progress_photos.sql` | `progress_photos`, private `progress-photos` bucket, 10 MiB limit, exact JPEG/PNG/WebP allowlist, four owner-path Storage policies. Storage object count is 0. | **PASS** for bucket settings and policy definitions. No object transfer or owner-behavior test. |
| 014 `202612100014_account_deletion_operations.sql` | Service-only `account_deletion_operations` has RLS enabled, no user policies, no authenticated ACL; service role has access. Freeze function is stable SECURITY DEFINER with fixed path; restrictive freeze policies exist on all 20 user tables and Storage objects. | **PASS** for database structure. **WARNING**: `delete-account` is not deployed; account deletion is not ready. |
| 015 `202612110015_account_table_public_grant_hardening.sql` | Effective anon table privileges are absent across all 20 user tables; schema ACL is USAGE only; authenticated grants remain. | **PASS** for the migration's PUBLIC/anon table-hardening action. **FAIL** for least-privilege authenticated table grants due inherited all-privilege defaults. |

## RLS and policy definitions

**PASS — catalog policy inventory matches migration intent.** `pg_policies` showed 51 policies over the 21 public relations: owner-scoped permissive policies on user data; built-in/owner visibility and custom-only writes for `food_items`; active-session-only INSERT/UPDATE/DELETE policies plus owner-read policies for workout child relations; and restrictive deletion-freeze policies on all 20 user-facing relations. `account_deletion_operations` has zero policies, is RLS-enabled, and has no authenticated privileges, consistent with service-only access.

| Table group | Permissive policies (role/command) | Restrictive policy |
|---|---|---|
| `profiles`, `fitness_profiles`, `fitness_targets`, `custom_exercises`, `cardio_activities`, `daily_step_records`, `daily_step_goals`, `hydration_entries`, `hydration_daily_goals`, `meal_entries`, `nutrition_daily_goals`, `weight_records`, `weight_goals`, `progress_photos`, `workout_templates`, `workout_template_exercises` | Each has `<table>_owner_access`, `authenticated`, `ALL`; USING and WITH CHECK compare `auth.uid()` to its owner column. | Each has `<table>_deletion_freeze`, `authenticated`, `ALL`, `RESTRICTIVE`; USING and WITH CHECK require `NOT fittrack_account_deletion_in_progress()`. |
| `food_items` | `food_items_read_visible` (`SELECT`: built-in OR own); `food_items_insert_owned_custom` (`INSERT`: custom and own); `food_items_update_owned_custom` (`UPDATE`: custom and own in USING and WITH CHECK); `food_items_delete_owned_custom` (`DELETE`: custom and own). All are `authenticated`, `PERMISSIVE`. | `food_items_deletion_freeze`, `authenticated`, `ALL`, `RESTRICTIVE`. |
| `workout_sessions` | `workout_sessions_owner_insert` (`INSERT`, owner check); `workout_sessions_owner_read` (`SELECT`, owner USING); `workout_sessions_owner_update` (`UPDATE`, owner USING and WITH CHECK). | `workout_sessions_deletion_freeze`, `authenticated`, `ALL`, `RESTRICTIVE`. |
| `workout_session_exercises` | `workout_session_exercises_owner_read` (`SELECT`, owner USING); `workout_session_exercises_active_insert` (`INSERT`); `workout_session_exercises_active_update` (`UPDATE`); `workout_session_exercises_active_delete` (`DELETE`). Active policies require matching owner and a parent session with `status='unfinished'`. | `workout_session_exercises_deletion_freeze`, `authenticated`, `ALL`, `RESTRICTIVE`. |
| `workout_sets` | `workout_sets_owner_read` (`SELECT`, owner USING); `workout_sets_active_insert` (`INSERT`); `workout_sets_active_update` (`UPDATE`); `workout_sets_active_delete` (`DELETE`). Active policies join through the parent session exercise and require an unfinished owned session. | `workout_sets_deletion_freeze`, `authenticated`, `ALL`, `RESTRICTIVE`. |
| `account_deletion_operations` | None. | None; RLS plus absent authenticated privileges enforces the service-only table boundary. |

Storage has the four expected owner policies (`progress_photos_storage_insert_owner`, `_select_owner`, `_update_owner`, `_delete_owner`) on `storage.objects`, plus the restrictive `progress_photos_storage_deletion_freeze` policy. The inspected expressions scope the bucket, first folder to `auth.uid()`, exactly one folder level, and UUID-v4 image filenames with jpg/png/webp extensions. The storage freeze uses the account-deletion check for the progress-photo bucket.

These are definition checks only. RLS owner isolation, policy interaction, Supabase API exposure, and freeze behavior were not tested with authenticated users or altered session claims.

## Grants and permissions

**FAIL — authenticated table privileges are broader than CRUD.** `has_table_privilege` returned `SELECT/INSERT/UPDATE/DELETE/TRUNCATE/TRIGGER = true` for `authenticated` on each of the 20 user-facing tables. Raw ACL inspection of representative tables showed `authenticated=arwdDxtm`; the service-only account-deletion table had no authenticated ACL. `anon` had zero effective privileges for all six checked table operations across the 20 tables. Schema ACL inspection showed USAGE but no CREATE for `anon`, `authenticated`, or `service_role`; no table identity/serial sequence is used by these tables.

The expanded privileges correlate with live PostgreSQL default ACLs: both `postgres` and `supabase_admin` defaults grant all table privileges (including `MAINTAIN`) to `anon`, `authenticated`, and `service_role`. Migration 015 explicitly revokes PUBLIC and anon on its 20 listed tables, but does not revoke the extra authenticated privileges. A direct ACL query found no PUBLIC or anon ACL entries on those 20 tables. The feature migrations' explicit CRUD grants are additive and do not narrow default privileges. `TRUNCATE` bypasses row-level policies at the database layer. Supabase Data API exposure of these specific privileges was not behavior-tested, so the finding concerns effective database grants and least privilege, not a demonstrated API exploit.

The account-deletion relation has RLS enabled and service-role table privileges, as migration 014 defines. The migration-created callable RPCs show authenticated/service-role execute access and no PUBLIC/anon execution for the reviewed workout, cardio, and deletion-freeze RPCs. However, the immutable `fittrack_is_trimmed_nonempty_text_array(text[])` helper and trigger-return helpers (`fittrack_set_updated_at`, `fittrack_compact_workout_set_numbers`, and `fittrack_protect_workout_session`) retain default PUBLIC/anon EXECUTE ACL entries. Trigger-return functions cannot be invoked as ordinary RPCs; the array helper is a pure boolean validator. This is a **WARNING** for least-privilege cleanup, not evidence of sensitive data access.

### Recommended grant remediation (revised locally, not applied)

**Correction dated 2026-12-14:** migration `202612140016_authenticated_table_privilege_hardening.sql` is now narrowly limited to direct ACLs on the 20 existing user-facing tables. It revokes authenticated `TRUNCATE`, `TRIGGER`, `REFERENCES`, and PostgreSQL 17+ `MAINTAIN`, reasserts the existing CRUD contract, explicitly revokes `DELETE` on `nutrition_daily_goals`, `hydration_daily_goals`, and `weight_goals`, and reasserts the existing PUBLIC/anon table revocations. It contains no `ALTER DEFAULT PRIVILEGES`, does not inspect or modify default ACLs, and does not change future-table defaults. Future application tables must receive grants explicitly in their own migrations.

The candidate retains fail-closed effective postconditions using `has_table_privilege`: exact authenticated CRUD (including the three no-DELETE exceptions), no authenticated non-CRUD privileges, and no table privileges for anon. Effective checks catch any remaining membership-derived or other inherited access and abort rather than treating a direct-ACL edit as success. Preflight also rejects grant options on direct anon/authenticated grants, inherited group-role ACLs, and target tables with child/partition relations that require separate review. It leaves direct `service_role` ACLs and the service-only `account_deletion_operations` relation outside its target set. Its PostgreSQL 17 minimum is retained because `MAINTAIN` is part of the checked privilege set. These remain source-level safeguards: migration 016 has not been parsed/executed by PostgreSQL or applied, and the current Staging ACL state has not been rechecked for this revision.

The prior candidate strategy to change defaults for `postgres` and `supabase_admin` is withdrawn. The Staging finding that default ACLs correlate with excessive privileges remains a diagnostic fact, but migration 016 no longer attempts a schema-wide correction. No default privileges are changed by this revision. Any future default-ACL remediation would require its own separately scoped review; this migration instead preserves table-specific grants in each migration. Helper-function execute ACL review is separate and unchanged. Do not use `db reset`, manual repair, or broad grants/revokes without separate explicit authorization.

### Final Prompt 06 verification status

The candidate now includes effective postconditions and a separate read-only inspection artifact at `supabase/verification/016_staging_privilege_preflight.sql`. The artifact reports role/version, exact target relation ownership and partitioning, effective and direct ACLs, inherited memberships, all table default ACL entries and scopes, default-ACL authority, `service_role`, and `account_deletion_operations`, with PASS/FAIL/WARNING/NOT VERIFIED outcomes. It contains nine SELECT-only catalog queries. It has only been statically inspected; it was not run against Staging. The latest report is `docs/reports/SUPABASE_PRIVILEGE_HARDENING_FINAL_VERIFICATION_REPORT_06.md`.

Local verification remains incomplete. `dart --version` itself stalled without output, `.dart_tool/package_config.json` parsed as valid with 121 packages, no repository `.dart_tool` lockfile was present, and PowerShell showed no Dart/Flutter process after the stalls. Formatting, the focused schema contract test, analysis, and the full test suite each produced no output for 20 seconds and were interrupted with exit code 1. The precise CLI stall cause could not be established from within the repository boundary. `git diff --check` passes. No SQL runtime validation has occurred.

## Functions, RPCs, and triggers

Catalog inspection found the migration functions and expected signatures, including:

- `fittrack_set_updated_at()` (trigger function).
- `fittrack_is_trimmed_nonempty_text_array(text[])`.
- Workout template RPCs: create, atomic update, replace exercises.
- Workout session/set RPCs: start, update active session, add/reorder/remove exercise, finish, previous performance, analytics, save/delete set.
- `fittrack_cardio_analytics(timestamptz,timestamptz)`.
- `fittrack_validate_daily_step_record_date()`.
- `fittrack_account_deletion_in_progress()`.

All 23 non-internal public migration triggers were present and enabled: timestamp triggers, the workout lifecycle guard, the set-number compaction trigger, and the daily-step date guard. Catalog definitions recorded each trigger's timing/event and target function. No migration RPC was invoked. Full trigger/RPC execution semantics, transactional error paths, and caller behavior remain unverified. No public sequences exist, so sequence ACLs are not applicable to the 21 application tables.

One extra platform-looking object, `public.rls_auto_enable()` and event trigger `ensure_rls`, is present but is not defined by the 15 migrations. It is owned by `postgres`, SECURITY DEFINER, with a `pg_catalog` search path; other platform event triggers are in `extensions`. **WARNING:** catalog metadata alone does not establish its provenance. Treat it as platform-managed unless Supabase confirms otherwise; do not alter it as part of FitTrack remediation.

## Storage and account deletion

**PASS — progress-photo bucket:** `id/name = progress-photos`, `public = false`, `file_size_limit = 10485760`, allowed MIME values exactly `image/jpeg`, `image/png`, `image/webp`. A read-only count found zero objects. All four owner policies and the migration 014 restrictive freeze policy are present.

**WARNING — account deletion is not deployable/testable yet:** `functions list --remote=vqoefwrwvifocvmeahku` returned an empty list. No function is deployed. No function secrets were inspected or configured. Keep account deletion unavailable until the separately reviewed Edge Function is deployed/configured and its operational plan is approved. This audit did not invoke it.

## Flutter contract comparison and runtime limits

The live relation/column inventory aligns with the source contract map and the table names used by the Flutter data gateways. The live cardio duration is `bigint` with the precise Dart-Web-safe check; the daily steps table and function use the corrected trigger design. RPC signatures observed for workout and cardio match the names and argument shapes used by the Dart gateways. No mismatched column/table/RPC name was identified in inspected sources.

No Flutter analyzer/tests were run because this audit changes documentation only and the task prohibits modifying tests. Database runtime behaviors—including RLS isolation between accounts, authorization for invoker/definer RPCs, constraint rejection, timestamp changes, and Storage owner boundaries—remain untested.

## Findings and classification

| ID | Severity | Classification | Finding | Required next step |
|---|---|---|---|---|
| F-01 | High | **FAIL — correction prepared, unapplied** | `authenticated` has TRUNCATE, TRIGGER and REFERENCES on all 20 user-facing tables (plus CRUD); broad default ACLs explain why migration 015 did not narrow it. A local forward migration was prepared but has not been validated or applied. | Review migration 016 and its owner/default-ACL assumptions; separately authorize Staging application; then rerun explicit/effective ACL inspection including MAINTAIN. |
| F-02 | Low | **WARNING** | Internal helper/trigger functions retain default PUBLIC/anon execute entries; the pure array helper is callable, while trigger functions are not ordinary RPCs. | Review/revoke unnecessary PUBLIC/anon execute grants in a separately reviewed migration without breaking constraints/triggers. |
| F-03 | Medium | **WARNING** | No Edge Functions are deployed; `delete-account` is absent. | Keep account deletion disabled; separately review function source, secrets requirements, deployment, and test plan before enabling. |
| F-04 | Medium | **NOT VERIFIED** | Catalog definitions do not prove owner isolation, RPC behavior, trigger runtime behavior, or actual Storage authorization. | Plan non-destructive, separately authorized staging runtime checks using test identities; do not test account deletion. |
| F-05 | Low | **WARNING** | `public.rls_auto_enable()` / `ensure_rls` is outside the migration inventory; provenance was not established. | Confirm with Supabase/platform ownership; do not modify based on this audit alone. |

## Overall recommendation

**NOT READY — CONCRETE BLOCKERS REMAIN.** The 15-version migration history and the core table, policy, function, trigger, and Storage definitions largely match their source contracts. The effective authenticated table grants remain a verified least-privilege mismatch; migration 016 is only a local candidate. Its PostgreSQL parse/runtime behavior, current Staging preflight results, effective grants after correction, and the requested Dart/Flutter checks remain unverified. Runtime behavior and account-deletion readiness also remain unverified/unavailable. Production remains untouched. Do not treat Prompt 06 as signed off or proceed to Prompt 07 based on this audit.
