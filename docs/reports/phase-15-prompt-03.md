# Phase 15 Prompt 03 — Secure Data Access, RLS & Authorization Verification

**Date:** 2026-12-11  
**Status:** Complete at source and automated-test level. No live Supabase verification was performed.

## Executive summary

Reviewed the 15 ordered SQL migrations, all 21 relations (20 account-data relations and one service-only deletion-operation relation), each feature Supabase gateway, application RPC functions, private progress-photo Storage policies, and the trusted account-deletion Edge Function source.

The source migrations enable RLS on every account-data table. Owner policies bind reads and writes to `auth.uid()`, with special row rules for built-in foods and active workout children. The deletion operation table has no client grant or client RLS policy. Progress-photo objects are private and use owner-folder and UUID object-path restrictions. The deletion Edge Function derives its target only from the verified caller's JWT and uses a fixed table inventory.

Two gaps were corrected:

1. Profile, nutrition-goal, custom-exercise, workout-template, and workout-session Supabase gateways did not all reject an owner ID that differed from the current Auth session before querying. They now fail with their existing typed permission-denied errors before network access; deterministic regression tests cover the affected operations.
2. Migrations 001, 002, and 004 revoked table access from `anon` but did not explicitly revoke `PUBLIC`. Their authenticated-only RLS policies already restrict row access, so this source omission does **not** demonstrate an anonymous disclosure in a deployed project. Added forward migration 015, which idempotently revokes `PUBLIC` and `anon` table grants on all 20 account-data relations without changing authenticated or service-role grants.

## Relation-by-relation contract

The contracts below describe checked-in migration source. They are not claims about the current deployed database's ACLs or policy state.

| Relation | Owner / special scope | Source authorization and permissions |
|---|---|---|
| `profiles` | `user_id` | Authenticated owner-only read/insert/update/delete; matching profile gateway now rejects a non-session owner. |
| `fitness_profiles` | `user_id` | Authenticated owner-only CRUD; same owner-scoped profile gateway. |
| `fitness_targets` | `user_id` | Authenticated owner-only CRUD; same owner-scoped profile gateway. |
| `custom_exercises` | `user_id` | Authenticated owner-only CRUD; custom-exercise gateway now rejects a non-session owner on every operation. |
| `workout_templates` | `owner_user_id` | Authenticated owner-only CRUD. Create and update RPCs validate owner and contents in one transaction. |
| `workout_template_exercises` | `owner_user_id`, composite parent owner key | Owner-only access; RPC replacement validates custom exercise owner, deletes and reinserts child entries transactionally. |
| `workout_sessions` | `owner_user_id` | RLS permits owner select/insert/update; no delete policy is present. The service deletion function handles account cleanup. |
| `workout_session_exercises` | `owner_user_id`, composite session owner key | Owner reads; inserts, updates, and deletes require an owned `unfinished` session. |
| `workout_sets` | `owner_user_id`, composite exercise owner key | Owner reads; inserts, updates, and deletes require the exercise's owned `unfinished` session. |
| `cardio_activities` | `owner_user_id` | Authenticated owner-only CRUD. |
| `daily_step_records` | `owner_user_id` | Authenticated owner-only CRUD. |
| `daily_step_goals` | `user_id` | Authenticated owner-only CRUD, including delete. |
| `food_items` | `owner_user_id`; `NULL` for built-ins | Authenticated users can read built-ins. Insert/update/delete policies require a non-built-in row owned by `auth.uid()`; built-in rows cannot be modified through these policies. |
| `meal_entries` | `owner_user_id` | Authenticated owner-only CRUD; snapshots do not cascade with custom-food deletion. |
| `nutrition_daily_goals` | `user_id` | Authenticated owner read/insert/update; table grant intentionally has no delete. |
| `hydration_entries` | `user_id` | Authenticated owner-only CRUD. |
| `hydration_daily_goals` | `user_id` | Authenticated owner read/insert/update; table grant intentionally has no delete. |
| `weight_records` | `owner_user_id` | Authenticated owner-only CRUD. |
| `weight_goals` | `owner_user_id` | Authenticated owner read/insert/update; table grant intentionally has no delete. |
| `progress_photos` | `owner_user_id` | Authenticated owner-only metadata CRUD; storage path constraint binds owner, photo UUID, and MIME extension. |
| `account_deletion_operations` | Service-owned operation state | RLS enabled with no client policy; all table access revoked from `PUBLIC`, `anon`, and `authenticated`; `service_role` grant only. No `auth.users` foreign key, so terminal status survives Auth deletion. |

Migration 015 applies `REVOKE ALL ... FROM PUBLIC, anon` to each account-data relation. Authenticated grants remain as declared by the earlier feature migrations; RLS continues to govern the rows and actions available to that role. For the three goal tables with no-delete semantics, SQL table grants also omit `DELETE` (RLS does not add privileges).

## RLS, SQL functions, and deletion behavior

- The schema contract checks inventory/type/nullability assumptions for 21 relations, RLS enabled for all 20 account-data tables, owner-scoped policies, indexes, grants, important constraints, and RPC signatures/return/security/grants.
- Source policies use authenticated role scoping and `auth.uid()` for owner checks. Account deletion migration 014 installs a restrictive freeze policy on each account table and on the progress-photo bucket while an owner has an incomplete deletion operation.
- The deletion freeze helper is the only application `SECURITY DEFINER` function identified in the migration source. It has a fixed `pg_catalog, public` search path, checks only the caller's `auth.uid()`, and its execute privilege is granted to `authenticated` after revoking `PUBLIC` and `anon`.
- Workout RPCs derive the caller from `auth.uid()` and execute as invoker (default or explicit); execute is revoked from `PUBLIC`/`anon` and granted to `authenticated`. Template update verifies and locks the owned row, validates metadata and exercise references, updates metadata, and replaces children in the same transaction.
- Workout child records use composite owner foreign keys to prevent owner/parent disagreement. Child mutations additionally require the owning session to be unfinished.
- Nutrition, hydration, and weight-goal delete permissions are intentionally absent. Daily step goals retain owner-scoped delete as part of their current repository behavior.

## Feature gateways and session ownership

The feature Supabase adapters use the shared authenticated client and include owner predicates in account-data queries. Repositories continue to derive ownership from the authenticated session, validate returned owner IDs, and discard asynchronous results after account changes where implemented. The following adapters lacked a consistent gateway-level requested-owner check; each now returns its existing sanitized permission-denied failure before issuing the PostgREST operation:

- `SupabaseProfileTableGateway` — read and save.
- `SupabaseNutritionGoalsGateway` — read, insert, and update.
- `SupabaseCustomExerciseGateway` — list, insert, update, and delete.
- `SupabaseWorkoutTemplateGateway` — select, mutation, exercise list, custom-reference lookup, and delete paths.
- `SupabaseWorkoutSessionGateway` — active/detail session, session exercise, and set reads.

Cardio, daily steps, hydration, weight, meal/custom-food, and progress-photo adapters already had owner checks. Workout template/session mutations and batch reads already checked identity; those checks remain and now use a shared local guard in their adapter. These client checks prevent accidental cross-account requests but do not replace server-side RLS.

## Storage and trusted account deletion

- `progress-photos` is provisioned as a private bucket with a 10 MiB limit and JPEG/PNG/WebP MIME allowlist. Read/insert/update/delete policies restrict objects to a flat owner folder and UUID v4 filename with an allowed extension. Migration 014 adds a restrictive deletion-time freeze.
- Photo metadata has a unique object path and a database check requiring the path owner and photo ID to match the row. Existing repository/storage adapters validate owner/path identity and use short-lived signed URLs; regression tests cover privacy and lifecycle failures.
- The `delete-account` Edge Function verifies the caller JWT with Auth, requires recent authentication and explicit delete intent, accepts no client target user/table/path list, and uses only server environment credentials. Its fixed order deletes private objects, database rows (workout sessions before templates because of `RESTRICT`), then the Auth user. Operation state allows safe retry. Source tests pin caller identity, inventory/order, retry behavior, deletion freeze, and the absence of client access to the service-only table.
- Operation-status lookup by a random operation UUID exposes status only; the destructive route requires verified identity. No weakness was confirmed in the reviewed source. Runtime rate limits, deployed edge settings, and UUID status-endpoint abuse controls were not live-tested.

## Files changed

- Added `supabase/migrations/202612110015_account_table_public_grant_hardening.sql` (forward-only grants hardening; not executed).
- Updated `lib/features/profile/data/profile_table_gateway.dart`.
- Updated `lib/features/nutrition/data/nutrition_goals_gateway.dart`.
- Updated `lib/features/workouts/data/custom_exercise_gateway.dart`.
- Updated `lib/features/workouts/data/workout_template_gateway.dart`.
- Updated `lib/features/workouts/data/workout_session_gateway.dart`.
- Extended `test/contracts/supabase_schema_contract_test.dart`.
- Extended gateway regression suites: `test/features/profile/data/supabase_profile_repositories_test.dart`, `test/features/nutrition/nutrition_goals_repository_test.dart`, `test/features/workouts/data/exercise_repository_test.dart`, `test/features/workouts/data/supabase_workout_template_repository_test.dart`, and `test/features/workouts/data/supabase_workout_session_repositories_test.dart`.
- Updated permanent documentation: `ARCHITECTURE.md`, `IMPLEMENTATION_STATUS.md`, `PROJECT_SPEC.md`, and `DEVELOPMENT_LOG.md`.
- No dependencies changed; `flutter pub get` completed without an intentional manifest/lockfile change.

## Verification results

All Flutter tests use local fakes, in-memory clients, or checked-in source. No Supabase network connection was used.

Exact commands run (Flutter invoked from the installed `C:\flutter\bin\flutter.bat` SDK path):

```text
flutter pub get
flutter test --concurrency=1 test/contracts/supabase_schema_contract_test.dart test/features/profile/data/supabase_profile_repositories_test.dart test/features/nutrition/nutrition_goals_repository_test.dart test/features/workouts/data/exercise_repository_test.dart test/features/workouts/data/supabase_workout_template_repository_test.dart test/features/workouts/data/supabase_workout_session_repositories_test.dart test/features/account_data/deletion_backend_source_test.dart test/features/progress_photos/progress_photo_privacy_test.dart test/features/progress_photos/progress_photo_foundation_test.dart
flutter test --concurrency=1 --reporter compact
flutter analyze
dart format --output=none --set-exit-if-changed lib test
git diff --check
```

| Command | Result |
|---|---|
| `flutter pub get` | Passed: `Got dependencies!`; 26 newer package versions remain outside current constraints. |
| Focused schema/gateway/profile/nutrition/exercise/workout/account-deletion/photo command (9 test files, `--concurrency=1`) | **93 passed, 0 failed.** |
| `flutter test --concurrency=1 --reporter compact` | **686 passed, 1 skipped, 0 failed.** The existing skipped test requires local Supabase compile-time defines. |
| `flutter analyze` | **No issues found.** |
| `dart format --output=none --set-exit-if-changed lib test` | **301 files, 0 changed.** |
| `git diff --check` | Passed; only Git's LF-to-CRLF advisory messages were emitted for working-copy files. |

## Limitations and unresolved verification

- Migration 015 has not been run. No live project, dashboard, database, PostgREST, Storage bucket, Auth account, or Edge Function was accessed.
- Source tests establish that the checked-in migration statements encode these rules; they cannot establish migration history, effective deployed/default privileges, existing policies, or drift in a Supabase project. Apply and review migrations only through a separately approved deployment process, then inspect effective grants and test owner/foreign-owner behavior in staging.
- Edge Function source was covered by repository source tests, but no Deno/Supabase Edge runtime was started and no function was deployed.
- No device or platform build verification was performed. No commit was created. Phase 15 Prompt 04 has not started.
