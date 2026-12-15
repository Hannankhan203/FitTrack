# FitTrack Web Scrollbar Thumb — Root-Cause Audit

**Date:** 2026-12-15  
**Audit type:** Read-only source inspection. The reported thumb jump was not reproduced independently in this audit.

## Executive summary

FitTrack does not configure a browser-native scrollbar or an app-specific scrollbar widget for Home. On a Windows-target Flutter Web session, the `MaterialApp` default `MaterialScrollBehavior` automatically wraps vertical scrollables in Flutter's Material `Scrollbar`. The scrollbar is painted and gesture-handled by Flutter framework code. This is the active implementation expected in Chrome running on Windows, subject to confirming the runtime platform and visible widget in DevTools.

The framework's thumb drag path differs from wheel/touchpad scrolling. It transforms each global pointer position into the scrollbar render box's local coordinates, then maps that local thumb-track movement through the current `ScrollMetrics`, thumb extent, and track dimensions into `ScrollPosition` pixels. The painter also refreshes those metrics as scroll and layout notifications arrive. Flutter's implementation contains an explicit fallback for a drag target that points opposite the pointer direction after scroll metrics shrink. This is a **confirmed potential discontinuity path**, but this audit cannot establish that it is being entered during the reported jump.

The user reports that ordinary scrolling works, while thumb dragging jumps in either direction around mid-track, and that Dashboard layout stabilization did not resolve it. This behavior points toward the scrollbar drag/coordinate mapping path, but is not enough to distinguish a framework/browser coordinate issue from Dashboard-specific metrics or layout. No Chrome runtime trace or static-list comparison was provided. Do not attribute the cause to asynchronous Dashboard loading without evidence.

## SDK and application implementation

### Flutter version

The local SDK manifest [`C:\flutter\bin\cache\flutter.version.json`](C:/flutter/bin/cache/flutter.version.json#L1) reports Flutter **3.47.6**, stable, revision `5fc346839b5d0eef006ed8404392afb4dfae428d`, and Dart **3.13.5** (lines 2–13). This report traces the locally installed framework source, not a remote or later SDK revision.

### Active scrollbar selection

- [`lib/app/fit_track_app.dart`](../../lib/app/fit_track_app.dart#L175) creates `MaterialApp` with the light/dark themes and no `scrollBehavior` argument (lines 175–185).
- In Flutter 3.47.6, `MaterialApp`'s material builder installs `ScrollConfiguration(behavior: widget.scrollBehavior ?? const MaterialScrollBehavior())` ([`C:\flutter\packages\flutter\lib\src\material\app.dart:1161–1163`](C:/flutter/packages/flutter/lib/src/material/app.dart#L1161)).
- `MaterialScrollBehavior.getPlatform` reads `Theme.of(context).platform` (`app.dart:853–854`). For vertical scrollables it returns `Scrollbar(controller: details.controller, child: child)` on Windows, Linux, and macOS (`app.dart:857–874`).
- Flutter Web's [`_platform_web.dart:17–58`](C:/flutter/packages/flutter/lib/src/foundation/_platform_web.dart#L17) derives the target platform from the browser operating system; Windows maps to `TargetPlatform.windows` (lines 51–58). Thus a Windows Chrome browser selects Flutter's Material `Scrollbar` by default. The runtime target platform should still be checked in the affected session in case it is overridden.
- Home's [`ListView`](../../lib/features/home/presentation/home_page.dart#L485) uses the state-owned controller (declared at line 48). `AppShell` retains its pages in an `IndexedStack` ([`lib/app/presentation/app_shell.dart:84`](../../lib/app/presentation/app_shell.dart#L84)); ordinary dashboard updates do not intentionally replace the scrollable.
- A repository search found no app-level `scrollBehavior`, `ScrollbarTheme`, explicit `Scrollbar`, `ScrollConfiguration`, CSS transform, or app `Transform` affecting this Home scroll path. [`lib/core/theme/app_theme.dart:41–46`](../../lib/core/theme/app_theme.dart#L41) sets the Material 3 theme but no scrollbar theme. The scrollbar therefore uses Flutter's theme/framework defaults.

The Material widget [`Scrollbar`](C:/flutter/packages/flutter/lib/src/material/scrollbar.dart#L71) reads `ScrollbarTheme.of(context)` for style state (`scrollbar.dart:327–340`). That theme controls appearance, thickness, visibility, and related painter settings; no FitTrack override was found. The framework widget still owns the pointer gesture and mapping described below.

## Thumb geometry and drag calculation

Flutter source references below are from the installed 3.47.6 SDK.

1. **Geometry follows current metrics.** `ScrollbarPainter` computes the track extent from `viewportDimension` and padding/margins (`widgets/scrollbar.dart:408–428`). `_setThumbExtent` derives thumb size from visible content divided by total content, then applies minimum/overscroll bounds (`:430–467`). `_getScrollToTrack` maps `pixels` to a fraction of `maxScrollExtent - minScrollExtent` and then to movable track length (`:705–714`).
2. **Painter metrics update during scrolling and layout.** `ScrollbarPainter.update` replaces `_lastMetrics` whenever `extentBefore`, `extentInside`, `extentAfter`, or axis direction changes (`:523–539`). The scrollbar's `ScrollMetricsNotification` handler updates the painter (`:1913–1937`), and its scroll-notification handler also updates it on scroll updates/overscroll (`:1940–1974`). Thus the mapping is based on the latest delivered metrics, rather than a snapshot frozen at drag start.
3. **Drag start captures an origin.** `handleThumbPressStart` starts a `ScrollPosition.drag`, saves the initial local track coordinate, and saves `getThumbScrollOffset()` as the initial thumb offset (`:1727–1750`).
4. **Pointer coordinates are transformed.** `_handleThumbDragStart`, `_handleThumbDragUpdate`, and `_handleThumbDragEnd` call `_globalToScrollbar`; that method applies the scrollbar render box's `globalToLocal` transform to `globalPosition` (`:1981–2001`). This is the framework's local-coordinate conversion boundary. No FitTrack CSS transform around the app was found. Browser zoom/device-pixel conversion inside the Web engine and actual Chrome coordinate values were not independently measured.
5. **Pointer delta becomes scroll pixels.** `_getPrimaryDelta` computes pointer displacement from drag start and from the last drag update using the active axis (`:1638–1660`). It converts the start-relative track coordinate with `scrollbarPainter.getTrackToScroll`, which uses current painter metrics and current thumb/track geometry (`:1662–1667`).
6. **A metrics-shrink fallback exists.** If that mapped target conflicts with the current scroll direction, the framework treats this as a metrics-shrink case and maps only the last-update delta (`:1669–1675`). It then applies physics bounds and clamps the Windows/Linux/macOS target to the current extents (`:1676–1702`). That fallback can change the mapping rule for a drag update. Whether it causes FitTrack's observed jump is **unverified**; it requires a trace showing the branch condition and metrics at the time of the jump.
7. **Drag state retains a controller, not a frozen position reference.** `handleThumbPress` caches the effective controller at thumb press (`:1712–1720`); start/update code resolves `_cachedController!.position` (`:1737`, `:1762`). The controller is stable, but the position getter is consulted again during updates. If that controller were detached and reattached to a different `ScrollPosition` during the drag, subsequent updates could target the replacement. FitTrack's ordinary Dashboard result updates do not intentionally replace the list/controller, so this is a source-level possibility with no evidence that it occurs in the reported case.

## Why wheel/touchpad scrolling can work while thumb dragging fails

The input paths are different. The scrollbar thumb has a Flutter gesture recognizer and explicitly translates pointer coordinates through the scrollbar render box before converting track distance into content distance. Wheel/touchpad input instead follows scroll pointer-signal handling and changes the `ScrollPosition` through pointer-scroll deltas (see `widgets/scrollbar.dart:2153–2186`). Correct wheel behavior therefore does not validate the thumb's coordinate conversion, drag-origin bookkeeping, current thumb geometry, or the fallback branch.

Likewise, an unchanged `ScrollController.offset` during ordinary widget-test drags does not prove that pointer-to-scroll mapping remains continuous for a framework scrollbar drag.

## Findings ranked by confidence

| Confidence | Finding | Basis / limitation |
|---|---|---|
| **Confirmed** | Flutter Material `Scrollbar` is selected for a Windows-target vertical scrollable by the default `MaterialApp` behavior. | `fit_track_app.dart` leaves `scrollBehavior` unset; Flutter `MaterialApp` defaults to `MaterialScrollBehavior`; Web platform maps the browser OS to target platform. Verify the affected runtime platform in case it is overridden. |
| **Confirmed** | Thumb dragging uses global-to-scrollbar-local coordinate conversion and a metrics-based track-to-scroll mapping. | Flutter SDK `scrollbar.dart:1638–1702`, `1727–1797`, and `1981–2001`. |
| **Confirmed** | Scrollbar painter metrics and thumb geometry may update while a drag is active. | Painter consumes scroll and metrics notifications; drag state caches a controller, not an immutable metric snapshot. |
| **Confirmed** | Flutter has a branch that changes from start-relative to last-update-relative mapping when the calculated target conflicts with drag direction due to metric shrink. | `scrollbar.dart:1669–1675`. This is intended framework behavior; no evidence proves that it is reached in this reproduction. |
| **Probable** | A scrollbar-specific coordinate or mapping discontinuity is more likely than a generic inability to scroll. | User reports wheel/touchpad movement is normal and only thumb drags jump. The exact mechanism remains unknown. |
| **Possible, unverified** | Dashboard extent or viewport changes cause remapping during drag. | Prior audit found data-dependent Dashboard sections, but the user says layout stabilization did not fix the issue. No current drag trace correlates the jump to metric changes. Do not presume this is the cause. |
| **Possible, unverified** | Browser zoom, device-pixel ratio, a browser extension, or Web engine pointer conversion affects pointer coordinates. | Framework calls `globalToLocal`; browser/Web-engine coordinate input and device scale were not observed. No relevant app CSS transform was found. |
| **Possible, unverified** | Flutter 3.47.6 framework or Chrome-specific defect in thumb interaction. | The path is framework-owned, but the minimal static-list control has not been run, and no SDK issue or reproducible independent case was established. |

## Same scrollbar and ScrollPosition across the drag

At source level, the framework caches an effective `ScrollController` on thumb press and retains it in `_cachedController` for drag processing. It resolves `.position` from that controller on each update rather than storing one immutable position reference. FitTrack's `HomePage` keeps a state-owned `ScrollController`; its list remains in the same widget position during normal async result updates. The dashboard is placed inside the existing app shell's `IndexedStack`.

The scrollbar painter still receives updated metrics, and its internal thumb geometry is recomputed from those metrics. Therefore a stable `ScrollPosition` does not imply a stable pointer-to-pixel mapping. Source inspection cannot establish that runtime identities remain unchanged through the user's drag; the currently available Home diagnostics log controller/position identity and scroll metrics, but not the framework scrollbar state's identity or the local pointer coordinate. No diagnostic trace was supplied for this audit.

## Zoom, device scale, and CSS

No application-level `Transform`, CSS transform, custom scroll behavior, or custom scrollbar theme affecting Home was found in `lib/`, `web/`, or Android project sources. The framework converts global event coordinates with `RenderBox.globalToLocal`. Flutter Web's platform mapping distinguishes Windows Chrome from mobile browsers, but this audit did not inspect the web engine's browser event conversion implementation or read actual `devicePixelRatio`, CSS-pixel coordinates, browser zoom, or viewport scale from the affected run. These remain checks for runtime reproduction, not confirmed causes.

## Controlled comparison: static ListView vs Home

This comparison was **not run**. It can be performed without modifying FitTrack or keeping a second project:

1. Use the same installed Flutter 3.47.6 SDK, Chrome version, Windows session, browser zoom, display scaling, and fixed viewport for both runs. Confirm in Flutter DevTools that the target platform is Windows and inspect the widget tree for the framework `Scrollbar` around the vertical scrollable.
2. Run a disposable scratch Flutter Web app outside the FitTrack repository. Use `MaterialApp` with no `scrollBehavior` override, a `Scaffold`, and a single long static list, for example:

   ```dart
   MaterialApp(
     home: Scaffold(
       body: ListView.builder(
         primary: true,
         itemCount: 120,
         itemExtent: 56,
         itemBuilder: (_, index) => ListTile(title: Text('Row $index')),
       ),
     ),
   )
   ```

   Do not wrap it in an explicit `Scrollbar`; the control should exercise the same default Material behavior as FitTrack. Discard the scratch app after comparison.
3. Drag the visible thumb up and down repeatedly through the middle of the track. Also test wheel/touchpad movement. Keep browser zoom and viewport fixed; record whether the thumb itself jumps and whether the content offset jumps.
4. Run FitTrack at the same viewport/zoom and perform the same sequence. For FitTrack, enable its existing local debug scroll diagnostics with `.	ool\run_staging.ps1 -HomeScrollDiagnostics`; use Ctrl+Alt+Shift+F8 before a drag and Ctrl+Alt+Shift+F9 after releasing. The diagnostics correlate scroll extent, viewport and position identity with daily/weekly lifecycle events, but do not record pointer coordinates or identify the private `RawScrollbarState` instance.
5. Interpret: if the static list has the same jump, prioritize a Flutter Web/Chrome/SDK interaction defect; if only FitTrack jumps and metrics/position change at that time, investigate app layout/extent; if only FitTrack jumps while those metrics stay stable, compare its exact constraints/theme/runtime scrollbar tree and then instrument pointer-local coordinates before changing app code.

The scratch app should be temporary and disposable. No project was created in this audit.

## Recommended next implementation scope

First run the controlled static-list comparison and capture one FitTrack drag trace. Include Flutter/Chrome versions, `defaultTargetPlatform`, browser zoom, device-pixel ratio, viewport dimensions, controller/position IDs, and scroll metrics. To establish whether `_getPrimaryDelta` takes the metrics-shrink fallback, use a local debugger breakpoint at `scrollbar.dart:1669–1675` and inspect the two direction comparisons and the current metrics during the affected update; the current Home logger does not expose those private local variables. If the static control reproduces, create a minimal SDK-level reproduction and compare with a newer compatible Flutter patch only in a separate controlled investigation; do not change FitTrack's scrollbar configuration based on suspicion alone. If only Home reproduces, use the trace to decide between metric changes and coordinate/geometry differences. Do not implement a fix until this comparison identifies which branch applies.

## Files inspected and changes

Inspected:

- `lib/app/fit_track_app.dart`
- `lib/app/presentation/app_shell.dart`
- `lib/core/theme/app_theme.dart`
- `lib/features/home/presentation/home_page.dart`
- `lib/features/home/presentation/home_dashboard_content.dart`
- `lib/features/home/presentation/home_dashboard_weekly_section.dart`
- `lib/features/home/presentation/home_scroll_diagnostics.dart`
- `C:\flutter\bin\cache\flutter.version.json`
- `C:\flutter\packages\flutter\lib\src\material\app.dart`
- `C:\flutter\packages\flutter\lib\src\material\scrollbar.dart`
- `C:\flutter\packages\flutter\lib\src\widgets\scrollbar.dart`
- `C:\flutter\packages\flutter\lib\src\widgets\scroll_configuration.dart`
- `C:\flutter\packages\flutter\lib\src\foundation\_platform_web.dart`
- Flutter SDK scrollbar examples under `C:\flutter\examples\api\`.

Only this report was created for the audit. No application code, configuration, tests, existing reports, or other working-tree files were modified. No Chrome runtime session, pointer instrumentation, static-list control, tests, or builds were run.

## Conclusion

The issue is more consistent with the Flutter scrollbar's pointer-to-scroll mapping than with general scrolling because wheel/touchpad scrolling is reportedly normal. The exact cause remains unverified. Next step: compare a static default-Material `ListView` with FitTrack in the same Chrome session and capture the available metrics before deciding on an implementation change.
