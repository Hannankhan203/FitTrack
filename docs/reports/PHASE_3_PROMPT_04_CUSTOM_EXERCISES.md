# Phase 3 Prompt 04 — Custom Exercise Creation & Management

## Executive summary

Added owner-scoped custom exercise creation, listing, editing, and deletion. Custom records appear alongside the 54 offline built-ins in the Workouts library and participate in search/category filters and counts. The existing details page is reused and offers edit/delete only for a custom exercise whose owner matches the active authenticated UUID. Built-in catalog entries remain unchanged and immutable.

## Files created and modified

- Modified `lib/features/workouts/domain/exercise_repository.dart` with `ExerciseDraft`, custom CRUD contracts, and typed duplicate-name failure.
- Modified `lib/features/workouts/data/custom_exercise_gateway.dart` with owner-scoped insert/update/delete and sanitized PostgREST error mapping.
- Modified `lib/features/workouts/data/exercise_repository.dart` with session-derived IDs, ownership checks/rechecks, row/model mapping, input validation, duplicate checks, and CRUD result handling.
- Created `lib/features/workouts/presentation/exercise_form_page.dart` for create/edit forms.
- Modified `lib/features/workouts/presentation/workouts_page.dart` to load and combine custom entries, expose Add, show source labels and counts, filter across both sets, refresh after routes, and report offline/unavailable states.
- Modified `lib/features/workouts/presentation/exercise_details_page.dart` to expose guarded edit/delete actions and confirm deletion.
- Modified `lib/app/presentation/app_shell.dart` to await detail navigation so Workouts refreshes custom data on return.
- Added `supabase/migrations/202612080003_custom_exercise_unique_names.sql` for race-safe per-owner name uniqueness. It is source-only and was not deployed.
- Updated tests in `test/features/workouts/data/exercise_repository_test.dart`, `test/features/workouts/presentation/exercise_details_page_test.dart`, and `test/features/workouts/presentation/workouts_page_test.dart`.
- Created `test/features/workouts/presentation/exercise_form_page_test.dart`.
- Updated `ARCHITECTURE.md`, `PROJECT_SPEC.md`, `IMPLEMENTATION_STATUS.md`, and `DEVELOPMENT_LOG.md`.

## Custom exercise workflow

The Add exercise action opens a scrollable form. It accepts a name, one of the repository's existing categories, description, line-separated instructions, comma-separated primary/secondary muscles, equipment chips, difficulty, and exercise type. Editing uses the same form populated from the selected custom model. On successful create/edit, the form returns and Workouts reloads custom rows; returning from details also reloads them, covering deletion. The shell's `IndexedStack` preserves the current search and category state during these routes.

The library reports built-in and custom counts separately, identifies custom cards, and computes result counts/category counts from both sets. Existing filtering already searches names, descriptions, primary/secondary muscles, and equipment, so custom entries use the same function. If custom persistence is unavailable, built-ins remain usable and the library/form explains the authenticated Supabase requirement. No local-only success is reported.

## Validation rules

- Name is required, trimmed, and limited to 1–100 characters.
- Description is required, trimmed, and limited to 1–600 characters.
- Category must be one of the injected 12 categories.
- Instructions must contain 2–20 non-empty lines, preserving entered order.
- At least one primary muscle is required, with at most 10; secondary muscles are optional. Comma-delimited entries are trimmed and deduplicated.
- Equipment, difficulty, and type use existing enums. Equipment may remain empty for no equipment.
- The repository constructs a validated `Exercise` with `ExerciseSource.custom`, a cryptographically generated UUID v4, and owner from the active session. The UI cannot submit owner IDs.
- Duplicate names are checked case-insensitively within the active user's loaded records; PostgreSQL unique violation `23505` maps to a typed duplicate-name failure.

## Ownership and security behavior

The repository exposes only whether custom management is available and whether a given custom record belongs to the current session. Edit/delete controls require both custom source and matching owner. Form construction also rejects non-owned/built-in records, and repository update/delete repeat the checks independently. The Supabase gateway filters reads by `user_id` and updates/deletes by both `id` and `user_id`; the repository checks for session changes after asynchronous reads and writes. Client checks supplement, never replace, the existing `auth.uid() = user_id` RLS policy. Raw SDK/database exception text is not surfaced.

## Supabase gateway and migration compatibility

The existing `custom_exercises` table is compatible with the exercise payload: it stores `user_id`, not `owner_user_id`, and has no `source` column. The repository maps authenticated owner to `user_id`, omits `source`/`owner_user_id` on writes, and relies on `Exercise.fromJson` to infer custom source from the returned `user_id`. Existing enum/category/array storage names match. Existing timestamps remain trigger-managed.

The original migration's owner/name index was non-unique, which could allow concurrent duplicate creates. Migration `202612080003_custom_exercise_unique_names.sql` adds a unique index on `(user_id, lower(name))`. Neither migration has been run. Before applying the new index to an environment with existing custom data, inspect/resolve same-owner duplicate names; index creation will fail if duplicates remain. No RLS policy was weakened or changed.

## Tests and verification

- `flutter pub get` — completed successfully; no dependencies were added.
- `dart format lib test` — completed; 0 files changed on final run (80 files formatted).
- `flutter analyze` — no issues found.
- Focused suite: `flutter test --concurrency=1 test/features/workouts/data/exercise_repository_test.dart test/features/workouts/presentation/workouts_page_test.dart test/features/workouts/presentation/exercise_details_page_test.dart test/features/workouts/presentation/exercise_form_page_test.dart` — passed, 28 tests.
- Full suite: `flutter test --concurrency=1` — passed, 141 tests; one compile-time Supabase-config test was skipped because its local define file was not passed to the test command.
- `git diff --check` — passed.

Coverage includes valid custom creation and owner assignment, malformed/duplicate-name rejection, owned edit/delete, foreign-owner rejection, built-in immutability, custom detail actions, custom library display/search/category filtering/counts, unavailable-Supabase messaging, required-field validation, failed-save value retention, library state preservation on return, and existing built-in/offline regressions.

## Known limitations

- Live Supabase reads/writes, RLS enforcement, migration execution, and device behavior were not tested. Custom persistence requires the prepared schema migrations and an authenticated available Supabase connection.
- The unique-index migration can be blocked by duplicate names already present for a user and requires cleanup before deployment.
- No custom records are stored offline; failed writes remain visible in the form and require a retry when the connection is available.

## Preservation confirmation

The 54 built-in exercises and their catalog data were not changed. Built-in exercises remain synchronous/offline and cannot be edited or deleted. Authentication behavior, the five-tab shell, theme system, and unrelated features were preserved. No migration was deployed, no credentials were added, and no Git commit was created.
