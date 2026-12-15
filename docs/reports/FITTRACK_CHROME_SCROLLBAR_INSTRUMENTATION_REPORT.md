# FitTrack Chrome Scrollbar Instrumentation Report

**Date:** 2026-12-15  
**Purpose:** Temporary, opt-in runtime diagnostics for a real Chrome reproduction. This does not change scroll behavior or attempt a fix.

## Summary

Added development-only instrumentation around the existing Home `ScrollController` and `ListView`. It records scroll metrics only when they materially change, plus request lifecycle and scroll activity events. It also provides keyboard markers to bracket a manual scrollbar-thumb drag. The instrumentation is disabled by default and additionally guarded by Flutter's `kDebugMode` so a release build cannot emit these diagnostics.

## Files inspected

- `lib/features/home/presentation/home_page.dart`
- `lib/features/home/presentation/home_dashboard_content.dart`
- `lib/features/home/presentation/home_dashboard_weekly_section.dart`
- `lib/features/home/presentation/home_dashboard_repository_scope.dart`
- `test/features/home/home_dashboard_content_test.dart`
- `tool/run_staging.ps1`
- Existing Home scroll stability report and current working-tree status.

## Files changed

- `lib/features/home/presentation/home_page.dart` — observes the current scroll controller and notifications; emits daily/weekly load, refresh, owner-switch, and disposal lifecycle events; registers/removes opt-in marker keys.
- `lib/features/home/presentation/home_scroll_diagnostics.dart` — new diagnostics helper, compile-time opt-in, metric sampling, timestamped privacy-limited output.
- `test/features/home/home_dashboard_content_test.dart` — verifies diagnostics are disabled with the default compile-time configuration.
- `tool/run_staging.ps1` — adds the optional `-HomeScrollDiagnostics` switch to pass the compile-time flag for a local debug Chrome run.
- `docs/reports/FITTRACK_CHROME_SCROLLBAR_INSTRUMENTATION_REPORT.md` — this report.
- `DEVELOPMENT_LOG.md` — dated implementation entry.

No Dashboard layout, loading placeholders, scroll physics, scrollbar visibility, repository results, Supabase configuration, authentication, navigation, or dashboard calculations were changed.

## Instrumentation architecture

- The existing state-owned `ScrollController` and existing keyed `ListView` remain the only Dashboard scrolling surface. The diagnostic helper subscribes to the controller only while enabled and removes its listener at disposal.
- Read-only `ScrollNotification` and `ScrollMetricsNotification` listeners return `false`, so they do not consume notifications or alter scroll handling.
- Metric output includes timestamp, controller identity hash, current `ScrollPosition` identity hash, `pixels`, `minScrollExtent`, `maxScrollExtent`, `viewportDimension`, a coarse `scrolling`/`idle` activity value, daily/weekly loading state, and the most recent application lifecycle event.
- Extent, viewport, or position identity changes are logged immediately. Pixel movement is sampled rather than logged every frame: at most once per 250 ms for movement over one logical pixel, or immediately after movement reaches 48 logical pixels. Scroll start/end activity events are logged separately.
- Application lifecycle events include dashboard state creation/disposal, daily and weekly request start/completion, stale-result discard, refresh start/completion, and account-owner change. No request result contents are included.
- Position identity is an in-process `identityHashCode`, useful for comparing a single log session but not a stable identifier across runs.

## Enablement and manual markers

Diagnostics are **off by default**. From the FitTrack project root, use the existing validated Staging launcher with its optional switch:

```powershell
.\tool\run_staging.ps1 -HomeScrollDiagnostics
```

This adds only `--dart-define=FITTRACK_HOME_SCROLL_DIAGNOSTICS=true` to that debug launch. To run normally with diagnostics disabled, omit the switch:

```powershell
.\tool\run_staging.ps1
```

With the Chrome app focused and diagnostics enabled, press **Ctrl+Alt+Shift+F8** immediately before dragging the scrollbar thumb. Release the mouse after reproducing the jump, then press **Ctrl+Alt+Shift+F9**. These markers emit `manual_thumb_drag_start` and `manual_thumb_drag_end` records. Framework scroll activity and metric events are also recorded between the markers. The shortcut handler returns `false` and is removed when Home is disposed.

Output appears in the Flutter run terminal as `[HomeScrollDiag <ISO timestamp>] ...`. Example (values are illustrative):

```text
[HomeScrollDiag 2026-12-15T14:05:02.000] event=manual_thumb_drag_start state=daily=loading,weekly=loading controllerId=428116 positionId=774212 pixels=812.00 minScrollExtent=0.00 maxScrollExtent=2860.00 viewportDimension=710.00 activity=scrolling isScrolling=true preceding=weekly_request_started
[HomeScrollDiag 2026-12-15T14:05:02.310] event=daily_request_completed state=daily=loading,weekly=loading controllerId=428116 positionId=774212 pixels=1024.00 minScrollExtent=0.00 maxScrollExtent=2860.00 viewportDimension=710.00 activity=scrolling isScrolling=true preceding=daily_request_completed
[HomeScrollDiag 2026-12-15T14:05:02.327] metrics state=daily=loaded,weekly=loading controllerId=428116 positionId=774212 pixels=1024.00 minScrollExtent=0.00 maxScrollExtent=3244.00 viewportDimension=710.00 activity=scrolling isScrolling=true preceding=daily_request_completed
[HomeScrollDiag 2026-12-15T14:05:03.000] event=manual_thumb_drag_end state=daily=loaded,weekly=loaded controllerId=428116 positionId=774212 pixels=1400.00 minScrollExtent=0.00 maxScrollExtent=3670.00 viewportDimension=710.00 activity=idle isScrolling=false preceding=weekly_request_completed
```

Interpretation:

- Same controller/position IDs and viewport, with `maxScrollExtent` changing between the markers: supports extent remapping during the drag.
- Position ID changes: indicates the scroll position was replaced or reattached.
- `viewportDimension` changes: inspect browser viewport, resizing, zoom, or surrounding constraints.
- Extent changes immediately following a daily/weekly completion event identify which asynchronous section transition coincided with the change.
- Stable metrics around the observed skip suggest the remaining cause may be scrollbar pointer/drag behavior; preserve the log and investigate the Flutter Web/Chrome interaction separately.

## Privacy and production safeguards

- The helper accepts only scroll controllers, event names, and loading-state labels. It has no repository, profile, or domain-data dependency.
- It does not log user IDs, names, email addresses, measurements, nutrition, workouts, or result payloads.
- The compile-time flag defaults to false, and `enabled` also requires `kDebugMode`; release/profile application builds do not activate logging or keyboard handlers.
- The launcher does not print configuration values. It prints only whether diagnostics are enabled. Existing credential handling is unchanged.
- Do not add captured terminal output to source control if it contains unrelated application logs.

## Verification

- Dart formatting: `dart --suppress-analytics format lib/features/home/presentation/home_page.dart lib/features/home/presentation/home_scroll_diagnostics.dart test/features/home/home_dashboard_content_test.dart` — passed, no files changed on final run.
- Focused Home Dashboard tests: `flutter test --no-pub --concurrency=1 test/features/home/home_dashboard_content_test.dart` — passed, 19 tests.
- Analyzer: `flutter analyze --no-pub` passed with no issues after replacing a protected `ScrollPosition.activity` read with the public `isScrollingNotifier`. After the final pixel-sampling refinement, the verification rerun stalled after printing `Analyzing fittrack...`; a focused `dart analyze` rerun also stalled after its initial `Analyzing ...` line. Neither final rerun produced an exit code or diagnostics before being interrupted. Analyzer status for the exact final file state is therefore **unverified**; the final focused Flutter tests compiled and passed.
- Default behavior regression: the focused suite includes `Home scroll diagnostics are disabled by default` and it passed.
- `git diff --check` — passed; Git emitted line-ending conversion notices for pre-existing modified files only.
- The first formatter invocation returned an analytics-session file permission error outside the workspace; the SDK's `--suppress-analytics` option allowed the final formatting check to complete. The first focused test attempt found a missing `flutter/services.dart` import; corrected before the passing run. Analyzer initially reported use of a protected ScrollPosition activity member; replaced it with the public `isScrollingNotifier` state. Analyzer then passed before the final pixel-sampling refinement; verification of the exact final state stalled as described above.
- No actual Chrome scrollbar-thumb reproduction was performed during implementation. Runtime metrics, marker delivery, and the interpretation procedure still require the user's local Chrome session.

## Manual Chrome reproduction

1. Launch using `-HomeScrollDiagnostics` and open Flutter DevTools or the Flutter run terminal so log output is visible.
2. Keep the browser viewport fixed. Start a cold Home load, press Ctrl+Alt+Shift+F8, then drag the thumb while daily data completes; release and press Ctrl+Alt+Shift+F9.
3. Repeat with daily complete and weekly data still loading, then during refresh of an already populated Dashboard.
4. Repeat at a narrow viewport, keeping its dimensions fixed during each drag.
5. Compare the marker interval for position identity, extent, viewport, and lifecycle event changes. Record whether the visual skip happened and its timestamp.

## Limitations

- A real browser thumb drag cannot be inferred from Flutter widget tests alone. The keyboard markers bracket the user's interaction; they do not prove the pointer was over the thumb.
- `ScrollStartNotification.dragDetails` is used only to label scroll-start activity when the framework supplies drag details. The manual markers are the reliable way to bracket scrollbar dragging.
- The metrics sampler intentionally omits sub-48-pixel movement until the 250 ms sample interval; very brief changes smaller than that may not produce an individual pixel record, although extent/viewport/position changes are immediate.
- This is diagnostic instrumentation, not a resolution. A future fix should be selected only after reviewing a real Chrome trace.
