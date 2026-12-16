# FitTrack Prompt 08/20 — Home Metrics & Activity Components

**Date:** 2026-12-16  
**Status:** Implementation complete; Flutter verification blocked by SDK-cache permissions.

## Pre-implementation audit

### Existing architecture and data sources

`HomePage` receives the existing `HomeDashboardDailySummary` from `HomeDashboardRepository` and passes it to `HomeDashboardContent`. The repository composes the owner-scoped workout history, cardio analytics, meal, nutrition-goal, hydration-entry/goal, steps/step-goal, weight, and fitness-target repositories. Presentation changes must use that composed summary; no widget should query a feature repository or calculate replacement metrics.

| Home value/presentation | Existing source and meaning | Availability, zero, target and comparison semantics |
| --- | --- | --- |
| Workouts overview | `HomeDashboardDailySummary.workouts`; completed strength-session count plus `CardioAnalytics.activityCount` in `_workoutOverview`. | “No activity” only when both reads are available and their sum is zero. Missing either yields partial/unavailable text. It is an activity count, not a workout duration or goal. |
| Calories overview | Daily nutrition `DailyNutritionSummary.calculate(date, mealEntries)` via `_loadNutrition`. | No entries renders “No meals logged”; otherwise renders existing consumed kcal. The overview does not imply burned calories and does not apply a target. |
| Water overview | Daily hydration entries total for selected local calendar date. | Zero is rendered “No water logged”; positive total uses existing ml/L formatting. The separate goal can be absent or unavailable. |
| Steps overview | `DailyStepRecord.stepCount` for the selected date. | No record is “Not recorded”; saved zero remains numeric zero. The separate step target/progress is only meaningful when configured. |
| Latest weight overview | `WeightRepositories.records.getLatest()` in `_loadWeight`. | Current latest saved measurement, which may be historical; null is “Not recorded.” It is not a trend or daily change. |
| Workout details | Completed `WorkoutSession` history (count, recorded duration, most recent session name) plus same-date `CardioAnalytics` (count and duration). | Strength and cardio are separate streams; unavailable/partial fields remain distinguishable. Existing labels do not imply live workout tracking. |
| Nutrition details | Date-scoped meal entries produce saved snapshot totals; `NutritionGoalsRepository` supplies optional calorie goal. | Empty meal list is “No meals logged”; logged zeros remain zero. The current existing UI shows consumed calories, optional target, existing remaining/over-target difference, and P/C/F grams. No calorie burn value is present. |
| Hydration details | Date-scoped intake total and optional `HydrationGoal`. | Positive intake plus explicit target supports the existing `HydrationGoalProgress`; zero means no logged hydration and should not be presented as completed progress. Unset/unavailable goal remains distinct. |
| Step details | Date-scoped nullable `DailyStepRecord` and optional `StepGoal`. | `StepGoalProgress` requires both a saved count (including valid zero) and explicit target. Its visual fraction is clamped; existing remaining/over-target copy is separately calculated in the current widget. |
| Weight details | Latest `WeightRecord` and optional long-term `WeightGoal`. | The existing difference is neutral “above/below target” copy; it is not a trend or an assessment that lower is better. No change direction is inferred. |
| Daily goal indicators | Existing `HomeDailyGoalCompletion`, `NutritionProgress`, `HydrationGoalProgress`, and `StepGoalProgress` in `_dailyGoalsCard`. | Configured targets only; missing/partial intake and missing records do not receive fabricated zero progress. Existing calculations, percentages, labels, and actions remain untouched. |

### Existing component and test audit

- The Prompt 07 layout uses one `FeatureSurface` around the five overview metrics, one neutral Daily goals surface, five detail `AppCard`s, grouped quick actions, and the unchanged weekly section.
- `MetricTile` provides caller-owned value/label presentation and theme-aware raised surfaces. `AppProgressIndicator` presents a caller-calculated fraction and has explicit unavailable semantics. `SectionHeader`, `FeatureSurface`, `AppCard`, typography and spacing tokens remain the shared patterns; the design guide warns against wrapping every value in identical cards.
- `_OverviewMetric` currently gives all five metrics the same compact bordered tile. `_FeatureCard` uses a shared header and mostly `_DataLine` rows. Steps and hydration have explicit progress domain types available. Nutrition and weight must stay semantically neutral where comparison direction is not favorable/unfavorable by definition.
- Existing Home tests cover populated values/units, unavailable and partial values, zero versus missing records, target progress below/at/above target, existing action callbacks, dark theme, 320 px width, 200% text scaling, name/date behavior, scroll/refresh retention and loading. Prompt 08 will extend these tests for the distinct metric patterns and valid/absent goal progress.

### Design scope selected

Keep Prompt 07's header, section order, quick actions, responsive grid, weekly charts and one-scroll architecture unchanged. Give the workout overview one clear featured treatment and the four supporting snapshots a quieter grouped treatment. Use purpose-specific prominent value presentations for steps, hydration, calories/macros, training and latest weight. Show step/hydration progress only when both an actual logged value and an explicit valid target are present. Retain the current calorie target/difference meaning and neutral weight context. Do not alter model/repository/provider/calculation files.

## Design and implementation decisions

- **Daily overview:** Preserved all five values in their existing order. The Workouts total receives a single primary-container treatment and larger display type. Calories, Water, Steps, and Latest weight share a quieter supporting group with theme-derived semantic accent pairs. Values still come from the existing formatting helpers and preserve “No activity,” “No meals logged,” “No water logged,” “Not recorded,” and unavailable wording.
- **Training:** Completed strength-session count is a prominent `MetricTile`. Recorded strength duration, recent session name, and cardio count/duration remain separate supporting information. No workout state or action was introduced.
- **Nutrition/calories:** Consumed kcal is the prominent value and stays explicitly labeled as consumed calories. The existing optional daily target and remaining/over-target line remain unchanged. Protein, carbohydrates and fat are grouped in a compact responsive strip using the existing intake summary values, including its no-meals state.
- **Hydration:** Intake is prominent. `HydrationGoalProgress` supplies the indicator only when intake is positive and an explicit goal exists. Its bar is visually clamped by the domain's existing `visualProgress`; the displayed/accessibility value retains the existing raw percentage. A zero total remains “No water logged” without a misleading empty-goal progress bar. Existing target and remaining/over-goal text remains.
- **Steps:** The saved count is prominent and separately labeled from the goal. Existing `StepGoalProgress` provides a bar only when a record and explicit goal both exist. A saved zero record is valid and can show zero progress; a missing record or goal does not show a fabricated progress fraction. Existing goal and remaining/over-goal copy is retained.
- **Weight:** Latest measurement is prominent, with its existing measurement date as supporting text. Existing optional long-term target and neutral above/below difference remain; no trend, favorable/unfavorable tone or health interpretation is added.
- **Loading:** The overview skeleton now follows its featured-value plus supporting-metric grouping. It remains neutral, noninteractive and contains no invented values.

Shared `MetricTile`, `AppProgressIndicator`, `FeatureSurface`, `SectionHeader`, and centralized type/spacing/theme roles are reused. No dependency or reusable universal-card abstraction was added. Prompt 07's header, section order, quick actions, responsive supporting-card grid, shell, scroll controller, refresh behavior and charts remain unchanged.

## Tests

Updated `test/features/home/home_dashboard_content_test.dart` to assert the five redesigned metric components render and added tests that:

- Step and hydration progress show 50% only with recorded values and explicit goals.
- Missing step records and zero hydration intake do not display misleading progress indicators.
- Over-target steps/hydration show a clamped full bar with the caller-provided raw accessible percentages and neutral `MetricTile` tones.
- Existing populated values, units, zero/unavailable/partial semantics, navigation, themes, 320 px width and 200% text scale remain covered by the existing suite.

## Files inspected

- `lib/features/home/presentation/home_page.dart`
- `lib/features/home/presentation/home_dashboard_content.dart`
- `lib/features/home/presentation/home_dashboard_weekly_section.dart`
- `lib/features/home/domain/home_dashboard.dart`
- `lib/features/home/domain/home_dashboard_repository.dart`
- Existing Home dashboard/content/weight tests and `test/shared/widgets/shared_components_test.dart`
- Shared `MetricTile`, `AppProgressIndicator`, `FeatureSurface`, `AppTheme`, `AppSurfaceColors`, typography and spacing implementations
- Prompt 07 implementation report and `docs/design/FITTRACK_VISUAL_IDENTITY_AND_DESIGN_SYSTEM.md`

## Files created or modified

- Modified `lib/features/home/presentation/home_dashboard_content.dart`.
- Modified `test/features/home/home_dashboard_content_test.dart`.
- Modified `docs/design/FITTRACK_VISUAL_IDENTITY_AND_DESIGN_SYSTEM.md` with the Home metric pattern and progress semantics.
- Updated this report.
- Updated `DEVELOPMENT_LOG.md` with the dated Prompt 08 entry.
- Existing unrelated/uncommitted Prompt 07 changes were preserved.

## Verification results

Commands attempted and actual outcomes:

1. Focused Home content tests: `C:\flutter\bin\cache\dart-sdk\bin\dart.exe --disable-dart-dev C:\flutter\bin\cache\flutter_tools.snapshot --suppress-analytics test --concurrency=1 test/features/home/home_dashboard_content_test.dart` — **exit 1 before tests started**. Flutter could not open `C:\flutter\bin\cache\lockfile` (access denied).
2. All Home feature tests: `C:\flutter\bin\cache\dart-sdk\bin\dart.exe --disable-dart-dev C:\flutter\bin\cache\flutter_tools.snapshot --suppress-analytics test --concurrency=1 test/features/home` — **exit 1 before tests started**, same SDK lockfile access error.
3. Flutter analyzer: `C:\flutter\bin\cache\dart-sdk\bin\dart.exe --disable-dart-dev C:\flutter\bin\cache\flutter_tools.snapshot --suppress-analytics analyze` — **exit 1**, same SDK lockfile access error; analysis did not start.
4. Dart formatting write command: `C:\flutter\bin\cache\dart-sdk\bin\dart.exe format lib/features/home/presentation/home_dashboard_content.dart test/features/home/home_dashboard_content_test.dart` — **exit 1** due telemetry access after formatting (`2 files (2 changed)` on the first run; `2 files (1 changed)` on the last formatting-changing run; later run reported `2 files (0 changed)`). The denied write is to `C:\Users\abdul\AppData\Roaming\.dart-tool\dart-flutter-telemetry-session.json`.
5. Dart formatting verification: `C:\flutter\bin\cache\dart-sdk\bin\dart.exe format --output=none --set-exit-if-changed lib/features/home/presentation/home_dashboard_content.dart test/features/home/home_dashboard_content_test.dart` — **exit 1**; formatter reported `2 files (0 changed)`, then the same telemetry access error.
6. Supplemental targeted Dart analysis: `C:\flutter\bin\cache\dart-sdk\bin\dart.exe analyze lib/features/home/presentation/home_dashboard_content.dart test/features/home/home_dashboard_content_test.dart` — analyzer output was **“No issues found!”**, then process exited **1** on the same telemetry access error. The initial run identified `_SectionIcon.compact` as unused; the obsolete private parameter/branch was removed, and the rerun found no issues. This is not reported as a successful `flutter analyze` run.
7. Full Flutter test suite: `C:\flutter\bin\cache\dart-sdk\bin\dart.exe --disable-dart-dev C:\flutter\bin\cache\flutter_tools.snapshot --suppress-analytics test --concurrency=1` — **exit 1 before tests started**, same SDK lockfile access error.
8. Web debug build: `C:\flutter\bin\cache\dart-sdk\bin\dart.exe --disable-dart-dev C:\flutter\bin\cache\flutter_tools.snapshot --suppress-analytics build web --debug` — **exit 1 before build startup**, same SDK lockfile access error.
9. `git diff --check` — **exit 0**. No whitespace errors were reported. Git emitted only line-ending normalization warnings (LF will be replaced by CRLF) for `DEVELOPMENT_LOG.md`, the design guide, and the two changed Dart files.

No test count, analyzer pass, Web build, or browser/device visual review is claimed. The user will perform final local visual inspection; no running Chrome/device inspection occurred here.

## Scope, limitations and readiness

No calculations, rounding, units, data sources, target semantics, navigation callbacks, persistence, repositories, authentication, SQL, weekly charts, or other destination screens changed. The correction is presentation-only. Prompt 09 was not started.

Presentation implementation and focused regression coverage are in place, but automated checks could not execute due SDK cache access. Prompt 08 therefore remains **implementation complete, verification incomplete** pending user-local focused/all-Home tests, analyzer, full suite, successful formatter process completion, Web build, and actual visual inspection.
