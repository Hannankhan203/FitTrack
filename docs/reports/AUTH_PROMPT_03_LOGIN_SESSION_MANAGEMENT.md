# Authentication Prompt 03 — Login, Logout & Session Management

**Implementation date:** 2026-12-07

## Summary

Added the email/password login flow, centralized session restoration and auth-state observation, an authentication gate around the existing application shell, and confirmation-gated logout from Profile. Registration remains available from Login, and the existing five navigation destinations stay in the same order. No Supabase credentials or live auth requests were used.

## Architecture and state

- `AuthRepository` now defines registration, password sign-in, sign-out, session restoration, and an app-owned auth-state stream.
- `SupabaseAuthRepository` adapts the official Supabase SDK methods and session events to app-owned types. UI code does not receive Supabase types or raw exception messages.
- `AuthSessionController` owns a single subscription, initializes as `initializing`, restores the current SDK session, and tracks `authenticated`, `unauthenticated`, or `unavailable`. Stream updates take precedence over a slower restoration result. It cancels its subscription when disposed.
- `FitTrackApp` owns/injects the controller. `_AuthGate` exposes `AppShell` only while authenticated; initializing shows progress, and unauthenticated/unavailable states show Login.
- The SDK usage follows Supabase Flutter's documented password sign-in and `onAuthStateChange` APIs ([sign-in](https://supabase.com/docs/reference/dart/auth-signinwithpassword), [auth events](https://supabase.com/docs/reference/dart/auth-onauthstatechange), [sign-out](https://supabase.com/docs/reference/dart/auth-signout)).

## Login behavior

- Email is required, trimmed, and checked for a basic email shape; password is required and never trimmed.
- Email/password keyboard and autofill hints, password visibility, in-progress/duplicate-submit prevention, and safe result messages are present.
- Invalid credentials, connection, rate-limit, and unexpected failures map to safe app-owned messages.
- Forgot Password is visibly marked as coming in Prompt 04 and is disabled.
- Create Account opens the existing registration page. The sign-in link from registration opens Login; a successful sign-in returns to the root gate.

## Session and logout behavior

- Session restoration occurs after SDK initialization and before protected shell access is granted.
- SDK `signedIn`, `signedOut`, session refresh, and initial-session events are mapped from whether a session exists. Stream errors are handled and transition to unavailable.
- The Profile action asks for confirmation, shows progress, and reports safe failures. A successful sign-out changes the central state and removes the protected shell. A failed sign-out preserves it.
- A registration response without a Supabase session remains unauthenticated. When signup produces a valid session, the SDK auth event informs the central controller.
- No email redirect URL or deep-link scheme was invented. Before email verification links are exercised, configure the matching redirect allowlist in Supabase and the app/platform callback handling in a later prompt.

## Files created or modified

**Created:**

- `lib/features/auth/domain/auth_session.dart`
- `lib/features/auth/domain/auth_session_controller.dart`
- `lib/features/auth/presentation/login_page.dart`
- `test/fakes/fake_auth_repository.dart`
- `test/features/auth/domain/auth_session_controller_test.dart`
- `test/features/auth/presentation/login_session_test.dart`
- `docs/reports/AUTH_PROMPT_03_LOGIN_SESSION_MANAGEMENT.md`

**Modified:**

- `lib/features/auth/domain/auth_repository.dart`
- `lib/features/auth/data/supabase_auth_repository.dart`
- `lib/features/auth/presentation/auth_repository_scope.dart`
- `lib/features/auth/presentation/sign_up_page.dart`
- `lib/app/fit_track_app.dart`
- `lib/features/profile/presentation/profile_page.dart`
- `test/features/auth/data/supabase_auth_repository_test.dart`
- `test/features/auth/presentation/sign_up_page_test.dart`
- `test/widget_test.dart`
- `ARCHITECTURE.md`, `IMPLEMENTATION_STATUS.md`, and `PROJECT_SPEC.md`
- `DEVELOPMENT_LOG.md`

No dependency or platform configuration changes were needed. No Git commit was created.

## Verification

- `flutter pub get`: completed successfully; dependency constraints unchanged.
- `flutter analyze`: passed with no issues.
- `flutter test`: passed; all 42 tests passed.
- Tests include input validation, normalized sign-in email, safe invalid-credential mapping, session restore and race behavior, one subscription, login/signup navigation, themes/narrow layout, logout success/failure, existing shell order, and no protected screen while unauthenticated.
- Tests use fake repositories and injected SDK operations. No live Supabase request or platform build was performed.

## Security and remaining limitations

- No real project URL, publishable key, service-role key, or user credentials were requested or used.
- Passwords are not logged or echoed into errors. Raw SDK errors are sanitized before reaching the UI.
- The actual Supabase project connection is still pending. To exercise real auth later, supply the project's URL and publishable key through the existing ignored local config/compile-time workflow.
- Password reset belongs to Prompt 04. Email-link redirects need a later dashboard allowlist and app callback configuration. Account deletion, data tables, RLS policies for future data, and fitness functionality remain outside this prompt.
- Live login, session persistence on a device, and remote logout were not verified.
