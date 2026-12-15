# FitTrack Dashboard Scrollbar — Layout-Churn Root-Cause Audit

**Date:** 2026-12-15
**Scope:** Read-only source inspection and analysis of the user-supplied Chrome drag trace. No application runtime was independently reproduced during this audit.

## Executive conclusion

The supplied runtime trace confirms large `maxScrollExtent` changes **during a marked scrollbar thumb drag**, while the controller ID, `ScrollPosition` ID, and vertical `viewportDimension` remained stable. The later daily/weekly request starts occurred after the drag ended and cannot explain the earlier measurements.

The leading source-supported cause is the Home page's outer `ListView(children: ...)` layout: it uses Flutter's variable-height `SliverList` estimator with only a few direct children of radically different sizes. The main Dashboard is one large `HomeDashboardContent` or `HomeDashboardLoadingContent` column child, while the header, spacers, progress bar, error card, and footer are small separate children. Until all direct children are laid out, Flutter estimates remaining scroll extent using the average extent of laid-out children. As a thumb drag crosses layout/cache boundaries, that average can change sharply. The estimate can swing high when the giant Dashboard column dominates the sample and then fall when the small trailing spacer is actually laid out. This can occur with stable controller and position identities and without a repository request.

That mechanism fits both the timing and scale of the observed `+2,191.33 px` and `-3,293 px` changes, and it explains why a static `ListView.builder` with many similarly sized rows behaves normally. The runtime log did not capture direct sliver child indices, their laid-out sizes, or `RenderSliverList.geometry.scrollExtent`, so attributing each exact number to a particular child transition remains **strongly suspected, not directly proven**. Dynamic Dashboard content or width changes remain alternative contributors if a corresponding event occurred during the drag.

**Exact widgets responsible for the individual logged jumps are not conclusively identified.** The most likely structural root cause is the outer `RenderSliverList` estimating a tiny heterogeneous child list, rather than a chart animation, controller replacement, or the later reload requests. A small local experiment with a single box scroll child is the next confirmation step before a production correction.

## Runtime evidence supplied by the user

The user reports these actual Chrome thumb-drag observations:

- Controller ID `492517571` and `ScrollPosition` ID `1036422153` remained stable.
- The vertical viewport dimension was initially `448.00` logical pixels.
- During the marked drag:

  | Timestamp | `maxScrollExtent` | Change from previous |
  |---|---:|---:|
  | 09:59:10.305 | 4,118.67 | — |
  | 09:59:24.227 | 6,310.00 | +2,191.33 |
  | 09:59:34.066 | 3,017.00 | −3,293.00 |
  | 09:59:38.664 | Drag ended | — |

- After the drag, extents were 3,049.00 at 09:59:46.575, 3,017.00 at 09:59:47.174, 2,819.67 at 09:59:48.608, 5,916.67 at 09:59:50.115, and 3,856.00 at 09:59:51.703.
- Daily and weekly requests started at 09:59:45.991 and 09:59:46.007, after the marked drag ended.
- A separate static Flutter Web `ListView.builder` using the same SDK and Chrome reportedly did not reproduce the jump.

These measurements establish extent changes during the drag and stable identity/vertical viewport measurements. They do not include horizontal viewport width, Dashboard request/result events during the drag, visible sliver child indices or extents, scroll `pixels` at each transition, or individual section render-box sizes. The post-drag request starts are kept separate from the in-drag measurements and are not treated as their cause.

## Files and functions inspected

### FitTrack

- `lib/features/home/presentation/home_page.dart`
  - `_HomePageState` and its single `_scrollController` (lines 47–60)
  - diagnostics and scroll notification observers (lines 74–140)
  - `_scheduleDateBoundaryRefresh` (142–169)
  - `didChangeDependencies` (175–203)
  - `didUpdateWidget` and boundary-refresh coalescing (205–258)
  - `dispose` and account identity handling (260–298)
  - `_loadDashboard` and `_loadWeekly` (315–419)
  - `_refreshOverview` and child-route return handlers (421–480)
  - the `RefreshIndicator`, direct `ListView(children: ...)`, and all conditional top-level children (483–580)
- `lib/features/home/presentation/home_dashboard_content.dart`
  - `HomeDashboardContent.build` and its large root `Column` (16–140)
  - conditional daily goals and all five feature-card builders (145–720)
  - `HomeDashboardLoadingContent` and fixed placeholder sections (726–810)
- `lib/features/home/presentation/home_dashboard_weekly_section.dart`
  - loading branch, loaded branch, optional weight section, refresh indicator (22–287)
  - `_Metric` and `_WeekBars` (295–383)
- `lib/features/home/presentation/home_scroll_diagnostics.dart`
  - events, identity/metric output, and sampling behavior
- `lib/features/home/domain/home_dashboard_repository.dart`
  - daily/weekly asynchronous aggregation entry points and generation handling
- `lib/app/presentation/app_shell.dart`
  - lifecycle, refresh-version updates, page retention in `IndexedStack`
- `lib/app/fit_track_app.dart` and `lib/core/theme/app_theme.dart`
  - app identity, default scroll behavior, theme and scrollbar overrides
- `test/features/home/home_dashboard_content_test.dart`
  - ordinary scroll-offset retention coverage
- Prior reports: `FITTRACK_CHROME_SCROLLBAR_INSTRUMENTATION_REPORT.md`, `FITTRACK_DASHBOARD_SCROLLBAR_FINAL_ROOT_CAUSE_AUDIT.md`, and `FITTRACK_DASHBOARD_SCROLL_STABILITY_FIX_REPORT.md`.

### Flutter SDK

The local `C:\flutter\bin\cache\flutter.version.json` reports Flutter 3.47.6 stable and Dart 3.13.5.

- `C:\flutter\packages\flutter\lib\src\widgets\scroll_view.dart`
  - `ListView` constructor and `buildChildLayout` (`1316–1360`, `1708–1720`)
- `C:\flutter\packages\flutter\lib\src\rendering\sliver_list.dart`
  - `RenderSliverList.performLayout`, visible-child layout and scroll-extent estimation (`:46–340`)
- `C:\flutter\packages\flutter\lib\src\widgets\sliver.dart`
  - `_extrapolateMaxScrollOffset` and child-manager estimate (`:1129–1171`)
- `C:\flutter\packages\flutter\lib\src\widgets\scroll_delegate.dart`
  - `SliverChildListDelegate` and its exact child count (`:633–797`)
- `C:\flutter\packages\flutter\lib\src\material\app.dart`
  - default `MaterialScrollBehavior` and automatic desktop `Scrollbar` (`:841–875`, `:1161–1163`)
- `C:\flutter\packages\flutter\lib\src\widgets\scrollbar.dart`
  - scrollbar metric update, geometry, thumb mapping, and drag conversion (`:408–467`, `:523–539`, `:682–714`, `:1638–1702`, `:1727–1797`)

## Dashboard section-by-section layout lifecycle

### Outer Home scrollable

The build constructs one `RefreshIndicator` around one keyed `ListView`, using the state-owned controller and `AlwaysScrollableScrollPhysics`. It is a `ListView(children: [...])` without `itemExtent`, `itemExtentBuilder`, or `prototypeItem`. In Flutter 3.47.6, that constructor creates a `SliverChildListDelegate`; `ListView.buildChildLayout` selects a `SliverList` when none of those extent hints is supplied.

In the normal loaded state, the direct sliver children are approximately:

1. Header `Row` (welcome text, date, refresh button).
2. Vertical spacer.
3. One `HomeDashboardContent` widget whose root is a `Column` containing the daily overview, goals, weekly section, partial notice, and all five feature cards.
4. Trailing spacer.

When refreshing or showing an inline error, the conditional indicator/error adds more direct sliver children. During first load, the main content slot is a single large `HomeDashboardLoadingContent` column. Thus the outer variable-height list consists of only a handful of items, with one very tall item and several small ones.

### Daily overview and goals

- The loaded overview is a `Wrap` whose metric widths and number of rows depend on available cross-axis width. The `LayoutBuilder` switches columns at 520 logical pixels (`home_dashboard_content.dart:51–58`).
- Goal rows depend on configured goals, available/partial data, and progress state (`:145–250`).
- The overview values and several labels vary with summary contents.
- The loading overview instead uses five fixed `145 × 74` placeholder blocks (`:774–789`), which do not guarantee the same row count or height as the loaded responsive layout.

These can change actual content height after a data update or width change, but the supplied evidence does not show such a change during the marked drag.

### Weekly section

- Loading (`home_dashboard_weekly_section.dart:31–63`) renders 18 fixed metric placeholders and four fixed `76 px` chart placeholders.
- Loaded metrics use a 145-pixel width and dynamic labels/values in a `Wrap` (`:78–207`). Text can wrap differently with width or values.
- Four `_WeekBars` charts are always present (`:211–258`); a fifth weight chart is conditional on recorded measurements (`:260–280`).
- During refresh with a prior summary, that populated section remains and appends a small progress indicator (`:281–287`). If the request fails or is superseded, `_loadWeekly` sets `_weeklySummary=null` and `_weeklyLoading=false`; a subsequent retry changes the unavailable row into the tall loading representation, then back to loaded content (`home_page.dart:408–417`).

Thus weekly state can cause real large changes when the summary is removed or a retry begins. It is not enough to see `weekly=loading` in diagnostics: with an existing `weeklySummary`, the loaded content remains rendered.

### Workout, nutrition, hydration, steps, and weight cards

These are part of the same `HomeDashboardContent` root `Column`, not individual outer `ListView` children (`home_dashboard_content.dart:422–720`). Their card composition is largely stable, but conditional lines and unavailable/partial states affect their heights: e.g. calorie difference (`:532`), hydration remaining (`:600`), steps remaining (`:656`), and latest weight/goal difference (`:713`). Short numbers, long labels, narrow widths, and partial sections can alter wrapping. No individual card has an intrinsic-size or asynchronous measurement mechanism in the inspected source.

### Error, retry, loading and owner states

- Same-owner daily refresh retains `_summary`, shows a top progress bar and later replaces the summary. It does not normally replace the entire daily area with the first-load skeleton.
- A true owner change clears both daily and weekly summaries, then shows first-load placeholders while reloading.
- Daily failure with an existing summary retains the content and adds an inline error; failure without a summary displays the retry/error card.
- Weekly failure clears the prior summary and displays a short unavailable row. A later retry can show the large weekly skeleton.

The supplied request starts after the drag can explain later extent changes, but cannot explain the three measurements within the drag. The supplied excerpt is not a complete request-event log, so any earlier unreported trigger or completion is not excluded.

## Charts, animation, and responsive layout

`_WeekBars` is a normal widget tree built from a title, spacing, and `SizedBox(height: 76)` containing a `Row` of bars. Each bar height changes between 2 and 52 pixels based on values, but it is inside an `Expanded` within the fixed-height chart box (`home_dashboard_weekly_section.dart:315–382`). The chart has no `CustomPaint`, animation controller, async measurement, intrinsic sizing, or data-dependent parent height. Its changing bars affect painting, not the chart's outer layout height.

The weekly metric `Wrap`, daily overview `Wrap`, and Text line wrapping can change card height with cross-axis width. The supplied `viewportDimension=448` is the vertical scroll viewport; it is not the browser's viewport width. No horizontal width trace accompanies the large extent changes, so a width change is not ruled out, but no width change is reported. The only inspected responsive breakpoint is the overview's 520-pixel cross-axis width breakpoint.

**Conclusion:** charts are not a credible source of multi-thousand-pixel height changes by themselves. Actual summary/placeholder/error transitions and the outer sliver's extent estimator are much stronger candidates.

## Confirmed layout mechanism in Flutter's `SliverList`

Flutter's `RenderSliverList` lays out children needed for the visible and cache region. If it has not reached the final child, it asks the child manager to estimate total scroll extent. The child manager falls back to `_extrapolateMaxScrollOffset`, which computes:

`averageExtent = (trailingScrollOffset - leadingScrollOffset) / reifiedCount`

`estimatedTotal = trailingScrollOffset + averageExtent * remainingCount`

The local SDK implementation is [`sliver.dart:1129–1142`](C:/flutter/packages/flutter/lib/src/widgets/sliver.dart#L1129). When the giant Dashboard column is among the measured children, its height can dominate the average used to estimate still-unlaid trailing children such as a small footer. As the scroll position advances and those children are materialized, the estimate is replaced by their actual small extents. Since thumb dragging itself advances the scroll position and causes new sliver layout, this mechanism is directly capable of changing `maxScrollExtent` during a drag without any repository call, controller replacement, or viewport-height change.

FitTrack's current outer list has the adverse shape for this estimator: a handful of heterogeneous direct children, including one large aggregate column and small spacers. The reported +2,191.33 and −3,293 pixel corrections are consistent in direction and scale with average-estimate refinement around that large child and a small trailing child. The source proves the estimator behavior and FitTrack's child shape; the supplied runtime values prove the extent corrections occurred during the drag. But the log does not include `firstIndex`, `lastIndex`, per-child `RenderBox.size`, or the sliver's `scrollExtent`, so assigning each exact correction to “Dashboard column entered” and “footer materialized” remains a **strongly suspected correlation**, not a direct runtime observation.

This also explains the static comparison: a builder list with many similarly sized static rows gives the estimator a representative average as rows are materialized; if fixed `itemExtent` is used, Flutter can select a fixed-extent sliver and derive total extent from item count. Either shape avoids extrapolating a tiny heterogeneous set where one item is several thousand pixels and another is a few dozen.

## Analysis of each observed change

| Observation | Assessment |
|---|---|
| `4,118.67 → 6,310.00` during drag | **Strongly suspected:** the laid-out-child sample/remaining-child estimate changed as thumb movement brought different outer sliver children into layout. The large aggregate Dashboard child can rapidly alter the average. A daily/weekly result update or horizontal width change could also alter the column's true height, but no corresponding event/width evidence was supplied. |
| `6,310.00 → 3,017.00` during drag | **Strongly suspected:** a large estimated trailing extent was corrected when small trailing content became laid out or the relevant layout window changed. The change magnitude is consistent with the Dashboard aggregate being overrepresented in the estimated size of remaining small children. Direct child-index/size evidence is absent. |
| Post-drag values `3,049 → 3,017 → 2,819.67 → 5,916.67 → 3,856` | The daily/weekly requests start at `09:59:45.991/.007`, after the drag ended at `09:59:38.664`, so they cannot account for the in-drag corrections. They may explain some subsequent content/layout changes, but request outcomes and event-to-metric ordering were not supplied. Sliver estimate correction may also continue as the user scrolls after the drag. Exact assignment is **not established**. |

No parent vertical viewport change is indicated by the stable 448 px measurement. It does not rule out a browser width change. Stable controller and `ScrollPosition` IDs rule against whole scrollable replacement during the captured interval, but do not rule against changing `ScrollMetrics` produced by the same `RenderSliverList`.

## Reload and lifecycle triggers

`home_page.dart` has these request paths:

- Initial/replaced repository in `didChangeDependencies` (`175–203`).
- Repository or `refreshVersion` change in `didUpdateWidget` (`205–242`).
- Actual owner change through the authenticated user stream (`275–298`).
- Daily and weekly request completion/state updates (`315–419`).
- Combined refresh from pull-to-refresh and toolbar refresh (`421–433`, build `483–580`).
- Return from Hydration, Steps, Weight management, or weight entry routes (`435–480`).
- Local-midnight timer (`142–169`).
- Daily and weekly retry actions.

`AppShell` increments the selected destination's refresh version when navigating to a different tab (`app_shell.dart:120–126`) and increments it again on resume after the app was hidden/paused (`:38–48`). Selecting Home again or resuming while Home is selected therefore reloads both summaries while preserving the `HomePage` state and controller. `AppShell` keeps pages in an `IndexedStack` (`:84`).

No scroll-controller, thumb, or scroll-notification handler invokes a repository reload. The later request starts in this trace are after the thumb-drag marker ended. Any claim that a refresh caused the in-drag extent corrections is therefore **not established** by the supplied evidence. The `SliverList` layout/estimation path, by contrast, is invoked by scroll traversal itself.

## Scrollbar mapping implications

The active Windows-target Chrome implementation is Flutter's default Material `Scrollbar`, inserted by `MaterialScrollBehavior`. Its painter derives thumb extent and thumb position from `viewportDimension`, current content extents, and `pixels`. During a thumb drag, framework track movement is mapped into scroll pixels using the current painter metrics. Consequently, large `maxScrollExtent` corrections can resize/reposition the thumb and alter pointer-to-content mapping even while controller/position identity stays fixed.

This explains why mouse-wheel/touchpad scrolling can appear smooth while thumb dragging skips. Both use the same scroll position, but the scrollbar drag adds track-to-content coordinate mapping based on current metrics. A correction to estimated extent may simply change where the thumb is painted during ordinary scrolling; during an active drag it can change how later pointer deltas map to pixels.

## Root-cause candidates ranked

| Rank | Candidate | Confidence | Evidence |
|---:|---|---|---|
| 1 | Heterogeneous `ListView(children:)` outer `SliverList` repeatedly refines its average-based `maxScrollExtent` estimate as thumb scrolling lays out different direct children. | **Strongly suspected; mechanism confirmed by SDK source.** | FitTrack has only a few direct children including one multi-thousand-pixel Dashboard column and small spacers. Flutter SDK extrapolates unknown child extents by the average measured child height. Runtime extent swings occur during drag with stable identity and viewport; a static list works. No child-index/size trace yet. |
| 2 | Daily/weekly content, error, or placeholder transition changes the actual height of the large Dashboard column during the drag. | **Possible, not established.** | Source contains significant branch differences; no complete lifecycle events during the marker interval were supplied. The known request starts occur after the drag. |
| 3 | Responsive wrapping changes because browser cross-axis width or text scale changes. | **Low likelihood, unverified.** | Cross-axis width not in diagnostics; no width change reported. Would need large content reflow to match multi-thousand-pixel swing. |
| 4 | Chart data/painting or chart animation changes parent height. | **Unsupported by inspected source.** | Bars are inside fixed 76 px chart boxes; no animation, custom painter, intrinsic chart sizing, or async measurement exists in these widgets. |
| 5 | Controller/position replacement or vertical viewport resize. | **Contradicted by supplied evidence for the measured interval.** | Controller ID, position ID, and vertical viewport remain stable. |
| 6 | Generic Flutter/Chrome scrollbar defect independent of app layout. | **Less likely, not fully ruled out.** | Static app with same SDK/Chrome reportedly works; FitTrack's sliver-child geometry differs. A framework issue specific to corrections during thumb drag remains possible until sliver geometry is measured. |

## Smallest safe proposed implementation

First confirm the estimator hypothesis with temporary debug instrumentation in an approved implementation task: record the outer sliver's direct child indices, each materialized child's `RenderBox.size.height`, and `RenderSliverList.geometry.scrollExtent` on the marked drag; record daily/weekly events and cross-axis width at the same timestamps. If the estimate changes while actual measured child heights and data state remain stable, the root cause is confirmed.

The smallest production experiment should be limited to `lib/features/home/presentation/home_page.dart`: keep the same one controller, refresh indicator, content order, and single scroll surface, but replace the `ListView(children: ...)`/variable `SliverList` geometry with one box-backed scroll child (`SingleChildScrollView` whose child is the existing `Column`, or a `CustomScrollView` with a single `SliverToBoxAdapter` containing that column). A box-backed scroll child reports its full laid-out height instead of estimating a few unknown sibling heights. Do not put a scroll view inside another scroll view. Confirm with the same marked Chrome drag and add a regression test asserting `maxScrollExtent` stays stable during thumb traversal with static content.

If the project later needs lazy rendering for performance, use a properly flattened `CustomScrollView` with section-level slivers and measured/known extents rather than a few highly unequal `SliverList` children; that is a broader change and is not the first experiment.

### Behaviors the fix must preserve

- One vertical scrolling surface and existing `ScrollController` ownership/disposal.
- Pull-to-refresh and normal wheel/touchpad scrolling.
- Visible Material scrollbar and interactive thumb drag.
- Five-tab shell, return-from-feature refresh, local-midnight refresh, and owner/stale-result protections.
- Daily/weekly independent loading, errors, retry, and current summary semantics.
- Responsive narrow-width layout, accessibility, theme support, and no automatic scroll correction.
- Existing content, metrics, data access, and navigation behavior.

Potential regressions from a box-backed scroll child include building/measuring all Dashboard sections at once (currently `HomeDashboardContent` is already one eager `Column`, but top-level error/conditional children also become eager), changed accessibility/semantic child indexing, altered keep-alive behavior, and changed test finders/types. Verify long-page performance, pull-to-refresh, focus/semantics order, account switch, responsive layout, and viewport offset explicitly.

## Remaining uncertainty and next evidence

The current diagnostic logger records metrics, controller/position identity, daily/weekly state and lifecycle markers, but it does not record:

- outer `SliverList` first/last laid-out child indices;
- direct-child `RenderBox` heights;
- `SliverGeometry.scrollExtent` or average-estimator inputs;
- cross-axis viewport width/text scale;
- scroll `pixels` for every extent correction (it samples pixel movement).

The strongest next reproduction is an A/B test in the same Chrome viewport: unchanged FitTrack data with the existing `ListView(children:)`, then the same page content under a single box-backed scroll child, while collecting those layout measurements. Also retain the complete lifecycle event log through the F8/F9 interval. This would separate estimator refinement from a data/width-driven actual content-height change and tie the exact 4,118→6,310→3,017 sequence to a child transition.

## Files inspected and changes

Inspected source, tests, prior reports, and Flutter 3.47.6 framework code listed above. The supplied runtime values were treated as user-provided evidence; they were not independently captured by this audit.

Only `docs/reports/FITTRACK_DASHBOARD_SCROLLBAR_LAYOUT_CHURN_AUDIT.md` was created. No application source, tests, configuration, launcher, dependencies, migrations, or existing reports were modified. No tests, app launch, browser session, or backend operation was performed.
