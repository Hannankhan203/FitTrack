# FitTrack — Complete Supabase Configuration & Runtime Failure Audit

**Audit date:** 2026-12-15  
**Scope:** Read-only local source, configuration-shape, and existing Flutter Web build-artifact inspection. No Supabase connection was made.

## Executive summary

The current root `.env` is present and contains exactly the four expected, non-empty configuration keys. Its `SUPABASE_URL` is an HTTPS URL whose path is `/rest/v1`. The active `SupabaseConfig` validator accepts a Supabase project-root URL (no path); it rejects this URL. Consequently, when this `.env` is loaded, `SupabaseInitializer` returns an unavailable result before calling `Supabase.initialize`. The repository scope then supplies no real Supabase authentication repository, and the login screen displays its generic unavailable message.

This is a confirmed source/configuration incompatibility and is sufficient to explain why the active implementation cannot initialize Supabase from the current `.env`. The exact cause for a particular already-running Chrome instance cannot be proven without its sanitized debug diagnostic: the existing `build/web` artifact is stale and has no bundled `.env`, so that artifact could instead fail earlier while loading the asset. A fresh Flutter Web build was attempted but did not complete in this environment.

**Smallest recommended correction (not performed):** correct only the `SUPABASE_URL` value in the existing local `.env` so it is the project-root URL, retaining its existing scheme and host and removing the `/rest/v1` path. Do not copy or change the publishable key or redirect values. Then rebuild/relaunch Web and check only the sanitized setup category/message if initialization remains unavailable. This audit did not verify the URL/key association against Supabase.

## Configuration inventory

| Item | Observed status | Runtime consequence |
|---|---|---|
| Root `.env` | Exists; four expected keys exactly once; all are non-empty. Values were not printed. | Current runtime source. |
| `SUPABASE_URL` | HTTPS and host are present, but path is `/rest/v1`; does not satisfy the project-root URL validator. | Invalid URL configuration; initialization stops before SDK call. |
| `SUPABASE_PUBLISHABLE_KEY` | Present, non-empty, no surrounding whitespace, and matches the `sb_publishable_` shape. | Format validation passes. Its association with the URL/project was not independently verified. |
| `SITE_URL` | Present and absolute-URI-shaped; current config validation accepts its form. | Used in callback recognition/config validation; not a Supabase SDK initialization argument. |
| `REDIRECT_URL` | Present and absolute-URI-shaped; current config validation accepts its form. | Used for signup/recovery redirect flow and callback recognition. |
| `config/supabase.local.json` | Exists, is ignored by Git, and parses. Its URL is project-root-shaped. Its host matches the `.env` host; its publishable-key, site, and redirect values compare equal to the corresponding `.env` entries. No values are included here. | Not read by the current app. It cannot override or repair the `.env` asset. The historical association of either key with a project was not remotely checked. |
| Git ignore | `.env` and `config/supabase.local.json` are ignored. | Local values are not intended for Git tracking. |
| Flutter asset declaration | `pubspec.yaml` lists `.env` under assets. | Correct source-level declaration for rootBundle loading. |

The prior `--dart-define-from-file`/PowerShell launcher arrangement is superseded by the current asset-loading implementation. The old launcher and example JSON files are deleted in the existing worktree changes; this audit preserved those changes. The local JSON remains but is not a second active source. The active app has no `String.fromEnvironment` configuration path.

## Startup and authentication trace

1. `lib/main.dart` calls `WidgetsFlutterBinding.ensureInitialized()`.
2. Before constructing the application/repositories, startup awaits `loadSupabaseForStartup`.
3. `SupabaseEnvironmentLoader` reads the root `.env` through `rootBundle.loadString('.env')`. The loader caches its in-flight/completed load future, parses only the four allowed keys, and converts asset/parse failures into a sanitized invalid configuration. It does not print raw values or exceptions.
4. `SupabaseConfig` validates the URL, publishable-key format, site URL, and redirect URI. `_isSupportedProjectUrl` rejects a non-root URL. With the current `.env` URL, validation fails.
5. `SupabaseInitializer.initialize` checks `config.isValid` first. For this failure it returns a sanitized `invalidUrl` setup result without calling `_initializeWithSupabase` or `Supabase.initialize`.
6. `auth_startup.dart` selects the real `SupabaseAuthRepository` only when initialization succeeded. With initialization unavailable, repository selection remains null/unavailable.
7. `AuthSessionController` transitions to `AuthSessionStatus.unavailable`; the auth gate presents the Login page. Login and signup render the generic message, “Supabase authentication is currently unavailable. Check your Supabase configuration and try again.”

The failure is therefore not evidence of a bad account or a lost session. A configuration rejection prevents the SDK from starting and prevents session restoration from being attempted. This audit did not inspect, clear, or alter local session data.

### SDK and redirect compatibility

The locked `supabase_flutter` package is version 2.18.3. The initializer passes the validated project URL and publishable key to `Supabase.initialize` and configures secure auth storage plus the callback predicate. The configured `SITE_URL` and `REDIRECT_URL` are not silently discarded: the former participates in validation/callback matching, while the latter is used by signup confirmation and password recovery redirect requests and callback recognition. The SDK initializer does not take a site URL argument. No OAuth sign-in method was found in the inspected auth implementation; this report makes no claim about an OAuth flow that is not present.

## Error reporting and diagnostic visibility

`SupabaseInitializer` classifies invalid configuration before SDK initialization. `main.dart` reports a sanitized `SupabaseSetupError` in debug mode; raw SDK exceptions and credentials are not emitted. The UI intentionally collapses setup failures to a generic unavailable message, so the screen alone does not identify whether the cause was an invalid URL, missing asset, SDK exception, or another initialization failure. For the current source and `.env`, the deterministic expected safe diagnostic is the `invalidUrl` category and the validator's URL-format guidance. No actual Chrome console output was supplied or captured in this audit.

## Flutter Web asset finding

Although `pubspec.yaml` declares `.env`, the existing `build/web/assets/AssetManifest.bin.json` does not contain `.env`, and `build/web/assets/.env` is absent. The manifest timestamp is 2026-12-14 11:40:13, earlier than the current `.env` (2026-12-15 22:55:40) and current `pubspec.yaml` (2026-12-15 20:54:50). This establishes that the on-disk Web artifact is stale relative to the current asset declaration. It does not establish what a successful fresh build would bundle.

The current environment-loader tests use a fake in-memory asset bundle; they verify parser/configuration/startup behavior but do not prove that a fresh Web build packages `.env`.

## Verification attempted

Each Flutter command below was run separately with the local Flutter executable. Each produced no output and no Flutter/Dart/Chrome process was visible during the bounded observation; it was interrupted and returned exit code 1. These are **unverified**, not passing results.

| Command | Result |
|---|---|
| `C:\flutter\bin\flutter.bat --suppress-analytics test --concurrency=1 test/core/config/supabase_config_test.dart test/core/config/supabase_config_environment_test.dart test/core/services/supabase_initializer_test.dart test/app/auth_startup_test.dart` | Interrupted after no output/process activity; exit code 1; unverified. |
| `C:\flutter\bin\flutter.bat --suppress-analytics analyze` | Interrupted after no output/process activity; exit code 1; unverified. |
| `C:\flutter\bin\flutter.bat --suppress-analytics build web --debug --no-pub` | Interrupted after no output/process activity; exit code 1; unverified. |

Static source inspection and safe local metadata comparisons completed. No successful fresh Flutter test, analyzer, or Web build was obtained during this audit. No live run was started, to avoid making an unrequested Supabase request during a read-only diagnosis.

## Findings and confidence

### Confirmed

- The current `.env` URL has a `/rest/v1` path and the active validator rejects any non-root project URL.
- The initializer returns unavailable before the Supabase SDK call when config is invalid.
- Repository selection then cannot provide the real Supabase auth repository, and the auth UI shows the generic unavailable message.
- The existing Web build artifact predates the asset declaration/current `.env` and does not bundle `.env`.
- The ignored local JSON has a root-shaped URL but is not used by the current app.
- `.env` values, publishable key, and redirect values were not emitted in command output or this report.
- No source code, local configuration, migration, or test was modified by this audit. Only the requested report was created.

### Not established

- Which failure path the user's currently open Chrome instance took. It could be running the stale artifact (asset-load failure) or a newer build that loads `.env` and rejects its URL. A sanitized debug setup diagnostic from that exact run or successful clean rebuild is needed to distinguish them.
- Whether the existing URL and publishable key belong to the expected Staging project. No remote request was made, and project association must not be inferred from matching host shape alone.
- Whether a successful fresh Chrome build and run now works after the URL correction. Build/test/analyze commands stalled and were interrupted.

## Recommended next steps

1. In the user's local `.env`, remove only the `/rest/v1` path from `SUPABASE_URL`, preserving its project host and all other values. The Supabase client expects the project root URL; `/rest/v1` is an API endpoint path, not the project base URL.
2. Rebuild and launch from the project root using the normal Web run command so Flutter regenerates the asset manifest. Verify `.env` is included in the generated asset manifest without printing its contents.
3. If authentication remains unavailable, capture the sanitized debug `SupabaseSetupError` category/message from that same launch. Do not include URL, key, token, or raw exception values.
4. Rerun the focused configuration/startup tests, analyzer, and Web build in an environment where Flutter commands complete. Confirm session restoration only after successful SDK initialization; do not sign out or reset session state.

## Files inspected and changed

Inspected: `.env` (key names/status and structural validation only), `config/supabase.local.json` (structural comparison only), `.gitignore`, `pubspec.yaml`, `pubspec.lock`, `lib/main.dart`, `lib/core/config/supabase_config.dart`, `lib/core/config/supabase_environment_loader.dart`, `lib/core/services/supabase_initializer.dart`, `lib/app/auth_startup.dart`, auth repository/session/controller and Login/signup/recovery implementation, relevant configuration/startup tests, generated Web asset manifest metadata, and prior launcher documentation/history.

Changed: `docs/reports/FITTRACK_COMPLETE_SUPABASE_CONFIGURATION_RUNTIME_AUDIT_REPORT.md` only.

No Supabase connection, remote database/Storage operation, authentication/account operation, migration, or application/configuration change was performed.
