# Phase 9 Prompt 01 — Weight Management Foundation

**Date:** 2026-12-09  
**Status:** Implemented; migration source only; no UI added.

## Executive summary

Added the weight-management domain and persistence foundation for FitTrack. Weight records and user-entered weight goals are immutable, validated, and stored in canonical kilograms. BMI is calculated as a raw domain value using the existing profile height and the latest weight record. Supabase repositories derive ownership from the authenticated session, filter all operations by that owner, map database errors into safe typed failures, and guard edits/deletes with optimistic timestamps. The existing five-tab shell and Phases 1–8 behavior remain intact.

## Files created

- `lib/features/weight/domain/weight_values.dart` — validation, UUID/date-only helpers and numeric/timestamp parsing.
- `lib/features/weight/domain/weight_record.dart` — immutable `WeightRecord` and validated create/edit draft.
- `lib/features/weight/domain/weight_goal.dart` — immutable `WeightGoal` and explicit user-entered goal draft.
- `lib/features/weight/domain/bmi_calculator.dart` — pure raw BMI result and unavailable states.
- `lib/features/weight/domain/weight_repository.dart` — repository contracts, aggregate, typed results and failure kinds.
- `lib/features/weight/data/weight_gateway.dart` — gateway contract and Supabase table adapter.
- `lib/features/weight/data/supabase_weight_repositories.dart` — owner-scoped record/goal repository implementations.
- `lib/features/weight/presentation/weight_repository_scope.dart` — optional inherited access to domain repository contracts; no screen/UI.
- `supabase/migrations/202612090012_weight_management.sql` — source-only tables, constraints, index, trigger, grants and RLS.
- `test/features/weight/weight_foundation_test.dart` — model, BMI, repository, ownership, paging, concurrency and failure tests.

## Files modified

- `lib/app/auth_startup.dart` — constructs the Supabase weight repositories only after successful Supabase initialization.
- `lib/main.dart` — includes the weight repository bundle in app composition.
- `lib/app/fit_track_app.dart` — provides the repository scope without adding routes or tabs.
- `test/app/auth_startup_test.dart` — verifies configured startup selects the real weight repositories and unavailable startup exposes none.
- `PROJECT_SPEC.md`, `ARCHITECTURE.md`, `IMPLEMENTATION_STATUS.md`, `DEVELOPMENT_LOG.md` — permanent project documentation.

## Domain models and validation

`WeightRecord` stores a UUID record ID, UUID owner ID, kilograms, a date-only measurement date, and UTC audit timestamps. `WeightRecordDraft` excludes identity/owner data so UI callers cannot pick an owner. Updates use the existing record's ID and optimistic `updated_at`; the original measurement date is preserved when editing through the editing constructor. Measurements must be finite and from 0.01 through 1,000.00 kg, exactly representable to two decimal places, and cannot be dated in the future. This matches migration `numeric(6,2)` and uses Daily Steps date-only utilities instead of timezone conversions.

`WeightGoal` stores one explicit target weight, its goal creation date, identity, owner and audit timestamps. Its draft requires an explicitly supplied target (0.01–1,000.00 kg) and date; no target is generated or assumed. Goal dates cannot be in the future. Deserializers accept the numeric string representation returned by PostgREST and reject malformed IDs, values, dates, or timestamp order.

## BMI calculation

`BmiCalculator` calculates `kg / (heightCm / 100)^2` and returns an available raw numeric result or a typed unavailable reason for missing weight, missing height, or invalid measurements. The profile model's existing `PersonalProfile.heightCm` is the height source; the latest `WeightRecord` supplies weight. Accepted calculation bounds are 30–300 cm and the weight model's validated range. BMI is not persisted, classified, or given medical interpretation.

## Repository and gateway architecture

`WeightRecordRepository` supports create, read by ID, update, delete, latest lookup, and bounded newest-first history pages. Its cursor is exclusive `(measuredOn, id)` and ranges and limits are validated. SQL uniqueness permits one record per owner/date, avoiding ambiguous daily history ordering. `WeightGoalRepository` supports nullable current-goal lookup, create and optimistic update. Both are combined in `WeightRepositories` and exposed through `WeightRepositoryScope`.

The Supabase gateway adds the authenticated `owner_user_id` to inserts and includes explicit owner predicates in every read/update/delete. Repository callers supply no user ID. The adapters recheck the session after asynchronous requests, validate returned owner identity, and use expected `updated_at` for record edits/deletes and goal edits. Gateway/PostgREST failures map to sanitized typed categories; raw database messages are not retained or exposed. Missing goal records return a successful `null`, distinct from repository failure.

Startup creates the Supabase adapters from the already initialized client. The scope is nullable when initialization is unavailable. There are no UI changes or new navigation destinations.

## Migration schema and RLS

Migration `202612090012_weight_management.sql` creates:

- `public.weight_records`: UUID primary key, `owner_user_id` reference to `auth.users(id)`, `numeric(6,2)` weight, date-only `measured_on`, audit timestamps, positive/upper-bound constraints and unique `(owner_user_id, measured_on)`.
- `public.weight_goals`: UUID primary key, one row per auth user, `numeric(6,2)` target weight, explicit `goal_created_on` date and audit timestamps.

Both tables enable RLS. Policies restrict every operation to rows where `auth.uid() = owner_user_id`; table permissions are revoked from `public` and `anon`, with only necessary authenticated CRUD grants. The record history index supports owner/date/ID ordering. Both tables use the existing `fittrack_set_updated_at()` trigger function. No unnecessary foreign key from a goal to a measurement was added.

**Migration status:** Source was reviewed locally only. It was not run against a local or live Supabase project; no database operation, credential use, or live connection occurred.

## Profile compatibility decision

The existing profile has `fitness_profiles.current_weight_kg` and `fitness_targets.current_weight_kg` / `target_weight_kg`. They were not altered, backfilled, or synchronized. The new `weight_records` will be the measurement history source and `weight_goals` the explicit new goal record once later UI integration is approved, but this prompt deliberately leaves legacy fields intact. Prompt 02 or a later integration must define a coordinated read/display transition and migration policy so two sources are not silently maintained in conflict. Height continues to come from `personal_profiles.height_cm`; no duplicate height field was introduced.

## Tests and verification

- `flutter pub get` — completed successfully; no dependency constraints were changed (five packages have newer versions outside current constraints).
- Focused: `flutter test --concurrency=1 test/features/weight/weight_foundation_test.dart test/app/auth_startup_test.dart` — **13 passed, 0 failed**.
- Full: `flutter test --concurrency=1` — **398 passed, 0 failed, 1 skipped**. The skipped test requires `config/supabase.local.json` compile-time defines and was skipped by its test annotation; no live connection was attempted.
- `flutter analyze` — **No issues found**.
- `dart format --output=none --set-exit-if-changed` on all changed Dart files/directories — **13 files checked, 0 changed**.
- `git diff --check` — **passed**.

## Known limitations and deferred work

- Weight UI, history/goal editing screens, Progress/Home integration and BMI presentation are not implemented in Prompt 01.
- Migration 012 is undeployed, so database/RLS runtime behavior has not been exercised against PostgreSQL; repository tests use fakes.
- Legacy weight fields remain until later approved integration; no data copy is performed.
- No device verification, medical classification, target recommendation, or workout/nutrition linkage was added.

## Completion

Phase 9 Prompt 01 is implemented and ready for Prompt 02. The project remains on its existing five-tab navigation, and no Prompt 02 UI work has begun.
