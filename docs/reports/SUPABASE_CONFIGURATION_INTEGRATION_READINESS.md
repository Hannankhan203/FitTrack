# Supabase Configuration, Integration and Verification Readiness

**Date:** 2026-12-14  
**Scope:** Read-only application/backend integration audit, safe Auth API checks, local dependency/test/build verification.  
**Outcome:** Client configuration and Supabase Auth API reachability are verified. Database and Storage deployment are not verified and remain unapplied.

## Executive summary

- `config/supabase.local.json` exists, parses correctly, has all three application configuration keys, and passes the current URL and publishable-key validators. Values were not printed or copied into this report.
- The repository uses `String.fromEnvironment` and Flutter's `--dart-define-from-file` convention. The local file-based configuration test passed. A read-only GET to Supabase Auth health and public settings returned HTTP 200; the settings response reported email auth and new sign-ups enabled.
- The checked-in IntelliJ `main.dart` run configuration contains only the Dart entry point; it has no Dart-define argument and does not reference the local JSON. Launching with that configuration will make the app start without Supabase. No Flutter/Chrome process was visible to this shell, so the arguments for the specific app instance described by the user could not be observed.
- Supabase initialization and repository selection are wired in source. Invalid compile-time configuration intentionally leaves the app shell available with a null auth repository. SDK initialization exceptions are converted to a sanitized startup error and the debug startup line reports its category.
- The user reports that the remote Table Editor has no tables or buckets. The project has 15 ordered SQL migrations defining the application schema and policies, but they have not been applied. Read-only PostgREST and Storage metadata checks did not establish deployment state (HTTP 401 and 400 respectively). No database or Storage write was attempted.
- No sign-up, sign-in, sign-out, password recovery, account mutation, session reset, migration, bucket creation, or Edge Function deployment was performed.

## Files and areas inspected

- Startup and configuration: `lib/main.dart`, `lib/core/config/supabase_config.dart`, `lib/core/services/supabase_initializer.dart`, `lib/core/errors/supabase_setup_error.dart`, `lib/app/auth_startup.dart`, and `lib/app/fit_track_app.dart`.
- Authentication and persistence: `lib/features/auth/data/supabase_auth_repository.dart`, `lib/features/auth/domain/auth_session_controller.dart`, `lib/features/auth/presentation/login_page.dart`, `lib/features/auth/presentation/sign_up_page.dart`, and `lib/core/services/secure_auth_storage.dart`.
- Client data access: Supabase gateways and repositories under `lib/features/**/data/`, along with startup repository selection and feature repository contracts.
- Database and server operations: all 15 files under `supabase/migrations/`, `supabase/config.toml`, and `supabase/functions/delete-account/index.ts`.
- Security and validation: `test/contracts/supabase_schema_contract_test.dart`, configuration/initializer/auth/session tests, Android/iOS callback registration, `.gitignore`, `README.md`, and prior diagnosis/report documentation.
- Local configuration was checked by key name and validation result only. No credential values were emitted. The root `.env` file contains none of the four expected `SUPABASE_*` variables. Both `.env` and `config/supabase.local.json` are ignored by Git.

## Configuration decision

The existing ignored JSON file remains the canonical Flutter client configuration. Flutter does not load dotenv files automatically; the application reads compile-time constants using `String.fromEnvironment`. Flutter's `--dart-define-from-file=config/supabase.local.json` passes those values at build/run time for Android and Web without adding a dotenv dependency or a runtime asset loader. Replacing this with `.env` would require new loading/build plumbing and would not make a client publishable key secret. Maintaining both populated files would create configuration drift, so the unused `.env` should remain unused unless a separate server-side tool needs it.

`SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY`, and `SUPABASE_AUTH_REDIRECT_URI` are the client fields. The local redirect field is blank; `SupabaseConfig` therefore selects the built-in `com.example.fittrack://auth-callback` callback. Android and iOS source register that callback. The Supabase Auth settings endpoint does not expose the redirect allowlist, so its presence in the project dashboard could not be verified. `SUPABASE_SITE_URL` is a Supabase Auth dashboard setting; the Flutter client does not read it and it is not a substitute for the app callback.

**Recommended launch:**

```sh
flutter run --dart-define-from-file=config/supabase.local.json
```

Add the same argument to the IDE run configuration when launching from IntelliJ. The checked-in `main.dart` configuration currently has no additional arguments. A full restart is required after changing compile-time defines.

## Startup and authentication path

1. `main()` calls `SupabaseConfig.fromEnvironment()` and passes the values to `SupabaseInitializer`.
2. The initializer validates the project-root HTTPS URL, `sb_publishable_...` key shape, and redirect URI. It then passes the original URL and publishable key to `Supabase.initialize` without rewriting them. SDK debug logging is disabled.
3. Secure Auth storage is configured for the project host. Its migration only moves the Supabase session/PKCE values from legacy preferences to secure storage; unrelated settings are untouched.
4. On successful initialization, `authRepositoryForStartup` constructs the real `SupabaseAuthRepository`. On invalid configuration or initialization failure, it selects `null` and FitTrack still launches.
5. `AuthSessionController` subscribes to auth events and calls `restoreSession()`. The Supabase repository reads `client.auth.currentSession`; it does not sign out or clear the session during restoration.
6. A missing repository or `unavailable` session state selects the login page and displays the generic Supabase-unavailable message. Initialization exceptions become a typed, sanitized `initializationFailed` diagnostic; the raw exception is not logged.

Registration sends the full name as Supabase user metadata. When email confirmation is enabled and the response has no session, the repository returns a successful “confirmation required” registration outcome. The profile table row is created later by onboarding; profile edits update the profile record and Auth display metadata through the existing flows. Sign-up does not currently pass an explicit `emailRedirectTo`; Supabase's dashboard Site URL/default therefore controls the confirmation link destination. Password recovery does use the configured callback. Dashboard URL allowlist and confirmation-link behavior need manual dashboard verification.

## Read-only live checks

All requests used the local publishable key in request headers without displaying it. They were GET requests only.

| Check | Result | What it establishes |
| --- | --- | --- |
| `GET /auth/v1/health` | HTTP 200 | The project's Auth health endpoint was reachable. |
| `GET /auth/v1/settings` | HTTP 200; email auth enabled; new sign-ups enabled | The public Auth settings endpoint recognized the configured project/key and reported those provider flags. |
| `GET /rest/v1/` | HTTP 401 | The OpenAPI/schema endpoint was not available through this unauthenticated check; deployed table state is not established. |
| `GET /storage/v1/bucket/progress-photos` | HTTP 400 | Bucket readiness was not established through this metadata request. |

No user credentials or stored session were read. No live sign-in/sign-out or registration test was made because it would create or change Auth session/account state. No login success, profile persistence, RLS enforcement, or upload success is claimed from the health/settings checks.

## Database migration inventory

The repository contains ordered migrations `202612080001` through `202612110015`. They define 21 relations: 20 account-data relations and one service-only deletion-operation relation.

| Feature | Tables |
| --- | --- |
| Profile | `profiles`, `fitness_profiles`, `fitness_targets` |
| Exercise library | `custom_exercises` |
| Workouts | `workout_templates`, `workout_template_exercises`, `workout_sessions`, `workout_session_exercises`, `workout_sets` |
| Cardio | `cardio_activities` |
| Steps | `daily_step_records`, `daily_step_goals` |
| Nutrition | `food_items`, `meal_entries`, `nutrition_daily_goals` |
| Hydration | `hydration_entries`, `hydration_daily_goals` |
| Weight | `weight_records`, `weight_goals` |
| Progress photos | `progress_photos` |
| Account deletion operations | `account_deletion_operations` (restricted to trusted server operations) |

The migrations also define updated-at triggers, workout lifecycle/template/session and analytics RPCs, cardio analytics, foreign keys/check constraints/indexes, and the account-deletion operation guard. The source schema contract suite checks column types/nullability, constraints and dependencies, owner policies, grants, RPC signatures/security, and migration order.

RLS is enabled on every user-data relation. Owner policies use `auth.uid()` and the correct owner column; the food catalog intentionally permits shared built-in food reads while keeping custom foods owner-scoped. Migration 014 adds restrictive deletion-freeze policies. Migration 015 revokes `PUBLIC`/`anon` table privileges while retaining intended authenticated/service grants. The deletion Edge Function verifies the caller and derives the user ID from Auth; its service-role key is read only from server environment and is not present in Flutter source/config.

**Deployment state:** The user reports that the remote Table Editor is empty. The local migration chain is prepared, but has not been applied. Database-backed features cannot be considered ready for remote persistence until the reviewed migration chain is deployed and verified. Applying the chain creates the relations above and configures their constraints, triggers, RPCs, grants, and RLS. Migration 013 also upserts the Storage bucket configuration, so it can alter an existing bucket if one is created before migration deployment.

## Storage requirements

Migration 013 provisions one **private** bucket, `progress-photos`, with a 10 MiB limit and MIME types JPEG, PNG, and WebP. It constrains object paths to one owner folder and a UUID filename; Storage policies scope select/insert/update/delete to `auth.uid()`. The app uploads sanitized binary data, stores metadata in `progress_photos`, and uses short-lived signed URLs for viewing. Account deletion cleanup uses this bucket through the trusted Edge Function. The user reports no bucket currently exists; deployment could not be verified through the read-only API check. No bucket or policy was created or changed.

## Security review

- Flutter uses only the publishable key. No service-role or secret API key appears in `lib/` or local client configuration.
- `.env` and `config/supabase.local.json` are Git-ignored. The local config is not in the current Git changes.
- Supabase SDK debug logging is disabled. Startup logs only sanitized setup category/message; the URL, publishable key, session tokens, and raw SDK exceptions are not logged by the setup path.
- Owner scoping, grants, Storage policies, deletion freeze policies, and server-only deletion privileges are covered by migration source and schema contract tests. These are source-level results, not proof of deployed policy state.
- No live migration, account mutation, email send, Storage upload, bucket/policy change, or Edge Function deployment occurred.

## Verification results

| Command/check | Result |
| --- | --- |
| `flutter pub get --offline --enforce-lockfile` | Passed; dependency lock enforced, no dependency upgrade. Seven locked packages have newer versions outside current constraints. |
| `dart format --output=none --set-exit-if-changed lib test` (Dart 3.13.5 executable) | Passed; 302 files checked, 0 changed. The `dart` wrapper stalled in the sandbox; direct invocation of the installed SDK completed successfully. |
| Focused config/startup/auth/session/schema contract tests | Passed; 47 passed, 1 skipped. The skip requires compile-time defines. |
| `flutter test --dart-define-from-file=config/supabase.local.json test/core/config/supabase_config_environment_test.dart` | Passed; 1 passed. Uses an injected client factory; no Supabase request. |
| `flutter analyze` | Passed; no issues found. |
| `flutter test --concurrency=1` | Passed; 703 passed, 1 skipped, 0 failed. The skipped test is the compile-time configuration test when defines are absent in that full-suite invocation. |
| `flutter build web --debug --dart-define-from-file=config/supabase.local.json` | Passed; `build/web` generated. Flutter reported two non-blocking Wasm-dry-run lint findings in dependency `image-4.3.0`; the JavaScript Web build completed. |
| `flutter build apk --debug --dart-define-from-file=config/supabase.local.json` | Blocked; the environment has no Android SDK (`No Android SDK found`). No Android Studio was used. |
| `git diff --check` | Passed after the documentation update. |

## Remaining actions and approval gate

1. Use the JSON `--dart-define-from-file` argument in the actual IDE/CLI launch and check the sanitized `FitTrack startup: Supabase setup ...` diagnostic if Auth remains unavailable.
2. Confirm the Auth Site URL and callback allowlist in Supabase dashboard. The local callback falls back to `com.example.fittrack://auth-callback`; the current public settings endpoint did not expose the allowlist. Confirm whether confirmation emails should deep-link into the app; sign-up currently relies on the dashboard default destination.
3. Review and explicitly approve deployment of the ordered migrations `202612080001`–`202612110015`. No migration or Storage change has been made. After approval, deployment can be performed and then tables, RLS, functions, and the bucket verified against the project.
4. Install/configure the Android SDK in the build environment before claiming an Android build result.

No application source changes were necessary for this audit. Live database/Storage readiness and real account flows remain unverified.
