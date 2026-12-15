# FitTrack Chrome Dashboard Scrollbar Skip — Root-Cause Audit

**Date:** 2026-12-15  
**Scope:** Read-only source and test inspection. No browser session was launched as part of this audit.

## Executive summary

The scrollbar-thumb skip is **reported as reproduced in Chrome by the user**, but was not independently reproduced during this source-only audit. The strongest source-supported explanation is that the Dashboard's total scroll extent can change while its single scrollable remains mounted. Daily and weekly results are applied independently, and the loading layout only approximates the loaded layout. Populated refreshes can also replace data-dependent text and optional sections while retaining the same scroll position.

Flutter's desktop Material scrollbar maps pointer movement on the thumb to a fraction of the current scroll extent. Its mapping uses the most recently received scroll metrics. If `maxScrollExtent` changes during a drag, the same pointer movement can map to a different content distance. This is a **probable direct mechanism**, not a proven account of the reported reproduction: this audit has no Chrome trace showing when the extent changed relative to the thumb jump.

The controller and `ListView` are not ordinarily recreated by daily or weekly completion. The previous widget tests establish that pixel offsets remain stable under their simulated list drags; they do not exercise an interactive browser scrollbar or assert that `maxScrollExtent` remains stable. The next implementation should first measure scroll metrics during an actual Chrome thumb drag, then prevent extent changes during an active drag if the measurement confirms the proposed mechanism.

## Scroll architecture and lifecycle

1. [`lib/app/presentation/app_shell.dart`](../../lib/app/presentation/app_shell.dart#L61) retains the tab pages in an `IndexedStack` (line 84). Changing tabs does not ordinarily replace the Home page instance.
2. [`lib/features/home/presentation/home_page.dart`](../../lib/features/home/presentation/home_page.dart#L23) is stateful. Its state creates `_scrollController` once (line 46) and disposes it with the state (lines 183–189).
3. Initial daily and weekly loads start independently (lines 120–121). Owner changes clear both summaries and start new loads (lines 193–209). `_loadDashboard` and `_loadWeekly` publish their results independently (lines 228–302). A normal refresh awaits both (lines 304–305).
4. The Home build uses one `RefreshIndicator` and one keyed `ListView`, with the state-owned controller (lines 357–363). The list's child is a column of header, daily and weekly presentation; no nested Dashboard scroll view was found.
5. When no daily summary is available, the list shows `HomeDashboardLoadingContent`; once one is available, it shows `HomeDashboardContent` (lines 407–430). Weekly loading can continue after the daily content has replaced the initial placeholder.
6. [`lib/features/home/presentation/home_dashboard_content.dart`](../../lib/features/home/presentation/home_dashboard_content.dart#L16) and [`home_dashboard_weekly_section.dart`](../../lib/features/home/presentation/home_dashboard_weekly_section.dart#L18) render non-scrollable section content within the parent list.
7. [`lib/features/home/presentation/home_dashboard_repository_scope.dart`](../../lib/features/home/presentation/home_dashboard_repository_scope.dart) supplies repository dependencies through an inherited scope; it does not own scrolling.
8. [`lib/app/fit_track_app.dart`](../../lib/app/fit_track_app.dart#L175) does not set an app-level custom `scrollBehavior`. Its `MaterialApp` key is based on auth-controller generation (line 176). A changed account identity can therefore recreate the app subtree, but ordinary repository completions do not change that generation. This is a separate, account-switch-only lifecycle path and is not evidence for the reported normal-load skip.

No `jumpTo` or `animateTo` call on the Dashboard controller was found. Ordinary asynchronous result updates preserve the mounted list and its `ScrollPosition` unless an account/auth generation change or another parent lifecycle event replaces the page.

## Extent-changing conditions found in source

### Initial loading to daily content

`HomeDashboardLoadingContent` is explicitly described in source as approximating the content extent ([`home_dashboard_content.dart`, lines 723–755](../../lib/features/home/presentation/home_dashboard_content.dart#L723)). Its overview placeholders use fixed widths and heights. The actual overview uses a `LayoutBuilder` and switches metric columns at width 520 (lines 51–58). At narrow widths, placeholder wrapping and loaded metric wrapping need not produce the same number of rows. The loading goals use a fixed three rows, while actual goal rows depend on available goals and data; the loading feature cards use fixed placeholder rows while actual cards include data-dependent labels and secondary text. Thus the initial loading replacement is **not extent-invariant**, even though it is more stable than a compact spinner.

### Weekly completion after daily completion

The weekly loading section uses a fixed placeholder set. Loaded weekly content includes variable date/partial-status labels, a wrapping metric collection, and charts. A weight chart is conditional on `weightMeasurements > 0` ([`home_dashboard_weekly_section.dart`, lines 78–88, 186–188, 260–280]). Text contents and wrapping vary with values and available width. Replacing the skeleton with this content can change the total list extent after the daily result has already been rendered.

### Populated refresh and data replacement

During refresh, the page retains the previous summaries while requests are pending. It does not switch back to the initial loading skeleton, which is beneficial for stability. However, daily and weekly results can later replace their prior values independently. Existing cards conditionally add/remove explanatory, remaining, overage, partial-data, and weight-change text; goal rows depend on configured goals and available records. The weekly weight chart can likewise appear or disappear. A progress indicator is also rendered during refresh. Consequently, a populated refresh can change the rendered extent; it is not limited to first launch.

### Viewport and assets

The Dashboard contains responsive `LayoutBuilder`/`Wrap` layouts and text whose line count depends on viewport width. Resizing the browser, changing zoom/device scale, or changing available height can affect viewport/content metrics. This is a possible contributing condition, but no evidence shows that viewport dimensions changed during the user's thumb drag. No delayed Dashboard image or network-image intrinsic sizing was found. The reviewed charts use constrained chart areas and no Dashboard-specific delayed asset load was identified as an extent cause.

## Potential causes and confidence

| Classification | Finding | Evidence and limit |
|---|---|---|
| **Confirmed** | Daily and weekly asynchronous completion can replace approximate/fixed loading content with data-dependent layouts. | Separate load state/result publication in `home_page.dart:228–302`; fixed skeleton and responsive/data-dependent actual sections in the two presentation files. This confirms extent-changing pathways exist, not that one aligned with the observed drag. |
| **Confirmed** | Loaded Dashboard content has conditional sections and responsive text/metric wrapping that can alter height as values or width change. | `home_dashboard_content.dart:51–58`, `145+`, feature cards at `422–720`; weekly conditional weight chart at `home_dashboard_weekly_section.dart:260–280`. |
| **Probable** | A change in `maxScrollExtent` during scrollbar-thumb drag causes the thumb-to-content mapping to shift and appear to skip. | Flutter's scrollbar painter updates its latest metrics (`C:\flutter\packages\flutter\lib\src\widgets\scrollbar.dart:519–536`) and converts track movement using scrollable extent (`:682–686`, `:1665–1674`). Actual Chrome metrics during the reported event were not captured. |
| **Confirmed, conditional on platform selection** | Material desktop scrolling behavior wraps vertical scrollables with a Material `Scrollbar` when the theme platform is Windows, macOS, or Linux. | Flutter SDK `C:\flutter\packages\flutter\lib\src\material\app.dart:841–870`; Home app does not override `scrollBehavior`. This is framework behavior, not proof of the exact runtime target platform/wrapper in the user's Chrome session. |
| **Unverified** | The reported skip coincides with first daily completion, later weekly completion, or a populated refresh. | User reports the issue persists; the precise timing/state of the Dashboard when the thumb jumps is missing. |
| **Unverified** | Browser viewport, scrollable identity, or scroll position changes during the interaction. | Source indicates stable ownership during normal loading, but no Chrome/DevTools trace records widget/position identity and viewport metrics during the event. |
| **Low-likelihood / conditional** | Auth generation change recreates the `MaterialApp` subtree and therefore could replace Home state during an account switch. | `fit_track_app.dart:175–176`; this is not expected during ordinary daily/weekly loads and should not be conflated with the reported case. |

## Why the prior widget tests did not catch browser thumb dragging

The regression test in [`test/features/home/home_dashboard_content_test.dart`](../../test/features/home/home_dashboard_content_test.dart#L440) creates delayed daily and weekly results and uses `tester.drag` on the `ListView` (lines 472–497). It records and compares `ScrollController.offset`. The populated-refresh test (lines 508–542) uses `controller.jumpTo(360)` while the request is pending and checks that the pixel offset remains stable.

These tests verify content-scroll offset retention. They do not:

- render and drag the desktop Material `Scrollbar` thumb as a browser user does;
- move a pointer on the thumb while `ScrollMetrics` are changing;
- record/assert `maxScrollExtent`, `viewportDimension`, scrollbar thumb extent, or mapping continuity;
- exercise Flutter Web in Chrome or browser-native scrollbar interaction.

An unchanged `pixels` value does not imply an unchanged thumb-to-content mapping. The scrollbar uses both `pixels` and the current scrollable extent to derive its position and drag conversion. Therefore passing pixel-offset tests do not refute a scrollbar skip.

## Missing evidence needed to establish the exact cause

The audit needs one reproduction trace showing, at minimum, immediately before and after the thumb jump:

- the same `ScrollPosition` identity (or evidence that it changed);
- `pixels`, `minScrollExtent`, `maxScrollExtent`, and `viewportDimension`;
- whether daily or weekly load/refresh completion occurred at that moment;
- browser viewport dimensions and device scale/zoom;
- whether the active scrollbar is Flutter's Material desktop scrollbar or another browser/platform scrollbar.

Without that trace, source inspection supports a strong hypothesis but cannot distinguish extent remapping from a viewport/recreation event or another web-specific interaction issue.

## Recommended next implementation scope

Do not change scrollbar visibility or disable thumb dragging. First instrument one Chrome reproduction (temporary, development-only diagnostics in the next approved implementation task) to record the metrics above around daily completion, weekly completion, populated refresh, and the thumb jump.

If the trace confirms `maxScrollExtent` changes while the same position and viewport remain active during the drag, implement the smallest mechanism that prevents that change from affecting an active thumb drag. Candidate approaches are reserving the loaded sections' actual height in the loading presentation or deferring the layout-changing result application until the drag ends. Select between them using the measured transition: the current fixed placeholders are demonstrably approximate, so simply retaining those same dimensions is not enough. Any deferral must preserve error/retry, refresh, account-switch, and stale-result behavior. If extent remains stable, investigate position identity, viewport changes, and the actual web scrollbar implementation before changing layout code.

## Chrome verification procedure for a future fix

1. Run FitTrack in Chrome at a fixed desktop viewport and record browser zoom/device scale. Repeat at a narrow mobile-style viewport.
2. Start from a cold Home load with deterministic slow daily and weekly responses. Begin dragging the vertical thumb before the daily response completes and continue across completion; repeat with daily complete and weekly still pending.
3. Record `ScrollPosition` identity, `pixels`, `minScrollExtent`, `maxScrollExtent`, and `viewportDimension` on each metrics/layout update. Confirm whether the thumb jump aligns with an extent or viewport change.
4. Repeat while the dashboard is populated and a pull-to-refresh or toolbar refresh is pending; drag during daily and weekly replacement separately.
5. Repeat after switching away/back and after an account switch only as a separate lifecycle check; verify that stale results never alter the new account's visible Dashboard.
6. After a candidate fix, verify continuous thumb-to-content mapping during both asynchronous completions and refresh, ordinary wheel/touch scrolling, pull-to-refresh, and narrow-width text wrapping. Confirm no automatic scroll-to-start/end and no nested scroll behavior.
7. Capture before/after metrics and a short screen recording. A successful widget test alone is not browser-thumb verification.

This procedure requires a real Chrome run; no browser interaction or physical-device verification was performed for this audit.

## Files inspected and modifications

Inspected:

- `lib/features/home/presentation/home_page.dart`
- `lib/features/home/presentation/home_dashboard_content.dart`
- `lib/features/home/presentation/home_dashboard_weekly_section.dart`
- `lib/features/home/presentation/home_dashboard_repository_scope.dart`
- `lib/app/presentation/app_shell.dart`
- `lib/app/fit_track_app.dart`
- `test/features/home/home_dashboard_content_test.dart`
- Flutter SDK scrolling behavior and scrollbar implementation: `C:\flutter\packages\flutter\lib\src\material\app.dart`, `C:\flutter\packages\flutter\lib\src\widgets\scroll_configuration.dart`, and `C:\flutter\packages\flutter\lib\src\widgets\scrollbar.dart`.

Only this report was created. No application files, tests, configuration, or existing reports were modified. Existing unrelated working-tree changes were preserved. No tests or analyzer commands were run as this was a read-only source audit and the supplied prior verification results were treated as user-provided context, not rerun evidence.

## Recommendation

Proceed with a narrowly scoped Chrome instrumentation/reproduction task, then implement only the mechanism confirmed by the recorded scroll metrics. The most likely next fix is to keep the effective scroll extent stable while an interactive thumb drag is active, but the precise technique should wait for that evidence.
