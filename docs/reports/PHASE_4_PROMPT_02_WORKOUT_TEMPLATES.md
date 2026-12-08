# Phase 4 Prompt 2 — Reusable Workout Templates

## 1. Executive summary

Implemented reusable owner-scoped workout templates using the Phase 4 Prompt 1 models/contracts and existing ExerciseRepository. A Supabase gateway/repository now creates, lists, loads, edits, and deletes templates, validates built-in and authenticated-owner custom exercise references, and injects from the initialized startup client. The existing Workouts destination now has a Library/Templates switch, template list, and editor for exercise selection, sets/reps/kg target weight/notes, ordering, removal, editing, and deletion. Existing five-tab navigation and library state remain intact.

No migration was executed and no live Supabase project was contacted.

### Atomic update correction

The initial Prompt 2 implementation updated template metadata and replaced child exercise rows with separate calls, which could leave a partial edit. This has been corrected in the existing, undeployed migration 004. `fittrack_update_workout_template` now performs owner verification/row locking, metadata and exercise-reference validation, parent update, and child replacement in one PostgreSQL RPC transaction. The gateway and repository issue one call for an edit. PostgreSQL rolls back both metadata and child-row changes if any operation fails. Built-in catalog existence remains checked against the bundled Dart catalog immediately before the RPC; the database additionally validates the built-in source/slug shape and validates custom exercise existence/ownership inside the transaction.

## 2. Existing architecture inspected

- `WorkoutTemplate`, `WorkoutTemplateExercise`, `WorkoutTemplateDraft`, typed workout results/contracts, and `WorkoutRepositoryScope` are under `lib/features/workouts/domain/` and `presentation/`.
- `ExerciseRepository` uses a local built-in catalog plus a session-scoped custom exercise gateway. Built-in IDs are stable slugs. Custom exercises are rows in `custom_exercises` keyed by UUID and `user_id`; there is no common exercise table.
- `FitTrackApp` injects optional repositories/scopes. `main()` creates `SupabaseClient` once through `SupabaseInitializer`; `auth_startup.dart` builds adapters from that initialized client.
- Migration 004 creates parent/child workout tables with owner composite constraints, checks, RLS, timestamps, and `fittrack_set_updated_at()` triggers from migration 001. It follows migrations 001–003.
- The five-tab application shell and `IndexedStack` retain the existing Workouts widget state while its internal view changes.

## 3. Files created and modified

Created:

- `lib/features/workouts/data/workout_template_gateway.dart`
- `lib/features/workouts/data/supabase_workout_template_repository.dart`
- `lib/features/workouts/presentation/workout_templates_page.dart`
- `test/features/workouts/data/supabase_workout_template_repository_test.dart`
- `test/features/workouts/presentation/workout_templates_page_test.dart`
- `docs/reports/PHASE_4_PROMPT_02_WORKOUT_TEMPLATES.md`

Modified:

- `lib/features/workouts/domain/workout_repositories.dart` — added template draft types and repository create/update methods without caller-supplied owner IDs; session/set adapters remain optional/out of scope.
- `lib/features/workouts/data/workout_template_gateway.dart` — added injectable session-scoped gateway and Supabase implementation.
- `lib/features/workouts/presentation/workouts_page.dart` — added internal Library/Templates selector.
- `lib/app/auth_startup.dart`, `lib/main.dart` — compose the template repository only after successful Supabase initialization and inject it with the existing scope.
- `supabase/migrations/202612080004_workout_foundation.sql` — includes atomic template create and child-replacement RPC functions, plus the single atomic template update RPC using `auth.uid()`.
- `test/app/auth_startup_test.dart`, `test/features/workouts/domain/workout_repository_scope_test.dart` — verify real adapter startup and current DI contract.
- `PROJECT_SPEC.md`, `ARCHITECTURE.md`, `IMPLEMENTATION_STATUS.md`, `DEVELOPMENT_LOG.md` — align permanent documentation.

No package dependency was introduced.

## 4. Repository implementation details

`SupabaseWorkoutTemplateRepository` derives `userId` from the gateway’s active Supabase session, validates its UUID format, adds owner predicates through the gateway, and checks that the session remains the same after asynchronous operations. The public contracts accept a name/description/exercise draft and template ID for edits, never an owner ID. Missing template reads return `WorkoutSuccess(null)`; missing update/delete operations become typed `notFound` results.

The repository maps sanitized gateway errors to typed workout failures. It validates the template draft before persistence and returns safe UI messages for authentication, permission/ownership, missing records, validation, conflicts, and availability failures. New template plus exercise rows are created by one database RPC transaction. Editing calls only `fittrack_update_workout_template`; it does not issue independent metadata or child writes. The function locks the caller-owned template, validates metadata and exercise references, updates the parent, then replaces children. These steps share the RPC transaction, so a failure while inserting/reordering children rolls back the metadata update too. The editor keeps entered values after failure for retry.

## 5. Built-in and custom exercise references

Built-in references are validated synchronously against the existing bundled `ExerciseRepository`, requiring a known stable ID. Their source is stored as `built_in`; no fake exercise database table or FK is used.

Custom references require UUID exercise/owner IDs, the reference owner must match the authenticated user, and the repository checks existence through `custom_exercises` scoped to that user before creation/edit. The create/replacement database functions validate custom row existence and matching ownership again within the transaction. Template reads preserve a custom reference if the underlying custom exercise has since been deleted; the editor marks that template read-only rather than silently discarding the missing reference. When custom exercise loading is unavailable, built-in exercises remain selectable.

## 6. UI workflows implemented

- Templates is an internal view in Workouts; the five bottom destinations are unchanged.
- Template list supports loading, empty, failure/retry, create, edit, and confirmed delete states.
- The editor supports a required 1–100 character name, optional description, searchable existing exercise selection, duplicate prevention, and custom/built-in source labels.
- Each exercise has required positive planned sets, optional positive integer target repetitions, optional finite non-negative target kilograms, and optional notes. Values remain canonical kilograms; the field explicitly labels kg.
- Up/down controls reorder entries; remove deletes an entry from the draft. Save persists edits; cancel/back leaves storage unchanged.
- The exercise picker searches names and primary muscles. The existing exercise category filtering remains in the Library view; the selected query/category state is preserved when returning from Templates.
- Layout uses existing Material 3 theme colors, scrollable forms and lists, and supports light/dark themes and narrow test layouts.

## 7. Security and ownership decisions

- No UI method can assign template owner IDs. Ownership is always derived from Supabase `auth.currentUser` through the injected gateway.
- Gateway queries include explicit `owner_user_id` filters in addition to RLS.
- Migration 004 child composite foreign keys tie each exercise row to the parent template and owner. Policies require `auth.uid() = owner_user_id` for every row.
- `fittrack_create_workout_template`, `fittrack_update_workout_template`, and `fittrack_replace_workout_template_exercises` use `auth.uid()` internally, are invoker functions, and are executable only by authenticated users. The update function verifies and locks the owner-scoped parent before writes and reuses child constraints and RLS; a failing statement aborts the whole RPC transaction.
- No service role key, raw database exception, credential, or live project operation is involved.

## 8. Tests and exact results

- `flutter pub get` — completed (`Got dependencies!`; no dependency additions or version upgrades).
- `dart format lib test` — completed; 90 Dart files checked/formatted, latest run changed no Dart files after the UI test fixtures were formatted.
- Focused repository/template UI suite — **17 passed, 0 failed**, including successful atomic edits, foreign-owner rejection, invalid built-in reference rejection, and injected child replacement failure with metadata/child rollback assertions.
- Existing exercise library widget tests — **10 passed, 0 failed**.
- Five-tab shell widget tests — **5 passed, 0 failed**.
- Full `flutter test --concurrency=1` after the atomic update correction — **164 passed, 1 skipped, 0 failed**. The compile-time local Supabase config test skipped because its explicit file defines were not supplied.
- `flutter analyze` — **No issues found**.
- `git diff --check` — **passed**; Git emitted only LF-to-CRLF working-copy advisories, with no whitespace errors.

Coverage includes template create/read/update/delete, owner-scoped gateway arguments, missing/foreign templates, custom ownership/existence, deleted custom references, invalid/duplicate drafts, sanitized errors, startup selection, UI loading/empty/error/retry, adding/editing/removing/reordering, kg target saving, deletion confirmation, failed-save recovery, missing reference protection, theme rendering, and Library filter preservation. The update fake gateway stages the parent and child changes before injecting a replacement failure, then verifies both persisted records match their pre-update values.

## 9. Static analysis, formatting, and diff review

`dart format lib test` completed. `flutter analyze` reported no issues. The initial integration run caught duplicate “Exercise Library” labels and a narrow-layout regression check; the internal section label was shortened to “Library,” and the complete suite then passed. No device build, physical-device verification, or live database test was run.

## 10. Known limitations and remaining work

- Migration 004 remains unapplied; function syntax/behavior, RLS, and policies have not been exercised against a PostgreSQL/Supabase instance.
- `WorkoutSessionRepository` and `WorkoutSetRepository` have contracts only; active workouts, history, and analytics remain out of scope.
- A custom exercise deleted after a template is saved remains as a safe dangling reference. It is preserved and displayed as unavailable; editing is disabled so unrelated data is not lost. The user can delete the template.
- The update RPC’s built-in existence check depends on the repository validating against the bundled catalog before the call because built-ins intentionally have no database table. SQL checks the stable identifier/source shape, while custom existence and owner are rechecked transactionally.

## 11. Live operations

No live Supabase connection was made, no migration was applied, no test account was created, and no workout data was written to a real project. The update RPC exists only in the source migration because migration 004 remains undeployed. Existing authentication, profile, exercise library/details, custom exercise behavior, and five-tab navigation were preserved. No commit was created. Prompt 03 was not started.
