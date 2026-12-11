# Phase 15 Prompt 02 — Database Schema Contract & Model-to-Database Verification

**Date:** 2026-12-11  
**Scope:** Source-only verification of the current SQL migrations and Flutter database mappings. No production behavior or migration source was changed.

## Executive summary

Added a maintainable, source-derived contract test for the current 14 ordered migrations and 21 relations. The test checks the schema assumptions used by repositories and gateways, including PostgreSQL column types, nullability, selected keys/constraints and deletion dependencies, RLS/grants/indexes, RPC signatures/security, and private progress-photo Storage configuration. It reads migration source directly; it is not generated database typing and does not establish deployed/live schema state.

The audit found no confirmed migration-to-mapper defect requiring a production-code correction. Existing feature-local mappers remain the source of PostgREST translation. Expanded the existing custom-food repository test to assert the `food_items` database row shape and round-trip array, JSONB, nullable numeric, and scalar numeric mappings. Existing tests were retained for meal nutrient/name snapshots, date-only values and timestamps, and workout RPC decoding.

## Files created and modified

- Created `test/contracts/supabase_schema_contract_test.dart`.
- Modified `test/features/nutrition/custom_meal_repositories_test.dart` with explicit database-shape and read-back assertions.
- Updated `ARCHITECTURE.md`, `IMPLEMENTATION_STATUS.md`, and `DEVELOPMENT_LOG.md` to document the contract-test boundary and current verification status.
- Created this report.

No SQL migration, production Dart code, generated schema type, dependency, credential, or live backend state was changed.

## Contract coverage

The test inventories all migration files and the 21 relations (20 account-data relations plus the service-only `account_deletion_operations` relation). It pins the known fields, PostgreSQL SQL types, and nullability for every inventoried column, including numeric precision, arrays, JSONB, UUID/text identifiers, date-only values, timestamps, integer/bigint values, and double precision. It accounts for workout exercise columns added by a later `ALTER TABLE`.

Additional source invariants cover key ownership and Auth references, relevant composite foreign keys and `ON DELETE` behavior, meal snapshots intentionally lacking a food foreign key, selected validation constraints, owner RLS enablement and policy names, indexes, service-only deletion-operation grants, private `progress-photos` bucket/path controls, and callable application RPC signatures, return declarations, fixed search paths, authenticated grants, and security mode.

Mapper-specific review confirmed:

- Food domain `id`, `food_category`, nested nutrition, and provenance are translated to `food_id`, `category`, scalar nutrient columns, and provenance columns. `aliases` remains a SQL text array and `servings` remains JSONB. The focused custom-food fake now exercises write and read mapping with numeric values and nullable optional nutrients.
- Meal entries retain copied food name and nutrient snapshots. Existing repository tests cover create/update and snapshot behavior; no food foreign key is intended, so historical rows survive custom-food deletion.
- Date-only fields remain date strings while event/audit instants are parsed as timestamps; existing model tests cover date-only and timestamp behavior.
- Workout RPC return rows are decoded through the current session repository; existing fake-gateway tests cover workout RPC results and ordering.
- Owner IDs continue to come from the authenticated session and owner filters/RLS; this prompt introduced no ownership behavior changes.

## Verification results

- `dart format test/contracts/supabase_schema_contract_test.dart test/features/nutrition/custom_meal_repositories_test.dart`: passed; both changed test files formatted.
- `flutter test --no-pub --reporter compact test/contracts/supabase_schema_contract_test.dart test/features/nutrition/custom_meal_repositories_test.dart test/features/workouts/data/supabase_workout_session_repositories_test.dart`: **passed**, 24 tests.
- `flutter test --no-pub --reporter compact test/contracts/supabase_schema_contract_test.dart` (after expanding to all inventoried column nullability): **passed**, 5 tests.
- `flutter test --concurrency=1 --reporter compact`: **passed**, 680 passed, 1 skipped, 0 failed. The existing compile-time configuration test is skipped when local Supabase defines are absent.
- `flutter analyze`: **passed**, `No issues found!` (ran in 42.1 seconds).
- `dart format --output=none --set-exit-if-changed lib test`: **passed**, 301 files checked, 0 changed.
- `git diff --check`: **passed**, exit code 0. Git emitted only line-ending conversion advisory warnings.

## Limitations and unresolved items

No live Supabase project was queried; migrations were not executed. The source contract can detect changes in migration files but cannot confirm that they were deployed or that PostgREST, RLS, RPC grants, Storage policy, or SQL execution match the source. No credentials, user accounts, emails, image uploads, or Storage objects were used. SQL parser/CLI validation and physical-device checks were outside scope and not performed.

Prompt 02 stops here; Prompt 03 was not started.
