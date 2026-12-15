# FitTrack Staging Configuration and Launcher Report

> **Superseded on 2026-12-15:** The JSON configuration and `tool/run_staging.ps1` documented below have been removed from the active application workflow. FitTrack now loads the ignored root `.env` asset directly before Supabase initialization. Use the current setup documented in `README.md` and the standalone report `FITTRACK_COMPLETE_SUPABASE_ENV_INTEGRATION_REPORT.md`; do not follow the historical JSON-copy/launcher instructions below.

**Date:** 2026-12-15

## Scope and inspection

- Inspected the root `.env` variable labels and values in memory without printing the values, the ignored Flutter local config, `.gitignore`, README, development log, launcher, and Dart Supabase/auth configuration and usages.
- Searched application and documentation sources for `SITE_URL`, `REDIRECT_URL`, and the existing auth callback compile-time define. The current Dart code does not consume `SITE_URL` or `REDIRECT_URL` by those names. It consumes `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY`, and its existing optional `SUPABASE_AUTH_REDIRECT_URI` compile-time define.
- The `.env` assignments were labeled with space-separated forms rather than the four canonical environment names. The four values were preserved while the assignment names were organized as the exact required identifiers.

## Four-variable handling and URL relationship

The root `.env` and `config/supabase.local.json` now use exactly these four configuration fields:

- `SUPABASE_URL`
- `SUPABASE_PUBLISHABLE_KEY`
- `SITE_URL`
- `REDIRECT_URL`

`SITE_URL` is retained as the base/site URL setting. `REDIRECT_URL` is the distinct explicit auth callback URI. The repository does not derive one from the other or use `SITE_URL` in Flutter auth code; both values were structurally valid absolute URIs and did not share the same scheme/host. The launcher validates and retains `SITE_URL`, and maps a non-empty `REDIRECT_URL` to the application's existing optional redirect Dart define. That bridge preserves the existing Flutter compile-time contract; it does not add a fifth field to `.env` or the local JSON. An empty `REDIRECT_URL` remains allowed and is omitted from the Flutter arguments.

## Staging key association

- The root `.env` `SUPABASE_URL` did **not** match the specified Staging URL. Its publishable key did not match the key already present in the ignored local config.
- Both key values passed only the local `sb_publishable_` shape check; that does not establish project association. No network request or key lookup was made.
- The local `SUPABASE_URL` is the specified Staging URL. Its existing publishable key was preserved without output, but its association with `vqoefwrwvifocvmeahku` remains **unverified**. The user must replace it locally with the Publishable key shown in the FitTrack-Staging Dashboard's API Keys page before relying on a live connection.
- No `SUPABASE_SECRET_KEY`, service-role key, or fifth configuration field was added.

## Implementation

- `config/supabase.local.example.json` contains the Staging URL and safe placeholders for the publishable key, `SITE_URL`, and `REDIRECT_URL`.
- `tool/run_staging.ps1` resolves the project root from `$PSScriptRoot`; requires exactly the four canonical JSON fields; validates non-empty URL, publishable key, and `SITE_URL`; enforces the exact Staging Supabase URL; rejects placeholders and invalid key shape; validates an optional `REDIRECT_URL`; and does not print any values.
- The launcher invokes `C:\flutter\bin\flutter.bat run -d chrome` and passes the current app's URL/key compile-time defines. For a configured callback it passes `REDIRECT_URL` through the existing `SUPABASE_AUTH_REDIRECT_URI` Dart define. It returns Flutter's exit code.
- README explains copying the example, obtaining the Staging Publishable key, preserving the site and redirect values, and launching with `.\tool\run_staging.ps1`.
- The existing `.gitignore` already excludes both `.env` and `/config/supabase.local.json`.

## Files created or modified

- Created: `config/supabase.local.example.json`
- Created: `tool/run_staging.ps1`
- Created: `docs/reports/FITTRACK_STAGING_LAUNCHER_REPORT.md`
- Modified: `README.md`
- Modified: `DEVELOPMENT_LOG.md`
- Modified, ignored: `.env` (canonicalized exactly four assignment names; values preserved)
- Modified, ignored: `config/supabase.local.json` (Staging URL and canonical fields; existing local key preserved; `SITE_URL` and `REDIRECT_URL` preserved from `.env`)
- Not modified: `.gitignore` (the required ignore rules already existed)

## Verification

- `.env` was parsed and checked for exactly four logical variables; values were not printed. Their labels were canonicalized to the specified names.
- Local JSON parsed with exactly the four canonical fields; its URL matched Staging and its key matched the expected publishable-key shape.
- Example JSON parsed and contained the Staging URL plus identifiable placeholders; it remains trackable by Git.
- PowerShell AST parsing of the launcher completed with zero syntax errors.
- Static launcher assertions passed for root resolution, one-time setup instructions, exact Staging URL guard, four-field schema, placeholder checks, explicit Flutter path, `run -d chrome`, argument forwarding, optional redirect mapping, and Flutter exit-code propagation.
- `git check-ignore -v .env config/supabase.local.json` confirmed both local files are ignored; `git ls-files` showed neither is tracked.
- A scan confirmed the existing local publishable-key value is absent from source, examples, README, development log, and report. It was never displayed in terminal output.
- `git diff --check` passed (exit code 0).

## Limits and remaining manual step

The launcher was not executed because it would start Flutter with local configuration and may contact the Staging project. No live Staging connectivity or authentication is claimed. Before launch, manually verify and set the Staging Publishable key in the ignored local config. Also confirm that `SITE_URL` and `REDIRECT_URL` are the intended Staging Auth values and that the callback is allow-listed in Supabase. No remote Supabase operation occurred.
