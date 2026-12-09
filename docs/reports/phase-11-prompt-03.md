# Phase 11 Prompt 03 — Daily Goals, Calorie Overview & Progress Indicators

## Executive summary

Added a dedicated Daily Goals section to Home using the targets and actual values already returned by `HomeDashboardRepository`. It presents progress for configured calorie, protein, carbohydrate, fat, hydration, and step targets, along with a completion summary that excludes unknown actuals and the separate longer-term weight target. Existing goal editors, five-tab navigation, and account-safe dashboard loading remain in place.

## Goal categories and calculation rules

- **Calories and macros:** Uses the dedicated saved `NutritionGoals` in `HomeDashboardNutritionSummary` and the existing `DailyNutritionSummary` intake snapshot. `NutritionProgress` supplies percentage, remaining amount, completion, and visual progress. Each nullable target is handled independently.
- **Hydration:** Uses saved `HydrationGoal` and the aggregate consumed ml total. New `HydrationGoalProgress` supplies achieved percentage, remaining/exceeded ml, completion state, and a 0–1 visual value. The Hydration screen now reuses this same calculation.
- **Steps:** Uses saved `StepGoal` and the selected date's `DailyStepRecord`, reusing `StepGoalProgress`. A persisted zero is available data; a missing record is awaiting data and does not count as failure or zero.
- **Weight:** Remains in its existing separate Weight Management card, labeled as a longer-term goal. It is excluded from daily completion.
- Indicators stop visually at 100%, while labels retain the real amount and full percentage above target. All target types are model-validated as positive before progress is calculated. Percent values are displayed consistently; remaining values stop at zero and excess is shown separately.

Daily completion counts only explicitly configured targets with available actuals. It reports the achieved count against evaluable goals and adds awaiting/unavailable indicators for known incomplete data. A successfully loaded zero meal or hydration total is counted as actual zero. Missing records, partial nutrition intake, unavailable goal reads, and unavailable feature sections are kept distinct. No 100% score is shown when no daily goals are configured.

## Reused navigation and data ownership

The goal actions route to the existing Nutrition, Hydration, and Steps experiences; weight management remains accessible from its existing separate card. No duplicate goal form, repository, or data source was added. Nutrition progress uses the Nutrition feature's `NutritionGoals`, the source loaded by the existing Nutrition screen, rather than falling back to the older parallel nutrition fields in `FitnessTargets`. No target is inferred or recommended, and no exercise calories are subtracted.

Home reloads through its existing pull/refresh and reactivation lifecycle. The same stale-response and owner-switch protections clear prior-account goal values before new data is displayed. Partial sections remain visible beside other loaded sections. The progress indicators expose bounded numeric semantics; their accessible label includes actual and target values. Both themes and narrow scrolling layouts are covered by widget tests.

## Files changed

- `lib/features/home/domain/home_dashboard.dart` — daily goal completion contract and calculation from existing typed sections.
- `lib/features/home/presentation/home_dashboard_content.dart` — Daily Goals UI, per-target progress, completion summary, unavailable/partial states, and existing management actions.
- `lib/features/hydration/domain/hydration_values.dart` — reusable validated `HydrationGoalProgress` calculation.
- `lib/features/hydration/presentation/hydration_page.dart` — reuses the hydration progress calculation and exposes accessible progress semantics/percentage.
- `test/features/home/home_dashboard_content_test.dart` — progress boundaries, macros, zero/unset/unavailable/partial cases, completion counts, weight exclusion, navigation, refresh, account switching, accessibility, theme, and narrow layout.
- `test/features/hydration/domain/hydration_models_test.dart` — hydration progress validation, remaining/excess, percentage, and visual clamp coverage.
- `PROJECT_SPEC.md`, `ARCHITECTURE.md`, `IMPLEMENTATION_STATUS.md`, `DEVELOPMENT_LOG.md` — permanent documentation updates.

## Verification

- `flutter pub get` — completed; no dependency declaration or lockfile changes. The tool reported 11 available package updates outside current constraints.
- Focused command: `flutter test test/features/home test/features/nutrition/daily_nutrition_summary_test.dart test/features/hydration/domain/hydration_models_test.dart test/features/hydration/presentation/hydration_page_test.dart test/features/steps/domain/step_goal_progress_test.dart test/features/steps/presentation/daily_steps_flow_test.dart test/features/weight/weight_management_page_test.dart test/widget_test.dart --reporter compact` — **119 passed**.
- `flutter test --concurrency=1 --reporter compact` — **529 passed, 1 skipped**. The skip is the existing compile-time configuration-dependent test.
- `flutter analyze` — **No issues found**.
- `dart format --output=none --set-exit-if-changed lib test` — **239 files checked, 0 changed**.
- `git diff --check` — **passed**. Git emitted only normal LF-to-CRLF working-copy notices for edited text files.

No live Supabase connection, account, migration, or remote data operation was used. Physical-device behavior was not verified.

## Remaining scope

Weekly analytics and broader dashboard integration/final QA remain for Prompts 04 and 05. No Prompt 04 work has started.
