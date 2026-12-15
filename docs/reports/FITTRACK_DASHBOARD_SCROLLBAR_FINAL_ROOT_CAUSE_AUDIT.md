# FitTrack Dashboard Scrollbar Thumb — Final Root-Cause Audit

**Date:** 2026-12-15  
**Task type:** Read-only code audit using the supplied diagnostic summary and the current source tree.

## Executive conclusion

The exact cause of the thumb jump is **not yet established**. The user-supplied diagnostics establish that the scroll controller and position identities were stable, the viewport was approximately 449.33 logical pixels, and `maxScrollExtent` varied substantially over time. They do **not** show that those extent changes happened during an actual thumb drag. The user also clarified that the logs were collected after the Dashboard had loaded and while scrolling to the bottom, rather than during the reported thumb-jump event.

The source identifies a credible FitTrack-specific mechanism that can produce these extent changes: Dashboard reloads can be triggered by tab re-selection, app resume, returning from a nested feature page, date-boundary refresh, manual refresh/retry, repository replacement, or account-owner change. The Home state/controller normally survive these revalidations. In addition, the weekly failure path discards an existing weekly summary; a later retry with no summary displays a tall loading skeleton, and completion replaces it with a variable-height populated section. These mechanisms can change scrollbar geometry while leaving controller and `ScrollPosition` identities stable.

However, vertical thumb dragging itself does not call any Dashboard repository reload method. Without the lifecycle event immediately preceding the reported jump and scroll metrics captured during the drag, the evidence cannot establish that a reload or extent change caused that jump. The static Flutter Web list comparison reportedly works, which makes a generic framework failure less likely and points toward FitTrack's runtime state/layout, but it does not isolate which FitTrack mechanism is responsible.

**Conclusion: further runtime evidence is required.** The smallest defensible next step is to capture the existing diagnostic event names and metrics during a marked thumb drag, then address only the reload or section transition that is temporally correlated with the jump.

## Files and functions inspected

- `lib/features/home/presentation/home_page.dart`
  - `_scheduleDateBoundaryRefresh` (lines 142–169)
  - `didChangeDependencies` (175–203)
  - `didUpdateWidget` (205–242) and `_consumeRecentBoundaryRefresh` (244–258)
  - `dispose` (260–273)
  - `_checkAccountIdentity` (275–298)
  - `_loadDashboard` (315–377)
  - `_loadWeekly` (379–419)
  - `_refreshOverview` (421–433)
  - feature return handlers (435–480)
  - `build`, `RefreshIndicator`, and the single keyed `ListView` (483–580)
- `lib/app/presentation/app_shell.dart`
  - lifecycle observer and resume refresh (20–48)
  - `HomePage` construction and `IndexedStack` (61–85)
  - destination selection and refresh-version increments (120–126)
- `lib/features/home/presentation/home_dashboard_content.dart`
  - responsive overview and conditional daily content (51–140, 145–250, feature sections 422–720)
  - initial loading representation (726–800)
- `lib/features/home/presentation/home_dashboard_weekly_section.dart`
  - weekly loading branch (31–63)
  - loaded metrics and conditional content (78–287)
- `lib/features/home/presentation/home_scroll_diagnostics.dart`
  - opt-in event and metrics logging, sampling, and identity fields
- `lib/features/home/domain/home_dashboard_repository.dart`
  - `loadDaily` (161–218) and `loadWeekly` (220 onward)
- `lib/app/fit_track_app.dart`
  - `MaterialApp` identity key based on auth-controller generation (175–185)
- Existing Home Dashboard widget tests, including delayed-load and refresh offset checks.

No application or test files were modified. Only this report was created for the current task.

## Complete Dashboard reload-trigger analysis

| Trigger | Code path and effect | Can explain repeated loading state? |
|---|---|---|
| Initial Home setup / repository change | `didChangeDependencies` starts `_loadDashboard` and `_loadWeekly` once when the repository is first resolved or its identity changes. It clears both summaries. | Yes. A remounted Home state or repository replacement causes initial loading representations. |
| `HomePage` refresh-version change | `didUpdateWidget` reloads daily and weekly data if `refreshVersion` changes (or repository changes). On a same-owner refresh it keeps the existing summaries while requests run. | Yes. Logs show loading flags, while the populated sections generally remain visible. |
| Selecting a different navigation destination | `AppShell._selectDestination` increments the selected destination's refresh version. Leaving Home increments the destination being opened; selecting Home again increments Home's version and causes Home to reload both summaries. The five pages remain under an `IndexedStack`. | Yes, when returning to Home. Home state/controller normally persist, so identity can stay stable. |
| App resume | `AppShell.didChangeAppLifecycleState` records `paused`/`hidden`; the next `resumed` increments the current tab's refresh version. | Yes. A browser/app visibility transition while Home is selected causes a reload with the existing Home state. |
| Return from Hydration, Steps, Weight, or Weight entry routes | `_openHydration`, `_openSteps`, `_openWeight`, and `_logWeight` call `_refreshOverview` after the pushed route completes (lines 435–480). | Yes. Daily and weekly requests restart concurrently after return. |
| Pull-to-refresh or refresh icon | `RefreshIndicator.onRefresh` invokes `_refreshOverview`; the toolbar refresh button does as well when daily loading is false. | Yes. The daily button is disabled while `_loading`, but the refresh indicator remains an available trigger. Multiple refresh paths are not globally deduplicated; revision counters make earlier results stale. |
| Local midnight timer | `_scheduleDateBoundaryRefresh` schedules one callback for the next local date. If the date changed and no daily request has yet covered the new date, it calls `_refreshOverview`, then schedules the next boundary. Disposal cancels it. | Yes, once per date boundary. A near-immediate shell refresh can be coalesced by `_consumeRecentBoundaryRefresh`; it is not a recurring polling loop. |
| Owner identity change | The authenticated-user stream invokes `_checkAccountIdentity`; it returns when the owner ID is unchanged. A real change clears both summaries and requests fresh data. Daily completion also rechecks ownership when its captured owner no longer matches. | Yes, and it deliberately returns to initial loading while protecting against cross-account data. |
| Daily/weekly retry buttons | Daily retry invokes `_loadDashboard`; weekly retry invokes `_loadWeekly`. | Yes. Weekly retry is especially relevant after the weekly failure path has cleared its previous summary. |
| Vertical scroll or thumb drag | No scroll listener, `ScrollNotification`, or thumb event calls `_refreshOverview`, `_loadDashboard`, or `_loadWeekly`. | No source path found. Dragging alone does not initiate repository requests. |

Rebuilding `AppShell` for an ordinary `setState` is not by itself a reload: `HomePage.didUpdateWidget` checks for a changed repository identity or refresh version. The `IndexedStack` preserves offstage page state. Separately, an auth-controller generation change changes the `MaterialApp` key and can recreate the app subtree (`fit_track_app.dart:175–176`), but this is an account/session identity path, not an ordinary scrollbar-drag path.

## Why the supplied logs can show loading again after a completed load

The instrumentation's `daily=loading` and `weekly=loading` labels report request-state booleans, not necessarily that the user sees the initial skeleton again.

- On a same-owner daily refresh, `_loadDashboard` sets `_loading=true` but does not clear `_summary`. The build retains `HomeDashboardContent`, adds the small top refresh indicator, and later replaces the old daily summary with the new one.
- On a same-owner weekly refresh, `_loadWeekly` sets `_weeklyLoading=true` but retains `_weeklySummary`. If one exists, the populated weekly section remains rendered and shows its refresh indicator at the bottom.
- A real owner switch or repository replacement clears summaries, so the initial loading content is shown again.
- A weekly failure or superseded result sets `_weeklySummary=null` and `_weeklyLoading=false` (`home_page.dart:408–417`). A subsequent weekly retry sets loading true while summary remains null, which switches from the short unavailable row to the large loading skeleton; success then swaps it for populated, data-dependent content. This can cause large extent changes without changing controller identity.
- A daily failure with an existing summary retains that summary and adds an inline error. A daily failure without a summary shows the error state in place of initial loading content.

The user-provided summary lacks the individual log lines/event names around the reported extent values. Therefore it is unknown whether those repeated loading booleans came from tab re-selection, browser/app resume, return from a feature route, retries, date rollover, owner change, or overlapping manual refreshes.

## Scroll extent and content-height instability

The initial placeholder is approximate, not a height contract. `HomeDashboardLoadingContent` includes fixed overview blocks, three fixed goal rows, weekly skeleton metrics/charts, and five feature-card skeleton sections (`home_dashboard_content.dart:726–800`). Actual content varies:

- The overview changes metric wrapping at 520 logical pixels (`home_dashboard_content.dart:51–58`).
- Daily goal rows and partial-data text depend on configured goals and availability (`:98–250`).
- Each feature card may show/hide secondary values, remaining/overage text, record status, or weight difference (`:422–720`).
- Weekly loading uses 18 fixed metric skeletons and four chart placeholders (`home_dashboard_weekly_section.dart:31–63`). Populated weekly content has 19 wrapping metrics, value-dependent labels and line wraps, four charts, an optional weight chart and explanatory text, and an optional refresh indicator (`:78–287`).
- Weekly failure removes the existing populated summary and replaces it with a short unavailable message. Retrying then restores the tall skeleton before the loaded result arrives.

The supplied maximum scroll-extent values span 2,641 to 5,952 px, followed by a reduction to 2,819 px. Since the viewport stayed approximately 449.33 px and the position identity was reported stable, these measurements confirm that the scrollable's total content extent changed substantially over the observation window. They do not identify which of the above transitions produced each change, and do not establish that any change coincided with a thumb drag.

## Scrollbar thumb-drag analysis

The active expected widget is Flutter's Material `Scrollbar` from the default `MaterialScrollBehavior` on Windows-target Chrome. FitTrack provides no explicit `Scrollbar`, `ScrollbarTheme`, or custom `ScrollBehavior`; the `MaterialApp` default remains in effect. Home uses one state-owned controller attached to one `ListView`, and `AppShell` keeps Home in an `IndexedStack`.

Flutter's thumb painter recalculates geometry from `viewportDimension`, visible content, total extent, margins, and padding. Thumb dragging maps local thumb-track movement through the current scroll metrics. The framework can therefore keep the same controller and position identities while its scroll extent and thumb geometry change. A static `ListView` with fixed item extent and no reloads does not exercise FitTrack's refresh triggers or changing Dashboard sections, which explains why that control can work even though the framework scrollbar is the same.

The absence of an identity change in the supplied diagnostics makes whole-Home-state recreation less likely for the measured extent changes. It does not prove that the scrollbar's geometry was constant, nor that a position could not be reattached through the same controller. The supplied measurements do make a changing-layout/runtime-state explanation more likely than a controller recreation explanation.

## Correlated findings and confidence

### Confirmed

- Maximum scroll extent changed substantially over the supplied observation window; viewport dimension and reported controller/position identities remained stable.
- Home has several reload triggers that run daily and weekly requests without recreating its scroll controller.
- Same-owner refreshes retain the current summary while requests are pending, so the diagnostic loading state does not always mean the UI reverted to a full skeleton.
- Weekly failure clears the prior weekly summary; a later retry can move through unavailable → tall loading skeleton → populated content.
- Placeholder and loaded content heights are not guaranteed to match.
- Scroll/thumb drag itself has no repository reload call path.
- The separate static Flutter Web list reportedly does not show the symptom.

### Probable

- FitTrack-specific reloads or weekly summary failure/retry transitions are responsible for at least some of the observed maximum-extent variation. This follows from the source and the repeated request-state observations, but event names/outcomes are absent from the supplied summary.
- FitTrack's changing runtime content is a more likely contributor than the generic scrollbar implementation, because the static app reportedly uses default Material scrollbar and behaves normally.

### Unproven

- That any particular `maxScrollExtent` change occurred during the thumb drag or caused the jump.
- Which trigger caused each repeated daily/weekly request.
- Whether weekly requests failed, were superseded, or succeeded during the measured extent sequence.
- Whether the jump correlated with the weekly placeholder/unavailable transition, daily content replacement, text wrapping, viewport change, or another web-specific pointer/scrollbar behavior.

## Most likely root cause and smallest correct next fix

The best current code-supported explanation is **repeated Dashboard revalidation in the persistent `AppShell`, combined with content-height changes on result/failure transitions**. In particular, selecting Home after another tab or resuming after a hidden/paused state starts both requests again without changing the Home controller; and weekly failure/retry can switch the weekly region between a short unavailable row, tall skeleton, and variable-height data.

This is a likely mechanism for the changing scroll extent, not a confirmed cause of the thumb jump. The next step should not be a blanket fixed-height layout or a scrollbar workaround. Use the existing opt-in logs to record the full event lines between F8/F9 markers while dragging; include daily/weekly request start/completion, result outcome if safely added as an enum label (never payload), all extent values, and controller/position identities. Correlate the exact jump with those events.

If the trace identifies repeated automatic refreshes as the cause, the smallest correction is to remove or coalesce only the redundant trigger while preserving intentional refresh on account change, date boundary, and meaningful return/navigation. If it identifies weekly failure/retry layout churn, retain the last successful same-owner weekly summary on refresh failure and expose a compact stale-data/error indication rather than collapsing to the unavailable row; do not alter owner-switch clearing. If metrics remain stable through the jump, stop changing Dashboard layout and investigate framework pointer-coordinate/scrollbar behavior with the static control and a debugger at Flutter's thumb mapping path.

## Additional evidence required

1. The complete, sanitized diagnostic log from Ctrl+Alt+Shift+F8 to Ctrl+Alt+Shift+F9 during the actual jump. Keep all lifecycle event names and timestamps; current logger does not emit private payloads.
2. A clear note of whether the user had reselected Home, returned from a feature route, resumed a hidden browser tab, pulled to refresh, or crossed local midnight immediately before the logs.
3. Browser viewport width/height, browser zoom, device scale, and confirmation that runtime `defaultTargetPlatform` is Windows.
4. Whether the max-scroll-extent shrink fallback in Flutter `RawScrollbarState._getPrimaryDelta` was entered at the jump. If needed, inspect locally with a debugger; current Home diagnostics do not log its private local pointer coordinates or branch variables.
5. If possible, repeat the same thumb drag on the static control and FitTrack at identical viewport/zoom, while recording whether the scrollbar itself or only the content position jumps.

## Recommendation

Do not implement a scrollbar, physics, or layout fix yet. First capture one marked Chrome drag trace with the event names and correlate it to the extent timeline. This is the minimum evidence needed to choose between coalescing an unnecessary reload, preserving weekly content on refresh failure, and investigating thumb-coordinate mapping. The exact root cause is **not established** by the current evidence.

## Changes and safety

Only `docs/reports/FITTRACK_DASHBOARD_SCROLLBAR_FINAL_ROOT_CAUSE_AUDIT.md` was created. No application code, configuration, migrations, tests, or prior diagnostic instrumentation was modified. No Supabase connection or migration operation was performed. Existing uncommitted changes were preserved.
