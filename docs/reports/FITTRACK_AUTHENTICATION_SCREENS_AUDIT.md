# FitTrack Authentication Screens Audit — Login & Create Account

**Date:** 2026-12-14  
**Scope:** Read-only review of Login, Create Account, directly used shared authentication UI, and auth configuration/navigation.  
**Conclusion:** **AUDIT FINDINGS — FIXES RECOMMENDED**

## Files inspected

- `lib/features/auth/presentation/login_page.dart`
- `lib/features/auth/presentation/sign_up_page.dart`
- `lib/features/auth/presentation/auth_repository_scope.dart`
- `lib/features/auth/presentation/forgot_password_page.dart` (Login navigation target only)
- `lib/features/auth/domain/auth_repository.dart`
- `lib/features/auth/domain/auth_session.dart`
- `lib/features/auth/domain/auth_session_controller.dart`
- `lib/features/auth/domain/registration.dart`
- `lib/features/auth/domain/password_policy.dart`
- `lib/features/auth/data/supabase_auth_repository.dart`
- `lib/app/auth_startup.dart`
- `lib/app/fit_track_app.dart`
- `lib/main.dart`
- `lib/core/config/supabase_config.dart`
- `lib/core/services/supabase_initializer.dart`
- `lib/core/theme/app_theme.dart`
- `lib/features/settings/presentation/appearance_controller.dart` (theme mode consumed by the auth screens)
- `lib/shared/widgets/app_card.dart`
- `lib/shared/widgets/section_header.dart`
- `lib/core/constants/app_spacing.dart`
- `test/features/auth/presentation/login_session_test.dart`
- `test/features/auth/presentation/sign_up_page_test.dart`
- `test/features/auth/data/supabase_auth_repository_test.dart`

No local credential values or unrelated feature screens were inspected. The Supabase dashboard and project-level redirect settings were not accessed.

## Severity summary

- **Critical:** None found.
- **High:** None found.
- **Medium:** Unconfirmed-email login feedback; configured callback is not passed to signup confirmation.
- **Low:** Login error notice lacks live-region semantics; Create Account stacks another Login route.
- **No Issue:** Required-field validation, password policy and confirmation, visibility controls, request guards, sanitized error handling (apart from the unconfirmed-email wording), successful email-confirmation state, shared Supabase client selection, compile-time credentials, scrollable constrained layouts, and light/dark/system theme wiring are supported by the inspected source.

## Findings

### Medium — Unconfirmed-email login errors are reported as incorrect credentials

`lib/features/auth/data/supabase_auth_repository.dart:439-442` maps Supabase's `email_not_confirmed` code to `AuthFailureKind.invalidCredentials`. The shared message in `lib/features/auth/domain/auth_session.dart:40-43` says the email or password is incorrect. A user who entered the correct password but has not verified their email is therefore given a misleading explanation, despite Create Account presenting email verification as a possible requirement (`sign_up_page.dart:171-174`).

**Recommended fix:** Provide safe guidance that covers the unverified-email case without exposing whether an email address has an account. For example, tell users who recently registered to check for a verification email, while retaining generic credential guidance.

### Medium — Sign-up does not pass the configured callback URI to the confirmation request

The app reads `SUPABASE_AUTH_REDIRECT_URI` and the initializer uses it to recognize auth callback links (`lib/core/config/supabase_config.dart:13-23`, `lib/core/services/supabase_initializer.dart:85-90`). Recovery requests also accept a redirect URI through the repository. However, registration's SDK adapter at `lib/features/auth/data/supabase_auth_repository.dart:447-452` calls `client.auth.signUp` without an `emailRedirectTo` value, and the signup call path at lines 521-533 has no redirect parameter. Confirmation links therefore use Supabase's project-level default/site URL unless the hosted Auth configuration supplies another route. That destination was not inspected, so whether current confirmation links fail to return to the app is **unverified**.

**Recommended fix:** Decide the intended confirmation destination and, if the app callback should handle it, pass the configured redirect through the registration request to Supabase. Verify that the chosen URI is allow-listed in the Supabase Auth settings before relying on it. No configuration was changed during this audit.

### Low — Login server errors are not marked as an accessibility live region

Login displays `_error` through `_Notice` at `lib/features/auth/presentation/login_page.dart:175-178,230-247`. Unlike Create Account's `_StatusCard` (`sign_up_page.dart:343-360`), `_Notice` has no `Semantics(liveRegion: true)`. Screen readers may not announce a newly displayed authentication failure without the user navigating to it.

**Recommended fix:** Mark dynamic Login feedback as a live region and verify its announcement with the platform accessibility tools. The form validator messages are separate Flutter field errors and remain attached to their fields.

### Low — Create Account's “Sign in” action stacks another Login route

The registration action at `lib/features/auth/presentation/sign_up_page.dart:364-379` calls `Navigator.push` to create a new `LoginPage`. Login itself opens Create Account with another push (`login_page.dart:209-218`). Thus, using “Sign in” from Create Account creates a second Login route above the original Login route; pressing Back returns to Create Account instead of the original Login page.

**Recommended fix:** Return to the existing Login route (for example, pop the registration route when it was opened from Login) instead of pushing a duplicate. Preserve a safe fallback for any other entry path.

## Screen and flow review

### Login

- Email and password are required; email receives basic format validation (`login_page.dart:31-41`). Input is trimmed before submission, and password content is not trimmed (`login_page.dart:50-51`).
- Password visibility uses a tooltip that changes between Show/Hide (`login_page.dart:150-169`). Existing tests cover the tooltip semantics.
- Submission is guarded by `_busy` and the button is disabled while the request is active (`login_page.dart:43-48,182-191`). The loading affordance is a spinner; unlike signup, it has no visible “Signing in” text.
- Repository errors are mapped to sanitized user messages (`supabase_auth_repository.dart:430-445`, `auth_session.dart:40-46`). Raw SDK exceptions are not rendered. Invalid credentials, connection failures, and rate limits have dedicated messages; the unconfirmed-email case is the Medium finding above.
- Email uses email keyboard/autofill hints, password uses password autofill, and focus actions progress to Submit (`login_page.dart:128-170`). The scrollable, safe-area layout is constrained to 520 px and supports keyboard insets (`login_page.dart:74-83`).
- A configured/unavailable state is labeled as Supabase authentication and the rest of the login form remains visible (`login_page.dart:112-120`).

### Create Account

- Full name is required and limited to 80 characters; email has the same basic validation; password must be at least eight characters and contain a letter and number; confirmation must match (`sign_up_page.dart:99-129`, `password_policy.dart:1-12`).
- Password and confirmation fields have independent visibility toggles with changing tooltips (`sign_up_page.dart:221-279`).
- Duplicate submission is prevented by `_isSubmitting` and disabling the button; signup shows a spinner and “Creating account…” (`sign_up_page.dart:47-48,290-308`). Existing widget tests cover duplicate submissions.
- Duplicate-email and signup-disabled errors share a generic rejection message, avoiding account-existence disclosure (`supabase_auth_repository.dart:553-565`, `registration.dart:35-53`). Network and weak-password failures are sanitized too.
- When Supabase returns no session, the repository reports `emailConfirmationRequired` (`supabase_auth_repository.dart:521-533`). The screen shows “Check your email” and does not mark that result as a signed-in success (`sign_up_page.dart:383-409`). If Supabase returns an active session, it reports a distinct signed-in success.
- The form is scrollable, safe-area aware, centered, and constrained to 520 px (`sign_up_page.dart:127-145`). Existing tests cover narrow dimensions, light/dark themes, validation, and confirmation feedback.
- Signup currently relies on the Supabase project's default confirmation redirect; see the Medium finding.

### Shared authentication flow and configuration

- `main()` reads compile-time `SupabaseConfig` and initializes one Supabase client (`lib/main.dart:16-18`). `authRepositoryForStartup` builds `SupabaseAuthRepository` from that initialized client (`lib/app/auth_startup.dart:79-87`). The same repository/controller is injected through `AuthRepositoryScope` (`lib/app/fit_track_app.dart:160-164`). Login submits through the shared session controller; registration uses the repository from that scope.
- Source configuration uses compile-time defines for the project URL, publishable key, and redirect URI (`lib/core/config/supabase_config.dart:13-23`). No hardcoded credential or secret was found in the inspected auth path. The static callback URI is an application URI, not a credential.
- `FitTrackApp` supplies light and dark themes and follows the appearance controller's `themeMode` (`fit_track_app.dart:172-180`); the controller maps System/Light/Dark to Flutter's corresponding theme modes (`appearance_controller.dart:20-23`). The theme supports Material 3. Source review found no obvious theme-specific auth-screen styling defect. Contrast ratios were not measured, and no device/browser visual inspection was performed.
- Existing tests cover login and signup theme rendering, narrow layouts, login keyboard/focus behavior, password visibility semantics, validation, normalized registration, duplicate-submit prevention, generic errors, and session routing. These tests were inspected, not executed in this audit.

## Check results and limitations

- Read-only source inspection: completed for the files listed above.
- Existing authentication widget/repository test coverage: inspected; no test command was run.
- Runtime UI, screen-reader announcement, contrast measurement, device/browser sizing, and Supabase-hosted confirmation redirect configuration: not verified.
- No application, test, migration, configuration, environment, or credential file was modified. The only file created was this requested audit report.

## Final result

**AUDIT FINDINGS — FIXES RECOMMENDED.** The authentication flows have useful validation, sanitized errors, loading guards, responsive scroll layouts, theme integration, and registration confirmation handling. The findings above are limited to the unconfirmed-email login message, signup confirmation redirect wiring, Login error announcement semantics, and duplicate Login route navigation. No fixes were implemented.
