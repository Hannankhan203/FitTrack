# Supabase Staging SQL Migration Safety Fix Report — Prompt 03 Correction

**Date:** 2026-12-14

## Findings investigated and root causes

1. Migration 007 put a moving `now()`-based current-date boundary in a table `CHECK`. PostgreSQL CHECK constraints are intended to remain immutable, so this is invalid for the intended time-varying rule.
2. Migration 005 used `bigint` and checked only that cardio `duration_seconds` was positive, while the Dart app correctly capped Web-visible values at JavaScript's exact integer maximum (`2^53-1`). The database could accept values Dart Web JSON could not represent exactly.

## Changes made

- In `202612080007_daily_steps.sql`, made `record_date` a non-null date without a moving CHECK; added `fittrack_validate_daily_step_record_date()` and a `BEFORE INSERT OR UPDATE OF record_date` trigger. It preserves the former server-side allowance through UTC tomorrow and raises a check violation for later dates. Existing client-side future-date validation, indexes, defaults, RLS, grants, and ownership policies remain unchanged.
- In `202612080005_cardio_activities.sql`, retained `bigint` and added named constraint `cardio_activities_duration_seconds_safe_range` from 1 through 9007199254740991. This is the app's exact JS-number transport ceiling, not an arbitrary duration reduction. The Dart model/form already enforce the same maximum; units remain seconds.
- Added assertions to existing `test/contracts/supabase_schema_contract_test.dart`.
- Updated the original audit and its Prompt 03 execution report; updated `DEVELOPMENT_LOG.md`.

## Verification

- Static PowerShell source assertions: **PASS** (6 checks for the removed volatile CHECK, trigger function, event timing, retained UTC-tomorrow boundary, cardio `bigint`, and safe maximum). These inspect text only and do not establish SQL parser/runtime validity.
- `dart format --output=none --set-exit-if-changed test/contracts/supabase_schema_contract_test.dart`: **not verified**, stalled without output and interrupted, exit code 1.
- `flutter test --concurrency=1 test/contracts/supabase_schema_contract_test.dart`: **not verified**, stalled without output and interrupted, exit code 1.
- `flutter analyze`: **not verified**, stalled without output and interrupted, exit code 1.
- `git diff --check`: **PASS**, exit code 0; line-ending warnings only.
- `psql`, `pg_ctl`, and `docker` were unavailable, so PostgreSQL execution was not practical in this environment.

No Supabase connection/CLI, SQL execution, migration application, Edge Function operation, or remote write occurred.

## Files changed by this correction

- `supabase/migrations/202612080007_daily_steps.sql`
- `supabase/migrations/202612080005_cardio_activities.sql`
- `test/contracts/supabase_schema_contract_test.dart`
- `docs/reports/SUPABASE_STAGING_SQL_MIGRATION_SAFETY_AUDIT_03.md`
- `docs/reports/SUPABASE_STAGING_SQL_MIGRATION_SAFETY_AUDIT_PROMPT_03_EXECUTION_REPORT.md`
- `docs/reports/SUPABASE_STAGING_SQL_MIGRATION_SAFETY_FIX_REPORT_03.md`
- `DEVELOPMENT_LOG.md`

## Remaining blockers and next steps

Both original static findings are corrected in source, but the migrations have not been executed by PostgreSQL. The audit is therefore conditionally approved for isolated validation only, not remote deployment. Validate a fresh database migration run in an isolated PostgreSQL-compatible environment, then recheck migration 003 duplicates, migration 013 bucket configuration, and migration 014/Edge Function readiness. Keep account deletion disabled until separately authorized and verified.
