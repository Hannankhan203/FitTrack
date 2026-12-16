# FitTrack Prompt 09/20 — Home Charts & Weekly Performance

**Date:** 2026-12-16  
**Status:** Implemented and locally verified. No live backend operation was performed.

## Pre-implementation audit

### Existing weekly section and visualizations

`HomeDashboardWeeklySection` in `lib/features/home/presentation/home_dashboard_weekly_section.dart` renders a “Weekly activity” card with week-to-date date range, optional partial-data notice, five grouped aggregate summaries (Training, Nutrition, Hydration, Steps, Weight), and four always-present daily bar charts. A fifth daily weight bar chart appears only when there is at least one recorded weight measurement. The chart is a private `_WeekBars` custom widget built from standard Flutter widgets; there is no chart package and no shared chart component. There are no chart legends today.

The bars share one color (`ColorScheme.primary`) within every chart. Each chart scales its bars independently to that chart's maximum. A saved numeric zero is a short baseline bar; a null day is a dash. Each day has a short weekday label and a Tooltip with full weekday plus the raw value or missing label. The chart-level `Semantics` label lists dates and values/missing labels. Charts currently do not visibly label the numeric values at each bar, do not emphasize the period's current/end day, and have little visual distinction from one another.

### Data source, range and calculations

`HomePage` independently loads the weekly summary via `HomeDashboardRepository`; it retains the existing loading, last-good summary, retry and account-switch behavior. `homeDashboardWeekBounds` builds Monday through Sunday and clips the end to the current local calendar day. `HomeDashboardWeeklySummary` requires contiguous ordered dates; the display maps `days` by list position and preserves the repository's date order.

| Display | Existing model/source | Meaning and availability |
| --- | --- | --- |
| Steps by day | `HomeDashboardWeeklyDay.steps`; derived from owner-scoped `DailyStepsRepository.list` records, summed for a local date. | Missing date is null; persisted zero is numeric zero. Chart missing text distinguishes unavailable, partial, and unrecorded. |
| Water by day (ml) | `HomeDashboardWeeklyDay.hydrationMl`; date-scoped hydration entries are summed. | Current repository maps a zero total to null; null is not drawn as a numeric zero. Partial/unavailable/not recorded remain separate labels. |
| Calories by day | `HomeDashboardWeeklyDay.consumedCaloriesKcal`; derives from saved meal snapshots through `DailyNutritionSummary.calculate`, rounded for chart integer values. | No meal entries maps to null; partial/unavailable/no meals/not recorded are distinguished by existing summary flags and labels. |
| Workouts by day | Daily completed strength-session count plus cardio activity count. | The chart value is null if either source count is unavailable; otherwise it is their existing sum. Missing, partial, and unavailable states are preserved. |
| Recorded weight values | `HomeDashboardWeeklyDay.latestWeightKg`; derives from user-recorded weight rows, using the latest saved row for a date. | It is shown only if the period includes a measurement; days without measurements are null, not interpolated. It is neutral and does not imply progress direction. |
| Grouped aggregates | Getters on `HomeDashboardWeeklySummary` over its existing `days`. | Existing totals, averages, goal-evaluable days, achieved-day counts, best step day, weight range and net difference remain unchanged. No new aggregates are required. |

### States and design system

- Initial weekly load with no prior summary shows a linear progress indicator, neutral metric placeholders, and four generic chart placeholders. A refresh with existing data keeps that summary visible with a refresh indicator.
- No summary after loading shows a retry action. A loaded summary carries per-source availability and partial flags; null days and labels communicate missing data.
- Existing weekly widget tests cover missing versus zero values, week-to-date range expansion (2 to 7 days), five metric groups, semantic labels, partial/unavailable states, retry, dark theme and narrow width.
- The visual identity guide uses Material 3 `ColorScheme` and semantic theme roles, centralized spacing/typography, and cautions against treating neutral values as favorable/unfavorable. `AppTheme` provides light/dark semantic colors, surface extensions, and palette accents already used for workout, nutrition and informational roles.
- Project dependencies contain no chart package. Other features have local custom painters, but they do not provide a shared weekly chart widget applicable to this compact Home series.

### Files identified for implementation

- `lib/features/home/presentation/home_dashboard_weekly_section.dart` — chart and weekly presentation only.
- `test/features/home/home_dashboard_content_test.dart` — existing weekly chart/widget regression suite.
- `docs/design/FITTRACK_VISUAL_IDENTITY_AND_DESIGN_SYSTEM.md` — Home chart presentation guidance.
- `DEVELOPMENT_LOG.md` — dated prompt record.
- This report.

No model, repository, aggregation, date-boundary, navigation, loading-state ownership, dependency, or backend file needs modification. The existing working tree was clean at the start of Prompt 09.

## Implementation

`HomeDashboardWeeklySection` now presents each daily series as a distinct, labeled chart surface. Steps, water, calories, and workouts use distinct Material 3 theme color roles; recorded weight remains neutral. Each chart identifies its actual unit, describes that bar heights compare days within that chart, and prints daily values directly so the data does not depend on tooltip discovery. The current end date is highlighted and labeled “Today” when it is the actual period endpoint. Full dates, values, units, and missing-data status remain available in chart semantics and tooltips.

Null/missing values remain separate from saved numeric zero. Empty and unavailable series have explanatory callouts, while populated data is not replaced by synthetic values. Existing date-range construction, summary aggregates, per-series scaling, partial/unavailable flags, and optional weight chart behavior are unchanged. Weekly loading now reserves chart-shaped neutral skeletons with one placeholder per regular daily chart. The page continues to use its existing single scroll surface and asynchronous loading ownership.

Regression coverage now checks visible values and units, missing versus empty/unavailable values, zero/missing semantics, current period-end emphasis, distinct theme series colors, and chart-specific loading placeholders. Existing tests continue to cover the 2-to-7-day date range, metric groups, partial states, retry, dark theme, narrow layout, and source availability.

## Files inspected

- `lib/features/home/presentation/home_dashboard_weekly_section.dart`
- `lib/features/home/presentation/home_page.dart`
- `lib/features/home/presentation/home_dashboard_content.dart`
- Home dashboard summary/repository source and existing Home widget tests.
- `docs/design/FITTRACK_VISUAL_IDENTITY_AND_DESIGN_SYSTEM.md`
- `pubspec.yaml` (confirmed no chart dependency is needed).

## Files changed

- `lib/features/home/presentation/home_dashboard_weekly_section.dart` — chart presentation and loading placeholders only.
- `test/features/home/home_dashboard_content_test.dart` — focused visual/data-state regression coverage and semantic expectation updated for explicit units.
- `DEVELOPMENT_LOG.md` — dated implementation and verification entry.
- `docs/reports/FITTRACK_PROMPT_09_HOME_CHARTS_AND_WEEKLY_PERFORMANCE.md` — this report.

## Verification

Commands were run in the local Windows Flutter environment:

| Check | Result |
| --- | --- |
| `C:\flutter\bin\cache\dart-sdk\bin\dart.exe format lib\features\home\presentation\home_dashboard_weekly_section.dart test\features\home\home_dashboard_content_test.dart` | Exit 0; 2 files, 0 changed. |
| `C:\flutter\bin\flutter.bat --suppress-analytics test --concurrency=1 test\features\home\home_dashboard_content_test.dart` | Exit 0; 31 passed. |
| `C:\flutter\bin\flutter.bat --suppress-analytics test --concurrency=1 test\features\home` | Exit 0; 58 passed. |
| `C:\flutter\bin\flutter.bat --suppress-analytics analyze` | Exit 0; no issues found. |
| `C:\flutter\bin\cache\dart-sdk\bin\dart.exe format --output=none --set-exit-if-changed lib\features\home\presentation\home_dashboard_weekly_section.dart test\features\home\home_dashboard_content_test.dart` | Exit 0; 2 files, 0 changed. |
| `C:\flutter\bin\flutter.bat --suppress-analytics test --concurrency=1` | Exit 0; all 805 tests passed. |
| `git diff --check` | Exit 0; no whitespace errors. Git emitted only line-ending normalization warnings for modified files. |

An intermediate focused compile attempt failed because the first draft referenced a nonexistent `AppRadii.xs` token. It was corrected to the existing `AppRadii.compact` token; the final focused and full test runs above passed.

## Remaining verification limits

Automated widget tests cover responsive and themed rendering but do not establish visual quality in a running browser or on a physical device. No manual Chrome/device visual inspection was performed. The attached prompt text ended mid-sentence in its responsiveness requirements; implementation follows the readable content supplied and the established theme/layout conventions. All chart values remain subject to the actual data availability semantics documented above.
