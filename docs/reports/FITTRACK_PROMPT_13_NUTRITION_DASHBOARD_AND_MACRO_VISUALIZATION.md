# FitTrack Prompt 13/20 — Nutrition Dashboard and Macro Visualization

**Date:** 2026-12-17  
**Scope:** Daily Nutrition Overview presentation only

## Executive summary

The Daily Nutrition Overview has a stronger calorie-led hierarchy and a responsive set of protein, carbohydrate, and fat tiles. It continues to use the existing `DailyNutritionSummary`, `NutritionProgress`, meal repository, and daily nutrition goals repository without changing any calculation, persistence, model, or backend behavior. A goal-read failure is now presented as unavailable rather than as an unset goal.

The dashboard preserves date navigation, daily-goal access, empty/loading/error states, meal-type totals, and the existing route into Meals. No food library, meal logging, or meal editing screen was redesigned. Widget tests and the full local checks passed. Browser visual inspection was not possible because this chat has no local browser access.

## Initial architecture and source audit

The existing Overview is `DailyNutritionDashboardPage`, retained as the `Overview` child of the Nutrition page's state-preserving section stack. It receives the selected day, meal repository, optional daily-goals repository, refresh version, and Meals callback from the existing Nutrition shell.

- Meal entries are loaded in bounded history pages through `MealRepository.listHistory`, filtered by the existing selected calendar day and summarized by `DailyNutritionSummary.calculate`.
- Calories, protein, carbohydrates, fat, meal counts, and per-meal calories all come from that summary. No dashboard-side derived nutrition calculations were added.
- Daily targets come from `NutritionGoalsRepository.loadCurrent()` and `NutritionGoals`; nullable targets remain nullable.
- `NutritionProgress` remains the shared source for percentage, remaining amount, over-target state, and clamped visual progress.
- The screen uses the established Material 3 theme, FitTrack typography, shared `FeatureSurface`, `SectionHeader`, spacing, iconography, and palette.
- Existing tests cover goal editing/retry, date navigation, meal breakdown, empty day, loading, stale-date responses, dark theme, narrow width, and enlarged text.

## Original and implemented dashboard structure

The prior dashboard put the date/goals controls in a card, followed by a basic calorie progress card, one vertical card containing all three macro rows, and a meal-type breakdown. The three macros had a shared stack and less visual distinction.

The revised Overview keeps the selected-date and daily-goal controls first, then organizes the loaded summary into:

1. A `Daily energy` section with short context and a prominent calorie feature surface.
2. A `Macronutrients` section with individually identifiable responsive nutrient tiles.
3. The existing no-meals feedback, followed by the meal-type breakdown and action to open Meals.

The dashboard continues to use one scrollable `ListView`; no nested scrolling or new navigation destination was added.

## Calorie visualization

The calorie hero emphasizes the consumed amount and appends the configured daily target when available. With a target it displays the percentage, a progress bar clamped by the existing `NutritionProgress.visualProgress`, and either calories remaining, goal reached, or the amount over goal. Values above target do not expand the bar beyond its bounds; the badge and text explicitly identify over-target intake.

When a successful goals read returns a null calorie target, the interface says “No daily goal set” and does not show a completion percentage or progress fill. When loading goals fails, the screen retains the existing safe error/retry card and labels the goal “unavailable”; the goal action is “Manage daily goals” rather than implying that no goal exists. Consumed calories remain visible if meal data loaded successfully.

No calories-burned or net-calorie metric was introduced. Existing rounding remains whole kilocalories in the Overview.

## Protein, carbohydrate, and fat visualization

The previous stacked macro list is now three cards with consistent hierarchy: macro identity and icon, consumed amount, optional target, bounded progress when a target is known, and remaining or over-target amount. Distinct electric-blue, violet, and coral accents come from the existing FitTrack palette; labels and values continue to use theme foregrounds for light/dark readability.

At narrow widths the tiles stack in one column; medium widths use two columns; wide content uses three. An unset or unavailable target receives only a neutral track and explicit text, never a colored completion bar. Each tile retains an accessible semantic description of its consumed value and target/progress state. Decimal display precision remains one decimal place, matching the existing Overview.

## Responsive layout and visual verification

The calorie hero stacks the consumed amount and goal context at compact widths and places them side-by-side when room allows. Its progress badge also wraps on narrow widths. Macro cards rely on the available content width, and the existing selected-day header already adapts its controls.

Widget coverage rendered light and dark themes at 320 px with 1.5 text scaling, and the existing narrow dark dashboard test still passed. A fresh Flutter Web debug build passed. Actual Chrome/browser or physical-device inspection was **not performed**: CUA reported that browser access is unavailable for this chat. Visual approval in a local Chrome session remains outstanding.

## Data and functionality preserved

- `DailyNutritionSummary`, `NutritionProgress`, nutrition goal semantics, repository contracts, and repository reads are unchanged.
- Meal snapshot records, meal types/totals, selected date, refresh behavior, date picker, and daily-goal route are unchanged.
- No Nutrition model, repository, provider, Supabase query, schema, migration, persistence behavior, auth behavior, or calculation was modified.
- No macro recommendation, inferred goal, sample data, or additional nutrition metric was introduced.
- The five-tab shell and Nutrition's existing Overview/Foods/Meals sections remain intact.

## Files inspected

- `lib/features/nutrition/presentation/daily_nutrition_dashboard_page.dart`
- `lib/features/nutrition/presentation/nutrition_page.dart`
- Nutrition models and contracts: `daily_nutrition_summary.dart`, `nutrition_goals.dart`, `nutrition_goals_repository.dart`, `meal_entry.dart`, `meal_repository.dart`, and nutrition result types
- `lib/core/theme/app_theme.dart`, `app_colors.dart`, `app_gradients.dart`, `app_iconography.dart`, `app_spacing.dart`, `app_surface_colors.dart`, and `app_typography.dart`
- `lib/shared/widgets/feature_surface.dart`, `section_header.dart`, and `app_progress_indicator.dart`
- `test/features/nutrition/nutrition_dashboard_ui_test.dart`
- Related summary, analytics, goals, meal UI, and Progress nutrition tests
- `PROJECT_SPEC.md`, `IMPLEMENTATION_STATUS.md`, `DEVELOPMENT_LOG.md`

## Files changed

- `lib/features/nutrition/presentation/daily_nutrition_dashboard_page.dart` — calorie feature surface, section hierarchy, responsive macro tiles, macro-specific accents, and explicit unavailable-target semantics.
- `test/features/nutrition/nutrition_dashboard_ui_test.dart` — FitTrack theme fixtures, remaining/over-target and goals-load-failure coverage, responsive assertion updates.
- `test/features/nutrition/custom_meal_ui_test.dart` — corrected the existing broader Navigation test wrapper to provide the actual FitTrack theme required by the shared icon component on the rendered Overview route.
- `PROJECT_SPEC.md` — updated the current Nutrition Overview description.
- `IMPLEMENTATION_STATUS.md` — added Prompt 13 implementation status.
- `DEVELOPMENT_LOG.md` — added dated implementation and verification entry.
- `docs/reports/FITTRACK_PROMPT_13_NUTRITION_DASHBOARD_AND_MACRO_VISUALIZATION.md` — this report.

## Tests and verification

All Flutter/Dart commands below ran from the FitTrack repository root with the installed local SDK.

| Check | Command | Result |
|---|---|---|
| Dashboard widget tests | `C:\flutter\bin\flutter.bat --suppress-analytics test --concurrency=1 test/features/nutrition/nutrition_dashboard_ui_test.dart` | Exit 0, **11 passed** |
| Nutrition-focused tests | `C:\flutter\bin\flutter.bat --suppress-analytics test --concurrency=1 test/features/nutrition test/features/progress/nutrition_progress_test.dart` | Exit 0, **72 passed** |
| Full suite | `C:\flutter\bin\flutter.bat --suppress-analytics test --concurrency=1` | Exit 0, **825 passed** |
| Analyzer | `C:\flutter\bin\flutter.bat --suppress-analytics analyze` | Exit 0, **No issues found** |
| Formatter verification | `C:\flutter\bin\cache\dart-sdk\bin\dart.exe format --output=none --set-exit-if-changed lib test` | Exit 0, **319 files, 0 changed** |
| Web debug build | `C:\flutter\bin\flutter.bat --suppress-analytics build web --debug` (final source state) | Exit 0, built `build/web` in **68.7 seconds**. Existing `image 4.3.0` Wasm dry-run lint warnings only. |
| Whitespace check | `git diff --check` | Exit 0; Git emitted LF-to-CRLF working-copy normalization warnings only. |

During the first focused run, the dashboard suite passed its first 10 cases but one pre-existing subtitle assertion expected “2 entries total”. The new section subtitle intentionally reads “2 entries across your day”; the assertion was updated to verify that same entry count under the revised text. The next dashboard run passed 11/11. The first complete Nutrition run exposed a missing FitTrack theme in the existing cross-route test harness when `FitTrackIcon` was built; the test wrapper now uses `AppTheme.light` and `AppTheme.dark`. The rerun passed 72/72. No production behavior was altered in response to those harness/text failures.

## Remaining limitations

- Chrome rendering and physical-device appearance have not been visually inspected because the available browser interface is unavailable in this chat.
- The Web build reports existing Wasm dry-run lint findings in `image 4.3.0`; the requested debug Web build itself succeeds.
- No backend access or live nutrition-data verification was performed.

**Status:** Prompt 13 implementation and automated verification are complete. Local rendered visual inspection remains outstanding; no backend, database, model, repository, or calculation changes were made.
