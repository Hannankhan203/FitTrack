# Phase 5 Prompt 03 — Cardio History, Filters & Activity Details

## Executive summary

Extended the Phase 5 cardio feature from latest-entry management into a
paginated, filterable history with a dedicated activity details screen. All
presentation reads and writes still go through `CardioActivityRepository`,
which derives owner identity from the authenticated session. The five-tab shell
and strength workout flows are unchanged.

## Implemented features

- Newest-first history pages use the existing `(activity_at, id)` cursor
  ordering and request at most 21 rows to display 20 and detect another page.
- Explicit Load more prevents overlapping requests. Pagination failures keep
  visible records and offer retry. Pull-to-refresh reloads the first page while
  retaining filters.
- Filters combine a catalog activity type with start and end dates. All types
  is the unfiltered value. Date selection rejects an end before the start.
- Selected dates are local calendar dates and are inclusive: local midnight on
  the start date is the inclusive `from`; local midnight after the end date is
  the exclusive `through`. Both are converted to UTC before repository calls.
- Activity-type filtering is part of the repository/gateway query, alongside
  owner and date filters; the UI does not fetch all rows to filter locally.
- History cards show type/title fallback, local date/time, duration, and clear
  “not recorded” values for missing distance/calories. Recorded zero values
  remain visible as zero.
- Activity details show local date/time, type, duration, distance, calories,
  notes, and last-updated date. Missing/inaccessible IDs display a safe return
  action.
- Details opens the existing Prompt 02 form for edits. On success, refreshed
  details are returned to the active history page so the row is replaced and
  re-sorted without losing the user's page position. Confirmed deletion removes
  the row; a failed delete leaves it and its management actions visible.
- Empty, loading, initial error, pagination error, and unavailable states are
  handled. Light/dark themes, narrow layouts, and scrollable details/history
  were covered by widget tests.

## UI, navigation, and security

Cardio remains an action inside Workouts and not a sixth tab. Tapping a history
row opens its details route; returning preserves the mounted history state and
filters. Edit and delete are available for any accessible historical item.

The repository remains the only persistence boundary. The Supabase gateway
applies authenticated owner, activity type, UTC date boundaries, and cursor in
bounded queries; repository decoding and session rechecks remain in place. No
owner ID can be supplied by the UI. No schema or migration change was needed:
the existing `activity_type_id` and owner/date index support the added query.

## Files created and modified

- Created `lib/features/cardio/presentation/cardio_activity_details_page.dart`.
- Created `test/features/cardio/presentation/cardio_activity_details_page_test.dart`.
- Modified `lib/features/cardio/domain/cardio_activity_repository.dart` to
  accept the optional activity-type filter.
- Modified `lib/features/cardio/data/cardio_activity_gateway.dart` and
  `lib/features/cardio/data/supabase_cardio_activity_repository.dart` to apply
  that filter server-side.
- Replaced latest-only UI behavior in
  `lib/features/cardio/presentation/cardio_section_page.dart` with history,
  filters, pagination, and details navigation.
- Modified `test/features/cardio/data/supabase_cardio_activity_repository_test.dart`
  to cover the repository type filter.
- Modified `test/features/cardio/presentation/cardio_repository_scope_test.dart`
  for the extended list contract.
- Expanded `test/features/cardio/presentation/cardio_section_page_test.dart`.
- Updated the test fake in
  `test/features/cardio/support/fake_cardio_activity_repository.dart` and
  repository signature coverage in
  `test/features/cardio/presentation/cardio_repository_scope_test.dart`.
- Updated the Workouts cardio navigation assertion in
  `test/features/workouts/presentation/workouts_page_test.dart`.
- Updated `PROJECT_SPEC.md`, `ARCHITECTURE.md`, `IMPLEMENTATION_STATUS.md`, and
  `DEVELOPMENT_LOG.md`.

## Verification

- Focused test groups passed:
  - Cardio repository ownership, pagination, and type filter: **8 passed**.
  - Cardio model serialization/validation: **8 passed**.
  - History initial loading, paging, refresh, filters, boundaries, navigation,
    and narrow theme: **9 passed**.
  - Details, optional values, missing record, historical edit/delete and retry:
    **8 passed**.
  - Existing Prompt 02 form regressions: **8 passed**.
  - Cardio repository scope: **1 passed**.
  - Workouts entry/navigation and filter-preservation regression: **1 passed**.
- Full coverage: all **34 test files passed**, totaling **241 passed** and **1
  skipped**. The skip is the existing compile-time Supabase configuration test
  that requires local `--dart-define` values.
- The requested single-process `flutter test --concurrency=1` was attempted but
  the Windows Flutter test runner exited between files with a
  `FileSystemException` on temporary `output.dill` (“user-mapped section open”).
  To complete full coverage without changing tests, each test file was run
  sequentially with its own temporary directory; all 34 completed successfully.
- `dart format` on all changed Dart files: **passed**, no changes left to format.
- `flutter analyze`: **No issues found**.
- `git diff --check`: **passed**; line-ending notices were informational.
- `flutter pub get` resolved the existing dependency set. It exits non-zero in
  this Windows environment after reporting that plugin builds require
  symlink support/Developer Mode; no dependency was added or upgraded.

## Known limitations and deferred work

- Cardio analytics and Progress integration remain for Prompt 04.
- Migration `202612080005_cardio_activities.sql` remains source-only. No live
  Supabase project was contacted, no migration was deployed, and no production
  data was read or changed.
- No physical-device verification was performed.

## Completion

The existing Prompt 02 logging form and Workouts entry point remain functional.
Owner scoping, bounded pagination, stable cursor order, and safe failures are
preserved. Prompt 03 is complete; Prompt 04 has not been started.
