# FitTrack Staging Structural Audit — Execution Report 06

**Date:** 2026-12-14
**Target:** FitTrack-Staging (`vqoefwrwvifocvmeahku`) only
**Outcome:** Catalog inspection completed for migration history, expected application tables, selected full schema/security objects, and Storage. A verified authenticated over-grant is recorded as FAIL; behavioral tests were not performed.

## Scope and files inspected

### Migration and source files

All current migrations, in chronological order:

1. `supabase/migrations/202612080001_profile_foundation.sql`
2. `supabase/migrations/202612080002_exercise_library.sql`
3. `supabase/migrations/202612080003_custom_exercise_unique_names.sql`
4. `supabase/migrations/202612080004_workout_foundation.sql`
5. `supabase/migrations/202612080005_cardio_activities.sql`
6. `supabase/migrations/202612080006_cardio_progress_analytics.sql`
7. `supabase/migrations/202612080007_daily_steps.sql`
8. `supabase/migrations/202612090008_food_catalog.sql`
9. `supabase/migrations/202612090009_meal_logging.sql`
10. `supabase/migrations/202612090010_nutrition_daily_goals.sql`
11. `supabase/migrations/202612090011_hydration_tracking.sql`
12. `supabase/migrations/202612090012_weight_management.sql`
13. `supabase/migrations/202612090013_progress_photos.sql`
14. `supabase/migrations/202612100014_account_deletion_operations.sql`
15. `supabase/migrations/202612110015_account_table_public_grant_hardening.sql`

Also inspected:

- `supabase/config.toml` (no credential values inspected).
- `test/contracts/supabase_schema_contract_test.dart`.
- Flutter table gateways and RPC call sites under `lib/features/` for profile, workouts, cardio, steps, nutrition, hydration, weight, and progress photos.
- `docs/reports/SUPABASE_STAGING_SQL_MIGRATION_SAFETY_AUDIT_03.md`.
- `docs/reports/SUPABASE_STAGING_RUNTIME_VALIDATION_PREFLIGHT_04.md`.
- `docs/reports/SUPABASE_STAGING_MIGRATION_APPLICATION_REPORT_05.md`.
- `docs/reports/SUPABASE_STAGING_MIGRATION_APPLICATION_EXECUTION_REPORT_05_FINAL.md`.
- `DEVELOPMENT_LOG.md`.

## Authentication and CLI

- CLI executable: `tools/supabase/supabase.exe`; version output: `3.6.0`.
- First sandboxed `whoami` failed locally because the CLI could not write `C:\Users\abdul\.supabase\telemetry.json.tmp...`. No credential contents were inspected.
- With approved normal-user execution access to the existing default CLI home, `whoami` succeeded and returned username `Hannankhan203`. No login or credential change occurred.
- `migration list --help`, `db query --help`, `functions list --help`, and `--version` were inspected. `db query` supports `--read-only`; that flag was supplied on each executed database-query command.
- No `SUPABASE_HOME` override was used. No password, API key, access token, or connection string was requested, printed, or stored.

## Remote commands and outcomes

All successful remote commands used the exact Staging reference `vqoefwrwvifocvmeahku`. The CLI identified the project by name as `FitTrack-Staging`. Its `environment: production` label denotes the project's main branch environment; the project name/ref remained the Staging target.

| Command/check | Result |
|---|---|
| `tools/supabase/supabase.exe migration list --remote=vqoefwrwvifocvmeahku --workdir .` | **PASS:** returned all 15 expected local versions, each with the same remote version; no pending entry. |
| `tools/supabase/supabase.exe db query --remote=vqoefwrwvifocvmeahku --read-only "<SELECT from pg_class/pg_namespace for public table relations and relrowsecurity/relforcerowsecurity>"` | **PASS:** expected 21 relations; all 21 RLS-enabled; none forced. |
| `... db query --remote=vqoefwrwvifocvmeahku --read-only "<SELECT pg_attribute/pg_type/pg_attrdef for ordered columns, type, nullability, defaults, identity/generated>"` | **PASS:** ordered column inventory for the 21 expected relations returned; names/types align with the source contract map. |
| `... db query --remote=vqoefwrwvifocvmeahku --read-only "<SELECT pg_constraint/pg_index inventory>"` | Initial form returned a PostgreSQL type ambiguity error for concatenating `name` and `char`; corrected query using `::text` casts succeeded. The corrected result listed constraints and index names by each relation. |
| `... db query --remote=vqoefwrwvifocvmeahku --read-only "<SELECT pg_policies for public and storage>"` | **PASS for definitions:** owner, built-in-food, workout active-state, deletion-freeze, and Storage owner policies were returned. No policies on service-only account deletion table. |
| `... db query --remote=vqoefwrwvifocvmeahku --read-only "<SELECT pg_proc signatures, result types, prosecdef, proconfig, owner, ACL>"` | **PASS/WARNING:** migration RPC signatures and security metadata returned; helper/default EXECUTE ACL issue documented in the audit. No function was called. |
| `... db query --remote=vqoefwrwvifocvmeahku --read-only "<SELECT pg_trigger definitions/enabled state>"` | **PASS for definitions:** timestamp, workout lifecycle/set, and daily-step date triggers were present/enabled. No trigger was fired. |
| `... db query --remote=vqoefwrwvifocvmeahku --read-only "<SELECT pg_get_functiondef for fittrack_validate_daily_step_record_date and fittrack_account_deletion_in_progress>"` | **PASS for source match:** UTC statement-time boundary and stable security-definer freeze logic returned. Not behavior-tested. |
| `... db query --remote=vqoefwrwvifocvmeahku --read-only "<SELECT storage.buckets id/name/public/file_size_limit/allowed_mime_types>"` | **PASS:** `progress-photos`, private, `10485760`, exact JPEG/PNG/WebP MIME values. |
| `... db query --remote=vqoefwrwvifocvmeahku --read-only "<SELECT count(*) from storage.objects for progress-photos>"` | **PASS:** 0 objects. |
| `... db query --remote=vqoefwrwvifocvmeahku --read-only "<SELECT has_table_privilege for API roles and table operations>"` | **FAIL:** anon has 0 effective privileges across all 20 user-facing tables; authenticated and service_role have CRUD plus TRUNCATE and TRIGGER on all 20. |
| `... db query --remote=vqoefwrwvifocvmeahku --read-only "<SELECT pg_default_acl and pg_namespace ACL>"` | **FAIL evidence:** table default ACLs for postgres and supabase_admin include all table privileges for anon, authenticated, and service_role; public schema roles have USAGE only and no CREATE. |
| `... db query --remote=vqoefwrwvifocvmeahku --read-only "<SELECT pg_class relkind S for public sequences>"` | **PASS:** no public sequences exist. |
| `... db query --remote=vqoefwrwvifocvmeahku --read-only "<SELECT aclexplode for PUBLIC/anon on the 20 user-facing tables>"` | **PASS:** no direct PUBLIC or anon ACL entries remain on those tables. |
| `tools/supabase/supabase.exe functions list --remote=vqoefwrwvifocvmeahku` | **WARNING:** returned an empty deployed function list; `delete-account` is not deployed. |
| Read-only `SELECT` over `pg_event_trigger` | Supabase event triggers include `ensure_rls` bound to `public.rls_auto_enable()` and platform extension event triggers. Provenance of the public-schema helper was not established. |

The report `SUPABASE_STAGING_POST_MIGRATION_STRUCTURAL_AUDIT_06.md` contains the detailed result interpretation and per-migration status.

## Local CLI/query errors and safety handling

- A local CLI help experiment used invalid `--output-format table`; CLI rejected it before any remote connection. Subsequent commands used the valid default text output.
- A SELECT-only constraint query initially failed with PostgreSQL operator ambiguity (`text || "char"`); no mutation was in the statement. It was corrected with text casts and rerun successfully.
- Two malformed target strings were rejected by the command approval service before execution. No command ran against those strings. All executed remote commands used the exact authorized Staging ref.
- The first non-elevated `whoami` failure was resolved only through approved normal-user execution access, not by changing CLI auth state or using a different credential store.

## Findings

- **PASS:** all 15 migration versions match local history.
- **PASS:** 21/21 expected relations exist and 21/21 have RLS enabled; none unexpectedly forces RLS.
- **PASS:** observed ordered columns/types/defaults align with the source schema contract; FK inventory was returned and ownership references point to Auth; composite workout ownership constraints are present.
- **PASS:** migration 003 unique lower(name) index, migration 005 safe duration constraint, migration 007 date trigger/function, migration 013 private bucket and owner policies, and migration 014 table/freeze definitions were present.
- **FAIL:** authenticated has effective TRUNCATE/TRIGGER/REFERENCES privileges on all 20 user-facing tables because broad default ACLs are not narrowed by the current migration chain; default ACLs also include MAINTAIN.
- **WARNING:** internal helper/trigger function ACLs include default PUBLIC/anon execute grants; no sensitive-data path was established.
- **WARNING:** no Edge Functions are deployed; account deletion is not ready.
- **NOT VERIFIED:** RLS behavior between distinct users, RPC outcomes, trigger effects, PostgREST privilege effects, application CRUD, and Storage owner enforcement at runtime.
- **WARNING:** platform `ensure_rls` event trigger/helper is outside the FitTrack migration inventory; do not modify without platform provenance confirmation.

## Files changed

- Created `docs/reports/SUPABASE_STAGING_POST_MIGRATION_STRUCTURAL_AUDIT_06.md`.
- Created `docs/reports/SUPABASE_STAGING_POST_MIGRATION_STRUCTURAL_AUDIT_EXECUTION_REPORT_06.md`.
- Updated `DEVELOPMENT_LOG.md` with the audit outcome.

No application source, migrations, Supabase config, credentials, tests, database objects, Storage objects, or Edge Functions were changed.

## Safety confirmation and next steps

All SQL executed remotely was a `SELECT` in CLI `--read-only` mode. Migration history and function listing were read-only. No database or Storage write, migration, repair, deployment, secret operation, account deletion, or production request occurred.

1. Review F-01 and approve a narrowly scoped forward-only Staging grant-hardening migration/plan; do not run it as part of this audit.
2. Review internal function ACL cleanup and identify platform ownership for `ensure_rls`.
3. Keep `delete-account` unavailable pending separate review and authorization.
4. Schedule separately authorized, non-destructive runtime checks for owner isolation, application RPC behavior, date/constraint behavior, and Storage authorization. Do not test account deletion.
5. Repeat read-only catalog verification after any approved correction.

`git diff --check`: **exit code 0**, passed. Git printed line-ending conversion warnings for existing working-tree files; no whitespace errors were reported.
