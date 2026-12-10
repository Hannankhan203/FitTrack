# Phase 14 Prompt 02 — Account Security & Session Management

## Summary

Authentication state now carries a credential-free identity (user ID) and an app-owned identity generation. Replacing an authenticated user is observable even when status remains `authenticated`. `MaterialApp` is keyed by that generation, which clears pushed routes and mounted account-owned tab state in one place. Repeated events for the same identity, including token refreshes, do not reset navigation. The existing five primary destinations and authentication flows are preserved.

## Session and event behavior

- `AuthSession` represents auth status, optional user ID, and generation; tokens and passwords remain inside Supabase SDK state.
- Supabase auth events and restored session state carry the authenticated user's ID. Sign-in and sign-out results also carry an app-owned state result.
- The controller records every auth stream event for race ordering. A restoration or operation result only applies when no newer stream event has arrived, so stale restoration cannot undo a newer sign-in or sign-out.
- Identity generation increments only when user ID changes. Status-only changes still notify the UI, while identical status and identity events are ignored for UI notifications.
- Stream errors produce `unavailable` with no user ID. Supabase sign-out/session invalidation events produce signed-out state. The SDK remains authoritative for session credentials and validity.
- Sign-out shows a blocking pending overlay. It retains authenticated state until the SDK confirms sign-out, and a failed operation leaves the user authenticated. Confirmed sign-out resets the account navigation stack.

## Account data isolation

- The root app navigator remount on identity generation changes clears mounted Profile/onboarding, feature tabs, editors, details, pushed Settings routes, and retained page state. This applies uniformly to workout/custom exercise data, cardio, steps, nutrition, hydration, weight, transformation photos, Home, Progress, and personal Settings.
- The Home dashboard and progress-photo startup owner streams discard repeated identical owner IDs, avoiding unnecessary cache invalidation on token refresh.
- Existing feature repositories retain their owner validation, stale-request guards, and server RLS boundary. The profile repository now checks the authenticated user again after asynchronous reads and writes; an operation completing under a different owner returns an unauthenticated failure.
- Appearance and installation-local notification preference controllers remain outside the keyed navigator and are not reset when the user signs out or changes accounts.
- Client-side generation checks prevent stale presentation state; they do not replace Supabase RLS or guarantee that remote policy is configured correctly.

## Files changed

- Production: `lib/features/auth/domain/auth_session.dart`, `lib/features/auth/domain/auth_repository.dart`, `lib/features/auth/domain/auth_session_controller.dart`, `lib/features/auth/data/supabase_auth_repository.dart`, `lib/app/fit_track_app.dart`, `lib/app/auth_startup.dart`, `lib/features/profile/data/supabase_profile_repositories.dart`.
- Tests: `test/features/auth/domain/auth_session_controller_test.dart`, `test/features/auth/presentation/sign_up_page_test.dart`, `test/features/progress/presentation/progress_page_test.dart`, `test/features/profile/data/supabase_profile_repositories_test.dart`, `test/features/settings/presentation/settings_page_test.dart`, `test/fakes/fake_auth_repository.dart`.
- Documentation: `PROJECT_SPEC.md`, `ARCHITECTURE.md`, `IMPLEMENTATION_STATUS.md`, `DEVELOPMENT_LOG.md`, and this report.
- `flutter pub get` made no dependency or lockfile changes.

## Regression coverage

Added or updated tests for identity-bearing restoration, same-status identity replacement, same-identity refresh suppression, late restore after sign-in and sign-out, stream errors, observable pending sign-out, failed sign-out retaining the authenticated identity, profile read completion after owner switch, Settings stack reset while preserving local preferences, and five-tab/Progress account behavior. Existing Home daily/weekly and feature stale-response suites were included in focused verification.

## Verification

- Focused command: `flutter test test/features/auth test/features/settings/presentation/settings_page_test.dart test/features/profile/data/supabase_profile_repositories_test.dart test/features/home/home_dashboard_repository_test.dart test/features/home/home_dashboard_content_test.dart test/features/progress` — **146 tests passed**.
- Full command: `flutter test --concurrency=1` — **628 passed, 1 skipped, 0 failed**. The skipped test is `supabase_config_environment_test.dart`, which requires running with `config/supabase.local.json` compile-time defines; no project credentials were read or used for this run.
- `flutter pub get` — succeeded; no dependencies changed.
- `flutter analyze` — **No issues found**.
- `dart format --output=none --set-exit-if-changed lib test` — **282 files checked, 0 changed**.
- `git diff --check` — passed.

## Limitations

No live Supabase session, credential, database, or RLS policy was accessed. No migrations, platform builds, or physical-device checks were run. Client-side invalidation is defense in depth; server-side RLS remains necessary to enforce ownership. Prompt 03, MFA, device/session management, and new providers remain out of scope.
