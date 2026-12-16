# FitTrack Prompt 03/20 — Typography, Fonts & Iconography

**Date:** 2026-12-16  
**Status:** Implemented; local automated checks passed

## Summary

Audited Prompt 02's font and typography foundation, then extended it rather than adding duplicate fonts or icon dependencies. Plus Jakarta Sans and Inter remain the only bundled type families. Inter optical sizing is now applied, key changing metric labels and chart labels use centralized tabular Inter styles, and a Material icon size/color role helper is available to shared UI. Existing Material glyphs, navigation destinations, feature behavior, and page layouts remain in place.

## Initial audit findings

- `pubspec.yaml` already registered one local variable font asset for each selected family with exact matching family names: Plus Jakarta Sans and Inter. Both OFL 1.1 notices are stored beside their font binaries. No duplicate asset or dependency was added.
- All application `TextTheme` roles are defined in `AppTypography`. Headings/display use Plus Jakarta Sans; body/UI/labels use Inter. Used weights are within the font axes: Plus Jakarta Sans supports 200–800 and is used at 700 for display/headings; Inter supports 100–900 and is used at 400 for body, 600 for title/label, and 700 for metrics/emphasis. This project uses Flutter 3.47.6, where `FontWeight` drives the `wght` axis; no manual duplicate weight-axis setting is needed.
- The Inter file also contains the `opsz` axis (14–32), but the pre-task styles did not set it. Prompt 03 now applies an optical size matching each Inter text size, clamped to that axis range. Plus Jakarta Sans remains weight-variable without a separate optical-size axis.
- Feature widgets mostly inherit fonts from `TextTheme`; no feature-specific font-family overrides were found. Weight chart painters already received the themed label style. Nutrition and workout/progress chart painters constructed `TextStyle` values outside the widget theme without naming the app font, so their labels could vary by platform. Those labels now use centralized Inter chart styles.
- A source search found 388 `Icons.*` references under `lib/`, a centralized Material mapping for exercise-category names, and no icon package, custom icon font, or SVG collection. Material Icons cover existing navigation, action, status, and feature needs. No custom illustration gap or licensing need justified adding SVGs.

Official source references checked: [Flutter typography](https://docs.flutter.dev/ui/design/text/typography), [FontWeight variable-axis behavior](https://docs.flutter.dev/release/breaking-changes/font-weight-variation), [Flutter FontVariation](https://api.flutter.dev/flutter/painting/TextStyle/fontVariations.html), [Inter Google Fonts metadata](https://github.com/google/fonts/blob/main/ofl/inter/METADATA.pb), [Plus Jakarta Sans upstream information](https://github.com/google/fonts/blob/main/ofl/plusjakartasans/upstream_info.md), and the font licenses in the repository. Both families remain OFL licensed. No credentials, environment values, or backend configuration were inspected.

## Implemented refinements

### Typography and numeric styles

- Retained the existing type scale: display 48/40/32 px; headlines 28/24/22; titles 20/16/14; body 16/14/12; labels 14/12/11. The styles continue to inherit normally from Material widgets, keeping theme interpolation compatible.
- Explicitly map display/headline/large-title styles to Plus Jakarta Sans and body/UI/title-small/title-medium/label styles to Inter. Body text remains regular 400; title/label roles use 600; large headings and emphasized metrics use 700. No all-caps or uniformly bold rewrite was introduced.
- Inter text styles now set `FontVariation('opsz', ...)`; the value is bounded to Inter's 14–32 axis. `FontWeight` selects the supported `wght` instance. There is no Google Fonts package or runtime download.
- Central tabular-figure styles now serve existing numeric values in Home overview/weekly metric tiles, weekly Progress metrics, the main Progress metric grid, and the Nutrition macro summary. Existing font sizes and layout geometry are retained. Inter chart-label styles now serve the custom-painted Nutrition and workout/progress charts, which do not inherit a widget `TextTheme`.
- Missing glyphs continue to use Flutter's platform/browser fallback. No third-party fallback font was bundled. Fonts render offline from the local asset bundle; no all-device glyph/rendering claim is made.

### Iconography

- Retained the Material Icons family and all existing icon selections. No Phosphor/Lucide/Font Awesome dependency, custom icon font, or SVG was introduced.
- Added `AppIconSizes`: small 16, standard 20, navigation 24, feature 28, empty-state 40, and illustration 48 px. These are glyph sizes; `AppSizes.iconButton` and `AppSizes.minimumTapTarget` remain separately set to 48 px.
- Added `AppIconRole`, `AppIconStyle`, and `FitTrackIcon`. The role mapping uses central theme colors: brand/activity/workout blue, nutrition coral, Progress violet, and semantic success/warning/error/information colors; muted and disabled roles use their accessible surface/text roles. The roles are opt-in to avoid decorative rainbow coloring.
- Existing five-destination NavigationBar glyphs now explicitly use the 24 px navigation size while retaining their original outlined/filled pairs, labels, and selected-index behavior. The shared destination empty-state icon uses the same helper at its original 24 px and primary color. Tooltip/semantic labels on existing icon-only actions were retained.
- Theme tests check all role colors against the corresponding light/dark surfaces at the non-text icon contrast threshold, helper labels, navigation glyph sizing, and the existing 48 px interactive control target.

### Custom SVG decision

No SVG assets were added. Existing icons are standard functional Material glyphs, and source review found no specific brand illustration or empty-state art gap. Additional artwork would add assets/dependencies without solving a verified problem.

## Files inspected

- Prompt references: `docs/reports/FITTRACK_PROMPT_01_EXISTING_UI_INVENTORY_AND_REDESIGN_SPECIFICATION.md`, `docs/reports/FITTRACK_PROMPT_02_NEW_VISUAL_IDENTITY_AND_DESIGN_SYSTEM.md`, and `docs/design/FITTRACK_VISUAL_IDENTITY_AND_DESIGN_SYSTEM.md`.
- Font integration: `pubspec.yaml`, both `assets/fonts/*.ttf` files, and both `assets/fonts/*OFL.txt` notices.
- Theme and tokens: `lib/core/theme/app_typography.dart`, `app_theme.dart`, `app_colors.dart`, `app_semantic_colors.dart`, `app_surface_colors.dart`, `app_gradients.dart`, `lib/core/constants/app_spacing.dart`.
- Icons and shared styles: `lib/app/presentation/app_shell.dart`, `lib/features/workouts/presentation/exercise_category_icons.dart`, `lib/shared/widgets/section_header.dart`, `app_card.dart`, and `destination_empty_state.dart`.
- Feature typography/icons: Authentication, Home, Workouts, Nutrition, Progress, Profile, Settings, Cardio, Hydration, Steps, Weight, and progress-photo presentation sources; custom `TextPainter` usage in Nutrition, Progress, and Weight charts.
- Tests: `test/widget_test.dart`, existing Home, Nutrition, Progress, and Weight widget tests, plus existing auth and feature tests included in the full suite.

## Files changed

- `lib/core/theme/app_typography.dart`
- `lib/core/theme/app_iconography.dart` (new)
- `lib/app/presentation/app_shell.dart`
- `lib/shared/widgets/destination_empty_state.dart`
- `lib/features/home/presentation/home_dashboard_content.dart`
- `lib/features/home/presentation/home_dashboard_weekly_section.dart`
- `lib/features/progress/presentation/weekly_progress_section.dart`
- `lib/features/progress/presentation/progress_page.dart`
- `lib/features/nutrition/presentation/daily_nutrition_dashboard_page.dart`
- `lib/features/nutrition/presentation/nutrition_progress_section.dart`
- `test/widget_test.dart`
- `docs/design/FITTRACK_VISUAL_IDENTITY_AND_DESIGN_SYSTEM.md`
- `PROJECT_SPEC.md`
- `ARCHITECTURE.md`
- `IMPLEMENTATION_STATUS.md`
- `DEVELOPMENT_LOG.md`
- This report.

Font binaries, font license notices, `pubspec.yaml`, app theme selection, preferences, and `pubspec.lock` were not changed during this prompt. No Supabase configuration, migration, auth flow, data behavior, or feature repository was touched.

## Verification results

All Flutter/Dart commands below used `C:\flutter\bin` and the project workspace. They completed using the normal Windows user context because sandboxed SDK commands stall before output on this machine.

| Command | Result |
| --- | --- |
| `C:\flutter\bin\dart.bat format` on the 11 changed Dart files | Exit 0 — 11 files checked, 3 formatted on the initial pass; later test correction formatted with 0 changes. |
| `C:\flutter\bin\flutter.bat --suppress-analytics test --concurrency=1 test\widget_test.dart` | Exit 0 — **11 tests passed**, including bundled-font loading, family/weight/optical-size roles, metric figures, icon sizes/colors/semantics, 48 px targets, theme interpolation, navigation, and narrow/enlarged text. |
| Focused app-shell, Home, Progress, Nutrition, and Weight test command (six test files) | Exit 0 — **90 tests passed**. |
| `C:\flutter\bin\flutter.bat --suppress-analytics test --concurrency=1` | Exit 0 — **781 tests passed**, 0 failures. |
| `C:\flutter\bin\flutter.bat --suppress-analytics pub get --offline` | Exit 0 — dependencies resolved; no version or lockfile changes. |
| `C:\flutter\bin\flutter.bat --suppress-analytics analyze` | Exit 0 — no issues found. |
| `C:\flutter\bin\flutter.bat --suppress-analytics build web --debug` | Exit 0 — Web debug build succeeded. Flutter emitted existing Wasm dry-run warnings for `image-4.3.0` (`avoid_double_and_int_checks`); normal JavaScript Web compilation succeeded. |
| `C:\flutter\bin\dart.bat format --output=none --set-exit-if-changed` on all 11 changed Dart files | Final rerun started after documentation updates but produced no output for 90 seconds; process inspection was blocked by the environment (`Get-CimInstance` access denied). Interrupted with Ctrl+C; exit 1. Final formatting verification is therefore **unverified**. The earlier formatter run completed successfully and formatted 3 files; a later test-only formatting pass exited 0 with 0 changes. |
| `git diff --check` | Exit 0 — passed after the report and development-log correction. Git emitted only line-ending normalization warnings for modified working-tree files. |

The first focused attempt exposed two mistakes in the added assertions: Flutter renders one navigation icon per destination at a time (five current glyphs, not ten) and a test was reading the icon color during the light/dark animated theme transition. The assertions were corrected to reflect the rendered tree and settle the existing transition. No production behavior was changed for either test observation. The resulting focused and full suites passed.

## Visual verification and limitations

- Source and asset inspection was completed; tests loaded both bundled font assets, and the Web debug build compiled them with the application.
- No live Chrome session, screenshot review, or physical-device render was performed. A build/test does not prove final native/browser glyph appearance or fallback coverage for every language/platform.
- The final no-write formatting verification stalled; the completed earlier formatting passes and analyzer/test runs remain valid, but the final tree-wide formatting assertion is unverified.
- Contrast measurements are token-level assertions for meaningful icon roles, not a full visual audit of every existing screen.
- No Supabase connection, remote database/Storage operation, or account operation was performed.

## Scope confirmation and readiness

No page layout, feature behavior, calculation, repository, persistence, authentication, data schema, or navigation destination changed. Existing icon choices remain. The small metric typography updates preserve sizes/layouts and only standardize numerals; chart data and geometry remain unchanged.

**Readiness:** the typography and iconography foundation is implemented and locally verified. Prompt 04/20 can proceed as a separately scoped screen-design task. This report does not authorize starting it.
