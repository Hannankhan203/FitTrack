# FitTrack Prompt 07 Correction — FeatureSurface Test Failures

**Date:** 2026-12-16  
**Status:** Test setup corrected; requested Flutter verification remains blocked.

## Root cause

`lib/shared/widgets/feature_surface.dart` line 28 evaluates:

```dart
theme.extension<AppSurfaceColors>()!
```

`AppSurfaceColors` is the app's base/raised/interactive surface token extension, defined in `lib/core/theme/app_surface_colors.dart`. `AppTheme._buildTheme` in `lib/core/theme/app_theme.dart` registers the matching light or dark `AppSurfaceColors` instance in `ThemeData.extensions` (the same list also registers `AppSemanticColors`). `FitTrackApp` creates `MaterialApp` with `AppTheme.light`, `AppTheme.dark`, and the user's theme mode. Therefore the required extension exists in the production application.

Several Home widget-test harnesses used `MaterialApp` without `theme` or `darkTheme`, so Flutter supplied its framework default theme with no FitTrack `AppSurfaceColors` extension. A Home daily summary then rendered the newly introduced `FeatureSurface` and hit the null assertion. The same issue was possible in the loading presentation's `FeatureSurface`. One Home weight test explicitly supplied `ThemeData.dark(useMaterial3: true)`, which also lacked the FitTrack extension. The reported date refresh, account-name refresh and stale-account tests were separate surfaces of this shared test-harness mismatch, not business-logic regressions.

### Production impact

The confirmed failure is confined to test harnesses that omit the app theme. The actual `FitTrackApp` supplies the required extension in both supported themes. No production fallback was added: a `FeatureSurface` under an arbitrary non-FitTrack theme is outside its documented theme contract, and silently substituting a color would bypass the centralized design system. App startup/theme configuration was inspected and remains unchanged.

## Files inspected

- `lib/shared/widgets/feature_surface.dart`
- `lib/core/theme/app_theme.dart` (the repository's actual theme implementation; no `lib/app/theme/app_theme.dart` exists)
- `lib/core/theme/app_surface_colors.dart`
- `lib/app/fit_track_app.dart`
- `lib/features/home/presentation/home_dashboard_content.dart`
- `lib/features/home/presentation/home_page.dart`
- `test/features/home/home_dashboard_content_test.dart`
- `test/features/home/home_weight_dashboard_test.dart`
- `test/shared/widgets/shared_components_test.dart`

## Fix and changed files

- `test/features/home/home_dashboard_content_test.dart`: supplied the production light/dark themes to Home page harnesses that previously used Flutter defaults; retained existing assertions. Added a regression that renders Home under `AppTheme.light` and `AppTheme.dark`, asserts `AppSurfaceColors` is registered, finds the daily overview and checks `tester.takeException()` is null. The narrow 200% text greeting/date test also resizes through tablet and desktop dimensions.
- `test/features/home/home_weight_dashboard_test.dart`: used FitTrack themes for Home page tests, including replacing its standalone `ThemeData.dark` with `AppTheme.dark` while retaining the dark-theme scenario.
- `docs/reports/FITTRACK_PROMPT_07_HOME_DASHBOARD_STRUCTURE_AND_HEADER.md`: appended the cause and corrective verification status.
- `DEVELOPMENT_LOG.md`: added a dated correction entry.
- This standalone correction report.

No production source, Home calculations, repositories, loading, refresh, account-switch protection, date behavior, navigation, dependencies, backend, or database files were changed.

## Verification results

Commands and actual outcomes:

1. Focused Home dashboard file:
   - `C:\flutter\bin\cache\dart-sdk\bin\dart.exe --disable-dart-dev C:\flutter\bin\cache\flutter_tools.snapshot --suppress-analytics test --concurrency=1 test/features/home/home_dashboard_content_test.dart`
   - **Exit 1 before tests started:** Flutter could not open `C:\flutter\bin\cache\lockfile` (access denied).

2. All Home feature tests:
   - `C:\flutter\bin\cache\dart-sdk\bin\dart.exe --disable-dart-dev C:\flutter\bin\cache\flutter_tools.snapshot --suppress-analytics test --concurrency=1 test/features/home`
   - **Exit 1 before tests started:** same SDK cache lockfile access error.

3. Flutter analyzer:
   - `C:\flutter\bin\cache\dart-sdk\bin\dart.exe --disable-dart-dev C:\flutter\bin\cache\flutter_tools.snapshot --suppress-analytics analyze`
   - **Exit 1:** same SDK cache lockfile access error; analyzer did not run.

4. Dart formatting of the modified Dart files:
   - `C:\flutter\bin\cache\dart-sdk\bin\dart.exe format test/features/home/home_dashboard_content_test.dart test/features/home/home_weight_dashboard_test.dart`
   - First run reported **2 files (1 changed)** and exited **1** because Dart could not update `C:\Users\abdul\AppData\Roaming\.dart-tool\dart-flutter-telemetry-session.json` (Access denied). The formatter applied the formatting change.
   - `C:\flutter\bin\cache\dart-sdk\bin\dart.exe format --output=none --set-exit-if-changed test/features/home/home_dashboard_content_test.dart test/features/home/home_weight_dashboard_test.dart`
   - Formatter reported **2 files (0 changed)**, then exited **1** on the same telemetry access error. Thus zero formatting changes were detected, but the command did not exit successfully.

5. Full Flutter suite:
   - `C:\flutter\bin\cache\dart-sdk\bin\dart.exe --disable-dart-dev C:\flutter\bin\cache\flutter_tools.snapshot --suppress-analytics test --concurrency=1`
   - **Exit 1 before tests started:** same SDK cache lockfile access error.

The initial `flutter.bat` focused Home attempt also remained silent for about 40 seconds and was interrupted after polling; subsequent direct snapshot invocations returned the explicit lockfile error above. No tests ran, so results and counts remain unverified.

6. `git diff --check`
   - **Exit 0**; Git reports only its standard Windows LF-to-CRLF working-copy notices, with no whitespace errors.

No test count or passing Flutter analysis is claimed. The introduced theme regression test and affected suites remain unexecuted until Flutter SDK cache access is available.

## Remaining blockers and review status

The cause and correction are established, and test harnesses now match production theme setup. The shared component and application theme behavior are unchanged. **Prompt 07 is not fully verified for review** until the focused Home file, all Home tests, analyzer and full suite run successfully in an authorized local Windows context with SDK cache access and telemetry access, or the commands complete under a supported local setup. Prompt 08 remains unstarted.
