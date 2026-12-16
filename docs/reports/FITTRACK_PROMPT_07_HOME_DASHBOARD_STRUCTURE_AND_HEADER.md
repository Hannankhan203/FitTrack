# FitTrack Prompt 07/20 — Home Dashboard Structure & Header

**Date:** 2026-12-16  
**Status:** Implemented; Flutter verification and live visual inspection remain blocked/unverified.

## Summary

Restructured the Home presentation around the existing daily snapshot, goals, current quick actions, and supporting daily details. The welcome area is now editorial and responsive, the existing five overview values have a restrained highlighted surface, quick actions are grouped once, and supporting details adapt to a two-column layout on wide Home content. The weekly activity section remains intact and follows daily details. No metrics, calculations, repositories, authentication behavior, destinations, navigation shell, or data semantics changed.

## Initial audit and existing architecture

The implementation was inspected before editing, together with the Prompt 01–06 redesign reports and the current visual identity/design-system guide. The Home view is implemented by `home_page.dart`, `home_dashboard_content.dart`, and `home_dashboard_weekly_section.dart`; daily/weekly aggregation and availability remain defined by Home domain/repository code and supplied through the existing repository scope.

`HomePage` owns the existing single `SingleChildScrollView` and its state-owned `ScrollController`, pull-to-refresh, independently loaded daily/weekly state, retry/error states, display-name lookup, account-switch guards, and local-midnight refresh. It supplies existing feature navigation callbacks to `HomeDashboardContent`. The daily summary supplies the five snapshot values, goals and supporting feature summaries; the weekly section uses its existing weekly summary. The header's date uses `MaterialLocalizations.formatFullDate` on the existing injected/local clock.

Before this change, the header was a generic `AppCard`; Daily overview, daily goals, weekly activity and five supporting feature cards followed in a largely uniform vertical stack. Existing `Open …` actions were placed inside the supporting cards. Existing `HomeDashboardLoadingContent` used layout placeholders, but its order reflected the old presentation.

## Presentation changes

### Greeting and date

The welcome text now uses the established headline typography and is not boxed in a generic card. The current authenticated display name and “Welcome back” fallback are unchanged. The date remains localized using the existing Material localization call and the existing key. At content widths below 480 px, the text and refresh control use a compact wrapping composition; wider content retains the brand icon, text, and refresh action in one row. Refresh availability, tooltip, callback and loading semantics are unchanged.

### Hierarchy and featured overview

The order for populated Home content is now:

1. Daily overview heading and the same five current snapshot metrics.
2. Existing partial-data notice, when applicable.
3. Existing daily goals and their existing manage actions.
4. One Quick actions group with the five existing feature destinations.
5. Today’s activity with the existing workout, nutrition, hydration, steps and weight details.
6. Existing Weekly activity section and charts.

Daily overview uses the existing `FeatureSurface` and theme primary color as a restrained accent edge. Its values, availability and compact metric presentation are unchanged; detailed metric redesign remains out of scope for Prompt 08. Each supporting detail section remains a neutral `AppCard`. The existing “Log a measurement” action remains with Weight Management.

### Quick actions

The existing labels and callbacks are presented in one responsive group: Open Workouts, Open Nutrition, Open Hydration, Open Daily Steps, and Open Weight Management. They retain their destinations and existing semantics. The Open actions were removed from the individual detail cards to prevent duplicate controls; no destinations or actions were added. Daily goal management actions and error-state retry/navigation remain unchanged.

### Responsive composition

- Daily overview metrics retain their existing two/three-column behavior at 520 px.
- Quick actions use one column below 480 px, two from 480 px, and three from 760 px of available Home content width.
- Supporting detail cards use one column below 720 px and two columns at/above 720 px.
- The Home content remains capped at the existing 840 px maximum. The application shell breakpoint remains unchanged.
- Layouts are content-height driven; no new fixed-height sections or nested vertical scrollables were introduced.

### Loading, error, empty, theme, accessibility and scroll behavior

The loading presentation follows the new section order and responsive action/detail grouping. It contains neutral noninteractive placeholders, not fabricated values. Existing initial load, refresh progress, retry, partial availability, unavailable data and empty values retain their behavior. New surfaces and placeholders use active `ColorScheme` roles; both light/dark themes continue to be exercised by existing Home tests. Button labels and minimum Material button targets are retained, and section headings remain visible text.

No change was made to the one-scroll-surface architecture, controller ownership, pull-to-refresh, async ordering, account-switch protection, scroll offset, bottom clearance, or local date-boundary refresh. Existing regression tests for these behaviors remain in the focused Home test file.

## Files inspected

- `lib/features/home/presentation/home_page.dart`
- `lib/features/home/presentation/home_dashboard_content.dart`
- `lib/features/home/presentation/home_dashboard_weekly_section.dart`
- `lib/features/home/presentation/home_dashboard_repository_scope.dart`
- `lib/features/home/domain/home_dashboard.dart`
- `lib/features/home/domain/home_dashboard_repository.dart`
- `lib/app/presentation/app_shell.dart`
- `test/features/home/home_dashboard_content_test.dart`
- `test/features/home/home_dashboard_test.dart`
- `test/features/home/home_weight_dashboard_test.dart`
- Prompt 01–06 reports listed in Prompt 07 and `docs/design/FITTRACK_VISUAL_IDENTITY_AND_DESIGN_SYSTEM.md`.

## Files created or modified

- Modified `lib/features/home/presentation/home_page.dart`.
- Modified `lib/features/home/presentation/home_dashboard_content.dart`.
- Modified `test/features/home/home_dashboard_content_test.dart`.
- Modified `docs/design/FITTRACK_VISUAL_IDENTITY_AND_DESIGN_SYSTEM.md` to document Home-specific composition and breakpoints.
- Created this report.
- Updated `DEVELOPMENT_LOG.md` with the dated Prompt 07 entry.
- Preserved the pre-existing working-tree edit in the design guide that removes a duplicated authentication presentation section; it was not reverted.

## Tests and verification

Added regression coverage for:

- Fallback greeting, localized date and the existing refresh control.
- The visible order of key Home sections.
- Presence of every current quick action and exact callback dispatch (extending existing callback coverage).
- Compact versus wide supporting-card composition at mobile, tablet and desktop test widths.

Existing Home coverage continues to assert authenticated-name updates, loading/weekly completion, scroll retention, refresh offset, local-midnight behavior, partial/unavailable/empty values, dark theme, 320 px layout and enlarged text. Tests were not removed or weakened.

Actual command outcomes:

- `C:\flutter\bin\cache\dart-sdk\bin\dart.exe format lib/features/home/presentation/home_page.dart lib/features/home/presentation/home_dashboard_content.dart test/features/home/home_dashboard_content_test.dart` — **exit 1**. The first run formatted all three files (`3 files (3 changed)`); a final run reported `3 files (0 changed)`. Both runs then failed to update the user-profile telemetry session file at `C:\Users\abdul\AppData\Roaming\.dart-tool\dart-flutter-telemetry-session.json` with Access denied. Formatting was applied, but the command did not exit successfully.
- `C:\flutter\bin\flutter.bat --suppress-analytics test --concurrency=1 test/features/home/home_dashboard_content_test.dart` — produced no output for approximately 40 seconds. The command was polled twice; process details could not be inspected because Windows CIM access was denied and no Flutter/Dart/Java process appeared in the available process listing. The one stalled command was stopped with Ctrl+C (exit 1); no competing Flutter command was left running.
- `C:\flutter\bin\cache\dart-sdk\bin\dart.exe --disable-dart-dev C:\flutter\bin\cache\flutter_tools.snapshot --suppress-analytics test --concurrency=1 test/features/home/home_dashboard_content_test.dart` — **exit 1**, explicit SDK blocker: Flutter could not open `C:\flutter\bin\cache\lockfile` (access denied).
- `C:\flutter\bin\cache\dart-sdk\bin\dart.exe --disable-dart-dev C:\flutter\bin\cache\flutter_tools.snapshot --suppress-analytics analyze` — **exit 1**, same SDK lockfile access error; analyzer did not start.
- `C:\flutter\bin\cache\dart-sdk\bin\dart.exe --disable-dart-dev C:\flutter\bin\cache\flutter_tools.snapshot --suppress-analytics test --concurrency=1` — **exit 1**, same SDK lockfile access error; full suite did not start.
- `C:\flutter\bin\cache\dart-sdk\bin\dart.exe --disable-dart-dev C:\flutter\bin\cache\flutter_tools.snapshot --suppress-analytics build web --debug` — **exit 1**, same SDK lockfile access error; Web build did not start.
- Formatting verification `C:\flutter\bin\cache\dart-sdk\bin\dart.exe format --output=none --set-exit-if-changed lib/features/home/presentation/home_page.dart lib/features/home/presentation/home_dashboard_content.dart test/features/home/home_dashboard_content_test.dart` — **exit 1**; formatter reported **3 files (0 changed)**, then hit the same telemetry-session Access denied error. A second attempt with `--disable-analytics` also reported 0 changed and exited 1 on that telemetry error.
- Browser/device inspection — **not performed**. No actual Chrome appearance, viewport resize, loading state or scrollbar drag is claimed.
- `git diff --check` — **exit 0**. Git printed Windows working-copy LF-to-CRLF normalization warnings for tracked files; it reported no whitespace errors.

## Preserved behavior and limitations

All five shell destinations, Home actions, data sources, calculations, goals, records, date semantics, partial/error states, async/account guards, pull-to-refresh and scroll retention remain unchanged. Prompts 08/09 were not started: individual metric and chart designs were not changed.

The main limitation is verification: Flutter tests, analyzer and Web build could not be executed because the SDK cache lockfile access is denied in the current execution context. Desktop Chrome and physical-device visual behavior therefore still require user-local verification.

## Readiness for Prompt 08/20

The structural composition scope for Prompt 07 has been implemented. Automated verification is incomplete until the focused Home tests and analyzer can run in a Windows context with Flutter SDK cache access. Prompt 08 remains unstarted.

## Prompt 07 corrective verification — FeatureSurface test theme

Subsequent user-local Home test failures identified a harness mismatch: `FeatureSurface` requires the `AppSurfaceColors` extension and force-unwraps it. The production `AppTheme.light` and `AppTheme.dark` register that extension. Several Home page tests had bare `MaterialApp`/framework-default themes, which do not. Those Home test harnesses now use the actual application themes; the separate Home weight test's custom `ThemeData.dark` was likewise replaced with `AppTheme.dark`. Production component behavior was not changed because the requirement is part of the shared FitTrack theme contract and the real app always supplies it.

A focused regression test renders the Home page with both `AppTheme.light` and `AppTheme.dark`, asserts `AppSurfaceColors` is registered, and checks that the overview renders without widget exceptions. The focused Home files and analyzer still cannot execute in this environment because Flutter cannot open the SDK cache lockfile. Formatter passes leave no source changes, but Dart exits 1 after its telemetry-session access is denied. Exact corrective verification is recorded in `docs/reports/FITTRACK_PROMPT_07_FEATURE_SURFACE_TEST_FAILURE_CORRECTION.md`.
