# FitTrack — Complete Supabase `.env` Integration Report

**Date:** 2026-12-15  
**Status:** Implemented; automated CLI verification is blocked by the current Flutter/Dart command stall.

## Root cause and configuration history

`SupabaseConfig` previously read `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY`, and an optional redirect through Dart compile-time defines. A root `.env` file is not read automatically by Flutter or by `String.fromEnvironment`, so ordinary `flutter run -d chrome` started with empty URL/key settings and selected the sanitized unavailable-auth startup state.

The repository previously also had an ignored `config/supabase.local.json`, a tracked JSON example, and `tool/run_staging.ps1` that converted local JSON fields into compile-time defines. This correction replaces those competing active paths with one application-loaded root `.env`. The existing ignored `config/supabase.local.json` was not modified or read by application code; its previously inspected project URL differed from `.env`, so it was not used as a source of truth.

## Implementation and startup order

`pubspec.yaml` declares the root `.env` as a Flutter asset. `SupabaseEnvironmentLoader` reads it through `rootBundle.loadString` on Chrome and supported Flutter targets. One loader instance memoizes its Future so concurrent consumers cannot start duplicate reads. The parser handles the current dotenv assignment format, optional quoted values, comments, CRLF, and BOM; it accepts only the four approved public client/Auth keys. Duplicate keys, malformed lines, unknown keys, or an unavailable asset fail closed without returning raw loader exceptions or values.

Startup now follows:

1. `WidgetsFlutterBinding.ensureInitialized()` and app error hook installation.
2. Await root `.env` asset loading and parse/validate all fields.
3. `SupabaseInitializer.initialize(config)` validates before invoking the SDK boundary.
4. On success, `Supabase.initialize(url: config.url, publishableKey: config.publishableKey)` runs once; on failure, startup receives a sanitized unavailable result and does not create authenticated repositories.
5. Build repositories from the initialized client, then mount `FitTrackApp` and its auth gate/session restoration.

`loadSupabaseForStartup` is an injectable startup seam for testing the ordering without a live project or network request.

## Four variable roles

| Variable | Application use |
|---|---|
| `SUPABASE_URL` | Validated project root URL passed unchanged to `Supabase.initialize`. |
| `SUPABASE_PUBLISHABLE_KEY` | Validated modern `sb_publishable_...` public client key passed unchanged to `Supabase.initialize`. |
| `SITE_URL` | Retained as explicit Auth site-origin configuration, required and validated as an absolute HTTPS or localhost HTTP URL. The Flutter SDK has no separate `siteUrl` initialization parameter. Callback recognition accepts this configured origin if it returns Auth callback parameters. |
| `REDIRECT_URL` | Validated explicit signup confirmation and password recovery redirect through the existing auth scope/repository flow. It is also used for Supabase auth callback matching. When unset, the established app callback remains the recovery/callback fallback; signup does not invent or send an explicit redirect. |

The application currently has no OAuth sign-in action, but the Supabase callback predicate remains in the SDK initialization options and now recognizes the configured redirect and site origin. This preserves current callback-exchange behavior while applying the existing four-field configuration. No Supabase Auth settings or redirect allow-list were changed or verified.

## Environment and public-data safety

The root `.env` was inspected without printing or copying values. The verification confirmed exactly four expected nonempty entries, HTTPS URL structure, publishable-key shape, and absolute site/redirect URI structure. Values were left unchanged. `.gitignore` already ignores both `.env` and the obsolete local JSON file. Only those four public client/Auth fields may be in `.env`: Flutter asset contents are bundled and readable by application users. Never place a Supabase Secret/service-role key, database password, or other privileged value in `.env`. The parser rejects unknown keys, but that rejection occurs at runtime after the asset has been bundled; therefore the file itself must remain limited to the allowed public values.

No secret, URL, publishable key, SITE_URL value, or REDIRECT_URL value is reproduced in this report or test output.

## Files inspected

- `.env` (structure/validation only; values not emitted)
- `.gitignore`
- `pubspec.yaml`, `pubspec.lock`
- `lib/core/config/supabase_config.dart`
- `lib/core/services/supabase_initializer.dart`
- `lib/main.dart`, `lib/app/fit_track_app.dart`, `lib/app/auth_startup.dart`
- `lib/features/auth/presentation/auth_repository_scope.dart`
- `lib/features/auth/presentation/sign_up_page.dart`
- `lib/features/auth/presentation/forgot_password_page.dart`
- `lib/features/auth/domain/auth_session_controller.dart`
- `lib/features/auth/data/supabase_auth_repository.dart`
- `test/core/config/supabase_config_test.dart`
- `test/core/config/supabase_config_environment_test.dart`
- `test/core/services/supabase_initializer_test.dart`
- `test/app/auth_startup_test.dart`
- `test/widget_test.dart`
- `test/features/account_data/deletion_backend_source_test.dart`
- `README.md`, `ARCHITECTURE.md`, `PROJECT_SPEC.md`, `IMPLEMENTATION_STATUS.md`, `DEVELOPMENT_LOG.md`
- `docs/reports/FITTRACK_STAGING_LAUNCHER_REPORT.md` (marked superseded)
- Legacy `config/supabase.example.json`, `config/supabase.local.example.json`, and `tool/run_staging.ps1`

## Files changed

- `pubspec.yaml` — declare `.env` asset.
- `lib/core/config/supabase_config.dart` — include `SITE_URL`, loader failure state, validation, and configured callback recognition.
- `lib/core/config/supabase_environment_loader.dart` — new restricted dotenv asset parser and one-read loader.
- `lib/core/services/supabase_initializer.dart` — use callback recognition covering `REDIRECT_URL` and `SITE_URL`, and classify environment-load failure safely.
- `lib/main.dart` — load environment before client initialization and expose an injectable deterministic startup boundary.
- `test/core/config/supabase_config_environment_test.dart` — test all four values, one-time load, startup ordering, redirect/site callback handling, and fail-closed conditions.
- `test/core/config/supabase_config_test.dart` — test required/invalid site URL handling; removed the obsolete compile-time environment expectation.
- `test/features/account_data/deletion_backend_source_test.dart` — replace the deleted JSON-example source assertion with a contract check for the `.env` loader's allowed public keys and rejection of unapproved keys.
- `test/widget_test.dart` — injects a missing-asset loader for the existing “app remains available with missing configuration” test.
- `README.md`, `ARCHITECTURE.md`, `PROJECT_SPEC.md`, `IMPLEMENTATION_STATUS.md`, `DEVELOPMENT_LOG.md` — document the single root `.env` startup path and safety boundary.
- `docs/reports/FITTRACK_STAGING_LAUNCHER_REPORT.md` — marked as superseded historical setup documentation.
- `config/supabase.example.json` — removed obsolete compile-time example.
- `config/supabase.local.example.json` — removed obsolete JSON launcher example.
- `tool/run_staging.ps1` — removed obsolete staging JSON-to-define launcher.
- `docs/reports/FITTRACK_STAGING_LAUNCHER_REPORT.md` — retained as historical record; this report supersedes its prior JSON launcher instructions.

The ignored local `config/supabase.local.json` was left untouched. No package dependency was added. The existing dirty workout files from the preceding task were preserved.

## Tests and verification

| Check | Command / outcome |
|---|---|
| Safe `.env` inspection | PowerShell parser checked exact four-key set, nonempty values, publishable-key format, and URL/site/redirect structure. Passed; no values printed. |
| Git ignore | `git check-ignore -v .env config/supabase.local.json` — both ignored. |
| Legacy path search | `rg` confirmed no app or active README reference uses the JSON defines or launcher. Historical reports and development-log chronology retain references as historical evidence. |
| Dependency/asset refresh | `C:\flutter\bin\flutter.bat --suppress-analytics pub get --offline` — no output; no Flutter/Dart process visible; interrupted, exit 1. Asset bundle generation was not verified. |
| Focused config/startup/auth suite | `C:\flutter\bin\flutter.bat --suppress-analytics test --concurrency=1 test/core/config/supabase_config_test.dart test/core/config/supabase_config_environment_test.dart test/core/services/supabase_initializer_test.dart test/app/auth_startup_test.dart test/widget_test.dart test/features/auth/data/supabase_auth_repository_test.dart test/features/auth/presentation/login_session_test.dart test/features/auth/presentation/sign_up_page_test.dart` — no output; no Flutter/Dart process visible; interrupted, exit 1; unverified. |
| `flutter analyze` | `C:\flutter\bin\flutter.bat --suppress-analytics analyze` — no output; no Flutter/Dart process visible; interrupted, exit 1; unverified. |
| Chrome asset/build verification | `C:\flutter\bin\flutter.bat --suppress-analytics build web --debug` — no output; no Flutter/Dart process visible; interrupted, exit 1; unverified. The required normal `flutter run -d chrome` was not attempted because it may connect to the configured Supabase project. |
| Normal launch acceptance | `C:\flutter\bin\flutter.bat --suppress-analytics run -d chrome` — no output; no Flutter/Dart/Chrome process visible; interrupted, exit 1; launch unverified. |
| Dart formatting | `C:\flutter\bin\cache\dart-sdk\bin\dart.exe format lib/core/config/supabase_config.dart lib/core/config/supabase_environment_loader.dart lib/core/services/supabase_initializer.dart lib/main.dart test/core/config/supabase_config_environment_test.dart test/core/config/supabase_config_test.dart test/features/account_data/deletion_backend_source_test.dart test/widget_test.dart` — formatted 2 files, 8 checked, then exited 1 because Dart could not update its telemetry session under the user profile (`Access is denied`). Formatting was applied; command status is not passing. |
| `git diff --check` | Exit 0; no whitespace errors. Git may emit standard LF-to-CRLF normalization notices for modified files. |

No test, analyzer, dependency, Web build, or live-run success is claimed. The current execution environment stalls Flutter/Dart commands before output and denies Dart's telemetry-session timestamp update outside the workspace.

## Limitations and next steps

1. Rerun offline dependency resolution, focused tests, analyzer, and a Web debug build in a functioning local Flutter session. Then verify the requested ordinary Chrome launch locally; that launch may make network requests to whichever project URL is in `.env`.
2. No live Supabase request was made. The `.env` URL and key association, Auth site URL, redirect allow-list, email confirmation, and callback exchange have not been independently verified in this task.
3. Android/iOS asset packaging was not built or device-tested. Flutter asset declaration is cross-platform, but runtime validation still requires platform builds.
4. `SITE_URL` is supplied to Flutter's client-side callback matching because the SDK has no site-URL init parameter. The site URL itself remains a Supabase Auth project setting, which cannot be changed by client initialization.

## Safety confirmation

`.env` values were not exposed. No `.env` value was changed. The ignored local JSON file was not changed. No live Supabase endpoint, database, Storage, Edge Function, user account, credential store, or migration was accessed or modified. No commit or push was created.

## Current-state correction — 2026-12-17

A later inspection supersedes the earlier `.env` structural validation above for the current local file. The current ignored `.env` has assignments for the four expected names, followed by a nonblank standalone line at line 7 that is neither a comment nor a `KEY=value` entry. The strict parser rejects the file as malformed before Supabase initialization. The contents of the line and all variable values were not displayed. The generated Web asset was confirmed to be byte-for-byte identical to the root `.env`, so the current malformed line is present in the client bundle. Review the line locally and ensure it contains no sensitive value before any Web distribution; do not add a privileged key to this asset. The local file remains unchanged. See `FITTRACK_SUPABASE_AUTHENTICATION_UNAVAILABLE_ROOT_CAUSE_AND_FIX.md` for the diagnosis and current verification.

## Superseded by JSON configuration restoration — 2026-12-17

Application startup now uses the existing Git-ignored `config/supabase.local.json`; it no longer reads or requires `.env`. The malformed `.env` line described above is no longer a startup blocker. The JSON asset is the single source and its values were preserved. See `docs/reports/FITTRACK_JSON_SUPABASE_CONFIGURATION_RESTORATION.md` for the current design and verification.
