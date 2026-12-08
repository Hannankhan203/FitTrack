# Phase 3 Prompt 03 — Exercise Details & Instructions

## Executive summary

Selecting a built-in exercise in Workouts now opens its full available catalog details in a scrollable page. The page loads by exercise ID through the existing `ExerciseRepository` contract and displays existing model values without duplicating catalog content. Built-in lookups remain local and available offline. Back navigation pops the detail route and reveals the still-mounted Workouts tab with its search and category filters intact.

## Files created and modified

- Created `lib/features/workouts/presentation/exercise_details_page.dart` for repository-backed loading, safe empty/error states, and detail presentation.
- Modified `lib/app/presentation/app_shell.dart` to pass the selection callback and push the details route without adding a tab.
- Modified `lib/features/workouts/presentation/workouts_page.dart` to describe the callback’s now-active behavior and remove stale “coming soon” wording.
- Created `test/features/workouts/presentation/exercise_details_page_test.dart`.
- Updated `ARCHITECTURE.md`, `PROJECT_SPEC.md`, and `IMPLEMENTATION_STATUS.md`.
- Added this report and a dated entry to `DEVELOPMENT_LOG.md`.

## Navigation implementation

`AppShell` pushes `ExerciseDetailsPage` with the selected exercise's ID using the existing Navigator. Its underlying `IndexedStack` remains mounted while the route is on top. Popping with the app bar back action or Android system back therefore returns to the same Workouts state. The existing five navigation destinations and their order are unchanged.

## Exercise detail sections

The page retrieves its record using `ExerciseRepositoryScope` and `getExerciseById`. It shows the exercise name, category, description, primary muscles, secondary muscles, equipment, difficulty, exercise type, and instructions. Equipment has readable labels and icons; absent or exclusively `none` equipment is shown as “No equipment required.” Missing categories and records have safe empty states. Repository failure categories are translated into user-facing copy without raw database/SDK errors.

## Instruction rendering behavior

Each element in the existing `instructions` list is displayed once as a numbered step in its original order. The `Exercise` model has no distinct form/safety guidance field; the bundled catalog includes guidance text among its existing instructions. That guidance is not fabricated or repeated in a separate section. Long content uses a scrolling page with no fixed-height detail region.

## Accessibility and responsive design

The page uses Material 3 theme colors and typography, a constrained readable width, a semantic category icon label, equipment icons paired with readable chip labels, clear section titles, and numbered steps with readable line spacing. The scroll view handles smaller screens and longer instructions in light and dark themes.

## Tests and verification

- Focused: `flutter test --concurrency=1 test/features/workouts/presentation/exercise_details_page_test.dart` — passed, 6 tests.
- Full suite: `flutter test --concurrency=1` — passed, 133 tests; 1 compile-time Supabase-config test was skipped as designed because its config define was not supplied.
- Analyzer: `flutter analyze` — no issues found.
- Formatting: `dart format lib test` — completed, 0 files changed.
- Diff whitespace: `git diff --check` — passed.

Tests verify offline built-in retrieval and display; separate muscle groups; equipment, difficulty, and type; numbered ordering; library card navigation; query/category preservation on back; missing and malformed IDs; retryable sanitized failure; long-instruction scrolling; and light/dark rendering.

## Known limitations

The current domain model stores form/safety wording within the instruction sequence rather than as a separate field, so presentation follows that existing structure. No custom exercise creation, performance tracking, live Supabase operation, migration deployment, or physical-device verification was performed.

## Preservation confirmation

The five-tab shell, authentication/session behavior, existing exercise catalog and repository patterns, and unrelated profile features were preserved. No migration was deployed and no Git commit was created.
