# Authentication Prompt 02 — User Registration & Sign Up

**Implementation date:** 2026-12-07

## 1. Executive summary

Added a responsive registration screen reachable from the existing Profile destination. The form validates and normalizes user input locally, protects password display, prevents duplicate submissions, and shows clear pending, success, failure, and missing-configuration states. Registration is implemented through the app-owned `AuthRepository` interface and the existing Supabase Flutter client. No credentials, real registration requests, login flow, or fitness feature were added.

## 2. Registration architecture

- `AuthRepository` in `features/auth/domain` defines a testable `register(RegistrationRequest)` operation and returns sealed typed success/failure results.
- `SupabaseAuthRepository` in `features/auth/data` implements the contract with the official Supabase Auth SDK. Its injectable sign-up function supports repository tests without a network connection.
- `AuthRepositoryScope` provides the optional repository above `MaterialApp`, so Profile and pushed registration routes receive the same dependency.
- `SignUpPage` is presentation-only and consumes the app-owned repository interface; it does not import or expose Supabase SDK types.
- Profile opens registration with Flutter's built-in `MaterialPageRoute`. The existing five bottom navigation destinations and their order remain unchanged.

## 3. Form fields and validation rules

- **Full name:** required, trimmed, maximum 80 characters, autofill hint `name`.
- **Email:** required, validated for a basic email shape, trimmed before submission, email keyboard and autofill hint enabled.
- **Password:** required, minimum 8 characters, at least one ASCII letter and one number, obscured by default, autofill hint `newPassword`.
- **Confirm password:** required and must match the password exactly; obscured by default.
- Both password fields have accessible show/hide controls. Password controllers are disposed with the screen and cleared on success; passwords are never logged or persisted by this implementation.
- The registration button is disabled while a request is pending and shows an inline progress indicator.

## 4. Supabase repository integration

The repository submits the trimmed email, unmodified password, and trimmed full name as user metadata under `full_name`. It returns `emailConfirmationRequired` when Supabase returns no session, and `accountCreatedAndSignedIn` when a session is returned. Supabase documents that email confirmation being enabled returns a user without a session, while disabling confirmation returns both user and session ([Flutter sign-up reference](https://supabase.com/docs/reference/dart/auth-signup)).

SDK errors are mapped to app-owned categories such as connection unavailable, rate limited, weak password, registration rejected, and unexpected. Raw SDK messages are not returned to the UI. Already-registered error codes produce the same generic response as other registration rejections; when Supabase obfuscates an existing account and returns no session, the UI uses conditional wording (“If an account can be created…”) that does not disclose account existence.

## 5. Registration states and error handling

- **Initial:** blank form plus a note that email verification may be required.
- **Validation errors:** field-specific messages appear beside name, email, password, and confirmation.
- **Submitting:** create button is disabled and shows progress; repeated taps are ignored.
- **Email confirmation required:** a “Check your email” state gives generic next steps without echoing the address.
- **Active session:** shows account-created/signed-in success without routing to a dashboard.
- **Failure:** safe app-owned messages are displayed without exception text.
- **Supabase not configured:** a valid form can still be exercised, but submit shows a friendly connection-not-configured message without calling a repository.
- **Existing account:** specific account-existence information is not shown.
- The sign-in affordance is disabled and marked “coming in Prompt 03”; no login screen or action is implemented.

## 6. Files created, modified, and removed

**Created:** `lib/features/auth/domain/auth_repository.dart`, `lib/features/auth/domain/registration.dart`, `lib/features/auth/presentation/sign_up_page.dart`, `test/features/auth/presentation/sign_up_page_test.dart`, `test/features/auth/data/supabase_auth_repository_test.dart`, `docs/reports/AUTH_PROMPT_02_USER_REGISTRATION.md`.

**Modified:** `lib/features/auth/data/supabase_auth_repository.dart`, `lib/features/auth/presentation/auth_repository_scope.dart`, `lib/app/fit_track_app.dart`, `lib/features/profile/presentation/profile_page.dart`, `lib/shared/widgets/destination_page.dart`, `README.md`, `PROJECT_SPEC.md`, `ARCHITECTURE.md`, `DEVELOPMENT_LOG.md`, `IMPLEMENTATION_STATUS.md`.

**Removed:** None. No package dependencies or platform configuration were changed.

## 7. Test commands and actual results

- `flutter pub get`: completed successfully; no dependency changes were needed.
- `flutter analyze`: passed with no issues.
- `flutter test`: passed; all 33 tests passed, including field validation, normalized repository submission and metadata, confirmation and active-session outcomes, safe error mapping, duplicate-submit prevention, password visibility, missing configuration, Profile navigation, light/dark themes, and a 320×568 sign-up layout check.
- Tests use fake repositories and injected SDK sign-up functions. No Supabase credentials, network access, or real registration were used.
- No Android build was performed.

## 8. Security decisions

- Passwords are not logged, copied into errors, or written to preferences/files. They are cleared after success and controllers are disposed when leaving the page.
- Raw authentication exceptions never reach the presentation layer.
- Already-registered responses are generic to avoid account enumeration.
- The existing client publishable-key configuration validation is unchanged. No service-role key or credentials were used.
- Registration does not access database tables or alter RLS policies.

## 9. Known limitations

- The real Supabase project is not configured, and no live registration request has been made or verified.
- The sign-up operation will work only after the real project URL/key are configured using Prompt 01's ignored local config instructions.
- Email confirmation links are not yet routed back into the app; callback/deep-link support and session/auth-state handling are outside this prompt.
- Login, logout, password reset/update, and account management remain unimplemented.
- The form's client-side email check is intentionally basic; Supabase performs authoritative server-side validation.

## 10. Remaining work before real Supabase connection

1. Configure a real project URL and publishable key in ignored `config/supabase.local.json` as documented in `README.md` and `PROMPT_01_SUPABASE_FOUNDATION.md`.
2. In Supabase Auth settings, enable email signup and configure the email confirmation behavior and redirect/site URL for the intended app experience. The current app does not yet process deep links.
3. After the remaining auth prompts establish the necessary callback/session handling, run against a non-production test project and verify both confirmation-required and active-session responses.
4. Keep credentials out of source, reports, and chat; use only the client publishable key.
