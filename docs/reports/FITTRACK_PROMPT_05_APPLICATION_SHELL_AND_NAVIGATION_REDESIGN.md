# FitTrack Prompt 05/20 — Application Shell & Navigation Redesign

**Date:** 2026-12-16  
**Status:** Implemented and locally verified

## Executive summary

The shell now uses a labeled mobile bottom bar below 840 logical pixels and a compact, labeled desktop navigation rail at/above that breakpoint. Both expose the same five destinations and selected state. Existing page widgets remain mounted in their original `IndexedStack`, refresh-on-selection behavior and root Navigator routes are preserved. The global app bar now has a small theme-colored FitTrack brand mark. Shared section headers can accept leading content and arrange trailing actions beneath titles on narrow layouts; generic `DestinationPage` uses a 720 px reading width. Feature content was not redesigned.

## Initial shell/navigation audit

- `AppShell` is in `lib/app/presentation/app_shell.dart`. It owned a root `Scaffold`, a brand-only app bar, one Material `NavigationBar`, five explicit destinations, and an `IndexedStack` selected by state.
- The destination identities and order were Home, Workouts, Nutrition, Progress, Profile. Selection invokes `_selectDestination`, which updates `_selectedIndex` and increments the selected page's refresh version. Reselecting the current item is a no-op.
- `IndexedStack` keeps all five page subtrees mounted; it is the state-retention mechanism. Existing Home scroll tests already exercise retained scroll offset through tab changes. The shell observes app lifecycle and refreshes the active destination once after resume.
- Exercise details and other secondary routes use the root `Navigator`; the shell does not replace the navigator or deep-link integration.
- Home, Workouts, Nutrition, Progress, and Profile have feature-owned title/content composition and scrollables. The shell app bar is shared brand chrome, not a replacement page-title row. Home uses a max-width constraint; Workouts and other data-heavy screens have their own responsive and chart/content constraints. The generic `DestinationPage` previously used a 560 px centered placeholder width.
- Each destination owns its primary scroll surface. The shell places the `IndexedStack` in the Scaffold body and navigation outside it. No shell-level nested scrollable or fixed-height content viewport existed.
- Body SafeArea behavior and feature-level keyboard/scroller behavior were retained. Mobile `NavigationBar` supplies its own bottom inset handling.

## Navigation implementation

### Mobile

Below 840 logical px the shell displays a bottom `NavigationBar` with all five labels always shown. A one-pixel outline divider separates the bar surface from page content. The selected destination uses its original filled glyph, primary color, a moderate rounded indicator, and a stronger label weight. Unselected destinations retain their outlined glyphs and muted color. The bar remains theme-driven in light and dark appearances.

### Desktop and resize

At 840 logical px or wider, a compact 80 px minimum-width `NavigationRail` replaces the bottom bar. It keeps all five labels visible, uses the same outlined/filled glyph identities, and uses the same selected primary-container treatment. A vertical theme-outline divider gives the content area a clear boundary without an expanded sidebar. The responsive layout is selected by available shell width and can switch in either direction during resize.

The app shell routes both controls through the unchanged destination callback. Tests verify that the selected destination survives switching between bottom bar and rail. The underlying `IndexedStack` remains unchanged, so selection does not reset the other destination states or their scroll offsets.

## Page header and responsive content

`SectionHeader` remains the common editorial heading pattern and preserves its existing title/subtitle/prominent API. It now accepts optional leading content alongside title, optional subtitle, metadata, and action. With an action and width below 480 logical px, the title/leading content occupies its own row and the action moves beneath it, aligned to the end. At wider widths the action remains beside the title. No feature-owned page header or internal section was rewritten.

`DestinationPage` keeps its mobile gutters and centered composition and now uses the existing `AppSizes.pageContentReading` (720 px) token instead of the compact 560 px token. Major feature pages retain their established content constraints; shell changes do not force wide charts into a single reading column.

## Theme, accessibility, and composition

- `AppTheme` now styles both navigation surfaces from existing base/outline/selected/primary tokens. `NavigationBar` and `NavigationRail` retain Flutter's semantic navigation, selected state, keyboard focus, and default interaction handling.
- Five destination labels remain visible in both layouts. Existing FitTrack icon size roles are used; the 80 px rail and 48 px target conventions remain compatible.
- The brand app-bar glyph is decorative to the adjacent visible FitTrack text; destination labels remain the accessible names.
- The same `IndexedStack` and shell body remain the scroll composition boundary. No nested scroll view was added, page transitions were not customized, and secondary navigation/system back behavior remains framework-managed.
- Widget checks cover mobile and wide rendering, dark rail theme, resizing, five labels, selection, and scroll retention. No full accessibility compliance claim is made.

## Files inspected

- Required documentation: Prompt 01 existing UI inventory, Prompt 02 identity report, Prompt 03 typography/iconography report, Prompt 04 shared components report, and `docs/design/FITTRACK_VISUAL_IDENTITY_AND_DESIGN_SYSTEM.md`.
- Shell/navigation: `lib/app/presentation/app_shell.dart`, `lib/app/fit_track_app.dart`, `lib/core/theme/app_theme.dart`, `lib/core/theme/app_iconography.dart`, and `lib/core/constants/app_spacing.dart`.
- Shared header/scaffold: `lib/shared/widgets/section_header.dart`, `destination_page.dart`, `destination_empty_state.dart`, and `app_card.dart`.
- Representative destinations and routes: Home, Workouts, Nutrition, Progress, Profile presentations and workout secondary pages; source searches checked their Scaffold/AppBar, SafeArea, scrolling, and existing content-width usage.
- Existing shell/navigation/shared component tests: `test/widget_test.dart` and `test/shared/widgets/shared_components_test.dart`.

## Files created or modified

Created:

- `docs/reports/FITTRACK_PROMPT_05_APPLICATION_SHELL_AND_NAVIGATION_REDESIGN.md`

Modified:

- `lib/app/presentation/app_shell.dart`
- `lib/core/constants/app_spacing.dart`
- `lib/core/theme/app_theme.dart`
- `lib/shared/widgets/section_header.dart`
- `lib/shared/widgets/destination_page.dart`
- `test/widget_test.dart`
- `test/shared/widgets/shared_components_test.dart`
- `docs/design/FITTRACK_VISUAL_IDENTITY_AND_DESIGN_SYSTEM.md`
- `ARCHITECTURE.md`
- `PROJECT_SPEC.md`
- `IMPLEMENTATION_STATUS.md`
- `DEVELOPMENT_LOG.md`

No feature page, feature callback, repository, model, calculation, authentication flow, database migration, Supabase configuration, dependency, or lockfile was changed.

## Verification

All Flutter/Dart commands used the local `C:\flutter\bin` SDK from the FitTrack repository.

| Command | Result |
| --- | --- |
| `C:\flutter\bin\flutter.bat --suppress-analytics pub get --offline` | Exit 0 — dependencies resolved; no version/lockfile change. |
| `C:\flutter\bin\dart.bat format` on changed shell/theme/header/test files | Exit 0 — changed Dart files formatted. |
| `C:\flutter\bin\flutter.bat --suppress-analytics test --concurrency=1 test\widget_test.dart` | Exit 0 — **13 tests passed**, including five destinations, selection, light/dark, desktop rail, responsive resize, Home scroll retention, and narrow layout. |
| `C:\flutter\bin\flutter.bat --suppress-analytics test --concurrency=1 test\widget_test.dart test\shared\widgets\shared_components_test.dart` | Exit 0 — **23 tests passed**. |
| `C:\flutter\bin\flutter.bat --suppress-analytics test --concurrency=1` | Exit 0 — **793 tests passed**, 0 failures. |
| `C:\flutter\bin\flutter.bat --suppress-analytics analyze` | Exit 0 — no issues found. |
| `C:\flutter\bin\dart.bat format --output=none --set-exit-if-changed` on the 6 changed Dart source/test files | Exit 0 — 6 files checked, 0 changes. |
| `C:\flutter\bin\flutter.bat --suppress-analytics build web --debug` | Exit 0 — Web debug build completed. Existing `image-4.3.0` Wasm dry-run warnings (`avoid_double_and_int_checks`) remain; normal JavaScript Web compilation succeeded. |
| `git diff --check` | Exit 0 — no whitespace errors. Git printed line-ending normalization warnings only. |

An initial focused test invocation exposed an invalid test approach that tried to read `NavigationRailDestination` as a widget. The assertion was corrected to inspect `NavigationRail.destinations`; the final focused and full suites passed. No production adjustment was made for that test issue.

## Actual visual inspection and limitations

Widget tests exercised the shell at 320/390/600/1100/1200 px and in light/dark appearance. The Web debug target compiled. No live Chrome session, screenshot review, device run, or manual browser resize was performed. Therefore visual details such as real browser font rendering, actual bottom system inset, pointer/focus behavior, and clipped content outside widget-tested cases remain unverified.

## Preservation and readiness

The shell still contains exactly Home, Workouts, Nutrition, Progress, and Profile in that order. The existing selected-destination callback, refresh-version behavior, `IndexedStack`, secondary routes, and system back behavior remain. No individual feature content or prohibited authentication/data/backend scope was changed. No backend operation or commit was performed.

**Readiness:** Prompt 05/20 is implemented and automated checks pass. The shell is ready for the next separately approved prompt. No later prompt was started.
