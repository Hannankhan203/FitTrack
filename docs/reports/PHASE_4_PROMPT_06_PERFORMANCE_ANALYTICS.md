# Phase 4 Prompt 06 — Exercise Performance Tracking, Workout Analytics & Charts

**Date:** 2026-12-08  
**Status:** Implemented; migration source only, not deployed.

## 1. Executive summary

Replaced the Progress placeholder with a real, owner-scoped workout analytics
dashboard. It uses existing workout session/exercise/set records, supports 7,
30, 90-day and all-history windows, calculates completed-workout statistics,
shows exercise performance records and Epley estimates, and renders frequency,
volume, category and selected-exercise trend charts. Analytics excludes
abandoned and unfinished sessions. No history table or storage model was
duplicated, no sixth navigation destination was added, and no dependency was
introduced.

## 2. Architecture inspected and reused

Inspected workout domain models and repository contracts, the Supabase session
gateway/repository, exact built-in/custom exercise references, Prompt 05
history and its batch reads, the empty Progress destination, app-shell scopes,
the offline built-in catalog, migration 004 and `pubspec.yaml`. Progress reads
`WorkoutAnalyticsRepository` from the existing `WorkoutRepositories` scope;
production exposes the analytics capability through the existing authenticated
`SupabaseWorkoutSessionRepository`. Existing `WorkoutSession`,
`WorkoutSessionExercise` and `WorkoutSet` instances are used throughout.

## 3. Files created and modified

- Created `lib/features/workouts/domain/workout_analytics.dart` with the pure
  analytics calculator and summary/point/record value types.
- Created `test/features/workouts/domain/workout_analytics_test.dart`.
- Created `test/features/progress/presentation/progress_page_test.dart`.
- Replaced the Progress placeholder in
  `lib/features/progress/presentation/progress_page.dart`.
- Extended `lib/features/workouts/domain/workout_repositories.dart` with the
  analytics read projection/interface and scoped capability getter.
- Extended `lib/features/workouts/data/workout_session_gateway.dart` and
  `lib/features/workouts/data/supabase_workout_session_repositories.dart` with
  one RPC read and sanitized typed mapping.
- Updated source-only `supabase/migrations/202612080004_workout_foundation.sql`
  with `fittrack_workout_analytics`.
- Extended `test/features/workouts/data/supabase_workout_session_repositories_test.dart`
  and adjusted Progress expectations in `test/widget_test.dart`.
- Updated `ARCHITECTURE.md`, `IMPLEMENTATION_STATUS.md`, and
  `DEVELOPMENT_LOG.md`.

## 4. Repository and query design

`WorkoutAnalyticsRepository.analytics({from, through})` accepts only a date
window; callers cannot supply user IDs. The implementation obtains the user
from the authenticated Supabase gateway, checks the session did not change
during the request, validates every mapped record, rejects non-completed
sessions, and maps failures to existing `WorkoutFailureKind` categories.
Built-in category IDs are attached from the local exercise catalog; custom
categories arrive in the query projection. Missing/deleted custom exercises
remain represented by their saved session reference and are displayed as
unavailable.

The migration 004 RPC is `SECURITY INVOKER` with a pinned search path. It checks
`auth.uid()`, filters `owner_user_id` explicitly, selects only completed
sessions in `[p_from, p_through)`, and joins sessions to ordered exercises and
sets in one query. It returns rows over existing records as JSON projections;
it creates no tables. Custom category lookup is owner-scoped. Existing session
owner/start, exercise parent/order, and set parent/set indexes support the
query, so no additional index was justified. RLS remains active. No live SQL,
PostgREST, or RLS operation was performed.

The dashboard starts with the last 30 local calendar days. Range boundaries are
converted to UTC and the end is exclusive; 7/30/90-day windows cover complete
local calendar days including today. All history passes null bounds and is
loaded only after the user chooses that range. The bounded windows keep ordinary
dashboard reads limited; all-history can be sizable for long-lived accounts.

## 5. Metric definitions and formulas

- **Completed workouts:** distinct session IDs with `status = completed` in the
  selected range. Empty workouts still count.
- **Duration:** sum of `completed_at - started_at` for completed sessions with
  valid timestamps. Invalid/missing duration contributes zero and is not
  displayed as a fabricated value in the history screen.
- **Completed sets and repetitions:** sets with `is_completed = true` within
  completed sessions; repetitions are summed from those sets.
- **Weighted volume:** `weight_kg × repetitions` for completed sets with
  positive weight. Zero-weight/bodyweight sets and incomplete sets are
  excluded. The unit is shown as `kg × reps`, not as an invented bodyweight
  load.
- **Average workouts per week:** completed workout count divided by selected
  range weeks. For all history, the denominator is elapsed weeks between the
  first and last completed workout (minimum one week).
- **Exercise frequency:** per-workout entry count grouped by source, stable
  exercise ID and custom owner UUID. Names are never used to merge identities.
- **Category frequency:** exercise entry counts grouped by category when
  available; missing/deleted custom category metadata is omitted from the
  category chart while its exercise/session record remains usable.
- **Exercise performance:** completed-session count, logged sets/repetitions
  from all logged sets in completed sessions, most recent session, heaviest
  completed weighted set, highest repetitions in a completed single set, and
  qualifying Epley trend/best.
- **Estimated 1RM:** `weight_kg × (1 + repetitions / 30)`, only for a completed,
  positive-weight set with 1–12 repetitions. It is labeled an estimate, never a
  tested maximum. Zero-weight/bodyweight and higher-repetition sets do not
  produce estimates.
- **Personal bests:** displayed as best values in the selected date range, with
  each record's date and associated workout. The UI does not claim that a
  record was newly achieved.

## 6. Charts and date-range behavior

The dashboard includes completed workout frequency, weighted training volume,
exercise category distribution, and an estimated-1RM trend for the selected
exercise. Frequency is daily for windows up to 30 days and weekly for longer
windows. Longer weekly series are aggregated/downsampled to at most 600 chart
points while covering the full span. Axis values, date endpoints, units, and
accessible chart summaries are provided. Charts use Flutter `CustomPainter`,
Material `ColorScheme`, and category progress bars; no chart package or other
dependency was added. Layout is scrollable, adapts metric columns to available
width, and supports light/dark themes.

## 7. Ownership, exact identity, and integrity

Ownership is derived from the authenticated Supabase session; the UI never
provides an owner ID. The RPC uses `auth.uid()`, an explicit owner predicate,
and invoker RLS. Calculations include completed sessions only. Built-ins use
stable catalog IDs; custom items use UUID and owner. Similar display names do
not merge. If a custom row is unavailable, the saved exercise reference and
session set values remain; the UI identifies the exercise as unavailable.
Progress is read-only and does not change session, set, template, or history
records.

## 8. Empty, failure, and partial-data handling

No completed rows render a useful empty state. Missing exercise details do not
discard valid session/set metrics. Missing categories do not create a guessed
category. Zero eligible weighted sets produce zero weighted volume and an
explicit no-eligible-1RM message. Invalid or unavailable repository data uses
typed, sanitized messages and Retry; no raw database exception is shown.
Refreshing reruns the same selected range.

## 9. Dependencies and migration

No dependency was added. The existing undeployed migration 004 was updated in
place with one analytics RPC; no new migration number or index was added. It was
not applied and no live Supabase project was contacted.

## 10. Tests and verification

- `flutter pub get` — **completed** during the Prompt 05 workspace setup; no
  dependency changes were made for this prompt.
- Focused calculator, repository, and Progress widget tests — **21 passed**.
- App-shell five-tab widget regression — **5 passed**.
- Full `flutter test` — **197 passed, 1 skipped, 0 failed**. The skipped test
  requires the local Supabase compile-time define file.
- `dart format` on all changed Dart files — **completed; 9 files checked, 0
  changes needed**.
- `flutter analyze` — **No issues found** (ran in 22.6 seconds).
- `git diff --check` — **passed**, with no whitespace errors. Git emitted only
  its standard LF-to-CRLF working-copy warnings for files under Windows.

Tests use fake repositories and local exercise data. The first full-suite
attempt could not write its Dart compiler output because the host C: temp volume
was nearly full; redirecting `TEMP`/`TMP` to the workspace drive allowed the
complete run to pass. No live SQL/RLS, PostgREST, Supabase project, or
physical-device verification was performed.

## 11. Limitations and completion

The dashboard intentionally reads the whole account only when **All history**
is selected; very large accounts could benefit from future server-side daily
aggregates. The migration remains undeployed, so the RPC needs normal reviewed
migration deployment before production analytics can load. No Prompt 07 or
final-phase QA work was started.
