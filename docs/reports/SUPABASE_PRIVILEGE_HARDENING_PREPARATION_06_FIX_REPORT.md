# FitTrack — Privilege Hardening Preparation (Prompt 06-Fix)

> **Revision update (2026-12-14):** The default-privilege strategy described in the original preparation below is superseded. The current migration 016 candidate changes direct ACLs only on the 20 existing user-facing tables. It contains no `ALTER DEFAULT PRIVILEGES` statements and makes no schema-wide future-table grant changes. Explicit per-table grants belong in each table's migration. See [the Prompt 1 revision report](2026-12-14-prompt-06-migration-016-revision-report.md) for the authoritative current scope, checks, and status.

**Date:** 2026-12-14  
**Status:** **PREPARED FOR REVIEW — NOT APPLIED**  
**Scope:** Local migration, source contract, and documentation only. No Supabase connection or remote operation was performed.

## Inspected files

Reviewed all 15 previously applied migration sources in order:

- `202612080001_profile_foundation.sql`
- `202612080002_exercise_library.sql`
- `202612080003_custom_exercise_unique_names.sql`
- `202612080004_workout_foundation.sql`
- `202612080005_cardio_activities.sql`
- `202612080006_cardio_progress_analytics.sql`
- `202612080007_daily_steps.sql`
- `202612090008_food_catalog.sql`
- `202612090009_meal_logging.sql`
- `202612090010_nutrition_daily_goals.sql`
- `202612090011_hydration_tracking.sql`
- `202612090012_weight_management.sql`
- `202612090013_progress_photos.sql`
- `202612100014_account_deletion_operations.sql`
- `202612110015_account_table_public_grant_hardening.sql`

Also inspected the candidate migration 016, `test/contracts/supabase_schema_contract_test.dart`, `docs/reports/SUPABASE_STAGING_POST_MIGRATION_STRUCTURAL_AUDIT_06.md`, and the existing Prompt 06 preparation report. The contract test is source-derived; it does not represent generated database types.

## Finding and root cause

The Prompt 06 Staging audit recorded effective `SELECT`, `INSERT`, `UPDATE`, `DELETE`, `TRUNCATE`, `TRIGGER`, and `REFERENCES` privileges for `authenticated` on the 20 user-facing tables. It also recorded broad table default ACLs associated with `postgres` and `supabase_admin`. The feature migrations' CRUD `GRANT`s are additive; they do not revoke privileges supplied by default ACLs. Migration 015 revokes table access from `PUBLIC` and `anon`, but leaves `authenticated` rights in place. RLS does not constrain `TRUNCATE`.

The audit's prior effective-privilege query explicitly checked `TRUNCATE`, `TRIGGER`, and `REFERENCES`; it did not check effective `MAINTAIN` on each table. `MAINTAIN` appears in the recorded raw/default ACL evidence. The proposed migration therefore includes it, guarded by a PostgreSQL 17 minimum-version preflight. The actual Staging server version and effective `MAINTAIN` rights have not been independently rechecked in this task.

The recorded default ACL owner roles are `postgres` and `supabase_admin`. The prior report does not establish whether each ACL is global or schema-specific. PostgreSQL semantics matter: per-schema default ACL revocations cannot cancel privileges granted by a global default ACL. The candidate migration fails closed if relevant global grants or relevant defaults owned by another role are found; it does not silently claim to correct those cases.

## Proposed migration and strategy

New sequential migration: [202612140016_authenticated_table_privilege_hardening.sql](/D:/University%20Work/MAD%20Project/fittrack/supabase/migrations/202612140016_authenticated_table_privilege_hardening.sql)

It is forward-only and does not edit the 15 already-applied migrations. It targets exactly the 20 user-facing tables from the source contract, excluding the service-only `account_deletion_operations` table:

`profiles`, `fitness_profiles`, `fitness_targets`, `custom_exercises`, `workout_templates`, `workout_template_exercises`, `workout_sessions`, `workout_session_exercises`, `workout_sets`, `cardio_activities`, `daily_step_records`, `daily_step_goals`, `food_items`, `meal_entries`, `nutrition_daily_goals`, `hydration_entries`, `hydration_daily_goals`, `weight_records`, `weight_goals`, and `progress_photos`.

For those tables it:

- Revokes all table privileges from `PUBLIC` and `anon`.
- Revokes `TRUNCATE`, `TRIGGER`, `REFERENCES`, and `MAINTAIN` from `authenticated`.
- Reasserts the existing intended authenticated CRUD set. The three goal tables `nutrition_daily_goals`, `hydration_daily_goals`, and `weight_goals` intentionally retain SELECT/INSERT/UPDATE without DELETE.
- Revokes PUBLIC/anon/authenticated rights from future public-table defaults for both recorded creator roles, `postgres` and `supabase_admin`; it intentionally leaves `service_role` defaults unchanged. PostgreSQL cannot restrict a default ACL to selected future table names: this affects every future `public` table created by those roles. The rationale is a secure public-schema baseline; each later feature migration must explicitly grant its required role privileges. This schema-wide future-object effect is a material review point, especially for platform or operational tables.
- Does not change RLS, policies, data, functions, triggers, Storage, or the ACL of `account_deletion_operations`.

### Added fail-closed checks

The migration's preflight now treats ordinary and partitioned roots (`relkind` `r` and `p`) as candidates, requires exactly the 20 expected relations, and aborts if any target has child/inherited relations. Child relations have separate ACL objects, so they are not silently left outside the reviewed set. It also rejects grant options on direct `anon`/`authenticated` ACL entries, rejects table ACL grants through group roles inherited by either role, and rejects relevant inherited group-role grants in global or known public-schema defaults. Global defaults that grant to PUBLIC, anon, authenticated, or a role inherited by anon/authenticated fail before any grant changes. Other creator-role defaults remain a separate-review blocker.

After all explicit table grants/revokes and the two default-ACL changes, a final `DO` postcondition block uses PostgreSQL `has_table_privilege` for all 20 relations. For `authenticated`, it requires SELECT/INSERT/UPDATE and the table-specific DELETE value to match the established contract, and requires TRUNCATE/TRIGGER/REFERENCES/MAINTAIN to be absent. For `anon`, it requires all eight table privileges to be absent. PostgreSQL documents `has_table_privilege` as testing the specified role's table privilege; because it evaluates effective privileges, remaining inherited grants cause the postcondition to raise. A raised exception is intended to abort the migration transaction. This is still source analysis: the migration's execution/transaction behavior has not been runtime-tested.

The PostgreSQL 17 documentation describes `pg_has_role(..., 'MEMBER')` as membership and `ALTER DEFAULT PRIVILEGES` as available for roles of which the executor is a member. It also states that per-schema default ACLs add to global defaults and cannot revoke global grants. These semantics motivate the membership checks and fail-closed global-default guard. Sources: [PostgreSQL 17 system information functions](https://www.postgresql.org/docs/17/functions-info.html), [ALTER DEFAULT PRIVILEGES](https://www.postgresql.org/docs/17/sql-alterdefaultprivileges.html), and [role membership](https://www.postgresql.org/docs/17/role-membership.html). Actual Staging membership, ACL scope, ownership, and inherited grants remain unverified.

The preflight's PUBLIC-grantee branches explicitly guard membership checks for OID 0; this avoids treating the special PUBLIC pseudo-role as an ordinary role OID. Direct and inherited role ACLs are surfaced separately, and inherited grants the migration does not directly revoke cause a preflight stop or fail the effective postcondition.

### Staging preflight artifact

Created `supabase/verification/016_staging_privilege_preflight.sql`, containing nine SELECT/catalog queries. It reports PostgreSQL/current role/required roles; candidate authority to change the two named creators' defaults; every expected table's existence, owner, kind and RLS status; inheritance/partition descendants; effective privileges for authenticated, anon and service_role; raw direct ACLs; role membership paths and immediately available inherited privileges; every table default ACL across creators/schemas, including explicit no-custom-entry rows for known roles; and both direct/effective ACL information for `account_deletion_operations`.

Statuses distinguish PASS, FAIL, WARNING and NOT VERIFIED. Effective checks use `has_table_privilege`, with MAINTAIN marked NOT VERIFIED if the server is below PostgreSQL 17. Service-role effective privileges are displayed as observations rather than asserted against an invented expected mask. Unexpected creator roles and public/global ACLs remain visible. The artifact is instructions for the user's Staging SQL Editor session only; it was not executed.

The grant correction is additive-safe for application behavior in the sense that intended CRUD is explicitly regranted; it retains the existing RLS rules. It does not grant any new authenticated CRUD capability beyond the feature migration contract. The preflight also checks that the Supabase `anon` and `authenticated` roles exist and aborts if `authenticated` has grant options on any targeted table, avoiding an unreviewed grant-chain cascade. This is a source-level assessment, not runtime proof.

## PostgreSQL execution and ownership limitations

PostgreSQL requires authority over an object's ACL to change its grants. `ALTER DEFAULT PRIVILEGES FOR ROLE ...` requires the executing role to be that role or a member with sufficient authority. The candidate's preflight checks the expected roles, current role membership for both default-ACL owners, current ownership (or superuser status) of all 20 tables, required table inventory, PostgreSQL 17+, authenticated grant options, global relevant defaults, and unexpected default-ACL owners. It raises before the privilege statements if those conditions are not satisfied.

The future-default statements are owner-and-schema scoped rather than limited to FitTrack table names; PostgreSQL offers no per-future-table-name default ACL. Their broad effect is intentional only if all future `public` tables by these two roles are expected to start without `PUBLIC`, `anon`, or `authenticated` access. If Supabase-managed or other public operational tables rely on those defaults, this design must be revised or the schema/creator-role strategy clarified before application. The candidate does not alter defaults for other schemas or other creator roles.

These guards reduce the chance of a partial/incorrect correction, but they do not establish that the migration runner's `current_user` has the required rights on Staging. The actual owner/membership/default-ACL state must be inspected before any application. If the preflight fails, stop; do not bypass it with `SET ROLE`, manual grants, or a broader role. Have the database owner review the role model and prepare a separately scoped correction. Do not assume the migration's default-ACL changes affect objects created by roles other than the two explicitly named.

The migration is a PostgreSQL source artifact only. It has not been parsed or executed by PostgreSQL. Its postcondition exception is designed to fail the migration. Supabase's current CLI documentation describes applying each migration file as a transaction by default, with a `transaction=false` directive for exceptions; this candidate has no such directive. The exact behavior was not exercised in this task or independently confirmed against the installed CLI v3.6.0, so migration-level rollback remains unverified here. A failure must be handled through a separately reviewed recovery procedure; do not reset the database or repair migration history blindly.

Reference: [Supabase CLI workflow documentation](https://supabase.com/docs/guides/local-development/cli-workflows).

## Static verification

Updated the existing `test/contracts/supabase_schema_contract_test.dart` rather than adding a separate test harness. The contract now expects 16 local migrations and includes assertions that the new source:

- Targets the exact 20 user-facing tables.
- Preserves the intended per-table CRUD grants and the three no-DELETE exceptions.
- Removes the identified excessive privileges and PUBLIC/anon access.
- Covers default privileges for both recorded owners while leaving `service_role` and `account_deletion_operations` outside scope.
- Contains fail-closed version, role, membership, ownership, grant-chain, inherited-role, partition, and default-ACL checks.
- Includes postconditions for effective CRUD equality, the three no-DELETE exceptions, removal of non-CRUD authenticated privileges, and absence of every table privilege for anon.
- Does not contain table/data mutations, policy/function/trigger changes, or Storage modifications.

### Current verification results

- `git diff --check`: **passed**, exit code 0; Git emitted only working-tree line-ending notices.
- Read-only PowerShell migration-source checks: **8/8 passed** for exact table targets, explicit non-CRUD revokes, both default ACLs, effective postconditions, partition/inheritance guards, grant options, and the contract assertions. These do not parse SQL.
- Read-only PowerShell preflight-artifact checks: **8/8 passed** for SELECT/WITH-only statement starts, absence of mutation statement starts, all 20 target names, both default ACL scopes, effective privilege and membership inspection, missing-role handling, required statuses, and account-deletion/service-role coverage. These do not parse or execute SQL.
- Repository diagnostics: `dart` and `flutter` resolve to `C:\flutter\bin\dart.bat` and `C:\flutter\bin\flutter.bat`. `.dart_tool/package_config.json` exists, parses as valid JSON, and lists 121 packages; `pubspec.lock` exists; no `.dart_tool` lockfile was visible; no `DART_SDK` or `PUB_CACHE` override was set. PowerShell saw no Dart/Flutter process after each stalled command. SDK cache internals were not inspected because they are outside the repository boundary.
- `dart --version`: no output for 20 seconds; interrupted with Ctrl+C, exit code 1.
- `dart format --output=none --set-exit-if-changed test/contracts/supabase_schema_contract_test.dart`: no output for 20 seconds; a process check showed no visible Dart/Flutter process; interrupted with Ctrl+C, exit code 1. Formatting is **unverified**.
- `flutter test --concurrency=1 test/contracts/supabase_schema_contract_test.dart`: no output for 20 seconds; no visible Dart/Flutter process; interrupted with Ctrl+C, exit code 1. Focused test is **unverified**.
- `flutter analyze`: no output for 20 seconds; no visible Dart/Flutter process; interrupted with Ctrl+C, exit code 1. Analysis is **unverified**.
- `flutter test --concurrency=1`: no output for 20 seconds; no visible Dart/Flutter process; interrupted with Ctrl+C, exit code 1. Full test suite is **unverified**.
- `git diff --check`: passed, exit code 0; Git emitted working-tree line-ending notices only.
- No PostgreSQL runtime was used, no preflight query was run, and no SQL was executed. The exact Flutter/Dart startup stall cause remains **undetermined**. Earlier project history recorded an SDK cache lock permission error, but this task did not inspect outside-repository SDK cache contents and did not reproduce that diagnostic message.

These results include Prompt 06-Fix-2. Do not infer PostgreSQL validity from source assertions.

The static test additions are source assertions; they are not a PostgreSQL parser or proof of remote ACL behavior.

## Files changed by this task

- Created `supabase/migrations/202612140016_authenticated_table_privilege_hardening.sql`.
- Created `supabase/verification/016_staging_privilege_preflight.sql`.
- Modified `test/contracts/supabase_schema_contract_test.dart`.
- Updated `docs/reports/SUPABASE_STAGING_POST_MIGRATION_STRUCTURAL_AUDIT_06.md` to mark the issue still failing and identify the candidate as unapplied.
- Updated `DEVELOPMENT_LOG.md` with the preparation status.
- Updated this standalone report with Fix-2 and final verification evidence.
- Created `docs/reports/SUPABASE_PRIVILEGE_HARDENING_FINAL_VERIFICATION_REPORT_06.md`.

Pre-existing user changes and unrelated files were preserved. No application runtime source, prior migration, Supabase configuration, credential, or live resource was changed.

## Remaining risks and next steps

1. Review the candidate SQL with a PostgreSQL/Supabase specialist, particularly supported PostgreSQL version, default-ACL scope, creator roles, current role ownership/membership, partition status, and migration transaction behavior.
2. Execute the supplied preflight only in the SQL Editor for FitTrack-Staging, ref `vqoefwrwvifocvmeahku`, and capture all result sets. Do not use the Production project.
3. Resolve the local Dart/Flutter CLI stall and rerun formatting, the focused contract test, analyzer, and full suite.
4. Only after review, obtain separate explicit authorization for applying this new migration to Staging. Do not target Production.
5. After any separately authorized application, verify exact table ACLs, default ACLs for both creator roles, service-role behavior, unchanged RLS/policies, and `account_deletion_operations`; then rerun application regression checks.
6. Keep account deletion unavailable: this migration does not deploy/configure `delete-account`, alter its freeze protections, or authorize testing it.

**Conclusion:** The least-privilege correction is **PREPARED FOR REVIEW, NOT APPLIED**. Final status is **NOT READY — CONCRETE BLOCKERS REMAIN**: Flutter/Dart checks did not complete, PostgreSQL runtime parsing is absent, and the Staging-only read-only preflight remains unexecuted. No remote operation, SQL execution, migration application, Edge Function deployment, account-deletion operation, or Production access occurred.
