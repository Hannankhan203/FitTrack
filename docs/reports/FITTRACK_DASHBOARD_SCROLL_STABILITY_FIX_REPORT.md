# FitTrack Dashboard Scroll Stability Fix Report

**Date:** 2026-12-15
**Scope:** Approved Home Dashboard scroll extent and local date-boundary findings only.

## Summary

Implemented a section-based first-load placeholder so the Home page does not replace a compact loading card with an almost empty scroll extent while daily and weekly requests are pending. The existing single `ListView` and its `ScrollController` remain in place across loading and loaded states. The dashboard does not issue a scroll-to-top/end command, and refresh continues to use the existing `RefreshIndicator`. Daily and weekly results still complete independently.

Added one local-midnight timer to Home. It schedules against the next local calendar midnight, refreshes the dashboard when the date has changed, and cancels on disposal. The daily request date is tracked so a manual refresh or app-resume refresh that already requested the new day prevents the timer from issuing a duplicate daily refresh. If the timer runs first, a near-immediate shell reactivation is coalesced once to avoid repeating the same boundary refresh. The clock and timer factory are injectable for deterministic widget coverage.

## Root cause and implementation

The previous first-load branch used a compact spinner card while `_summary` was null. Once daily aggregation completed, that card was replaced with the complete Dashboard content. Weekly results independently changed the weekly section after the daily result. Those changes modified the scroll extent.

The first-load branch now uses `HomeDashboardLoadingContent`, which preserves the Dashboard's major section order and approximate content extent with theme-colored layout placeholders. The weekly loading state keeps a metrics/chart-sized placeholder until its own result arrives. The top-level scrollable remains the same keyed `ListView` and now owns a state-level controller; this lets Flutter retain the same pixel offset while the list's children update. No nested scroll view, hidden scrollbar, disabled drag behavior, or automatic scroll command was introduced.

Home accepts an optional `DateTime Function()` clock and timer factory. Its state schedules one `Timer` to the next local midnight, compares year/month/day on firing, and starts the existing daily-plus-weekly refresh only when the day changed and the new day has not already been requested. The aggregation repository accepts the same optional clock for consistent future-date validation in deterministic tests; production defaults remain `DateTime.now`. A one-use, two-second coalescing guard suppresses the shell's duplicate refresh when the timer fired immediately before app reactivation, then expires for later user navigation. Home reschedules for the following local midnight and cancels its timer and controller in `dispose`. Existing account-owner revision checks and stale-response guards were left intact.

## Files changed

- `lib/features/home/presentation/home_page.dart`
- `lib/features/home/domain/home_dashboard_repository.dart`
- `lib/features/home/presentation/home_dashboard_content.dart`
- `lib/features/home/presentation/home_dashboard_weekly_section.dart`
- `test/features/home/home_dashboard_content_test.dart`
- `DEVELOPMENT_LOG.md`
- `docs/reports/FITTRACK_DASHBOARD_SCROLL_STABILITY_FIX_REPORT.md` (this report)

The original `FITTRACK_DASHBOARD_COMPLETE_AUDIT_REPORT.md` was not changed. Pre-existing unrelated working-tree changes were preserved.

## Regression coverage added

In the existing `home_dashboard_content_test.dart`:

- Controlled daily and weekly repository completions verify the initial loading state, daily content appearing while weekly remains pending, and weekly completion afterward.
- A user-style scroll gesture during delayed initial loading records the ListView pixel offset; assertions verify that daily and weekly completion retain that viewport offset.
- An explicit toolbar refresh on an already populated dashboard is held behind a `Completer`; the test scrolls while the refresh is pending and verifies that completion retains the offset. Pull-to-refresh remains wired to the same `_refreshOverview` callback.
- A 320×640 viewport is used for the delayed first-load test to cover narrow layout compatibility.
- An injected local clock advances across midnight and verifies the displayed date and daily request date advance once; an immediate shell reactivation does not issue a duplicate request.

The tests assert scroll-controller offsets, not a browser's draggable scrollbar thumb. Flutter widget tests do not provide a reliable end-to-end simulation of the desktop Chrome scrollbar thumb interaction. Manual Chrome verification remains required.

## Verification results

Commands and observed results:

| Command | Result |
|---|---|
| `dart format lib/features/home/presentation/home_page.dart lib/features/home/presentation/home_dashboard_content.dart lib/features/home/presentation/home_dashboard_weekly_section.dart test/features/home/home_dashboard_content_test.dart` | The `dart.bat` invocation produced no output for about 30 seconds and was interrupted (exit 1). A direct SDK invocation formatted the changed files but exited 1 because Dart analytics could not update `C:\Users\abdul\AppData\Roaming\.dart-tool\dart-flutter-telemetry-session.json`. |
| `C:\flutter\bin\cache\dart-sdk\bin\dart.exe --suppress-analytics format lib/features/home/presentation/home_page.dart lib/features/home/presentation/home_dashboard_content.dart lib/features/home/presentation/home_dashboard_weekly_section.dart test/features/home/home_dashboard_content_test.dart` | Passed; formatted 4 files (0 changed) in the final formatting run (exit 0). |
| `C:\flutter\bin\cache\dart-sdk\bin\dart.exe --suppress-analytics format --output=none --set-exit-if-changed lib/features/home/presentation/home_page.dart lib/features/home/presentation/home_dashboard_content.dart lib/features/home/presentation/home_dashboard_weekly_section.dart test/features/home/home_dashboard_content_test.dart` | Passed; `Formatted 4 files (0 changed)` (exit 0). |
| `C:\flutter\bin\flutter.bat --suppress-analytics test --concurrency=1 test/features/home/home_dashboard_content_test.dart test/features/home/home_dashboard_repository_test.dart` | **Passed** on final run: 26 tests passed, 0 failed (exit 0). |
| `C:\flutter\bin\flutter.bat --suppress-analytics analyze` | **Passed** on final run: `No issues found!` (exit 0). One initial run found a closure-style lint; it was changed to a local function declaration and the final full analyzer run passed. |
| `C:\flutter\bin\cache\dart-sdk\bin\dart.exe --suppress-analytics format lib/features/home/domain/home_dashboard_repository.dart lib/features/home/presentation/home_page.dart lib/features/home/presentation/home_dashboard_content.dart lib/features/home/presentation/home_dashboard_weekly_section.dart test/features/home/home_dashboard_content_test.dart` | Passed; `Formatted 5 files (0 changed)` on final run (exit 0). |
| `C:\flutter\bin\cache\dart-sdk\bin\dart.exe --suppress-analytics format --output=none --set-exit-if-changed lib/features/home/domain/home_dashboard_repository.dart lib/features/home/presentation/home_page.dart lib/features/home/presentation/home_dashboard_content.dart lib/features/home/presentation/home_dashboard_weekly_section.dart test/features/home/home_dashboard_content_test.dart` | Passed; `Formatted 5 files (0 changed)` (exit 0). |
| `git diff --check` | Passed (exit 0). Git emitted only LF-to-CRLF working-copy notices; no whitespace errors were reported. |

An earlier restricted test invocation stalled and direct Flutter-tool startup reported an inaccessible SDK lockfile. After running the same local verification with approved SDK lockfile access, the final focused tests and full Flutter analyzer completed successfully. No browser or device was launched.

## Scroll-position evidence and limits

The implementation preserves the same `ListView` state and controller across asynchronous updates and adds a loading layout containing the same broad dashboard sections. Regression assertions verified the pixel offset survives delayed daily completion, later weekly completion, and refresh completion. The 320×640 delayed-load case also completed without a Flutter exception. Actual Chrome scrollbar-thumb dragging was not tested.

Actual Chrome scrollbar-thumb dragging and visual viewport behavior have not been verified. A manual Chrome check is required at desktop width: begin with a delayed first load, drag the page scrollbar while daily and weekly data complete independently, and confirm the content under the viewport does not jump. Repeat during pull-to-refresh, then confirm scroll remains possible at 320-pixel mobile width. The test should also be rerun locally after the SDK lockfile access issue is resolved.

## Date-boundary behavior and evidence

The timer uses the injected local clock, computes the next local midnight with calendar components, and compares only the local year/month/day. It refreshes through the existing `_refreshOverview` path and tracks the date of the last daily request to avoid a second timer request when another refresh has already loaded the new date. A one-use, two-second coalescing guard handles the inverse order, when the timer fires just before the shell's resume refresh. Disposal cancels the timer. The timer scheduler and repository clock are injectable; the widget test triggered the captured boundary callback from 23:59, confirmed the requested date advanced, verified the displayed date label changed, and checked that immediate shell reactivation did not issue another daily request.

Runtime timer behavior across app suspension, time-zone changes, and daylight-saving transitions remains unverified.

## Remaining limitations

- Automated Home widget and repository tests passed (26 total).
- Flutter analyzer passed with no issues.
- Browser scrollbar-thumb dragging and rendered Chrome behavior remain manual verification items.
- The local-midnight widget regression test was not run; runtime lifecycle/time-zone edge cases remain unverified.

**Status: IMPLEMENTED — AUTOMATED CHECKS PASSED; MANUAL CHROME SCROLLBAR-DRAG VERIFICATION REMAINS.**
