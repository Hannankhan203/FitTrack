# FitTrack — Prompt 1/2: Migration 016 Narrow Security Revision

**Date:** 2026-12-14  
**Status:** Revised locally; **not applied** and not PostgreSQL-runtime-validated.  
**Remote scope:** None. No Supabase connection or remote operation was performed.

## Summary

Migration 016 was narrowed to direct privilege correction on the 20 existing user-facing FitTrack tables. The broad future-table default-privilege strategy from the earlier candidate was removed. Future tables must receive explicit grants in their own migrations. A concrete gap was also fixed: the three tables whose established contract excludes `DELETE` now explicitly revoke a pre-existing direct `DELETE` privilege before the exact authenticated grant set is reasserted.

## Files inspected

- All 15 prior migrations, in order:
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
- `supabase/migrations/202612140016_authenticated_table_privilege_hardening.sql`
- `test/contracts/supabase_schema_contract_test.dart`
- `docs/reports/SUPABASE_STAGING_POST_MIGRATION_STRUCTURAL_AUDIT_06.md`
- `docs/reports/SUPABASE_PRIVILEGE_HARDENING_PREPARATION_06_FIX_REPORT.md`
- `docs/reports/SUPABASE_PRIVILEGE_HARDENING_FINAL_VERIFICATION_REPORT_06.md`
- `DEVELOPMENT_LOG.md`

The source migrations establish authenticated row-level CRUD for the 20 user-facing tables, subject to existing RLS. Three goal tables intentionally have no DELETE grant: `nutrition_daily_goals`, `hydration_daily_goals`, and `weight_goals`. Migration 015 revokes PUBLIC/anon access for the same 20 tables. Migration 014 separately defines `account_deletion_operations` as service-role-only. Migration 016 does not change that table.

## Exact changes

### Migration 016

Affected objects are exactly these 20 existing tables:

`profiles`, `fitness_profiles`, `fitness_targets`, `custom_exercises`, `workout_templates`, `workout_template_exercises`, `workout_sessions`, `workout_session_exercises`, `workout_sets`, `cardio_activities`, `daily_step_records`, `daily_step_goals`, `food_items`, `meal_entries`, `nutrition_daily_goals`, `hydration_entries`, `hydration_daily_goals`, `weight_records`, `weight_goals`, and `progress_photos`.

The candidate:

- Reasserts revocation of table privileges from `PUBLIC` and `anon` on those 20 tables, matching migration 015's existing-table boundary.
- Revokes `TRUNCATE`, `TRIGGER`, `REFERENCES`, and `MAINTAIN` from `authenticated` on those 20 tables. PostgreSQL 17+ remains a precondition because `MAINTAIN` is in the privilege list.
- Explicitly revokes `DELETE` from `authenticated` on `nutrition_daily_goals`, `hydration_daily_goals`, and `weight_goals`; this avoids leaving any pre-existing direct DELETE grant behind.
- Reasserts `SELECT`, `INSERT`, and `UPDATE` for `authenticated` on all 20, plus `DELETE` on the other 17 tables, matching the source migrations.
- Retains fail-closed effective privilege checks using `has_table_privilege` for exact authenticated CRUD, absence of authenticated non-CRUD privileges, and absence of all checked table privileges for `anon`. Remaining inherited access causes an exception instead of silent success.
- Retains preflight guards for exact table inventory, ordinary/partitioned relation handling, child relations, ownership, direct grant options, and group-role ACL paths.
- Contains no `ALTER DEFAULT PRIVILEGES` statement and does not inspect `pg_default_acl`.

Roles affected by direct statements are `PUBLIC`, `anon`, and `authenticated`. There are **no direct ACL statements** for `postgres`, `supabase_admin`, or `service_role`. In particular, existing `service_role` privileges are left as-is. The service-only `account_deletion_operations` table is excluded from the target list and has no statement reference in the migration. RLS, policies, functions, triggers, Storage, and data are unchanged.

No broad default-privilege changes remain. This revision does not set defaults for the `public` schema or for future tables created by `postgres` or `supabase_admin`. Each future application-table migration must declare its own grants.

## Contract test changes

Updated the existing `forward privilege hardening preserves only intended grants` contract test. It now rejects any default-privilege statement or `pg_default_acl` dependency and continues to assert the 20-table set, exact CRUD exceptions, non-CRUD revocations, effective postconditions, inherited ACL checks, and exclusion of service-role/account-deletion ACL changes. No new test harness was introduced.

## Checks and results

- PowerShell static source assertions: **9/9 passed**. Checked the exact 20 preflight targets; absence of `ALTER DEFAULT PRIVILEGES` and `pg_default_acl`; no account-deletion object reference; no service-role ACL statement; all three explicit no-DELETE revokes; effective authenticated postcondition; and corresponding contract-test assertions.
- `git diff --check`: **passed, exit code 0**. Git emitted only existing LF-to-CRLF working-copy notices.
- `dart format --output=none --set-exit-if-changed test/contracts/supabase_schema_contract_test.dart`: emitted no output for approximately 50 seconds; process inspection showed no visible Dart/Flutter process; interrupted with Ctrl+C, **exit code 1**. Formatting is unverified.
- `flutter test --concurrency=1 test/contracts/supabase_schema_contract_test.dart`: emitted no output for approximately 30 seconds; process inspection showed no visible Dart/Flutter process; interrupted with Ctrl+C, **exit code 1**. Focused test is unverified.
- `flutter analyze`: emitted no output for approximately 30 seconds; process inspection showed no visible Dart/Flutter process; interrupted with Ctrl+C, **exit code 1**. Analysis is unverified.
- No PostgreSQL-compatible runtime or SQL parser was invoked. No SQL was executed.

The Dart/Flutter commands remain blocked by the previously observed local CLI startup stall; this run did not establish its underlying cause. Their results are not represented as passes.

## Files changed

- `supabase/migrations/202612140016_authenticated_table_privilege_hardening.sql`
- `test/contracts/supabase_schema_contract_test.dart`
- `docs/reports/SUPABASE_STAGING_POST_MIGRATION_STRUCTURAL_AUDIT_06.md`
- `docs/reports/SUPABASE_PRIVILEGE_HARDENING_PREPARATION_06_FIX_REPORT.md`
- `docs/reports/SUPABASE_PRIVILEGE_HARDENING_FINAL_VERIFICATION_REPORT_06.md`
- `DEVELOPMENT_LOG.md`
- `docs/reports/2026-12-14-prompt-06-migration-016-revision-report.md`

## Remaining risks and readiness

This is static source review only. Migration 016 has not been parsed or executed by PostgreSQL, and no current Staging catalog preflight was run for this revision. PostgreSQL ownership, role membership, group-role inheritance, grant chains, relation descendants, and the PostgreSQL version must be checked before any separately authorized application. The fail-closed postconditions may abort if effective privileges remain through an ACL path outside the targeted direct grants. Flutter formatting, focused tests, and analysis are also unverified due to the CLI stall.

**Recommendation:** Migration 016 is ready for a separate preflight-review prompt, not for deployment authorization. No live database was modified, no migration was applied, and Production was not accessed.
