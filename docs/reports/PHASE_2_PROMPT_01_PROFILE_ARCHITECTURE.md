# Phase 2 Prompt 1 — Profile Architecture, Data Models & Supabase Integration

**Date:** 2026-12-08  
**Status:** Foundation code and migration source complete. No profile UI or live database deployment was performed.

## Architecture audit

The app uses feature-oriented `domain`, `data`, and `presentation` folders, an injected `AuthRepository`, and a single Supabase client created at startup. `AuthSessionController` restores/subscribes to that client's session and the app gate chooses authenticated or unauthenticated navigation. The profile destination already has presentation for auth account metadata, but had no fitness profile models or data layer. Existing authentication behavior was left intact.

Startup now composes the auth repository and all three profile repositories from the same successfully initialized `SupabaseClient`. `ProfileRepositoryScope` exposes the profile contracts for later UI. Data repositories read the current UUID from `client.auth.currentUser`; no user ID is hardcoded and UI/domain callers do not need direct Supabase SDK access. All reads also filter by that owner UUID, while RLS remains the security boundary.

## Models and validation

- **PersonalProfile:** UUID `userId`, required trimmed full name (1–100 chars), optional date of birth, optional free-form gender (trimmed, max 80 chars), optional positive finite height in centimeters, required metric/imperial preference, and optional UTC creation/update timestamps. UUID and calendar date formats are validated; future birth dates and updated timestamps earlier than creation are rejected. Gender is free-form to avoid an app-imposed closed identity list.
- **FitnessProfile:** UUID owner, optional current weight in canonical kilograms, required explicit `kg`/`lb` preference, optional activity level, experience level, and goal category, plus optional UTC timestamps. No default preferences or personal details are invented.
- **FitnessTargets:** UUID owner, optional current/target weight in canonical kilograms, optional positive integer daily calories, optional non-negative integer protein/carbohydrate/fat gram targets, plus optional UTC timestamps.
- Numeric bounds align with SQL numeric and integer storage limits; values must be finite and positive where applicable. Macros may be zero or unset. No personalized calorie or macro values are calculated.
- JSON fields use the migration's snake-case names. Enums use stable wire values such as `lightly_active` and `improve_general_fitness`. Date of birth serializes as `YYYY-MM-DD`; timestamps serialize as UTC ISO-8601.

## Database migration and RLS

Created `supabase/migrations/202612080001_profile_foundation.sql` with:

- `public.profiles`: user UUID primary key and `auth.users(id)` cascade foreign key; full name, optional date/gender/height, required measurement preference, and timestamps.
- `public.fitness_profiles`: same owner key; current kg, required preferred weight unit, and optional activity/experience/goal categories.
- `public.fitness_targets`: same owner key; current/target kg and optional calorie/macro targets.
- Type/length/range/check constraints and a shared `updated_at` trigger function with one trigger per table.
- RLS enabled on all tables. A single `FOR ALL` policy per table for `authenticated` applies both `USING` and `WITH CHECK` with `auth.uid() = user_id`. Anonymous table privileges are revoked; authenticated CRUD privileges are explicitly granted.
- The `user_id` primary key indexes the repository's per-user lookup. No additional indexes were added without a query use case.
- Tables and function use `IF NOT EXISTS` / `CREATE OR REPLACE`; triggers and policies are dropped and recreated, making reruns practical.

The migration was reviewed as source only and **not executed** against Supabase. Date-of-birth future validation is enforced by the Dart model; it is not personalized or used to calculate targets.

## Repository behavior

Added `ProfileRepository`, `FitnessProfileRepository`, and `FitnessTargetsRepository`, plus typed `ProfileDataResult` success/failure values. A successful read with `null` represents a missing row; asynchronous `Future` operations let a future UI represent loading. Failures distinguish unauthenticated, owner mismatch, permission denied, unavailable, invalid stored/constraint data, and unexpected failures.

`SupabaseProfileTableGateway` uses the current authenticated user UUID, adds an explicit `user_id` filter to reads, and overwrites the upsert's `user_id` with the current session UUID. The common Supabase repository rejects models belonging to another UUID, omits client-supplied timestamps so database defaults/triggers own them, maps database permission and constraint codes to sanitized failures, and parses returned rows through validated models.

The repositories were tested with an injected fake gateway. No Supabase query or migration was sent to a live project.

## Files created

- `supabase/migrations/202612080001_profile_foundation.sql`
- `lib/features/profile/domain/fitness_profile.dart`
- `lib/features/profile/domain/fitness_profile_repository.dart`
- `lib/features/profile/domain/fitness_targets.dart`
- `lib/features/profile/domain/fitness_targets_repository.dart`
- `lib/features/profile/domain/personal_profile.dart`
- `lib/features/profile/domain/profile_data_repositories.dart`
- `lib/features/profile/domain/profile_data_result.dart`
- `lib/features/profile/domain/profile_repository.dart`
- `lib/features/profile/domain/profile_values.dart`
- `lib/features/profile/data/profile_table_gateway.dart`
- `lib/features/profile/data/supabase_profile_repositories.dart`
- `lib/features/profile/presentation/profile_repository_scope.dart`
- `test/features/profile/data/supabase_profile_repositories_test.dart`
- `test/features/profile/domain/profile_models_test.dart`
- `docs/reports/PHASE_2_PROMPT_01_PROFILE_ARCHITECTURE.md`

## Files modified

- `lib/app/auth_startup.dart` — composes profile repositories from the existing initialized client.
- `lib/app/fit_track_app.dart` — provides the profile repository scope alongside auth scope.
- `lib/main.dart` — passes startup-created profile repositories into the app.
- `test/app/auth_startup_test.dart` — verifies all repository implementations are selected only after successful initialization.
- `ARCHITECTURE.md`, `PROJECT_SPEC.md`, `IMPLEMENTATION_STATUS.md`, and `DEVELOPMENT_LOG.md` — documented the data foundation and deployment boundary.

Other working-tree changes from earlier tasks were preserved. No dependency was added or changed.

## Tests and analysis

- `flutter pub get` — completed; no dependency changes.
- `dart format lib test` — completed.
- `flutter analyze` — no issues found.
- `flutter test --concurrency=1` — **79 passed, 1 skipped**. The skipped test requires compile-time Supabase defines; the remaining suite includes the prior authentication regression tests.

Model tests cover serialization/deserialization, nullable values, invalid UUID/name/date/unit/enum/numeric values, and timestamps. Repository tests cover successful reads/writes for each record type, missing profile/target, owner mismatch, unauthenticated access, permission/constraint failures, malformed stored rows, and use of the current user UUID. Auth startup tests verify all repositories share the successful initialization branch.

## Unresolved items and Prompt 2 readiness

- This phase intentionally did not create onboarding/profile editing UI or any target formulas.
- The SQL migration still needs a separate reviewed deployment to a development Supabase project and live RLS verification before production use.
- Product UI can decide its presentation labels and privacy explanation for optional gender/date-of-birth fields; model storage is already nullable.
- No live user data, credentials, or migrations were read, changed, or executed by this work.

The code foundation is ready for **Phase 2, Prompt 2/5**. This work stops before starting it.
