# Phase 6 Prompt 04 — Daily Steps Final QA

**Date:** 2026-12-08  
**Status:** Phase 6 implementation complete; external database and device verification remain outstanding.

## Final feature overview

Daily Steps is available from Home without changing the five-tab shell. A signed-in user can view today's saved count, manually record or edit today's or a prior date's count (including zero), define an optional daily goal, browse history, inspect/edit/delete a saved record, and view daily-step analytics in Progress. All feature reads and writes use the authenticated repository boundary. No device or health-platform data is collected.

## Architecture and data flow

1. App startup creates `SupabaseDailyStepsGateway` and `SupabaseDailyStepsRepository` from the existing initialized Supabase client and exposes the optional repository through `DailyStepsRepositoryScope`.
2. The Home action opens `DailyStepsPage`, which requests today's row and the user's optional goal. It preserves the distinction between a missing row and a saved zero.
3. The record form validates a whole-number count against PostgreSQL's signed `integer` maximum and calls `saveForDate`. A new date creates; editing requires the existing row ID and loaded `updated_at` version.
4. Goal management creates or updates one owner-scoped positive integer target. No target is preselected.
5. History reads newest-first pages of 30 through inclusive date bounds and an exclusive `beforeDate` cursor. The detail route offers existing-record edit and confirmed delete.
6. Progress uses the existing shared range selector. Step totals, recorded-day count, average, highest record/date, and goal-achievement count are aggregated as sequential pages of 100 for all history; no unbounded list request is used.

The repository derives owner ID from the Supabase session, applies explicit owner filters in the gateway, rejects a session change during an async operation, and validates returned ownership. The client does not supply a trusted owner ID to a repository method. Typed failures are converted to safe user-facing messages; database/network exception text is not displayed.

## Database and security source review

Reviewed `supabase/migrations/202612080007_daily_steps.sql` against the models and repository:

- `daily_step_records.id` is a generated UUID primary key; `owner_user_id` references `auth.users(id)` with cascade deletion.
- `unique (owner_user_id, record_date)` enforces one row per owner's calendar date. The owner/date descending index supports owner-scoped range reads and cursor ordering.
- PostgreSQL `integer` plus `step_count >= 0` allows 0 through 2,147,483,647, matching `maxStepCount` in Dart.
- `recording_source` is restricted to `manual`, `device`, or `health_integration`; the current UI writes `manual` only.
- `daily_step_goals.user_id` is a UUID primary/foreign key, enforcing one goal per user. `daily_target` is constrained to 1–100,000, matching `maxDailyStepGoal`.
- The record date upper bound is UTC calendar date plus one day. This admits a current local calendar date in UTC+14 while the app validates future dates against the user's local date. PostgreSQL `DATE` stores a date without a timezone.
- Both tables enable RLS, revoke `public`/`anon` privileges, grant table actions only to `authenticated`, and apply owner-only policies whose `USING` and `WITH CHECK` compare `auth.uid()` with the row owner.
- Both tables use the shared `fittrack_set_updated_at()` trigger. The repository uses the returned `updated_at` for conditional record edits/deletes.

The SQL is internally consistent with the Dart contract by source review. It has **not** been deployed or executed. RLS and trigger behavior have not been tested against a live PostgreSQL/Supabase instance.

## Date-only, timezone, and analytics audit

The app copies displayed calendar components into a UTC-midnight carrier and serializes exactly `YYYY-MM-DD`; it does not convert a local date through UTC and thereby shift the day. Existing records are formatted by their year/month/day components. This is compatible with the migration's PostgreSQL `DATE` field and UTC+14 next-day allowance.

The audit found that Dart constructors remap years 0000–0099 to 1900–1999. The all-history bounds had used `DateTime.utc(1, 1, 1)`, which therefore started at 1901 and could exclude earlier stored dates. The fix adds a date-only construction path anchored at year 0100 and uses the resulting year-0001 bound in history and Progress. Tests verify a leap date in year 0004, reject an invalid early-year date, and assert both all-history query paths begin at 0001-01-01.

Range totals include only stored records in inclusive bounds. A saved zero increments recorded-day count and participates in the average; a missing date contributes nothing. Goal achievement counts only recorded days meeting the goal. Highest-record ties retain the first (newest-first) record from the repository pages. Counts and goals are integer-bounded; the maximum possible accumulated count across the supported 0001–9999 date range is below the exact-integer limit for Dart's web number representation.

## Concurrency, pagination, and UI audit

- Duplicate form submissions are guarded while saving; `saveForDate`'s read-before-write is protected by the unique owner/date constraint, with duplicate races mapped to a typed conflict.
- Existing record updates include both row identity and expected `updated_at`; delete includes owner, ID, and expected timestamp. A stale edit cannot update a newer row, and a stale delete cannot remove it. Concurrent deletion and version conflict produce a safe refresh path.
- Repository session ownership is checked before and after asynchronous gateway work. A result from a request that crosses an auth change is rejected.
- History uses an exclusive date cursor, verifies forward progress, deduplicates record IDs defensively, blocks overlapping load-more requests, and invalidates stale range responses. All page sizes are bounded. Source filtering is applied to fetched pages because the current repository API has no source parameter.
- Progress processes all-history pages sequentially and merges summary values rather than retaining the historical record list. Empty history, no goal, unavailable goal, and saved zero states are distinct.
- The Home shortcut does not add a navigation destination. Targeted five-tab, strength, and cardio regressions passed. Existing theme and narrow-layout tests passed.

## Files changed during this prompt

Modified implementation:

- `lib/features/steps/domain/daily_steps_values.dart` — added correct date-only construction and year-0001 lower bound.
- `lib/features/steps/presentation/daily_steps_history_page.dart` — all-history request now starts at the actual earliest supported date.
- `lib/features/progress/presentation/progress_page.dart` — all-history step analytics now uses the same correct lower bound.

Modified tests:

- `test/features/steps/domain/daily_steps_models_test.dart` — early-year date-only round-trip and invalid leap date.
- `test/features/steps/presentation/daily_steps_history_page_test.dart` — earliest bound assertion for history.
- `test/features/progress/presentation/steps_progress_test.dart` — earliest bound assertion for Progress.

Modified permanent documentation:

- `PROJECT_SPEC.md`
- `ARCHITECTURE.md`
- `IMPLEMENTATION_STATUS.md`
- `DEVELOPMENT_LOG.md`

Created:

- `docs/reports/PHASE_6_PROMPT_04_DAILY_STEPS_FINAL_QA.md`

No files were removed during this prompt. No migration source was modified; migration 007 remains source-only.

## Verification

- Focused Daily Steps and Progress tests: **69 passed**.
- Full `flutter test --concurrency=1`: **311 passed, 1 skipped; all other tests passed**. The skipped test is the existing compile-time Supabase configuration test, which requires `config/supabase.local.json` defines.
- `flutter analyze`: **No issues found**.
- `dart format` over all six changed Dart source/test paths: **completed; final check reported 0 files changed**.
- `git diff --check`: **passed** (no whitespace errors; Git may display line-ending normalization notices on Windows).
- No `flutter pub get` was needed; no dependencies changed.

## Remaining limitations and verification distinction

- Migration 007 was reviewed from source only. No live Supabase connection, migration execution, RLS probe, account operation, or user-data operation occurred.
- No physical-device or platform build verification was performed.
- Automatic pedometer, health-platform integration, and background collection remain unimplemented by design.
- Migration deployment and live RLS/database behavior must be reviewed and verified in the deployment environment separately.

Phase 6 is complete at the implementation and automated-test level. No subsequent phase was started.
