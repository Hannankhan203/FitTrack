# Phase 4 Prompt 05 — Workout History & Session Details

**Date:** 2026-12-08  
**Status:** Implemented; migration source only, not deployed.

## 1. Executive summary

Added an owner-scoped workout history inside the existing Workouts destination,
with completed and abandoned filters, optional date range, bounded newest-first
pages, refresh/retry states, and read-only historical details. Session exercises
and sets are batch-loaded for list pages. Details show the saved plan, actual
sets, session/exercise/set notes, totals, and prior completed performance for
the exact exercise identity. No second workout-history table or model was
introduced.

## 2. Existing architecture inspected

The implementation reuses `WorkoutSession`, `WorkoutSessionExercise`,
`WorkoutSet`, existing session/set repository adapters, `WorkoutSessionGateway`,
`WorkoutRepositoryScope`, `ExerciseRepository`, the offline built-in catalog,
and migration `202612080004_workout_foundation.sql`. Existing active sessions
remain accessible through the Start/Resume workflow and are omitted from
history.

## 3. Files created and modified

- Created `lib/features/workouts/presentation/workout_history_page.dart`.
- Modified workout domain repository contracts and session serialization to
  support abandonment timestamps.
- Modified the Supabase gateway and session/set repositories to implement
  history, batch children/sets, and previous-performance reads.
- Modified `workouts_page.dart` to push History from the current Workouts tab.
- Modified migration 004 source with abandonment timestamps, supporting
  indexes, and the exact-identity prior-performance RPC.
- Extended workout repository and active-workout presentation tests.
- Updated `ARCHITECTURE.md`, `IMPLEMENTATION_STATUS.md`, and
  `DEVELOPMENT_LOG.md`.

## 4. History repository implementation

`WorkoutHistoryRepository` is an extension interface implemented by the
existing `SupabaseWorkoutSessionRepository`. `history()` derives the user from
the gateway's authenticated session, enforces an allowed terminal status,
limits page size to 1–100 (the UI requests 20), filters dates, and rejects a
foreign-user pagination cursor. The Supabase query explicitly filters
`owner_user_id`, excludes `unfinished`, orders by `started_at DESC, id DESC`,
and uses a stable keyset cursor. The repository verifies response ownership,
status, and order. Missing history returns an empty successful list.

Exercises for the page are selected with one owner-filtered `IN(session_id)`
query. Sets are selected with one owner-filtered `IN(session_exercise_id)` query.
The existing per-exercise set read remains available for compatibility where a
batch extension is not supplied. Typed failure categories and sanitized
messages are preserved.

## 5. History UI behavior

History opens as a pushed route in Workouts; the five-tab navigation is
unchanged. It defaults to completed workouts and can switch to abandoned,
select a date range, clear dates, refresh, or request the next 20 older records.
Rows include name, date, start/end labels, status, exercise count, completed
set count, total logged repetitions, and duration when timestamps permit it.
Empty filter results have a filter-specific message. Errors offer retry.

## 6. Session details

Selecting a row opens a separate scrollable, read-only route with its own back
bar. It reloads the owned session, ordered exercises, and sets from repositories.
The overview displays status, date, start/completion/abandon time, duration,
exercise/set/repetition totals, and workout notes. Exercise sections show
saved order, category and primary muscles when a catalog entry is available,
planned sets/targets, actual set number, canonical kg weight, repetitions,
completion state, set notes, and exercise notes. No history view calls active
session mutation methods.

Built-in display details are resolved locally. Custom details are read from the
current user's custom exercise repository. If the custom exercise was removed,
the page identifies the unavailable reference and still displays its saved
session plan, set rows, and notes; it does not discard or rewrite history.

## 7. Previous performance comparison

Migration 004 defines `fittrack_previous_workout_performance(uuid)`, a
security-invoker RPC that verifies `auth.uid()` owns a terminal source session.
For each source-session exercise, it finds the latest earlier **completed**
session with equal `exercise_source`, `exercise_id`, and
`exercise_owner_id IS NOT DISTINCT FROM` the current owner reference. This uses
exercise row identity, not display names. Previous sets are batch-loaded, shown
in kg/repetitions, and paired with their workout date/name. The UI explicitly
does not infer improvement. With no matching prior completed session, it shows
that no earlier performance exists.

## 8. Data integrity, ownership, and database decisions

The authenticated session supplies ownership; callers cannot pass an owner ID.
Reads include explicit owner predicates and RLS remains in force. The active
session and child-write policies are unchanged. Historical screens expose no
edits, adds, deletes, reorder, status changes, or timestamp writes.

Migration 004 now stores `abandoned_at` separately from `completed_at`; the
session lifecycle trigger and finish RPC set only the applicable terminal
timestamp. This allows accurate duration for new abandoned records. Existing
performance and owner/start indexes were extended for the matching and stable
page-order queries. The migration source was updated in place because it has
not been deployed; no additional/conflicting migration was created.

## 9. Query efficiency and limitations

A 20-session page uses one history read, one batch exercise read, and one batch
set read. Each detail view uses a session read, one exercise read, one batch
current-set read, one prior-performance RPC, and at most one batch prior-set
read, plus a custom-exercise read only when needed. This avoids one query per
set/exercise in the normal Supabase implementation. The local fake gateway
tests verify contract behavior; actual SQL execution, deployed RLS, and
PostgREST cursor/RPC semantics require applying and exercising migration 004
through the project's database workflow.

Older pre-migration abandoned sessions would not have an abandonment timestamp;
the UI safely displays duration unavailable if the timestamp is absent. No
physical-device test was run.

## 10. Verification and exact results

- `flutter pub get` — **completed**, `Got dependencies!`; no dependency changes.
- Focused repository and active/history UI tests — **19 passed**.
- Full `flutter test` — **186 passed, 1 skipped**. The skipped existing
  compile-time configuration test requires running with the local Supabase
  define file. Authentication, profile, exercise, templates, active sessions,
  and history tests all passed.
- `dart format` on all 8 changed Dart files — completed; **0 files changed** on
  the final formatting check.
- `flutter analyze` — **No issues found**.
- `git diff --check` — **passed**.

Flutter package resolution completed with `Got dependencies!` and no dependency
changes. Flutter also noted that plugin symlink support is disabled in this
Windows environment; this did not prevent analysis or tests.

Flutter SDK metadata writes required the approved SDK execution environment. No
live Supabase project was contacted and no migration was applied.

## 11. Completion

Prompt 05 history and read-only details are implemented without starting Prompt
06. Existing active-workout/template/authentication/profile flows remain covered
by the full test suite. Migration 004 remains undeployed.
