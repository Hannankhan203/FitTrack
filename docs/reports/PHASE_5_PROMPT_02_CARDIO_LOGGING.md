# Phase 5 Prompt 02 — Cardio Activity Logging & Management

## Executive summary

Added a distinct cardio recording and management surface inside the existing
Workouts destination. Users can create and edit manual cardio entries and
delete the latest visible entry after confirmation. The feature uses the
Phase 5 Prompt 01 owner-scoped repository and models; cardio remains separate
from strength workout sessions and does not add a sixth tab.

## UI architecture and navigation

- `WorkoutsPage` now includes a “Cardio activities” action beneath existing
  strength workout actions. It pushes a route and leaves the library widget
  mounted, preserving search/category state when returning.
- `CardioSectionPage` obtains the injected repository, loads only the newest
  record for basic management, and offers Log, Edit, and confirmed Delete
  actions. This is intentionally not a dedicated history browser.
- `CardioActivityFormPage` handles create/edit presentation and validation and
  calls only `CardioActivityRepository`. On successful persistence it returns
  to the cardio section, which refreshes and displays a success message.
- Missing repository, loading, empty, missing-record, load failure, and delete
  failure states are represented in the UI. A delete failure leaves the entry
  visible. Database error text is not shown to the user.
- The five-tab navigation and existing strength workout flows remain intact.

## Form fields and validation

- Activity type uses the existing catalog and persists its stable ID.
- Optional title and notes use existing domain trimming/length rules.
- Date and time pickers default to local now. Future local timestamps are
  rejected on save. Selected values are converted to UTC for the domain draft;
  existing timestamps are converted to local time for editing.
- Duration is entered as integer hours, minutes, and seconds, with minutes and
  seconds limited to 0–59 and total duration required to be positive. It is
  stored as integer seconds without floating-point arithmetic.
- Optional distance is entered in kilometers and stays null when blank. A
  supplied distance must be finite and non-negative.
- Optional manually recorded calories accept whole-number kcal values and
  preserve the distinction between blank/null and entered zero.
- Form submission is guarded against duplicates. A failed create/update keeps
  the current form values for retry. Edit preloads through repository `get`;
  missing or foreign-owner records are not exposed for editing.

## Files created and modified

- Created `lib/features/cardio/presentation/cardio_activity_form_page.dart`.
- Created `lib/features/cardio/presentation/cardio_section_page.dart`.
- Created `test/features/cardio/presentation/cardio_activity_form_page_test.dart`.
- Created `test/features/cardio/presentation/cardio_section_page_test.dart`.
- Created `test/features/cardio/support/fake_cardio_activity_repository.dart`.
- Modified `lib/features/workouts/presentation/workouts_page.dart`.
- Modified `test/features/workouts/presentation/workouts_page_test.dart`.
- Updated `PROJECT_SPEC.md`, `ARCHITECTURE.md`, `IMPLEMENTATION_STATUS.md`, and
  `DEVELOPMENT_LOG.md`.

## Verification

- Focused cardio presentation and scope tests: **13 passed**.
- Focused Workouts entry/navigation/state-retention regression: **1 passed**.
- Full `flutter test --concurrency=1`: **227 passed, 1 skipped**. The skipped
  test requires compile-time local Supabase configuration.
- `dart format` on changed Dart files: **passed**, no further formatting
  changes after the final run.
- `flutter analyze`: **No issues found**.
- `git diff --check`: **passed**, no whitespace errors. Git printed its normal
  LF-to-CRLF working-copy notices for text files.
- `flutter pub get`: dependency resolution downloaded the existing dependency
  set, then Flutter exited non-zero with its Windows plugin symlink-support
  notice. No dependency was added or changed; test and analyzer commands ran.

## Known limitations

- This management page shows only the newest cardio entry. Full history
  browsing, filters, pagination, and older-entry discovery/editing belong to
  Prompt 03.
- Migration `202612080005_cardio_activities.sql` remains source-only. No live
  Supabase project was contacted, no migration was deployed, and no live data
  was created or changed.
- No physical-device verification was performed.

## Preservation and completion

Cardio entries continue to use the existing authenticated repository boundary;
the UI never supplies an owner ID. The feature adds no dependency, automatic
tracking, GPS, wearable integration, or calorie estimation. Existing
authentication, profile, exercise library, strength workouts, history,
analytics, and five-tab shell remain preserved. Phase 5 Prompt 02 is complete;
Prompt 03 has not been started.
