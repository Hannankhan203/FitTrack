# Authentication Phase Prompt 01 — Supabase Setup & Authentication Architecture

**Implementation date:** 2026-12-07

## Executive summary

Added the official `supabase_flutter` SDK (resolved as 2.18.3) and a configuration/initialization foundation for the existing FitTrack shell. URL and publishable key values come from Dart compile-time defines. Startup validates configuration, initializes the SDK only when values are valid, and still launches FitTrack with a sanitized debug diagnostic if configuration is missing, invalid, or SDK setup fails. A client-backed `AuthRepository` is injected below the app root. No real project credentials were used, and no user-facing authentication flow or fitness feature was added.

## Supabase integration architecture

- `SupabaseConfig` reads `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY` through `String.fromEnvironment`, validates remote HTTPS/local HTTP URLs, rejects placeholders and keys without the modern `sb_publishable_` prefix, and redacts its string representation.
- `SupabaseInitializer` is the SDK startup boundary. It returns typed success/unavailable results and accepts an injected client factory so tests construct a local client without using network access.
- `SupabaseSetupError` represents sanitized missing, invalid, and initialization-failure cases. `AuthenticationFailure` defines safe categories for future repository operations; no authentication calls are implemented in this prompt.
- `SupabaseAuthRepository` in the feature data layer wraps the SDK's auth client. `AuthRepositoryScope` provides the optional repository to descendants without UI code accessing the global Supabase singleton.
- Initialization failures do not prevent the existing shell from starting. Debug diagnostics contain only field names or a generic failure explanation, not config values or SDK exception text.

## Dependency and version

- Added `supabase_flutter: ^2.18.3` and resolved it as 2.18.3 in `pubspec.lock`.
- This stable release declares a minimum Dart SDK of 3.9, compatible with the project's Dart 3.13.5 SDK. No additional direct package was added.
- The SDK is initialized through the official `Supabase.initialize(url: ..., publishableKey: ...)` API.

## Configuration and security decisions

- Values are supplied using `--dart-define-from-file`, not an `.env` runtime loader.
- `config/supabase.example.json` contains placeholders only. Developers copy it to `config/supabase.local.json`; that local file is ignored by Git.
- Only the client-side publishable key is supported by the documented setup. No secret/service-role key is requested, stored, or logged.
- The publishable key is packaged with a client build and is not treated as a secret. Supabase Row Level Security policies must protect data before database access is implemented.
- URLs and keys are excluded from `toString` and setup errors. SDK exception text is not copied into startup diagnostics.
- No Supabase project, tables, migrations, or dashboard settings were changed.

## Startup behavior

`main()` initializes Flutter and installs the error hook, reads compile-time config, and calls `SupabaseInitializer`. With valid values, the SDK initializes and its client is wrapped in `SupabaseAuthRepository`. Otherwise FitTrack starts with no repository and prints a safe configuration diagnostic in debug mode. The current navigation shell and five destinations are unchanged.

## Files created, modified, and removed

**Created:** `config/supabase.example.json`, `lib/core/config/supabase_config.dart`, `lib/core/errors/supabase_setup_error.dart`, `lib/core/services/supabase_initializer.dart`, `lib/features/auth/data/supabase_auth_repository.dart`, `lib/features/auth/presentation/auth_repository_scope.dart`, `test/core/config/supabase_config_test.dart`, `test/core/services/supabase_initializer_test.dart`, `docs/reports/PROMPT_01_SUPABASE_FOUNDATION.md`.

**Modified:** `.gitignore`, `AGENTS.md`, `README.md`, `PROJECT_SPEC.md`, `ARCHITECTURE.md`, `DEVELOPMENT_LOG.md`, `IMPLEMENTATION_STATUS.md`, `pubspec.yaml`, `pubspec.lock`, `lib/main.dart`, `lib/app/fit_track_app.dart`, `test/widget_test.dart`, `linux/flutter/generated_plugin_registrant.cc`, `linux/flutter/generated_plugins.cmake`, `macos/Flutter/GeneratedPluginRegistrant.swift`, `windows/flutter/generated_plugin_registrant.cc`, `windows/flutter/generated_plugins.cmake`.

**Removed:** None. Flutter regenerated desktop plugin registrants during dependency resolution; no platform identifiers, permissions, signing settings, or other platform configuration were manually changed.

## Tests and verification

- `flutter pub get`: completed successfully. Five transitive packages have newer versions outside current constraints.
- `flutter analyze`: passed with no issues.
- `flutter test`: passed; all 14 tests passed, covering required/malformed/placeholder configuration, publishable-key validation, safe error handling, injected no-network initialization, startup without credentials, navigation, themes, and narrow layout/state retention.
- No real Supabase project connection was attempted or verified. No Android build was performed.

## Manual Supabase dashboard steps still required

1. Create or select the Supabase project to use for FitTrack.
2. In the project dashboard, open the **Connect** dialog or **Settings → API Keys** and obtain the **Project URL** and **publishable key**. Do not obtain or use a secret/service-role key.
3. Copy `config/supabase.example.json` to `config/supabase.local.json`, then replace both placeholders with those two values.
4. Keep Row Level Security enabled and configure suitable policies before any feature accesses user data. This prompt creates no tables or policies.

## Exact local run and real-connection verification steps

Run from the repository root after editing the ignored local file:

```sh
flutter run --dart-define-from-file=config/supabase.local.json
```

This initializes the Supabase Flutter SDK but does not perform a project health request or authentication operation, so a successful app launch alone does not verify remote reachability. Once a future approved auth flow exists, perform a harmless real auth request such as the chosen email sign-in flow and verify the expected Supabase response. Do not paste keys into source files, reports, or chat.

## Known limitations

- Real SDK initialization against the user's project remains unverified because no URL/key has been configured.
- No registration, login, logout, session persistence/observation, email verification, password reset/update, account management, or deletion is implemented.
- No database tables, RLS policies, or migrations are created by this prompt.
- The auth repository currently exposes the SDK auth client as a boundary; operation-specific methods will be added with their corresponding approved flows.
- Without config, the app launches without an auth repository. A future auth screen must handle that unavailable state before invoking auth operations.

## Exact next steps to complete the real connection

Obtain the project URL and publishable key from the selected Supabase project, place them in the ignored `config/supabase.local.json`, run the command above, and observe the absence of a setup diagnostic. Then, in a separately approved authentication-flow prompt, issue a real Supabase Auth request and validate its response. The project URL and publishable key are the only connection values needed for this client foundation.
