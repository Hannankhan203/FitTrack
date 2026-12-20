# FitTrack Repair 1/10 — Active Workout Dialog Layout

**Date:** 2026-12-20  
**Status:** Implemented and verified locally; no commit created.

## Root cause

The Active Workout set-editor `AlertDialog` embeds the shared `WorkoutLoadFields` widget. Its mass-load unit/basis controls used a `LayoutBuilder` to switch between a horizontal row and a stacked layout at 340 logical pixels. `AlertDialog` measures its content intrinsically, and `LayoutBuilder` cannot provide intrinsic dimensions. Flutter therefore raised `LayoutBuilder does not support returning intrinsic dimensions`, followed by layout and text-input errors in the dialog tests.

## Implementation

- Added an optional `stackMassFields` layout override to `WorkoutLoadFields`.
- When the override is absent, as in the template editor, the widget keeps its existing constraint-based `LayoutBuilder` and 340 px responsive breakpoint.
- The Active Workout dialog computes its available content width from the viewport and standard `AlertDialog` width, inset, and content-padding constraints, then supplies the stacked/row choice. The dialog no longer builds a `LayoutBuilder` descendant.
- The unit and basis controls continue to use the same widgets, keys, labels, semantics, callbacks, and validation; only their responsive arrangement is selected by the dialog caller.
- Added a widget test at a 320 px viewport that opens the set editor, verifies unit and basis fields stack vertically, and asserts no Flutter exception.

## Files changed for this repair

- `lib/features/workouts/presentation/active_workout_page.dart` — passes the dialog-specific responsive layout choice to the shared field widget. A pre-existing local formatting change in this file was preserved.
- `lib/features/workouts/presentation/workout_load_input.dart` — supports the optional layout choice while preserving constraint-driven behavior for other callers. Existing local changes were retained.
- `test/features/workouts/presentation/active_workout_page_test.dart` — adds the narrow-dialog regression test.
- `DEVELOPMENT_LOG.md` — records this implementation and verification.
- `docs/reports/FITTRACK_ACTIVE_WORKOUT_DIALOG_LAYOUT_FIX_REPORT.md` — this report.

Other pre-existing worktree modifications were not changed.

## Verification

| Check | Command | Result |
|---|---|---|
| Active Workout tests | `C:\flutter\bin\flutter.bat test test\features\workouts\presentation\active_workout_page_test.dart` | **Passed: 16/16.** All 14 tests that had failed in the audited run now pass; the pre-existing passing test and the added narrow-dialog regression also pass. |
| Analyzer | `C:\flutter\bin\flutter.bat analyze` | **Passed: No issues found.** |
| Diff whitespace | `git diff --check` on the three changed Dart files | **Passed.** |

The full project test suite and platform builds were not run. No dependency, database, migration, authentication, or platform configuration was changed.

## Remaining blockers

None for the requested Active Workout test file or analyzer check. The full repository test suite remains unverified.
