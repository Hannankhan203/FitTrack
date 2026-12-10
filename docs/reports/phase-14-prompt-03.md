# Phase 14 Prompt 03 — Password Management & Recovery

## Executive summary

Added current-password-verified password changes in Settings, hardened reset-password operations against account changes, reused a single password policy, and connected Supabase's PKCE recovery callback to the app. Reset UI is shown only after Supabase emits its explicit password-recovery event with a live session. No dependency, database, dashboard, or live account changes were made.

## Preliminary audit

- Resolved package versions: `supabase_flutter` 2.18.3, `supabase` 2.16.5, `gotrue` 2.27.3.
- The installed GoTrue API provides `signInWithPassword`, `updateUser(UserAttributes(...))`, `resetPasswordForEmail`, and the `UserAttributes.currentPassword` field. Supabase Flutter 2.18.3 has an enabled-by-default app-link observer, exchanges PKCE callback codes, and emits a distinct `AuthChangeEvent.passwordRecovery` when the stored PKCE flow is a recovery flow.
- Existing login and registration screens and the recovery email/reset screens were retained. Recovery requests already used a generic confirmation; their redirect had previously been optional and native callback schemes were not registered.
- Android used `singleTop` launch handling with no VIEW filter. iOS had no URL scheme registration. Both retain their existing application identifiers and unrelated settings.

## Password change and reset architecture

- Added `ChangePasswordPage`, accessible as **Settings → Account security → Change password**. It collects current, new, and confirmation passwords, obscures values by default, blocks repeated submit, gives sanitized feedback, and clears secret controllers on success and disposal.
- The shared policy remains at least eight characters with a letter and a number, and is now reused by registration, signed-in password change, and recovery reset. New passwords must differ from the current value and match confirmation.
- `AuthSessionController` only allows the signed-in operation for an authenticated identity, captures user ID and generation, and rejects completion after an identity change.
- `SupabaseAuthRepository` obtains the current account email internally, verifies the supplied current password by signing in as that same account, checks the returned user ID and an observed identity revision before updating, and passes `currentPassword` to GoTrue's supported `UserAttributes` update. The SDK call checks the expected user ID before and after the update. This rejects identity changes during reauthentication, including an identity that changes away and back before completion.
- Recovery updates use the same expected-user and identity-revision checks. Canceling recovery signs out of the temporary recovery session; an explicit signed-out event is treated as signed out. A failed reset remains on its recovery form with safe feedback.
- The recovery request retains email validation, duplicate-submit protection, and an account-neutral “if eligible” confirmation. The password-reset form is only rendered for a valid `passwordRecovery` session event; ordinary `signedIn` events enter the regular authenticated flow.

## Redirect URI and manual setup

The registered **development callback URI** is:

`com.example.fittrack://auth-callback`

An empty `SUPABASE_AUTH_REDIRECT_URI` uses this value. Supabase initialization filters incoming app links to the configured scheme, host, path, and recognized Auth response parameters before allowing the SDK to exchange a callback. The SDK's stored PKCE flow state distinguishes recovery from ordinary sign-in.

Android registers an exported VIEW intent filter for scheme `com.example.fittrack` and host `auth-callback`. iOS registers the `com.example.fittrack` URL scheme. The app IDs are still the project's example IDs; this URI is not a production-domain claim.

Before using email recovery, a project owner must manually add the exact URI above under **Supabase Dashboard → Authentication → URL Configuration → Redirect URLs**. If production uses different bundle/package identifiers or a verified HTTPS universal/app link, update both native registrations, the compile-time URI, the SDK callback predicate, and the Supabase allowlist together. No dashboard access or modification was performed.

## Files created and modified

- New: `lib/features/auth/domain/password_policy.dart`, `lib/features/auth/presentation/change_password_page.dart`, `test/features/auth/presentation/change_password_page_test.dart`, this report.
- Auth/domain/data: `lib/features/auth/domain/auth_repository.dart`, `lib/features/auth/domain/auth_session.dart`, `lib/features/auth/domain/auth_session_controller.dart`, `lib/features/auth/data/supabase_auth_repository.dart`.
- UI/config/startup/platform: `lib/features/auth/presentation/password_update_page.dart`, `lib/features/auth/presentation/sign_up_page.dart`, `lib/features/settings/presentation/settings_page.dart`, `lib/core/config/supabase_config.dart`, `lib/core/services/supabase_initializer.dart`, `android/app/src/main/AndroidManifest.xml`, `ios/Runner/Info.plist`.
- Tests/fakes: `test/core/config/supabase_config_test.dart`, `test/features/auth/data/supabase_auth_repository_test.dart`, `test/features/auth/domain/auth_session_controller_test.dart`, `test/features/auth/presentation/password_and_account_test.dart`, `test/features/auth/presentation/sign_up_page_test.dart`, `test/features/progress/presentation/progress_page_test.dart`, `test/features/settings/presentation/settings_page_test.dart`, `test/fakes/fake_auth_repository.dart`.
- Permanent docs: `PROJECT_SPEC.md`, `ARCHITECTURE.md`, `IMPLEMENTATION_STATUS.md`, `DEVELOPMENT_LOG.md`.
- No package or lockfile changes.

## Verification

- Focused auth/password/recovery/callback command — **44 tests passed**.
- Focused auth, Settings account-security routing, and account-switch command — **76 tests passed**.
- Full `flutter test --concurrency=1` — **639 passed, 1 skipped, 0 failed**. The skipped `supabase_config_environment_test.dart` requires `config/supabase.local.json` compile-time defines; no project credentials were supplied to the test run.
- `flutter pub get` — succeeded; no dependency or lockfile changes.
- `flutter analyze` — **No issues found**.
- `dart format --output=none --set-exit-if-changed lib test` — **285 files checked, 0 changed**.
- `git diff --check` — passed.

## Remaining verification and security limits

- The URI must be allowlisted manually in the Supabase project. No live reset email, remote auth operation, or account was used to test delivery or callback exchange.
- Android/iOS registrations were source-reviewed but not built or tested on physical devices. Cold-start and warm-start native callback handling remains unverified.
- Client-side identity checks reduce stale-operation risk but do not replace server authorization. No RLS, migrations, or dashboard settings were changed.
- The development URI matches the current example app identifiers. Production must register a verified URI for its actual app identity before enabling recovery.
- No commit was created. Prompt 04 has not started.
