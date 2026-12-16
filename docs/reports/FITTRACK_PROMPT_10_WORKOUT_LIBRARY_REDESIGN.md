# FitTrack Prompt 10/20 — Workout Library Redesign

**Date:** 2026-12-16  
**Status:** Implemented; automated checks passed. Manual visual review remains outstanding.

## Executive summary

The Exercise Library now has a clearer page heading and search hierarchy, variable-height horizontally scrolling category filters, exercise rows that show the catalog description plus concise metadata, and a more structured exercise-detail header. Empty, error, and loading states use clearer visual treatments; custom-list failures now expose a retry action. The library remains the same Workouts section within the existing five-destination shell.

The implementation preserves the offline built-in catalog, custom exercise source, repository calls, category options/counts, search matching, filter semantics, ordering, details route, and all workout logging/template workflows. No domain models, repository contracts, exercise catalog data, backend configuration, or dependencies changed.

## Initial Library audit

The existing Workouts destination is a stateful `WorkoutsPage` with three internal sections: Library, Log Workout, and Templates. The Library is the default section and its `CustomScrollView` is the page's vertical scrolling surface. The five-tab shell and its navigation were outside scope and remain unchanged.

The built-in catalog is served by `LocalExerciseRepository` from bundled `ExerciseCatalog` data and works offline. Custom exercises are fetched through the existing repository when available. Exercise properties include name, description, instructions, category ID, primary and secondary muscles, equipment, difficulty, type, source, and optional ownership/timestamps. The list previously showed the name and equally styled metadata chips, but omitted the available description. Details already loaded by exercise ID through `ExerciseRepositoryScope` and showed description, muscles, equipment, difficulty, type, and ordered instructions.

Categories are the repository's existing list, with an `All` option and live counts. Search delegates to the existing `filterExercises` implementation, which trims and lowercases the query and matches name, description, primary/secondary muscles, and equipment labels. Category selection and search combine; list order follows repository order. No additional filters are present.

Catalog failure, empty catalog, and no matching results were already distinct states, and catalog failure/no-results already offered retry/reset actions. A custom exercise load error was sanitized but had no direct retry control. The category scroller used a fixed 54 logical-pixel height, which could constrain its chips when text scales. The design system supplies Material 3 theme colors, spacing, typography and `SectionHeader`; no chart or UI dependency was needed.

## Implementation details

### Library structure and controls

- Replaced the plain title with the shared prominent `SectionHeader` and concise browsing context; preserved the stable `exercise_library_heading` key used by the Templates return test.
- Kept the existing built-in/custom inventory summary and Add exercise action.
- Clarified and styled the search field with a label, search affordance, theme-backed fill/outline, and the existing clear action. Query processing is unchanged.
- Removed the category rail's fixed-height wrapper. Existing category chips and counts now determine the rail's height and can scroll horizontally without clipping the page.
- Preserved `FilterChip` selected semantics and the original selected-category behavior.

### Exercise list presentation

- Replaced repetitive icon-led cards with compact, theme-surfaced tappable rows. Names lead, available descriptions are shown with a two-line scan limit, and a trailing affordance communicates the existing detail action.
- Kept category, source, primary-muscle targets, difficulty, and equipment as supporting compact metadata. Bodyweight/no-equipment metadata is retained when the model supplies `Equipment.none`.
- Long names wrap naturally; supporting descriptions truncate only after two lines. Metadata uses wrapping layout at narrow widths and larger text scales.

### Details, states, and responsive behavior

- Preserved the existing details page, route/back behavior, repository lookup, custom ownership controls, description/muscle/equipment/instruction content, and optional-field handling.
- Changed detail difficulty and exercise type from peer tags to clearly labeled theme-backed attribute tiles; category and built-in/custom source remain contextual badges. No instructional or coaching content was added.
- Added a neutral, list-shaped initial loading placeholder with a live-region label. Custom loading progress is labeled for assistive technologies.
- Refined the shared Library empty/error message presentation with a theme-backed icon well, constrained reading width, clear heading, and prominent existing recovery action. Search no-results continues to use its existing specific message and reset behavior. Message states are natural-height slivers in the existing `CustomScrollView`, so they can scroll when a keyboard or short viewport reduces available height.
- Added a Retry action to the sanitized custom-exercise load error. It invokes the existing `_loadCustomExercises` lifecycle; it does not alter the repository or retry semantics.

All component colors derive from active Material 3 theme roles and work in light/dark mode. No nested vertical scroll view was introduced. Interactive rows retain the full InkWell hit area; category chips and search controls retain Material semantics and focus behavior.

## Tests

Updated the existing Workouts Library and detail widget tests to verify:

- Catalog descriptions and supported metadata appear in the corresponding row.
- Existing category options, selection, result ordering, case-insensitive trimmed search, equipment/muscle matching, combined filters, clear/reset, custom exercises, callback navigation, and preserved Library state remain correct.
- Custom source refresh errors expose a retry action that recovers the list.
- Details show labeled type/difficulty attributes, preserve all content and navigation, and remain readable at 320 px with enlarged text.
- Existing light/dark, long-detail, narrow-width, unavailable/retry, manual logging, and template regressions remain covered.

Two test interactions needed viewport-aware updates after adding row descriptions: one search assertion now dismisses the virtual keyboard before examining its result, and the narrow-layout test targets the intended row explicitly instead of assuming it remains in the viewport after a large drag. Exact name/data assertions remain in place.

## Files inspected

- `lib/features/workouts/presentation/workouts_page.dart`
- `lib/features/workouts/presentation/exercise_details_page.dart`
- `lib/features/workouts/presentation/exercise_library_filter.dart`
- `lib/features/workouts/presentation/exercise_category_icons.dart`
- `lib/features/workouts/presentation/exercise_repository_scope.dart`
- `lib/features/workouts/domain/exercise.dart`
- `lib/features/workouts/domain/exercise_category.dart`
- `lib/features/workouts/domain/exercise_repository.dart`
- `lib/features/workouts/data/exercise_catalog.dart`
- `lib/features/workouts/data/exercise_repository.dart`
- `lib/features/workouts/presentation/workout_logging_page.dart`
- `lib/features/workouts/presentation/workout_templates_page.dart`
- `lib/shared/widgets/section_header.dart`
- `lib/shared/widgets/feature_surface.dart`
- `lib/shared/widgets/app_loading_indicator.dart`
- `lib/core/constants/app_spacing.dart`
- `lib/core/theme/app_theme.dart`
- `docs/design/FITTRACK_VISUAL_IDENTITY_AND_DESIGN_SYSTEM.md`
- `test/features/workouts/presentation/workouts_page_test.dart`
- `test/features/workouts/presentation/exercise_details_page_test.dart`
- `test/features/workouts/presentation/workout_templates_page_test.dart`
- `pubspec.yaml`, `pubspec.lock`, and the initial Git working-tree status.

## Files changed

- `lib/features/workouts/presentation/workouts_page.dart`
- `lib/features/workouts/presentation/exercise_details_page.dart`
- `test/features/workouts/presentation/workouts_page_test.dart`
- `test/features/workouts/presentation/exercise_details_page_test.dart`
- `DEVELOPMENT_LOG.md`
- `docs/reports/FITTRACK_PROMPT_10_WORKOUT_LIBRARY_REDESIGN.md`

No exercise models, repository code, catalog entries, backend, migration, dependency, other destination, or navigation files were modified.

## Verification

All commands ran locally in the FitTrack repository. Serial execution was used for tests.

| Command | Result |
| --- | --- |
| `C:\flutter\bin\flutter.bat --suppress-analytics pub get` | Exit 0 — dependencies resolved; no dependency changes were requested. |
| `C:\flutter\bin\flutter.bat --suppress-analytics test --concurrency=1 test\features\workouts\presentation\workouts_page_test.dart test\features\workouts\presentation\exercise_details_page_test.dart` | Exit 0 — 24 tests passed. |
| `C:\flutter\bin\flutter.bat --suppress-analytics test --concurrency=1 test\features\workouts` | Exit 0 — 110 tests passed. |
| `C:\flutter\bin\flutter.bat --suppress-analytics analyze` | Exit 0 — no issues found. |
| `C:\flutter\bin\cache\dart-sdk\bin\dart.exe format --output=none --set-exit-if-changed lib\features\workouts\presentation\workouts_page.dart lib\features\workouts\presentation\exercise_details_page.dart test\features\workouts\presentation\workouts_page_test.dart test\features\workouts\presentation\exercise_details_page_test.dart` | Exit 0 — 4 files, 0 changed. |
| `C:\flutter\bin\flutter.bat --suppress-analytics test --concurrency=1` | Exit 0 — all 807 tests passed. |
| `C:\flutter\bin\flutter.bat --suppress-analytics build web --debug` | Exit 0 — `build/web` generated successfully. Flutter printed Wasm dry-run compatibility warnings in the existing `image` package; they did not block the standard Web debug build. |
| `git diff --check` | Exit 0; no whitespace errors. Git emitted only standard LF-to-CRLF normalization warnings for modified text files. |

During implementation, initial focused runs exposed two test viewport assumptions and an actual empty-state overflow under reduced available height. The tests were corrected to scroll/dismiss the virtual keyboard appropriately; the application overflow was corrected by letting empty/error messages occupy their natural height within the existing outer scroll view. A Workouts integration test also caught the heading key missing after replacing the plain heading with `SectionHeader`; the key was restored. The final focused suite, Workouts suite, analyzer, formatter, and full suite all pass after these corrections.

## Actual visual verification and limitations

No live Chrome or physical-device visual inspection was performed. Automated tests covered dark theme, 320 px width, enlarged text, keyboard-induced available-height behavior, and detail scrolling. The Web debug build confirms compilation but is not a visual review. The user should review the Library list and an exercise detail at mobile, tablet, and desktop widths in both themes before sign-off. Increased text scale was covered at 2x in the narrow tests, but a separate 200% assistive-technology/manual screen-reader review was not performed.

No backend, Supabase, database, Storage, account, migration, or remote operation was performed. The prompt attachment was complete; no prompt text truncation was observed.

## Current-checkout re-verification — 2026-12-16

The existing implementation and tests were inspected again against Prompt 10. The Workouts destination still has its original Library / Log Workout / Templates sections; Library browsing continues to use the same repository, catalog order, category/search filter function, and existing details route. No source or test defect requiring a code change was found.

Fresh verification in this checkout:

| Command | Result |
| --- | --- |
| Sandboxed `C:\flutter\bin\flutter.bat --suppress-analytics pub get` | Stalled without output for about 45 seconds; interrupted (exit 1), unverified. |
| Normal-user `C:\flutter\bin\flutter.bat --suppress-analytics pub get --offline` | Exit 0 — `Got dependencies!`; no dependency constraint changes. |
| `C:\flutter\bin\flutter.bat --suppress-analytics test --concurrency=1 test\features\workouts\presentation\workouts_page_test.dart test\features\workouts\presentation\exercise_details_page_test.dart` | Exit 0 — 24 passed. |
| `C:\flutter\bin\flutter.bat --suppress-analytics test --concurrency=1 test\features\workouts` | Exit 0 — 110 passed. |
| `C:\flutter\bin\flutter.bat --suppress-analytics analyze` | Exit 0 — no issues found. |
| `C:\flutter\bin\cache\dart-sdk\bin\dart.exe format --output=none --set-exit-if-changed lib\features\workouts\presentation\workouts_page.dart lib\features\workouts\presentation\exercise_details_page.dart test\features\workouts\presentation\workouts_page_test.dart test\features\workouts\presentation\exercise_details_page_test.dart` | Exit 0 — 4 files, 0 changed. |
| `C:\flutter\bin\flutter.bat --suppress-analytics test --concurrency=1` | Exit 0 — all 807 passed. |
| `C:\flutter\bin\flutter.bat --suppress-analytics build web --debug` | Exit 0 — Web debug build succeeded in 236.8 seconds. Existing `image` package Wasm dry-run lint warnings were printed; standard Web compilation succeeded. |
| `git diff --check` | Exit 0 — no whitespace errors. Git printed LF-to-CRLF normalization warnings for `pubspec.lock`; the lockfile has no diff and was not changed. |

This re-verification did not perform a live Chrome/device visual review. The Web build is compile verification only; the manual visual checks listed above remain outstanding.
