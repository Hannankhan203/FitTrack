# Implementation status

## Foundation

- **Status:** Implemented
- Material 3 app root, emerald/teal design palette, light and dark themes, shared UI primitives, error hook, and feature-oriented layout are in place.

## Application shell and navigation

- **Status:** Implemented
- Five Material 3 destinations (Home, Workouts, Nutrition, Progress, Profile) are available in a persistent app shell. Tabs use an `IndexedStack` and inherit the system-selected theme.
- The four future feature destinations show explanatory empty states only; there is no tracking behavior or sample data.

## Supabase initialization and authentication architecture

- **Status:** Authentication integration implemented; local project configuration needs a valid publishable key.
- The official Supabase Flutter client, compile-time configuration validation, injectable initialization boundary, safe setup errors, and injected `AuthRepository` boundary are in place.
- The local ignored config file is present, but its publishable-key field still contains a placeholder, so startup intentionally selects the unavailable state. No real Supabase request has been sent; live auth remains unverified.

## User registration

- **Status:** Sign-up UI and repository operation implemented; live registration deferred.
- The unauthenticated entry screen supports validated email/password login and links to registration. The Supabase repository supports registration, login, sign-out, session restoration, and auth-state events with typed sanitized outcomes. Profile offers confirmation-gated logout.
- Valid initialization selects the client-backed `SupabaseAuthRepository`; missing or invalid configuration keeps the safe unavailable UI. Tests use injected fakes or an in-memory SDK client and do not require credentials or network access.
- Password recovery and password update screens, recovery-session gating, configurable callback URI, and editable display-name metadata are implemented. Registration that returns no session remains unauthenticated. The exact URI allowlist and platform callback must be configured manually; actual account deletion is deferred to a trusted backend.

## Modules

- **Implemented:** Foundation home presentation and empty-state navigation destinations.
- **Pending:** Workout, nutrition, progress, and profile functionality and associated domain/data layers. Each requires an approved scope.

## Known issues and limitations

- No real project credentials or authentication requests have been used. Password recovery/update have not been verified with email links; actual account deletion and fitness tracking are not implemented. Navigation uses the built-in `NavigationBar` and `IndexedStack`; platform callback registration still needs to match the selected redirect URI.
- Supabase connection verification requires the user's Project URL and publishable key in ignored local config. Database access will require appropriate RLS policies.
- Authentication configuration validates the documented publishable-key shape and accepts only HTTPS, localhost HTTP, or app custom-scheme callback URIs. A project owner must still choose and register the actual callback.
- Verification: `flutter pub get` completed; `dart format lib test` completed; `flutter analyze` reported no issues; all 63 tests passed (one compile-time config test skips without defines). The configured local-file test passed and identified the placeholder key without a network request. Details are in `docs/reports/SUPABASE_AUTH_UNAVAILABLE_DIAGNOSIS.md`.

## Recommended next stage

The authentication prompt sequence continues only when explicitly requested. The secure deletion backend and live project setup are still pending; do not add fitness features ahead of their approved scope.
