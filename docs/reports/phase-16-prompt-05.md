# Phase 16 Prompt 05 — Authentication, Authorization & Data Security Testing

- **Date:** 2026-12-11
- **Scope:** Local source review and deterministic regression tests for Auth, session identity, owner-scoped data access, privacy, secure storage, export/deletion contracts, and migrations 001–015.
- **Boundary:** No Supabase connection, local Supabase config access, user creation, email, remote storage, migration, Edge Function deployment, or account deletion occurred. Findings below are source/test-level and do not certify deployed security.

## Executive summary

The existing authentication boundary and the major account-owned repository families were reviewed alongside the ordered migration and deletion-function source contracts. Existing coverage already addressed most of the requested scenarios, including late restore ordering, same-status account replacement, same-user token refresh, recovery versus normal authentication, password reauthentication, secure-storage migration retry, owner checks, stale export, private-photo ownership, and SQL/RLS/grant contracts.

Two low-severity stale-result gaps were confirmed and corrected:

1. A successful sign-in response arriving after a newer signed-out/auth event could be returned to its caller as success even when it did not match the current session.
2. A display-name update could return success after the authenticated identity changed while the update was pending.

Both corrections fail closed with a typed `accountChanged` result while retaining the newer session state. No cross-account data exposure or unauthorized remote write was demonstrated.

## Authentication and session architecture reviewed

- `SupabaseInitializer` validates configuration before repository composition, catches initialization exceptions, and returns a sanitized setup category/message. SDK debug logging is disabled. `authRepositoryForStartup` only selects `SupabaseAuthRepository` after successful initialization; unavailable startup exposes no real Auth repository.
- `FitTrackApp`'s auth gate routes initialization, authenticated access, password recovery, recovery-unavailable, and signed-out/unavailable states separately. Authenticated content passes through `ProfileCompletionGate`; the five-destination shell is unchanged.
- `AuthSessionController` subscribes to events before restoring the session and captures an event revision so a late restoration cannot overwrite newer auth events. Identity generation changes when user ID changes, including A→B while both remain authenticated; same-user token refresh does not remount account-scoped navigation. Sign-out remains pending until the operation succeeds or an Auth event supplies the real state.
- Recovery is represented by `passwordRecovery`/`recoveryUnavailable`, distinct from ordinary authenticated state. Password updates require recovery state. Signed-in password changes capture expected identity, reauthenticate the current password, and recheck identity during the operation.
- Auth failures are represented by typed safe categories; raw SDK exception text is not rendered. Registration duplicate-account errors map to a generic rejection. Recovery success copy is generic (“If the address is eligible…”).
- Callback URI matching is restricted to the configured callback endpoint and expected Auth parameters. The application source declares `com.example.fittrack://auth-callback`; this task did not query a remote redirect allowlist.

## Password and recovery review

The shared password policy requires at least eight characters with at least one ASCII letter and one digit. Registration, password recovery, and signed-in password change forms validate empty values, mismatch, and policy compliance. Current-password reauthentication, same-account password updates, recovery event gating, cancellation, unavailable/expired recovery state, generic recovery success messaging, and sanitized failures already had focused tests.

The new stale sign-in regression uses a controlled completion: after a newer signed-out event, a late success carrying the old authenticated session now returns `accountChanged` and leaves the controller signed out. Normal success is still accepted when the observed Auth session matches the returned session.

## Findings and corrections

### Low — late sign-in result could be reported as current success

- **Source:** `lib/features/auth/domain/auth_session_controller.dart`, `signIn`.
- **Scenario:** Start sign-in; receive a newer signed-out or other-account event; then complete the old request successfully.
- **Impact:** The controller already ignored the stale response for state mutation, but returned `AuthOperationSuccess` to the caller. This could mislead the pending UI operation. No protected route was opened and no data exposure was reproduced.
- **Correction:** If the auth event revision changed, accept the response only when its returned status and user ID match the current controller session; otherwise return typed `accountChanged`.
- **Regression:** `test/features/auth/domain/auth_session_controller_test.dart`, `late sign-in result cannot override a newer signed-out event`.

### Low — display-name update could report stale success after account replacement

- **Source:** `lib/features/auth/domain/auth_session_controller.dart`, `updateDisplayName`; `lib/features/auth/data/supabase_auth_repository.dart`, `updateDisplayName`.
- **Scenario:** Hold the metadata operation pending, change the authenticated identity, then complete the old operation.
- **Impact:** The operation could return success after the account changed. Identity-scoped navigation already remounts, and no cross-account write was demonstrated; the stale completion was nevertheless an unsafe result for callers.
- **Correction:** The repository captures its auth identity revision and current user ID and returns typed `accountChanged` if either changes before completion. The controller separately checks authenticated status, user ID, and identity generation after awaiting the repository.
- **Regression:** Repository-level controlled completion in `test/features/auth/data/supabase_auth_repository_test.dart`; controller-level identity-switch completion in `test/features/auth/domain/auth_session_controller_test.dart`.

No Critical, High, or Medium source-level vulnerability was confirmed. No authorization rule was weakened.

## Authorization and account isolation review

The review covered profiles and fitness targets; custom exercises; workout templates and children; workout sessions, exercises and sets; cardio; daily steps/goals; custom foods and meal entries; nutrition goals; hydration; weight; progress photos and Storage; export; and account deletion.

- Repository tests verify session-derived owner IDs, reject mismatched owner arguments/rows, avoid reads while signed out, sanitize backend errors, and discard responses after account changes. Workout child repositories and source contracts verify owner-scoped parent/child references and composite ownership constraints.
- Built-in exercise/food catalogs are local/read-only; custom rows remain owner-scoped.
- Personal-data export enumerates the 20 account-owned categories using the authenticated expected owner, checks identity revision around asynchronous pages, fails rather than returning partial export on identity change, labels failed categories unavailable, excludes tokens and Storage paths from the archive, and zeroes temporary image buffers. Private photo bytes are retrieved only from the current user's path prefix.
- The account-deletion UI requires current password and exact typed confirmation. Client requests contain an operation intent and operation ID rather than target user/table/path choices. Source contracts check that the trusted function verifies a bearer JWT and recent authentication, rejects caller-supplied user/table ownership fields, removes private Storage objects before its fixed table inventory and Auth identity last, and supports resumable status. Migration 014's source contract verifies the operation state is service-only and active deletion freezes writes.

These are client/source contracts and fake-based tests. They do **not** prove that a deployed database enforces RLS or that a deployed Edge Function is secure.

## Secure storage, privacy, and export review

- Supabase session and PKCE values use `SecureSupabaseAuthStorage` backed by `flutter_secure_storage`; existing Supabase Auth values are migrated from SharedPreferences only after secure writes succeed. Failed migration retains the legacy value and permits retry. Unrelated preferences survive Auth sign-out. Android disables app backup.
- Progress-photo validation checks MIME, suffix, byte signatures, size, and metadata; JPEG/PNG/WebP privacy tests strip EXIF/text metadata or fail closed on malformed containers. The Supabase object adapter cannot bypass the sanitation lifecycle, and owner folder checks are covered.
- Export archive sharing cleans temporary files after success/failure, surfaces cleanup failure, and permits cleanup retry.
- The trusted account-deletion function is source-inspected by deterministic text-contract tests. Its `@supabase/supabase-js@2` import remains floating and has no Deno lockfile; per Prompt 04, Deno and Supabase CLI are unavailable and staging identity remains unverified. This dependency is not pinned arbitrarily in this local-only prompt.

## Migration and RLS source contracts

`test/contracts/supabase_schema_contract_test.dart` compares migrations 001–015 with pinned source expectations for relation inventory, PostgreSQL types/nullability, keys and constraints, indexes/defaults, owner RLS, grants, PUBLIC/anon revocations, RPC signatures/security/grants, and private Storage. It covers the 20 account-data relations plus the service-only deletion-operation relation. `test/features/account_data/deletion_backend_source_test.dart` checks the deletion freeze, service-only status state, function ownership verification, fixed deletion order, and CLI gateway setting.

The source inventory is ordered with IDs 001–015. No SQL was applied, and deployed schema, RLS, grants, RPC, Storage bucket, and deletion-freeze behavior remain **unverified**.

## Test coverage and verification

| Command | Result |
|---|---|
| Focused auth/session suite (`auth_session_controller_test`, `supabase_auth_repository_test`, password/account, change-password, sign-up, and login/session widget tests) | **61 passed**, exit 0 |
| Final Auth controller/repository recheck after the generic account-change message | **23 passed**, exit 0 |
| Focused authorization/security suite (configuration/initializer, secure storage, profile/workout/cardio/steps/nutrition/hydration/weight/photo repositories, export/sharer/deletion contracts, and schema contract) | **181 passed**, exit 0 |
| `flutter test --concurrency=1` | **701 passed, 1 skipped**, exit 0. The skipped environment test requires compile-time Supabase defines; no local config was read or supplied. |
| `flutter analyze` | `No issues found! (ran in 6.5s)`; exit 0 |
| `dart format --output=none --set-exit-if-changed lib test` | `Formatted 301 files (0 changed)`; exit 0 |
| `git diff --check` | Passed; exit 0. Git emitted only LF-to-CRLF conversion notices for working-copy files; no whitespace errors. |

An intermediate full-suite run had one failure in the Settings sign-out widget test after the Auth fake began carrying a realistic identity: the old expectation kept a protected Settings route mounted after sign-out. The test was corrected to assert the production identity-remount behavior (Login shown, Settings absent, no user name) and to verify the local notification preference remains. The focused correction and final full suite passed.

No test connected to Supabase. Migration contract tests are local source checks, not deployed authorization verification.

## Remaining requirements and limitations

- Live staging project isolation and billing remain unverified; see `docs/reports/phase-16-prompt-04.md`.
- Supabase CLI and Deno are not installed; migrations, deployed Auth/redirect settings, RLS, Storage, Edge Function compatibility/deployment, two-account isolation, export, and deletion remain unverified.
- Physical-device secure-storage/keychain/keystore, backup behavior, native callback handling, and share-sheet integration were not performed.
- No credentials, local Supabase configuration, remote users, emails, remote objects, migrations, or production data were accessed.
- No commit was created; Prompt 06 was not started.

## Files changed

- Production: `lib/features/auth/domain/auth_session_controller.dart`; `lib/features/auth/domain/auth_session.dart`; `lib/features/auth/data/supabase_auth_repository.dart`.
- Tests/fakes: `test/features/auth/domain/auth_session_controller_test.dart`; `test/features/auth/data/supabase_auth_repository_test.dart`; `test/fakes/fake_auth_repository.dart`; `test/features/settings/presentation/settings_page_test.dart`.
- Documentation: this report; `PROJECT_SPEC.md`; `ARCHITECTURE.md`; `IMPLEMENTATION_STATUS.md`; `DEVELOPMENT_LOG.md`.
- Deleted files: none.
