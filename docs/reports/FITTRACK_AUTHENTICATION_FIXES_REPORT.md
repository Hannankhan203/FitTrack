# FitTrack Authentication Screens Fixes

**Date:** 2026-12-14
**Status:** FIXES IMPLEMENTED — VERIFICATION INCOMPLETE

## Findings and resolutions

1. **Unconfirmed email was reported as invalid credentials.** The repository now maps Supabase's `email_not_confirmed` code to a distinct `emailNotConfirmed` failure. Its message suggests checking the verification email for recently registered users while using non-enumerating wording. The existing `invalid_credentials` and `user_not_found` mapping remains unchanged. Focused repository coverage checks both the new failure and safe wording; existing invalid-credential coverage remains in place.
2. **Signup confirmation did not receive the configured redirect.** Signup now carries an optional redirect in `RegistrationRequest`; the signup page reads the explicitly configured redirect from the auth scope, and the repository forwards only a valid, non-placeholder URI to Supabase `signUp(emailRedirectTo: ...)`. The config now distinguishes the explicitly supplied URI from the existing recovery fallback. If the environment value is absent, signup passes `null` and preserves the SDK's existing default behavior; the existing recovery callback fallback is unchanged. Tests cover redirect forwarding, invalid/unset values, and the signup screen's request.
3. **Login errors lacked announcement semantics.** The dynamic Login error notice is wrapped in Flutter `Semantics(liveRegion: true)`, leaving its visible notice and error flow intact. A widget test checks the live-region flag and displayed verification guidance.
4. **The signup Sign in action stacked a second Login route.** Login opens signup with a return-to-existing-login flag. The signup action pops in that flow and retains a push-to-Login fallback for standalone signup entry. Navigation tests check both cases and count route pushes/pops.

## Files changed

- `lib/core/config/supabase_config.dart`
- `lib/main.dart`
- `lib/app/fit_track_app.dart`
- `lib/features/auth/data/supabase_auth_repository.dart`
- `lib/features/auth/domain/auth_session.dart`
- `lib/features/auth/domain/registration.dart`
- `lib/features/auth/presentation/auth_repository_scope.dart`
- `lib/features/auth/presentation/login_page.dart`
- `lib/features/auth/presentation/sign_up_page.dart`
- `test/core/config/supabase_config_test.dart`
- `test/features/auth/data/supabase_auth_repository_test.dart`
- `test/features/auth/presentation/login_session_test.dart`
- `test/features/auth/presentation/sign_up_page_test.dart`
- `docs/reports/FITTRACK_AUTHENTICATION_FIXES_REPORT.md`

The pre-existing untracked `docs/reports/FITTRACK_AUTHENTICATION_SCREENS_AUDIT.md` was preserved and not modified. No migration, credential, Supabase environment file, or remote project was changed.

## Architecture notes and limitations

`SupabaseConfig.fromEnvironment()` continues to expose the existing callback fallback for password recovery. A separate nullable value carries only an explicitly supplied `SUPABASE_AUTH_REDIRECT_URI` to signup, preventing that fallback from being sent as a signup confirmation redirect when the define is unset. URI validation reuses the existing supported-redirect rules. The app's Supabase allow-list and redirect configuration were not inspected or changed, so acceptance of a configured callback by the hosted project is not verified here.

## Verification

- `dart format lib/core/config/supabase_config.dart lib/main.dart lib/app/fit_track_app.dart lib/features/auth/data/supabase_auth_repository.dart lib/features/auth/domain/auth_session.dart lib/features/auth/domain/registration.dart lib/features/auth/presentation/auth_repository_scope.dart lib/features/auth/presentation/login_page.dart lib/features/auth/presentation/sign_up_page.dart test/core/config/supabase_config_test.dart test/features/auth/data/supabase_auth_repository_test.dart test/features/auth/presentation/login_session_test.dart test/features/auth/presentation/sign_up_page_test.dart` — **not completed**. It produced no output for 10 seconds; process inspection showed no visible `dart`/`flutter` process. After another 10 seconds with no output, it was interrupted with Ctrl+C and exited 1. No successful formatting result can be claimed.
- `flutter test --concurrency=1 test/features/auth/data/supabase_auth_repository_test.dart test/features/auth/presentation/login_session_test.dart test/features/auth/presentation/sign_up_page_test.dart test/core/config/supabase_config_test.dart` — **not completed**. It produced no output for 10 seconds; no visible `dart`/`flutter` process was listed. After another 10 seconds with no output, it was interrupted with Ctrl+C and exited 1. Test counts are unavailable.
- `Get-CimInstance Win32_Process ...` — process diagnostics were denied by the environment (`Access to a CIM resource was not available to the client`). `Get-Process dart,flutter` showed no matching processes while each command was stalled; this does not establish the underlying cause.
- `git diff --check` — passed with no whitespace diagnostics.

## Remaining issues

The formatter and focused tests remain unverified because their CLI processes stalled without output. The four fixes are implemented, but completion requires running the listed formatter and focused tests successfully in a working Flutter/Dart environment. No broad tests or analysis were run, as requested.
