# Phase 11 Prompt 04 — Weekly Activity Overview & Analytics

**Date:** 2026-12-10  
**Status:** Implementation complete; final verification recorded below.

## Summary

Added a current-week activity summary to the existing Home destination. Weekly records are composed by the existing `HomeDashboardRepository` from owner-scoped feature repositories. The daily Home overview and Daily Goals section remain present and unchanged in behavior. No navigation destination, database migration, or package dependency was added.

## Date range

The existing `homeDashboardWeekBounds` convention is Monday through Sunday, using device-local calendar components. The current week ends at today; future days are excluded. Timestamp repositories receive local midnight start and next-local-midnight exclusive bounds (or the corresponding inclusive microsecond end for the workout history contract). Date-only repositories receive the normalized date carriers. The exact range is shown in the UI and labeled “Week to date · ongoing.” Week/month/year transitions and leap dates are handled without converting local date labels through UTC offsets.

## Aggregation and data semantics

- **Strength and cardio:** Completed strength sessions only, plus saved cardio activities. Session IDs are deduplicated. Duration is summed from completed workout start/end timestamps and saved cardio duration; incomplete workout duration is not invented. Active days and active-day consistency use recorded completed strength/cardio sessions.
- **Nutrition:** Uses saved meal nutrient snapshots and `DailyNutritionSummary.calculate`. Shows calorie totals and recorded-day average, macro totals, and nutrition days with at least one saved meal. A successful empty meal history is not counted as a recorded nutrition day. Partial page results are labeled as subtotals.
- **Hydration:** Sums saved hydration entries, counts days with saved entries, and averages those recorded days. Goal achievements use `HydrationGoalProgress` only when a goal is explicitly configured and that date has recorded intake.
- **Steps:** Uses saved daily records and `StepGoalProgress`. A saved zero is recorded data; a missing record is not converted to zero. Displays total, average over recorded days, best value/date, recorded-day count, and goal achievements only for recorded days under an explicit goal.
- **Weight:** Uses saved measurements in the week only. First/latest values follow measurement date and creation order; net change, min/max, and count are derived from those records. The chart plots actual daily recorded values and does not interpolate. The UI states that measurements are user-recorded, not continuous monitoring.
- **Missing and unavailable values:** A null value stays a chart gap. Per-source availability distinguishes no record from a failed/unconfigured query; saved zero remains a baseline mark. The dashboard retains loaded feature values when a different source fails.
- **Partial results:** Source history contracts use cursor paging in pages of 100, deduplicate by ID, validate ordering and cursor advancement, and stop after five pages. A later-page failure or reached cap retains already loaded rows and marks that source and the aggregate partial. A global notice identifies unavailable/limited sources; partial source charts do not claim missing dates are confirmed empty.
- **Comparison:** No prior-week comparison or inferred fitness score was introduced.

## UI and lifecycle

`HomeDashboardWeeklySection` appears as a distinct section on Home. It contains compact metrics and daily step, hydration, calorie, workout, and (when measurements exist) weight charts. Charts use theme colors, date labels, and semantic descriptions containing actual values or a specific missing/unavailable label. Existing scroll behavior supports narrow screens and both color schemes.

The daily and weekly loads run independently so a usable daily summary is not blocked by the weekly request. Pull-to-refresh, Home reactivation, and returning from the existing hydration, steps, and weight routes reload both summaries. Home state and repository generation checks discard stale responses and clear previous-account data. In-flight daily/weekly hydration and step-goal reads are coalesced; goal request coalescing is owner-aware.

## Files changed

- `lib/features/home/domain/home_dashboard.dart` — weekly nutrient, duration, goal-evaluation, weight-trend, availability, and partial-source fields and aggregate getters.
- `lib/features/home/domain/home_dashboard_repository.dart` — bounded date-range weekly aggregation, paginated source reads, cursor/order validation, deduplication, goal-read sharing, and stale-owner guards.
- `lib/features/home/presentation/home_dashboard_content.dart` — weekly section integration alongside daily overview and goals.
- `lib/features/home/presentation/home_dashboard_weekly_section.dart` — new metrics and accessible weekly visualizations.
- `lib/features/home/presentation/home_page.dart` — independent weekly load lifecycle, refresh integration, account clearing, and stale response rejection.
- `test/features/home/home_dashboard_test.dart` — weekly aggregate calculations, date boundaries, explicit goals, recorded values, and weight trend coverage.
- `test/features/home/home_dashboard_repository_test.dart` — bounded query arguments, saved zero versus missing step data, and stale account result coverage.
- `test/features/home/home_dashboard_content_test.dart` — chart missing/zero semantics and narrow dark-theme rendering.
- `test/features/weight/weight_foundation_test.dart`, `test/features/weight/weight_history_test.dart`, `test/features/progress/presentation/progress_page_test.dart` — replaced fixed-date expectations with local-current-date values so pre-existing date-sensitive regressions remain valid across local dates/timezones.
- `PROJECT_SPEC.md`, `ARCHITECTURE.md`, `IMPLEMENTATION_STATUS.md`, `DEVELOPMENT_LOG.md` — permanent feature and architecture documentation.
- `docs/reports/phase-11-prompt-04.md` — this report.

## Verification

- `flutter pub get` — passed (`Got dependencies!`); no `pubspec.yaml` or `pubspec.lock` diff.
- Focused Home plus workout, cardio, nutrition, hydration, steps, and weight analytics set — **99 passed**.
- Focused Progress page regression suite — **8 passed**.
- Full `flutter test --concurrency=1` — **535 passed, 1 skipped**, no failures. The skipped test requires `config/supabase.local.json` compile-time defines.
- `flutter analyze` — **No issues found**.
- `dart format --output=none --set-exit-if-changed lib test` — passed; **240 files, 0 changed**.
- `git diff --check` — passed. Git emitted only LF-to-CRLF working-copy notices; there are no whitespace errors.

The initial full-suite run exposed fixed-date expectations in existing weight and Progress tests. Those test fixtures now derive date-only values from the local current date; the focused regressions and final full suite pass. No production behavior in those features was changed.

## Scope and remaining work

No live Supabase connection, SQL migration, database mutation, or additional dependency was used. No physical-device verification was performed. The existing five-tab navigation and Daily Goals calculations were preserved. Prompt 05 was not started; final release-readiness audit and documentation sign-off remain reserved for that prompt.
