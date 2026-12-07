# Supabase Connection Activation & Authentication UI Fix

**Date:** 2026-12-07  
**Status:** Code-side activation and responsive fixes complete. Live project activation is blocked by the current local key placeholder.

## Root cause

`main()` reads the three compile-time fields (`SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY`, and `SUPABASE_AUTH_REDIRECT_URI`) using matching `String.fromEnvironment` names and passes the result through `SupabaseInitializer`. On success, the app creates a client-backed `SupabaseAuthRepository`; on missing or invalid configuration, it deliberately injects `null` and keeps authentication unavailable.

Inspection of the actual ignored local JSON confirmed the expected field names, a root project URL, and an intentionally empty recovery redirect. The publishable-key field is still a placeholder, so `SupabaseConfig.isValid` rejects it before SDK initialization. That is why the login and registration pages displayed the “configured later” notices. No local config values are reproduced in this report.

The config file remains Git-ignored. No service-role key was introduced. Configuration failures are logged only as sanitized field-level diagnostics.

## Changes

- Added `lib/app/auth_startup.dart` as a small, testable app-composition step: successful Supabase initialization selects `SupabaseAuthRepository`; missing or invalid startup results select the safe unavailable state.
- Updated `lib/main.dart` to use that selection while retaining safe startup diagnostics and passing the optional recovery redirect through the app scope.
- Tightened project URL validation to accept only a root URL (empty path or `/`) with no query or fragment. A `/rest/v1/` endpoint is rejected as a project URL.
- Changed stale “configured later” copy to a useful unavailable-configuration message.
- Changed the branding headers on sign-up, login, password recovery, and password update from fixed horizontal rows to wrapping layouts. At a 150 px viewport, the sign-up form has 102 px inside its page padding and no longer overflows.
- Added tests for valid-startup repository selection, missing-config unavailable behavior, non-root URLs, real Supabase repository use by registration and login without a recovery redirect, and the narrow sign-up viewport.

Files changed for this fix: `lib/app/auth_startup.dart`, `lib/main.dart`, `lib/core/config/supabase_config.dart`, the sign-up/login/recovery/password-update pages, their configuration and widget tests, `README.md`, `ARCHITECTURE.md`, `IMPLEMENTATION_STATUS.md`, and `DEVELOPMENT_LOG.md`.

## Configuration and flow checks

- `String.fromEnvironment` names match the JSON keys exactly.
- The Project URL is expected at its root, without `/rest/v1/`.
- An empty `SUPABASE_AUTH_REDIRECT_URI` is valid for startup, registration, and login. Recovery itself still requires a supported configured redirect before dispatching an operation.
- Existing fake-repository, session-gate, logout, and recovery tests remain network-independent.
- The ignored local JSON was verified with Git's ignore check. Its values were not printed or copied into this report.

## Verification results

- `flutter pub get` — completed.
- `dart format lib test` — completed; no remaining formatting changes.
- `flutter analyze` — no issues found.
- `flutter test` — all 63 tests passed.
- Live Supabase connectivity — **not verified**. The local publishable key is still a placeholder, so no network request was attempted. No test account was created and no email was sent.

## Remaining step

Replace the placeholder publishable key in the ignored `config/supabase.local.json` with the publishable key from the intended Supabase project, keeping `SUPABASE_URL` at the project root. Then run `flutter run --dart-define-from-file=config/supabase.local.json` and verify login and registration against the project. Recovery additionally needs a chosen app callback, platform link handling, and the matching Supabase redirect allowlist entry.

No account was created, no live request or recovery email was sent, and no commit was created.

Two working-tree changes to `.gitignore` and `config/supabase.example.json` existed before this task and were preserved. The example-file change contains project-specific settings; keep those out of the placeholder template before committing. No values from it were copied into this report.
