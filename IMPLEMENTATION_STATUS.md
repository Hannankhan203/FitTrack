# Implementation status

## Foundation

- **Status:** Implemented
- Material 3 app root, emerald/teal design palette, light and dark themes, shared UI primitives, error hook, and feature-oriented layout are in place.

## Application shell and navigation

- **Status:** Implemented
- Five Material 3 destinations (Home, Workouts, Nutrition, Progress, Profile) are available in a persistent app shell. Tabs use an `IndexedStack` and inherit the system-selected theme.
- The four future feature destinations show explanatory empty states only; there is no tracking behavior or sample data.

## Supabase initialization and authentication architecture

- **Status:** Foundation implemented; project connection pending local credentials.
- The official Supabase Flutter client, compile-time configuration validation, injectable initialization boundary, safe setup errors, and injected `AuthRepository` boundary are in place.
- No real Supabase project has been configured or contacted. SDK auth operations and auth-state observation are implemented behind the repository, but live login/logout have not been verified.

## User registration

- **Status:** Sign-up UI and repository operation implemented; live registration deferred.
- The unauthenticated entry screen supports validated email/password login and links to registration. The Supabase repository supports registration, login, sign-out, session restoration, and auth-state events with typed sanitized outcomes. Profile offers confirmation-gated logout.
- Missing configuration remains a friendly UI state; tests use injected fake repositories and do not require credentials or network access.
- Password recovery and password update screens, recovery-session gating, configurable callback URI, and editable display-name metadata are implemented. Registration that returns no session remains unauthenticated. The exact URI allowlist and platform callback must be configured manually; actual account deletion is deferred to a trusted backend.

## Modules

- **Implemented:** Foundation home presentation and empty-state navigation destinations.
- **Pending:** Workout, nutrition, progress, and profile functionality and associated domain/data layers. Each requires an approved scope.

## Known issues and limitations

- No real project credentials or authentication requests have been used. Password recovery/update have not been verified with email links; actual account deletion and fitness tracking are not implemented. Navigation uses the built-in `NavigationBar` and `IndexedStack`; platform callback registration still needs to match the selected redirect URI.
- Supabase connection verification requires the user's Project URL and publishable key in ignored local config. Database access will require appropriate RLS policies.
- Authentication configuration validates the documented publishable-key shape and accepts only HTTPS, localhost HTTP, or app custom-scheme callback URIs. A project owner must still choose and register the actual callback.
- Verification: Prompt 05 `flutter pub get` completed; `flutter analyze` reported no issues; all 56 tests passed. The optional `flutter build apk --debug --no-pub` could not configure Gradle because the local Android SDK is missing NDK `28.2.13676358`. Details are in `docs/reports/AUTH_PROMPT_05_AUTHENTICATION_QA.md`. Tests use fake repositories and no live request.

## Recommended next stage

The authentication prompt sequence continues only when explicitly requested. The secure deletion backend and live project setup are still pending; do not add fitness features ahead of their approved scope.
