# Authentication Prompt 04 — Password Reset & Account Management

**Implementation date:** 2026-12-07

## Summary

Added a generic password recovery request screen, a recovery-session-only password update screen, and basic Profile account details with editable display name. Recovery and profile operations use the app-owned `AuthRepository` boundary. No credentials, live requests, or recovery emails were used.

## Recovery architecture

- `SupabaseConfig` now accepts optional `SUPABASE_AUTH_REDIRECT_URI` compile-time configuration. It validates a nonempty value as an absolute URI and rejects placeholders. The repository refuses to request recovery if the redirect is missing or malformed, so no fallback or invented URI is used.
- `ForgotPasswordPage` validates and trims email, prevents duplicate submissions, and calls the central controller. Successful requests show the same generic message for every address; the address is not echoed. Rate limits and connection failures return safe app-owned messages.
- `SupabaseAuthRepository` calls the official Supabase Flutter `resetPasswordForEmail` operation with the configured redirect. Supabase documents the Dart operation and the redirect allowlist requirement ([password reset guide](https://supabase.com/docs/guides/auth/passwords), [redirect URL guide](https://supabase.com/docs/guides/auth/redirect-urls)).
- Supabase `passwordRecovery` events become a distinct app session state. A password update page is available only for that state and only while the repository confirms a current user/session. Missing or expired recovery sessions fail closed to a reset-link-unavailable screen; attempting a password update outside recovery returns a typed failure.
- The update form requires 8+ characters, at least one letter and one number, and matching confirmation. Password fields are obscured by default, support visibility toggles, and are cleared after successful update. The official Supabase `updateUser` API performs password updates ([update user reference](https://supabase.com/docs/reference/dart/auth-updateuser)).
- A successful password change is only reported after the repository returns success; the auth gate returns to the authenticated shell.

## Account management

- Profile reads the current signed-in user's email and `userMetadata['full_name']` through an app-owned profile model. Missing metadata remains blank and is not fabricated.
- Display name is validated, trimmed, and written to `user_metadata.full_name` with the authenticated SDK `updateUser` operation. Profile displays safe success/failure feedback. Supabase requires an authenticated session for `updateUser` and documents metadata updates in its [Flutter update-user reference](https://supabase.com/docs/reference/dart/auth-updateuser).
- The existing confirmation-based logout action remains available.
- There is no account deletion button or simulated deletion. Actual deletion is deferred to a trusted backend operation, such as a Supabase Edge Function, that verifies the caller and holds privileged credentials server-side. A service-role key must never be placed in Flutter.

## Manual Supabase and app configuration still required

1. Choose the actual application callback URI only after deciding the app's URL/deep-link handling. This prompt intentionally does not specify a scheme or production URL.
2. Set `SUPABASE_AUTH_REDIRECT_URI` to that exact URI in the ignored `config/supabase.local.json` (or equivalent Dart define).
3. In Supabase Dashboard, open **Authentication → URL Configuration → Redirect URLs** and add the exact URI. Configure the matching Android/iOS/web callback handling in a later platform setup step.
4. Configure the Supabase password recovery email template and test with a non-production account after the project connection is approved.
5. Configure no service-role key in the Flutter app. Account deletion needs a separate trusted backend endpoint before it can be offered.

No redirect or callback was verified in a browser/device, and this prompt did not alter platform identifiers or signing settings.

## Files created or modified

**Created:**

- `lib/features/auth/presentation/forgot_password_page.dart`
- `lib/features/auth/presentation/password_update_page.dart`
- `test/features/auth/presentation/password_and_account_test.dart`
- `docs/reports/AUTH_PROMPT_04_PASSWORD_RESET_ACCOUNT_MANAGEMENT.md`

**Modified:**

- `lib/core/config/supabase_config.dart`
- `lib/main.dart`
- `lib/app/fit_track_app.dart`
- `lib/features/auth/domain/auth_repository.dart`
- `lib/features/auth/domain/auth_session.dart`
- `lib/features/auth/domain/auth_session_controller.dart`
- `lib/features/auth/data/supabase_auth_repository.dart`
- `lib/features/auth/presentation/auth_repository_scope.dart`
- `lib/features/auth/presentation/login_page.dart`
- `lib/features/profile/presentation/profile_page.dart`
- `test/core/config/supabase_config_test.dart`
- `test/features/auth/data/supabase_auth_repository_test.dart`
- `test/features/auth/domain/auth_session_controller_test.dart`
- `test/features/auth/presentation/sign_up_page_test.dart`
- `config/supabase.example.json`, `README.md`, `ARCHITECTURE.md`, `IMPLEMENTATION_STATUS.md`, `PROJECT_SPEC.md`, and `DEVELOPMENT_LOG.md`
- `test/fakes/fake_auth_repository.dart`

No dependencies, database tables/migrations, platform IDs, or signing settings were changed. No files were intentionally removed. No Git commit was created.

## Verification

- `flutter pub get`: completed successfully; no new dependencies were added.
- `flutter analyze`: passed with no issues.
- `flutter test`: passed; all 54 tests passed.
- New coverage includes recovery email validation/normalization, generic success, configured/missing redirect handling, rate-limit-safe results, recovery-event gating, stale/expired recovery rejection, password validation/visibility/update, profile metadata display/save/failure, deletion safeguard, themes/narrow layout, plus the prior registration/login/logout/navigation regressions.
- All tests used fakes or injected SDK callbacks. No real credentials, network auth operations, or emails were used.

## Security decisions and limitations

- No raw SDK exceptions, account-existence hints, passwords, or credentials are shown or logged.
- Recovery redirect configuration is user-selected and must be allowlisted before a real recovery request succeeds.
- Recovery event processing relies on Supabase Flutter returning a valid recovery session. The app does not invent or claim a verified deep-link handler; platform link registration is still manual work.
- Account deletion is intentionally absent until a trusted backend/Edge Function exists. The Flutter client has no privileged key or insecure deletion fallback.
- Live recovery emails, password changes, profile updates, remote session behavior, and account deletion have not been verified against a real Supabase project.

