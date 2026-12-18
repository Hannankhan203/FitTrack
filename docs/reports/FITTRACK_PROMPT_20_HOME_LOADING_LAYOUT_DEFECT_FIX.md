# FitTrack Prompt 20 — Home Loading Layout Defect Fix

**Date:** 2026-12-18
**Status:** Implemented locally; post-fix Chrome verification outstanding.

## Finding and root cause

Authenticated Chrome QA observed a loading-frame assertion at approximately 360 CSS px: `BoxConstraints has a negative minimum width (w=-4.0, h=96.0)`, attributed to `_LoadingBlock` in `home_dashboard_content.dart`.

`HomeDashboardLoadingContent` uses `LayoutBuilder` to choose columns and computes each tile width as `(maxWidth - fixedSpacing) / columns`. The Home content is placed in a padded `SingleChildScrollView`, then an inner `FeatureSurface` adds its own padding before the overview `LayoutBuilder`. If the available inner width is transiently zero or smaller than the 8 px gutter, the subtraction yields a negative value. Specifically, a zero constraint with two columns yields `-8 / 2 = -4`, which is passed as `SizedBox.width`. The tile-construction line reported the exception; the unguarded width arithmetic caused it.

## Correction

Clamped the width remaining after gutter subtraction to a minimum of zero before dividing for the loading overview tiles, quick-action placeholders, and activity placeholders. This prevents invalid negative constraints while retaining the existing loading hierarchy, selected breakpoints, card styling, and loaded dashboard behavior. A stable key on the overview placeholder `Wrap` allows the regression test to measure its children directly.

## Regression coverage

Added one controlled loading-state widget test using the existing Home fixtures and pending repository futures. It pumps Home at 320, 360, 375, and 430 logical pixels, then checks:

- The asynchronous loading state and overview placeholder group are present at each width.
- Four placeholder boxes remain visible, have positive widths, and retain the intended 96 px height.
- No Flutter layout exception is reported at any tested width.
- Completing the pending results transitions to the existing loaded Daily overview without an exception.

The existing Home suite also covers populated content, refresh, scroll retention, responsive layouts, and the loaded dashboard. No loaded-state or scroll-controller logic was changed. The Home scrollbar-thumb issue remains unresolved and outside this correction.

## Files inspected

- `lib/features/home/presentation/home_dashboard_content.dart`
- `lib/features/home/presentation/home_page.dart`
- `lib/shared/widgets/feature_surface.dart`
- `lib/shared/widgets/app_card.dart`
- `lib/core/constants/app_spacing.dart`
- `lib/app/presentation/app_shell.dart`
- `test/features/home/home_dashboard_content_test.dart`
- Existing Home test fixtures, including `_GatedSteps`
- `docs/reports/FITTRACK_PROMPT_20_FINAL_APPLICATION_WIDE_QA.md`

## Files changed

- `lib/features/home/presentation/home_dashboard_content.dart` — added a non-negative width guard to responsive loading-placeholder arithmetic and a test-facing key.
- `test/features/home/home_dashboard_content_test.dart` — added the four-width controlled loading regression test.
- `DEVELOPMENT_LOG.md` — added a dated correction summary.
- `docs/reports/FITTRACK_PROMPT_20_FINAL_APPLICATION_WIDE_QA.md` — recorded the correction and its evidence without removing historical QA findings.
- `docs/reports/FITTRACK_PROMPT_20_HOME_LOADING_LAYOUT_DEFECT_FIX.md` — this standalone report.

## Verification

| Check | Command | Outcome |
|---|---|---|
| Focused regression test | `C:\flutter\bin\flutter.bat --suppress-analytics test --concurrency=1 test/features/home/home_dashboard_content_test.dart --plain-name "Home loading placeholders stay valid at narrow viewport widths"` | **Passed — 1 test.** Exit code 0. Flutter SDK cache access required command approval; no remote services were accessed. |
| Home feature suite | `C:\flutter\bin\flutter.bat --suppress-analytics test --concurrency=1 test/features/home` | **Passed — 59 tests.** Exit code 0. |
| Analyzer | `C:\flutter\bin\flutter.bat --suppress-analytics analyze` | **Passed — no issues found.** Initial analyzer: 51.5 seconds; post-fix final analyzer: 6.4 seconds. |
| Formatter | `$env:DART_SUPPRESS_ANALYTICS = 'true'; & 'C:\flutter\bin\cache\dart-sdk\bin\dart.exe' format --output=none --set-exit-if-changed 'lib/features/home/presentation/home_dashboard_content.dart' 'test/features/home/home_dashboard_content_test.dart'; exit $LASTEXITCODE` | Output: `Formatted 2 files (0 changed)`. **Exit 1**, `FileSystemException` setting modification time for `C:\Users\abdul\AppData\Roaming\.dart-tool\dart-flutter-telemetry-session.json`. Process-scoped suppression did not prevent this access. No external telemetry file or permission was changed. |
| Diff whitespace | `git diff --check` | **Passed — exit code 0.** Git printed LF-to-CRLF working-copy normalization warnings for existing files. |
| Full Flutter suite | `C:\flutter\bin\flutter.bat --suppress-analytics test --concurrency=1` | **Passed — 842 passed, 0 failed, 0 skipped; 5 minutes 53 seconds** on the current working tree. |
| Web debug build | `C:\flutter\bin\flutter.bat --suppress-analytics build web --debug` | **Passed — 112.4 seconds.** Existing `image 4.3.0` Wasm dry-run lint warnings. |
| Web release build | `C:\flutter\bin\flutter.bat --suppress-analytics build web --release` | **Passed — 104.8 seconds.** Existing Wasm warnings and a Cupertino icon-font discovery warning; build completed successfully. |
| Chrome recheck | Existing FitTrack Chrome window inspected through CUA | **Blocked.** Window was minimized and browser-tab access was unavailable in this chat. No new session was opened; post-fix Chrome behavior is not verified. |

The first command `C:\flutter\bin\dart.bat format 'lib/features/home/presentation/home_dashboard_content.dart' 'test/features/home/home_dashboard_content_test.dart'` produced no output for about one minute and was interrupted (exit 1) after process inspection found no running Dart/Flutter child process while `.dart_tool/package_config.json` was readable. Direct SDK invocation formatted and verified the files but telemetry cleanup remained blocked outside the workspace. The direct Flutter-tools snapshot invocation first failed to access the Flutter SDK cache lockfile; with command approval for SDK cache access, tests, analyzer, and Web builds completed. No permissions or telemetry files were changed.

## Final Git status and scope

This correction changed only the Home loading presentation, its existing Home widget test, and the required documentation. Pre-existing Profile/Progress changes were preserved. No Supabase, backend, application data, scrollbar, scroll-controller, loaded dashboard, authentication, navigation, or other feature changes were made. No commit or push was made.

Final `git status --short`:

```text
 M DEVELOPMENT_LOG.md
 M lib/features/home/presentation/home_dashboard_content.dart
 M lib/features/profile/presentation/profile_page.dart
 M lib/features/progress/presentation/progress_page.dart
 M test/features/auth/presentation/password_and_account_test.dart
 M test/features/home/home_dashboard_content_test.dart
 M test/features/profile/presentation/profile_page_test.dart
 M test/features/progress/presentation/progress_page_test.dart
 M test/features/progress/presentation/steps_progress_test.dart
?? docs/reports/FITTRACK_PROMPT_20_FINAL_APPLICATION_WIDE_QA.md
?? docs/reports/FITTRACK_PROMPT_20_HOME_LOADING_LAYOUT_DEFECT_FIX.md
```

The Profile/Progress source and test changes and the pre-existing QA report were already present before this correction; the Home source/test changes, development-log entry, and standalone correction report were added for this task.

**Remaining limitation:** Run a fresh authenticated Chrome check at 320–430 CSS px to confirm the loading assertion no longer appears; the existing app window was minimized and browser-tab access unavailable during this task. Continue to treat Home scrollbar-thumb jumping as unresolved. Prompt 20 is not declared complete.
