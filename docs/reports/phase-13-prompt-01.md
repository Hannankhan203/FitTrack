# Phase 13 Prompt 01 — Settings Architecture & Integration Audit

**Date:** 2026-12-10  
**Status:** Architecture discovery and requirements mapping complete. No feature implementation was pulled forward from Prompts 02–04.

## Executive summary

The existing app has no Settings page, preference model/repository, persisted appearance selection, or notification delivery infrastructure. FitTrack already provides the foundations that Settings should reuse: a five-destination Material 3 shell, emerald/teal light and dark themes, authenticated account/session handling, owner-scoped personal and fitness profile repositories, profile editing, and fitness goals/targets flows. This prompt records the architecture and ownership boundaries. No production code, dependency, migration, platform configuration, or live Supabase operation was needed.

## Existing architecture audited

- **Navigation:** `AppShell` keeps exactly five destinations—Home, Workouts, Nutrition, Progress, Profile—in a Flutter `NavigationBar` and preserves destination state with `IndexedStack`. Settings should be pushed from Profile; it should not become a sixth tab.
- **Profile/account:** `ProfilePage` loads the email/account metadata from the authenticated session, loads `PersonalProfile` and `FitnessProfile` through `ProfileRepositoryScope`, supports cancelable personal/fitness editing, and exposes confirmation-gated sign-out. Email is read-only; account deletion remains deferred to a trusted backend.
- **Personal and fitness data:** `PersonalProfile` owns name, optional date of birth/gender/height, and preferred height unit. `FitnessProfile` owns optional current weight, weight-unit preference, activity, experience, and fitness goal. `FitnessTargets` owns explicit weight/nutrition targets. Existing profile and target screens already edit these models.
- **Ownership:** Supabase profile repositories derive the current user ID from the initialized client, scope reads/writes to that owner, reject owner mismatches, and use optimistic update timestamps. `ProfileRepositoryScope` shares the contracts without UI depending directly on Supabase. Keep this path for user data and clear account-specific view state when authentication changes.
- **Theme:** `AppTheme` defines both Material 3 emerald/teal light and dark `ThemeData` values. `FitTrackApp` currently sets `themeMode: ThemeMode.system` as a constant; there is no runtime theme controller or persisted choice. Existing widget tests verify system light/dark rendering and themes are used throughout the project.
- **Persistence/packages:** `pubspec.yaml` has direct runtime dependencies on Flutter, `supabase_flutter`, and `image_picker`; it has no direct local preference package. `shared_preferences` and its platform packages appear in `pubspec.lock` transitively but are not imported by app code or declared in the manifest. There is no existing app-level local persistence contract to reuse.
- **Notifications/platforms:** No notification package, local scheduling service, FCM/push setup, notification service, or app notification permission declaration was found. Android's main manifest contains no notification permission. iOS has the existing photo-library usage description but no notification capability/configuration. Existing image picker permission behavior is unrelated.
- **Tests/shared UI/docs:** Existing tests cover the five destination order and selection, Profile rendering/editing/account behavior, and system light/dark behavior. Shared presentation conventions use `AppCard`, `DestinationPage`, `SectionHeader`, centralized spacing, and theme-derived colors. Permanent architecture/status/spec/log documentation describes the current navigation, theme, and profile boundaries.

## Existing capabilities and actual gaps

| Area | Already available | Missing for Settings |
| --- | --- | --- |
| App preferences | System theme following; centralized light/dark theme data | Persistent user-selectable System/Light/Dark choice; preference controller/storage/error state |
| Personal settings | Owner-scoped profile and fitness models/editors; current units and goals | A Settings entry/summary that reuses these flows, without parallel copies |
| Account | Session restoration, current email/name display, safe sign-out | No new account control is necessary for this phase foundation |
| Notifications | Existing feature domains that could motivate reminders | Preference UI/state, permission-status integration, scheduling/local delivery, or push delivery |
| Persistence | Supabase owner-scoped storage for personal data | No direct app-owned local preferences adapter; no notification settings schema |

## Proposed information architecture

Settings is a pushed screen reachable from Profile. Keep the five-tab shell and existing profile page behavior. Organize it into:

1. **App Preferences:** Appearance (System, Light, Dark) and future general app/device options only when a real use case exists.
2. **Personal Settings:** Links or direct entry to the existing personal profile editor and fitness goals/targets. Profile facts and measurement preferences remain in their current models and repositories.
3. **Notification Preferences:** Later prompt may add explicit opt-in categories tied to existing features—workout reminders, hydration, nutrition/meal logging, daily steps, and weight/progress reminders. Each setting must distinguish saved preference state from OS permission and from actual delivery.

Use existing shared section cards, rows, theme typography, and emerald/teal color scheme. Preference controls should expose semantic labels, selected/enabled states, and disabled/loading/error states. Settings should scroll and remain usable at narrow widths. These are architectural decisions; this prompt does not add speculative UI or widget tests.

## Persistence and data ownership decisions

- **Appearance and device preferences:** Keep local to the installation and independent of authentication. Default appearance to `ThemeMode.system`; persist only an explicit selected mode once the user changes it. A device-wide theme should not be written into `profiles` or synchronized by account. Apply changes by rebuilding `MaterialApp.themeMode`, without restart. If persistence fails, retain the active selection in memory and show that the value did not save.
- **Package choice:** `shared_preferences` is currently only transitive and is not a supported application API in the current manifest. Prompt 02 should introduce a direct dependency only if it is the chosen concrete implementation. Do not treat its presence in the lockfile as an existing persistence abstraction.
- **Personal settings:** Keep account-specific personal facts in existing owner-scoped profile records. Reuse validation, profile screens, typed failures, optimistic concurrency, and the authenticated session. No duplicate Settings-specific copies or default personal values.
- **Notification preferences:** Prompt 04 must choose explicitly between device-local account-keyed choices and cross-device account persistence. If cross-device synchronization is required, no current profile schema can hold the categories; justify and design an owner-scoped schema/RLS migration before implementing it. If local account-keyed storage is selected, reload only for the matching authenticated ID and clear in-memory state on sign-out/account switch. In either case, toggles represent consent/preferences only, not a scheduled or delivered notification.
- **Guest/signed-out behavior:** Device-level appearance may still load before authentication and remains unchanged at sign-out. Personal and account-keyed preferences are unavailable without a session; never show a prior account's cached values to another user.

## Notification capability findings

No notification library is directly or transitively declared in the inspected package configuration, and no notification permission, service, scheduler, background task, or remote push setup exists in app/platform code. Therefore there is no current OS permission status to display and no notification can be claimed as delivered. Preference state could be implemented independently, but permission reporting and delivery require a later explicit platform-specific design. Adding Firebase Cloud Messaging, schedulers, background services, or paid services is not justified by the current architecture audit.

## Files created and modified

- `PROJECT_SPEC.md` — added the Phase 13 Prompt 01 scope and architecture decision summary.
- `ARCHITECTURE.md` — documented Settings navigation, appearance persistence boundary, profile reuse, notification capability, and migration decision.
- `IMPLEMENTATION_STATUS.md` — recorded audit completion and deferred feature boundaries.
- `DEVELOPMENT_LOG.md` — added the dated Prompt 01 audit entry.
- `docs/reports/phase-13-prompt-01.md` — this report.

No Dart source, tests, dependency files, database migrations, Android/iOS configuration, or credentials were changed.

## Tests and verification

No tests were added or run because this prompt changed documentation/architecture decisions only and introduced no executable behavior. Existing relevant test coverage was inspected: `test/widget_test.dart` covers five-tab ordering and system light/dark behavior; Profile UI and auth account tests cover existing profile editing/sign-out behavior. `git diff --check` passed after the documentation updates.

## Known limitations and decisions deferred

- Appearance persistence and runtime theme switching are not implemented yet; Prompt 02 should implement them from this audit.
- A Settings route/entry and reuse of personal settings are not implemented yet; Prompt 03 owns that integration.
- Notification controls, account/device preference storage choice, OS permission status, and delivery are not implemented; Prompt 04 must state its actual capability and avoid implying delivery.
- Cross-device notification preferences would require an explicitly justified user-owned database schema and RLS migration. No migration is created or deployed here.
- No live Supabase request, migration deployment, permission prompt, notification delivery, device test, or Git commit occurred.

Prompt 01 was complete as an architecture audit and documented foundation. At the time of this report, later prompts had not started.

**Follow-up:** Prompts 02 and 03 subsequently implemented persistent appearance selection and the Settings screen/personal navigation. See `docs/reports/phase-13-prompt-02.md` and `docs/reports/phase-13-prompt-03.md` for those changes and verification.
