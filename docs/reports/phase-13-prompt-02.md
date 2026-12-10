# Phase 13 Prompt 02 — App Preferences & Theme Management

**Date:** 2026-12-10  
**Status:** Implemented and verified.

## Executive summary

FitTrack now supports persistent System, Light, and Dark appearance choices. The selected mode is restored before the authentication flow appears and updates `MaterialApp.themeMode` immediately when changed. The existing Material 3 emerald/teal light and dark themes are unchanged. The preference is stored locally on the installation and is independent of authentication, account switching, and Supabase. A reusable selector is available on Login for signed-out users and on Profile for authenticated users; the five-destination shell remains unchanged.

## Theme architecture inspected

`AppTheme.light` and `AppTheme.dark` already define the shared `ThemeData` palettes and component styling. `FitTrackApp` previously hard-coded `ThemeMode.system`. Startup already composes repositories before `runApp`; appearance preference restoration is now managed at the app root and is independent from Supabase startup/authentication. The root only rebuilds the `MaterialApp` subtree when appearance state changes; repository scopes and controllers remain owned outside that rebuild.

## Model, persistence, and mapping

- `AppearancePreference` explicitly models `system`, `light`, and `dark`, with stable storage values and display labels. Unknown and absent values parse to `null`, which the controller maps to System.
- `AppearancePreferenceRepository` defines typed load/save operations. `AppearancePreferenceStorageException` exposes only sanitized user-facing messages.
- `LocalAppearancePreferenceRepository` uses the stable key `fittrack.appearance` and stores only an explicit selection; a missing/invalid value is not rewritten as a default.
- `SharedPreferencesAppearanceStore` is the storage adapter. `shared_preferences: ^2.5.6` is now a direct dependency, resolved using the already locked 2.5.6 version; no unrelated dependency was upgraded.
- Failed reads fall back to System and expose a message in the appearance selector. A failed/false write does not claim persistence success; the immediate in-memory theme remains active and a safe save error is shown.

## Runtime controller and startup

`AppearanceController` owns selected appearance, startup readiness, and persistence feedback. It loads once while the app root initializes. `_AuthGate` is held behind a small themed loading state until the preference is restored or a System fallback is ready, avoiding a visible forced-theme-to-saved-theme flash on auth pages. The controller maps values to Flutter `ThemeMode` and notifies the app immediately on user selection. Saves are serialized in selection order, so an older slow write cannot finish after and overwrite a newer selection. Revision checks suppress stale success/failure feedback. Disposal prevents late completions from notifying a removed controller.

## UI and account behavior

`AppearancePreferencePanel` is a small reusable component with labeled System/Light/Dark choice chips and selected semantics. It uses the active theme and wraps at narrow widths. At Prompt 02 completion it appeared on Login and Profile; Prompt 03 has since moved authenticated access into the consolidated Settings flow, while Login retains signed-out access. Existing sign-in, registration, Profile editing, sign-out, Profile completion, and five-tab navigation behavior remain intact. Because the preference repository has no user ID and is never cleared by auth events, sign-out and account switches do not change device appearance.

## Files created and modified

Created:

- `lib/features/settings/domain/appearance_preference.dart`
- `lib/features/settings/domain/appearance_preference_repository.dart`
- `lib/features/settings/data/appearance_preference_repository.dart`
- `lib/features/settings/presentation/appearance_controller.dart`
- `lib/features/settings/presentation/appearance_controller_scope.dart`
- `lib/features/settings/presentation/appearance_preference_panel.dart`
- `test/fakes/fake_appearance_preference_repository.dart`
- `test/features/settings/domain/appearance_preference_test.dart`
- `test/features/settings/data/appearance_preference_repository_test.dart`
- `test/features/settings/presentation/appearance_controller_test.dart`
- `test/features/settings/presentation/appearance_preference_panel_test.dart`
- `docs/reports/phase-13-prompt-02.md`

Modified:

- `pubspec.yaml`, `pubspec.lock`
- `lib/app/fit_track_app.dart`
- `lib/features/auth/presentation/login_page.dart`
- `lib/features/profile/presentation/profile_page.dart`
- `test/widget_test.dart`
- `test/features/auth/presentation/login_session_test.dart`
- `test/features/auth/presentation/password_and_account_test.dart`
- `test/features/auth/presentation/sign_up_page_test.dart`
- `test/features/profile/presentation/profile_onboarding_test.dart`
- `PROJECT_SPEC.md`, `ARCHITECTURE.md`, `IMPLEMENTATION_STATUS.md`, `DEVELOPMENT_LOG.md`
- `docs/reports/phase-13-prompt-01.md` (follow-up link/status)

## Verification results

- `flutter pub get` — **passed**; resolved the direct dependency without unrelated upgrades.
- Focused command: `flutter test --concurrency=1 test/features/settings test/widget_test.dart test/features/auth/presentation/login_session_test.dart test/features/auth/presentation/password_and_account_test.dart test/features/profile/presentation/profile_page_test.dart test/features/profile/presentation/profile_onboarding_test.dart test/features/auth/presentation/sign_up_page_test.dart` — **69 passed, 0 failed**.
- Full `flutter test --concurrency=1` — **605 passed, 1 skipped, 0 failed**. The skipped test requires local Supabase compile-time defines; no live Supabase was used.
- `flutter analyze` — **passed, no issues found**.
- `dart format --output=none --set-exit-if-changed lib test` — **passed, 271 files checked, 0 changed**.
- `git diff --check` — **passed**.

## Known limitations

- The UI is the minimal appearance preference entry required in Prompt 02; the consolidated Settings organization and personal-settings integration belong to Prompt 03.
- Notification preferences, OS notification permission status, and notification delivery remain unimplemented for later prompts. No delivery capability is implied by appearance selection.
- No platform build/device check, live Supabase operation, database migration, or commit was performed.

Prompt 02 is complete. Prompt 03's Settings integration is documented in `docs/reports/phase-13-prompt-03.md`.
