# FitTrack — Prompt 2/2: Independent Migration 016 Preflight Review

**Review date:** 2026-12-14  
**Conclusion:** **READY FOR MANUAL STAGING PREFLIGHT**  
**Deployment approval:** Not granted. Migration 016 remains unapplied; this review did not execute SQL or connect to Supabase.

## Files inspected

- `supabase/migrations/202612140016_authenticated_table_privilege_hardening.sql`
- `supabase/verification/016_staging_privilege_preflight.sql`
- `test/contracts/supabase_schema_contract_test.dart`
- Prior migrations 001–015:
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
- `docs/reports/2026-12-14-prompt-06-migration-016-revision-report.md`

## Independent migration findings

Migration 016's direct ACL statements affect exactly these 20 existing relations in `public`:

`profiles`, `fitness_profiles`, `fitness_targets`, `custom_exercises`, `workout_templates`, `workout_template_exercises`, `workout_sessions`, `workout_session_exercises`, `workout_sets`, `cardio_activities`, `daily_step_records`, `daily_step_goals`, `food_items`, `meal_entries`, `nutrition_daily_goals`, `hydration_entries`, `hydration_daily_goals`, `weight_records`, `weight_goals`, and `progress_photos`.

The per-table grant intent matches migrations 001–013. `authenticated` receives `SELECT`, `INSERT`, and `UPDATE` on all 20; it receives `DELETE` on the other 17. The established no-DELETE exceptions are `nutrition_daily_goals`, `hydration_daily_goals`, and `weight_goals`.

The candidate:

- Revokes `TRUNCATE`, `TRIGGER`, `REFERENCES`, and `MAINTAIN` from `authenticated` on all 20 tables.
- Explicitly revokes `DELETE` on the three no-DELETE tables before granting the allowed CRUD set. This is needed to ensure a previous direct DELETE ACL cannot survive the additive grants.
- Reasserts `PUBLIC` and `anon` table revocation on those 20 relations, consistent with migration 015.
- Checks effective postconditions for authenticated exact CRUD, authenticated absence of the four non-CRUD privileges, and anon absence of all eight checked table privileges. Effective privilege checks also expose privileges inherited through roles and fail closed if they do not match.
- Requires PostgreSQL 17+ because `MAINTAIN` is included in the revoke and effective check.
- Checks all 20 relations exist as ordinary/partitioned tables, rejects descendants requiring separate ACL review, and requires current table ownership or superuser authority before ACL changes.
- Aborts for direct anon/authenticated grant options and relevant inherited group-role ACLs rather than trying to cascade or silently leave access in place.

No default ACL is inspected or changed by the migration. It contains no `ALTER DEFAULT PRIVILEGES`, `pg_default_acl`, `supabase_admin`, or `service_role` ACL statement. `account_deletion_operations` is excluded. Migration 014's service-only ACL remains outside the candidate. Since no service-role ACL statement is present, the migration preserves its direct grants. The explicit `PUBLIC` revocation is consistent with migration 015's existing baseline; it does not revoke direct service-role grants.

No unrelated schema, table, row, RLS policy, function, trigger, index, or Storage object is modified. The statement inventory contains 63 allowed table ACL statements: 20 PUBLIC/anon revokes, 20 authenticated non-CRUD revokes, 3 authenticated DELETE revokes, and 20 authenticated CRUD grants.

## Staging preflight review and corrections

The preflight has nine read-only catalog queries:

1. Server version, current session identity, and expected/observed role inventory.
2. Exact target relation inventory, relation kind, owner, and RLS flags.
3. Recursive child/partition relation paths rooted in the target set.
4. Effective table privileges for `authenticated`, `anon`, and observational `service_role` rows, compared with the intended post-migration contract.
5. Direct ACL entries for the 20 targets, with expected authenticated CRUD distinguished from excess/PUBLIC/anon grants.
6. Role membership paths and immediate privilege-availability observations.
7. Custom table default ACLs across schemas/creator roles, including global and `public` scopes and known empty scopes.
8. Effective access and RLS state for `account_deletion_operations`.
9. Direct ACL entries for `account_deletion_operations`.

Independent review identified and corrected these preflight issues:

- **Obsolete default-ACL blockers:** Query 1 previously treated `postgres` and `supabase_admin` membership/authority as required, and query 7 could classify existing default ACLs as `FAIL`. That reflected the superseded broad-default migration. The revised candidate does not modify defaults, so these are now informational review warnings, not migration blockers. Query 1 distinguishes required `anon`/`authenticated` roles from observed platform roles and states that future-table defaults are not changed.
- **Inheritance query scope:** Query 3's root relation lookup did not constrain the relation to `public`. It now joins `pg_namespace` and restricts roots to `public`, avoiding same-name relations in other schemas being attributed to the application targets.
- **Direct ACL classification:** Query 5 previously marked every direct anon/authenticated grant as a generic warning, including intended authenticated CRUD, and did not label PUBLIC grants as failures. It now passes expected authenticated non-grantable CRUD, fails excess/authenticated grant-option ACLs and any direct PUBLIC/anon ACL, and warns on other-role grants for membership/effective review.
- **Protected account table postconditions:** Query 8 previously displayed the RLS flag but did not fail when RLS was disabled, and treated service-role privileges only as observational warnings. It now fails if `account_deletion_operations` is not RLS-enabled or if `service_role` lacks any checked table privilege, while continuing to fail any effective anon/authenticated access. The expected service-role access is grounded in migration 014's `GRANT ALL`.
- **Missing-role safety in defaults inventory:** Query 7's inherited-role check now resolves anon/authenticated role OIDs through `pg_roles`, so it can return NULL membership results instead of raising an undefined-role error if a required role is missing. Query 1 reports missing required roles as FAIL.
- **Default-ACL CTE source:** Manual statement-by-statement review found `raw_entries` projected columns from `acl_entries` without a `FROM` clause. Added `FROM acl_entries`; the existing contract test now asserts this dependency. Also removed a duplicated `pg_namespace` join alias in query 3 that would have caused a duplicate-alias SQL error.

Query 4 does not invent an expected service-role grant mask for the 20 application tables: it displays those effective privileges as warnings for review. Query 8 checks migration 014's service-role `GRANT ALL` contract on the service-only operation relation and fails if anon/authenticated have effective table privileges there. Missing relations/roles and MAINTAIN on servers below PostgreSQL 17 are labeled NOT VERIFIED where the query cannot establish the check. The artifact uses SELECT/WITH catalog queries only; no mutating functions or session changes are used.

## Contract-test review

The existing schema contract test already asserts all target tables, CRUD exceptions, non-CRUD revokes, no-default strategy, inherited ACL guards, and exclusion of service-role/account-deletion ACL statements. It was extended to check that the candidate has exactly 63 privilege statements and that every GRANT/REVOKE matches one of the four permitted forms. It also now checks the preflight file has exactly nine statements, each beginning with `WITH` or `SELECT`, and contains the target inventory, effective ACL, direct ACL, membership, default-ACL, and account-deletion checks.

## Verification results

- Static PowerShell review of migration target arrays, privilege statement counts/forms, no-default/no-service-role/no-account-deletion mutations, preflight statement type/count, and required catalog sections: **passed**. These checks are source inspection only, not a PostgreSQL parser.
- Final focused PowerShell preflight checks: **6/6 passed** for nine read-only statements, the `acl_entries` source in query 7, warning-only default-ACL classification, public-schema inheritance scoping, service-only relation RLS/service-role checks, and matching contract-test assertions.
- `git diff --check`: **passed, exit code 0**. Git printed only LF-to-CRLF working-copy notices.
- `dart format --output=none --set-exit-if-changed test/contracts/supabase_schema_contract_test.dart`: no output after 30 seconds; process inspection showed no visible Dart/Flutter process; interrupted with Ctrl+C, **exit code 1**. Formatting remains unverified. The final additional preflight assertions were added after this stalled attempt.
- `flutter test --concurrency=1 test/contracts/supabase_schema_contract_test.dart`: no output after 30 seconds; process inspection showed no visible Dart/Flutter process; interrupted with Ctrl+C, **exit code 1**. Focused tests remain unverified. The final additional preflight assertions were added after this stalled attempt.
- One ad hoc PowerShell assertion invocation first returned a false result due to an overly broad scope, and another validation-script invocation had a PowerShell parser error. Both were replaced by the focused checks above, which passed. These were checker-command issues, not SQL execution results.
- PostgreSQL runtime validation, Supabase connections, Staging preflight execution, and migration application: **not performed**.

## Files changed in this review

- `supabase/verification/016_staging_privilege_preflight.sql`
- `test/contracts/supabase_schema_contract_test.dart`
- `DEVELOPMENT_LOG.md`
- `docs/reports/2026-12-14-prompt-06-preflight-review-report.md`

Existing unrelated working-tree changes were preserved.

## Remaining risks and blockers

- The migration and preflight have not been parsed or executed by PostgreSQL. This report establishes static readiness only.
- The focused Flutter contract test and Dart formatting check stalled; their pass status is unknown.
- Before anyone considers applying the migration, run the reviewed read-only preflight manually against the confirmed Staging project only and review every result, including table ownership, partition descendants, direct/effective grants, grant options, memberships, and the default-ACL warnings. Do not target Production.
- A failed migration postcondition should abort the migration transaction, but transaction behavior has not been runtime-validated here.

**Conclusion: READY FOR MANUAL STAGING PREFLIGHT.** This is not approval to apply migration 016. No Supabase connection, SQL execution, remote modification, or Production access occurred.
