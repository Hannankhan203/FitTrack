# FitTrack Prompt 04/20 — Shared Components & Visual Patterns

**Date:** 2026-12-16  
**Status:** Implemented and locally verified

## Summary

Audited the existing shared-widget foundation and retained its existing generic `AppCard`, section heading, and destination scaffolding. Added complementary shared patterns for highlighted feature content, caller-provided numerical metrics, chronological rows, progress status, contextual loading, and common action-button variants. Extended `SectionHeader` and `DestinationEmptyState` compatibly. Existing feature pages, business logic, data, callbacks, repositories, and five-destination navigation were not migrated or redesigned.

## Initial shared-widget audit

- `AppCard` remains a small Material `Card` wrapper whose surface, border, radius, elevation, and theme colors come from `AppTheme`. It remains optional and generic; no global style change was made.
- `SectionHeader` already distinguished editorial headings from cards but supported only title, subtitle, and prominent size. It now also accepts optional contextual metadata and a trailing action, while preserving existing parameters/defaults.
- `DestinationPage` remains destination scaffolding with a constrained width, a section header, and an optional empty state/action. `DestinationEmptyState` already preserved its icon/message/caller route behavior; it now supports an optional heading/action, a quieter raised surface, and a semantic icon well.
- `AppTheme` already centralizes Material 3 button target size and shape, icon-button targets, input fills/focus borders, dialog and bottom-sheet surfaces/shapes, popup menus, snack bars, chips, progress-indicator colors, and selection/divider colors. Those theme responsibilities were retained. `AppActionButton` provides composable common action roles and a caller-owned busy state without changing callbacks.
- Existing loading indicators and progress bars are directly used throughout feature pages. A shared non-blocking presentation component now offers inline, section, and page-region sizing; `AppProgressIndicator` accepts an already-calculated fraction or explicit unavailable state. Neither changes request or calculation semantics.
- Representative consumers include Auth, Home, Workouts, Nutrition, Progress, Profile/Goals, Settings, Weight, and Account Data. Feature-specific histories and rows remain feature-owned; no generic row rewrite was imposed.
- No shared metric, feature-surface, or timeline pattern existed. These patterns are now available for separately approved screen work without requiring every content type to become an `AppCard`.

## Components and design decisions

| Component | Responsibility and API | Deliberately not responsible for |
| --- | --- | --- |
| `AppCard` (retained) | Generic themed Material grouping; optional padding/color customization. | Universal wrapping of all content. |
| `FeatureSurface` (new) | Emphasizes selected content with theme surface, optional narrow accent edge or optional caller-supplied gradient. Accent and gradient are mutually exclusive. | Choosing content, computing values, or applying gradients to routine sections. |
| `MetricTile` (new) | Displays required caller-supplied label/value, optional unit/context/status, compact or prominent typography, alignment, and normal/success/warning/error treatment. Values use tabular Inter styles. | Calculations, target inference, comparisons, or fabricated trends. A non-normal tone requires a textual status label as well as color/icon. |
| `SectionHeader` (refined) | Editorial title with optional description, metadata, and trailing widget. | Requiring a card or forcing large prominence. |
| `TimelineRow` (new) | Ordered/chronological title and metadata with optional leading/trailing widget, tap action, and connector state. | A large card per record or invented dates/activities. |
| `AppProgressIndicator` (new) | Linear or circular progress for a caller-provided fraction in [0, 1], optional value text and accessible description. Null fraction renders unavailable. | Progress calculation or interpreting missing data as 0. |
| `AppLoadingIndicator` (new) | Inline, section, or page-region indicator with optional text and live-region label. | Network state, retries, request coordination, or blocking the app shell. |
| `AppActionButton` (new) | Primary, secondary, text, or destructive Material button; optional leading icon, full-width layout, and caller-controlled busy state. Busy disables the callback and announces loading. | Owning action state or altering feature callbacks. |
| `DestinationEmptyState` (refined) | Existing empty message/icon, with optional heading and existing caller-provided action. | Error state, new destination/action invention, or feature navigation. |

The selection rule is by content type: a meaningful highlight may use `FeatureSurface`; a supplied count/quantity uses `MetricTile`; explanatory copy uses plain text and `SectionHeader`; ordered records use `TimelineRow`; goal completion uses `AppProgressIndicator`; a request in progress uses `AppLoadingIndicator`; and a genuinely empty destination uses `DestinationEmptyState`. Buttons, fields, dialogs, and sheets use the standard Material controls and current `AppTheme` unless a concrete reusable action need calls for `AppActionButton`.

## Theme, responsiveness, and accessibility

- Components consume the existing `ColorScheme`, `AppSurfaceColors`, `AppSemanticColors`, `AppTypography`, `AppIconography`, and spacing/radius tokens. No second palette or typography scale was introduced.
- Both themes are exercised for feature and metric surfaces; semantic tones resolve from the active theme. The app theme continues to coordinate dialog/sheet, input, and Material button presentation.
- Components use flexible content, wrapping text, and no page-width constants. Tests cover a 320 px viewport, enlarged text, and controls/dialog/sheet layout. Real device rendering was not reviewed.
- Metric tiles expose a combined label/value/unit/context announcement and exclude duplicate child announcements. Progress exposes a description and value/unavailable state. Loading messages are live regions. Tappable timeline rows expose button semantics. Empty-state actions are supplied by their existing parent.
- The action button keeps a 48 px target, disables duplicate activation while busy, and exposes a live-region loading label. Input focus styling is checked through the theme; standard controls retain framework keyboard/focus semantics.
- No full accessibility compliance claim is made. Contrast roles rely on existing theme tokens, and no screen-reader audit was performed on native or browser devices.

## Files inspected

- Required reports and docs: `docs/reports/FITTRACK_PROMPT_01_EXISTING_UI_INVENTORY_AND_REDESIGN_SPECIFICATION.md`, Prompt 02 and Prompt 03 visual identity reports, and `docs/design/FITTRACK_VISUAL_IDENTITY_AND_DESIGN_SYSTEM.md`.
- Existing shared widgets: `lib/shared/widgets/app_card.dart`, `section_header.dart`, `destination_page.dart`, `destination_empty_state.dart`.
- Core presentation tokens: `lib/core/theme/app_theme.dart`, `app_typography.dart`, `app_iconography.dart`, `app_colors.dart`, `app_semantic_colors.dart`, `app_surface_colors.dart`, and `lib/core/constants/app_spacing.dart`.
- Representative screens/callers: Auth login/sign-up/recovery/password pages; Home dashboard and sections; Workouts library/log/templates; Nutrition dashboard/meals/library/progress; Progress dashboard and history; Profile/goals; Settings/preferences/privacy; Weight management/history; account data pages. Source searches also reviewed Material inputs/buttons, `ListTile` history use, and progress/loading indicators.
- Existing regression suites: `test/widget_test.dart` and existing feature-level UI tests listed above. New component-level coverage resides in `test/shared/widgets/shared_components_test.dart`.

## Files created or modified

Created:

- `lib/shared/widgets/feature_surface.dart`
- `lib/shared/widgets/metric_tile.dart`
- `lib/shared/widgets/timeline_row.dart`
- `lib/shared/widgets/app_progress_indicator.dart`
- `lib/shared/widgets/app_loading_indicator.dart`
- `lib/shared/widgets/app_action_button.dart`
- `test/shared/widgets/shared_components_test.dart`
- `docs/reports/FITTRACK_PROMPT_04_SHARED_COMPONENTS_AND_VISUAL_PATTERNS.md`

Modified:

- `lib/shared/widgets/section_header.dart`
- `lib/shared/widgets/destination_empty_state.dart`
- `docs/design/FITTRACK_VISUAL_IDENTITY_AND_DESIGN_SYSTEM.md`
- `ARCHITECTURE.md`
- `PROJECT_SPEC.md`
- `IMPLEMENTATION_STATUS.md`
- `DEVELOPMENT_LOG.md`

No feature page, navigation shell, repository, model, calculation, authentication behavior, Supabase configuration, migration, or dependency was modified. Existing APIs required by prior callers remain, and the full test suite covers them. No `pubspec.lock` change occurred.

## Verification

Commands were run with the local Flutter SDK in the FitTrack workspace. Initial sandboxed Dart formatting stalled without output; the same approved project-local formatter completed under the available normal Windows user execution context. One early focused run identified compile/test issues in the new implementation (unsupported Wrap baseline parameters, incorrect semantics-node API, and semantics handle cleanup). Those were corrected; the final results below are from the final code state.

| Command | Result |
| --- | --- |
| `C:\flutter\bin\flutter.bat --suppress-analytics pub get --offline` | Exit 0 — dependencies resolved; no dependency or lockfile modification. |
| `C:\flutter\bin\dart.bat format` on the 8 original component/test Dart files, then the action-button and corrected test files | Exit 0 — formatted changed files. |
| `C:\flutter\bin\flutter.bat --suppress-analytics test --concurrency=1 test\shared\widgets\shared_components_test.dart` | Exit 0 — **10 tests passed** for both themes, metrics/units/tabular numerals, feature gradient, long header/narrow enlarged text, timeline metadata/action semantics, progress 0/1/null, loading live-region states, empty-state callback, action variants/48 px/busy behavior, and themed input/focus/dialog/sheet. |
| `C:\flutter\bin\flutter.bat --suppress-analytics test --concurrency=1` | Exit 0 — **791 tests passed**, 0 failures. |
| `C:\flutter\bin\flutter.bat --suppress-analytics analyze` | Exit 0 — no issues found after final component changes. |
| `C:\flutter\bin\dart.bat format --output=none --set-exit-if-changed` on 9 changed Dart files | Exit 0 — 9 files checked, 0 changed. |
| `C:\flutter\bin\flutter.bat --suppress-analytics build web --debug` | Exit 0 — Web debug compilation succeeded. Existing `image-4.3.0` Wasm dry-run warnings (`avoid_double_and_int_checks`) remain; normal JavaScript Web build succeeded. |
| `git diff --check` | Exit 0 — no whitespace errors. |

## Visual verification and limitations

Automated widget tests rendered these components in Flutter's test renderer and exercised light/dark themes and narrow/enlarged text. The Web debug target compiled. No running Chrome session, screenshot inspection, physical-device review, or assistive-technology audit was performed. Existing feature pages were intentionally not migrated to the new component patterns, because this prompt establishes reusable foundations rather than screen redesigns.

## Scope and readiness

The existing five-destination shell and all callbacks/business behavior remain intact. No remote Supabase operation, migration, account operation, or commit was performed. `AppCard` remains available, not mandatory; distinct content types now have distinct shared presentation choices.

**Readiness:** Shared component foundation is implemented and locally verified. It is ready for the next separately approved screen prompt; no later prompt was started here.
