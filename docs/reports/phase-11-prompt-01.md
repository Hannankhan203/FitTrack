# Phase 11 Prompt 01 — Home Dashboard Foundation

**Date:** 2026-12-09  
**Status:** Complete. Prompt 02 has not started.

## Executive summary

Audited the existing Home screen and its feature integrations before adding the shared dashboard data contract and aggregation service. Home already included a real weight summary/management flow, hydration entry point, and Daily Steps launch. The existing five destinations and those Home interactions remain intact. The new service composes the established owner-scoped repositories and is available to Home through dependency injection, without replacing current cards or building the later dashboard UI.

## Existing architecture and reusable features

- `AppShell` keeps Home, Workouts, Nutrition, Progress, and Profile in its existing indexed five-tab navigation. Home reactivation increments the existing refresh version.
- Startup builds feature repositories from the one initialized Supabase client. Repository implementations continue to derive and enforce authenticated ownership; the dashboard service does not pass a caller-selected ID into repository operations.
- Reused existing sources: bounded completed workout history, cardio analytics, meal snapshots and `DailyNutritionSummary`, nutrition goals, hydration daily totals and goals, date-keyed step records/goals, latest weight and weight goal, and profile fitness targets.
- Existing Home weight/hydration/steps UI remains in place. No new feature calculation or database migration was introduced.

## Architecture and behavior

- `HomeDashboardDailySummary` carries the selected date, workout/nutrition/calorie/hydration/steps/weight/fitness-target sections. `HomeDashboardWeeklySummary` and immutable day breakdowns establish the weekly contract for Prompt 04.
- Available, nullable, zero, unconfigured, unavailable, and partial values are distinct. A missing saved row or target is not converted to zero or a fabricated goal. An activity-empty day is true only when the activity sources loaded and confirm no activity; goal failures do not change that activity conclusion.
- Daily date values preserve device-local calendar components through the existing Steps date-only helper. Timestamp-based workout/cardio reads use local day boundaries; meal and step reads use date-only values. Future daily and weekly selections are rejected, including around week boundaries.
- Daily reads are bounded (100 workout-history rows and 200 meal rows); hitting either bound marks the affected section partial. Hydration uses the repository's daily aggregate operation rather than reading all entries.
- Authenticated identity is captured as an asynchronous staleness guard only. The existing repositories remain the access boundary. Sign-out skips repository reads and returns explicit unauthenticated sections. Auth-state changes invalidate pending loads; stale results return `HomeDashboardSuperseded`.
- Typed repository failures become sanitized section availability reasons. A failure in one top-level feature leaves unrelated feature results usable.
- Startup injects the service through `HomeDashboardRepositoryScope`; `AppShell` passes it to `HomePage` as a prepared dependency. No duplicate Supabase client/auth manager, tab, or dashboard widget set was added.

## Files created

- `lib/features/home/domain/home_dashboard.dart`
- `lib/features/home/domain/home_dashboard_repository.dart`
- `lib/features/home/presentation/home_dashboard_repository_scope.dart`
- `test/features/home/home_dashboard_test.dart`
- `test/features/home/home_dashboard_repository_test.dart`
- `docs/reports/phase-11-prompt-01.md`

## Files modified

- `lib/app/auth_startup.dart` — compose the dashboard service from existing startup repositories/client.
- `lib/main.dart` — provide the composed service to the root app.
- `lib/app/fit_track_app.dart` — expose the service and dispose its auth subscription.
- `lib/app/presentation/app_shell.dart` — pass the scoped service to Home without changing destinations.
- `lib/features/home/presentation/home_page.dart` — accept the future dashboard data source while preserving current content.
- `PROJECT_SPEC.md`, `ARCHITECTURE.md`, `IMPLEMENTATION_STATUS.md`, `DEVELOPMENT_LOG.md` — record the new architecture and status.

## Tests and verification

- `flutter pub get` — **succeeded**; dependency resolution completed with no project dependency changes.
- `flutter test test/features/home --reporter compact` — **20 tests passed**, including new domain/aggregation cases and existing Home weight regressions.
- `flutter test --concurrency=1 --reporter=compact` — **515 passed, 1 skipped**; all other tests passed. The skipped case is the existing compile-time Supabase configuration test that requires local defines.
- `flutter analyze` — **No issues found**.
- `dart format --output=none --set-exit-if-changed lib test` — **237 files checked, 0 changes required**.
- `git diff --check` — **passed**.

## Known limits and deferred work

- This prompt establishes the daily aggregation and weekly domain contracts; it does not add the complete Home dashboard presentation or weekly aggregation queries. Those are reserved for later prompts.
- The Home widget currently retains its existing feature-specific cards while the new service is injected but not yet used to replace or duplicate their fetches.
- No live Supabase connectivity/data, migration execution, or physical-device behavior was tested. No migration or commit was created.
