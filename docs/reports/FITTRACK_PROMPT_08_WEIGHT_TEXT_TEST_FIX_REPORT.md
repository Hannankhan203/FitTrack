# FitTrack Prompt 08 — Duplicate Weight Text Test Correction

**Date:** 2026-12-16  
**Status:** Test assertions corrected; Flutter test execution remains unverified in this environment.

## Root cause

The Home screen intentionally presents the latest saved weight in two places:

1. The Daily overview shows a compact at-a-glance snapshot.
2. The Weight Management activity card shows the same measurement as its prominent detail value, with the measurement date, goal and difference nearby.

Both presentations existed in Prompt 07. Before Prompt 08, the detail row included its date in the same text string, so exact `find.text('81.00 kg')` matched only the overview. Prompt 08 upgraded the detailed row to a `MetricTile` and moved the date to supporting text. The exact weight text consequently became visible in both places. The refresh, tab-activation and logging tests retained an unscoped exact-text finder and failed because it now matched both valid presentations.

This is an ambiguous test finder, not a duplicate-data or production presentation defect. The duplicate is appropriate: one instance is a concise dashboard snapshot and the other is the detailed weight section.

## Correction

In `test/features/home/home_weight_dashboard_test.dart`, the refresh-after-return, refresh-version/tab-activation, and log-shortcut tests now locate the overview through its existing accessible label, for example `Latest weight: 81.00 kg`. The post-return `79.50 kg` assertion in the first test was scoped the same way because it would otherwise encounter the same ambiguity after the initial assertion was corrected.

These assertions continue to verify that the overview updates to the expected value after each event. No production UI, calculations, repositories, persistence, navigation, or other behavior changed. No test was removed or weakened.

## Files inspected

- `test/features/home/home_weight_dashboard_test.dart`
- `lib/features/home/presentation/home_dashboard_content.dart`
- `docs/reports/FITTRACK_PROMPT_07_HOME_DASHBOARD_STRUCTURE_AND_HEADER.md`
- `docs/reports/FITTRACK_PROMPT_08_HOME_METRICS_AND_ACTIVITY_COMPONENTS.md`
- `docs/reports/FITTRACK_PROMPT_08_STEP_PROGRESS_TEST_FIX_REPORT.md`

## Files changed

- `test/features/home/home_weight_dashboard_test.dart` — scoped affected value assertions to the overview semantic component.
- `DEVELOPMENT_LOG.md` — recorded this Prompt 08 test correction.
- This report.

## Verification

1. Requested weight test command:

   `C:\flutter\bin\flutter.bat --suppress-analytics test --concurrency=1 test\features\home\home_weight_dashboard_test.dart`

   Produced no output for 110 seconds, then was interrupted to avoid an indefinite/competing Flutter run. Exit code: **1**. No test result or count was produced.

2. Requested full Home feature command:

   `C:\flutter\bin\flutter.bat --suppress-analytics test --concurrency=1 test\features\home`

   Produced no output for 90 seconds, then was interrupted. Exit code: **1**. No test result or count was produced.

3. Formatting write:

   `C:\flutter\bin\cache\dart-sdk\bin\dart.exe format test\features\home\home_weight_dashboard_test.dart`

   Formatted 1 file (1 changed), then exited **1** because Dart could not update `C:\Users\abdul\AppData\Roaming\.dart-tool\dart-flutter-telemetry-session.json` (`Access is denied`).

4. Formatting verification:

   `C:\flutter\bin\cache\dart-sdk\bin\dart.exe format --output=none --set-exit-if-changed test\features\home\home_weight_dashboard_test.dart`

   Formatter reported **1 file (0 changed)**, then exited **1** on the same telemetry access error.

5. `git diff --check` — **exit 0**, no whitespace errors; Git emitted line-ending normalization warnings only.

The user-supplied reproduction reported 49 passed and 3 failed before this correction. That is historical supplied evidence and is not claimed as a post-fix result. The post-fix focused and full Home results remain unverified and should be rerun locally.

## Remaining blockers

No completed post-fix Flutter test result is available because the CLI remained silent in this execution environment. The test changes are formatted (formatter reported 0 changes on verification), but formatter process exit is nonzero due telemetry access. No Prompt 09 work, backend operation, or commit was performed.
