# Phase 8 Prompt 01 — Hydration Foundation

## Executive summary

Implemented the reusable hydration domain and persistence foundation in the existing Flutter architecture. The work adds integer-millilitre entry and daily-goal models, typed repository contracts and failures, authenticated Supabase gateways/repositories, startup injection, source-only migration 011, regression tests, and project documentation. No hydration logging/dashboard UI was added, preserving the five existing navigation destinations.

## Files created

- `lib/features/hydration/domain/hydration_values.dart`
- `lib/features/hydration/domain/hydration_entry.dart`
- `lib/features/hydration/domain/hydration_goal.dart`
- `lib/features/hydration/domain/hydration_repository.dart`
- `lib/features/hydration/data/hydration_gateway.dart`
- `lib/features/hydration/data/supabase_hydration_repositories.dart`
- `lib/features/hydration/presentation/hydration_repository_scope.dart`
- `supabase/migrations/202612090011_hydration_tracking.sql`
- `test/features/hydration/domain/hydration_models_test.dart`
- `test/features/hydration/data/supabase_hydration_repositories_test.dart`
- `test/features/hydration/support/fake_hydration_gateway.dart`

## Files modified

- `lib/app/auth_startup.dart` — selects repositories only after successful Supabase initialization.
- `lib/app/fit_track_app.dart` — injects nullable repositories via an inherited scope; the app shell/tab list is unchanged.
- `lib/main.dart` — wires both repositories from the initialized Supabase result.
- `test/app/auth_startup_test.dart` — verifies repository selection for initialized and unavailable startup.
- `PROJECT_SPEC.md`, `ARCHITECTURE.md`, `IMPLEMENTATION_STATUS.md`, and `DEVELOPMENT_LOG.md` — record the new foundation and its limits.

## Domain models and validation

`HydrationEntry` stores a UUID identity, session-owned user UUID, positive integer `amountMl`, date-only consumed day, UTC consumption instant, and UTC creation/update timestamps. Individual entries allow 1–5,000 ml; the maximum is a documented input/storage safety limit, not health advice. The model validates identifiers, amounts, and timestamp order; it provides JSON round-trip, value equality, and `copyWith`.

`HydrationEntryDraft` has no owner or persistence ID field. It validates the same amount range and carries the original local day and consumption instant when created with `editing`, preventing an amount edit from changing the recorded date/time.

`HydrationGoal`/`HydrationGoalDraft` store a positive integer target from 1–15,000 ml, with the same explicitly documented safety-limit meaning. No goal is prefilled, inferred, or calculated. A missing saved goal is represented by a successful nullable read.

## Repository and gateway architecture

The domain contracts support create/update/delete, date retrieval, bounded history pagination, and daily totals for entries; goals support read/create/update. Domain contracts expose typed success/failure values without depending on Supabase. Gateway failures map permission, not-found, invalid-data, conflict, and unavailable cases into typed repository failures.

Both Supabase repositories derive `user_id` from the initialized client's active authenticated user. Caller drafts do not supply ownership. Gateway calls explicitly require that owner, reads/writes constrain to it, decoded rows are checked against it, and the session is rechecked after awaited operations to prevent results crossing an account switch. Entry update/delete and goal update use `updated_at` optimistic concurrency; concurrent goal creation is protected by the unique user primary key and mapped conflict. No raw PostgREST exception text is returned.

Startup injects real adapters only when Supabase initialization produced a client. Otherwise the hydration scope exposes null repositories for future UI to render an unavailable state. No tracking behavior is presented in this prompt.

## Database migration and RLS

`supabase/migrations/202612090011_hydration_tracking.sql` is the next sequential migration after 010. It creates:

- `public.hydration_entries`: UUID primary key, `auth.users(id)` owner FK with cascade deletion, 1–5,000 integer-ml check, PostgreSQL `DATE` and `TIMESTAMPTZ` consumption fields, and create/update timestamps.
- `public.hydration_daily_goals`: the auth user UUID is both primary and foreign key; target is constrained to 1–15,000 integer ml with timestamps.

The entry history index is `(user_id, consumed_date DESC, id DESC)`. Both tables use the existing `fittrack_set_updated_at()` trigger. RLS is enabled; policies grant access only where `auth.uid() = user_id`. Public/anonymous privileges are revoked and authenticated table privileges are explicit. Migration source was reviewed, but it was not executed, deployed, or sent to a live Supabase project.

## Date and time strategy

Hydration reuses the Daily Steps date-only helpers. Calendar components are captured before timezone conversion, stored as a UTC-midnight carrier only in memory, and serialized directly as `YYYY-MM-DD` for PostgreSQL `DATE`. Parsing rejects timestamps or malformed/impossible dates. This prevents UTC and daylight-saving transitions from changing the chosen calendar day. `consumed_at` remains a separate absolute timestamp and is normalized to UTC. History order and cursor comparisons use date and UUID fields deterministically.

## Verification

- `flutter pub get` — completed; no dependency changes.
- Focused `flutter test --concurrency=1 test/features/hydration` — **12 tests passed**.
- Full `flutter test --concurrency=1` — **362 passed, 1 skipped, 0 failed**. The skipped test requires local compile-time Supabase configuration defines; tests did not connect to Supabase.
- `flutter analyze` — **No issues found**.
- `dart format lib/features/hydration lib/app/auth_startup.dart lib/app/fit_track_app.dart lib/main.dart test/features/hydration test/app/auth_startup_test.dart` — **14 files checked, 0 changed** on the final pass.
- `git diff --check` — **passed**; Git printed only normal LF/CRLF working-copy notices for edited text files.

An initial attempt to run analyzer and tests concurrently collided in Flutter's temporary compiler directory. The checks were rerun serially; focused tests, the final full test suite, and analyzer completed successfully.

## Known limitations and remaining work

- Prompts 02–04 remain: hydration logging and goal management UI, history/progress integration, and final QA/integration.
- No hydration interface, notification/reminder, sensor integration, recommended target, or automatic intake calculation is included.
- Migration 011 remains source-only; live RLS, schema behavior, and database concurrency were not tested. No live Supabase call, SQL execution, credential operation, or physical-device verification occurred.
