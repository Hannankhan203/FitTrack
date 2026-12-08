# Phase 5 Prompt 01 — Cardio Tracking Architecture & Database Foundation

**Date:** 2026-12-08  
**Status:** Implemented in source. Cardio UI and live database setup remain out of scope.

## Executive summary

Added the standalone cardio domain/data foundation without folding cardio
records into strength workout sessions or changing the five-tab navigation.
The implementation includes stable activity type IDs, validated immutable
activity and draft models, owner-derived CRUD and date-bounded repository
contracts, a Supabase gateway/repository, startup composition, an optional
repository scope, and source-only migration 005. No logging/history UI,
analytics, Progress changes, sample data, new dependency, or live Supabase
operation was added.

## Existing architecture inspected

Inspected the feature folder structure, workout domain models/repository
contracts, session and history repositories/gateways, workout Progress
analytics, Supabase startup composition in `main.dart` and
`app/auth_startup.dart`, `FitTrackApp` repository scopes, all migration files
001–004, and existing fake-gateway/startup/widget tests.

The cardio feature follows the existing feature layering:

- Domain-owned models, validation, repository contracts, and typed results.
- A narrow Supabase gateway with owner-filtered reads and sanitized failures.
- A repository adapter that derives its owner from the authenticated session
  and validates data returned by storage.
- An optional `InheritedWidget` scope wired above the app shell. Startup
  unavailable means the scope value is null.

Strength workout records and their history remain unchanged. The existing
Progress dashboard remains unchanged. The top-level shell still has five
destinations.

## Domain model and activity catalog

`CardioActivityType` stores stable IDs separately from display labels:

| ID | Label |
| --- | --- |
| `running` | Running |
| `treadmill` | Treadmill |
| `walking` | Walking |
| `outdoor_cycling` | Outdoor cycling |
| `stationary_cycling` | Stationary cycling |
| `swimming` | Swimming |
| `elliptical` | Elliptical |
| `rowing` | Rowing |
| `hiking` | Hiking |
| `stair_climbing` | Stair climbing |
| `jump_rope` | Jump rope |
| `other` | Other |

`CardioActivityTypes.all` is the central extension point. The database migration
contains the same ID allowlist so an unsupported type is rejected on either
boundary.

`CardioActivityDraft` represents create/update values and deliberately has no
ID or owner field. `CardioActivity` represents a persisted row and includes
validated UUID ID/owner and timestamps. Both are final immutable Dart classes.
Fields serialize consistently to SQL names:

- `activityType` → `activity_type_id` stable ID.
- `activityAt` → `activity_at` UTC timestamp (calendar components are checked
  during JSON decoding to reject parser-normalized invalid dates).
- `durationSeconds` → `duration_seconds` integer seconds, required and > 0.
- `distanceKm` → `distance_km`, nullable canonical kilometers; supplied values
  must be finite and non-negative. No distance is required for any type.
- `caloriesBurnedKcal` → `calories_burned_kcal`, nullable non-negative integer
  kcal. Null is unrecorded/unavailable; zero is an explicitly recorded value.
- Optional `title` and `notes` are trimmed, blank text becomes null, and maxima
  are 100 and 1000 characters respectively.
- `createdAt`/`updatedAt` map to database timestamps; updated time may not
  precede creation time.

Distance stays canonical in kilometers, so future display-unit conversion will
not mutate stored distance. Duration and calories use integer Dart/SQL types.
Values that exceed the SQL calorie integer range are rejected by the model.

## Repository and data implementation

`CardioActivityRepository` exposes create, get, update, delete, and date-bounded
list operations. The list contract is newest-first and uses a stable
`(activityAt, id)` cursor, a default page size of 20 capped at 100, inclusive
lower date bound, and exclusive upper bound. This prepares bounded history
reads for Prompt 03 without implementing a history screen now.

`SupabaseCardioActivityRepository` gets its owner UUID from
`CardioActivityGateway.authenticatedUserId`; callers cannot choose an owner.
It validates UUIDs/ranges/page sizes/cursor ownership, checks record ownership
after decoding, verifies newest-first order, and rechecks that the authenticated
user did not change during an awaited operation. Missing reads return nullable
success; updates/deletes of missing or foreign rows return typed `notFound`.

`SupabaseCardioActivityGateway` adds an owner predicate to reads and mutations,
checks the current auth user before requests, creates rows with the internally
derived owner, orders pages by activity timestamp then ID descending, and maps
PostgREST permission/conflict/constraint/network errors to app-owned typed
failures. Raw exception messages are not propagated to presentation code.
Automated tests use a fake gateway; no real network connection is needed.

## Migration 005

Created `supabase/migrations/202612080005_cardio_activities.sql`; prior
migrations 001–004 were not modified. Migration 005 creates a single
`public.cardio_activities` table with UUID primary key and owner FK to
`auth.users(id)`, stable type ID, optional title, `timestamptz` activity time,
positive bigint duration seconds, nullable double-precision canonical km,
nullable non-negative integer kcal, optional notes, and created/updated
timestamps.

Checks mirror Dart constraints for the type allowlist, trimmed text lengths,
positive duration, finite non-negative distance (including explicit NaN and
infinity rejection), and non-negative calories. The migration adds an
`(owner_user_id, activity_at DESC, id DESC)` index for owner-scoped newest-first
history reads and uses the shared `fittrack_set_updated_at()` trigger from
migration 001. RLS is enabled; anonymous table privileges are revoked;
authenticated reads/writes are restricted by an `auth.uid() = owner_user_id`
policy. There is no separate history table.

Deployment order is 001, 002, 003, 004, then 005. Migration 003 can fail if
same-owner case-insensitive custom exercise name duplicates exist; review and
resolve these before deployment. Migration 005 assumes migration 001's shared
timestamp function exists. Verify the migration ledger before applying anything
to an existing project. This task did not apply any migration.

## Dependency injection and integration

Added `cardioActivityRepositoryForStartup` to
`lib/app/auth_startup.dart`; it creates a Supabase adapter only when startup
already has an initialized client. `main.dart` passes that optional repository
into `FitTrackApp`, whose `CardioRepositoryScope` makes it available to future
screens. When Supabase initialization is unavailable, the scope exposes null.
No Supabase SDK calls were added to widgets, no navigation destination was
added, and no cardio records are created at startup.

## Files created and modified

- Created `lib/features/cardio/domain/cardio_activity.dart` — types, activity
  catalog, immutable validated record/draft, JSON mapping.
- Created `lib/features/cardio/domain/cardio_activity_repository.dart` — CRUD,
  date cursor contract, typed results/failures.
- Created `lib/features/cardio/data/cardio_activity_gateway.dart` — gateway
  contract and owner-filtered Supabase implementation.
- Created `lib/features/cardio/data/supabase_cardio_activity_repository.dart` —
  authenticated owner-scoped repository adapter.
- Created `lib/features/cardio/presentation/cardio_repository_scope.dart` —
  optional repository injection scope only; no UI.
- Created `supabase/migrations/202612080005_cardio_activities.sql` — source-only
  table, constraints, index, trigger and RLS.
- Created `test/features/cardio/domain/cardio_activity_test.dart` — model,
  serialization, stable IDs, date and value validation.
- Created `test/features/cardio/data/supabase_cardio_activity_repository_test.dart`
  — CRUD, missing/foreign rows, ordering, ownership, session change, and typed
  failure coverage using a fake.
- Created `test/features/cardio/presentation/cardio_repository_scope_test.dart`
  — configured and unavailable scope coverage.
- Modified `lib/app/auth_startup.dart`, `lib/main.dart`, and
  `lib/app/fit_track_app.dart` — create, pass, and expose the optional
  repository.
- Modified `test/app/auth_startup_test.dart` — verify Supabase repository
  selection on initialized startup and null selection when unavailable.
- Modified `ARCHITECTURE.md`, `IMPLEMENTATION_STATUS.md`, and
  `DEVELOPMENT_LOG.md` — permanent architecture/status/dated progress notes.
- Modified `PROJECT_SPEC.md` — corrected stale Phase 4 descriptions and noted
  cardio is currently architecture-only.
- Created this report at `docs/reports/PHASE_5_PROMPT_01_CARDIO_ARCHITECTURE.md`.

No package/dependency or lockfile change was made.

## Tests and verification

- Focused cardio and startup tests:
  `flutter test test/features/cardio test/app/auth_startup_test.dart` —
  **18 passed, 0 failed**.
- Full suite: `flutter test --reporter=compact` — **214 passed, 1 skipped,
  0 failed**. The skipped Supabase environment test requires local
  compile-time configuration values.
- `flutter analyze` — **No issues found** (23.9 seconds).
- `dart format` across changed cardio/app/test Dart files — **12 files checked,
  1 file formatted; final `dart format --output=none
  --set-exit-if-changed` — **12 checked, 0 changes needed**.
- `git diff --check` — **passed**, no whitespace errors; Git emitted only
  standard LF-to-CRLF working-copy advisories on Windows.
- `flutter pub get --offline` — **could not resolve dependencies** because the
  local cache does not contain `flutter_lints`; no dependency or lockfile
  changes were made. This did not block analysis or tests using the existing
  package configuration.

Tests use only fakes and local Dart data. Migration SQL received source review;
it was not parsed/executed against PostgreSQL or Supabase.

## Known limitations

- Migration 005 is not deployed, so real table/RLS/query behavior is unverified.
- No cardio logging screen, history screen, Progress integration, analytics, or
  charts were implemented; those belong to later prompts.
- A live authenticated user and real CRUD operations were not used. Existing
  tests verify repository behavior through fakes, not PostgREST response
  shapes/RLS behavior in a hosted project.
- No physical-device, platform build, or assistive-technology verification was
  performed.
- The local offline package cache lacks `flutter_lints`; dependency resolution
  therefore needs an available package cache or network before it can complete.
  No new packages were requested for this prompt.

## Live Supabase status

No live Supabase connection, project setting, account, email, migration, or
database record was accessed or modified. Migration 005 remains source-only.

## Completion boundary

Phase 5 Prompt 01 is complete: cardio architecture and database foundation only.
The five-tab shell and existing workout/history/analytics behavior are
preserved. Prompt 02 and cardio UI work were not started.
