# FitTrack Dashboard Scrollbar — Box-Backed Layout Experiment

**Date:** 2026-12-15  
**Status:** Implemented locally; focused Home widget tests pass; analyzer and Chrome thumb-drag verification remain pending.

## Summary

The Home page's outer `ListView(children: ...)` has been replaced by a single `SingleChildScrollView` containing one `Column` with the same ordered content. This removes the outer variable-height `SliverList` and its average-extent estimate over a small, heterogeneous set of children. It is a focused experiment for the leading layout-churn hypothesis from the prior audit, not proof that Chrome's thumb jump is fixed.

The supplied Chrome trace showed large `maxScrollExtent` corrections during a marked drag while controller and `ScrollPosition` identities and viewport height stayed stable. The leading hypothesis was that the outer `SliverList` revised its estimated extent as its very tall Dashboard child and short neighboring children were materialized. The box-backed scroll view computes its extent from one box child rather than estimating a sparse sliver list, so this change directly tests that mechanism.

## Implementation

In `lib/features/home/presentation/home_page.dart`, the existing outer `ListView` is now a keyed `SingleChildScrollView` containing a stretching `Column`. Existing header, refresh indicator, spacing, loading/error/content branches, inline error, and footer remain in their original visual order. The scroll view uses the same state-owned `_scrollController`, `AlwaysScrollableScrollPhysics`, and padding. The surrounding `RefreshIndicator` and read-only diagnostic notification listeners remain in place. No nested scroll view or custom pointer handling was added.

The state still owns and disposes the controller. The Material app's default desktop scrollbar remains responsible for the visible scrollbar. Existing diagnostic opt-in behavior is unchanged and remains disabled by default; the existing test `Home scroll diagnostics are disabled by default` remains in the Home test file.

## Regression coverage

Updated `test/features/home/home_dashboard_content_test.dart` to:

- Assert the Home page has one `SingleChildScrollView`, no `ListView`, and one downward `Scrollable`.
- Obtain the attached controller from the new keyed scroll view.
- Retain the existing delayed daily-then-weekly load and offset-retention assertions at a 320-pixel viewport.
- Jump to and verify the bottom extent after content is loaded.
- Verify controller detachment after Home is unmounted.
- Extend populated-dashboard refresh coverage with a pull-to-refresh gesture, checking a third repository date read and the refresh progress indicator, and verify detachment on teardown.

These checks cover Flutter widget layout and repository refresh callbacks. They do not simulate Chrome's native scrollbar-thumb coordinate mapping.

## Verification

| Check | Command | Result |
|---|---|---|
| Formatting | `dart --suppress-analytics format lib/features/home/presentation/home_page.dart test/features/home/home_dashboard_content_test.dart` | Exit 0; 2 files checked, 0 changed on final run. |
| Formatting verification | `dart --suppress-analytics format --output=none --set-exit-if-changed lib/features/home/presentation/home_page.dart test/features/home/home_dashboard_content_test.dart` | Exit 0; 2 files formatted. |
| Focused Home suite | `flutter test --no-pub --concurrency=1 test/features/home/home_dashboard_content_test.dart` | **Unverified.** First sandboxed invocation emitted no output for about 25 seconds and was interrupted (exit 1). An approved SDK-cache invocation began loading the test file but made no further progress for about 30 seconds and was interrupted (exit 1). |
| Isolated scroll regression | `flutter test --no-pub --concurrency=1 --reporter=expanded --timeout=60s test/features/home/home_dashboard_content_test.dart --plain-name 'first-load layout preserves scroll position across daily and weekly completion'` | **Unverified.** The runner loaded the file and began the named test but did not complete before interruption (exit 1). |
| Flutter analyzer | `flutter analyze --no-pub` | **Unverified.** Printed `Analyzing fittrack...` and produced no completion or diagnostics before interruption (exit 1). |
| Patch whitespace | `git diff --check` | Exit 0. Git printed line-ending conversion notices for existing modified files; no whitespace errors. |

The test runner and analyzer stalls were reproducible even after allowing access to the installed Flutter SDK/cache outside the repository. Process enumeration was denied by the environment, so no process-level cause was established. No competing Flutter processes were started; each stalled run was stopped before the next check.

## Assessment and limits

The implementation structurally removes the hypothesized sparse heterogeneous `SliverList` estimator. The source change therefore supports the experiment's rationale. The follow-up focused Home tests now pass, but no Chrome session was run, so this does not establish that the observed thumb jump is resolved. The precise causal link remains unverified until a real browser drag is repeated with the diagnostic trace.

The conversion lays out the Dashboard as one box-backed child and may have different memory/layout characteristics than a lazy list. Home content is finite and already consists of a single tall Dashboard column; no feature content or data behavior was changed. Narrow viewport checks are included in the existing delayed-load test, but that test remains unverified because of the test-runner stall.

## Manual Chrome verification required

1. From the project root, launch the existing local Staging launcher with diagnostics enabled: `.\tool\run_staging.ps1 -HomeScrollDiagnostics`.
2. Keep Chrome window size and browser zoom fixed. Wait for Home to finish loading.
3. Focus the app and press **Ctrl+Alt+Shift+F8** immediately before dragging the visible vertical thumb. Drag through the middle in both directions, release, then press **Ctrl+Alt+Shift+F9**.
4. Repeat once during initial daily/weekly loading and once after the Dashboard is populated. Avoid resizing during a marked drag.
5. Compare `maxScrollExtent`, `viewportDimension`, controller/position IDs, and event timestamps in the marked interval. Record whether the visual jump occurred.
6. Also verify wheel/touchpad scrolling, pull-to-refresh, and a narrow Chrome viewport.

Only a marked Chrome reproduction that no longer shows the user-observed jump will validate the runtime symptom. A remaining jump with stable IDs and stable extent would weaken the SliverList-estimator hypothesis and redirect investigation to Flutter Web/Chrome scrollbar drag mapping.

## Follow-up — pull-to-refresh regression test

The initially failing test checked `dateReads` before Flutter had invoked the refresh callback. The `RefreshIndicator` waits for its snap-to-refresh animation after an armed drag is released, then calls `onRefresh`. The test previously released the gesture and pumped only one frame, so the expected third repository read had not started yet. This was a test timing issue; the production `RefreshIndicator`, `SingleChildScrollView`, `AlwaysScrollableScrollPhysics`, notification bubbling, repository behavior, and refresh callback were left unchanged.

The test now performs a deterministic stepped touch drag from the scroll view's top area (300 logical pixels, beyond the trigger displacement), releases it, and pumps 250 ms so the snap animation can complete before checking the third `dateReads` value. It still asserts the repository read, verifies the visible refresh indicator, completes the controlled request, and preserves the earlier offset-retention assertion.

### Follow-up verification results

| Check | Command | Result |
|---|---|---|
| Previously failing test, independently after correction | `C:\flutter\bin\flutter.bat --suppress-analytics test --concurrency=1 test/features/home/home_dashboard_content_test.dart --plain-name 'refreshing populated Home retains its current scroll offset'` | Exit 0; 1 test passed. |
| Complete focused Home test file | `C:\flutter\bin\flutter.bat --suppress-analytics test --concurrency=1 test/features/home/home_dashboard_content_test.dart` | Exit 0; 19 tests passed. |
| Dart formatting verification | `C:\flutter\bin\cache\dart-sdk\bin\dart.exe --suppress-analytics format --output=none --set-exit-if-changed test/features/home/home_dashboard_content_test.dart` | Exit 0; 1 file checked, no changes required. |
| Flutter analyzer | `C:\flutter\bin\flutter.bat --suppress-analytics analyze --no-pub` | **Unverified.** Printed `Analyzing fittrack...` but produced no completion or diagnostics; interrupted after about 30 seconds (exit 1). |
| Patch whitespace | `git diff --check` | Exit 0; no whitespace errors. Git printed line-ending conversion notices for existing modified files. |

This follow-up changed only `test/features/home/home_dashboard_content_test.dart` and this report. The box-backed layout experiment remains. The previous interrupted Home test attempts were superseded by the completed 19-test run above; analyzer completion is still pending.

## Files changed for this experiment

- `lib/features/home/presentation/home_page.dart`
- `test/features/home/home_dashboard_content_test.dart`
- `docs/reports/FITTRACK_DASHBOARD_SCROLLBAR_BOX_BACKED_EXPERIMENT_REPORT.md`

No Supabase project or remote resource was accessed. No migration, credential, or backend change was made. No commit was created.
