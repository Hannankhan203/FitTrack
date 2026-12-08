# Phase 4 Prompt 1 — Workout Architecture & Database Foundation

## 1. Executive summary

Added the domain foundation for workout templates, sessions, exercises, and logged sets. Models are immutable and validated, and their JSON shapes match the new SQL columns. The models and repository contracts do not import Supabase. An optional repository bundle can be injected through the app's inherited scope without changing startup behavior. Added the ordered migration source with user ownership, relational constraints, indexes, timestamps, and RLS. No workout UI, live connection, or migration deployment was performed.

## 2. Existing architecture inspected

- `FitTrackApp` injects repositories through optional constructor values and nested inherited scopes.
- The exercise feature is in `lib/features/workouts/`; its domain `ExerciseRepository` is Supabase independent. `LocalExerciseRepository` serves the bundled catalog offline and delegates custom records to an authenticated gateway.
- Built-in exercise IDs are stable slugs; custom exercise IDs and owners are UUIDs. Custom rows are in `public.custom_exercises` with `user_id`; there is no shared exercise table.
- Profile migrations are ordered `202612080001_profile_foundation.sql`, `202612080002_exercise_library.sql`, and `202612080003_custom_exercise_unique_names.sql`. Migration 001 defines `public.fittrack_set_updated_at()`.
- Authentication/session identity is already owned by the auth adapters. Workout domain contracts do not accept caller-provided user identity for reads; implementations must source it from that session.

## 3. Files created and modified

Created:

- `lib/features/workouts/domain/workout_models.dart`
- `lib/features/workouts/domain/workout_repositories.dart`
- `lib/features/workouts/presentation/workout_repository_scope.dart`
- `supabase/migrations/202612080004_workout_foundation.sql`
- `test/features/workouts/domain/workout_models_test.dart`
- `test/features/workouts/domain/workout_repository_scope_test.dart`
- `docs/reports/PHASE_4_PROMPT_01_WORKOUT_ARCHITECTURE.md`

Modified:

- `lib/app/fit_track_app.dart` — accepts an optional workout repository bundle and provides it by scope; null preserves current behavior.
- `ARCHITECTURE.md` — documents workout layer and migration boundary.
- `IMPLEMENTATION_STATUS.md` — marks foundation implemented and UI/adapters pending.
- `DEVELOPMENT_LOG.md` — adds dated implementation entry.

No dependency was added. `flutter pub get` did not change dependency versions.

## 4. Models and repository design

Models include `WorkoutTemplate`, `WorkoutTemplateExercise`, `WorkoutSession`, `WorkoutSessionExercise`, `WorkoutSet`, and `WorkoutExerciseReference`. Their JSON methods use SQL-aligned snake_case keys and UTC ISO timestamps. Collections are defensive unmodifiable copies.

Validation covers UUID IDs and owners, nonempty bounded names, positive order/set/repetition numbers, finite non-negative weights, timestamp order, and valid session status/completion timestamp combinations. A completed session must have a completion timestamp; unfinished and abandoned sessions must not. Built-in exercise references require a stable slug and no owner; custom references require UUID exercise and owner IDs.

All workout weights, including template and logged set weights, use canonical kilograms (`target_weight_kg`, `weight_kg`). Display conversion belongs in a future UI/domain presentation helper and must not rewrite the stored physical value.

Repository interfaces separate template CRUD, session lifecycle/history/exercise reads, and set logging/performance queries. Typed results distinguish success (including nullable missing records) from sanitized failure kinds. `WorkoutRepositoryScope` provides optional DI; no production fake or empty-data implementation is supplied.

## 5. Database schema and RLS decisions

Migration `202612080004_workout_foundation.sql` creates:

- `workout_templates`
- `workout_template_exercises`
- `workout_sessions`
- `workout_session_exercises`
- `workout_sets`

Each row has a UUID key and `owner_user_id` FK to `auth.users(id)`. Composite parent FKs include the owner column, preventing a child row from linking to another user's parent. Session templates also use a composite owner FK. Templates and session ownership cascade on account removal; source-template deletion is restricted to retain history. Child rows cascade with their parent. The five tables enable RLS with authenticated owner-only `USING` and `WITH CHECK` policies; anonymous access is revoked and authenticated CRUD is granted.

Exercise references are deliberately polymorphic. Built-ins are bundled in Dart and have no SQL row to reference; custom exercises use UUIDs in `custom_exercises`. The schema stores source and custom owner, constraining custom owner to the workout row owner and validating the respective ID shape. There is no FK to a nonexistent unified exercise table. A future authenticated repository adapter must resolve custom references against `custom_exercises` and handle deletion/references consistently.

Ordering is positive and unique within the template/session parent. Planned sets and repetitions are positive when supplied; weights are non-negative numeric values in kg. Indexes support owner template listing, owner history, ordered children, and exercise performance lookup. Update triggers call the helper from migration 001. The migration uses `IF NOT EXISTS` for tables/indexes and replaces named triggers/policies safely where practical.

## 6. Migration ordering and dependencies

The new migration is numbered `202612080004`, after all current source migrations. It depends on the existing `public.fittrack_set_updated_at()` function from migration 001 and on the owner-verified structure of `custom_exercises` from migration 002 for future adapter checks. The custom-exercise relationship remains polymorphic and is not represented as a false FK. SQL source was reviewed locally only; it was not applied to any database.

## 7. Tests and exact results

- `flutter pub get` — completed successfully (`Got dependencies!`; five packages have newer compatible-constraint alternatives, no upgrades made).
- `dart format lib test` — completed; 85 files formatted/checked, one newly added scope test formatted, no further changes after formatting.
- Focused workout tests (`workout_models_test.dart`, `workout_repository_scope_test.dart`) — **6 passed**.
- Full `flutter test --concurrency=1` — **147 passed, 1 skipped, 0 failed**. The existing compile-time Supabase config test skipped because the local config defines were not supplied.
- `flutter analyze` — **No issues found**.
- `git diff --check` — **passed**; Git emitted only its standard LF-to-CRLF working-copy advisories for existing text files.

Automated tests validate serialization, invariants, kg representation, status handling, custom/built-in exercise identity, and injected/unconfigured DI. Existing authentication/profile/exercise test suites also passed. There is no workout persistence implementation yet to exercise against Supabase.

## 8. Static analysis and formatting

Final formatter and analyzer runs completed successfully. Analyzer reported no issues. `git diff --check` passed. The full test suite passed as reported above. No platform build, device test, or backend test was performed.

## 9. Known limitations and remaining work

- This prompt adds contracts but no Supabase workout repository adapters or workout UI.
- Because exercise storage is split, polymorphic references cannot use one ordinary FK. A future repository must validate custom exercise existence and active-user ownership; deletion behavior for referenced custom exercises needs implementation/verification.
- SQL migration has not been deployed, so PostgreSQL execution, RLS, and indexes have not been runtime-tested.
- Weight display conversions and workout analytics belong to later feature prompts.

## 10. Live operations and preservation

No live Supabase project was contacted, no migrations were run, no credentials or accounts were added, and no workout records were created. Existing authentication, profile, exercise catalog, five-tab navigation, and related UI were preserved. No Git commit was created. Prompt 02 was not started.
