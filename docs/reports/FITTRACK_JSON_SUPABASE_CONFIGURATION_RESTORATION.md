# FitTrack JSON Supabase Configuration Restoration

**Date:** 2026-12-17  
**Scope:** Local configuration architecture and Flutter startup

## Summary

FitTrack now loads Supabase client configuration from the existing Git-ignored Flutter asset `config/supabase.local.json`. Startup awaits that asset and validates its contents before calling `Supabase.initialize`. The root `.env` is neither read nor bundled by the application and is not required to launch. The existing local JSON file and its values were preserved.

The earlier failure was caused by the active dotenv parser rejecting a standalone non-assignment line in the local `.env`. That failure prevented Supabase initialization and therefore prevented session restoration from starting. Restoring the previously used JSON asset avoids making that malformed dotenv file part of startup.

## Existing JSON schema discovered

The ignored file contained exactly four non-empty string fields:

- `SUPABASE_URL`
- `SUPABASE_PUBLISHABLE_KEY`
- `SITE_URL`
- `REDIRECT_URL`

The file was inspected without printing values. Its four fields and contents were left unchanged. Git ignore checks confirmed both `config/supabase.local.json` and `.env` are ignored. The JSON asset itself is client-visible after bundling, so it must contain only the public Supabase publishable key and non-secret URL settings. No service-role key, Secret key, or database password was added or used.

## Implementation and startup order

`SupabaseEnvironmentLoader` now reads `config/supabase.local.json` using Flutter's `AssetBundle.loadString` and Dart's `jsonDecode`. A loader instance coalesces concurrent reads. `main()` calls `loadSupabaseForStartup`, which awaits the loader and passes the resulting `SupabaseConfig` to `SupabaseInitializer`. The initializer rejects invalid configuration before invoking the Supabase client factory or SDK initialization.

The supported schema allows exactly the existing four names. `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY`, and `SITE_URL` are required strings; `REDIRECT_URL` is optional to preserve the established fallback behavior. Unknown fields and non-string values fail closed. Parsed-but-missing required fields are retained as missing values so validation reports only the fields actually absent. Asset unavailable, malformed JSON, invalid schema, and field validation have separate safe errors; exception text and configuration values are not included.

`SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY` configure the client. `SITE_URL` remains required and validated, and participates in existing Auth callback recognition because the Flutter SDK does not expose a separate site-URL initialization parameter. `REDIRECT_URL`, when supplied, continues to configure signup, recovery, and callback matching. If absent, signup keeps its SDK default while the existing app callback remains the recovery/callback fallback. Secure auth storage and session restoration code were preserved.

The Flutter asset declaration in `pubspec.yaml` now points to the JSON file rather than `.env`, covering Web and supported Flutter asset targets. No dependency was added and no compile-time configuration defines were restored.

## Files inspected

- `config/supabase.local.json` (schema and ignore status only; values not disclosed)
- `pubspec.yaml`, `.gitignore`
- `lib/core/config/supabase_environment_loader.dart`
- `lib/core/config/supabase_config.dart`
- `lib/core/services/supabase_initializer.dart`
- `lib/core/errors/supabase_setup_error.dart`
- `lib/main.dart`, `lib/app/auth_startup.dart`, and relevant authentication startup wiring
- Configuration, initializer, authentication, widget startup, and account-deletion source-contract tests
- Existing configuration documentation in `README.md`, `ARCHITECTURE.md`, `PROJECT_SPEC.md`, `IMPLEMENTATION_STATUS.md`, and prior reports

## Files changed for this restoration

- `lib/core/config/supabase_config.dart` — added distinct JSON asset, parse, and schema failure categories; validation now avoids cascading “all fields missing” messages after parse failures.
- `lib/core/config/supabase_environment_loader.dart` — replaced dotenv parsing with the canonical JSON asset decoder and existing-field validation.
- `lib/core/errors/supabase_setup_error.dart` — updated safe setup error categories to describe JSON loading.
- `lib/core/services/supabase_initializer.dart` — maps JSON/configuration failures to the typed setup error categories.
- `lib/main.dart` — startup documentation and configuration path reflect awaited JSON loading.
- `pubspec.yaml` — bundles `config/supabase.local.json` instead of `.env`.
- `test/core/config/supabase_config_environment_test.dart` — added JSON success, missing asset, malformed JSON, precise missing-field, unsupported schema/type, invalid values, callback, fallback, and startup ordering coverage.
- `test/widget_test.dart` — startup-unavailable fixture now simulates an unavailable asset.
- `test/features/account_data/deletion_backend_source_test.dart` — source contract now verifies the JSON asset and JSON decoder.
- `README.md`, `ARCHITECTURE.md`, `PROJECT_SPEC.md`, `IMPLEMENTATION_STATUS.md` — current local setup and startup architecture now name JSON as the sole source; previous dotenv documentation is identified as historical/superseded where applicable.
- `DEVELOPMENT_LOG.md` — dated implementation and verification entry.
- `docs/reports/FITTRACK_JSON_SUPABASE_CONFIGURATION_RESTORATION.md` — this report.

The worktree contained unrelated existing authentication diagnostic/fix changes before this restoration. Those were preserved and are not represented as part of this restoration's implementation scope. No application behavior outside configuration loading/startup was intentionally changed here.

## Verification results

Commands ran from the FitTrack repository root. Windows SDK commands used the installed Flutter/Dart SDK; no remote Supabase command was run.

| Check | Command | Result |
|---|---|---|
| Local JSON shape | PowerShell JSON parse and field/type/non-empty checks (values suppressed) | Passed: four expected string fields, all non-empty; absolute URL/site/redirect syntax checks passed |
| Git ignore | `git check-ignore -v config/supabase.local.json .env` | Passed: both paths are ignored |
| Dependency resolution | `C:\flutter\bin\flutter.bat --suppress-analytics pub get --offline` | Exit 0, `Got dependencies!`; no dependency upgrades requested |
| Focused config/startup/auth regression | `C:\flutter\bin\flutter.bat --suppress-analytics test --concurrency=1 test/core/config/supabase_config_environment_test.dart test/core/services/supabase_initializer_test.dart test/features/auth/data/supabase_auth_repository_test.dart test/features/auth/presentation/login_session_test.dart test/features/auth/presentation/sign_up_page_test.dart test/core/config/supabase_config_test.dart test/widget_test.dart` | Exit 0, **91 passed** |
| Full test suite | `C:\flutter\bin\flutter.bat --suppress-analytics test --concurrency=1` | Exit 0, **823 passed, 0 failed** |
| Analyzer | `C:\flutter\bin\flutter.bat --suppress-analytics analyze` | Exit 0, **No issues found** |
| Formatting | `C:\flutter\bin\cache\dart-sdk\bin\dart.exe format --output=none --set-exit-if-changed lib test` | Exit 0, **319 files, 0 changed** |
| Web debug build | `C:\flutter\bin\flutter.bat --suppress-analytics build web --debug` | Exit 0, built `build/web` in **105.7 seconds**; `image 4.3.0` emitted existing Wasm dry-run lint warnings, not a build failure |
| Web asset inclusion | PowerShell `Test-Path build/web/assets/config/supabase.local.json` | Passed: asset present |
| Patch whitespace | `git diff --check` | Exit 0; Git emitted working-copy LF-to-CRLF normalization warnings only |

The first formatter and first focused-test attempts in the restricted execution context produced no output and were stopped; they were retried with normal-user SDK access and completed successfully. `flutter analyze` initially remained at its startup line but completed successfully after 87.6 seconds. These attempts did not modify configuration values.

## Remaining limitations

- The Web debug build proves compilation and asset packaging, not runtime loading or successful authentication in Chrome.
- No live Supabase request, browser authentication, email delivery, callback round-trip, or session restoration against a remote project was performed. Actual Chrome authentication startup was **not verified**.
- The project owner must ensure any configured redirect is allow-listed in Supabase Auth settings; this task did not inspect or change remote settings.
- Existing `.env` remains on disk and ignored, but is inert for application startup. It was not deleted or modified.

**Status:** JSON configuration restoration is implemented and local automated/build verification passed. Chrome runtime authentication remains unverified. No remote Supabase operation, migration, account change, or commit occurred.
