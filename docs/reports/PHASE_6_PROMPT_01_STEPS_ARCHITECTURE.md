# Phase 6 Prompt 01 — Daily Steps Architecture, Models & Database Foundation

**Date:** 2026-12-08  
**Status:** Architecture and source migration implemented. No UI, live database operation, or migration deployment was performed.

## 1. Executive summary

Added the Daily Steps domain, typed repository and gateway boundaries, Supabase implementation, optional repository scope, startup composition, source-only migration 007, and focused model/repository/integration tests. The new feature is isolated under `lib/features/steps/`; existing navigation and feature behavior remain unchanged. No dependency was added.

## 2. Models and validation rules

- `DailyStepRecord` is immutable and validates UUID identity/owner, a date-only calendar value, integer count in `0..2,147,483,647`, known source, and UTC timestamps whose update does not precede creation.
- `DailyStepRecordDraft` does not accept ownership or persistence ID. It validates an integer count in the same non-negative range, a supported source, and rejects local calendar dates after the device's current local date.
- `StepRecordingSource` provides stable IDs for `manual`, `device`, and `health_integration`. Device and health values are future-compatible enum values only; this prompt implements no automatic tracking.
- `StepGoal` is one stable user-owned goal with a positive integer target in `1..100,000` and validated UTC timestamps. `StepGoalDraft` accepts only the target value.
- Date JSON uses `record_date: YYYY-MM-DD`; source JSON uses stable source IDs. Decoders reject malformed dates, unknown sources, non-integer counts, and invalid owner/timestamp values.
- There are no mutable model setters. Updating a record goes through the repository using its existing ID; the database preserves its ID and `created_at`.

## 3. Calendar and timezone strategy

The local date entered by a caller is normalized by copying its local year/month/day components into a UTC-midnight `DateTime` carrier. The carrier is used as a date-only domain value and serialized directly as `YYYY-MM-DD`; it is never converted from local midnight to UTC, avoiding a date shift. PostgreSQL stores the value in a `DATE` column. Parsing accepts only a valid date-only string and returns the same carrier form.

Draft entry rejects future dates according to the device's current local calendar day. Historical dates remain valid. Stored labels are never recalculated when the device timezone changes: a record remains associated with the calendar date on which it was entered. No timezone identifier is persisted. The SQL check permits dates through current UTC date plus one day so a valid local current date from a UTC+14 timezone is not rejected; repository draft validation still disallows a future local date. A change to the user's timezone can change which physical interval they consider “today,” but does not shift existing stored dates.

Each owner can have only one record per `record_date`. `saveForDate` creates an absent date. When the date already exists, callers must supply its current record ID to update; missing/stale identity returns conflict/not-found and does not silently replace the count. A concurrent create is protected by the database unique constraint and maps to a typed conflict.

## 4. Repository architecture

`DailyStepsRepository` provides date lookup, inclusive bounded range reads (newest-first, date cursor exclusive), create, update, explicit date save, delete, goal load, and goal save. Page limits are 1–100. Owner ID is absent from presentation-facing method signatures and is derived from the active authenticated Supabase user. The repository validates returned owner identity and rechecks session identity after each asynchronous gateway request. Failures use typed categories; the gateway maps PostgREST failures to safe categories without exposing raw error text.

`SupabaseDailyStepsGateway` contains Supabase query details; `SupabaseDailyStepsRepository` maps rows to domain models. Range access is one bounded ordered query, so it does not use N+1 reads. The separate goal table has one row per user and is not duplicated in profile or fitness-target data. Delete follows the existing owner-filtered repository conventions and reports missing records safely.

## 5. Supabase schema and security

Created source migration `supabase/migrations/202612080007_daily_steps.sql`, following 001–006 without modifying previous migrations. It defines:

- `daily_step_records`: UUID primary key, `auth.users(id)` owner reference, `DATE` record date, non-negative integer count, source allowlist, UTC timestamps, unique `(owner_user_id, record_date)`, and owner/date/ID descending index.
- `daily_step_goals`: one row per `auth.users(id)` with bounded positive integer target and UTC timestamps; the primary key supports per-user lookup.
- Updated-at triggers via the existing `fittrack_set_updated_at()` function.
- RLS on both tables, authenticated grants, and owner-only `auth.uid()` SELECT/INSERT/UPDATE/DELETE policy predicates.
- Repeatable table/policy/trigger setup where practical, with no changes to prior migration sources.

Migration 007 remains source only. SQL constraints and RLS have not been executed against Supabase.

## 6. Dependency-injection changes

- Added `dailyStepsRepositoryForStartup` to `lib/app/auth_startup.dart`, selecting the Supabase repository only after successful existing initialization and returning null when Supabase is unavailable.
- `main()` passes this optional repository to `FitTrackApp`.
- `FitTrackApp` composes `DailyStepsRepositoryScope` above `MaterialApp`, consistent with cardio and other feature scopes.
- `DailyStepsRepositoryScope.maybeOf` safely returns null when absent. No screen consumes it yet. No navigation destination was added and existing tab behavior was not changed.

## 7. Complete created/modified file list

**Created**

- `docs/reports/PHASE_6_PROMPT_01_STEPS_ARCHITECTURE.md`
- `lib/features/steps/domain/daily_steps_values.dart`
- `lib/features/steps/domain/daily_step_record.dart`
- `lib/features/steps/domain/step_goal.dart`
- `lib/features/steps/domain/daily_steps_repository.dart`
- `lib/features/steps/data/daily_steps_gateway.dart`
- `lib/features/steps/data/supabase_daily_steps_repository.dart`
- `lib/features/steps/presentation/daily_steps_repository_scope.dart`
- `supabase/migrations/202612080007_daily_steps.sql`
- `test/features/steps/domain/daily_steps_models_test.dart`
- `test/features/steps/data/supabase_daily_steps_repository_test.dart`
- `test/features/steps/presentation/daily_steps_repository_scope_test.dart`
- `test/features/steps/support/fake_daily_steps_gateway.dart`

**Modified**

- `ARCHITECTURE.md`
- `DEVELOPMENT_LOG.md`
- `IMPLEMENTATION_STATUS.md`
- `PROJECT_SPEC.md`
- `lib/app/auth_startup.dart`
- `lib/app/fit_track_app.dart`
- `lib/main.dart`
- `test/app/auth_startup_test.dart`

## 8. Focused and full test results

Focused command:

```text
flutter test --concurrency=1 test/features/steps/domain/daily_steps_models_test.dart test/features/steps/data/supabase_daily_steps_repository_test.dart test/features/steps/presentation/daily_steps_repository_scope_test.dart test/app/auth_startup_test.dart
```

**Result:** Passed — 20 tests.

Full command:

```text
flutter test --concurrency=1
```

**Result:** Passed — 267 tests passed and one compile-time local Supabase configuration test was skipped as designed because local config defines were not passed. The Windows `output.dill` lock did not recur. Existing cardio, workout, five-tab navigation, profile, auth, exercise, and nutrition/shell tests ran in this full suite.

## 9. Formatting, analyzer, dependency, and diff-check results

- `dart format` on changed Daily Steps, startup, composition, and test Dart files: passed; the final formatting pass reported 0 remaining changes.
- `flutter analyze`: **No issues found**.
- `git diff --check`: passed; only informational LF-to-CRLF working-copy notices were emitted.
- `flutter pub get`: passed; existing dependencies resolved and no dependency was added or upgraded. Pub noted five newer versions incompatible with current constraints.

## 10. Known limitations and deferred work

- No recording, goal management UI, history UI, progress indicators, charts, automatic pedometer, health integration, background tracking, or notifications were implemented.
- Source values for device and health integrations do not mean those sources are currently collected.
- Migration 007, RLS behavior, date checks, timestamp trigger behavior, and repository calls have not been verified against a live Supabase project.
- No physical-device verification or production data operation occurred.
- The database date upper-bound allows one UTC-day lookahead to accommodate UTC+14 local dates. Draft validation is the stricter local-date guard; direct non-client SQL writes rely on the documented database limit rather than a persisted per-user timezone.

## 11. Live Supabase confirmation

No live Supabase operations were performed. Migration 007 was not deployed or executed; no project settings, records, or production data were changed. No Git commit was created.
