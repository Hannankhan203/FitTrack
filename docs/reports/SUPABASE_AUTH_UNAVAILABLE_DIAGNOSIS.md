# Supabase Authentication Unavailable Diagnosis

**Date:** 2026-12-07  
**Diagnosis:** The local publishable-key value is a placeholder; configuration validation rejects it before the Supabase SDK is initialized.

## Exact runtime path

1. `main()` reads `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY`, and `SUPABASE_AUTH_REDIRECT_URI` through `SupabaseConfig.fromEnvironment()`.
2. The ignored local JSON was checked without reproducing values. It contains the expected field names, a valid root URL, and an empty recovery redirect. The key is present but is still a placeholder and does not match the accepted publishable-key format.
3. The validator accepts Supabase's current `sb_publishable_<22-char-random>_<8-char-checksum>` format. The local key is rejected, so the initializer returns `invalidPublishableKey` without calling `Supabase.initialize`.
4. `authRepositoryForStartup()` converts that unavailable result to `null`; `FitTrackApp` passes it through `AuthRepositoryScope`; login and registration then display the unavailable state.

That is the reason the real `SupabaseAuthRepository` is not available. The project’s email provider and confirmation settings are downstream of client initialization and are not involved in this failure.

The UI string in this source now explicitly says “Supabase.” A Firebase-referencing message does not occur anywhere in the app source or tests, so that exact text is from an older build or a different checkout. Restart/rebuild the app from this workspace after correcting the local key.

## Initialization and diagnostics

`SupabaseInitializer` catches SDK `Exception`s and converts them to the sanitized `initializationFailed` result. It does not expose the raw exception. Before this correction, debug logs showed only the safe message; they now include the safe category name as well as the sanitized message. Invalid configuration is categorized as missing/invalid URL, missing/invalid publishable key, invalid recovery redirect, or general invalid configuration. No URL, key, token, password, or raw SDK exception is logged.

When validation succeeds, `_initializeWithSupabase` passes `config.url` and `config.publishableKey` directly to `Supabase.initialize`. The injected-factory regression test verifies that the same `SupabaseConfig` instance reaches this boundary. The current local key fails validation, so this code path was not reached with local project values and live connectivity was not tested.

## Related authentication behavior

- A registration response without a session is treated as successful registration requiring email confirmation. It is not reported as a failed account creation.
- Ordinary login and registration do not require a recovery redirect. Password recovery still requires one.
- A valid initialized client selects `SupabaseAuthRepository`; missing or invalid config retains the safe unavailable state.
- No dashboard settings were changed, no test account was created, and no email or Supabase request was sent.

## Verification

- `flutter pub get` — completed.
- `dart format lib test` — completed.
- `flutter analyze` — no issues found.
- `flutter test` — all 63 tests passed; the compile-time config test is skipped without defines.
- `flutter test --dart-define-from-file=config/supabase.local.json test/core/config/supabase_config_environment_test.dart` — passed. This verified that the local JSON reaches the compile-time config reader and that current invalid config is categorized as an invalid publishable key. The test uses an injected client factory and made no network request.

## Next step

Replace the placeholder value in the ignored `config/supabase.local.json` with the project's publishable key from Supabase, then restart with `flutter run --dart-define-from-file=config/supabase.local.json`. This diagnosis deliberately does not treat configuration validation or repository construction as proof of live connectivity.

Supabase documents the current key shape in its [self-hosted auth key reference](https://supabase.com/docs/guides/self-hosting/self-hosted-auth-keys) and distinguishes publishable keys from privileged secret keys in its [API key guide](https://supabase.com/docs/guides/getting-started/api-keys).

No commit was created.

## Follow-up verification — 2026-12-14

The diagnosis above records the local configuration state checked on 2026-12-07. On 2026-12-14, the ignored local JSON was rechecked without revealing values: it parses, contains all expected application keys, and its URL and publishable key pass the current validators. The compile-time environment test passed with that file. Therefore the earlier placeholder-key finding is historical and does not describe the current local file.

The checked IntelliJ `main.dart` run configuration contains no `--dart-define-from-file` argument. Launching with that configuration or plain `flutter run` omits the compile-time settings and recreates the unavailable-auth state. The exact command is `flutter run --dart-define-from-file=config/supabase.local.json`. No Flutter or Chrome process was visible from the diagnostic shell, so the arguments used by a particular running instance could not be confirmed.

Read-only GET checks to the project Auth health and public settings endpoints returned HTTP 200; the settings indicated email auth and new sign-ups are enabled. No account action was performed. PostgREST schema and Storage bucket checks did not establish deployed state (HTTP 401 and 400). The user reports that the Table Editor and Storage list are empty. No migration or bucket operation was performed. Full details and verification results are in `docs/reports/SUPABASE_CONFIGURATION_INTEGRATION_READINESS.md`.
